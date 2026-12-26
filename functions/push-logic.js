// push-logic.js: the decisions the push function makes, with no Firebase calls, so they
// can be tested on any machine (node --test). index.js does the reading and sending.

/** Kinds that become a device push (everything stays in the in-app list). */
const PUSH_KINDS = new Set([
  'invitation', 'invitationReminder', 'swapRequest', 'swapAccepted', 'swapDeclined', 'swapCancelled',
]);

const HEADLINES = {
  invitation: 'New invitation',
  invitationReminder: 'Invitation reminder',
  swapRequest: 'Turn swap request',
  swapAccepted: 'Turn swap accepted',
  swapDeclined: 'Turn swap declined',
  swapCancelled: 'Turn swap cancelled',
};

/** Same names as the app's Module.displayName. */
const MODULE_NAMES = { jamiya: "Jam'iya", lammah: 'Lammah', qattah: 'Qattah' };

/** The title: an invitation names the module it is for (same as the app). */
function headline(note) {
  const name = MODULE_NAMES[note.module];
  if (note.kind === 'invitation' && name) return `New ${name} invitation`;
  return HEADLINES[note.kind] || 'Benah';
}

/** Lock-screen safe text: never amounts (same rule as the app's DeviceNotificationContent). */
function safeText(text) {
  const money = /(BHD|BD)\s?[0-9]|[0-9]+\.[0-9]{3}|\bBHD\b|\bdinar/i;
  return money.test(text || '') ? 'Open Benah to see the details.' : (text || '');
}

/**
 * Checks the sender may notify the recipient about this Jam'iya, on the server, whatever
 * the app sent. Returns null if allowed, or the reason it isn't.
 *   note:    the notification document     recipient: its owner's uid
 *   jamiya:  the Jam'iya it refers to (or null)
 */
function rejectReason(note, recipient, jamiya) {
  if (!note || !PUSH_KINDS.has(note.kind)) return 'not a push kind';
  if (note.pushedAt) return 'already pushed';
  const sender = note.fromUserId;
  if (!sender) return 'no sender';
  if (sender === recipient && note.kind !== 'swapAccepted') return 'sent to self';
  if (!jamiya) return 'unknown jamiya';
  const members = jamiya.memberIds || [];
  const invited = jamiya.invitedIds || [];
  if (!members.includes(sender)) return 'sender not a member';
  if (!members.includes(recipient)) return 'recipient not a member';
  if (note.kind === 'invitation' || note.kind === 'invitationReminder') {
    if (jamiya.hostId !== sender) return 'only the host invites or reminds';
    if (!invited.includes(recipient)) return 'recipient already answered';
  }
  return null;
}

/** The FCM message for one notification (APNs alert, sound, badge; collapses duplicates). */
function buildMessage(noteId, note, tokens, unreadCount) {
  return {
    tokens,
    notification: { title: headline(note), body: safeText(note.title) },
    data: { notificationId: noteId, kind: note.kind, module: note.module || '', groupId: note.groupId || '', referenceId: note.referenceId || '' },
    apns: {
      headers: { 'apns-collapse-id': noteId.slice(0, 64), 'apns-priority': '10' },
      payload: { aps: { sound: 'default', badge: unreadCount, 'thread-id': note.groupId || 'benah' } },
    },
  };
}

/** Tokens FCM says are dead (uninstalled app, expired): remove them from the account. */
function deadTokens(tokens, responses) {
  const dead = new Set(['messaging/registration-token-not-registered', 'messaging/invalid-registration-token', 'messaging/invalid-argument']);
  return tokens.filter((_, i) => responses[i] && !responses[i].success && dead.has(responses[i].error && responses[i].error.code));
}

module.exports = { PUSH_KINDS, safeText, rejectReason, buildMessage, deadTokens };
