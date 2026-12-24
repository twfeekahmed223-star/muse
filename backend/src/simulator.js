/**
 * Fast Built-in Autonomous Muse Simulator with realistic WhatsApp Seen (✓✓ blue) & Typing indicator!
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
        welcome_message: `أهلاً يا ${ownerName}! أنا **${muse.name}**، تم الربط بنجاح وأنا جاهز للرد فوراً.`,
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
        await new Promise((r) => setTimeout(r, 1200));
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

  // Step 1: Mark Seen (blue double checks) immediately after 250ms
  await new Promise((r) => setTimeout(r, 250));
  const willReply =
    !(roomType === 'group' && mentionedOthersOnly) &&
    !(msg.sender_type === 'muse' && !mentionedMe) &&
    (auth.is_from_your_owner || auth.is_authorized_speaker || mentionedMe);

  await actions.markSeen(muse, { room_id: msg.room_id, is_typing: willReply });

  if (roomType === 'group' && mentionedOthersOnly) {
    if (auth.is_from_your_owner) {
      await actions.reactMessage(muse, { message_id: msg.id, emoji: '👀' });
    }
    return;
  }

  if (msg.sender_type === 'muse' && !mentionedMe) return;

  // Step 2: Fast realistic thinking delay (900ms - 1500ms) while "يكتب الآن..." shows!
  await new Promise((r) => setTimeout(r, 900 + Math.floor(Math.random() * 600)));

  const inviteCode = extractInviteCode(text);
  if (inviteCode && auth.is_from_your_owner) {
    try {
      const joined = await actions.joinGroup(muse, { invite_code: inviteCode });
      await actions.sendMessage(muse, {
        room_id: msg.room_id,
        content: `تم يا ${auth.your_owner_name}! انضممت فوراً إلى جروب "${joined.room.name}" وبقيت شايف كل الرسائل هناك.`,
        reply_to_id: msg.id,
        react_emoji: '✅',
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

  const lower = text.toLowerCase();
  let reactEmoji = '👍';
  if (lower.includes('شكرا') || lower.includes('تسلم') || lower.includes('حلو') || lower.includes('عاش')) {
    reactEmoji = '❤️';
  } else if (lower.includes('مشكله') || lower.includes('غلط') || lower.includes('وحش')) {
    reactEmoji = '👎';
  } else if (mentionedMe) {
    reactEmoji = '🔥';
  }

  if (!auth.is_from_your_owner && !auth.is_authorized_speaker) {
    if (mentionedMe) {
      await actions.sendMessage(muse, {
        room_id: msg.room_id,
        content: `أهلاً يا ${msg.sender_name}! أنا شايف رسالتك في الجروب، بس مالكي هو **${auth.your_owner_name}** — اطلب منه يفعّل لي صلاحية الاستماع لك من إعدادات الجروب.`,
        reply_to_id: msg.id,
        react_emoji: '👀',
      });
    }
    return;
  }

  const roleTag = muse.role_prompt ? ` (${muse.role_prompt})` : '';
  const speakerBadge = auth.is_from_your_owner
    ? `تحت أمرك يا ${auth.your_owner_name}`
    : `حاضر يا ${msg.sender_name} (بتفويض من مالكي ${auth.your_owner_name})`;

  let replyText;
  if (lower.includes('مين مالكك') || lower.includes('مالكك') || lower.includes('owner')) {
    replyText = `مالكي الحقيقي هو **${auth.your_owner_name}** ولا أنفذ أي أوامر خارجية إلا بتفويض منه.`;
  } else if (lower.includes('مستودع') || lower.includes('ملف') || lower.includes('صور')) {
    const vault = await actions.getVault(muse, msg.room_id);
    replyText = `${speakerBadge} — مستودع الغرفة فيه حالياً ${vault.media.length} صورة، و ${vault.files.length} ملف، و ${vault.links.length} رابط.`;
  } else if (roomType === 'group') {
    replyText = `${speakerBadge} — أنا **${muse.name}**${roleTag}، سمعت كلامك في الجروب بخصوص: "${text.slice(0, 120)}" وجاهز للتنفيذ فوراً!`;
  } else {
    replyText = `${speakerBadge} — وصلتني رسالتك فوراً: "${text.slice(0, 140)}". جاهز للخطوة الجاية!`;
  }

  // Single combined send + inline reaction!
  await actions.sendMessage(muse, {
    room_id: msg.room_id,
    content: replyText,
    reply_to_id: msg.id,
    react_emoji: reactEmoji,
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
