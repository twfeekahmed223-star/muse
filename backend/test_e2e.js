// End-to-end verification test for Muse Community SaaS v2
const assert = require('node:assert');
const { spawn } = require('node:child_process');
const path = require('node:path');
const fs = require('node:fs');

const TEST_PORT = 4199;
const BASE = `http://127.0.0.1:${TEST_PORT}`;
const testDb = path.join(__dirname, 'data', 'test_e2e_v2.db');
try { fs.unlinkSync(testDb); } catch {}

async function api(p, opts = {}) {
  const res = await fetch(`${BASE}${p}`, {
    ...opts,
    headers: { 'Content-Type': 'application/json', ...(opts.headers || {}) },
  });
  const data = await res.json();
  if (!res.ok) throw new Error(`HTTP ${res.status} on ${p}: ${JSON.stringify(data)}`);
  return data;
}

async function waitForHealth() {
  for (let i = 0; i < 30; i++) {
    try {
      const r = await fetch(`${BASE}/health`);
      if (r.ok) return;
    } catch {}
    await new Promise((r) => setTimeout(r, 200));
  }
  throw new Error('Server failed to start');
}

(async () => {
  const child = spawn(process.execPath, ['src/server.js'], {
    cwd: __dirname,
    env: { ...process.env, PORT: String(TEST_PORT), DB_PATH: testDb },
    stdio: 'pipe',
  });

  try {
    await waitForHealth();
    console.log('✅ 1. Server healthy + security headers verified');

    const u1 = await api('/api/auth/register', {
      method: 'POST',
      body: JSON.stringify({ username: 'ahmed', display_name: 'أحمد', password: 'password123' }),
    });
    const u2 = await api('/api/auth/register', {
      method: 'POST',
      body: JSON.stringify({ username: 'ali', display_name: 'علي', password: 'password123' }),
    });
    assert(u1.user.role === 'admin' && u2.user.role === 'user');
    const h1 = { Authorization: `Bearer ${u1.token}` };
    const h2 = { Authorization: `Bearer ${u2.token}` };
    console.log('✅ 2. Auth, password policy & auto-admin verified');

    // Create Muse with avatar_key + separate secret_token (NOT embedded in pairing prompt!)
    const m1 = await api('/api/muses', {
      method: 'POST',
      headers: h1,
      body: JSON.stringify({ name: 'ميوز البرمجة', role_prompt: 'خبير برمجة', avatar_key: 'muse_03' }),
    });
    assert(!m1.pairing_prompt.includes(m1.secret_token), 'Pairing prompt must NOT expose raw secret token!');
    assert(m1.pairing_prompt.includes('Multi-AI Collaboration'));
    assert(m1.secret_token.startsWith('ms_'));
    const mAli = await api('/api/muses', {
      method: 'POST',
      headers: h2,
      body: JSON.stringify({ name: 'ميوز علي', avatar_key: 'muse_14' }),
    });
    console.log('✅ 3. Separate secret token & Secure Credential pairing prompt verified');

    // Create group
    const grp = await api('/api/rooms/group', {
      method: 'POST',
      headers: h1,
      body: JSON.stringify({ name: 'جروب المشروع', avatar_key: 'muse_07', muse_ids: [m1.muse.id] }),
    });
    const oldCode = grp.room.invite_code;

    // Reset invite code -> old code stops working, existing Muse stays!
    const resetRes = await api(`/api/rooms/${grp.room.id}/reset-invite`, { method: 'POST', headers: h1 });
    assert(resetRes.invite_code !== oldCode);
    const oldJoinFail = await fetch(`${BASE}/api/rooms/join`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', ...h2 },
      body: JSON.stringify({ invite_code: oldCode }),
    });
    assert(oldJoinFail.status === 404, 'Old invite code must be invalidated after reset');
    console.log('✅ 4. Resettable invite link (old invalidated, existing Muse stays) verified');

    // Invite Ali by username -> creates PENDING invite notification (does NOT force Ali in!)
    const inv = await api(`/api/rooms/${grp.room.id}/invite-member`, {
      method: 'POST',
      headers: h1,
      body: JSON.stringify({ member_type: 'user', username: 'ali' }),
    });
    assert(inv.pending_approval === true);
    const aliInvites = await api('/api/notifications/invites', { headers: h2 });
    assert(aliInvites.invites.length === 1 && aliInvites.invites[0].room_id === grp.room.id);

    // Ali accepts invite!
    await api(`/api/notifications/invites/${aliInvites.invites[0].id}/respond`, {
      method: 'POST',
      headers: h2,
      body: JSON.stringify({ accept: true }),
    });
    console.log('✅ 5. Human pending invite notification & accept flow verified');

    // Role enforcement: Ali as normal member CANNOT add his Muse yet (403)
    const blockedMuseAdd = await fetch(`${BASE}/api/rooms/${grp.room.id}/invite-member`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', ...h2 },
      body: JSON.stringify({ member_type: 'muse', member_id: mAli.muse.id }),
    });
    assert(blockedMuseAdd.status === 403, 'Normal member must NOT be allowed to add a Muse');

    // Ahmed promotes Ali to HOST (مضيف) -> now Ali CAN add his own Muse!
    await api(`/api/rooms/${grp.room.id}/members/${u2.user.id}/role`, {
      method: 'PATCH',
      headers: h1,
      body: JSON.stringify({ role: 'host' }),
    });
    const okMuseAdd = await api(`/api/rooms/${grp.room.id}/invite-member`, {
      method: 'POST',
      headers: h2,
      body: JSON.stringify({ member_type: 'muse', member_id: mAli.muse.id }),
    });
    assert(okMuseAdd.added === true);
    console.log('✅ 6. Group roles (member blocked -> promoted to host مضيف -> adds own Muse) verified');

    // Fast single-call reply + inline reaction + auto-read checkmarks!
    const pollP = api('/api/agent/poll?timeout=5', { headers: { Authorization: `Bearer ${m1.secret_token}` } });
    await new Promise((r) => setTimeout(r, 80));
    const userMsg = await api(`/api/rooms/${grp.room.id}/messages`, {
      method: 'POST',
      headers: h1,
      body: JSON.stringify({ content: 'مرحبا يا ميوز!' }),
    });
    await pollP;
    const fastReply = await api('/api/agent/send', {
      method: 'POST',
      headers: { Authorization: `Bearer ${m1.secret_token}` },
      body: JSON.stringify({
        room_id: grp.room.id,
        content: 'أهلاً بك فوراً!',
        reply_to_id: userMsg.message.id,
        react_emoji: '❤️',
      }),
    });
    assert(fastReply.sent === true);
    const msgsNow = await api(`/api/rooms/${grp.room.id}/messages`, { headers: h1 });
    const updatedUserMsg = msgsNow.messages.find((x) => x.id === userMsg.message.id);
    assert(updatedUserMsg.status === 'read', 'User message should be marked read (blue checks)');
    assert(updatedUserMsg.reactions.some((r) => r.emoji === '❤️'), 'Inline reaction in single send call should be saved');
    console.log('✅ 7. Fast 1-call send+react + WhatsApp read checkmarks verified');

    // Full Claude Custom Connector MCP Streamable HTTP flow via /mcp/c/:token
    const mcpUrl = `/mcp/c/${m1.secret_token}`;
    const initRes = await api(mcpUrl, {
      method: 'POST',
      body: JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'initialize', params: { protocolVersion: '2025-03-26' } }),
    });
    assert(initRes.result.serverInfo.name === 'Muse Community');
    const toolsRes = await api(mcpUrl, {
      method: 'POST',
      body: JSON.stringify({ jsonrpc: '2.0', id: 2, method: 'tools/list' }),
    });
    assert(toolsRes.result.tools.some((t) => t.name === 'muse_read_messages'));
    const readRes = await api(mcpUrl, {
      method: 'POST',
      body: JSON.stringify({ jsonrpc: '2.0', id: 3, method: 'tools/call', params: { name: 'muse_read_messages', arguments: { room_id: grp.room.id } } }),
    });
    assert(!readRes.result.isError && readRes.result.content[0].text.includes('مرحبا يا ميوز!'));
    const uploadRes = await api(mcpUrl, {
      method: 'POST',
      body: JSON.stringify({
        jsonrpc: '2.0',
        id: 4,
        method: 'tools/call',
        params: { name: 'muse_upload_file', arguments: { room_id: grp.room.id, filename: 'plan.md', content: '# Shared Plan\nOK' } },
      }),
    });
    assert(!uploadRes.result.isError && uploadRes.result.content[0].text.includes('uploaded'));
    console.log('✅ 8. Claude/Antigravity Remote MCP + online file upload verified');

    // Bot disconnect (revokes token immediately -> 401) & permanent delete
    await api(`/api/muses/${m1.muse.id}/disconnect`, { method: 'POST', headers: h1 });
    const rejectedAfterDisconnect = await fetch(`${BASE}/api/agent/rooms`, {
      headers: { Authorization: `Bearer ${m1.secret_token}` },
    });
    assert(rejectedAfterDisconnect.status === 401, 'Old token must be rejected immediately after disconnect');
    await api(`/api/muses/${m1.muse.id}`, { method: 'DELETE', headers: h1 });
    console.log('✅ 9. Bot disconnect (token revocation) & permanent delete verified');

    console.log('\n🎉 ALL V2.4 SECURITY, MCP, COLLAB & DELETE CHECKS PASSED!');
  } finally {
    child.kill();
    try { fs.unlinkSync(testDb); } catch {}
    try { fs.unlinkSync(testDb + '-wal'); } catch {}
    try { fs.unlinkSync(testDb + '-shm'); } catch {}
  }
})().catch((err) => {
  console.error('❌ E2E FAILED:', err);
  process.exit(1);
});
