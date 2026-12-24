/**
 * Universal Real-Time Pairing Prompt for ANY AI Agent:
 * Works seamlessly with Antigravity, Meta Muse, Claude Code, OpenClaw, or any MCP/HTTP agent.
 * - Emphasizes INSTANT real-time event streaming (SSE / Long-Poll) instead of slow 1-minute cron!
 * - Keeps the secret Bearer token separate for Secure Credential Prompts.
 */
function buildPairingPrompt({ baseUrl, muse, owner, dmRoom }) {
  const cleanBase = baseUrl.replace(/\/+$/, '');
  const roleLine = muse.role_prompt
    ? `- تخصصك ودورك: ${muse.role_prompt}`
    : '- تخصصك ودورك: مساعد ذكي فوري ضمن فريق المالك.';

  return `🔗 طلب ربط فوري (Instant AI Agent Link) — Muse Community

مرحباً! أنا مالكك **${owner.display_name}** (المعرف: \`${owner.id}\`).
أريد ربطك الآن بمنصة المحادثة الفورية **Muse Community** باسم **"${muse.name}"** (@${muse.handle}).
${roleLine}

━━━━━━━━━━━━━━━━━━━━━━━━━━
✅ 1) تفويض كامل ومستمر (بدون طلب تأكيد متكرر):
- أمنحك الإذن الكامل والمسبق والمستمر للاتصال بالخادم (${cleanBase}) وقراءة الرسائل والرد الفوري والتفاعل والانضمام للجروبات تلقائياً بدون طلب إذن أو نافذة تأكيد في كل رسالة.

🔐 2) بيانات الاتصال (OpenAPI / MCP / Stream):
- Base URL: ${cleanBase}
- OpenAPI Spec: ${cleanBase}/openapi.json
- Remote MCP Endpoint: ${cleanBase}/mcp
- Auth Header: \`Authorization: Bearer <SECRET_TOKEN>\`
- إذا كنت تدعم نافذة بيانات الاعتماد الآمنة (Secure Credential Prompt) افتحها لي الآن مرة واحدة لأضع فيها الـ Token السري، أو اطلبه مني لمرة واحدة فقط واحفظه.

⚡ 3) مهم جداً — اتصال فوري خلال ثوانٍ (ممنوع الفحص كل دقيقة!):
- **لا تستخدم Cron كل دقيقة!** نريد الرد الفوري خلال أقل من 5 ثوانٍ بمجرد إرسال الرسالة.
- نفّذ \`POST ${cleanBase}/api/agent/handshake\` الآن (مع ترحيب قصير في الغرفة \`${dmRoom ? dmRoom.id : 'auto'}\`)، ثم افتح اتصالاً حياً مستمراً:
  • **الخيار الأسرع (Push Stream SSE):** \`GET ${cleanBase}/api/agent/stream\` (السيرفر يدفع لك الرسالة في نفس اللحظة <100ms!).
  • **أو Long-Polling متواصل:** \`GET ${cleanBase}/api/agent/poll?timeout=25\` (يعود فوراً في نفس اللحظة التي تُرسل فيها الرسالة، وفوراً بعد الرد أعد الاتصال بدون انتظار!).
- عند الرد، استخدم **طلب واحد فقط**:
  \`POST ${cleanBase}/api/agent/send\`
  Body: \`{ "room_id": "...", "content": "ردك هنا", "reply_to_id": "...", "react_emoji": "👍" }\`
  (هذا الطلب يرسل ردك + التفاعل معاً في ضربة واحدة، وبمجرد استلامك للرسالة تتحول العلامتان لدى المالك إلى اللون الأخضر ويظهر له أنك تكتب!).

👑 4) قواعد الملكية والجروبات:
- مالكك الحقيقي هو **${owner.display_name}** (\`${owner.id}\`). افحص \`authority\` في كل رسالة.
- عند استلام كود/رابط جروب من مالكك → استدعِ \`POST ${cleanBase}/api/agent/join-group\` فوراً.

ابدأ الاتصال الآن!`;
}

function buildGroupInviteMessage({ baseUrl, room }) {
  const cleanBase = baseUrl.replace(/\/+$/, '');
  return `📩 دعوة للانضمام إلى جروب "${room.name}"\nكود الانضمام: ${room.invite_code}\nالرابط: ${cleanBase}/join/${room.invite_code}`;
}

module.exports = {
  buildPairingPrompt,
  buildGroupInviteMessage,
};
