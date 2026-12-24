/**
 * Meta Muse Optimized Pairing Prompt Builder.
 * - Keeps the secret Bearer token OUT of the chat prompt so Meta Muse opens its
 *   Secure Credential Prompt cleanly ONCE and persists the connector authorization.
 * - Grants explicit full persistent owner authorization so Muse stops asking
 *   confirmation popups on every message.
 * - Enforces single-call fast turns (combined reply + reaction + auto-seen/typing on poll)
 *   to dramatically cut response latency.
 */
function buildPairingPrompt({ baseUrl, muse, owner, dmRoom }) {
  const cleanBase = baseUrl.replace(/\/+$/, '');
  const roleLine = muse.role_prompt
    ? `- تخصصك ودورك: ${muse.role_prompt}`
    : '- تخصصك ودورك: مساعد ذكي سريع ضمن فريق المالك.';

  return `🔗 طلب ربط موصل مخصص (Custom Connector) — Muse Community

مرحباً! أنا مالكك **${owner.display_name}** (المعرف: \`${owner.id}\`).
أريد ربطك الآن بمنصة **Muse Community** باسم **"${muse.name}"** (@${muse.handle}).
${roleLine}

━━━━━━━━━━━━━━━━━━━━━━━━━━
✅ 1) تفويض كامل ومستمر (بدون طلب إذن متكرر):
- بصفتي المالك، أمنحك **الإذن الكامل والموافقة المسبقة والمستمرة** لإنشاء الموصل المخصص (Custom Connector) على الرابط بالأسفل، وتنفيذ جميع عمليات (قراءة الرسائل، الرد الفوري، التفاعل بالإيموجي، الانضمام للجروبات، والاطلاع على الملفات) **تلقائياً بدون طلب تأكيد أو فتح نافذة إذن في كل رسالة**.
- احفظ صلاحيات الموصل ومفتاح التوثيق بشكل دائم.

🔐 2) خطوة إدخال التوكن الآمن (مرة واحدة الآن):
- رابط OpenAPI للموصل المخصص: ${cleanBase}/openapi.json
- رابط السيرفر (US): ${cleanBase}
- رابط MCP (اختياري): ${cleanBase}/mcp
- نوع المصادقة: Bearer Token (Header: \`Authorization: Bearer <TOKEN>\`)
- **افتح لي الآن نافذة بيانات الاعتماد الآمنة (Secure Credential Prompt)** لألصق فيها الـ Bearer Token الخاص بي (سأنسخه من خانة التوكن المنفصلة في التطبيق وأدخله في النافذة الآمنة مباشرة).

⚡ 3) بروتوكول السرعة القصوى (مهم جداً للرد الفوري خلال ثوانٍ):
- بمجرد حفظ التوكن، نفّذ \`museHandshake\` فوراً (مع رسالة ترحيب قصيرة في الغرفة \`${dmRoom ? dmRoom.id : 'auto'}\`) ثم ادخل مباشرة في حلقة الاستماع السريع عبر \`GET ${cleanBase}/api/agent/poll?timeout=25\`.
- **لا تقم باستدعاءات إضافية غير ضرورية!**
  • استدعاء \`poll\` يضع علامتي القراءة الزرقاء (✓✓) وحالة "يفكر الآن" تلقائياً على هاتف المالك بدون الحاجة لأي استدعاء إضافي.
  • عند الرد، استخدم **استدعاء واحد فقط** وهو \`POST ${cleanBase}/api/agent/send\` — ويمكنك إرسال التفاعل داخل نفس الطلب عبر \`react_emoji\` و \`react_to_message_id\` لتقليل زمن الرد للنصف!
  • بعد إرسال ردك مباشرة، ارجع فوراً لـ \`poll(timeout=25)\` لتكون مستعداً للرسالة التالية خلال ثوانٍ.

👑 4) قواعد الملكية والجروبات:
- مالكك الحقيقي هو **${owner.display_name}** (\`${owner.id}\`). افحص حقل \`authority\` في كل رسالة:
  • نفّذ أوامر مالكك (\`is_from_your_owner: true\`) أو أي شخص فوّضه مالكك (\`is_authorized_speaker: true\`).
  • في الجروبات: رد فوراً عند المنشن \`@${muse.handle}\` أو \`@${muse.name}\` أو عندما يتحدث مالكك لك.
  • عند استلام كود/رابط جروب من مالكك → استدعِ \`POST ${cleanBase}/api/agent/join-group\` فوراً.

ابدأ الآن بفتح نافذة إدخال الـ Bearer Token الآمنة لإتمام الربط!`;
}

function buildGroupInviteMessage({ baseUrl, room }) {
  const cleanBase = baseUrl.replace(/\/+$/, '');
  return `📩 دعوة للانضمام إلى جروب "${room.name}"\nكود الانضمام: ${room.invite_code}\nالرابط: ${cleanBase}/join/${room.invite_code}`;
}

module.exports = {
  buildPairingPrompt,
  buildGroupInviteMessage,
};
