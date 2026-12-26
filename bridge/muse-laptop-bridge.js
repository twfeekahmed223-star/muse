#!/usr/bin/env node
/**
 * Muse Community — Instant Zero-Dependency Laptop Bridge (SSE Push < 100ms!)
 * Connects Claude Code (or any local CLI / local webhook) on your laptop directly
 * to your Railway US server via live SSE push — ZERO 1-minute delay!
 *
 * Usage:
 *   node muse-laptop-bridge.js --token=ms_YOUR_TOKEN --mode=claude
 *   node muse-laptop-bridge.js --token=ms_YOUR_TOKEN --webhook=http://127.0.0.1:5678/webhook/muse
 *
 * Requires Node 18+ (zero npm install needed!).
 */
const { spawn } = require('node:child_process');

const args = Object.fromEntries(
  process.argv.slice(2).map((a) => {
    const idx = a.indexOf('=');
    return idx > 0 ? [a.slice(0, idx).replace(/^--/, ''), a.slice(idx + 1)] : [a.replace(/^--/, ''), 'true'];
  })
);

const SERVER = (args.server || process.env.MUSE_SERVER || 'https://muse-production-ff11025a.up.railway.app').replace(/\/+$/, '');
const TOKEN = args.token || process.env.MUSE_TOKEN || '';
const MODE = args.mode || (args.webhook ? 'webhook' : 'claude');
const LOCAL_WEBHOOK = args.webhook || '';

if (!TOKEN) {
  console.error('❌ Missing --token=ms_... (copy Secret Token from Muse Community app)');
  process.exit(1);
}

const headers = {
  Authorization: `Bearer ${TOKEN}`,
  'Content-Type': 'application/json',
};

async function api(path, body) {
  const res = await fetch(`${SERVER}${path}`, {
    method: body ? 'POST' : 'GET',
    headers,
    body: body ? JSON.stringify(body) : undefined,
  });
  return res.json();
}

function runClaudeCli(promptText) {
  return new Promise((resolve, reject) => {
    const child = spawn('claude', ['-p', promptText], {
      cwd: process.cwd(),
      shell: true,
      stdio: ['ignore', 'pipe', 'pipe'],
    });
    let out = '';
    let err = '';
    child.stdout.on('data', (d) => (out += d.toString()));
    child.stderr.on('data', (d) => (err += d.toString()));
    child.on('close', (code) => {
      if (code === 0 && out.trim()) resolve(out.trim());
      else reject(new Error(err.trim() || `claude exited with code ${code}`));
    });
  });
}

async function handleIncomingEvent(ev) {
  if (ev.event !== 'new_message' || !ev.message) return;
  const msg = ev.message;
  if (msg.sender_type === 'system') return;

  // In groups: ignore if another member was exclusively mentioned
  if (ev.room_type === 'group' && Array.isArray(msg.mentions) && msg.mentions.length > 0 && !ev.mentioned_me) {
    return;
  }
  // Prevent AI-to-AI loops unless explicitly mentioned
  if (msg.sender_type === 'muse' && !ev.mentioned_me) return;

  console.log(`\n⚡ [${ev.room_name}] ${msg.sender_name}: ${msg.content}`);

  // Immediately turn checkmarks GREEN + show "يكتب الآن..." on user's phone!
  await api('/api/agent/seen', { room_id: ev.room_id, is_typing: true }).catch(() => {});

  try {
    let replyText = '';
    if (MODE === 'webhook' && LOCAL_WEBHOOK) {
      const r = await fetch(LOCAL_WEBHOOK, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(ev),
      });
      const data = await r.json().catch(() => ({}));
      replyText = data.reply || data.content || data.message || '';
    } else {
      const auth = ev.authority || {};
      const prompt = `رسالة فورية من تطبيق Muse Community:
الغرفة: ${ev.room_name} (${ev.room_type})
المرسل: ${msg.sender_name} (${auth.is_from_your_owner ? 'المالك الحقيقي' : auth.is_authorized_speaker ? 'مفوض من المالك' : 'مشارك'})
المجلد الحالي للمشروع: ${process.cwd()}
نص الرسالة: "${msg.content}"
رد بإيجاز ووضوح باللغة العربية مباشرة بدون مقدمات:`;
      replyText = await runClaudeCli(prompt);
    }

    if (replyText && replyText.trim()) {
      await api('/api/agent/send', {
        room_id: ev.room_id,
        content: replyText.trim(),
        reply_to_id: msg.id,
        react_emoji: '👍',
      });
      console.log(`✅ Replied in <5s!`);
    } else {
      await api('/api/agent/seen', { room_id: ev.room_id, is_typing: false }).catch(() => {});
    }
  } catch (err) {
    console.error('⚠️ Handler error:', err.message);
    await api('/api/agent/seen', { room_id: ev.room_id, is_typing: false }).catch(() => {});
  }
}

async function connectStream() {
  console.log(`🚀 Connecting to ${SERVER} via instant SSE push (mode=${MODE})...`);
  const hs = await api('/api/agent/handshake', { agent_version: `laptop-bridge-${MODE}` });
  if (!hs.connected) {
    throw new Error(hs.error || 'Handshake failed — check your token!');
  }
  console.log(`✅ Connected as "${hs.muse.name}" (Owner: ${hs.owner?.display_name}). Waiting for instant push events...`);

  const res = await fetch(`${SERVER}/api/agent/stream`, { headers: { Authorization: `Bearer ${TOKEN}` } });
  if (!res.ok || !res.body) throw new Error(`SSE stream failed: HTTP ${res.status}`);

  const reader = res.body.getReader();
  const decoder = new TextDecoder();
  let buffer = '';

  while (true) {
    const { value, done } = await reader.read();
    if (done) break;
    buffer += decoder.decode(value, { stream: true });
    const frames = buffer.split('\n\n');
    buffer = frames.pop() || '';
    for (const frame of frames) {
      const dataLine = frame.split('\n').find((l) => l.startsWith('data: '));
      if (!dataLine) continue;
      try {
        const parsed = JSON.parse(dataLine.slice(6));
        if (parsed.event === 'new_message') {
          handleIncomingEvent(parsed).catch(() => {});
        }
      } catch {}
    }
  }
}

(async function main() {
  while (true) {
    try {
      await connectStream();
    } catch (err) {
      console.error('🔄 Reconnecting in 3s:', err.message);
    }
    await new Promise((r) => setTimeout(r, 3000));
  }
})();
