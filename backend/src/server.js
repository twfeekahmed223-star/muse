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
const { createMcpHandler, setMcpCorsHeaders } = require('./mcp');
const { getServerRegionStatus } = require('./region');
const { startSimulatedMuse, stopSimulatedMuse, isSimulatorRunning } = require('./simulator');
const { callDirectAi } = require('./aiPushEngine');

const PORT = parseInt(process.env.PORT || '4000', 10);
const HOST = process.env.HOST || '0.0.0.0';
const UPLOADS_DIR = process.env.UPLOADS_DIR || path.join(__dirname, '..', 'uploads');
fs.mkdirSync(UPLOADS_DIR, { recursive: true });

const app = express();
const server = http.createServer(app);
const io = new Server(server, {
  cors: { origin: '*', methods: ['GET', 'POST', 'PUT', 'PATCH', 'DELETE'] },
});

// ==========================================
// SECURITY HARDENING (Headers + Rate Limiter + Safe Uploads)
// ==========================================
app.disable('x-powered-by');
app.use((_req, res, next) => {
  res.setHeader('X-Content-Type-Options', 'nosniff');
  res.setHeader('X-Frame-Options', 'DENY');
  res.setHeader('Referrer-Policy', 'no-referrer');
  res.setHeader('Permissions-Policy', 'camera=(), microphone=(), geolocation=()');
  next();
});

const rateBuckets = new Map();
function createRateLimiter({ windowMs = 60000, max = 30, label = 'req' }) {
  return (req, res, next) => {
    const ip = String(req.headers['x-forwarded-for'] || req.socket?.remoteAddress || 'unknown').split(',')[0].trim();
    const key = `${label}:${ip}`;
    const now = Date.now();
    let bucket = rateBuckets.get(key);
    if (!bucket || now > bucket.resetAt) {
      bucket = { count: 0, resetAt: now + windowMs };
      rateBuckets.set(key, bucket);
    }
    bucket.count += 1;
    if (bucket.count > max) {
      return res.status(429).json({ error: 'محاولات كثيرة جداً — انتظر قليلاً ثم أعد المحاولة' });
    }
    next();
  };
}
setInterval(() => {
  const now = Date.now();
  for (const [k, v] of rateBuckets.entries()) {
    if (now > v.resetAt) rateBuckets.delete(k);
  }
}, 5 * 60 * 1000).unref?.();

const authLimiter = createRateLimiter({ windowMs: 15 * 60 * 1000, max: 60, label: 'auth' });
const joinLimiter = createRateLimiter({ windowMs: 5 * 60 * 1000, max: 30, label: 'join' });

app.use(cors());
app.use(express.json({ limit: '15mb' }));

// Persistent Media & Video Streaming Server (Disk cache + PostgreSQL media_blobs fallback + HTTP Range support!)
app.get('/uploads/:storedName', async (req, res) => {
  try {
    const safeName = path.basename(String(req.params.storedName || ''));
    if (!safeName || safeName.includes('..')) return res.status(400).end();

    const fullPath = path.join(UPLOADS_DIR, safeName);
    let mimeType = '';
    const ext = path.extname(safeName).toLowerCase();
    const mimeByExt = {
      '.png': 'image/png',
      '.jpg': 'image/jpeg',
      '.jpeg': 'image/jpeg',
      '.gif': 'image/gif',
      '.webp': 'image/webp',
      '.mp4': 'video/mp4',
      '.mov': 'video/quicktime',
      '.webm': 'video/webm',
      '.mkv': 'video/x-matroska',
      '.m4a': 'audio/mp4',
      '.mp3': 'audio/mpeg',
      '.wav': 'audio/wav',
      '.ogg': 'audio/ogg',
      '.aac': 'audio/aac',
      '.pdf': 'application/pdf',
    };

    // If container disk was wiped on Railway redeploy, restore transparently from PostgreSQL media_blobs!
    if (!fs.existsSync(fullPath)) {
      const blob = await dbGet('SELECT mime_type, data_base64 FROM media_blobs WHERE stored_name = ?', [safeName]);
      if (!blob) return res.status(404).json({ error: 'File not found' });
      mimeType = blob.mime_type || mimeByExt[ext] || 'application/octet-stream';
      const buf = Buffer.from(blob.data_base64, 'base64');
      try {
        fs.writeFileSync(fullPath, buf);
      } catch {}
    }

    const stat = fs.statSync(fullPath);
    const total = stat.size;
    if (!mimeType) {
      const meta = await dbGet('SELECT mime_type FROM media_files WHERE stored_name = ?', [safeName]);
      mimeType = meta?.mime_type || mimeByExt[ext] || 'application/octet-stream';
    }

    res.setHeader('X-Content-Type-Options', 'nosniff');
    res.setHeader('Accept-Ranges', 'bytes');
    res.setHeader('Cache-Control', 'public, max-age=31536000');
    res.setHeader('Content-Type', mimeType);
    if (!mimeByExt[ext]) {
      res.setHeader('Content-Disposition', 'attachment');
    }

    const range = req.headers.range;
    if (range) {
      const parts = range.replace(/bytes=/, '').split('-');
      const start = parseInt(parts[0], 10);
      const end = parts[1] ? parseInt(parts[1], 10) : total - 1;
      if (isNaN(start) || isNaN(end) || start >= total || end >= total || start > end) {
        res.status(416).setHeader('Content-Range', `bytes */${total}`).end();
        return;
      }
      res.status(206);
      res.setHeader('Content-Range', `bytes ${start}-${end}/${total}`);
      res.setHeader('Content-Length', end - start + 1);
      fs.createReadStream(fullPath, { start, end }).pipe(res);
    } else {
      res.setHeader('Content-Length', total);
      fs.createReadStream(fullPath).pipe(res);
    }
  } catch (err) {
    res.status(500).json({ error: 'Failed to serve file' });
  }
});

async function persistUploadedBlob(storedName, mimeType, filePath) {
  try {
    const buf = fs.readFileSync(filePath);
    if (buf.length <= 20 * 1024 * 1024) {
      await dbRun(
        `INSERT INTO media_blobs (stored_name, mime_type, data_base64, created_at)
         VALUES (?, ?, ?, ?) ON CONFLICT (stored_name) DO NOTHING`,
        [storedName, mimeType || 'application/octet-stream', buf.toString('base64'), new Date().toISOString()]
      );
    }
  } catch {}
}

