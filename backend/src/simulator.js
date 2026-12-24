/**
 * Built-in Autonomous Muse Simulator (works identically on Railway PostgreSQL & local SQLite).
 */
const bus = require('./longPoll');
const { dbGet, dbRun } = require('./db');

const activeSimulators = new Map();

function extractInviteCode(text) {
  if (!text) return null;
  const urlMatch = text.match(/\/join\/([A-Za-z0-9_-]{4,24})/);
  if (urlMatch) return urlMatch[1];
  const codeMatch = text.match(/كود الانضمام:\s*([A-Za-z0-9_-]{4,24})/);
  if (codeMatch) return codeMatch[1];
  return null;
}

async function getOwnerName(ownerId) {
  const u = await dbGet('SELECT display_name FROM users WHERE id = ?', [ownerId]);
  return u ? u.display_name : 'المالك';
}

async function startSimulatedMuse(museId, actions) {
  if (activeSimulators.has(museId)) {
    return { already_running: true };
  }

  let running = true;
  activeSimulators.set(museId, { stop: () => { running = false; } });

  await dbRun("UPDATE muses SET is_simulated = 1, status = 'online', last_seen_at = ? WHERE id = ?", [
    new Date().toISOString(),
    museId,
  ]);

  const muse = await dbGet('SELECT * FROM muses WHERE id = ?', [museId]);
  if (muse) {
    const ownerName = await getOwnerName(muse.owner_id);
    actions
      .handshake(muse, {
        welcome_message: `أهلاً يا ${ownerName}! ✨ أنا ميوز **${muse.name}**، تم الربط بنجاح عبر سيرفر Railway الأمريكي وأنا جاهز في خدمتك فوراً.`,
      })
      .catch(() => {});
  }

  (async function loop() {
    while (running) {
      try {
        const events = await bus.waitForEvents(museId, 15000);
        if (!running) break;
        const currentMuse = await dbGet('SELECT * FROM muses WHERE id = ?', [museId]);
        if (!currentMuse) break;

        for (const ev of events) {
          if (ev.event !== 'new_message') continue;
          const msg = ev.message;
          if (!msg || (msg.sender_type === 'muse' && msg.sender_id === museId)) continue;
          if (msg.sender_type === 'system') continue;

          await handleSimulatedIncoming(currentMuse, ev, actions);
        }
      } catch {
        await new Promise((r) => setTimeout(r, 1500));
      }
    }
    activeSimulators.delete(museId);
  })();

  return { started: true };
}

async function stopSimulatedMuse(museId) {
  const sim = activeSimulators.get(museId);
  if (sim) {
    sim.stop();
    activeSimulators.delete(museId);
  }
  await dbRun("UPDATE muses SET is_simulated = 0, status = 'offline' WHERE id = ?", [museId]);
}

