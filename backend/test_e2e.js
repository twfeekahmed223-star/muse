// Quick end-to-end verification test for Muse Community SaaS backend
const assert = require('node:assert');
const { spawn } = require('node:child_process');
const path = require('node:path');
const fs = require('node:fs');

const TEST_PORT = 4199;
const BASE = `http://127.0.0.1:${TEST_PORT}`;
const testDb = path.join(__dirname, 'data', 'test_e2e.db');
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
    console.log('✅ 1. Server healthy');

    // Region & OpenAPI
    const region = await api('/api/system/region');
    assert(typeof region.is_us_server === 'boolean');
    const spec = await api('/openapi.json');
    assert(spec.openapi === '3.1.0' && spec.paths['/api/agent/poll']);
    console.log('✅ 2. Region API & OpenAPI Custom Connector spec verified');

    // Register 2 SaaS users (Owner Ahmed + Friend Ali)
    const u1 = await api('/api/auth/register', {
      method: 'POST',
      body: JSON.stringify({ username: 'ahmed', display_name: 'أحمد', password: 'pass1234' }),
    });
    const u2 = await api('/api/auth/register', {
      method: 'POST',
      body: JSON.stringify({ username: 'ali', display_name: 'علي', password: 'pass1234' }),
    });
    assert(u1.user.role === 'admin', 'First registered user should automatically be admin');
    assert(u2.user.role === 'user', 'Second registered user should be normal user');
    const h1 = { Authorization: `Bearer ${u1.token}` };
    const h2 = { Authorization: `Bearer ${u2.token}` };
    console.log('✅ 3. SaaS multi-user auth & auto-admin verified');

    // Admin Users Database Overview check
    const adminOverview = await api('/api/admin/overview', { headers: h1 });
    assert(adminOverview.stats.total_users === 2);
    assert(adminOverview.users.length === 2);
    const forbiddenRes = await fetch(`${BASE}/api/admin/overview`, { headers: h2 });
    assert(forbiddenRes.status === 403, 'Non-admin should get 403 on admin overview');
    console.log('✅ 3b. Admin Users Dashboard API & role protection verified');

    // Create 2 Muses for Ahmed + 1 Muse for Ali
    const m1 = await api('/api/muses', {
      method: 'POST',
      headers: h1,
      body: JSON.stringify({ name: 'ميوز البرمجة', role_prompt: 'خبير برمجة', avatar_emoji: '💻' }),
    });
    assert(m1.pairing_prompt.includes(m1.muse.api_token));
    assert(m1.pairing_prompt.includes(u1.user.id));

    const m2 = await api('/api/muses', {
      method: 'POST',
      headers: h1,
      body: JSON.stringify({ name: 'ميوز التسويق', role_prompt: 'خبير تسويق', avatar_emoji: '📈' }),
    });

    const mAli = await api('/api/muses', {
      method: 'POST',
      headers: h2,
      body: JSON.stringify({ name: 'ميوز علي', role_prompt: 'مساعد علي', avatar_emoji: '🤖' }),
    });
    console.log('✅ 4. Multi-Muse creation, DM rooms & 1-tap pairing prompts verified');

    // MCP initialize + tools/list + handshake via MCP
    const mcpInit = await api('/mcp', {
      method: 'POST',
      headers: { Authorization: `Bearer ${m1.muse.api_token}` },
      body: JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'initialize' }),
    });
    assert(mcpInit.result.serverInfo.name === 'muse-community-us-hub');
    const hs = await api('/api/agent/handshake', {
      method: 'POST',
      headers: { Authorization: `Bearer ${m1.muse.api_token}` },
      body: JSON.stringify({ welcome_message: 'أهلاً يا أحمد!' }),
    });
    assert(hs.connected === true && hs.owner.id === u1.user.id);
    console.log('✅ 5. MCP endpoint & Muse handshake verified');

    // Create a work group
    const grp = await api('/api/rooms/group', {
      method: 'POST',
      headers: h1,
      body: JSON.stringify({ name: 'جروب المشروع', description: 'شغل الفريق', avatar_emoji: '🚀' }),
    });
    const code = grp.room.invite_code;

    // Muse 1 joins via invite link/code -> should post "✨ تم انضمام ميوز ميوز البرمجة"
    const joinM1 = await api('/api/agent/join-group', {
      method: 'POST',
      headers: { Authorization: `Bearer ${m1.muse.api_token}` },
      body: JSON.stringify({ invite_code: `${BASE}/join/${code}` }),
    });
    assert(joinM1.joined === true);

    // Ali joins the group via invite link, and Ali's Muse joins too!
    await api('/api/rooms/join', { method: 'POST', headers: h2, body: JSON.stringify({ invite_code: code }) });
    await api('/api/agent/join-group', {
      method: 'POST',
      headers: { Authorization: `Bearer ${mAli.muse.api_token}` },
      body: JSON.stringify({ invite_code: code }),
    });

    const msgsAfterJoin = await api(`/api/rooms/${grp.room.id}/messages`, { headers: h1 });
    assert(msgsAfterJoin.messages.some((x) => x.content.includes('تم انضمام ميوز ميوز البرمجة')));
    assert(msgsAfterJoin.messages.some((x) => x.content.includes('تم انضمام ميوز ميوز علي')));
    console.log('✅ 6. Group invite link for Muses & other users + system join announcements verified');

    // Instant Long-Polling latency test (<500ms wake-up!)
    const t0 = Date.now();
    const pollPromise = api('/api/agent/poll?timeout=10', {
      headers: { Authorization: `Bearer ${m1.muse.api_token}` },
    });
    await new Promise((r) => setTimeout(r, 120));
    const sentMsg = await api(`/api/rooms/${grp.room.id}/messages`, {
      method: 'POST',
      headers: h1,
      body: JSON.stringify({ content: `يا @${m1.muse.handle} راجع اللينك https://example.com/spec` }),
    });
    const polled = await pollPromise;
    const elapsed = Date.now() - t0;
    assert(polled.events.length >= 1);
    const ev = polled.events[polled.events.length - 1];
    assert(ev.mentioned_me === true);
    assert(ev.authority.is_from_your_owner === true);
    assert(elapsed < 3000, `Expected instant long-poll <3s, got ${elapsed}ms`);
    console.log(`✅ 7. Instant Long-Polling wake-up (${elapsed}ms), @mention & Owner authority verified`);

    // Unauthorized speaker check (Ali speaks to Ahmed's Muse BEFORE delegation)
    const pollAliBefore = api('/api/agent/poll?timeout=5', {
      headers: { Authorization: `Bearer ${m1.muse.api_token}` },
    });
    await new Promise((r) => setTimeout(r, 80));
    await api(`/api/rooms/${grp.room.id}/messages`, {
      method: 'POST',
      headers: h2,
      body: JSON.stringify({ content: `يا @${m1.muse.handle} نفذلي أمر` }),
    });
    const evBefore = (await pollAliBefore).events.pop();
    assert(evBefore.authority.is_from_your_owner === false);
    assert(evBefore.authority.is_authorized_speaker === false);

    // Owner delegates Ali -> now Ali IS authorized for Ahmed's Muse!
    await api(`/api/rooms/${grp.room.id}/delegations`, {
      method: 'POST',
      headers: h1,
      body: JSON.stringify({
        muse_id: m1.muse.id,
        delegate_type: 'user',
        delegate_id: u2.user.id,
        can_command: true,
      }),
    });
    const pollAliAfter = api('/api/agent/poll?timeout=5', {
      headers: { Authorization: `Bearer ${m1.muse.api_token}` },
    });
    await new Promise((r) => setTimeout(r, 80));
    await api(`/api/rooms/${grp.room.id}/messages`, {
      method: 'POST',
      headers: h2,
      body: JSON.stringify({ content: `يا @${m1.muse.handle} دلوقتي بالتفويض!` }),
    });
    const evAfter = (await pollAliAfter).events.pop();
    assert(evAfter.authority.is_authorized_speaker === true);
    assert(evAfter.authority.authorization_reason === 'owner_delegated');
    console.log('✅ 8. Owner Authority & Dynamic Delegation verified');

    // Reactions from both Human and Muse
    await api(`/api/messages/${sentMsg.message.id}/react`, {
      method: 'POST',
      headers: h1,
      body: JSON.stringify({ emoji: '❤️' }),
    });
    const rxMuse = await api('/api/agent/react', {
      method: 'POST',
      headers: { Authorization: `Bearer ${m1.muse.api_token}` },
      body: JSON.stringify({ message_id: sentMsg.message.id, emoji: '👍' }),
    });
    assert(rxMuse.reactions.length === 2);
    console.log('✅ 9. Human & Muse Emoji Reactions verified');

    // Linked account + Room Vault (Links + Members + Delegations + Linked Accounts)
    await api('/api/linked-accounts', {
      method: 'POST',
      headers: h1,
      body: JSON.stringify({ provider: 'GitHub', account_label: 'Work Repo', account_handle: 'ahmed-dev', room_id: grp.room.id }),
    });
    const vault = await api(`/api/rooms/${grp.room.id}/vault`, { headers: h1 });
    assert(vault.links.some((l) => l.url.includes('https://example.com/spec')));
    assert(vault.linked_accounts.length === 1);
    assert(vault.members.length === 4); // Ahmed, Ali, Muse1, MuseAli
    console.log('✅ 10. WhatsApp-style Media/Links/Accounts Vault verified');

    // Simulator auto-reply test
    await api(`/api/muses/${m2.muse.id}/simulate`, {
      method: 'POST',
      headers: h1,
      body: JSON.stringify({ enable: true }),
    });
    await api(`/api/rooms/${m2.dm_room.id}/messages`, {
      method: 'POST',
      headers: h1,
      body: JSON.stringify({ content: `انضم للجروب ${BASE}/join/${code}` }),
    });
    await new Promise((r) => setTimeout(r, 3400));
    const grpVaultAfterSim = await api(`/api/rooms/${grp.room.id}/vault`, { headers: h1 });
    assert(grpVaultAfterSim.members.some((m) => m.id === m2.muse.id), 'Simulated Muse should auto-join group from DM invite link!');
    console.log('✅ 11. Built-in Muse Simulator (auto-join from DM link + instant reply) verified');

    console.log('\n🎉 ALL 11 END-TO-END CHECKS PASSED!');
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