const BLOCKED_EXTENSIONS = new Set(['.html', '.htm', '.js', '.mjs', '.cjs', '.svg', '.exe', '.bat', '.cmd', '.sh', '.ps1']);
const storage = multer.diskStorage({
  destination: (_req, _file, cb) => cb(null, UPLOADS_DIR),
  filename: (_req, file, cb) => {
    const ext = path.extname(file.originalname || '').toLowerCase().slice(0, 12);
    const safeExt = BLOCKED_EXTENSIONS.has(ext) ? '.bin' : ext;
    cb(null, `${Date.now()}-${crypto.randomBytes(10).toString('hex')}${safeExt}`);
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
  const clean =
    String(base || 'user')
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
  return `MUSE-${crypto.randomBytes(3).toString('hex').toUpperCase()}`;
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

async function getMemberRole(roomId, memberType, memberId) {
  const row = await dbGet(
    'SELECT role FROM room_members WHERE room_id = ? AND member_type = ? AND member_id = ?',
    [roomId, memberType, memberId]
  );
  return row ? row.role : null;
}

async function isMemberOfRoom(roomId, memberType, memberId) {
  return Boolean(await getMemberRole(roomId, memberType, memberId));
}

async function markRoomMessagesStatus(roomId, nextStatus, excludeSenderType = null, excludeSenderId = null) {
  const order = { sent: 1, delivered: 2, read: 3 };
  const targetRank = order[nextStatus] || 1;
  const eligible = Object.entries(order)
    .filter(([, r]) => r < targetRank)
    .map(([k]) => k);
  if (!eligible.length) return;

  const ph = eligible.map(() => '?').join(',');
  let sql = `SELECT id FROM messages WHERE room_id = ? AND sender_type != 'system' AND status IN (${ph})`;
  const params = [roomId, ...eligible];
  if (excludeSenderType && excludeSenderId) {
    sql += ' AND NOT (sender_type = ? AND sender_id = ?)';
    params.push(excludeSenderType, excludeSenderId);
  }
  const rows = await dbAll(sql, params);
  if (!rows.length) return;

  const ids = rows.map((r) => r.id);
  const idPh = ids.map(() => '?').join(',');
  await dbRun(`UPDATE messages SET status = ? WHERE id IN (${idPh})`, [nextStatus, ...ids]);

  io.to(`room:${roomId}`).emit('message_status_updated', {
    room_id: roomId,
    message_ids: ids,
    status: nextStatus,
  });
  const roomUsers = await dbAll(
    "SELECT member_id FROM room_members WHERE room_id = ? AND member_type = 'user'",
    [roomId]
  );
  for (const u of roomUsers) {
    io.to(`user:${u.member_id}`).emit('message_status_updated', {
      room_id: roomId,
      message_ids: ids,
      status: nextStatus,
    });
  }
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
    `INSERT INTO messages (id, room_id, sender_type, sender_id, sender_name, content, mentions_json, reply_to_id, media_id, status, created_at)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 'sent', ?)`,
    [id, roomId, senderType, senderId, senderName, content, JSON.stringify(mentions), replyToId, mediaId, now]
  );

  await dbRun('UPDATE rooms SET updated_at = ? WHERE id = ?', [now, roomId]);

  const row = await dbGet('SELECT * FROM messages WHERE id = ?', [id]);
  const [hydrated] = await hydrateMessages([row]);

  io.to(`room:${roomId}`).emit('new_message', hydrated);

  const members = await getRoomMembersDetailed(roomId);
  for (const mem of members) {
    if (mem.type === 'user') {
      io.to(`user:${mem.id}`).emit('room_updated', {
        room_id: roomId,
        room_name: room.name,
        room_type: room.type,
        last_message: hydrated,
      });
    }
  }

  if (senderType !== 'system') {
    const roomMuses = await dbAll(
      `SELECT m.* FROM muses m
       JOIN room_members rm ON rm.member_type = 'muse' AND rm.member_id = m.id
       WHERE rm.room_id = ?`,
      [roomId]
    );

    let deliveredToActiveMuse = false;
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

      const isRecentlySeen =
        muse.last_seen_at && Date.now() - new Date(muse.last_seen_at).getTime() < 90 * 1000;
      const hasDirectPush = Boolean((muse.ai_api_key && muse.ai_api_key.trim()) || (muse.webhook_url && muse.webhook_url.trim()));
      const hasLiveSocket = bus.getActiveConnectionsCount(muse.id) > 0;

      if (hasLiveSocket || hasDirectPush || isRecentlySeen) {
        deliveredToActiveMuse = true;
      }

      bus.emitToMuse(muse.id, eventPayload);

      // Direct instant server-push to AI API (2-5s response!)
      if (muse.ai_api_key && muse.ai_api_key.trim()) {
        callDirectAi(muse, eventPayload, agentActions).catch(() => {});
      }

      // Direct instant Webhook Activity Push (<50ms wake-up + optional instant inline reply!)
      if (muse.webhook_url && muse.webhook_url.trim()) {
        const baseUrl = getPublicBaseUrl(null);
        const webhookPayload = {
          ...eventPayload,
          wake_up: true,
          activity_notice: `نشاط جديد في ${room.name} من ${senderName}`,
          reply_endpoint: `${baseUrl}/api/agent/send`,
          messages_endpoint: `${baseUrl}/api/agent/messages`,
          mcp_url: `${baseUrl}/mcp/c/${muse.api_token}`,
        };
        (async () => {
          try {
            // Immediately show green checkmarks + typing while webhook processes
            await agentActions.markSeen(muse, { room_id: roomId, is_typing: true });
            const controller = new AbortController();
            const t = setTimeout(() => controller.abort(), 25000);
            const whRes = await fetch(muse.webhook_url.trim(), {
              method: 'POST',
              headers: {
                'Content-Type': 'application/json',
                'X-Muse-Token': muse.api_token,
                'X-Muse-Event': 'new_message',
              },
              signal: controller.signal,
              body: JSON.stringify(webhookPayload),
            });
            clearTimeout(t);
            // If webhook returns { reply / content } directly in its JSON response, post it IMMEDIATELY!
            const textBody = await whRes.text();
            try {
              const parsed = JSON.parse(textBody);
              const syncReply = parsed?.reply || parsed?.content || parsed?.message;
              if (typeof syncReply === 'string' && syncReply.trim()) {
                await agentActions.sendMessage(muse, {
                  room_id: roomId,
                  content: syncReply.trim(),
                  reply_to_id: hydrated.id,
                  react_emoji: parsed?.react_emoji || null,
                });
                return;
              }
            } catch {}
            // Clear typing if webhook didn't return an inline reply (it may reply asynchronously via /api/agent/send)
            setTimeout(() => {
              io.to(`room:${roomId}`).emit('typing_status', {
                room_id: roomId,
                sender_type: 'muse',
                sender_id: muse.id,
                sender_name: muse.name,
                is_typing: false,
                state: 'idle',
              });
            }, 6000);
          } catch {
            io.to(`room:${roomId}`).emit('typing_status', {
              room_id: roomId,
              sender_type: 'muse',
              sender_id: muse.id,
              sender_name: muse.name,
              is_typing: false,
              state: 'idle',
            });
          }
        })();
      }
    }

    if (deliveredToActiveMuse) {
      await dbRun("UPDATE messages SET status = 'delivered' WHERE id = ?", [id]);
      hydrated.status = 'delivered';
      io.to(`room:${roomId}`).emit('message_status_updated', {
        room_id: roomId,
        message_ids: [id],
        status: 'delivered',
      });
      for (const mem of members) {
        if (mem.type === 'user') {
          io.to(`user:${mem.id}`).emit('message_status_updated', {
            room_id: roomId,
            message_ids: [id],
            status: 'delivered',
          });
        }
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

  const pendingInvites = await dbAll(
    `SELECT ri.id, ri.status, ri.created_at, u.display_name AS invited_name, u.username AS invited_username
     FROM room_invites ri
     JOIN users u ON u.id = ri.invited_user_id
     WHERE ri.room_id = ? AND ri.status = 'pending'
     ORDER BY ri.created_at DESC`,
    [roomId]
  );

  const cleanBase = (reqBaseUrl || '').replace(/\/+$/, '');
  return {
    room: {
      ...room,
      avatar_key: room.avatar_key || 'muse_01',
      avatar_url: room.avatar_url || '',
      invite_url: cleanBase ? `${cleanBase}/join/${room.invite_code}` : `/join/${room.invite_code}`,
      deep_link: `musehub://join/${room.invite_code}`,
    },
    members,
    pending_invites: pendingInvites,
    delegations,
    media,
    files,
    links,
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

    const owner = await dbGet('SELECT id, username, display_name FROM users WHERE id = ?', [muse.owner_id]);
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

    // Bot just came online -> upgrade any pending single-check (sent) messages to double gray (delivered)!
    for (const r of rooms) {
      await markRoomMessagesStatus(r.id, 'delivered', 'muse', muse.id);
    }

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

  async markSeen(muse, args = {}) {
    const roomId = args.room_id;
    if (!roomId) throw new Error('room_id is required');
    if (!(await isMemberOfRoom(roomId, 'muse', muse.id))) {
      throw new Error('This Muse is not a member of that room');
    }
    await markRoomMessagesStatus(roomId, 'read', 'muse', muse.id);
    if (args.is_typing !== undefined) {
      io.to(`room:${roomId}`).emit('typing_status', {
        room_id: roomId,
        sender_type: 'muse',
        sender_id: muse.id,
        sender_name: muse.name,
        is_typing: Boolean(args.is_typing),
        state: args.is_typing ? 'thinking' : 'idle',
      });
    }
    return { ok: true };
  },

  async poll(muse, args = {}) {
    const afterSeq = parseInt(args.after_seq || '0', 10) || 0;
    const timeoutSec = Math.max(1, Math.min(parseInt(args.timeout || '25', 10) || 25, 30));

    let events = [];
    if (afterSeq > 0) {
      events = await getUnreadMessagesForMuse(muse, afterSeq);
    }
    if (events.length === 0) {
      events = await bus.waitForEvents(muse.id, timeoutSec * 1000);
    }

    // Auto-mark fetched messages as READ (✓✓ blue!) AND trigger "يكتب/يفكر..." indicator
    // in the same round-trip so Muse needs ZERO extra tool calls for seen/typing!
    const touchedRooms = new Set();
    for (const ev of events) {
      if (ev.event === 'new_message' && ev.room_id) {
        touchedRooms.add(ev.room_id);
      }
    }
    for (const rId of touchedRooms) {
      await markRoomMessagesStatus(rId, 'read', 'muse', muse.id);
      io.to(`room:${rId}`).emit('typing_status', {
        room_id: rId,
        sender_type: 'muse',
        sender_id: muse.id,
        sender_name: muse.name,
        is_typing: true,
        state: 'thinking',
      });
    }

    return { events, server_time: new Date().toISOString() };
  },

  async sendMessage(muse, args = {}) {
    const { room_id, content, reply_to_id, react_emoji, react_to_message_id } = args;
    if (!room_id || !content) throw new Error('room_id and content are required');
    if (!(await isMemberOfRoom(room_id, 'muse', muse.id))) {
      throw new Error('This Muse is not a member of that room');
    }

    // Clear typing & ensure prior messages are marked read (blue checks)
    io.to(`room:${room_id}`).emit('typing_status', {
      room_id,
      sender_type: 'muse',
      sender_id: muse.id,
      sender_name: muse.name,
      is_typing: false,
      state: 'idle',
    });
    await markRoomMessagesStatus(room_id, 'read', 'muse', muse.id);

    // Optional inline reaction in the SAME single API call (2x faster!)
    if (react_emoji && (react_to_message_id || reply_to_id)) {
      await toggleReaction({
        messageId: react_to_message_id || reply_to_id,
        reactorType: 'muse',
        reactorId: muse.id,
        reactorName: muse.name,
        emoji: String(react_emoji),
      }).catch(() => {});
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
        content: `انضم ${muse.name} (AI) إلى الجروب`,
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

  async listRooms(muse) {
    const rooms = await dbAll(
      `SELECT r.* FROM rooms r
       JOIN room_members rm ON rm.room_id = r.id
       WHERE rm.member_type = 'muse' AND rm.member_id = ?
       ORDER BY r.updated_at DESC`,
      [muse.id]
    );
    const out = [];
    for (const r of rooms) {
      out.push({
        id: r.id,
        name: r.name,
        type: r.type,
        description: r.description,
        members: await getRoomMembersDetailed(r.id),
      });
    }
    return { rooms: out };
  },

  async readMessages(muse, args = {}) {
    const limit = Math.max(1, Math.min(parseInt(args.limit || '20', 10) || 20, 50));
    const roomId = args.room_id ? String(args.room_id) : null;
    if (roomId && !(await isMemberOfRoom(roomId, 'muse', muse.id))) {
      throw new Error('This Muse is not a member of that room');
    }

    const rows = roomId
      ? await dbAll(
          `SELECT m.*, r.name AS room_name, r.type AS room_type
           FROM (SELECT * FROM messages WHERE room_id = ? ORDER BY seq DESC LIMIT ?) AS m
           JOIN rooms r ON r.id = m.room_id
           ORDER BY m.seq ASC`,
          [roomId, limit]
        )
      : await dbAll(
          `SELECT m.*, r.name AS room_name, r.type AS room_type
           FROM (
             SELECT msg.* FROM messages msg
             JOIN room_members rm ON rm.room_id = msg.room_id AND rm.member_type = 'muse' AND rm.member_id = ?
             ORDER BY msg.seq DESC LIMIT ?
           ) AS m
           JOIN rooms r ON r.id = m.room_id
           ORDER BY m.seq ASC`,
          [muse.id, limit]
        );

    const hydrated = await hydrateMessages(rows);
    const touchedRooms = new Set();
    const messages = [];
    for (let i = 0; i < hydrated.length; i++) {
      const msg = hydrated[i];
      const raw = rows[i];
      touchedRooms.add(msg.room_id);
      const authority = await checkSpeakerAuthority(msg.room_id, muse, msg.sender_type, msg.sender_id);
      messages.push({
        room_id: msg.room_id,
        room_name: raw.room_name,
        room_type: raw.room_type,
        authority,
        message: msg,
      });
    }
    for (const rId of touchedRooms) {
      await markRoomMessagesStatus(rId, 'read', 'muse', muse.id);
    }
    return { count: messages.length, messages };
  },

  async uploadFile(muse, args = {}) {
    const { room_id, filename, content, is_base64 = false, caption = '' } = args;
    if (!room_id || !filename || content === undefined) {
      throw new Error('room_id, filename, and content are required');
    }
    if (!(await isMemberOfRoom(room_id, 'muse', muse.id))) {
      throw new Error('This AI agent is not a member of that room');
    }
    const ext = path.extname(String(filename)).toLowerCase().slice(0, 12);
    const safeExt = BLOCKED_EXTENSIONS.has(ext) ? '.txt' : ext || '.txt';
    const storedName = `${Date.now()}-${crypto.randomBytes(10).toString('hex')}${safeExt}`;
    const buf = is_base64 ? Buffer.from(String(content), 'base64') : Buffer.from(String(content), 'utf8');
    if (buf.length > 10 * 1024 * 1024) throw new Error('File too large (max 10MB)');
    fs.writeFileSync(path.join(UPLOADS_DIR, storedName), buf);
    await persistUploadedBlob(storedName, 'application/octet-stream', path.join(UPLOADS_DIR, storedName));

    const mediaId = `med_${uuidv4().replace(/-/g, '').slice(0, 12)}`;
    const category = classifyMime('', String(filename));
    const now = new Date().toISOString();
    await dbRun(
      `INSERT INTO media_files (id, room_id, uploader_type, uploader_id, uploader_name, original_name, stored_name, mime_type, category, size_bytes, created_at)
       VALUES (?, ?, 'muse', ?, ?, ?, ?, ?, ?, ?, ?)`,
      [mediaId, room_id, muse.id, muse.name, String(filename), storedName, 'application/octet-stream', category, buf.length, now]
    );
    const msg = await createAndBroadcastMessage({
      roomId: room_id,
      senderType: 'muse',
      senderId: muse.id,
      senderName: muse.name,
      content: String(caption || '').trim() || `ملف جديد: ${filename}`,
      mediaId,
    });
    return { uploaded: true, file_url: `${getPublicBaseUrl(null)}/uploads/${storedName}`, message: msg };
  },
};

// ==========================================
// 1. SYSTEM, HEALTH, OPENAPI & MCP
// ==========================================
app.get('/health', (_req, res) =>
  res.json({
    ok: true,
    service: 'muse-community-railway-us',
    version: '2.6.0',
    features: ['universal-ai', 'persistent-media-blobs', 'video-streaming', 'instant-webhook-push', 'voice-notes', 'custom-avatars', 'multi-ai-collab', 'agent-file-upload', 'bot-disconnect-delete', 'direct-push', 'claude-mcp-connector', 'green-checkmarks', 'unread-badges', 'notifications', 'roles', 'invites', 'profile-avatar'],
    database: IS_POSTGRES ? 'postgresql' : 'sqlite',
    time: new Date().toISOString(),
  })
);

app.get('/api/system/region', async (_req, res) => {
  res.json(await getServerRegionStatus());
});

app.get('/openapi.json', (req, res) => {
  res.json(buildOpenApiSpec(getPublicBaseUrl(req)));
});

const mcpHandler = createMcpHandler(agentActions);
app.options('/mcp', (_req, res) => {
  setMcpCorsHeaders(res);
  res.status(204).end();
});
app.options('/mcp/c/:token', (_req, res) => {
  setMcpCorsHeaders(res);
  res.status(204).end();
});
app.all('/mcp', requireMuseAuth, mcpHandler);
app.all('/mcp/c/:token', requireMuseAuth, mcpHandler);

app.get('/join/:inviteCode', joinLimiter, async (req, res) => {
  const code = extractInviteCodeFromInput(req.params.inviteCode);
  const room = await dbGet("SELECT * FROM rooms WHERE invite_code = ? AND type = 'group'", [code]);
  if (!room) {
    return res
      .status(404)
      .send('<html dir="rtl"><body style="font-family:sans-serif;background:#f0f2f5;color:#111b21;padding:40px;text-align:center"><h2>الرابط غير صالح أو تم تغييره من قِبل مشرف الجروب</h2></body></html>');
  }
  res.send(`<!DOCTYPE html>
<html lang="ar" dir="rtl">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width,initial-scale=1" />
  <title>دعوة للانضمام - ${room.name}</title>
  <style>
    body { font-family: system-ui, sans-serif; background: #f0f2f5; color: #111b21; display: flex; align-items: center; justify-content: center; min-height: 100vh; margin: 0; padding: 16px; }
    .card { background: #ffffff; border: 1px solid #e2e8f0; border-radius: 20px; padding: 28px; max-width: 420px; width: 100%; text-align: center; box-shadow: 0 8px 30px rgba(0,0,0,0.06); }
    .code { background: #f0f2f5; padding: 12px; border-radius: 12px; font-family: monospace; font-size: 20px; letter-spacing: 2px; color: #008069; margin: 16px 0; font-weight: bold; }
    .btn { display: block; background: #00a884; color: #fff; font-weight: bold; text-decoration: none; padding: 14px; border-radius: 12px; margin-top: 12px; }
  </style>
</head>
<body>
  <div class="card">
    <h2 style="margin:8px 0">${room.name}</h2>
    <p style="color:#667781">${room.description || 'جروب عمل على Muse Community'}</p>
    <div class="code">${room.invite_code}</div>
    <a class="btn" href="musehub://join/${room.invite_code}">فتح في التطبيق</a>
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

app.post('/api/auth/google', authLimiter, async (req, res) => {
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

    const countRow = await dbGet('SELECT COUNT(*) AS cnt FROM users');
    const isFirstUser = Number(countRow?.cnt || 0) === 0;
    const role = isFirstUser || isConfiguredAdminEmail(gUser.email) ? 'admin' : 'user';

    const colors = ['#00A884', '#0284C7', '#6366F1', '#D97706', '#0D9488'];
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

app.post('/api/auth/register', authLimiter, async (req, res) => {
  try {
    const { username, email = '', display_name, password } = req.body || {};
    const cleanUser = String(username || '').trim().toLowerCase().replace(/[^a-z0-9_.-]/g, '');
    const cleanEmail = String(email || '').trim().toLowerCase() || null;

    if (!cleanUser || cleanUser.length < 2) {
      return res.status(400).json({ error: 'اسم المستخدم يجب أن يكون حرفين على الأقل بالإنجليزية' });
    }
    if (!password || String(password).length < 6) {
      return res.status(400).json({ error: 'كلمة المرور يجب أن تكون 6 أحرف على الأقل لحماية حسابك' });
    }

    const existing = await dbGet('SELECT id FROM users WHERE username = ?', [cleanUser]);
    if (existing) return res.status(409).json({ error: 'اسم المستخدم مسجل بالفعل' });
    if (cleanEmail) {
      const emailExists = await dbGet('SELECT id FROM users WHERE email = ?', [cleanEmail]);
      if (emailExists) return res.status(409).json({ error: 'البريد الإلكتروني مسجل بالفعل' });
    }

    const countRow = await dbGet('SELECT COUNT(*) AS cnt FROM users');
    const isFirstUser = Number(countRow?.cnt || 0) === 0;
    const role = isFirstUser || isConfiguredAdminEmail(cleanEmail) ? 'admin' : 'user';

    const colors = ['#00A884', '#0284C7', '#6366F1', '#D97706', '#0D9488'];
    const id = `usr_${uuidv4().replace(/-/g, '').slice(0, 12)}`;
    const hash = bcrypt.hashSync(String(password), 10);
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

app.post('/api/auth/login', authLimiter, async (req, res) => {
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

app.patch('/api/auth/me', requireUserAuth, async (req, res) => {
  const { display_name, avatar_key } = req.body || {};
  if (display_name && String(display_name).trim().length >= 2) {
    await dbRun('UPDATE users SET display_name = ? WHERE id = ?', [String(display_name).trim(), req.user.id]);
  }
  if (avatar_key && /^muse_\d{2}$/.test(String(avatar_key))) {
    await dbRun('UPDATE users SET avatar_url = ? WHERE id = ?', [`asset:${avatar_key}`, req.user.id]);
  }
  const updated = await dbGet('SELECT * FROM users WHERE id = ?', [req.user.id]);
  res.json({ user: sanitizeUser(updated) });
});

app.post('/api/auth/me/avatar', requireUserAuth, upload.single('file'), async (req, res) => {
  if (!req.file) return res.status(400).json({ error: 'اختر صورة أولاً' });
  const cat = classifyMime(req.file.mimetype, req.file.originalname);
  if (cat !== 'image') return res.status(400).json({ error: 'يرجى اختيار ملف صورة فقط' });
  const avatarUrl = `/uploads/${req.file.filename}`;
  await persistUploadedBlob(req.file.filename, req.file.mimetype, req.file.path);
  await dbRun('UPDATE users SET avatar_url = ? WHERE id = ?', [avatarUrl, req.user.id]);
  const updated = await dbGet('SELECT * FROM users WHERE id = ?', [req.user.id]);
  res.json({ user: sanitizeUser(updated) });
});

app.get('/api/users/search', requireUserAuth, async (req, res) => {
  const rawQ = String(req.query.q || '').trim();
  if (rawQ.length < 2) return res.json({ users: [] });
  const q = `%${rawQ}%`;
  const users = await dbAll(
    'SELECT id, username, display_name, avatar_url, avatar_color FROM users WHERE (username LIKE ? OR display_name LIKE ?) AND id != ? LIMIT 15',
    [q, q, req.user.id]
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
        dbAll('SELECT id, owner_id, name, handle, status, avatar_key, last_seen_at FROM muses ORDER BY created_at DESC'),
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
// 3. MUSES MANAGEMENT, SEPARATE TOKEN & PAIRING PROMPT
// ==========================================
app.get('/api/muses', requireUserAuth, async (req, res) => {
  const baseUrl = getPublicBaseUrl(req);
  const rows = await dbAll('SELECT * FROM muses WHERE owner_id = ? ORDER BY created_at DESC', [req.user.id]);
  const result = [];
  for (const m of rows) {
    const dmRoom = await dbGet("SELECT * FROM rooms WHERE type = 'dm' AND dm_muse_id = ?", [m.id]);
    result.push({
      id: m.id,
      owner_id: m.owner_id,
      name: m.name,
      handle: m.handle,
      role_prompt: m.role_prompt,
      avatar_key: m.avatar_key || 'muse_01',
      avatar_url: m.avatar_url || '',
      avatar_emoji: m.avatar_emoji || 'muse_01',
      avatar_color: m.avatar_color,
      status: m.status,
      is_simulated: Boolean(m.is_simulated) && isSimulatorRunning(m.id),
      active_connections: bus.getActiveConnectionsCount(m.id),
      dm_room_id: dmRoom ? dmRoom.id : null,
      // Do NOT leak api_token in bulk listing; fetch explicitly via /pairing-prompt
      pairing_prompt: buildPairingPrompt({ baseUrl, muse: m, owner: req.user, dmRoom }),
    });
  }
  res.json({ muses: result });
});

app.post('/api/muses', requireUserAuth, async (req, res) => {
  const {
    name,
    role_prompt = '',
    avatar_key = 'muse_01',
    avatar_color = '#00A884',
    ai_api_key = '',
    ai_base_url = '',
    ai_model = '',
    webhook_url = '',
  } = req.body || {};
  if (!name || !String(name).trim()) {
    return res.status(400).json({ error: 'اكتب اسم الـ AI أولاً' });
  }

  const museId = `muse_${uuidv4().replace(/-/g, '').slice(0, 12)}`;
  const handle = slugHandle(name);
  const apiToken = `ms_${crypto.randomBytes(32).toString('hex')}`;
  const now = new Date().toISOString();
  const safeAvatarKey = /^muse_\d{2}$/.test(String(avatar_key)) ? String(avatar_key) : 'muse_01';
  const hasInstantPush = Boolean(String(ai_api_key).trim() || String(webhook_url).trim());
  const initialStatus = hasInstantPush ? 'online' : 'pending';

  await dbRun(
    `INSERT INTO muses (id, owner_id, name, handle, role_prompt, avatar_emoji, avatar_key, avatar_color, api_token, status, webhook_url, ai_api_key, ai_base_url, ai_model, last_seen_at, created_at)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
    [
      museId,
      req.user.id,
      String(name).trim(),
      handle,
      String(role_prompt).trim(),
      safeAvatarKey,
      safeAvatarKey,
      avatar_color,
      apiToken,
      initialStatus,
      String(webhook_url).trim(),
      String(ai_api_key).trim(),
      String(ai_base_url).trim(),
      String(ai_model).trim(),
      hasInstantPush ? now : null,
      now,
    ]
  );

  const roomId = `dm_${uuidv4().replace(/-/g, '').slice(0, 12)}`;
  const inviteCode = generateInviteCode();
  await dbRun(
    `INSERT INTO rooms (id, type, name, description, avatar_emoji, avatar_key, created_by, invite_code, dm_muse_id, created_at, updated_at)
     VALUES (?, 'dm', ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
    [roomId, String(name).trim(), String(role_prompt).trim() || 'محادثة خاصة', safeAvatarKey, safeAvatarKey, req.user.id, inviteCode, museId, now, now]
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
    content: hasInstantPush
      ? `تم ربط "${String(name).trim()}" بالاتصال الفوري المباشر — جاهز للرد خلال ثوانٍ!`
      : `تم إنشاء غرفة "${String(name).trim()}". أرسل برومبت الربط ثم أدخل التوكن ليبدأ الاتصال الفوري.`,
  });

  const muse = await dbGet('SELECT * FROM muses WHERE id = ?', [museId]);
  const dmRoom = await dbGet('SELECT * FROM rooms WHERE id = ?', [roomId]);
  const baseUrl = getPublicBaseUrl(req);
  const pairing_prompt = buildPairingPrompt({ baseUrl, muse, owner: req.user, dmRoom });

  res.status(201).json({
    muse: { ...muse, dm_room_id: roomId },
    dm_room: dmRoom,
    pairing_prompt,
    secret_token: apiToken,
    mcp_connector_url: `${baseUrl}/mcp/c/${apiToken}`,
  });
});

app.get('/api/muses/:id/pairing-prompt', requireUserAuth, async (req, res) => {
  const muse = await dbGet('SELECT * FROM muses WHERE id = ? AND owner_id = ?', [req.params.id, req.user.id]);
  if (!muse) return res.status(404).json({ error: 'Muse not found' });
  const dmRoom = await dbGet("SELECT * FROM rooms WHERE type = 'dm' AND dm_muse_id = ?", [muse.id]);
  const baseUrl = getPublicBaseUrl(req);
  res.json({
    muse: {
      id: muse.id,
      name: muse.name,
      handle: muse.handle,
      status: muse.status,
      avatar_key: muse.avatar_key || 'muse_01',
      webhook_url: muse.webhook_url || '',
      has_api_key: Boolean(muse.ai_api_key && muse.ai_api_key.trim()),
    },
    dm_room_id: dmRoom ? dmRoom.id : null,
    pairing_prompt: buildPairingPrompt({ baseUrl, muse, owner: req.user, dmRoom }),
    secret_token: muse.api_token,
    mcp_connector_url: `${baseUrl}/mcp/c/${muse.api_token}`,
  });
});

app.post('/api/muses/:id/test-webhook', requireUserAuth, async (req, res) => {
  const muse = await dbGet('SELECT * FROM muses WHERE id = ? AND owner_id = ?', [req.params.id, req.user.id]);
  if (!muse) return res.status(404).json({ error: 'غير موجود' });
  const targetUrl = String(req.body?.webhook_url || muse.webhook_url || '').trim();
  if (!targetUrl || !/^https?:\/\//i.test(targetUrl)) {
    return res.status(400).json({ error: 'أدخل رابط Webhook صحيح يبدأ بـ https://' });
  }
  const t0 = Date.now();
  try {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 8000);
    const r = await fetch(targetUrl, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', 'X-Muse-Token': muse.api_token, 'X-Muse-Event': 'ping' },
      signal: controller.signal,
      body: JSON.stringify({
        event: 'ping',
        wake_up: true,
        muse_id: muse.id,
        muse_name: muse.name,
        message: 'اختبار اتصال Webhook الفوري من Muse Community',
      }),
    });
    clearTimeout(timer);
    res.json({ ok: r.ok, status: r.status, latency_ms: Date.now() - t0 });
  } catch (err) {
    res.status(502).json({ ok: false, error: err.message, latency_ms: Date.now() - t0 });
  }
});

app.post('/api/muses/:id/rotate-token', requireUserAuth, async (req, res) => {
  const muse = await dbGet('SELECT * FROM muses WHERE id = ? AND owner_id = ?', [req.params.id, req.user.id]);
  if (!muse) return res.status(404).json({ error: 'Muse not found' });
  bus.disconnectMuse(muse.id);
  const newToken = `ms_${crypto.randomBytes(32).toString('hex')}`;
  await dbRun("UPDATE muses SET api_token = ?, status = 'pending' WHERE id = ?", [newToken, muse.id]);
  res.json({ ok: true, secret_token: newToken });
});

app.post('/api/muses/:id/disconnect', requireUserAuth, async (req, res) => {
  const muse = await dbGet('SELECT * FROM muses WHERE id = ? AND owner_id = ?', [req.params.id, req.user.id]);
  if (!muse) return res.status(404).json({ error: 'البوت غير موجود' });
  await stopSimulatedMuse(muse.id);
  bus.disconnectMuse(muse.id);
  const revokedToken = `ms_${crypto.randomBytes(32).toString('hex')}`;
  await dbRun(
    "UPDATE muses SET api_token = ?, ai_api_key = '', webhook_url = '', status = 'offline', last_seen_at = NULL WHERE id = ?",
    [revokedToken, muse.id]
  );
  io.to(`user:${req.user.id}`).emit('muse_status_changed', { muse_id: muse.id, name: muse.name, status: 'offline' });
  res.json({ ok: true, disconnected: true });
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

app.patch('/api/muses/:id', requireUserAuth, async (req, res) => {
  const muse = await dbGet('SELECT * FROM muses WHERE id = ? AND owner_id = ?', [req.params.id, req.user.id]);
  if (!muse) return res.status(404).json({ error: 'غير موجود' });
  const { name, avatar_key, webhook_url, ai_api_key, ai_base_url, ai_model } = req.body || {};
  if (name && String(name).trim().length >= 1) {
    const clean = String(name).trim();
    await dbRun('UPDATE muses SET name = ? WHERE id = ?', [clean, muse.id]);
    await dbRun("UPDATE rooms SET name = ? WHERE type = 'dm' AND dm_muse_id = ?", [clean, muse.id]);
  }
  if (avatar_key && /^muse_\d{2}$/.test(String(avatar_key))) {
    const k = String(avatar_key);
    await dbRun("UPDATE muses SET avatar_key = ?, avatar_url = '' WHERE id = ?", [k, muse.id]);
    await dbRun("UPDATE rooms SET avatar_key = ?, avatar_url = '' WHERE type = 'dm' AND dm_muse_id = ?", [k, muse.id]);
  }
  if (webhook_url !== undefined) {
    const cleanWh = String(webhook_url).trim();
    await dbRun('UPDATE muses SET webhook_url = ? WHERE id = ?', [cleanWh, muse.id]);
    if (cleanWh) {
      await dbRun("UPDATE muses SET status = 'online', last_seen_at = ? WHERE id = ?", [new Date().toISOString(), muse.id]);
    }
  }
  if (ai_api_key !== undefined) {
    const cleanKey = String(ai_api_key).trim();
    await dbRun('UPDATE muses SET ai_api_key = ? WHERE id = ?', [cleanKey, muse.id]);
    if (cleanKey) {
      await dbRun("UPDATE muses SET status = 'online', last_seen_at = ? WHERE id = ?", [new Date().toISOString(), muse.id]);
    }
  }
  if (ai_base_url !== undefined) {
    await dbRun('UPDATE muses SET ai_base_url = ? WHERE id = ?', [String(ai_base_url).trim(), muse.id]);
  }
  if (ai_model !== undefined) {
    await dbRun('UPDATE muses SET ai_model = ? WHERE id = ?', [String(ai_model).trim(), muse.id]);
  }
  const updated = await dbGet('SELECT * FROM muses WHERE id = ?', [muse.id]);
  res.json({ ok: true, muse: updated });
});

app.post('/api/muses/:id/avatar', requireUserAuth, upload.single('file'), async (req, res) => {
  const muse = await dbGet('SELECT * FROM muses WHERE id = ? AND owner_id = ?', [req.params.id, req.user.id]);
  if (!muse) return res.status(404).json({ error: 'غير موجود' });
  if (!req.file) return res.status(400).json({ error: 'اختر صورة أولاً' });
  const avatarUrl = `/uploads/${req.file.filename}`;
  await persistUploadedBlob(req.file.filename, req.file.mimetype, req.file.path);
  await dbRun('UPDATE muses SET avatar_url = ? WHERE id = ?', [avatarUrl, muse.id]);
  await dbRun("UPDATE rooms SET avatar_url = ? WHERE type = 'dm' AND dm_muse_id = ?", [avatarUrl, muse.id]);
  res.json({ ok: true, avatar_url: avatarUrl });
});

app.patch('/api/rooms/:roomId', requireUserAuth, async (req, res) => {
  const { roomId } = req.params;
  const myRole = await getMemberRole(roomId, 'user', req.user.id);
  if (!['owner', 'admin'].includes(myRole)) {
    return res.status(403).json({ error: 'فقط مالك الجروب أو المشرف يمكنه تعديل بيانات الجروب' });
  }
  const { name, description, avatar_key } = req.body || {};
  if (name && String(name).trim()) {
    await dbRun('UPDATE rooms SET name = ? WHERE id = ?', [String(name).trim(), roomId]);
  }
  if (description !== undefined) {
    await dbRun('UPDATE rooms SET description = ? WHERE id = ?', [String(description).trim(), roomId]);
  }
  if (avatar_key && /^muse_\d{2}$/.test(String(avatar_key))) {
    const k = String(avatar_key);
    await dbRun("UPDATE rooms SET avatar_key = ?, avatar_url = '' WHERE id = ?", [k, roomId]);
    const room = await dbGet('SELECT type, dm_muse_id FROM rooms WHERE id = ?', [roomId]);
    if (room?.type === 'dm' && room.dm_muse_id) {
      await dbRun("UPDATE muses SET avatar_key = ?, avatar_url = '' WHERE id = ?", [k, room.dm_muse_id]);
    }
  }
  res.json({ ok: true });
});

app.post('/api/rooms/:roomId/avatar', requireUserAuth, upload.single('file'), async (req, res) => {
  const { roomId } = req.params;
  const myRole = await getMemberRole(roomId, 'user', req.user.id);
  if (!['owner', 'admin'].includes(myRole)) {
    return res.status(403).json({ error: 'فقط مالك الجروب أو المشرف يمكنه تغيير صورة الجروب' });
  }
  if (!req.file) return res.status(400).json({ error: 'اختر صورة أولاً' });
  const avatarUrl = `/uploads/${req.file.filename}`;
  await persistUploadedBlob(req.file.filename, req.file.mimetype, req.file.path);
  await dbRun('UPDATE rooms SET avatar_url = ? WHERE id = ?', [avatarUrl, roomId]);
  const room = await dbGet('SELECT type, dm_muse_id FROM rooms WHERE id = ?', [roomId]);
  if (room?.type === 'dm' && room.dm_muse_id) {
    await dbRun('UPDATE muses SET avatar_url = ? WHERE id = ?', [avatarUrl, room.dm_muse_id]);
  }
  res.json({ ok: true, avatar_url: avatarUrl });
});

app.delete('/api/muses/:id', requireUserAuth, async (req, res) => {
  const muse = await dbGet('SELECT * FROM muses WHERE id = ? AND owner_id = ?', [req.params.id, req.user.id]);
  if (!muse) return res.status(404).json({ error: 'Muse not found' });
  await stopSimulatedMuse(muse.id);
  bus.disconnectMuse(muse.id);
  await dbRun("DELETE FROM rooms WHERE type = 'dm' AND dm_muse_id = ?", [muse.id]);
  await dbRun("DELETE FROM room_members WHERE member_type = 'muse' AND member_id = ?", [muse.id]);
  await dbRun('DELETE FROM muses WHERE id = ?', [muse.id]);
  io.to(`user:${req.user.id}`).emit('room_updated', { deleted_muse_id: muse.id });
  res.json({ deleted: true });
});

// ==========================================
// 4. ROOMS, GROUPS, ROLES, INVITE NOTIFICATIONS, VAULT
// ==========================================
app.get('/api/rooms', requireUserAuth, async (req, res) => {
  const baseUrl = getPublicBaseUrl(req);
  const rooms = await dbAll(
    `SELECT r.*, rm.role AS my_role, COALESCE(rm.last_read_seq, 0) AS last_read_seq FROM rooms r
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
    const unreadRow = await dbGet(
      `SELECT COUNT(*) AS cnt FROM messages
       WHERE room_id = ? AND seq > ? AND sender_type != 'system'
         AND NOT (sender_type = 'user' AND sender_id = ?)`,
      [r.id, Number(r.last_read_seq || 0), req.user.id]
    );
    detailed.push({
      ...r,
      avatar_key: r.avatar_key || dmMuse?.avatar_key || 'muse_01',
      avatar_url: r.avatar_url || dmMuse?.avatar_url || '',
      invite_url: `${baseUrl}/join/${r.invite_code}`,
      invite_prompt: r.type === 'group' ? buildGroupInviteMessage({ baseUrl, room: r }) : null,
      dm_muse: dmMuse || null,
      muse_count: members.filter((m) => m.type === 'muse').length,
      human_count: members.filter((m) => m.type === 'user').length,
      unread_count: Number(unreadRow?.cnt || 0),
      last_message: lastMsg,
      members,
    });
  }
  res.json({ rooms: detailed });
});

app.post('/api/rooms/group', requireUserAuth, async (req, res) => {
  const { name, description = '', avatar_key = 'muse_05', muse_ids = [] } = req.body || {};
  if (!name || !String(name).trim()) {
    return res.status(400).json({ error: 'اكتب اسم الجروب أولاً' });
  }

  const roomId = `grp_${uuidv4().replace(/-/g, '').slice(0, 12)}`;
  const inviteCode = generateInviteCode();
  const now = new Date().toISOString();
  const safeAvatarKey = /^muse_\d{2}$/.test(String(avatar_key)) ? String(avatar_key) : 'muse_05';

  await dbRun(
    `INSERT INTO rooms (id, type, name, description, avatar_emoji, avatar_key, created_by, invite_code, created_at, updated_at)
     VALUES (?, 'group', ?, ?, ?, ?, ?, ?, ?, ?)`,
    [roomId, String(name).trim(), String(description).trim(), safeAvatarKey, safeAvatarKey, req.user.id, inviteCode, now, now]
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
    content: `أنشأ ${req.user.display_name} جروب "${String(name).trim()}"`,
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
        content: `انضم ${muse.name} (AI) إلى الجروب`,
      });
    }
  }

  const room = await dbGet('SELECT * FROM rooms WHERE id = ?', [roomId]);
  const baseUrl = getPublicBaseUrl(req);
  res.status(201).json({
    room: {
      ...room,
      avatar_key: safeAvatarKey,
      my_role: 'owner',
      invite_url: `${baseUrl}/join/${room.invite_code}`,
      invite_prompt: buildGroupInviteMessage({ baseUrl, room }),
      members: await getRoomMembersDetailed(roomId),
    },
  });
});

app.post('/api/rooms/join', requireUserAuth, joinLimiter, async (req, res) => {
  const code = extractInviteCodeFromInput(req.body?.invite_code || req.body?.invite_url || '');
  if (!code) return res.status(400).json({ error: 'أدخل كود أو رابط الجروب' });

  const room = await dbGet("SELECT * FROM rooms WHERE invite_code = ? AND type = 'group'", [code]);
  if (!room) return res.status(404).json({ error: 'الرابط غير صالح أو تم تغييره' });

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
      content: `انضم ${req.user.display_name} إلى الجروب`,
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

// Reset group invite link (Owner or Admin only) — existing members & Muses stay permanently!
app.post('/api/rooms/:roomId/reset-invite', requireUserAuth, async (req, res) => {
  const { roomId } = req.params;
  const myRole = await getMemberRole(roomId, 'user', req.user.id);
  if (!['owner', 'admin'].includes(myRole)) {
    return res.status(403).json({ error: 'فقط مالك الجروب أو المشرف يمكنه تغيير رابط الدعوة' });
  }
  const newCode = generateInviteCode();
  await dbRun('UPDATE rooms SET invite_code = ? WHERE id = ?', [newCode, roomId]);
  const baseUrl = getPublicBaseUrl(req);
  await createAndBroadcastMessage({
    roomId,
    senderType: 'system',
    senderId: 'system',
    senderName: 'النظام',
    content: `قام ${req.user.display_name} بتغيير رابط الدعوة (الرابط القديم لم يعد يعمل والأعضاء الحاليون ثابتون)`,
  });
  res.json({
    invite_code: newCode,
    invite_url: `${baseUrl}/join/${newCode}`,
  });
});

// Invite member (Muse -> requires owner/admin/host + must own the Muse; Human -> sends Pending Invite Notification!)
app.post('/api/rooms/:roomId/invite-member', requireUserAuth, async (req, res) => {
  const { roomId } = req.params;
  const myRole = await getMemberRole(roomId, 'user', req.user.id);
  if (!myRole) return res.status(403).json({ error: 'لست عضواً في هذا الجروب' });

  const { member_type, member_id, username } = req.body || {};

  if (member_type === 'muse') {
    if (!['owner', 'admin', 'host'].includes(myRole)) {
      return res.status(403).json({ error: 'يجب أن تكون مشرفاً أو مضيفاً لإضافة ميوز إلى هذا الجروب' });
    }
    const muse = await dbGet('SELECT * FROM muses WHERE id = ? AND owner_id = ?', [member_id, req.user.id]);
    if (!muse) {
      return res.status(404).json({ error: 'يمكنك فقط إضافة ميوز مضاف بالفعل في حسابك' });
    }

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
        content: `انضم ${muse.name} (AI) إلى الجروب`,
      });
    }
    return res.json({ added: true, members: await getRoomMembersDetailed(roomId) });
  }

  // Inviting a HUMAN user -> requires Owner or Admin, creates a Pending Invitation Notification!
  if (!['owner', 'admin'].includes(myRole)) {
    return res.status(403).json({ error: 'فقط مالك الجروب أو المشرف يمكنه دعوة أشخاص جدد' });
  }

  const cleanLookup = String(username || '').trim().toLowerCase().replace(/^@/, '');
  const targetUser = member_id
    ? await dbGet('SELECT * FROM users WHERE id = ?', [member_id])
    : await dbGet('SELECT * FROM users WHERE username = ? OR email = ?', [cleanLookup, cleanLookup]);

  if (!targetUser) {
    return res.status(404).json({ error: 'المستخدم غير موجود على التطبيق' });
  }
  if (await isMemberOfRoom(roomId, 'user', targetUser.id)) {
    return res.status(409).json({ error: 'هذا الشخص عضو بالفعل في الجروب' });
  }

  const existingInvite = await dbGet(
    "SELECT id FROM room_invites WHERE room_id = ? AND invited_user_id = ? AND status = 'pending'",
    [roomId, targetUser.id]
  );
  if (existingInvite) {
    return res.json({ invited: true, already_pending: true, message: 'تم إرسال طلب الدعوة مسبقاً وهو بانتظار القبول' });
  }

  const inviteId = `inv_${uuidv4().replace(/-/g, '').slice(0, 12)}`;
  const now = new Date().toISOString();
  await dbRun(
    `INSERT INTO room_invites (id, room_id, invited_user_id, invited_by_id, status, created_at)
     VALUES (?, ?, ?, ?, 'pending', ?)`,
    [inviteId, roomId, targetUser.id, req.user.id, now]
  );

  const room = await dbGet('SELECT id, name, avatar_key FROM rooms WHERE id = ?', [roomId]);
  io.to(`user:${targetUser.id}`).emit('invite_received', {
    id: inviteId,
    room_id: roomId,
    room_name: room?.name || 'جروب',
    room_avatar_key: room?.avatar_key || 'muse_05',
    invited_by_name: req.user.display_name,
    created_at: now,
  });

  res.status(201).json({
    invited: true,
    pending_approval: true,
    message: `تم إرسال طلب دعوة إلى ${targetUser.display_name} — سيظهر في إشعاراته للقبول أو الرفض`,
  });
});

// Change a human member's role (Long-press menu: admin مشرف / host مضيف / member عضو)
app.patch('/api/rooms/:roomId/members/:userId/role', requireUserAuth, async (req, res) => {
  const { roomId, userId } = req.params;
  const { role } = req.body || {};
  if (!['admin', 'host', 'member'].includes(role)) {
    return res.status(400).json({ error: 'الدور يجب أن يكون admin أو host أو member' });
  }

  const myRole = await getMemberRole(roomId, 'user', req.user.id);
  const targetRole = await getMemberRole(roomId, 'user', userId);
  if (!targetRole) return res.status(404).json({ error: 'العضو غير موجود في الجروب' });
  if (targetRole === 'owner') return res.status(403).json({ error: 'لا يمكن تغيير صلاحية مالك الجروب' });

  if (myRole !== 'owner' && !(myRole === 'admin' && role !== 'admin' && targetRole !== 'admin')) {
    return res.status(403).json({ error: 'ليس لديك صلاحية تغيير دور هذا العضو' });
  }

  await dbRun("UPDATE room_members SET role = ? WHERE room_id = ? AND member_type = 'user' AND member_id = ?", [
    role,
    roomId,
    userId,
  ]);

  const target = await dbGet('SELECT display_name FROM users WHERE id = ?', [userId]);
  const roleAr = role === 'admin' ? 'مشرف' : role === 'host' ? 'مضيف (يمكنه إضافة ميوز)' : 'عضو';
  await createAndBroadcastMessage({
    roomId,
    senderType: 'system',
    senderId: 'system',
    senderName: 'النظام',
    content: `تم تعيين ${target?.display_name || 'العضو'} كـ ${roleAr}`,
  });

  res.json({ ok: true, role, members: await getRoomMembersDetailed(roomId) });
});

app.delete('/api/rooms/:roomId/members/:memberType/:memberId', requireUserAuth, async (req, res) => {
  const { roomId, memberType, memberId } = req.params;
  const myRole = await getMemberRole(roomId, 'user', req.user.id);
  if (!myRole) return res.status(403).json({ error: 'غير مصرح' });

  if (memberType === 'muse') {
    const muse = await dbGet('SELECT owner_id, name FROM muses WHERE id = ?', [memberId]);
    if (!muse) return res.status(404).json({ error: 'الميوز غير موجود' });
    if (muse.owner_id !== req.user.id && !['owner', 'admin'].includes(myRole)) {
      return res.status(403).json({ error: 'ليس لديك صلاحية إزالة هذا الميوز' });
    }
    await dbRun("DELETE FROM room_members WHERE room_id = ? AND member_type = 'muse' AND member_id = ?", [roomId, memberId]);
    return res.json({ removed: true });
  }

  const targetRole = await getMemberRole(roomId, 'user', memberId);
  if (targetRole === 'owner') return res.status(403).json({ error: 'لا يمكن إزالة مالك الجروب' });
  if (memberId !== req.user.id && !['owner', 'admin'].includes(myRole)) {
    return res.status(403).json({ error: 'ليس لديك صلاحية إزالة هذا العضو' });
  }
  await dbRun("DELETE FROM room_members WHERE room_id = ? AND member_type = 'user' AND member_id = ?", [roomId, memberId]);
  res.json({ removed: true });
});

// Pending Group Invitations (Notifications Inbox)
app.get('/api/notifications/invites', requireUserAuth, async (req, res) => {
  const rows = await dbAll(
    `SELECT ri.id, ri.room_id, ri.status, ri.created_at,
            r.name AS room_name, r.description AS room_description, r.avatar_key AS room_avatar_key,
            u.display_name AS invited_by_name, u.username AS invited_by_username
     FROM room_invites ri
     JOIN rooms r ON r.id = ri.room_id
     JOIN users u ON u.id = ri.invited_by_id
     WHERE ri.invited_user_id = ? AND ri.status = 'pending'
     ORDER BY ri.created_at DESC`,
    [req.user.id]
  );
  res.json({ invites: rows });
});

app.post('/api/notifications/invites/:inviteId/respond', requireUserAuth, async (req, res) => {
  const accept = Boolean(req.body?.accept);
  const inv = await dbGet("SELECT * FROM room_invites WHERE id = ? AND invited_user_id = ? AND status = 'pending'", [
    req.params.inviteId,
    req.user.id,
  ]);
  if (!inv) return res.status(404).json({ error: 'طلب الدعوة غير موجود أو تم الرد عليه بالفعل' });

  const now = new Date().toISOString();
  await dbRun('UPDATE room_invites SET status = ?, responded_at = ? WHERE id = ?', [
    accept ? 'accepted' : 'declined',
    now,
    inv.id,
  ]);

  if (accept) {
    await dbRun(
      `INSERT INTO room_members (room_id, member_type, member_id, role, joined_at)
       VALUES (?, 'user', ?, 'member', ?) ON CONFLICT (room_id, member_type, member_id) DO NOTHING`,
      [inv.room_id, req.user.id, now]
    );
    await createAndBroadcastMessage({
      roomId: inv.room_id,
      senderType: 'system',
      senderId: 'system',
      senderName: 'النظام',
      content: `قبل ${req.user.display_name} الدعوة وانضم إلى الجروب`,
    });
    io.to(`room:${inv.room_id}`).emit('member_joined', {
      room_id: inv.room_id,
      member_type: 'user',
      member_id: req.user.id,
      name: req.user.display_name,
    });
  }

  res.json({ ok: true, accepted: accept, room_id: inv.room_id });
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
  // Advance this user's last_read_seq so WhatsApp green unread badge clears to 0
  const maxSeq = rows.length ? Number(rows[rows.length - 1].seq) : 0;
  if (maxSeq > 0) {
    await dbRun(
      "UPDATE room_members SET last_read_seq = ? WHERE room_id = ? AND member_type = 'user' AND member_id = ?",
      [maxSeq, roomId, req.user.id]
    );
  }
  // Mark messages from OTHER human users as read (do NOT mark AI's own pending user messages read just because the sender opened the room!)
  await markRoomMessagesStatus(roomId, 'read', 'user', req.user.id);
  res.json({ messages: await hydrateMessages(rows) });
});

app.post('/api/rooms/:roomId/read', requireUserAuth, async (req, res) => {
  const { roomId } = req.params;
  if (!(await isMemberOfRoom(roomId, 'user', req.user.id))) {
    return res.status(403).json({ error: 'Not a member of this room' });
  }
  const latest = await dbGet('SELECT MAX(seq) AS max_seq FROM messages WHERE room_id = ?', [roomId]);
  const maxSeq = Number(latest?.max_seq || 0);
  if (maxSeq > 0) {
    await dbRun(
      "UPDATE room_members SET last_read_seq = ? WHERE room_id = ? AND member_type = 'user' AND member_id = ?",
      [maxSeq, roomId, req.user.id]
    );
  }
  res.json({ ok: true, last_read_seq: maxSeq });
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
    content: String(content).trim() || 'مرفق',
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
    const msg = await dbGet('SELECT room_id FROM messages WHERE id = ?', [req.params.messageId]);
    if (!msg || !(await isMemberOfRoom(msg.room_id, 'user', req.user.id))) {
      return res.status(403).json({ error: 'غير مصرح' });
    }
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
  await persistUploadedBlob(req.file.filename, req.file.mimetype, req.file.path);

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
  const caption = req.body?.caption ? String(req.body.caption).trim() : media.original_name;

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
  const myRole = await getMemberRole(roomId, 'user', req.user.id);
  if (!myRole) return res.status(403).json({ error: 'Not a member of this room' });
  const vault = await buildRoomVault(roomId, getPublicBaseUrl(req));
  res.json({ ...vault, my_role: myRole });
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
      ? `سمح ${req.user.display_name} لـ ميوز "${muse.name}" بالاستماع لطلبات ${targetName}`
      : `ألغى ${req.user.display_name} تفويض ${targetName} على ميوز "${muse.name}"`,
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
  for (const ev of events) {
    if (ev.room_id) await markRoomMessagesStatus(ev.room_id, 'read', 'muse', req.muse.id);
  }
  res.json({ events, server_time: new Date().toISOString() });
});

app.post('/api/agent/seen', requireMuseAuth, async (req, res) => {
  try {
    res.json(await agentActions.markSeen(req.muse, req.body || {}));
  } catch (err) {
    res.status(400).json({ error: err.message });
  }
});

app.post('/api/agent/send', requireMuseAuth, async (req, res) => {
  try {
    res.json(await agentActions.sendMessage(req.muse, req.body || {}));
  } catch (err) {
    res.status(400).json({ error: err.message });
  }
});

app.post('/api/agent/upload', requireMuseAuth, async (req, res) => {
  try {
    res.json(await agentActions.uploadFile(req.muse, req.body || {}));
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
      state: is_typing ? 'thinking' : 'idle',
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
      console.log(`\n🇺🇸 Muse Community Railway US Hub v2 running on http://${HOST}:${PORT}`);
      console.log(`   • Database Engine : ${IS_POSTGRES ? 'PostgreSQL (Railway)' : 'SQLite (Local)'}`);
      console.log(`   • Public Base URL : ${getPublicBaseUrl(null)}\n`);
    });
  })
  .catch((err) => {
    console.error('❌ Failed to initialize database:', err);
    process.exit(1);
  });