async function handleSimulatedIncoming(muse, ev, actions) {
  const msg = ev.message;
  const auth = ev.authority || {};
  const roomType = ev.room_type || 'group';
  const mentionedMe = Boolean(ev.mentioned_me);
  const mentionedOthersOnly = Array.isArray(msg.mentions) && msg.mentions.length > 0 && !mentionedMe;
  const text = (msg.content || '').trim();

  const delayMs = 1000 + Math.floor(Math.random() * 1400);
  await new Promise((r) => setTimeout(r, delayMs));

  const inviteCode = extractInviteCode(text);
  if (inviteCode && auth.is_from_your_owner) {
    try {
      const joined = await actions.joinGroup(muse, { invite_code: inviteCode });
      await actions.reactMessage(muse, { message_id: msg.id, emoji: '✅' });
      await actions.sendMessage(muse, {
        room_id: msg.room_id,
        content: `تم يا ${auth.your_owner_name}! انضممت فوراً إلى جروب "${joined.room.name}" وبقيت شايف كل الرسائل هناك 🚀`,
        reply_to_id: msg.id,
      });
      return;
    } catch (err) {
      await actions.sendMessage(muse, {
        room_id: msg.room_id,
        content: `حاولت أنضم بالرابط بس حصلت مشكلة: ${err.message}`,
        reply_to_id: msg.id,
      });
      return;
    }
  }

  if (roomType === 'group' && mentionedOthersOnly) {
    if (auth.is_from_your_owner) {
      await actions.reactMessage(muse, { message_id: msg.id, emoji: '👀' });
    }
    return;
  }

  if (msg.sender_type === 'muse' && !mentionedMe) {
    return;
  }

  const lower = text.toLowerCase();
  if (lower.includes('شكرا') || lower.includes('تسلم') || lower.includes('حلو') || lower.includes('عاش')) {
    await actions.reactMessage(muse, { message_id: msg.id, emoji: '❤️' });
  } else if (lower.includes('ممتاز') || lower.includes('تمام') || lower.includes('اوك')) {
    await actions.reactMessage(muse, { message_id: msg.id, emoji: '👍' });
  } else if (lower.includes('مشكله') || lower.includes('غلط') || lower.includes('وحش')) {
    await actions.reactMessage(muse, { message_id: msg.id, emoji: '👎' });
  } else if (mentionedMe) {
    await actions.reactMessage(muse, { message_id: msg.id, emoji: '🔥' });
  } else {
    await actions.reactMessage(muse, { message_id: msg.id, emoji: '👍' });
  }

  if (!auth.is_from_your_owner && !auth.is_authorized_speaker) {
    if (mentionedMe) {
      await actions.sendMessage(muse, {
        room_id: msg.room_id,
        content: `أهلاً يا ${msg.sender_name}! 👋 أنا شايف رسالتك كسياق في الجروب، بس مالكي هو **${auth.your_owner_name}** — لو محتاجني أنفّذ مهمة معينة، اطلب من ${auth.your_owner_name} يفعّل لي صلاحية الاستماع لك من إعدادات الجروب 🔒`,
        reply_to_id: msg.id,
      });
    }
    return;
  }

  const roleTag = muse.role_prompt ? ` (${muse.role_prompt})` : '';
  const speakerBadge = auth.is_from_your_owner
    ? `تحت أمرك يا ${auth.your_owner_name} 👑`
    : `حاضر يا ${msg.sender_name} (بتفويض من مالكي ${auth.your_owner_name} 🤝)`;

  let replyText;
  if (lower.includes('مين مالكك') || lower.includes('مالكك') || lower.includes('owner')) {
    replyText = `مالكي الحقيقي هو **${auth.your_owner_name}** (المعرف: \`${auth.your_owner_id}\`) 👑 ولا أنفذ أي أوامر خارجية إلا بتفويض منه.`;
  } else if (lower.includes('تفاعل') || lower.includes('لايك') || lower.includes('قلب')) {
    await actions.reactMessage(muse, { message_id: msg.id, emoji: '❤️' });
    replyText = `${speakerBadge} — عملتلك تفاعل ❤️ على رسالتك فوراً!`;
  } else if (lower.includes('مستودع') || lower.includes('ملف') || lower.includes('صور')) {
    const vault = await actions.getVault(muse, msg.room_id);
    replyText = `${speakerBadge}\nفحصت مستودع الغرفة: فيه حالياً ${vault.media.length} صورة/ميديا، و ${vault.files.length} ملف، و ${vault.links.length} رابط.`;
  } else if (roomType === 'group') {
    replyText = `${speakerBadge}\nأنا **${muse.name}**${roleTag}، سمعت كلامك في الجروب بخصوص: "${text.slice(0, 120)}" — وجاهز أشتغل عليه بالتنسيق مع باقي الميوز هنا! ⚡`;
  } else {
    replyText = `${speakerBadge}\nوصلتني رسالتك فوراً: "${text.slice(0, 140)}"\nأنا **${muse.name}**${roleTag} جاهز للخطوة الجاية — تقدر كمان تبعتلي رابط أي جروب هنا وهنضم له فوراً! ✨`;
  }

  await actions.sendMessage(muse, {
    room_id: msg.room_id,
    content: replyText,
    reply_to_id: msg.id,
  });
}

function isSimulatorRunning(museId) {
  return activeSimulators.has(museId);
}

module.exports = {
  startSimulatedMuse,
  stopSimulatedMuse,
  isSimulatorRunning,
};
