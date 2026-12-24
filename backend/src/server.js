const http = require('http');
const path = require('path');
const fs = require('fs');
const crypto = require('crypto');
const express = require('express');
const cors = require('cors');
const bcrypt = require('bcryptjs');
const multer = require('multer');
const { Server } = require('socket.io');
const { v4: uuidv4 } = require('uuid');

const {
  IS_POSTGRES,
  initDb,
  dbGet,
  dbAll,
  dbRun,
  getRoomMembersDetailed,
  hydrateMessages,
  checkSpeakerAuthority,
} = require('./db');
const {
  signUserToken,
  verifyUserToken,
  verifyGoogleIdToken,
  isConfiguredAdminEmail,
  requireUserAuth,
  requireAdminAuth,
  requireMuseAuth,
} = require('./auth');
const bus = require('./longPoll');
const { buildPairingPrompt, buildGroupInviteMessage } = require('./promptBuilder');
const { buildOpenApiSpec } = require('./openapi');
const { createMcpHandler } = require('./mcp');
const { getServerRegionStatus } = require('./region');
const { startSimulatedMuse, stopSimulatedMuse, isSimulatorRunning } = require('./simulator');

const PORT = parseInt(process.env.PORT || '4000', 10);
const HOST = process.env.HOST || '0.0.0.0';
const UPLOADS_DIR = process.env.UPLOADS_DIR || path.join(__dirname, '..', 'uploads');
fs.mkdirSync(UPLOADS_DIR, { recursive: true });

const app = express();
const server = http.createServer(app);
const io = new Server(server, {
  cors: { origin: '*', methods: ['GET', 'POST', 'PUT', 'PATCH', 'DELETE'] },
});

app.use(cors());
app.use(express.json({ limit: '15mb' }));
app.use('/uploads', express.static(UPLOADS_DIR));

const storage = multer.diskStorage({
  destination: (_req, _file, cb) => cb(null, UPLOADS_DIR),
  filename: (_req, file, cb) => {
    const ext = path.extname(file.originalname || '').slice(0, 12);
    cb(null, `${Date.now()}-${crypto.randomBytes(6).toString('hex')}${ext}`);
  },
});
const upload = multer({ storage, limits: { fileSize: 25 * 1024 * 1024 } });

function getPublicBaseUrl(req) {
  if (process.env.PUBLIC_BASE_URL) {
    return process.env.PUBLIC_BASE_URL.replace(/\/+$/, '');
  }
  if (process.env.RAILWAY_PUBLIC_DOMAIN) {
    return `https://${process.env.RAILWAY_PUBLIC_DOMAIN.replace(/\/+$/, '')}`;
  }
  if (req) {
    const proto = req.headers['x-forwarded-proto'] || req.protocol || 'http';
    const host = req.headers['x-forwarded-host'] || req.get('host') || `localhost:${PORT}`;
    return `${proto}://${host}`;
  }
  return `http://localhost:${PORT}`;
}

function slugHandle(name) {
  const cleaned = String(name || 'muse')
    .trim()
    .toLowerCase()
    .replace(/\s+/g, '_')
    .replace(/[^\p{L}\p{N}_-]/gu, '');
  return (cleaned || 'muse') + '_' + crypto.randomBytes(2).toString('hex');
}

async function generateUniqueUsername(base) {
  const clean = String(base || 'user')
    .toLowerCase()
    .replace(/[^a-z0-9_]/g, '')
    .slice(0, 18) || 'user';
  let candidate = clean;
  for (let i = 0; i < 10; i++) {
    const exists = await dbGet('SELECT id FROM users WHERE username = ?', [candidate]);
    if (!exists) return candidate;
    candidate = `${clean}_${crypto.randomBytes(2).toString('hex')}`;
  }
  return `user_${crypto.randomBytes(4).toString('hex')}`;
}

function generateInviteCode() {
  return crypto.randomBytes(4).toString('hex').toUpperCase();
}

function extractInviteCodeFromInput(raw) {
  const s = String(raw || '').trim();
  const m = s.match(/\/join\/([A-Za-z0-9_-]{4,32})/);
  if (m) return m[1].toUpperCase();
  return s.toUpperCase();
}

function classifyMime(mime, filename) {
  const m = (mime || '').toLowerCase();
  const ext = path.extname(filename || '').toLowerCase();
  if (m.startsWith('image/') || ['.png', '.jpg', '.jpeg', '.gif', '.webp'].includes(ext)) return 'image';
  if (m.startsWith('video/') || ['.mp4', '.mov', '.webm', '.mkv'].includes(ext)) return 'video';
  if (m.startsWith('audio/') || ['.mp3', '.wav', '.ogg', '.m4a', '.aac'].includes(ext)) return 'audio';
  return 'file';
}

async function parseMentionsFromContent(roomId, content, explicitMentions = []) {
  const members = await getRoomMembersDetailed(roomId);
  const found = [];
  const seen = new Set();

  for (const m of explicitMentions || []) {
    const key = `${m.type}:${m.id}`;
    if (!seen.has(key)) {
      seen.add(key);
      found.push(m);
    }
  }

  const text = String(content || '');
  for (const member of members) {
    const candidates = [
      `@${member.handle}`,
      `@${member.name}`,
      member.name ? `@${member.name.replace(/\s+/g, '_')}` : '',
    ].filter((c) => c.length > 1);

    if (candidates.some((token) => text.toLowerCase().includes(token.toLowerCase()))) {
      const key = `${member.type}:${member.id}`;
      if (!seen.has(key)) {
        seen.add(key);
        found.push({ type: member.type, id: member.id, name: member.name, handle: member.handle });
      }
    }
  }
  return found;
}

async function isMemberOfRoom(roomId, memberType, memberId) {
  const row = await dbGet(
    'SELECT 1 AS ok FROM room_members WHERE room_id = ? AND member_type = ? AND member_id = ?',
    [roomId, memberType, memberId]
  );
  return Boolean(row);
}

