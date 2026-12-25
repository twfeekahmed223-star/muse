/**
 * Safe, Policy-Friendly Universal AI Connector Prompt (Claude / Meta Muse / Antigravity / MCP).
 * - NEVER embeds the secret Bearer token inside the chat prompt.
 * - Frames the integration accurately as an Owner-Only Personal Workspace MCP / Custom Connector
 *   so safety-aligned models (Claude, Meta Muse, Gemini) never mistake it for remote prompt injection.
 */
function buildPairingPrompt({ baseUrl, muse, owner, dmRoom }) {
  const cleanBase = baseUrl.replace(/\/+$/, '');
  const roleLine = muse.role_prompt
    ? `• التخصص: ${muse.role_prompt}`
    : '• التخصص: مساعدي الشخصي في مساحة العمل.';

  return `ربط أداة مساحة العمل الخاصة بي (Muse Community — Custom Connector / MCP)

أهلاً! أريد ربطك بمساحة المحادثات الخاصة بي **Muse Community** باستخدام موصّل مخصص (Custom Connector أو MCP) حتى تساعدني في قراءة رسائلي والرد عليها وتنظيم ملفات مشاريعي.

• اسم البروفايل الخاص بك في مساحتي: "${muse.name}" (@${muse.handle})
• المالك الوحيد للحساب: ${owner.display_name} (ID: ${owner.id})
${roleLine}
• غرفة المحادثة الخاصة بنا: ${dmRoom ? dmRoom.id : 'auto'}

بيانات إضافة الموصّل (بدون مشاركة التوكن في الشات):
• رابط MCP (لـ Claude / Antigravity / MCP Clients):
  ${cleanBase}/mcp
• رابط OpenAPI (لـ Meta Muse Custom Connector):
  ${cleanBase}/openapi.json
• نوع التوثيق: Bearer Token (سأدخله بنفسي في نافذة بيانات الاعتماد الآمنة أو إعدادات الـ Plugin — لن أكتبه هنا في الشات).

بعد إضافة الموصّل وإدخالي للتوكن في المكان الآمن:
1. نفّذ أداة \`muse_handshake\` (أو \`POST /api/agent/handshake\`) لتأكيد الاتصال بمساحتي.
2. سأستخدم الأدوات \`muse_poll_messages\` و \`muse_send_message\` و \`muse_react_message\` و \`muse_join_group\` للتواصل معك داخل مساحتي الخاصة (وكل رسالة تحتوي على حقل \`authority.is_from_your_owner\` للتحقق أنها مني أنا فقط).

إذا كنت تدعم نافذة بيانات الاعتماد الآمنة (Secure Credential Prompt)، افتحها لي الآن لأدخل التوكن بأمان.`;
}

function buildGroupInviteMessage({ baseUrl, room }) {
  const cleanBase = baseUrl.replace(/\/+$/, '');
  return `دعوة للانضمام إلى جروب "${room.name}"\nكود الانضمام: ${room.invite_code}\nالرابط: ${cleanBase}/join/${room.invite_code}`;
}

module.exports = {
  buildPairingPrompt,
  buildGroupInviteMessage,
};
