const test = require('node:test');
const assert = require('node:assert');
const { safeText, rejectReason, buildMessage, deadTokens } = require('../push-logic');

const jam = { hostId: 'alice', memberIds: ['alice', 'bob', 'carol'], invitedIds: ['bob'] };
const note = (o) => ({ kind: 'swapRequest', fromUserId: 'carol', title: 'Carol asked to swap turns', groupId: 'j1', ...o });

test('host invitation and reminder to an invited member are pushed', () => {
  assert.equal(rejectReason(note({ kind: 'invitation', fromUserId: 'alice' }), 'bob', jam), null);
  assert.equal(rejectReason(note({ kind: 'invitationReminder', fromUserId: 'alice' }), 'bob', jam), null);
});

test('only the host reminds, only people who have not answered', () => {
  assert.match(rejectReason(note({ kind: 'invitationReminder', fromUserId: 'carol' }), 'bob', jam), /host/);
  assert.match(rejectReason(note({ kind: 'invitationReminder', fromUserId: 'alice' }), 'carol', jam), /answered/);
});

test('senders and recipients must be members; no spoofed or missing sender', () => {
  assert.match(rejectReason(note({ fromUserId: 'mallory' }), 'bob', jam), /sender not a member/);
  assert.match(rejectReason(note(), 'zed', jam), /recipient not a member/);
  assert.match(rejectReason(note({ fromUserId: undefined }), 'bob', jam), /no sender/);
  assert.match(rejectReason(note(), 'bob', null), /unknown/);
});

test('no duplicates and only push kinds', () => {
  assert.match(rejectReason(note({ pushedAt: new Date() }), 'bob', jam), /already/);
  assert.match(rejectReason(note({ kind: 'paymentReceived' }), 'bob', jam), /not a push kind/);
});

test('lock-screen text never shows amounts', () => {
  assert.equal(safeText('Huda paid BHD 50.000'), 'Open Benah to see the details.');
  assert.equal(safeText('Pay 50.000 by Thursday'), 'Open Benah to see the details.');
  assert.equal(safeText('Huda invited you to Family Circle'), 'Huda invited you to Family Circle');
  const m = buildMessage('n1', note({ title: 'Carol: BHD 100 a month' }), ['t'], 2);
  assert.equal(m.notification.body, 'Open Benah to see the details.');
  assert.equal(m.apns.headers['apns-collapse-id'], 'n1');
  assert.equal(m.apns.payload.aps.badge, 2);
  assert.equal(m.data.groupId, 'j1');
});

test('an invitation is titled after its own module', () => {
  const title = (module) => buildMessage('n1', note({ kind: 'invitation', module }), ['t'], 1).notification.title;
  assert.equal(title('jamiya'), "New Jam'iya invitation");
  assert.equal(title('lammah'), 'New Lammah invitation');
  assert.equal(title('qattah'), 'New Qattah invitation');
  assert.equal(title(undefined), 'New invitation');
});

test('dead tokens are found for removal', () => {
  const res = [{ success: true }, { success: false, error: { code: 'messaging/registration-token-not-registered' } }, { success: false, error: { code: 'messaging/internal-error' } }];
  assert.deepEqual(deadTokens(['a', 'b', 'c'], res), ['b']);
});