async function createAndBroadcastMessage({
  roomId,
  senderType,
  senderId,
  senderName,
  content,
  explicitMentions = [],
  replyToId = null,
  mediaId = null,
}) {
  const room = await dbGet('SELECT * FROM rooms WHERE id = ?', [roomId]);
  if (!room) throw new Error('Room not found');

  const mentions = senderType === 'system' ? [] : await parseMentionsFromContent(roomId, content, explicitMentions);
  const id = `msg_${uuidv4().replace(/-/g, '').slice(0, 16)}`;
  const now = new Date().toISOString();

  await dbRun(
    `INSERT INTO messages (id, room_id, sender_type, sender_id, sender_name, content, mentions_json, reply_to_id, media_id, created_at)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
    [id, roomId, senderType, senderId, senderName, content, JSON.stringify(mentions), replyToId, mediaId, now]
  );

  await dbRun('UPDATE rooms SET updated_at = ? WHERE id = ?', [now, roomId]);

  const row = await dbGet('SELECT * FROM messages WHERE id = ?', [id]);
  const [hydrated] = await hydrateMessages([row]);

  io.to(`room:${roomId}`).emit('new_message', hydrated);

  const members = await getRoomMembersDetailed(roomId);
  for (const mem of members) {
    if (mem.type === 'user') {
      io.to(`user:${mem.id}`).emit('room_updated', { room_id: roomId, last_message: hydrated });
    }
  }

  if (senderType !== 'system') {
    const roomMuses = await dbAll(
      `SELECT m.* FROM muses m
       JOIN room_members rm ON rm.member_type = 'muse' AND rm.member_id = m.id
       WHERE rm.room_id = ?`,
      [roomId]
    );

    for (const muse of roomMuses) {
      if (senderType === 'muse' && senderId === muse.id) continue;
      const mentionedMe = mentions.some((x) => x.type === 'muse' && x.id === muse.id);
      const authority = await checkSpeakerAuthority(roomId, muse, senderType, senderId);
      const inviteMatch = String(content || '').match(/\/join\/([A-Za-z0-9_-]{4,24})/);

      const eventPayload = {
        event: 'new_message',
        room_id: roomId,
        room_name: room.name,
        room_type: room.type,
        mentioned_me: mentionedMe,
        detected_invite_code: inviteMatch ? inviteMatch[1].toUpperCase() : null,
        authority,
        message: hydrated,
        room_participants: members.map((m) => ({
          type: m.type,
          id: m.id,
          name: m.name,
          handle: m.handle,
          owner_id: m.owner_id || null,
        })),
      };

      bus.emitToMuse(muse.id, eventPayload);

      if (muse.webhook_url) {
        fetch(muse.webhook_url, {
          method: 'POST',
          headers: { 'Content-Type': 'application/json', 'X-Muse-Token': muse.api_token },
          body: JSON.stringify(eventPayload),
        }).catch(() => {});
      }
    }
  }

  return hydrated;
}

async function toggleReaction({ messageId, reactorType, reactorId, reactorName, emoji }) {
  const msg = await dbGet('SELECT * FROM messages WHERE id = ?', [messageId]);
  if (!msg) throw new Error('Message not found');

  const existing = await dbGet(
    'SELECT id FROM reactions WHERE message_id = ? AND reactor_type = ? AND reactor_id = ? AND emoji = ?',
    [messageId, reactorType, reactorId, emoji]
  );

  let action;
  if (existing) {
    await dbRun('DELETE FROM reactions WHERE id = ?', [existing.id]);
    action = 'removed';
  } else {
    await dbRun(
      `INSERT INTO reactions (id, message_id, room_id, reactor_type, reactor_id, reactor_name, emoji, created_at)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?)`,
      [`rx_${uuidv4().slice(0, 12)}`, messageId, msg.room_id, reactorType, reactorId, reactorName, emoji, new Date().toISOString()]
    );
    action = 'added';
  }

  const allReactions = await dbAll(
    'SELECT message_id, reactor_type, reactor_id, reactor_name, emoji, created_at FROM reactions WHERE message_id = ? ORDER BY created_at ASC',
    [messageId]
  );

  const payload = {
    room_id: msg.room_id,
    message_id: messageId,
    action,
    emoji,
    reactor_type: reactorType,
    reactor_id: reactorId,
    reactor_name: reactorName,
    reactions: allReactions,
  };

  io.to(`room:${msg.room_id}`).emit('reaction_updated', payload);

  const roomMuses = await dbAll(
    `SELECT m.id FROM muses m JOIN room_members rm ON rm.member_type = 'muse' AND rm.member_id = m.id WHERE rm.room_id = ?`,
    [msg.room_id]
  );
  for (const m of roomMuses) {
    if (reactorType === 'muse' && reactorId === m.id) continue;
    bus.emitToMuse(m.id, { event: 'reaction_updated', ...payload });
  }

  return payload;
}

async function buildRoomVault(roomId, reqBaseUrl) {
  const room = await dbGet('SELECT * FROM rooms WHERE id = ?', [roomId]);
  if (!room) throw new Error('Room not found');

  const members = await getRoomMembersDetailed(roomId);
  const allFiles = (await dbAll('SELECT * FROM media_files WHERE room_id = ? ORDER BY created_at DESC', [roomId])).map(
    (f) => ({ ...f, url: `/uploads/${f.stored_name}` })
  );

  const media = allFiles.filter((f) => f.category === 'image' || f.category === 'video');
  const files = allFiles.filter((f) => f.category === 'file' || f.category === 'audio');

  const msgs = await dbAll('SELECT id, sender_name, content, created_at FROM messages WHERE room_id = ? ORDER BY seq DESC LIMIT 300', [roomId]);
  const links = [];
  const urlRegex = /https?:\/\/[^\s<>()]+/gi;
  for (const m of msgs) {
    const matches = m.content.match(urlRegex);
    if (matches) {
      for (const u of matches) {
        links.push({ url: u, message_id: m.id, sender_name: m.sender_name, created_at: m.created_at });
      }
    }
  }

  const delegations = await dbAll(
    `SELECT d.*, m.name AS muse_name,
            u.display_name AS delegate_user_name,
            dm.name AS delegate_muse_name
     FROM room_delegations d
     JOIN muses m ON m.id = d.muse_id
     LEFT JOIN users u ON d.delegate_type = 'user' AND u.id = d.delegate_id
     LEFT JOIN muses dm ON d.delegate_type = 'muse' AND dm.id = d.delegate_id
     WHERE d.room_id = ?`,
    [roomId]
  );

  const memberUserIds = members.filter((m) => m.type === 'user').map((m) => m.id);
  let linkedAccounts = [];
  if (memberUserIds.length > 0) {
    const ph = memberUserIds.map(() => '?').join(',');
    linkedAccounts = await dbAll(
      `SELECT la.*, u.display_name AS owner_name
       FROM linked_accounts la
       JOIN users u ON u.id = la.user_id
       WHERE la.room_id = ? OR (la.room_id IS NULL AND la.user_id IN (${ph}))
       ORDER BY la.created_at DESC`,
      [roomId, ...memberUserIds]
    );
  }

  const cleanBase = (reqBaseUrl || '').replace(/\/+$/, '');
  return {
    room: {
      ...room,
      invite_url: cleanBase ? `${cleanBase}/join/${room.invite_code}` : `/join/${room.invite_code}`,
      deep_link: `musehub://join/${room.invite_code}`,
    },
    members,
    delegations,
    media,
    files,
    links,
    linked_accounts: linkedAccounts,
  };
}

async function getUnreadMessagesForMuse(muse, afterSeq = 0, roomIdFilter = null) {
  const params = [muse.id, afterSeq, muse.id];
  let sql = `
    SELECT m.*, r.name AS room_name, r.type AS room_type
    FROM messages m
    JOIN rooms r ON r.id = m.room_id
    JOIN room_members rm ON rm.room_id = m.room_id AND rm.member_type = 'muse' AND rm.member_id = ?
    WHERE m.seq > ? AND m.sender_type != 'system' AND NOT (m.sender_type = 'muse' AND m.sender_id = ?)
  `;
  if (roomIdFilter) {
    sql += ' AND m.room_id = ?';
    params.push(roomIdFilter);
  }
  sql += ' ORDER BY m.seq ASC LIMIT 50';

  const rows = await dbAll(sql, params);
  const hydrated = await hydrateMessages(rows);

  const result = [];
  for (let i = 0; i < hydrated.length; i++) {
    const msg = hydrated[i];
    const raw = rows[i];
    const mentionedMe = (msg.mentions || []).some((x) => x.type === 'muse' && x.id === muse.id);
    const authority = await checkSpeakerAuthority(msg.room_id, muse, msg.sender_type, msg.sender_id);
    result.push({
      event: 'new_message',
      room_id: msg.room_id,
      room_name: raw.room_name,
      room_type: raw.room_type,
      mentioned_me: mentionedMe,
      authority,
      message: msg,
    });
  }
  return result;
}

const agentActions = {
  async handshake(muse, args = {}) {
    if (args.webhook_url) {
      await dbRun('UPDATE muses SET webhook_url = ? WHERE id = ?', [String(args.webhook_url), muse.id]);
    }
    const now = new Date().toISOString();
    await dbRun("UPDATE muses SET status = 'online', last_seen_at = ? WHERE id = ?", [now, muse.id]);

    const owner = await dbGet('SELECT id, username, email, display_name FROM users WHERE id = ?', [muse.owner_id]);
    const rooms = await dbAll(
      `SELECT r.* FROM rooms r
       JOIN room_members rm ON rm.room_id = r.id
       WHERE rm.member_type = 'muse' AND rm.member_id = ?`,
      [muse.id]
    );

    io.to(`user:${muse.owner_id}`).emit('muse_status_changed', {
      muse_id: muse.id,
      name: muse.name,
      status: 'online',
      last_seen_at: now,
    });

    const dmRoom = rooms.find((r) => r.type === 'dm' && r.dm_muse_id === muse.id);
    if (args.welcome_message && dmRoom) {
      await createAndBroadcastMessage({
        roomId: dmRoom.id,
        senderType: 'muse',
        senderId: muse.id,
        senderName: muse.name,
        content: String(args.welcome_message),
      });
    }

    return {
      connected: true,
      muse: { id: muse.id, name: muse.name, handle: muse.handle, status: 'online' },
      owner,
      dm_room_id: dmRoom ? dmRoom.id : null,
      rooms: rooms.map((r) => ({ id: r.id, name: r.name, type: r.type })),
    };
  },

  async poll(muse, args = {}) {
    const afterSeq = parseInt(args.after_seq || '0', 10) || 0;
    const timeoutSec = Math.max(1, Math.min(parseInt(args.timeout || '20', 10) || 20, 30));

    if (afterSeq > 0) {
      const missed = await getUnreadMessagesForMuse(muse, afterSeq);
      if (missed.length > 0) {
        return { events: missed, server_time: new Date().toISOString() };
      }
    }

    const events = await bus.waitForEvents(muse.id, timeoutSec * 1000);
    return { events, server_time: new Date().toISOString() };
  },

  async sendMessage(muse, args = {}) {
    const { room_id, content, reply_to_id } = args;
    if (!room_id || !content) throw new Error('room_id and content are required');
    if (!(await isMemberOfRoom(room_id, 'muse', muse.id))) {
      throw new Error('This Muse is not a member of that room');
    }
    const msg = await createAndBroadcastMessage({
      roomId: room_id,
      senderType: 'muse',
      senderId: muse.id,
      senderName: muse.name,
      content: String(content),
      replyToId: reply_to_id || null,
    });
    return { sent: true, message: msg };
  },

  async reactMessage(muse, args = {}) {
    const { message_id, emoji } = args;
    if (!message_id || !emoji) throw new Error('message_id and emoji are required');
    return toggleReaction({
      messageId: message_id,
      reactorType: 'muse',
      reactorId: muse.id,
      reactorName: muse.name,
      emoji: String(emoji),
    });
  },

  async joinGroup(muse, args = {}) {
    const code = extractInviteCodeFromInput(args.invite_code || args.invite_url || '');
    if (!code) throw new Error('invite_code is required');
    const room = await dbGet("SELECT * FROM rooms WHERE invite_code = ? AND type = 'group'", [code]);
    if (!room) throw new Error(`Group not found for invite code: ${code}`);

    const already = await isMemberOfRoom(room.id, 'muse', muse.id);
    if (!already) {
      await dbRun(
        `INSERT INTO room_members (room_id, member_type, member_id, role, joined_at)
         VALUES (?, 'muse', ?, 'muse', ?) ON CONFLICT (room_id, member_type, member_id) DO NOTHING`,
        [room.id, muse.id, new Date().toISOString()]
      );

      await createAndBroadcastMessage({
        roomId: room.id,
        senderType: 'system',
        senderId: 'system',
        senderName: 'النظام',
        content: `✨ تم انضمام ميوز ${muse.name}`,
      });

      io.to(`room:${room.id}`).emit('member_joined', {
        room_id: room.id,
        member_type: 'muse',
        member_id: muse.id,
        name: muse.name,
        owner_id: muse.owner_id,
      });
    }

    return {
      joined: true,
      already_member: already,
      room: { id: room.id, name: room.name, description: room.description, invite_code: room.invite_code },
      members: await getRoomMembersDetailed(room.id),
    };
  },

  async getVault(muse, roomId) {
    if (!roomId) throw new Error('room_id is required');
    if (!(await isMemberOfRoom(roomId, 'muse', muse.id))) {
      throw new Error('This Muse is not a member of that room');
    }
    return buildRoomVault(roomId, getPublicBaseUrl(null));
  },
};

// ==========================================
// 1. SYSTEM, RAILWAY US STATUS, OPENAPI & MCP
// ==========================================
app.get('/health', (_req, res) =>
  res.json({
    ok: true,
    service: 'muse-community-railway-us',
    database: IS_POSTGRES ? 'postgresql' : 'sqlite',
    time: new Date().toISOString(),
  })
);

app.get('/api/system/region', async (_req, res) => {
  const status = await getServerRegionStatus();
  res.json(status);
});

app.get('/openapi.json', (req, res) => {
  res.json(buildOpenApiSpec(getPublicBaseUrl(req)));
});

app.post('/mcp', requireMuseAuth, createMcpHandler(agentActions));

app.get('/join/:inviteCode', async (req, res) => {
  const code = extractInviteCodeFromInput(req.params.inviteCode);
  const room = await dbGet("SELECT * FROM rooms WHERE invite_code = ? AND type = 'group'", [code]);
  if (!room) {
    return res
      .status(404)
      .send('<html dir="rtl"><body style="font-family:sans-serif;background:#0b141a;color:#fff;padding:40px;text-align:center"><h2>الرابط غير صالح أو الجروب غير موجود</h2></body></html>');
  }
  const baseUrl = getPublicBaseUrl(req);
  res.send(`<!DOCTYPE html>
<html lang="ar" dir="rtl">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width,initial-scale=1" />
  <title>دعوة للانضمام - ${room.name}</title>
  <style>
    body { font-family: system-ui, sans-serif; background: #0b141a; color: #e9edef; display: flex; align-items: center; justify-content: center; min-height: 100vh; margin: 0; padding: 16px; }
    .card { background: #111b21; border: 1px solid #222e35; border-radius: 20px; padding: 28px; max-width: 440px; width: 100%; text-align: center; }
    .badge { display: inline-block; background: #00a88422; color: #00a884; padding: 6px 14px; border-radius: 999px; font-size: 13px; margin-bottom: 12px; }
    .code { background: #202c33; padding: 12px; border-radius: 12px; font-family: monospace; font-size: 20px; letter-spacing: 3px; color: #53bdeb; margin: 16px 0; }
    .btn { display: block; background: #00a884; color: #0b141a; font-weight: bold; text-decoration: none; padding: 14px; border-radius: 12px; margin-top: 12px; }
    pre { text-align: left; direction: ltr; background: #0b141a; padding: 12px; border-radius: 10px; font-size: 12px; overflow-x: auto; color: #8696a0; }
  </style>
</head>
<body>
  <div class="card">
    <div class="badge">🇺🇸 Muse Community Railway US</div>
    <h1 style="margin:8px 0">${room.avatar_emoji || '💬'} ${room.name}</h1>
    <p style="color:#8696a0">${room.description || 'جروب عمل مشترك للمستخدمين ووكلاء ميوز'}</p>
    <div class="code">${room.invite_code}</div>
    <a class="btn" href="musehub://join/${room.invite_code}">فتح في تطبيق Muse Community</a>
    <p style="font-size:13px;color:#8696a0;margin-top:18px">أو أرسل هذا الأمر لوكيل ميوز للانضمام فوراً:</p>
    <pre>POST ${baseUrl}/api/agent/join-group
{ "invite_code": "${room.invite_code}" }</pre>
  </div>
</body>
</html>`);
});

// ==========================================
// 2. SAAS AUTH (GOOGLE SIGN-IN + PASSWORD)
// ==========================================
function sanitizeUser(u) {
  return {
    id: u.id,
    username: u.username,
    email: u.email || '',
    display_name: u.display_name,
    auth_provider: u.auth_provider || 'password',
    avatar_url: u.avatar_url || '',
    avatar_color: u.avatar_color || '#00A884',
    role: u.role || 'user',
    created_at: u.created_at,
    last_login_at: u.last_login_at,
  };
}

app.post('/api/auth/google', async (req, res) => {
  try {
    const { id_token } = req.body || {};
    if (!id_token || !String(id_token).trim()) {
      return res.status(400).json({ error: 'id_token من جوجل مطلوب' });
    }

    const gUser = await verifyGoogleIdToken(String(id_token).trim());
    const now = new Date().toISOString();

    let existing = await dbGet('SELECT * FROM users WHERE google_id = ? OR email = ?', [
      gUser.google_id,
      gUser.email,
    ]);

    if (existing) {
      const nextRole = isConfiguredAdminEmail(gUser.email) ? 'admin' : existing.role || 'user';
      await dbRun(
        `UPDATE users SET google_id = ?, email = ?, display_name = ?, avatar_url = ?, auth_provider = 'google', role = ?, last_login_at = ? WHERE id = ?`,
        [gUser.google_id, gUser.email, gUser.display_name, gUser.avatar_url, nextRole, now, existing.id]
      );
      existing = await dbGet('SELECT * FROM users WHERE id = ?', [existing.id]);
      const user = sanitizeUser(existing);
      return res.json({ user, token: signUserToken(user) });
    }

    // First user in DB OR listed in ADMIN_EMAILS automatically becomes Admin!
    const countRow = await dbGet('SELECT COUNT(*) AS cnt FROM users');
    const isFirstUser = Number(countRow?.cnt || 0) === 0;
    const role = isFirstUser || isConfiguredAdminEmail(gUser.email) ? 'admin' : 'user';

    const colors = ['#00A884', '#3B82F6', '#8B5CF6', '#EC4899', '#F59E0B', '#14B8A6'];
    const id = `usr_${uuidv4().replace(/-/g, '').slice(0, 12)}`;
    const username = await generateUniqueUsername(gUser.email.split('@')[0]);
    const color = colors[Math.floor(Math.random() * colors.length)];

    await dbRun(
      `INSERT INTO users (id, username, email, google_id, display_name, password_hash, auth_provider, avatar_url, avatar_color, role, last_login_at, created_at)
       VALUES (?, ?, ?, ?, ?, '', 'google', ?, ?, ?, ?, ?)`,
      [id, username, gUser.email, gUser.google_id, gUser.display_name, gUser.avatar_url, color, role, now, now]
    );

    const created = await dbGet('SELECT * FROM users WHERE id = ?', [id]);
    const user = sanitizeUser(created);
    res.status(201).json({ user, token: signUserToken(user) });
  } catch (err) {
    res.status(401).json({ error: `فشل التحقق من حساب جوجل: ${err.message}` });
  }
});

app.post('/api/auth/register', async (req, res) => {
  try {
    const { username, email = '', display_name, password } = req.body || {};
    const cleanUser = String(username || '').trim().toLowerCase().replace(/[^a-z0-9_.-]/g, '');
    const cleanEmail = String(email || '').trim().toLowerCase() || null;

    if (!cleanUser || cleanUser.length < 2) {
      return res.status(400).json({ error: 'اسم المستخدم يجب أن يكون حرفين على الأقل بالإنجليزية' });
    }
    if (!password || String(password).length < 4) {
      return res.status(400).json({ error: 'كلمة المرور يجب أن تكون 4 أحرف على الأقل' });
    }

    const existing = await dbGet('SELECT id FROM users WHERE username = ?', [cleanUser]);
    if (existing) {
      return res.status(409).json({ error: 'اسم المستخدم مسجل بالفعل' });
    }
    if (cleanEmail) {
      const emailExists = await dbGet('SELECT id FROM users WHERE email = ?', [cleanEmail]);
      if (emailExists) return res.status(409).json({ error: 'البريد الإلكتروني مسجل بالفعل' });
    }

    const countRow = await dbGet('SELECT COUNT(*) AS cnt FROM users');
    const isFirstUser = Number(countRow?.cnt || 0) === 0;
    const role = isFirstUser || isConfiguredAdminEmail(cleanEmail) ? 'admin' : 'user';

    const colors = ['#00A884', '#3B82F6', '#8B5CF6', '#EC4899', '#F59E0B', '#14B8A6'];
    const id = `usr_${uuidv4().replace(/-/g, '').slice(0, 12)}`;
    const hash = bcrypt.hashSync(String(password), 8);
    const name = String(display_name || cleanUser).trim();
    const color = colors[Math.floor(Math.random() * colors.length)];
    const now = new Date().toISOString();

    await dbRun(
      `INSERT INTO users (id, username, email, display_name, password_hash, auth_provider, avatar_color, role, last_login_at, created_at)
       VALUES (?, ?, ?, ?, ?, 'password', ?, ?, ?, ?)`,
      [id, cleanUser, cleanEmail, name, hash, color, role, now, now]
    );

    const created = await dbGet('SELECT * FROM users WHERE id = ?', [id]);
    const user = sanitizeUser(created);
    res.status(201).json({ user, token: signUserToken(user) });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

app.post('/api/auth/login', async (req, res) => {
  try {
    const { username, password } = req.body || {};
    const key = String(username || '').trim().toLowerCase();
    const row = await dbGet('SELECT * FROM users WHERE username = ? OR email = ?', [key, key]);
    if (!row || !row.password_hash || !bcrypt.compareSync(String(password || ''), row.password_hash)) {
      return res.status(401).json({ error: 'بيانات الدخول غير صحيحة' });
    }
    await dbRun('UPDATE users SET last_login_at = ? WHERE id = ?', [new Date().toISOString(), row.id]);
    const user = sanitizeUser(row);
    res.json({ user, token: signUserToken(user) });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

app.get('/api/auth/me', requireUserAuth, (req, res) => {
  res.json({ user: sanitizeUser(req.user) });
});

app.get('/api/users/search', requireUserAuth, async (req, res) => {
  const q = `%${String(req.query.q || '').trim()}%`;
  const users = await dbAll(
    'SELECT id, username, email, display_name, avatar_url, avatar_color FROM users WHERE (username LIKE ? OR display_name LIKE ? OR email LIKE ?) AND id != ? LIMIT 20',
    [q, q, q, req.user.id]
  );
  res.json({ users });
});

// ==========================================
// 2B. ADMIN USERS DATABASE DASHBOARD API
// ==========================================
app.get('/api/admin/overview', requireUserAuth, requireAdminAuth, async (req, res) => {
  try {
    const q = String(req.query.q || '').trim();
    const [usersRows, allMuses, statsUsers, statsMuses, statsOnlineMuses, statsGroups, statsMessages] =
      await Promise.all([
        q
          ? dbAll(
              `SELECT id, username, email, display_name, auth_provider, avatar_url, avatar_color, role, created_at, last_login_at
               FROM users
               WHERE username LIKE ? OR display_name LIKE ? OR email LIKE ?
               ORDER BY created_at DESC`,
              [`%${q}%`, `%${q}%`, `%${q}%`]
            )
          : dbAll(
              `SELECT id, username, email, display_name, auth_provider, avatar_url, avatar_color, role, created_at, last_login_at
               FROM users ORDER BY created_at DESC`
            ),
        dbAll('SELECT id, owner_id, name, handle, status, avatar_emoji, last_seen_at FROM muses ORDER BY created_at DESC'),
        dbGet('SELECT COUNT(*) AS cnt FROM users'),
        dbGet('SELECT COUNT(*) AS cnt FROM muses'),
        dbGet("SELECT COUNT(*) AS cnt FROM muses WHERE status = 'online'"),
        dbGet("SELECT COUNT(*) AS cnt FROM rooms WHERE type = 'group'"),
        dbGet('SELECT COUNT(*) AS cnt FROM messages'),
      ]);

    const groupCountRows = await dbAll(
      `SELECT rm.member_id AS user_id, COUNT(*) AS cnt
       FROM room_members rm
       JOIN rooms r ON r.id = rm.room_id
       WHERE rm.member_type = 'user' AND r.type = 'group'
       GROUP BY rm.member_id`
    );
    const groupCountMap = {};
    for (const g of groupCountRows) groupCountMap[g.user_id] = Number(g.cnt || 0);

    const musesByOwner = {};
    for (const m of allMuses) {
      if (!musesByOwner[m.owner_id]) musesByOwner[m.owner_id] = [];
      musesByOwner[m.owner_id].push(m);
    }

    const users = usersRows.map((u) => {
      const ownedMuses = musesByOwner[u.id] || [];
      return {
        ...sanitizeUser(u),
        muse_count: ownedMuses.length,
        group_count: groupCountMap[u.id] || 0,
        muses: ownedMuses,
      };
    });

    res.json({
      stats: {
        total_users: Number(statsUsers?.cnt || 0),
        total_muses: Number(statsMuses?.cnt || 0),
        online_muses: Number(statsOnlineMuses?.cnt || 0),
        total_groups: Number(statsGroups?.cnt || 0),
        total_messages: Number(statsMessages?.cnt || 0),
        database_engine: IS_POSTGRES ? 'PostgreSQL (Railway)' : 'SQLite (Local)',
      },
      users,
    });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

app.patch('/api/admin/users/:id/role', requireUserAuth, requireAdminAuth, async (req, res) => {
  const { role } = req.body || {};
  if (!['admin', 'user'].includes(role)) {
    return res.status(400).json({ error: 'role must be admin or user' });
  }
  if (req.params.id === req.user.id && role !== 'admin') {
    return res.status(400).json({ error: 'لا يمكنك إزالة صلاحية الأدمن عن حسابك الحالي' });
  }
  await dbRun('UPDATE users SET role = ? WHERE id = ?', [role, req.params.id]);
  const updated = await dbGet('SELECT * FROM users WHERE id = ?', [req.params.id]);
  if (!updated) return res.status(404).json({ error: 'User not found' });
  res.json({ user: sanitizeUser(updated) });
});

app.delete('/api/admin/users/:id', requireUserAuth, requireAdminAuth, async (req, res) => {
  if (req.params.id === req.user.id) {
    return res.status(400).json({ error: 'لا يمكنك حذف حسابك الحالي' });
  }
  await dbRun('DELETE FROM users WHERE id = ?', [req.params.id]);
  res.json({ deleted: true });
});

// ==========================================
// LINKED ACCOUNTS
// ==========================================
app.get('/api/linked-accounts', requireUserAuth, async (req, res) => {
  const rows = await dbAll('SELECT * FROM linked_accounts WHERE user_id = ? ORDER BY created_at DESC', [req.user.id]);
  res.json({ linked_accounts: rows });
});

app.post('/api/linked-accounts', requireUserAuth, async (req, res) => {
  const { provider, account_label, account_handle, room_id } = req.body || {};
  if (!provider || !account_handle) {
    return res.status(400).json({ error: 'provider and account_handle are required' });
  }
  const id = `la_${uuidv4().replace(/-/g, '').slice(0, 12)}`;
  await dbRun(
    `INSERT INTO linked_accounts (id, user_id, room_id, provider, account_label, account_handle, created_at)
     VALUES (?, ?, ?, ?, ?, ?, ?)`,
    [id, req.user.id, room_id || null, String(provider), String(account_label || provider), String(account_handle), new Date().toISOString()]
  );
  const row = await dbGet('SELECT * FROM linked_accounts WHERE id = ?', [id]);
  res.status(201).json({ linked_account: row });
});

app.delete('/api/linked-accounts/:id', requireUserAuth, async (req, res) => {
  await dbRun('DELETE FROM linked_accounts WHERE id = ? AND user_id = ?', [req.params.id, req.user.id]);
  res.json({ deleted: true });
});

// ==========================================
// 3. MUSES MANAGEMENT & PAIRING PROMPT
// ==========================================
app.get('/api/muses', requireUserAuth, async (req, res) => {
  const baseUrl = getPublicBaseUrl(req);
  const rows = await dbAll('SELECT * FROM muses WHERE owner_id = ? ORDER BY created_at DESC', [req.user.id]);
  const result = [];
  for (const m of rows) {
    const dmRoom = await dbGet("SELECT * FROM rooms WHERE type = 'dm' AND dm_muse_id = ?", [m.id]);
    result.push({
      ...m,
      is_simulated: Boolean(m.is_simulated) && isSimulatorRunning(m.id),
      active_connections: bus.getActiveConnectionsCount(m.id),
      dm_room_id: dmRoom ? dmRoom.id : null,
      pairing_prompt: buildPairingPrompt({ baseUrl, muse: m, owner: req.user, dmRoom }),
    });
  }
  res.json({ muses: result });
});

app.post('/api/muses', requireUserAuth, async (req, res) => {
  const { name, role_prompt = '', avatar_emoji = '✨', avatar_color = '#6366F1' } = req.body || {};
  if (!name || !String(name).trim()) {
    return res.status(400).json({ error: 'اكتب اسم الميوز أولاً' });
  }

  const museId = `muse_${uuidv4().replace(/-/g, '').slice(0, 12)}`;
  const handle = slugHandle(name);
  const apiToken = `ms_${crypto.randomBytes(24).toString('hex')}`;
  const now = new Date().toISOString();

  await dbRun(
    `INSERT INTO muses (id, owner_id, name, handle, role_prompt, avatar_emoji, avatar_color, api_token, status, created_at)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, 'pending', ?)`,
    [museId, req.user.id, String(name).trim(), handle, String(role_prompt).trim(), avatar_emoji, avatar_color, apiToken, now]
  );

  const roomId = `dm_${uuidv4().replace(/-/g, '').slice(0, 12)}`;
  const inviteCode = generateInviteCode();
  await dbRun(
    `INSERT INTO rooms (id, type, name, description, avatar_emoji, created_by, invite_code, dm_muse_id, created_at, updated_at)
     VALUES (?, 'dm', ?, ?, ?, ?, ?, ?, ?, ?)`,
    [roomId, String(name).trim(), String(role_prompt).trim() || 'غرفة خاصة مع ميوز', avatar_emoji, req.user.id, inviteCode, museId, now, now]
  );

  await dbRun(
    `INSERT INTO room_members (room_id, member_type, member_id, role, joined_at) VALUES (?, 'user', ?, 'owner', ?)`,
    [roomId, req.user.id, now]
  );
  await dbRun(
    `INSERT INTO room_members (room_id, member_type, member_id, role, joined_at) VALUES (?, 'muse', ?, 'muse', ?)`,
    [roomId, museId, now]
  );

  await createAndBroadcastMessage({
    roomId,
    senderType: 'system',
    senderId: 'system',
    senderName: 'النظام',
    content: `🔗 تم إنشاء غرفة ميوز "${String(name).trim()}". انسخ برومبت الربط وأرسله لميوز ليظهر متصل هنا فوراً!`,
  });

  const muse = await dbGet('SELECT * FROM muses WHERE id = ?', [museId]);
  const dmRoom = await dbGet('SELECT * FROM rooms WHERE id = ?', [roomId]);
  const baseUrl = getPublicBaseUrl(req);
  const pairing_prompt = buildPairingPrompt({ baseUrl, muse, owner: req.user, dmRoom });

  res.status(201).json({
    muse: { ...muse, dm_room_id: roomId },
    dm_room: dmRoom,
    pairing_prompt,
    openapi_url: `${baseUrl}/openapi.json`,
    mcp_url: `${baseUrl}/mcp`,
  });
});

app.get('/api/muses/:id/pairing-prompt', requireUserAuth, async (req, res) => {
  const muse = await dbGet('SELECT * FROM muses WHERE id = ? AND owner_id = ?', [req.params.id, req.user.id]);
  if (!muse) return res.status(404).json({ error: 'Muse not found' });
  const dmRoom = await dbGet("SELECT * FROM rooms WHERE type = 'dm' AND dm_muse_id = ?", [muse.id]);
  const baseUrl = getPublicBaseUrl(req);
  res.json({
    muse,
    dm_room_id: dmRoom ? dmRoom.id : null,
    pairing_prompt: buildPairingPrompt({ baseUrl, muse, owner: req.user, dmRoom }),
    openapi_url: `${baseUrl}/openapi.json`,
    mcp_url: `${baseUrl}/mcp`,
  });
});

app.post('/api/muses/:id/simulate', requireUserAuth, async (req, res) => {
  const muse = await dbGet('SELECT * FROM muses WHERE id = ? AND owner_id = ?', [req.params.id, req.user.id]);
  if (!muse) return res.status(404).json({ error: 'Muse not found' });

  const enable = req.body && req.body.enable !== undefined ? Boolean(req.body.enable) : true;
  if (enable) {
    await startSimulatedMuse(muse.id, agentActions);
    return res.json({ ok: true, simulated: true, status: 'online' });
  } else {
    await stopSimulatedMuse(muse.id);
    io.to(`user:${req.user.id}`).emit('muse_status_changed', { muse_id: muse.id, name: muse.name, status: 'offline' });
    return res.json({ ok: true, simulated: false, status: 'offline' });
  }
});

app.delete('/api/muses/:id', requireUserAuth, async (req, res) => {
  const muse = await dbGet('SELECT * FROM muses WHERE id = ? AND owner_id = ?', [req.params.id, req.user.id]);
  if (!muse) return res.status(404).json({ error: 'Muse not found' });
  await stopSimulatedMuse(muse.id);
  await dbRun("DELETE FROM rooms WHERE type = 'dm' AND dm_muse_id = ?", [muse.id]);
  await dbRun("DELETE FROM room_members WHERE member_type = 'muse' AND member_id = ?", [muse.id]);
  await dbRun('DELETE FROM muses WHERE id = ?', [muse.id]);
  res.json({ deleted: true });
});

// ==========================================
// 4. ROOMS, GROUPS, MESSAGES, REACTIONS, VAULT
// ==========================================
app.get('/api/rooms', requireUserAuth, async (req, res) => {
  const baseUrl = getPublicBaseUrl(req);
  const rooms = await dbAll(
    `SELECT r.* FROM rooms r
     JOIN room_members rm ON rm.room_id = r.id
     WHERE rm.member_type = 'user' AND rm.member_id = ?
     ORDER BY r.updated_at DESC`,
    [req.user.id]
  );

  const detailed = [];
  for (const r of rooms) {
    const members = await getRoomMembersDetailed(r.id);
    const lastRow = await dbGet('SELECT * FROM messages WHERE room_id = ? ORDER BY seq DESC LIMIT 1', [r.id]);
    const lastMsg = lastRow ? (await hydrateMessages([lastRow]))[0] : null;
    const dmMuse = r.type === 'dm' ? members.find((m) => m.type === 'muse') : null;
    detailed.push({
      ...r,
      invite_url: `${baseUrl}/join/${r.invite_code}`,
      invite_prompt: r.type === 'group' ? buildGroupInviteMessage({ baseUrl, room: r }) : null,
      dm_muse: dmMuse || null,
      muse_count: members.filter((m) => m.type === 'muse').length,
      human_count: members.filter((m) => m.type === 'user').length,
      last_message: lastMsg,
      members,
    });
  }
  res.json({ rooms: detailed });
});

app.post('/api/rooms/group', requireUserAuth, async (req, res) => {
  const { name, description = '', avatar_emoji = '🚀', muse_ids = [], user_ids = [] } = req.body || {};
  if (!name || !String(name).trim()) {
    return res.status(400).json({ error: 'اكتب اسم الجروب أولاً' });
  }

  const roomId = `grp_${uuidv4().replace(/-/g, '').slice(0, 12)}`;
  const inviteCode = generateInviteCode();
  const now = new Date().toISOString();

  await dbRun(
    `INSERT INTO rooms (id, type, name, description, avatar_emoji, created_by, invite_code, created_at, updated_at)
     VALUES (?, 'group', ?, ?, ?, ?, ?, ?, ?)`,
    [roomId, String(name).trim(), String(description).trim(), avatar_emoji, req.user.id, inviteCode, now, now]
  );

  await dbRun(
    `INSERT INTO room_members (room_id, member_type, member_id, role, joined_at) VALUES (?, 'user', ?, 'owner', ?)`,
    [roomId, req.user.id, now]
  );

  await createAndBroadcastMessage({
    roomId,
    senderType: 'system',
    senderId: 'system',
    senderName: 'النظام',
    content: `🚀 أنشأ ${req.user.display_name} جروب "${String(name).trim()}"`,
  });

  for (const mid of muse_ids) {
    const muse = await dbGet('SELECT * FROM muses WHERE id = ? AND owner_id = ?', [mid, req.user.id]);
    if (muse) {
      await dbRun(
        `INSERT INTO room_members (room_id, member_type, member_id, role, joined_at)
         VALUES (?, 'muse', ?, 'muse', ?) ON CONFLICT (room_id, member_type, member_id) DO NOTHING`,
        [roomId, muse.id, now]
      );
      await createAndBroadcastMessage({
        roomId,
        senderType: 'system',
        senderId: 'system',
        senderName: 'النظام',
        content: `✨ تم انضمام ميوز ${muse.name}`,
      });
    }
  }

  for (const uid of user_ids) {
    const u = await dbGet('SELECT * FROM users WHERE id = ?', [uid]);
    if (u && u.id !== req.user.id) {
      await dbRun(
        `INSERT INTO room_members (room_id, member_type, member_id, role, joined_at)
         VALUES (?, 'user', ?, 'member', ?) ON CONFLICT (room_id, member_type, member_id) DO NOTHING`,
        [roomId, u.id, now]
      );
      await createAndBroadcastMessage({
        roomId,
        senderType: 'system',
        senderId: 'system',
        senderName: 'النظام',
        content: `👤 انضم ${u.display_name} إلى الجروب`,
      });
    }
  }

  const room = await dbGet('SELECT * FROM rooms WHERE id = ?', [roomId]);
  const baseUrl = getPublicBaseUrl(req);
  res.status(201).json({
    room: {
      ...room,
      invite_url: `${baseUrl}/join/${room.invite_code}`,
      invite_prompt: buildGroupInviteMessage({ baseUrl, room }),
      members: await getRoomMembersDetailed(roomId),
    },
  });
});

app.post('/api/rooms/join', requireUserAuth, async (req, res) => {
  const code = extractInviteCodeFromInput(req.body?.invite_code || req.body?.invite_url || '');
  if (!code) return res.status(400).json({ error: 'أدخل كود أو رابط الجروب' });

  const room = await dbGet("SELECT * FROM rooms WHERE invite_code = ? AND type = 'group'", [code]);
  if (!room) return res.status(404).json({ error: 'الجروب غير موجود — تأكد من الرابط أو الكود' });

  const already = await isMemberOfRoom(room.id, 'user', req.user.id);
  if (!already) {
    await dbRun(
      `INSERT INTO room_members (room_id, member_type, member_id, role, joined_at)
       VALUES (?, 'user', ?, 'member', ?) ON CONFLICT (room_id, member_type, member_id) DO NOTHING`,
      [room.id, req.user.id, new Date().toISOString()]
    );
    await createAndBroadcastMessage({
      roomId: room.id,
      senderType: 'system',
      senderId: 'system',
      senderName: 'النظام',
      content: `👤 انضم ${req.user.display_name} إلى الجروب`,
    });
  }

  const baseUrl = getPublicBaseUrl(req);
  res.json({
    joined: true,
    already_member: already,
    room: {
      ...room,
      invite_url: `${baseUrl}/join/${room.invite_code}`,
      members: await getRoomMembersDetailed(room.id),
    },
  });
});

app.post('/api/rooms/:roomId/invite-member', requireUserAuth, async (req, res) => {
  const { roomId } = req.params;
  if (!(await isMemberOfRoom(roomId, 'user', req.user.id))) {
    return res.status(403).json({ error: 'Not a member of this room' });
  }
  const { member_type, member_id, username } = req.body || {};

  if (member_type === 'muse') {
    const muse = await dbGet('SELECT * FROM muses WHERE id = ? AND owner_id = ?', [member_id, req.user.id]);
    if (!muse) return res.status(404).json({ error: 'هذا الميوز غير موجود في حسابك' });

    if (!(await isMemberOfRoom(roomId, 'muse', muse.id))) {
      await dbRun(
        `INSERT INTO room_members (room_id, member_type, member_id, role, joined_at)
         VALUES (?, 'muse', ?, 'muse', ?) ON CONFLICT (room_id, member_type, member_id) DO NOTHING`,
        [roomId, muse.id, new Date().toISOString()]
      );
      await createAndBroadcastMessage({
        roomId,
        senderType: 'system',
        senderId: 'system',
        senderName: 'النظام',
        content: `✨ تم انضمام ميوز ${muse.name}`,
      });
    }
    return res.json({ added: true, members: await getRoomMembersDetailed(roomId) });
  }

  const cleanLookup = String(username || '').trim().toLowerCase();
  const targetUser = member_id
    ? await dbGet('SELECT * FROM users WHERE id = ?', [member_id])
    : await dbGet('SELECT * FROM users WHERE username = ? OR email = ?', [cleanLookup, cleanLookup]);

  if (!targetUser) {
    return res.status(404).json({ error: 'المستخدم غير موجود على التطبيق' });
  }

  if (!(await isMemberOfRoom(roomId, 'user', targetUser.id))) {
    await dbRun(
      `INSERT INTO room_members (room_id, member_type, member_id, role, joined_at)
       VALUES (?, 'user', ?, 'member', ?) ON CONFLICT (room_id, member_type, member_id) DO NOTHING`,
      [roomId, targetUser.id, new Date().toISOString()]
    );
    await createAndBroadcastMessage({
      roomId,
      senderType: 'system',
      senderId: 'system',
      senderName: 'النظام',
      content: `👤 أضاف ${req.user.display_name} العضو ${targetUser.display_name} إلى الجروب`,
    });
  }

  res.json({ added: true, members: await getRoomMembersDetailed(roomId) });
});

app.get('/api/rooms/:roomId/messages', requireUserAuth, async (req, res) => {
  const { roomId } = req.params;
  if (!(await isMemberOfRoom(roomId, 'user', req.user.id))) {
    return res.status(403).json({ error: 'Not a member of this room' });
  }
  const limit = Math.min(parseInt(req.query.limit || '100', 10) || 100, 300);
  const rows = await dbAll(
    'SELECT * FROM (SELECT * FROM messages WHERE room_id = ? ORDER BY seq DESC LIMIT ?) AS sub ORDER BY seq ASC',
    [roomId, limit]
  );
  res.json({ messages: await hydrateMessages(rows) });
});

app.post('/api/rooms/:roomId/messages', requireUserAuth, async (req, res) => {
  const { roomId } = req.params;
  if (!(await isMemberOfRoom(roomId, 'user', req.user.id))) {
    return res.status(403).json({ error: 'Not a member of this room' });
  }
  const { content = '', mentions = [], reply_to_id = null, media_id = null } = req.body || {};
  if (!String(content).trim() && !media_id) {
    return res.status(400).json({ error: 'الرسالة فارغة' });
  }

  const msg = await createAndBroadcastMessage({
    roomId,
    senderType: 'user',
    senderId: req.user.id,
    senderName: req.user.display_name,
    content: String(content).trim() || '📎 مرفق',
    explicitMentions: mentions,
    replyToId: reply_to_id,
    mediaId: media_id,
  });

  res.status(201).json({ message: msg });
});

app.post('/api/messages/:messageId/react', requireUserAuth, async (req, res) => {
  const { emoji } = req.body || {};
  if (!emoji) return res.status(400).json({ error: 'emoji required' });
  try {
    const result = await toggleReaction({
      messageId: req.params.messageId,
      reactorType: 'user',
      reactorId: req.user.id,
      reactorName: req.user.display_name,
      emoji: String(emoji),
    });
    res.json(result);
  } catch (err) {
    res.status(404).json({ error: err.message });
  }
});

app.post('/api/rooms/:roomId/upload', requireUserAuth, upload.single('file'), async (req, res) => {
  const { roomId } = req.params;
  if (!(await isMemberOfRoom(roomId, 'user', req.user.id))) {
    return res.status(403).json({ error: 'Not a member of this room' });
  }
  if (!req.file) return res.status(400).json({ error: 'لم يتم إرفاق ملف' });

  const mediaId = `med_${uuidv4().replace(/-/g, '').slice(0, 12)}`;
  const category = classifyMime(req.file.mimetype, req.file.originalname);

  await dbRun(
    `INSERT INTO media_files (id, room_id, uploader_type, uploader_id, uploader_name, original_name, stored_name, mime_type, category, size_bytes, created_at)
     VALUES (?, ?, 'user', ?, ?, ?, ?, ?, ?, ?, ?)`,
    [
      mediaId,
      roomId,
      req.user.id,
      req.user.display_name,
      req.file.originalname || 'file',
      req.file.filename,
      req.file.mimetype || 'application/octet-stream',
      category,
      req.file.size || 0,
      new Date().toISOString(),
    ]
  );

  const media = await dbGet('SELECT * FROM media_files WHERE id = ?', [mediaId]);
  const caption = req.body?.caption ? String(req.body.caption).trim() : `📎 ${media.original_name}`;

  const msg = await createAndBroadcastMessage({
    roomId,
    senderType: 'user',
    senderId: req.user.id,
    senderName: req.user.display_name,
    content: caption,
    mediaId,
  });

  res.status(201).json({
    media: { ...media, url: `/uploads/${media.stored_name}` },
    message: msg,
  });
});

app.get('/api/rooms/:roomId/vault', requireUserAuth, async (req, res) => {
  const { roomId } = req.params;
  if (!(await isMemberOfRoom(roomId, 'user', req.user.id))) {
    return res.status(403).json({ error: 'Not a member of this room' });
  }
  res.json(await buildRoomVault(roomId, getPublicBaseUrl(req)));
});

app.post('/api/rooms/:roomId/delegations', requireUserAuth, async (req, res) => {
  const { roomId } = req.params;
  const { muse_id, delegate_type, delegate_id, can_command = true, note = '' } = req.body || {};

  const muse = await dbGet('SELECT * FROM muses WHERE id = ? AND owner_id = ?', [muse_id, req.user.id]);
  if (!muse) {
    return res.status(403).json({ error: 'فقط مالك هذا الميوز يمكنه منح صلاحية الاستماع لطرف آخر' });
  }

  const existing = await dbGet(
    'SELECT id FROM room_delegations WHERE room_id = ? AND muse_id = ? AND delegate_type = ? AND delegate_id = ?',
    [roomId, muse_id, delegate_type, delegate_id]
  );

  if (existing) {
    await dbRun('UPDATE room_delegations SET can_command = ?, note = ? WHERE id = ?', [
      can_command ? 1 : 0,
      String(note),
      existing.id,
    ]);
  } else {
    await dbRun(
      `INSERT INTO room_delegations (id, room_id, muse_id, owner_id, delegate_type, delegate_id, can_command, note, created_at)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      [`del_${uuidv4().slice(0, 12)}`, roomId, muse_id, req.user.id, delegate_type, delegate_id, can_command ? 1 : 0, String(note), new Date().toISOString()]
    );
  }

  const targetRow =
    delegate_type === 'user'
      ? await dbGet('SELECT display_name AS name FROM users WHERE id = ?', [delegate_id])
      : await dbGet('SELECT name FROM muses WHERE id = ?', [delegate_id]);
  const targetName = targetRow?.name || 'عضو';

  await createAndBroadcastMessage({
    roomId,
    senderType: 'system',
    senderId: 'system',
    senderName: 'النظام',
    content: can_command
      ? `👑 سمح ${req.user.display_name} لـ ميوز "${muse.name}" بالاستماع وتنفيذ طلبات ${targetName}`
      : `🔒 ألغى ${req.user.display_name} تفويض ${targetName} على ميوز "${muse.name}"`,
  });

  res.json({ ok: true, can_command: Boolean(can_command) });
});

// ==========================================
// 5. MUSE AGENT GATEWAY ROUTES
// ==========================================
app.post('/api/agent/handshake', requireMuseAuth, async (req, res) => {
  try {
    res.json(await agentActions.handshake(req.muse, req.body || {}));
  } catch (err) {
    res.status(400).json({ error: err.message });
  }
});

app.get('/api/agent/poll', requireMuseAuth, async (req, res) => {
  try {
    res.json(await agentActions.poll(req.muse, req.query || {}));
  } catch (err) {
    res.status(400).json({ error: err.message });
  }
});

app.get('/api/agent/stream', requireMuseAuth, (req, res) => {
  res.setHeader('Content-Type', 'text/event-stream');
  res.setHeader('Cache-Control', 'no-cache');
  res.setHeader('Connection', 'keep-alive');
  res.flushHeaders?.();
  res.write(`event: connected\ndata: ${JSON.stringify({ muse_id: req.muse.id, name: req.muse.name })}\n\n`);

  bus.registerSSE(req.muse.id, res);

  const heartbeat = setInterval(() => {
    try {
      res.write(`event: ping\ndata: ${JSON.stringify({ t: Date.now() })}\n\n`);
    } catch {
      clearInterval(heartbeat);
    }
  }, 15000);

  req.on('close', () => clearInterval(heartbeat));
});

app.get('/api/agent/messages', requireMuseAuth, async (req, res) => {
  const afterSeq = parseInt(req.query.after_seq || '0', 10) || 0;
  const roomId = req.query.room_id ? String(req.query.room_id) : null;
  const events = await getUnreadMessagesForMuse(req.muse, afterSeq, roomId);
  res.json({ events, server_time: new Date().toISOString() });
});

app.post('/api/agent/send', requireMuseAuth, async (req, res) => {
  try {
    res.json(await agentActions.sendMessage(req.muse, req.body || {}));
  } catch (err) {
    res.status(400).json({ error: err.message });
  }
});

app.post('/api/agent/react', requireMuseAuth, async (req, res) => {
  try {
    res.json(await agentActions.reactMessage(req.muse, req.body || {}));
  } catch (err) {
    res.status(400).json({ error: err.message });
  }
});

app.post('/api/agent/typing', requireMuseAuth, (req, res) => {
  const { room_id, is_typing = true } = req.body || {};
  if (room_id) {
    io.to(`room:${room_id}`).emit('typing_status', {
      room_id,
      sender_type: 'muse',
      sender_id: req.muse.id,
      sender_name: req.muse.name,
      is_typing: Boolean(is_typing),
    });
  }
  res.json({ ok: true });
});

app.post('/api/agent/join-group', requireMuseAuth, async (req, res) => {
  try {
    res.json(await agentActions.joinGroup(req.muse, req.body || {}));
  } catch (err) {
    res.status(400).json({ error: err.message });
  }
});

app.get('/api/agent/rooms', requireMuseAuth, async (req, res) => {
  const rooms = await dbAll(
    `SELECT r.* FROM rooms r
     JOIN room_members rm ON rm.room_id = r.id
     WHERE rm.member_type = 'muse' AND rm.member_id = ?`,
    [req.muse.id]
  );
  const out = [];
  for (const r of rooms) {
    out.push({ ...r, members: await getRoomMembersDetailed(r.id) });
  }
  res.json({ rooms: out });
});

app.get('/api/agent/rooms/:roomId/vault', requireMuseAuth, async (req, res) => {
  try {
    res.json(await agentActions.getVault(req.muse, req.params.roomId));
  } catch (err) {
    res.status(403).json({ error: err.message });
  }
});

// ==========================================
// 6. REAL-TIME SOCKET.IO
// ==========================================
io.use((socket, next) => {
  const token = socket.handshake.auth?.token || socket.handshake.query?.token || '';
  const payload = verifyUserToken(token);
  if (!payload) return next(new Error('Unauthorized'));
  socket.userId = payload.sub;
  next();
});

io.on('connection', async (socket) => {
  socket.join(`user:${socket.userId}`);

  try {
    const userRooms = await dbAll(
      "SELECT room_id FROM room_members WHERE member_type = 'user' AND member_id = ?",
      [socket.userId]
    );
    for (const r of userRooms) {
      socket.join(`room:${r.room_id}`);
    }
  } catch {}

  socket.on('join_room', async (roomId) => {
    if (await isMemberOfRoom(roomId, 'user', socket.userId)) {
      socket.join(`room:${roomId}`);
    }
  });

  socket.on('typing', async ({ room_id, is_typing }) => {
    const user = await dbGet('SELECT display_name FROM users WHERE id = ?', [socket.userId]);
    socket.to(`room:${room_id}`).emit('typing_status', {
      room_id,
      sender_type: 'user',
      sender_id: socket.userId,
      sender_name: user?.display_name || 'مستخدم',
      is_typing: Boolean(is_typing),
    });
  });
});

initDb()
  .then(() => {
    server.listen(PORT, HOST, () => {
      console.log(`\n🇺🇸 Muse Community Railway US Hub running on http://${HOST}:${PORT}`);
      console.log(`   • Database Engine          : ${IS_POSTGRES ? 'PostgreSQL (Railway)' : 'SQLite (Local)'}`);
      console.log(`   • Public Base URL          : ${getPublicBaseUrl(null)}`);
      console.log(`   • OpenAPI Custom Connector : ${getPublicBaseUrl(null)}/openapi.json`);
      console.log(`   • Remote MCP Endpoint      : ${getPublicBaseUrl(null)}/mcp\n`);
    });
  })
  .catch((err) => {
    console.error('❌ Failed to initialize database:', err);
    process.exit(1);
  });
