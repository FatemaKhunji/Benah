import { initializeTestEnvironment } from '@firebase/rules-unit-testing';
import { doc, setDoc, getDoc, getDocs, collection, query, where, updateDoc, deleteDoc, arrayUnion, arrayRemove, deleteField, Timestamp, writeBatch, serverTimestamp } from 'firebase/firestore';
import { readFileSync } from 'fs';
const rules = readFileSync(new URL("../firestore.rules", import.meta.url), "utf8");
const env = await initializeTestEnvironment({ projectId: 'demo-benah', firestore: { rules, host: '127.0.0.1', port: 8080 } });
const results = [];
async function t(name, expect, fn) {
  let got;
  try { await fn(); got = 'allow'; } catch (e) { got = (e.code === 'permission-denied' || /PERMISSION_DENIED/.test(e.message)) ? 'deny' : 'error: ' + e.message; }
  results.push({ name, expect, got, pass: got === expect });
}
// The app claims/releases an assignment and its per-group lock in the same transaction.
async function takeGroupReport(ctx, groupId, reportId, adminId) {
  const path = doc(ctx, 'groupAdminLocks/' + groupId);
  const lock = (await getDoc(path)).data();
  const ids = [...new Set([...(lock?.reportIds ?? []), reportId])];
  const b = writeBatch(ctx);
  b.update(doc(ctx, 'reports/' + reportId), { handlerId: adminId, handlerName: adminId });
  b.set(path, { adminId, reportIds: ids, editedReportId: reportId });
  return b.commit();
}
async function releaseGroupReport(ctx, groupId, reportId) {
  const path = doc(ctx, 'groupAdminLocks/' + groupId);
  const lock = (await getDoc(path)).data();
  const b = writeBatch(ctx);
  b.update(doc(ctx, 'reports/' + reportId), { handlerId: deleteField(), handlerName: deleteField() });
  if (lock?.reportIds.includes(reportId)) b.set(path, { ...lock, reportIds: lock.reportIds.filter(id => id !== reportId), editedReportId: reportId });
  return b.commit();
}
async function sendGroupReport(ctx, reportId, reportData) {
  const holdPath = doc(ctx, 'groupHolds/' + reportData.groupId);
  const hold = (await getDoc(holdPath)).data();
  if (hold && hold.reportId !== 'review') {
    return setDoc(doc(ctx, 'reports/' + reportId), reportData);
  }
  const batch = writeBatch(ctx);
  batch.set(doc(ctx, 'reports/' + reportId), reportData);
  batch.set(holdPath, { id: reportData.groupId, reportId });
  return batch.commit();
}
const db = (u) => u ? env.authenticatedContext(u).firestore() : env.unauthenticatedContext().firestore();
const [A, B, C, D, anon] = [db('alice'), db('bob'), db('carol'), db('dave'), db(null)];
const profile = (id) => ({ id, firstName: id, surname: 'X', phone: '973391234' + id.length, role: 'member', status: 'active' });
const past = Timestamp.fromDate(new Date(Date.now() - 86400000));
const future = Timestamp.fromDate(new Date(Date.now() + 30 * 86400000));
const jam = { name: 'Family Circle', description: '', hostId: 'alice', memberIds: ['alice'], memberCount: 3,
  monthlyContribution: 50000, status: 'waiting', joinCode: 'J-7K2Q9', turns: {}, currentRound: 0, paidThisRound: {}, startDate: future };

// Sign-up
await t('Alice creates her own profile', 'allow', () => setDoc(doc(A, 'users/alice'), profile('alice')));
await t('Bob creates his own profile', 'allow', () => setDoc(doc(B, 'users/bob'), profile('bob')));
await t('Alice gives herself the admin role at sign-up', 'deny', () => setDoc(doc(A, 'users/alice2'), { ...profile('alice2'), role: 'admin' }));
await t('Bob creates a profile for someone else', 'deny', () => setDoc(doc(B, 'users/zed'), profile('zed')));
// Create + list
await t('Carol (signed in, no profile yet) creates a Jamiya', 'allow', () => setDoc(doc(C, 'jamiyas/c1'), { ...jam, hostId: 'carol', memberIds: ['carol'] }));
await t('Alice creates a Jamiya she hosts', 'allow', () => setDoc(doc(A, 'jamiyas/j1'), jam));
await t('Alice creates a Jamiya with Bob already in it', 'deny', () => setDoc(doc(A, 'jamiyas/j9'), { ...jam, memberIds: ['alice', 'bob'] }));
await t('Alice creates a Jamiya hosted by Bob', 'deny', () => setDoc(doc(A, 'jamiyas/j8'), { ...jam, hostId: 'bob' }));
await t('Alice creates the join code entry', 'allow', () => setDoc(doc(A, 'joinCodes/J-7K2Q9'), { jamiyaId: 'j1', module: 'jamiya', hostId: 'alice', name: 'Family Circle' }));
await t('Alice lists her Jamiyas (memberIds contains alice)', 'allow', () => getDocs(query(collection(A, 'jamiyas'), where('memberIds', 'array-contains', 'alice'))));
await t('Alice reads her Jamiya after signing back in', 'allow', () => getDoc(doc(A, 'jamiyas/j1')));
// Isolation
await t('Signed-out user reads Alice\'s Jamiya', 'deny', () => getDoc(doc(anon, 'jamiyas/j1')));
await t('Bob (not a member) previews Alice\'s waiting Jamiya by its id (join code flow)', 'allow', () => getDoc(doc(B, 'jamiyas/j1')));
await t('Bob (not a member) lists every Jamiya', 'deny', () => getDocs(collection(B, 'jamiyas')));
await t('Bob\'s own list query shows nothing of Alice\'s', 'allow', async () => { const s = await getDocs(query(collection(B, 'jamiyas'), where('memberIds', 'array-contains', 'bob'))); if (s.size !== 0) throw new Error('leak ' + s.size); });
await t('Bob (not a member) renames Alice\'s Jamiya', 'deny', () => updateDoc(doc(B, 'jamiyas/j1'), { name: 'Hacked' }));
await t('Bob lists all join codes', 'deny', () => getDocs(collection(B, 'joinCodes')));
// Join with code
await t('Bob looks up a join code he was given', 'allow', () => getDoc(doc(B, 'joinCodes/J-7K2Q9')));
await t('Bob joins with the code, adding only himself', 'allow', () => updateDoc(doc(B, 'jamiyas/j1'), { memberIds: arrayUnion('bob') }));
await t('Bob, now a member, reads the Jamiya', 'allow', () => getDoc(doc(B, 'jamiyas/j1')));
await t('Carol joins and adds Dave too', 'deny', () => updateDoc(doc(C, 'jamiyas/j1'), { memberIds: ['alice', 'bob', 'carol', 'dave'] }));
await t('Carol joins while also renaming it', 'deny', () => updateDoc(doc(C, 'jamiyas/j1'), { memberIds: arrayUnion('carol'), name: 'X' }));
// Member limits
await t('Bob, member, makes himself host', 'deny', () => updateDoc(doc(B, 'jamiyas/j1'), { hostId: 'bob' }));
await t('Bob, member, removes Alice', 'deny', () => updateDoc(doc(B, 'jamiyas/j1'), { memberIds: arrayRemove('alice') }));
await t('Bob, member, changes the monthly amount', 'deny', () => updateDoc(doc(B, 'jamiyas/j1'), { monthlyContribution: 1 }));
await t('Bob chooses his own turn', 'allow', () => updateDoc(doc(B, 'jamiyas/j1'), { 'turns.bob': 2 }));
await t('Bob chooses a turn for Alice', 'deny', () => updateDoc(doc(B, 'jamiyas/j1'), { 'turns.alice': 3 }));
await t('Bob starts it before the start date', 'deny', () => updateDoc(doc(B, 'jamiyas/j1'), { status: 'active', currentRound: 1 }));
await t('Alice (host) changes the monthly amount', 'allow', () => updateDoc(doc(A, 'jamiyas/j1'), { monthlyContribution: 60000 }));
await t('Alice (host) changes the join code', 'deny', () => updateDoc(doc(A, 'jamiyas/j1'), { joinCode: 'J-XXXXX' }));
// Leave
await t('Bob leaves before the start', 'allow', () => updateDoc(doc(B, 'jamiyas/j1'), { memberIds: arrayRemove('bob'), 'turns.bob': deleteField() }));
await t('Bob, after leaving, lists his Jamiyas and it is gone', 'allow', async () => { const q = await getDocs(query(collection(B, 'jamiyas'), where('memberIds', 'array-contains', 'bob'))); if (q.docs.some(d => d.id === 'j1')) throw new Error('still listed'); });
// One member per turn (two members can't hold the same turn)
await env.withSecurityRulesDisabled(async (ctx) => setDoc(doc(ctx.firestore(), 'jamiyas/j3'), { ...jam, memberIds: ['alice', 'bob', 'carol'], turns: { alice: 1 } }));
await t('Bob picks turn 1, which Alice already has', 'deny', () => updateDoc(doc(B, 'jamiyas/j3'), { 'turns.bob': 1 }));
await t('Bob picks the free turn 2', 'allow', () => updateDoc(doc(B, 'jamiyas/j3'), { 'turns.bob': 2 }));
await t('Alice (host) moves herself onto Bob\'s turn 2', 'deny', () => updateDoc(doc(A, 'jamiyas/j3'), { 'turns.alice': 2 }));
await t('Alice (host) moves herself to the free turn 3', 'allow', () => updateDoc(doc(A, 'jamiyas/j3'), { 'turns.alice': 3 }));
// Before the start the host can lower the places; a turn above the new size is cleared
await env.withSecurityRulesDisabled(async (ctx) => setDoc(doc(ctx.firestore(), 'jamiyas/j4'), { ...jam, memberIds: ['alice', 'bob'], memberCount: 5, turns: { alice: 4, bob: 2 } }));
await t('Alice (host) lowers places to 3 and clears her turn 4', 'allow', () => updateDoc(doc(A, 'jamiyas/j4'), { memberCount: 3, 'turns.alice': deleteField() }));
await t('Bob (not host) lowers the places', 'deny', () => updateDoc(doc(B, 'jamiyas/j4'), { memberCount: 4 }));
// Active round
await env.withSecurityRulesDisabled(async (ctx) => setDoc(doc(ctx.firestore(), 'jamiyas/j2'), { ...jam, memberIds: ['alice', 'bob', 'carol'], turns: { alice: 1 }, startDate: past }));
await t('Bob starts it on the start date when full', 'allow', () => updateDoc(doc(B, 'jamiyas/j2'), { status: 'active', currentRound: 1, 'turns.bob': 2, 'turns.carol': 3 }));
await t('Bob marks himself as paid', 'allow', () => updateDoc(doc(B, 'jamiyas/j2'), { 'paidThisRound.bob': true }));
await t('Bob marks Alice as paid', 'deny', () => updateDoc(doc(B, 'jamiyas/j2'), { 'paidThisRound.alice': true }));
await t('Bob swaps turns with Carol', 'allow', () => updateDoc(doc(B, 'jamiyas/j2'), { 'turns.bob': 3, 'turns.carol': 2 }));
await t('Dave (not a member) reads Alice\'s active Jamiya', 'deny', () => getDoc(doc(D, 'jamiyas/j2')));
await t('Bob takes Alice\'s turn without swapping', 'deny', () => updateDoc(doc(B, 'jamiyas/j2'), { 'turns.bob': 1 }));

// ---------- Jam'iya payments ----------
const ago = (days) => Timestamp.fromDate(new Date(Date.now() - days * 86400000));
const pay = (id, o = {}) => ({ id, kind: 'share', round: 1, memberId: 'bob', payerId: 'bob', receiverId: 'carol',
  method: 'cash', status: 'sent', sentAt: Timestamp.now(), hasProof: false, ...o });
const send = (d, jid, p) => updateDoc(doc(d, `jamiyas/${jid}`), { [`payments.${p.id}`]: p, paymentEdited: p.id });
const sendWithProof = (d, jid, p, proof = {}) => {
  const b = writeBatch(d);
  b.update(doc(d, `jamiyas/${jid}`), { [`payments.${p.id}`]: p, paymentEdited: p.id });
  b.set(doc(d, `jamiyas/${jid}/paymentProofs/${p.id}`), { id: p.id, payerId: p.payerId, receiverId: p.receiverId, reference: 'BP-1', imageBase64: 'abc', createdAt: serverTimestamp(), ...proof });
  return b.commit();
};
const answer = (d, jid, id, by, status = 'confirmed') => updateDoc(doc(d, `jamiyas/${jid}`),
  { [`payments.${id}.status`]: status, [`payments.${id}.answeredBy`]: by, [`payments.${id}.answeredAt`]: Timestamp.now(), paymentEdited: id });
const running = { ...jam, memberIds: ['alice', 'bob', 'carol'], turns: { carol: 1, alice: 2, bob: 3 }, status: 'active', currentRound: 1, ledgerStart: 1, startDate: ago(1) };
await env.withSecurityRulesDisabled(async (ctx) => {
  const f = ctx.firestore();
  await setDoc(doc(f, 'jamiyas/m1'), running);
  await setDoc(doc(f, 'jamiyas/m2'), { ...running, startDate: ago(40), payments: {
    old: pay('old', { sentAt: ago(4) }), fresh: pay('fresh', { sentAt: ago(1) }), mine: pay('mine', { memberId: 'alice', payerId: 'alice', sentAt: ago(9) }) } });
  await setDoc(doc(f, 'jamiyas/m3'), { ...running, currentRound: 3, startDate: ago(65) });
  await setDoc(doc(f, 'jamiyas/m4'), { ...running, status: 'completed', currentRound: 3, startDate: ago(90) });
  const { ledgerStart, ...before } = running;
  await setDoc(doc(f, 'jamiyas/m5'), { ...before, startDate: ago(40), paidThisRound: { alice: true } });
});
await t('Bob records a cash payment to Carol', 'allow', () => send(B, 'm1', pay('p1')));
await t('Bob records a bank transfer without its proof', 'deny', () => send(B, 'm1', pay('p2', { method: 'bankTransfer', hasProof: true })));
await t('Bob records a BenefitPay payment with its proof', 'allow', () => sendWithProof(B, 'm1', pay('p3', { method: 'benefitPay', hasProof: true })));
await t('Bob saves a BenefitPay proof with no screenshot', 'deny', () => sendWithProof(B, 'm1', pay('p4', { method: 'benefitPay', hasProof: true }), { imageBase64: null }));
await t('Bob saves a screenshot that is too big', 'deny', () => sendWithProof(B, 'm1', pay('p5', { method: 'benefitPay', hasProof: true }), { imageBase64: 'a'.repeat(700001) }));
await t('Bob records a payment that is already confirmed', 'deny', () => send(B, 'm1', pay('p6', { status: 'confirmed' })));
await t('Bob records a payment in Alice\'s name', 'deny', () => send(B, 'm1', pay('p7', { memberId: 'alice', payerId: 'alice' })));
await t('Bob pays someone whose turn it is not', 'deny', () => send(B, 'm1', pay('p8', { receiverId: 'alice' })));
await t('Bob records a payment for a later round', 'deny', () => send(B, 'm1', pay('p9', { round: 2, receiverId: 'alice' })));
await t('Bob backdates a payment', 'deny', () => send(B, 'm1', pay('p10', { sentAt: ago(3) })));
await t('Bob covers Alice', 'allow', () => send(B, 'm1', pay('p11', { kind: 'cover', memberId: 'alice' })));
await t('Bob records a payment and changes his turn too', 'deny', () => updateDoc(doc(B, 'jamiyas/m1'), { 'payments.p12': pay('p12'), paymentEdited: 'p12', 'turns.bob': 1 }));
await t('Bob changes a payment other than the one he names', 'deny', () => updateDoc(doc(B, 'jamiyas/m1'), { 'payments.p13': pay('p13'), 'payments.p1.status': 'confirmed', paymentEdited: 'p13' }));
await t('Dave (not a member) records a payment', 'deny', () => send(D, 'm1', pay('p14', { memberId: 'dave', payerId: 'dave' })));
await t('Bob confirms his own payment', 'deny', () => answer(B, 'm1', 'p1', 'bob'));
await t('Alice (host) confirms it on the same day', 'deny', () => answer(A, 'm1', 'p1', 'alice'));
await t('Carol confirms it but says Alice answered', 'deny', () => answer(C, 'm1', 'p1', 'alice'));
await t('Carol confirms she received it', 'allow', () => answer(C, 'm1', 'p1', 'carol'));
await t('Carol changes her answer', 'deny', () => answer(C, 'm1', 'p1', 'carol', 'rejected'));
await t('Carol says she did not receive the other one', 'allow', () => answer(C, 'm1', 'p3', 'carol', 'rejected'));
await t('Carol reads the proof', 'allow', () => getDoc(doc(C, 'jamiyas/m1/paymentProofs/p3')));
await t('Alice (host) reads the proof', 'allow', () => getDoc(doc(A, 'jamiyas/m1/paymentProofs/p3')));
await t('Dave (not a member) reads the proof', 'deny', () => getDoc(doc(D, 'jamiyas/m1/paymentProofs/p3')));
await env.withSecurityRulesDisabled(async (ctx) => setDoc(doc(ctx.firestore(), 'jamiyas/m1/paymentProofs/x'), { id: 'x', payerId: 'alice', receiverId: 'carol', reference: 'r' }));
await t('Bob (another member) reads Alice\'s proof', 'deny', () => getDoc(doc(B, 'jamiyas/m1/paymentProofs/x')));
await t('Bob changes a saved proof', 'deny', () => updateDoc(doc(B, 'jamiyas/m1/paymentProofs/p3'), { reference: 'BP-2' }));
await t('Bob saves a proof without a payment', 'deny', () => setDoc(doc(B, 'jamiyas/m1/paymentProofs/zz'), { id: 'zz', payerId: 'bob', receiverId: 'carol', reference: 'r', imageBase64: 'a' }));
await t('Alice (host) edits a payment as the host', 'deny', () => updateDoc(doc(A, 'jamiyas/m1'), { 'payments.p1.status': 'rejected' }));
await t('Alice (host) moves to the next round early', 'deny', () => updateDoc(doc(A, 'jamiyas/m1'), { currentRound: 2 }));
await t('Alice (host) changes the amount while it runs', 'deny', () => updateDoc(doc(A, 'jamiyas/m1'), { monthlyContribution: 1 }));
await t('Alice (host) renames it while it runs', 'allow', () => updateDoc(doc(A, 'jamiyas/m1'), { name: 'Family' }));
await t('Bob marks himself paid the old way', 'deny', () => updateDoc(doc(B, 'jamiyas/m1'), { 'paidThisRound.bob': true }));
await t('Alice (host) answers after Carol was silent for 3 days', 'deny', () => answer(A, 'm2', 'old', 'alice'));
await t('Alice (host) answers after 1 day', 'deny', () => answer(A, 'm2', 'fresh', 'alice'));
await t('Alice (host) answers for her own payment', 'deny', () => answer(A, 'm2', 'mine', 'alice'));
await t('Bob moves it to round 2 on its date', 'allow', () => updateDoc(doc(B, 'jamiyas/m2'), { currentRound: 2 }));
await t('Bob skips to round 3 before its date', 'deny', () => updateDoc(doc(B, 'jamiyas/m2'), { currentRound: 3 }));
await t('Bob goes back to round 1', 'deny', () => updateDoc(doc(B, 'jamiyas/m2'), { currentRound: 1 }));
await t('Bob finishes it before the last round', 'deny', () => updateDoc(doc(B, 'jamiyas/m2'), { status: 'completed' }));
await t('Bob finishes it in the last round', 'allow', () => updateDoc(doc(B, 'jamiyas/m3'), { status: 'completed' }));
await t('Carol forgives Bob\'s debt', 'allow', () => send(C, 'm4', pay('f1', { kind: 'forgiven', status: 'confirmed', answeredBy: 'carol' })));
await t('Bob forgives his own debt', 'deny', () => send(B, 'm4', pay('f2', { kind: 'forgiven', status: 'confirmed', answeredBy: 'bob' })));
const gotCash = (id, more = {}) => pay(id, { status: 'confirmed', answeredBy: 'carol', answeredAt: Timestamp.now(), ...more });
await t('Carol says she got Bob\'s payment in cash', 'allow', () => send(C, 'm1', gotCash('c1')));
await t('Carol says she got Bob\'s repayment in cash', 'allow', () => send(C, 'm4', gotCash('c2', { kind: 'repayment' })));
await t('Bob says Carol got his cash', 'deny', () => send(B, 'm1', gotCash('c3')));
await t('Bob says it in his own name', 'deny', () => send(B, 'm1', gotCash('c4', { answeredBy: 'bob' })));
await t('Alice (host) says Carol got it', 'deny', () => send(A, 'm1', gotCash('c5', { answeredBy: 'alice' })));
await t('Carol says she got a BenefitPay payment this way', 'deny', () => send(C, 'm1', gotCash('c6', { method: 'benefitPay' })));
await t('Carol says Alice covered Bob in cash', 'deny', () => send(C, 'm1', gotCash('c7', { kind: 'cover', payerId: 'alice' })));
await t('Alice says she got cash in Carol\'s round', 'deny', () => send(A, 'm1', gotCash('c8', { receiverId: 'alice', answeredBy: 'alice' })));
await t('Bob repays after the last round', 'allow', () => send(B, 'm4', pay('r1', { kind: 'repayment' })));
await t('Bob records that debt reminders went out', 'allow', () => updateDoc(doc(B, 'jamiyas/m4'), { debtNoticeWeek: 2900 }));
// Notices still go out when an earlier round's reminder or late notice is on record.
await env.withSecurityRulesDisabled(async (ctx) => {
  await setDoc(doc(ctx.firestore(), 'jamiyas/m7'), { ...running, currentRound: 2, startDate: ago(35), remindedRound: 1, lateNoticeRound: 1 });
  await setDoc(doc(ctx.firestore(), 'jamiyas/m8'), { ...running, status: 'completed', currentRound: 3, startDate: ago(90), remindedRound: 2, lateNoticeRound: 1 });
});
await t('Bob records the round 2 late notice', 'allow', () => updateDoc(doc(B, 'jamiyas/m7'), { noticeKey: '2.late.3' }));
await t('Bob records the round 2 due reminder', 'allow', () => updateDoc(doc(B, 'jamiyas/m7'), { remindedRound: 2 }));
await t('Bob records a reminder for a later round', 'deny', () => updateDoc(doc(B, 'jamiyas/m7'), { remindedRound: 3 }));
await t('Bob records that Carol was reminded to answer', 'allow', () => updateDoc(doc(B, 'jamiyas/m7'), { answerReminders: { p1: 1 } }));
await t('Bob records weekly debt reminders after the last round', 'allow', () => updateDoc(doc(B, 'jamiyas/m8'), { debtNoticeWeek: 2900 }));
await t('An older Jamiya: Bob still marks himself paid', 'allow', () => updateDoc(doc(B, 'jamiyas/m5'), { 'paidThisRound.bob': true }));
await t('An older Jamiya: records start wherever Bob likes', 'deny', () => updateDoc(doc(B, 'jamiyas/m5'), { currentRound: 2, ledgerStart: 2 }));
await t('An older Jamiya moves on and starts recording', 'allow', () => updateDoc(doc(B, 'jamiyas/m5'), { currentRound: 2, ledgerStart: 1 }));
await env.withSecurityRulesDisabled(async (ctx) => setDoc(doc(ctx.firestore(), 'jamiyas/m6'), { ...jam, rulesAccepted: { alice: ago(1) } }));
await t('Bob joins with the code and accepts the rules', 'allow', () => updateDoc(doc(B, 'jamiyas/m6'), { memberIds: arrayUnion('bob'), 'rulesAccepted.bob': Timestamp.now() }));
await t('Carol joins and accepts for Dave', 'deny', () => updateDoc(doc(C, 'jamiyas/m6'), { memberIds: arrayUnion('carol'), 'rulesAccepted.dave': Timestamp.now() }));
await t('Bob takes back Alice\'s acceptance', 'deny', () => updateDoc(doc(B, 'jamiyas/m6'), { 'rulesAccepted.alice': deleteField() }));
// Five members and data shaped like a real Jam'iya: started before payments were recorded (or after),
// start date moved back, real ids, a full-size screenshot and other payments already saved.
{
  const ids = { alice: 'AliceHostUid0123456789abcdef', bob: 'BobMemberUid0123456789abcdef', carol: 'CarolMemberUid0123456789abcd',
    dave: 'DaveMemberUid0123456789abcde', eve: 'EveMemberUid0123456789abcdef' };
  const [a, b, c, d, e] = Object.values(ids);
  const BIG = 'a'.repeat(640000); // the largest screenshot the app sends
  const five = (receiver, others) => ({ name: 'Office circle', description: 'Monthly', hostId: a, memberIds: [a, b, c, d, e], memberCount: 5,
    monthlyContribution: 50000, status: 'active', joinCode: 'J-7K2Q8', invitedIds: [], createdAt: ago(20), currentRound: 1,
    turns: Object.fromEntries([receiver, ...others].map((id, i) => [id, i + 1])), remindedRound: 1, lateNoticeRound: 1 });
  const shapes = {
    'started before the update': { paidThisRound: { [d]: true } },
    'started after it': { paidThisRound: {}, ledgerStart: 1, noticeKey: '1.owed', debtNoticeWeek: 2900, hostAskedIds: ['q1'], answerReminders: { q1: 2 },
      rulesAccepted: { [a]: ago(20), [b]: ago(19), [c]: ago(18) },
      paymentEdited: 'q2', payments: {
        q1: pay('q1', { memberId: d, payerId: d, receiverId: 'RECEIVER', status: 'confirmed', sentAt: ago(9), answeredAt: ago(8), answeredBy: 'RECEIVER' }),
        q2: pay('q2', { memberId: b, payerId: b, receiverId: 'RECEIVER', status: 'rejected', sentAt: ago(7), answeredAt: ago(6), answeredBy: 'RECEIVER' }) } },
  };
  let n = 0;
  for (const [who, receiver, others] of [['the host', a, [b, c, d, e]], ['another member', c, [a, b, d, e]]]) {
    for (const [shape, extra] of Object.entries(shapes)) {
      for (const [kind, days] of [['share', 1], ['repayment', 14]]) {
        for (const proof of [false, true]) {
          const jid = `five${++n}`;
          const data = { ...five(receiver, others), ...extra, startDate: ago(days) };
          if (data.payments) data.payments = Object.fromEntries(Object.entries(data.payments).map(([id, p]) =>
            [id, { ...p, receiverId: receiver, answeredBy: receiver }]));
          await env.withSecurityRulesDisabled(async (ctx) => setDoc(doc(ctx.firestore(), `jamiyas/${jid}`), data));
          const about = `5 members, ${shape}, ${who} receives, ${kind}${proof ? ' with a screenshot' : ' in cash'}`;
          for (const [id, status] of [['new1', 'rejected'], ['new2', 'confirmed']]) {
            const p = pay(id, { kind, memberId: b, payerId: b, receiverId: receiver, method: proof ? 'benefitPay' : 'cash', hasProof: proof });
            await t(`${about}: sent`, 'allow', () => proof ? sendWithProof(db(b), jid, p, { imageBase64: BIG }) : send(db(b), jid, p));
            await t(`${about}: ${status === 'confirmed' ? 'confirmed' : 'not received'}`, 'allow', () => answer(db(receiver), jid, id, receiver, status));
          }
        }
      }
    }
  }
}
// A payment the receiver says didn't arrive: its proof stays readable for the payer, the receiver and the host only.
await env.withSecurityRulesDisabled(async (ctx) => setDoc(doc(ctx.firestore(), 'jamiyas/refused1'),
  { ...running, memberIds: ['alice', 'bob', 'carol', 'erin'], turns: { carol: 1, alice: 2, bob: 3, erin: 4 }, memberCount: 4, startDate: ago(10) }));
for (const [kind, o] of [['share', {}], ['repayment', {}], ['cover', { memberId: 'erin' }]]) {
  const id = `refused-${kind}`, path = `jamiyas/refused1/paymentProofs/${id}`;
  await t(`Not received (${kind}): Bob sends it with its proof`, 'allow', () => sendWithProof(B, 'refused1', pay(id, { kind, method: 'benefitPay', hasProof: true, ...o })));
  await t(`Not received (${kind}): Carol says it did not arrive`, 'allow', () => answer(C, 'refused1', id, 'carol', 'rejected'));
  await t(`Not received (${kind}): Alice (host) reads its proof`, 'allow', () => getDoc(doc(A, path)));
  await t(`Not received (${kind}): Carol (receiver) reads its proof`, 'allow', () => getDoc(doc(C, path)));
  await t(`Not received (${kind}): Bob (who paid) reads its proof`, 'allow', () => getDoc(doc(B, path)));
  await t(`Not received (${kind}): Erin (another member) reads its proof`, 'deny', () => getDoc(doc(db('erin'), path)));
  await t(`Not received (${kind}): Alice (host) answers it instead`, 'deny', () => answer(A, 'refused1', id, 'alice'));
}
// Covering a debt from an earlier round (round 3 runs; round 1 was Carol's turn).
await env.withSecurityRulesDisabled(async (ctx) => {
  const f = ctx.firestore();
  const data = { ...running, currentRound: 3, startDate: ago(65), paymentEdited: 'gone',
    payments: { gone: pay('gone', { memberId: 'alice', payerId: 'alice', status: 'rejected', sentAt: ago(60) }) } };
  await setDoc(doc(f, 'jamiyas/earlier1'), data);
  await setDoc(doc(f, 'jamiyas/earlier2'), { ...data, status: 'completed' });
});
const cover = (id, o = {}) => pay(id, { kind: 'cover', memberId: 'alice', ...o });
await t('Earlier round: Bob covers Alice in cash', 'allow', () => send(B, 'earlier1', cover('c1')));
await t('Earlier round: Bob covers Alice with a screenshot', 'allow', () => sendWithProof(B, 'earlier1', cover('c2', { method: 'benefitPay', hasProof: true })));
await t('Earlier round: Carol (who receives it) covers Alice', 'deny', () => send(C, 'earlier1', cover('c3', { payerId: 'carol' })));
await t('Earlier round: Alice covers herself', 'deny', () => send(A, 'earlier1', cover('c4', { payerId: 'alice' })));
await t('Earlier round: Bob covers Alice but pays someone else', 'deny', () => send(B, 'earlier1', cover('c5', { receiverId: 'bob' })));
await t('Earlier round: Dave (not a member) covers Alice', 'deny', () => send(D, 'earlier1', cover('c6', { payerId: 'dave' })));
await t('Earlier round: Carol did not receive the first', 'allow', () => answer(C, 'earlier1', 'c1', 'carol', 'rejected'));
await t('Earlier round: Carol confirms the second', 'allow', () => answer(C, 'earlier1', 'c2', 'carol'));
await t('Earlier round: Alice repays Bob, who covered her', 'allow', () => send(A, 'earlier1', pay('c7', { kind: 'repayment', memberId: 'alice', payerId: 'alice', receiverId: 'bob' })));
await t('Earlier round: Bob confirms it', 'allow', () => answer(B, 'earlier1', 'c7', 'bob'));
await t('Finished Jamiya: Bob covers Alice', 'allow', () => send(B, 'earlier2', cover('c8')));
// Profiles, payments, notifications
await t('Bob reads Alice\'s profile (names in groups)', 'allow', () => getDoc(doc(B, 'users/alice')));
await t('Bob lists every user profile', 'deny', () => getDocs(collection(B, 'users')));
await t('Bob reads Alice\'s private people list', 'deny', () => getDocs(collection(B, 'users/alice/people')));
await t('Bob sends Alice a notification (they share a Jam\'iya)', 'allow', () => setDoc(doc(B, 'users/alice/notifications/n1'), { title: 'Joined', isRead: false, module: 'jamiya', groupId: 'j2' }));
await t('Bob sends Alice a notification with no shared group', 'deny', () => setDoc(doc(B, 'users/alice/notifications/n0'), { title: 'Hi', isRead: false }));
await t('Bob edits Alice\'s notification', 'deny', () => updateDoc(doc(B, 'users/alice/notifications/n1'), { title: 'Edited' }));
await t('Alice records her payment', 'allow', () => setDoc(doc(A, 'payments/p1'), { payerId: 'alice', amount: 50000, groupId: 'j1' }));
await t('Alice lists her own payments', 'allow', () => getDocs(query(collection(A, 'payments'), where('payerId', '==', 'alice'))));
await t('Carol reads Alice\'s payment record', 'deny', () => getDoc(doc(C, 'payments/p1')));
await t('Carol lists all payments', 'deny', () => getDocs(collection(C, 'payments')));
await t('Alice registers her phone in the index', 'allow', () => setDoc(doc(A, 'phoneIndex/97339123456'), { userId: 'alice' }));
await t('Bob overwrites Alice\'s phone entry', 'deny', () => setDoc(doc(B, 'phoneIndex/97339123456'), { userId: 'bob' }));
await t('Bob looks up one number', 'allow', () => getDoc(doc(B, 'phoneIndex/97339123456')));
await t('Bob lists the phone index', 'deny', () => getDocs(collection(B, 'phoneIndex')));
await t('Signed-out phone checks whether one number has an account', 'allow', () => getDoc(doc(anon, 'phoneIndex/97339123456')));
await t('Signed-out phone lists the phone index', 'deny', () => getDocs(collection(anon, 'phoneIndex')));
await t('Signed-out phone writes a phone entry', 'deny', () => setDoc(doc(anon, 'phoneIndex/36000000'), { userId: 'x' }));
// Login email lookup (number → email), readable before sign-in
const alicePhone = env.authenticatedContext('alice', { phone_number: '+97339123456' }).firestore();
await t('Alice saves her login email for her own number', 'allow', () => setDoc(doc(alicePhone, 'loginEmails/39123456'), { userId: 'alice', email: 'alice@example.com' }));
await t('Bob saves a login email for Alice\'s number', 'deny', () => setDoc(doc(B, 'loginEmails/39123456'), { userId: 'bob', email: 'bob@example.com' }));
await t('Alice saves a login email for a number that isn\'t hers', 'deny', () => setDoc(doc(alicePhone, 'loginEmails/36000000'), { userId: 'alice', email: 'alice@example.com' }));
await t('Signed-out phone looks up one number to log in', 'allow', () => getDoc(doc(anon, 'loginEmails/39123456')));
await t('Signed-out phone lists every login email', 'deny', () => getDocs(collection(anon, 'loginEmails')));
await t('Alice changes her login email', 'allow', () => setDoc(doc(alicePhone, 'loginEmails/39123456'), { userId: 'alice', email: 'alice@example.com' }));

// Invitation reminders: host only, invited members only, server time, 30 minutes apart
await env.withSecurityRulesDisabled(async (ctx) => {
  const f = ctx.firestore();
  await setDoc(doc(f, 'jamiyas/r1'), { ...jam, memberIds: ['alice', 'bob', 'carol'], invitedIds: ['bob'] });
  await setDoc(doc(f, 'jamiyas/r2'), { ...jam, memberIds: ['alice', 'bob', 'carol'], invitedIds: ['bob', 'carol'] });
  await setDoc(doc(f, 'jamiyas/r2/inviteReminders/bob'), { id: 'bob', lastSentAt: Timestamp.fromDate(new Date(Date.now() - 31 * 60000)), sentBy: 'alice' });
  await setDoc(doc(f, 'jamiyas/r2/inviteReminders/carol'), { id: 'carol', lastSentAt: Timestamp.fromDate(new Date(Date.now() - 5 * 60000)), sentBy: 'alice' });
});
const remind = (ctx, jid, member, sender = 'alice', stamp = true, at = serverTimestamp()) => {
  const batch = writeBatch(ctx);
  if (stamp) batch.set(doc(ctx, `jamiyas/${jid}/inviteReminders/${member}`), { id: member, lastSentAt: at, sentBy: sender });
  batch.set(doc(ctx, `users/${member}/notifications/rem-${jid}-${Math.random()}`),
    { kind: 'invitationReminder', module: 'jamiya', title: 'Reminder', body: '', groupId: jid, isRead: false, fromUserId: sender, createdAt: serverTimestamp() });
  return batch.commit();
};
await t('Alice (host) reminds invited Bob', 'allow', () => remind(A, 'r1', 'bob'));
await t('Alice reminds Bob again straight away', 'deny', () => remind(A, 'r1', 'bob'));
await t('Alice sends a reminder notification without the stamp', 'deny', () => remind(A, 'r1', 'bob', 'alice', false));
await t('Carol (not the host) reminds Bob', 'deny', () => remind(C, 'r1', 'bob', 'carol'));
await t('Alice reminds Carol, who already joined', 'deny', () => remind(A, 'r1', 'carol'));
await t('Alice stamps a reminder with her phone\'s clock', 'deny', () => remind(A, 'r2', 'bob', 'alice', true, Timestamp.now()));
await t('Alice reminds Bob 31 minutes after the last one', 'allow', () => remind(A, 'r2', 'bob'));
await t('Alice reminds Carol 5 minutes after the last one', 'deny', () => remind(A, 'r2', 'carol'));
await t('Bob reads the host\'s reminder stamps', 'deny', () => getDoc(doc(B, 'jamiyas/r2/inviteReminders/bob')));
await t('Alice reads her reminder stamp', 'allow', () => getDoc(doc(A, 'jamiyas/r2/inviteReminders/bob')));
await t('Bob sends a notification signed as Alice', 'deny', () => setDoc(doc(B, 'users/carol/notifications/fake'), { title: 'Hi', isRead: false, fromUserId: 'alice' }));
// Payment reminders: the host and whoever is owed share one stamp per member, an hour apart.
// Alice hosts and receives round 3, Bob received round 1, Carol round 2 (now), Frank round 4.
{
  const F = db('frank'), E = db('erin');
  const ago = (minutes) => Timestamp.fromDate(new Date(Date.now() - minutes * 60000));
  const running = { ...jam, memberCount: 4, memberIds: ['alice', 'bob', 'carol', 'frank'], status: 'active', currentRound: 2, ledgerStart: 1,
    turns: { alice: 3, bob: 1, carol: 2, frank: 4 },
    payments: { cov: { id: 'cov', kind: 'cover', round: 1, memberId: 'carol', payerId: 'frank', receiverId: 'bob', method: 'cash', status: 'confirmed', sentAt: past },
                sentCov: { id: 'sentCov', kind: 'cover', round: 1, memberId: 'alice', payerId: 'frank', receiverId: 'bob', method: 'cash', status: 'sent', sentAt: past } } };
  await env.withSecurityRulesDisabled(async (ctx) => {
    const f = ctx.firestore();
    for (const id of ['pr1', 'pr2', 'pr3', 'pr4', 'pr5']) await setDoc(doc(f, `jamiyas/${id}`), running);
    await setDoc(doc(f, 'jamiyas/prDone'), { ...running, status: 'completed', currentRound: 4 });
    await setDoc(doc(f, 'jamiyas/prWait'), { ...running, status: 'waiting', currentRound: 0, payments: {} });
    await setDoc(doc(f, 'jamiyas/pr2/paymentReminders/bob'), { id: 'bob', lastSentAt: ago(61), sentBy: 'alice', round: 2 });
    await setDoc(doc(f, 'jamiyas/pr2/paymentReminders/frank'), { id: 'frank', lastSentAt: ago(55), sentBy: 'alice', round: 2 });
  });
  const pay = (ctx, jid, member, sender, extra = {}) => {
    const batch = writeBatch(ctx);
    batch.set(doc(ctx, `jamiyas/${jid}/paymentReminders/${member}`), { id: member, lastSentAt: serverTimestamp(), sentBy: sender, round: 2, ...extra });
    batch.set(doc(ctx, `users/${member}/notifications/pay-${jid}-${Math.random()}`),
      { kind: 'reminder', event: 'paymentReminder', module: 'jamiya', title: 'Reminder', body: '', groupId: jid, isRead: false, fromUserId: sender, createdAt: serverTimestamp() });
    return batch.commit();
  };
  await t('Payment reminder: Frank finds no stamp yet (the rule is live)', 'allow', () => getDoc(doc(F, 'jamiyas/pr1/paymentReminders/bob')));
  await t('Payment reminder: Erin, not a member, looks for a stamp', 'deny', () => getDoc(doc(E, 'jamiyas/pr1/paymentReminders/bob')));
  await t('Payment reminder: Alice (host) reminds Bob', 'allow', () => pay(A, 'pr1', 'bob', 'alice'));
  await t('Payment reminder: Alice reminds Bob again straight away', 'deny', () => pay(A, 'pr1', 'bob', 'alice'));
  await t('Payment reminder: Carol (receiver) reminds Bob right after Alice did', 'deny', () => pay(C, 'pr1', 'bob', 'carol'));
  await t('Payment reminder: Carol (receiver) reminds Frank', 'allow', () => pay(C, 'pr1', 'frank', 'carol'));
  await t('Payment reminder: Alice reminds Frank right after Carol did', 'deny', () => pay(A, 'pr1', 'frank', 'alice'));
  await t('Payment reminder: Alice and Carol remind Bob at the same moment, one goes through', 'allow', async () => {
    const r = await Promise.allSettled([pay(A, 'pr3', 'bob', 'alice'), pay(C, 'pr3', 'bob', 'carol')]);
    if (r.filter(x => x.status === 'fulfilled').length !== 1) throw new Error('sent ' + r.filter(x => x.status === 'fulfilled').length);
  });
  await t('Payment reminder: Carol reminds Bob 61 minutes after Alice', 'allow', () => pay(C, 'pr2', 'bob', 'carol'));
  await t('Payment reminder: Carol reminds Frank 55 minutes after Alice', 'deny', () => pay(C, 'pr2', 'frank', 'carol'));
  await t('Payment reminder: Frank (neither host nor owed) reminds Bob', 'deny', () => pay(F, 'pr4', 'bob', 'frank'));
  await t('Payment reminder: Carol reminds herself', 'deny', () => pay(C, 'pr4', 'carol', 'carol'));
  await t('Payment reminder: Alice (host) reminds Carol about Carol\'s own round', 'deny', () => pay(A, 'pr4', 'carol', 'alice'));
  await t('Payment reminder: Alice reminds Erin, who isn\'t a member', 'deny', () => pay(A, 'pr4', 'erin', 'alice'));
  await t('Payment reminder: Erin, not a member, reminds Bob', 'deny', () => pay(E, 'pr4', 'bob', 'erin'));
  await t('Payment reminder: Carol stamps it as Alice', 'deny', () => pay(C, 'pr4', 'bob', 'alice'));
  await t('Payment reminder: Alice uses her phone\'s clock', 'deny', () => pay(A, 'pr4', 'bob', 'alice', { lastSentAt: ago(30) }));
  await t('Payment reminder: Alice adds another field', 'deny', () => pay(A, 'pr4', 'bob', 'alice', { note: 'x' }));
  await t('Payment reminder: Alice reminds about a round that hasn\'t come', 'deny', () => pay(A, 'pr4', 'bob', 'alice', { round: 3 }));
  await t('Payment reminder: Bob is owed from round 1 and reminds Frank', 'allow', () => pay(B, 'pr4', 'frank', 'bob', { round: 1 }));
  await t('Payment reminder: Bob reminds Alice about round 2, which wasn\'t his', 'deny', () => pay(B, 'pr4', 'alice', 'bob'));
  await t('Payment reminder: Frank covered Carol and reminds her', 'allow', () => pay(F, 'pr5', 'carol', 'frank', { round: 1, coverId: 'cov' }));
  await t('Payment reminder: Frank uses his cover of Carol to remind Bob', 'deny', () => pay(F, 'pr5', 'bob', 'frank', { round: 1, coverId: 'cov' }));
  await t('Payment reminder: Frank\'s cover of Alice isn\'t confirmed yet', 'deny', () => pay(F, 'pr5', 'alice', 'frank', { round: 1, coverId: 'sentCov' }));
  await t('Payment reminder: Frank reads his own stamp', 'allow', () => getDoc(doc(F, 'jamiyas/pr5/paymentReminders/carol')));
  await t('Payment reminder: Alice (host) lists the stamps', 'allow', () => getDocs(collection(A, 'jamiyas/pr1/paymentReminders')));
  await t('Payment reminder: Carol (receiver) lists the stamps', 'allow', () => getDocs(collection(C, 'jamiyas/pr1/paymentReminders')));
  await t('Payment reminder: Frank (his round hasn\'t come) lists the stamps', 'deny', () => getDocs(collection(F, 'jamiyas/pr1/paymentReminders')));
  await t('Payment reminder: Frank reads the stamp Alice wrote', 'deny', () => getDoc(doc(F, 'jamiyas/pr1/paymentReminders/bob')));
  await t('Payment reminder: Alice deletes a stamp to remind again', 'deny', () => import('firebase/firestore').then(m => m.deleteDoc(doc(A, 'jamiyas/pr1/paymentReminders/bob'))));
  await t('Payment reminder: Bob is owed after the last round', 'allow', () => pay(B, 'prDone', 'frank', 'bob', { round: 1 }));
  await t('Payment reminder: Alice reminds before the start', 'deny', () => pay(A, 'prWait', 'bob', 'alice', { round: 1 }));
  const plain = (ctx, sender, id, extra = {}) => setDoc(doc(ctx, `users/bob/notifications/${id}`),
    { kind: 'reminder', module: 'jamiya', title: 'Your payment is late', body: '', groupId: 'pr1', isRead: false, fromUserId: sender, createdAt: serverTimestamp(), ...extra });
  await t('Automatic late notice from any member still goes out without a stamp', 'allow', () => plain(F, 'frank', 'auto1', { event: 'paymentLate' }));
  await t('An older app still sends the host\'s reminder without a stamp', 'allow', () => plain(A, 'alice', 'old1', { event: 'paymentReminder' }));
}
// Devices (push tokens): only the owner
await t('Alice registers her device', 'allow', () => setDoc(doc(A, 'users/alice/devices/d1'), { id: 'd1', platform: 'ios', pushToken: null, notificationsAllowed: true }));
await t('Bob reads Alice\'s devices', 'deny', () => getDocs(collection(B, 'users/alice/devices')));
await t('Bob adds a device to Alice\'s account', 'deny', () => setDoc(doc(B, 'users/alice/devices/evil'), { id: 'evil', pushToken: 'x' }));
await t('Alice removes her device when signing out', 'allow', () => updateDoc(doc(A, 'users/alice/devices/d1'), { notificationsAllowed: false }).then(() => setDoc(doc(A, 'users/alice/devices/d1'), {})).then(() => import('firebase/firestore').then(m => m.deleteDoc(doc(A, 'users/alice/devices/d1')))));
// Swap requests: valid turns, only the people in it, only while pending
await env.withSecurityRulesDisabled(async (ctx) => setDoc(doc(ctx.firestore(), 'jamiyas/s1'), { ...jam, memberIds: ['alice', 'bob', 'carol'], turns: { alice: 1, bob: 2, carol: 3 } }));
const swap = (from, to, fromRound, toRound, status = 'pending') => ({ fromUserId: from, toUserIds: [to], kind: 'direct', status, fromRound, toRound, createdAt: serverTimestamp() });
await t('Bob asks Alice to swap his turn 2 for her turn 1', 'allow', () => setDoc(doc(B, 'jamiyas/s1/swapRequests/q1'), swap('bob', 'alice', 2, 1)));
await t('Bob asks with a turn he doesn\'t hold', 'deny', () => setDoc(doc(B, 'jamiyas/s1/swapRequests/q2'), swap('bob', 'alice', 3, 1)));
await t('Bob asks for a turn Alice doesn\'t hold', 'deny', () => setDoc(doc(B, 'jamiyas/s1/swapRequests/q3'), swap('bob', 'alice', 2, 3)));
await t('Bob creates a request that is already accepted', 'deny', () => setDoc(doc(B, 'jamiyas/s1/swapRequests/q4'), swap('bob', 'alice', 2, 1, 'accepted')));
await t('Dave (not a member) asks for a swap', 'deny', () => setDoc(doc(D, 'jamiyas/s1/swapRequests/q5'), swap('dave', 'alice', 2, 1)));
await t('Carol (not in the request) cancels it', 'deny', () => updateDoc(doc(C, 'jamiyas/s1/swapRequests/q1'), { status: 'cancelled' }));
await t('Bob changes which turn he asked for', 'deny', () => updateDoc(doc(B, 'jamiyas/s1/swapRequests/q1'), { toRound: 3 }));
await t('Alice declines Bob\'s request', 'allow', () => updateDoc(doc(A, 'jamiyas/s1/swapRequests/q1'), { status: 'declined' }));
await t('Bob reopens the declined request', 'deny', () => updateDoc(doc(B, 'jamiyas/s1/swapRequests/q1'), { status: 'pending' }));

// Lammah: create (L2)
const lam = { title: 'Family Winter Camp', description: '', hostId: 'alice', participantIds: ['alice', 'bob', 'erin'], invitedIds: ['bob', 'erin'],
  approach: 'dateFirst', stage: 'collectingAvailability', joinCode: 'L-7K2Q9', candidateDates: [future], placeTimes: [],
  availability: { alice: [{ day: future, parts: ['maghrib', 'isha'] }] }, dateVotes: {}, venues: [], venueVotes: {},
  childrenCount: {}, optionalCosts: [], createdAt: serverTimestamp() };
await t('Alice creates a people-first Lammah and invites two people', 'allow', () => setDoc(doc(A, 'lammahs/l1'), lam));
await t('Alice creates a place-first Lammah (date vote open)', 'allow', () => setDoc(doc(A, 'lammahs/l2'), { ...lam, approach: 'placeFirst', stage: 'dateVote', availability: {} }));
await t('Alice creates a place-first Lammah (collecting days)', 'allow', () => setDoc(doc(A, 'lammahs/l2b'), { ...lam, approach: 'placeFirst', availability: { alice: [] } }));
await t('Alice creates a Lammah with nobody invited', 'deny', () => setDoc(doc(A, 'lammahs/l3'), { ...lam, participantIds: ['alice'], invitedIds: [] }));
await t('Alice creates a Lammah hosted by Bob', 'deny', () => setDoc(doc(A, 'lammahs/l4'), { ...lam, hostId: 'bob' }));
await t('Alice adds Bob as a member without inviting him', 'deny', () => setDoc(doc(A, 'lammahs/l5'), { ...lam, invitedIds: [] }));
await t('Alice creates a Lammah without herself in it', 'deny', () => setDoc(doc(A, 'lammahs/l6'), { ...lam, participantIds: ['bob'], invitedIds: ['bob'] }));
await t('Alice fills in Bob\'s availability', 'deny', () => setDoc(doc(A, 'lammahs/l7'), { ...lam, availability: { bob: [] } }));
await t('Alice creates a Lammah with votes already in', 'deny', () => setDoc(doc(A, 'lammahs/l8'), { ...lam, dateVotes: { bob: future } }));
await t('Alice creates a Lammah that is already confirmed', 'deny', () => setDoc(doc(A, 'lammahs/l9'), { ...lam, stage: 'confirmed' }));
await t('Alice creates a Lammah with no name', 'deny', () => setDoc(doc(A, 'lammahs/l10'), { ...lam, title: '' }));
await t('Alice lists her Lammahs (participantIds contains alice)', 'allow', () => getDocs(query(collection(A, 'lammahs'), where('participantIds', 'array-contains', 'alice'))));
await t('Bob (invited) reads the Lammah', 'allow', () => getDoc(doc(B, 'lammahs/l1')));
await t('Carol (not invited) previews the open Lammah', 'allow', () => getDoc(doc(C, 'lammahs/l1')));
await t('Alice creates the Lammah join code entry', 'allow', () => setDoc(doc(A, 'joinCodes/L7K2Q9'), { id: 'L7K2Q9', module: 'lammah', groupId: 'l1', hostId: 'alice' }));

// Qattah: members only pay their own share, with a receipt saved in the same write
const qat = { title: 'Dinner', kind: 'equal', hostId: 'alice', participantIds: ['alice', 'bob', 'carol'], status: 'open',
  total: 30000, shares: { alice: 10000, bob: 10000, carol: 10000 }, paid: { alice: 10000 }, items: [], voteOptions: [], votes: {} };
const qpay = (id, o = {}) => ({ id, payerId: 'bob', amount: 10000, method: 'cash', status: 'sent', sentAt: Timestamp.now(), hasProof: false, ...o });
const qsend = (d, qid, p) => updateDoc(doc(d, `qattahs/${qid}`), { [`payments.${p.id}`]: p, paymentEdited: p.id });
const receipt = (payer, qid, amount) => ({ payerId: payer, amount, method: 'applePay', module: 'qattah', groupId: qid, status: 'succeeded' });
// Pays `amount` into Qattah `qid` (paid goes up + receipt, in one batch), as `ctx` / `payer`.
const payQ = (ctx, payer, qid, rid, newPaid, amount) => {
  const b = writeBatch(ctx);
  b.update(doc(ctx, `qattahs/${qid}`), { [`paid.${payer}`]: newPaid, lastPaymentId: rid });
  b.set(doc(ctx, `payments/${rid}`), receipt(payer, qid, amount));
  return b.commit();
};
await t('Alice creates an equal split (only her own share paid)', 'allow', () => setDoc(doc(A, 'qattahs/q1'), qat));
await t('Alice creates a Qattah with an empty payment map', 'allow', () => setDoc(doc(A, 'qattahs/emptyPay'), { ...qat, payments: {} }));
await t('Alice creates a Qattah with null optional fields', 'allow', () => setDoc(doc(A, 'qattahs/nullPay'),
  { ...qat, payments: null, paymentEdited: null, closeRequestedAt: null, lastRemindedAt: null }));
for (const [field, value] of Object.entries({
  payments: { fake: qpay('fake') }, paymentEdited: 'fake', closeRequestedAt: Timestamp.now(), lastRemindedAt: Timestamp.now(),
})) {
  await t(`Alice creates a Qattah with ${field} already set`, 'deny', () => setDoc(doc(A, `qattahs/new_${field}`), { ...qat, [field]: value }));
}
await t('Bob pays part of his share with a new receipt', 'allow', () => payQ(B, 'bob', 'emptyPay', 'partial', 3000, 3000));
await t('Bob counts the same receipt twice', 'deny', () => updateDoc(doc(B, 'qattahs/emptyPay'), { 'paid.bob': 6000, lastPaymentId: 'partial' }));
await t('Alice creates a Qattah with Bob already marked paid', 'deny', () => setDoc(doc(A, 'qattahs/q2'), { ...qat, paid: { alice: 10000, bob: 10000 } }));
await t('Alice creates a Qattah hosted by Bob', 'deny', () => setDoc(doc(A, 'qattahs/q3'), { ...qat, hostId: 'bob' }));
await t('Alice creates a Qattah without herself in it', 'deny', () => setDoc(doc(A, 'qattahs/q4'), { ...qat, participantIds: ['bob', 'carol'] }));
await t('Alice creates a Qattah with a share for someone not in it', 'deny', () => setDoc(doc(A, 'qattahs/q5'), { ...qat, shares: { ...qat.shares, dave: 1 } }));
await t('Alice creates a Qattah that is already closed', 'deny', () => setDoc(doc(A, 'qattahs/q6'), { ...qat, status: 'closed' }));
await t('Alice creates a Lammah cost Qattah (custom, nothing paid)', 'allow', () => setDoc(doc(A, 'qattahs/q7'), { ...qat, kind: 'custom', paid: {}, linkedLammahId: 'l1' }));
await t('Alice creates a target collection', 'allow', () => setDoc(doc(A, 'qattahs/q8'), { ...qat, kind: 'target', total: 0, target: 50000, shares: {}, paid: {} }));
await t('Bob marks himself paid without paying', 'deny', () => updateDoc(doc(B, 'qattahs/q1'), { 'paid.bob': 10000 }));
await t('Bob saves a receipt without paying into the Qattah', 'deny', () => setDoc(doc(B, 'payments/r0'), receipt('bob', 'q1', 10000)));
await t('Bob pays more than the receipt says', 'deny', () => payQ(B, 'bob', 'q1', 'r1', 10000, 5000));
await t('Carol pays more than her share', 'deny', () => payQ(C, 'carol', 'q1', 'r2', 20000, 20000));
await t('Bob pays his share with a receipt', 'allow', () => payQ(B, 'bob', 'q1', 'r3', 10000, 10000));
await t('Bob reads his receipt', 'allow', () => getDoc(doc(B, 'payments/r3')));
await t('Bob marks Carol as paid', 'deny', () => updateDoc(doc(B, 'qattahs/q1'), { 'paid.carol': 10000 }));
await t('Bob changes Carol\'s share', 'deny', () => updateDoc(doc(B, 'qattahs/q1'), { 'shares.carol': 1 }));
await t('Bob closes the Qattah', 'deny', () => updateDoc(doc(B, 'qattahs/q1'), { status: 'closed' }));
await t('Bob makes himself the host', 'deny', () => updateDoc(doc(B, 'qattahs/q1'), { hostId: 'bob' }));
await t('Bob removes Carol from the Qattah', 'deny', () => updateDoc(doc(B, 'qattahs/q1'), { participantIds: ['alice', 'bob'] }));
await t('Dave (not in it) pays into the Qattah', 'deny', () => payQ(D, 'dave', 'q1', 'r4', 10000, 10000));
await t('Bob contributes to the target collection with a receipt', 'allow', () => payQ(B, 'bob', 'q8', 'r5', 5000, 5000));
await t('Bob contributes again (more than nothing, any amount)', 'allow', () => payQ(B, 'bob', 'q8', 'r6', 12000, 7000));
await t('Alice (host) marks Carol paid in cash', 'allow', () => updateDoc(doc(A, 'qattahs/q1'), { 'paid.carol': 10000 }));
await t('Alice (host) undoes the cash mark', 'allow', () => updateDoc(doc(A, 'qattahs/q1'), { 'paid.carol': deleteField() }));
await t('Alice (host) changes the total after creating it', 'deny', () => updateDoc(doc(A, 'qattahs/q1'), { total: 1 }));
await t('Alice (host) deletes it after Bob paid', 'deny', () => import('firebase/firestore').then(m => m.deleteDoc(doc(A, 'qattahs/q1'))));
// Bob paid, Carol didn't: closing needs Bob's yes
const yesQ = (ctx, who, qid) => updateDoc(doc(ctx, `qattahs/${qid}`), { closeApprovals: arrayUnion(who) });
await t('Alice (host) closes it without Bob, who paid', 'deny', () => updateDoc(doc(A, 'qattahs/q1'), { status: 'closed' }));
await t('Alice says yes for Bob', 'deny', () => yesQ(A, 'bob', 'q1'));
await t('Bob says yes before being asked', 'deny', () => yesQ(B, 'bob', 'q1'));
await t('Alice (host) asks to close', 'allow', () => updateDoc(doc(A, 'qattahs/q1'), { closeRequestedAt: serverTimestamp() }));
await t('Carol, who didn\'t pay, answers', 'deny', () => yesQ(C, 'carol', 'q1'));
await t('Bob says yes for Carol', 'deny', () => yesQ(B, 'carol', 'q1'));
await t('Bob says no', 'allow', () => updateDoc(doc(B, 'qattahs/q1'), { closeRequestedAt: deleteField(), closeApprovals: [] }));
await t('Alice closes it after Bob\'s no', 'deny', () => updateDoc(doc(A, 'qattahs/q1'), { status: 'closed' }));
await t('Alice asks again', 'allow', () => updateDoc(doc(A, 'qattahs/q1'), { closeRequestedAt: serverTimestamp() }));
await t('Bob closes it without saying yes', 'deny', () => updateDoc(doc(B, 'qattahs/q1'), { status: 'closed' }));
await t('Bob says yes and finalises it', 'deny', () => updateDoc(doc(B, 'qattahs/q1'), { closeApprovals: ['bob'], status: 'finalised' }));
await env.withSecurityRulesDisabled(async (ctx) => {
  const asked = { closeRequestedAt: Timestamp.now(), closeApprovals: [] };
  await setDoc(doc(ctx.firestore(), 'qattahs/ly1'), { ...qat, ...asked, paid: { alice: 10000, bob: 10000, carol: 500 } });
  await setDoc(doc(ctx.firestore(), 'qattahs/ly2'), { ...qat, paid: { alice: 10000, bob: 10000 } });
});
const yesClose = (ctx, who, qid) => updateDoc(doc(ctx, `qattahs/${qid}`), { closeApprovals: arrayUnion(who), status: 'closed' });
await t('Bob closes it with his yes while Carol hasn\'t answered', 'deny', () => yesClose(B, 'bob', 'ly1'));
await t('Bob only says yes', 'allow', () => yesQ(B, 'bob', 'ly1'));
await t('Carol\'s last yes closes it', 'allow', () => yesClose(C, 'carol', 'ly1'));
await t('Carol tells the host it closed', 'allow', () => setDoc(doc(C, 'users/alice/notifications/ly1'), { title: 'Closed', isRead: false, kind: 'general', module: 'qattah', groupId: 'ly1', fromUserId: 'carol' }));
await t('Bob closes one the host never asked to close', 'deny', () => yesClose(B, 'bob', 'ly2'));
await t('Bob says yes', 'allow', () => yesQ(B, 'bob', 'q1'));
await t('Alice (host) closes the Qattah', 'allow', () => updateDoc(doc(A, 'qattahs/q1'), { status: 'closed' }));
await t('Alice (host) reopens it', 'deny', () => updateDoc(doc(A, 'qattahs/q1'), { status: 'open' }));
await t('Alice (host) changes who paid after closing', 'deny', () => updateDoc(doc(A, 'qattahs/q1'), { 'paid.carol': 10000 }));
await t('Carol pays after it was closed', 'deny', () => payQ(C, 'carol', 'q1', 'r7', 10000, 10000));
await t('Alice deletes a Qattah nobody else paid into', 'allow', () => import('firebase/firestore').then(m => m.deleteDoc(doc(A, 'qattahs/q7'))));
await t('Alice records a payment of nothing', 'deny', () => setDoc(doc(A, 'payments/p0'), { payerId: 'alice', amount: 0, groupId: 'j1' }));

// Qattah: cash receipts by the host, hourly reminders, close
await env.withSecurityRulesDisabled(async (ctx) => setDoc(doc(ctx.firestore(), 'qattahs/c1'), { ...qat, paid: { alice: 10000, bob: 10000 } }));
const cash = (payer, by, qid, amount) => ({ payerId: payer, amount, method: 'cash', module: 'qattah', groupId: qid, status: 'succeeded', recordedBy: by });
await t('Alice (host) saves Bob\'s cash receipt after marking him paid', 'allow', () => setDoc(doc(A, 'payments/k1'), cash('bob', 'alice', 'c1', 10000)));
await t('Alice (host) reads the cash receipt she saved, for Received in Payment history', 'allow', () => getDoc(doc(A, 'payments/k1')));
await t('Carol reads a cash receipt saved by Alice for Bob', 'deny', () => getDoc(doc(C, 'payments/k1')));
await t('Alice saves a cash receipt for Carol, who isn\'t marked paid', 'deny', () => setDoc(doc(A, 'payments/k2'), cash('carol', 'alice', 'c1', 10000)));
await t('Bob (not host) saves a cash receipt for himself', 'deny', () => setDoc(doc(B, 'payments/k3'), cash('bob', 'bob', 'c1', 10000)));
await t('Carol saves a cash receipt signed as Alice', 'deny', () => setDoc(doc(C, 'payments/k4'), cash('bob', 'alice', 'c1', 10000)));
await t('Bob saves a Qattah receipt in Alice\'s name', 'deny', () => setDoc(doc(B, 'payments/k5'), receipt('alice', 'c1', 10000)));
const remindQ = (ctx, qid, member, stamp) => {
  const b = writeBatch(ctx);
  if (stamp) b.set(doc(ctx, `qattahs/${qid}`), { lastRemindedAt: serverTimestamp() }, { merge: true });
  b.set(doc(ctx, `users/${member}/notifications/qr-${Math.random()}`), { title: 'Reminder', isRead: false, kind: 'reminder', module: 'qattah', groupId: qid, fromUserId: 'alice', createdAt: serverTimestamp() });
  return b.commit();
};
await t('Alice reminds Carol without the hourly stamp', 'deny', () => remindQ(A, 'c1', 'carol', false));
await t('Alice reminds Carol with the stamp', 'allow', () => remindQ(A, 'c1', 'carol', true));
await t('Alice reminds Carol again within the hour', 'deny', () => remindQ(A, 'c1', 'carol', true));
await t('Bob sets the reminder stamp', 'deny', () => setDoc(doc(B, 'qattahs/c1'), { lastRemindedAt: serverTimestamp() }, { merge: true }));
await env.withSecurityRulesDisabled(async (ctx) => {
  await setDoc(doc(ctx.firestore(), 'qattahs/cl1'), { ...qat, paid: { alice: 10000, bob: 10000, carol: 10000 } });
  await setDoc(doc(ctx.firestore(), 'qattahs/cl2'), { ...qat, kind: 'custom', shares: { alice: 10000, bob: 20000, carol: 0 }, paid: { alice: 10000, bob: 20000 } });
  await setDoc(doc(ctx.firestore(), 'qattahs/cl3'), { ...qat, kind: 'flexible', shares: {}, paid: { bob: 500 } });
  await setDoc(doc(ctx.firestore(), 'qattahs/cl4'), { ...qat });
  await updateDoc(doc(ctx.firestore(), 'qattahs/c1'), { closeRequestedAt: serverTimestamp(), closeApprovals: ['bob'] });
});
await t('A fully paid split closes without asking', 'allow', () => updateDoc(doc(A, 'qattahs/cl1'), { status: 'closed' }));
await t('Fully paid, where Carol owes nothing, closes too', 'allow', () => updateDoc(doc(A, 'qattahs/cl2'), { status: 'closed' }));
await t('Bob ends a flexible collection', 'deny', () => updateDoc(doc(B, 'qattahs/cl3'), { status: 'closed' }));
await t('Alice ends a flexible collection Bob gave to, without asking', 'allow', () => updateDoc(doc(A, 'qattahs/cl3'), { status: 'closed' }));
await t('Alice closes a split nobody else paid', 'allow', () => updateDoc(doc(A, 'qattahs/cl4'), { status: 'closed' }));
await t('Alice (host) closes it and tells Bob', 'allow', () => updateDoc(doc(A, 'qattahs/c1'), { status: 'closed' }).then(() => setDoc(doc(A, 'users/bob/notifications/cl1'), { title: 'Closed', isRead: false, kind: 'general', module: 'qattah', groupId: 'c1', fromUserId: 'alice' })));

// Limits: BHD 10,000 at most
await t('Alice creates a Qattah over BHD 10,000', 'deny', () => setDoc(doc(A, 'qattahs/big1'), { ...qat, total: 10000001, shares: {}, paid: {} }));
await t('Alice creates a target over BHD 10,000', 'deny', () => setDoc(doc(A, 'qattahs/big2'), { ...qat, kind: 'target', target: 99999999, shares: {}, paid: {} }));
await t('Alice creates a Qattah of exactly BHD 10,000', 'allow', () => setDoc(doc(A, 'qattahs/big3'), { ...qat, total: 10000000, shares: {}, paid: {} }));

// Removing a finished Qattah from your own list
await t('Bob removes the closed Qattah from his list', 'allow', () => updateDoc(doc(B, 'qattahs/c1'), { hiddenFor: arrayUnion('bob') }));
await t('Bob removes it from Carol\'s list', 'deny', () => updateDoc(doc(B, 'qattahs/c1'), { hiddenFor: arrayUnion('carol') }));
await t('Carol clears everyone\'s hidden list', 'deny', () => updateDoc(doc(C, 'qattahs/c1'), { hiddenFor: [] }));
await t('Carol hides it while renaming it', 'deny', () => updateDoc(doc(C, 'qattahs/c1'), { hiddenFor: arrayUnion('carol'), title: 'X' }));
await t('Alice (host) removes the closed Qattah from her list', 'allow', () => updateDoc(doc(A, 'qattahs/c1'), { hiddenFor: arrayUnion('alice') }));

// Qattah receipts: everyone ticks their own items, the host finalises once
const rec = { ...qat, kind: 'itemised', total: 7150, shares: {}, paid: {}, extras: 650, claims: {},
  items: [{ id: 'i1', name: 'Shawarma', unitPrice: 3000, quantity: 1 }, { id: 'i2', name: 'Juice', unitPrice: 3500, quantity: 1 }] };
await t('Alice creates a receipt Qattah (no shares yet)', 'allow', () => setDoc(doc(A, 'qattahs/rc1'), rec));
await t('Alice creates a receipt with Bob\'s ticks already in', 'deny', () => setDoc(doc(A, 'qattahs/rc2'), { ...rec, claims: { bob: ['i1'] } }));
// Chooses `picks` on receipt `qid` and pays `amount` for them, with a receipt for `paidFor`.
const chooseQ = (ctx, payer, qid, rid, picks, amount, share = amount, paidFor = amount) => {
  const b = writeBatch(ctx);
  b.update(doc(ctx, `qattahs/${qid}`), { [`picks.${payer}`]: picks, [`shares.${payer}`]: share, [`paid.${payer}`]: amount, lastPaymentId: rid });
  b.set(doc(ctx, `payments/${rid}`), receipt(payer, qid, paidFor));
  return b.commit();
};
await t('Bob chooses without paying', 'deny', () => updateDoc(doc(B, 'qattahs/rc1'), { 'picks.bob': { i1: 60 } }));
await t('Bob pays less than his share', 'deny', () => chooseQ(B, 'bob', 'rc1', 'rr0', { i1: 60 }, 1000, 3300));
await t('Bob pays with a receipt for less', 'deny', () => chooseQ(B, 'bob', 'rc1', 'rr0', { i1: 60 }, 3300, 3300, 1000));
await t('Bob pays without choosing', 'deny', () => payQ(B, 'bob', 'rc1', 'rr1', 1000, 1000));
await t('Bob chooses and pays straight away', 'allow', () => chooseQ(B, 'bob', 'rc1', 'rr2', { i1: 60 }, 3300));
await t('Bob chooses for Carol', 'deny', () => updateDoc(doc(B, 'qattahs/rc1'), { 'picks.carol': { i2: 60 }, 'shares.carol': 3850 }));
await t('Bob changes a price on the receipt', 'deny', () => updateDoc(doc(B, 'qattahs/rc1'), { total: 1 }));
await t('Bob takes his payment back', 'deny', () => updateDoc(doc(B, 'qattahs/rc1'), { 'paid.bob': 0, 'shares.bob': 0, 'picks.bob': {} }));
await t('Alice (host) confirms what she had, no payment', 'allow', () => updateDoc(doc(A, 'qattahs/rc1'), { 'picks.alice': { i2: 30 }, 'shares.alice': 1925, 'paid.alice': 1925 }));
await t('Alice changes her own choice', 'allow', () => updateDoc(doc(A, 'qattahs/rc1'), { 'picks.alice': { i2: 20 }, 'shares.alice': 1283, 'paid.alice': 1283 }));
await t('Alice chooses for Carol', 'deny', () => updateDoc(doc(A, 'qattahs/rc1'), { 'picks.carol': { i2: 30 }, 'shares.carol': 1925, 'paid.carol': 1925 }));
await t('Alice changes what Bob paid', 'deny', () => updateDoc(doc(A, 'qattahs/rc1'), { 'paid.bob': 0 }));
await t('Alice changes an item after sending', 'deny', () => updateDoc(doc(A, 'qattahs/rc1'), { items: [] }));
await t('Carol chooses the rest and pays', 'allow', () => chooseQ(C, 'carol', 'rc1', 'rr3', { i2: 30 }, 1925));
await t('Carol adds more later and pays the difference', 'allow', () => chooseQ(C, 'carol', 'rc1', 'rr4', { i2: 40 }, 2567, 2567, 642));
await t('Alice closes the receipt', 'allow', () => updateDoc(doc(A, 'qattahs/rc1'), { status: 'closed' }));
await t('Alice changes her choice after closing', 'deny', () => updateDoc(doc(A, 'qattahs/rc1'), { 'picks.alice': { i2: 10 } }));
await t('Bob adds more after closing', 'deny', () => chooseQ(B, 'bob', 'rc1', 'rr5', { i1: 60, i2: 10 }, 4000, 4000, 700));

// Mark paid: `paid` and the cash receipt in one write
const cashTogether = (ctx, by, qid, rid, amount) => {
  const b = writeBatch(ctx);
  b.update(doc(ctx, `qattahs/${qid}`), { 'paid.bob': 10000, lastPaymentId: rid });
  b.set(doc(ctx, `payments/${rid}`), cash('bob', by, qid, amount));
  return b.commit();
};
await env.withSecurityRulesDisabled(async (ctx) => {
  for (const id of ['ct1', 'ct2']) await setDoc(doc(ctx.firestore(), `qattahs/${id}`), { ...qat });
});
await t('Alice (host) marks Bob paid with his cash receipt in one write', 'allow', () => cashTogether(A, 'alice', 'ct1', 'ctr1', 10000));
await t('Alice saves a cash receipt for more than Bob is marked paid', 'deny', () => cashTogether(A, 'alice', 'ct2', 'ctr2', 10001));
await t('Alice saves a cash receipt for less than Bob goes up', 'deny', () => cashTogether(A, 'alice', 'ct2', 'ctr3', 9999));
// Older apps: `paid` first, the receipt a few seconds later, and Undo in between
await env.withSecurityRulesDisabled(async (ctx) => {
  const s = ctx.firestore();
  for (const id of ['old1', 'old2']) await setDoc(doc(s, `qattahs/${id}`), { ...qat });
  // Bob paid 4 and it was confirmed. A collection where Bob gave 5.
  await setDoc(doc(s, 'payments/kept1'), cash('bob', 'alice', 'keep1', 4000));
  await setDoc(doc(s, 'qattahs/keep1'), { ...qat, paid: { alice: 10000, bob: 4000 }, lastPaymentId: 'kept1' });
  await setDoc(doc(s, 'qattahs/coll1'), { ...qat, kind: 'target', target: 50000, total: 0, shares: {}, paid: { bob: 5000 } });
  await setDoc(doc(s, 'qattahs/del1'), { ...qat, payments: { p1: { id: 'p1', payerId: 'bob', amount: 1000, method: 'cash', status: 'confirmed', sentAt: new Date() } } });
  await setDoc(doc(s, 'qattahs/del2'), { ...qat });
  await setDoc(doc(s, 'qattahs/del3'), { ...qat, payments: {} });
  await setDoc(doc(s, 'groupHolds/del2'), { id: 'del2', reportId: 'x' });
});
await t('Older app: Alice marks Bob paid', 'allow', () => updateDoc(doc(A, 'qattahs/old1'), { 'paid.bob': 10000 }));
await t('Older app: then saves his cash receipt', 'allow', () => setDoc(doc(A, 'payments/oldr1'), cash('bob', 'alice', 'old1', 10000)));
await t('Older app: Alice marks Bob paid again elsewhere', 'allow', () => updateDoc(doc(A, 'qattahs/old2'), { 'paid.bob': 10000 }));
await t('Older app: and undoes it', 'allow', () => updateDoc(doc(A, 'qattahs/old2'), { 'paid.bob': deleteField() }));
await t('Older app: Alice marks the rest of Bob\'s share', 'allow', () => updateDoc(doc(A, 'qattahs/keep1'), { 'paid.bob': 10000 }));
await t('Older app: and undoes it, back to what was confirmed', 'allow', () => updateDoc(doc(A, 'qattahs/keep1'), { 'paid.bob': 4000 }));
await t('Alice wipes Bob\'s confirmed payment', 'deny', () => updateDoc(doc(A, 'qattahs/keep1'), { 'paid.bob': deleteField() }));
await t('Alice clears lastPaymentId to wipe it afterwards', 'deny', () => updateDoc(doc(A, 'qattahs/keep1'), { lastPaymentId: deleteField() }));
await t('Alice marks two people paid at once', 'deny', () => updateDoc(doc(A, 'qattahs/old2'), { 'paid.bob': 10000, 'paid.alice': 1 }));
await t('Alice changes what Bob gave to a collection', 'deny', () => updateDoc(doc(A, 'qattahs/coll1'), { 'paid.bob': 1 }));
await t('Alice adds money to a collection without a receipt', 'deny', () => updateDoc(doc(A, 'qattahs/coll1'), { 'paid.alice': 9000 }));
await t('Alice (host) closes that collection', 'allow', () => updateDoc(doc(A, 'qattahs/coll1'), { status: 'closed' }));
await t('Alice deletes a Qattah with a recorded payment', 'deny', () => deleteDoc(doc(A, 'qattahs/del1')));
await t('Alice deletes a Qattah with an open report', 'deny', () => deleteDoc(doc(A, 'qattahs/del2')));
await t('Alice deletes one nobody paid into', 'allow', () => deleteDoc(doc(A, 'qattahs/del3')));

// A reported payment: the admin who took the report decides it was received
await env.withSecurityRulesDisabled(async (ctx) => {
  const s = ctx.firestore();
  await setDoc(doc(s, 'admins/qadmin'), { id: 'qadmin' });
  await setDoc(doc(s, 'admins/qadmin2'), { id: 'qadmin2' });
  await setDoc(doc(s, 'qattahs/dec1'), { ...qat, payments: { dp1: { id: 'dp1', payerId: 'bob', amount: 4000, method: 'cash', status: 'sent', sentAt: new Date() } } });
  await setDoc(doc(s, 'reports/dp1_bob'), { id: 'dp1_bob', reporterId: 'bob', groupId: 'dec1', paymentId: 'dp1', status: 'open', handlerId: 'qadmin' });
});
const decides = (who) => {
  const s = env.authenticatedContext(who).firestore();
  const b = writeBatch(s);
  b.update(doc(s, 'qattahs/dec1'), { 'payments.dp1.status': 'confirmed', 'payments.dp1.answeredBy': who, 'payments.dp1.answeredAt': new Date(), paymentEdited: 'dp1', 'paid.bob': 4000, lastPaymentId: 'dp1' });
  b.set(doc(s, 'payments/dp1'), { ...cash('bob', who, 'dec1', 4000), id: 'dp1' });
  return b.commit();
};
await t('An admin who did not take the report decides Bob\'s payment', 'deny', () => decides('qadmin2'));
await t('The admin who took the report decides Bob\'s payment was received', 'allow', () => decides('qadmin'));

// A receipt the host finalised (shares, no picks), and a Qattah naming somebody else's old receipt
await env.withSecurityRulesDisabled(async (ctx) => {
  const s = ctx.firestore();
  await setDoc(doc(s, 'qattahs/fin1'), { ...qat, kind: 'itemised', paid: { alice: 10000 } });
  await setDoc(doc(s, 'qattahs/odd1'), { ...qat, lastPaymentId: 'oddr' });
  await setDoc(doc(s, 'payments/oddr'), cash('hala', 'dave', 'elsewhere', 9000));
  await setDoc(doc(s, 'qattahs/fake1'), { ...qat });
});
await t('Alice wipes the share of someone she removes from a finalised receipt', 'deny', () => updateDoc(doc(A, 'qattahs/fin1'), { participantIds: ['alice', 'carol'], 'shares.bob': deleteField() }));
await t('Alice marks Bob paid where the last receipt is not from here', 'allow', () => updateDoc(doc(A, 'qattahs/odd1'), { 'paid.bob': 10000 }));
const names = (rid, recordedBy) => {
  const b = writeBatch(B);
  b.update(doc(B, 'qattahs/fake1'), { 'paid.bob': 1000, lastPaymentId: rid });
  b.set(doc(B, `payments/${rid}`), { id: rid, payerId: 'bob', amount: 1000, method: 'cash', module: 'qattah', groupId: 'fake1', status: 'succeeded', recordedBy });
  return b.commit();
};
await t('Bob puts a fake payment in Carol\'s Received', 'deny', () => names('fk1', 'carol'));
await t('Bob\'s own receipt with nobody named', 'allow', () => names('fk2', null));

// Removing someone from a receipt frees what they had chosen
const chose = { picks: { bob: { i1: 2520 }, carol: { i2: 2520 } }, shares: { bob: 3300, carol: 1100 } };
await env.withSecurityRulesDisabled(async (ctx) => {
  for (const id of ['fr1', 'fr2', 'fr3', 'fr4']) await setDoc(doc(ctx.firestore(), `qattahs/${id}`),
    { ...qat, kind: 'itemised', total: 4400, paid: {}, participantIds: ['alice', 'bob', 'carol'], ...chose });
});
const free = { 'picks.bob': deleteField(), 'shares.bob': deleteField() };
await t('Alice removes Bob and frees his items', 'allow', () => updateDoc(doc(A, 'qattahs/fr1'), { participantIds: ['alice', 'carol'], ...free }));
await t('Alice removes Bob with an older app (his items stay)', 'allow', () => updateDoc(doc(A, 'qattahs/fr2'), { participantIds: ['alice', 'carol'] }));
await t('Alice removes Bob and clears Carol\'s items too', 'deny', () => updateDoc(doc(A, 'qattahs/fr3'), { participantIds: ['alice', 'carol'], ...free, 'picks.carol': deleteField(), 'shares.carol': deleteField() }));
await t('Alice removes Bob and changes Carol\'s share', 'deny', () => updateDoc(doc(A, 'qattahs/fr3'), { participantIds: ['alice', 'carol'], ...free, 'shares.carol': 1 }));
await t('Alice frees Bob\'s items without removing him', 'deny', () => updateDoc(doc(A, 'qattahs/fr4'), free));
await t('Alice adds Dave to a receipt', 'allow', () => updateDoc(doc(A, 'qattahs/fr4'), { participantIds: ['alice', 'bob', 'carol', 'dave'] }));

// A member keeps the items they chose before paying (so the host can't pick them meanwhile)
await env.withSecurityRulesDisabled(async (ctx) => {
  const f = ctx.firestore();
  await setDoc(doc(f, 'qattahs/rv1'), { ...rec, shares: {}, picks: {}, paid: {} });
  await setDoc(doc(f, 'qattahs/rv2'), { ...rec, shares: {}, picks: {}, paid: {}, status: 'closed' });
});
await t('Bob keeps items with no share', 'deny', () => updateDoc(doc(B, 'qattahs/rv1'), { 'picks.bob': { i1: 60 } }));
await t('Bob keeps the items he chose, before paying', 'allow', () => updateDoc(doc(B, 'qattahs/rv1'), { 'picks.bob': { i1: 60 }, 'shares.bob': 3300 }));
await t('Bob keeps items for Carol', 'deny', () => updateDoc(doc(B, 'qattahs/rv1'), { 'picks.carol': { i2: 60 }, 'shares.carol': 3850 }));
await t('Bob keeps nothing', 'deny', () => updateDoc(doc(B, 'qattahs/rv1'), { 'picks.bob': {}, 'shares.bob': 3300 }));
await t('Bob keeps items and marks himself paid', 'deny', () => updateDoc(doc(B, 'qattahs/rv1'), { 'picks.bob': { i1: 60 }, 'shares.bob': 3300, 'paid.bob': 3300 }));
await t('Bob keeps items and changes the total', 'deny', () => updateDoc(doc(B, 'qattahs/rv1'), { 'picks.bob': { i1: 60 }, 'shares.bob': 3300, total: 1 }));
await t('Bob keeps items for more than the bill', 'deny', () => updateDoc(doc(B, 'qattahs/rv1'), { 'picks.bob': { i1: 60 }, 'shares.bob': 99999 }));
await t('Bob keeps items in a closed receipt', 'deny', () => updateDoc(doc(B, 'qattahs/rv2'), { 'picks.bob': { i1: 60 }, 'shares.bob': 3300 }));
await t('Alice (host) keeps items without paying', 'deny', () => updateDoc(doc(A, 'qattahs/rv1'), { 'picks.alice': { i2: 30 }, 'shares.alice': 1925 }));
await t('Dave (not in it) keeps items', 'deny', () => updateDoc(doc(D, 'qattahs/rv1'), { 'picks.dave': { i2: 30 }, 'shares.dave': 1925 }));
await t('Bob sends the payment for the items he kept', 'allow', () => qsend(B, 'rv1', qpay('rvp1', { amount: 3300 })));

// A receipt the host finalised in an older app version: paid like a split
await env.withSecurityRulesDisabled(async (ctx) => setDoc(doc(ctx.firestore(), 'qattahs/ro1'), { ...rec, claims: { bob: ['i1'] }, shares: { alice: 0, bob: 4950, carol: 2200 }, paid: { alice: 0 } }));
await t('Bob pays his share of an older receipt', 'allow', () => payQ(B, 'bob', 'ro1', 'ro2', 4950, 4950));
await t('Carol pays more than her share of an older receipt', 'deny', () => payQ(C, 'carol', 'ro1', 'ro3', 3000, 3000));

// Receipt discount and VAT already in the prices
const disc = { ...rec, total: 6000, extras: 0, discount: 500, includedVat: 545, picks: {} };
await t('Alice creates a receipt with a discount', 'allow', () => setDoc(doc(A, 'qattahs/rd1'), disc));
await t('Alice creates a receipt with a negative discount', 'deny', () => setDoc(doc(A, 'qattahs/rd2'), { ...disc, discount: -500 }));
await t('Alice creates a receipt with choices already in', 'deny', () => setDoc(doc(A, 'qattahs/rd3'), { ...disc, picks: { bob: { i1: 60 } } }));
await t('Bob changes the discount', 'deny', () => updateDoc(doc(B, 'qattahs/rd1'), { discount: 6000 }));
await t('Alice changes the discount after sending', 'deny', () => updateDoc(doc(A, 'qattahs/rd1'), { discount: 100 }));

// Admin (tasks X1–X3): staff are added by hand as admins/{uid}
// Dave is the super admin; Gina is a normal admin; Hana is an admin who was turned off.
await env.withSecurityRulesDisabled(async (ctx) => {
  await setDoc(doc(ctx.firestore(), 'admins/dave'), { superAdmin: true });
  await setDoc(doc(ctx.firestore(), 'admins/gina'), { name: 'Benah Admin · Gina' });
  await setDoc(doc(ctx.firestore(), 'admins/hana'), { name: 'Benah Admin · Hana', active: false });
});
const [G, H] = [db('gina'), db('hana')];
await t('Dave (admin) lists every profile', 'allow', () => getDocs(collection(D, 'users')));
await t('Bob (member) lists every profile', 'deny', () => getDocs(collection(B, 'users')));
await t('Dave (admin) lists every Jamiya', 'allow', () => getDocs(collection(D, 'jamiyas')));
await t('Dave (admin) lists every report', 'allow', () => getDocs(collection(D, 'reports')));
await t('Bob (member) lists every report', 'deny', () => getDocs(collection(B, 'reports')));
await t('Bob makes himself staff', 'deny', () => setDoc(doc(B, 'admins/bob'), {}));

// Admin actions (X3): restrict, unrestrict, groups, action log
const del = (ctx, path) => import('firebase/firestore').then(m => m.deleteDoc(doc(ctx, path)));
await env.withSecurityRulesDisabled(async (ctx) => {
  await setDoc(doc(ctx.firestore(), 'users/erin'), profile('erin'));
  await setDoc(doc(ctx.firestore(), 'jamiyas/fake1'), { ...jam, hostId: 'erin', memberIds: ['erin', 'bob'], status: 'active' });
  await setDoc(doc(ctx.firestore(), 'qattahs/fakeq'), { ...qat, hostId: 'erin', participantIds: ['erin', 'bob'], paid: { bob: 10000 } });
});
const E = db('erin');
await t('Dave (admin) restricts Erin for 7 days', 'allow', () => updateDoc(doc(D, 'users/erin'), { status: 'limited', restrictedUntil: future }));
await t('Dave (admin) puts the reason on Erin\'s public profile', 'deny', () => updateDoc(doc(D, 'users/erin'), { restrictionNote: 'Fake name' }));
await t('Dave (admin) saves the private reason', 'allow', () => setDoc(doc(D, 'restrictions/erin'), { id: 'erin', note: 'Fake name', adminId: 'dave' }));
await t('Dave (admin) saves a reason under Bob\'s name', 'deny', () => setDoc(doc(D, 'restrictions/erin'), { id: 'erin', note: 'x', adminId: 'bob' }));
await t('Erin reads her own reason', 'allow', () => getDoc(doc(E, 'restrictions/erin')));
await t('Bob reads why Erin is restricted', 'deny', () => getDoc(doc(B, 'restrictions/erin')));
await t('Erin deletes her reason', 'deny', () => del(E, 'restrictions/erin'));
await t('Erin (restricted) creates a Jamiya', 'deny', () => setDoc(doc(E, 'jamiyas/e1'), { ...jam, hostId: 'erin', memberIds: ['erin'] }));
await t('Erin shortens her own restriction', 'deny', () => updateDoc(doc(E, 'users/erin'), { restrictedUntil: past }));
await t('Erin still edits her name', 'allow', () => updateDoc(doc(E, 'users/erin'), { firstName: 'Erin' }));
// A restricted account can't accept an invitation (that's joining a new group), but can decline
await env.withSecurityRulesDisabled(async (ctx) => {
  await setDoc(doc(ctx.firestore(), 'jamiyas/inv1'), { ...jam, status: 'waiting', memberIds: ['alice', 'erin'], invitedIds: ['erin'] });
  await setDoc(doc(ctx.firestore(), 'lammahs/inv2'), { ...lam, participantIds: ['alice', 'erin'], invitedIds: ['erin'] });
});
await t('Erin (restricted) accepts a Jamiya invitation', 'deny', () => updateDoc(doc(E, 'jamiyas/inv1'), { invitedIds: [] }));
await t('Erin (restricted) accepts a Lammah invitation', 'deny', () => updateDoc(doc(E, 'lammahs/inv2'), { invitedIds: [] }));
await t('Erin (restricted) declines the Lammah invitation', 'allow', () => updateDoc(doc(E, 'lammahs/inv2'), { invitedIds: [], participantIds: ['alice'] }));
await env.withSecurityRulesDisabled(async (ctx) => updateDoc(doc(ctx.firestore(), 'users/erin'), { restrictedUntil: past }));
await t('Erin creates a Jamiya after her 7 days ended', 'allow', () => setDoc(doc(E, 'jamiyas/e2'), { ...jam, hostId: 'erin', memberIds: ['erin'] }));
await t('Dave (admin) lifts the restriction', 'allow', () => updateDoc(doc(D, 'users/erin'), { status: 'active', restrictedUntil: deleteField() }));
await t('Dave (admin) deletes the private reason', 'allow', () => del(D, 'restrictions/erin'));
await t('Dave (admin) makes Erin an admin from the app', 'deny', () => updateDoc(doc(D, 'users/erin'), { role: 'admin' }));
await t('Bob restricts Erin', 'deny', () => updateDoc(doc(B, 'users/erin'), { status: 'limited' }));
await t('Dave (admin) removes Bob from Erin\'s Jamiya', 'allow', () => updateDoc(doc(D, 'jamiyas/fake1'), { memberIds: ['erin'] }));
await t('Dave (admin) closes Erin\'s Jamiya', 'allow', () => updateDoc(doc(D, 'jamiyas/fake1'), { status: 'completed' }));
await t('Dave (admin) tells Bob he was removed (no shared group)', 'allow', () => setDoc(doc(D, 'users/bob/notifications/adm1'), { title: 'Removed', isRead: false, kind: 'general', module: 'jamiya', groupId: 'fake1', fromUserId: 'dave' }));
await t('Dave (admin) deletes a running fake Jamiya', 'allow', () => del(D, 'jamiyas/fake1'));
await t('Dave (admin) deletes a Qattah someone paid into', 'allow', () => del(D, 'qattahs/fakeq'));
await t('Dave (admin) deletes the Jamiya\'s join code', 'allow', () => del(D, 'joinCodes/J-7K2Q9'));
await t('Bob deletes Erin\'s Jamiya', 'deny', () => del(B, 'jamiyas/e2'));
const logLine = (by) => ({ id: 'l1', kind: 'restrict', adminId: by, adminName: 'Dave', target: 'user', targetId: 'erin', targetName: 'Erin X', createdAt: serverTimestamp() });
await t('Dave (admin) saves an action log line', 'allow', () => setDoc(doc(D, 'adminLog/l1'), logLine('dave')));
await t('Dave (admin) saves a line signed as someone else', 'deny', () => setDoc(doc(D, 'adminLog/l2'), logLine('alice')));
await t('Dave (admin) saves a line with his own time', 'deny', () => setDoc(doc(D, 'adminLog/l3'), { ...logLine('dave'), createdAt: past }));
await t('Dave (admin) edits a log line', 'deny', () => updateDoc(doc(D, 'adminLog/l1'), { note: 'changed' }));
await t('Dave (admin) deletes a log line', 'deny', () => del(D, 'adminLog/l1'));
await t('Dave (admin) reads the action log', 'allow', () => getDocs(collection(D, 'adminLog')));
await t('Bob reads the action log', 'deny', () => getDocs(collection(B, 'adminLog')));
await t('Bob writes a log line', 'deny', () => setDoc(doc(B, 'adminLog/l4'), logLine('bob')));

// Super admin (task X3): only Dave sees everyone's lines and turns admins off
await t('Gina (admin) saves her own log line', 'allow', () => setDoc(doc(G, 'adminLog/g1'), { ...logLine('gina'), id: 'g1' }));
await t('Gina (admin) reads the whole action log', 'deny', () => getDocs(collection(G, 'adminLog')));
await t('Gina (admin) reads only her own lines', 'allow', () => getDocs(query(collection(G, 'adminLog'), where('adminId', '==', 'gina'))));
await t('Gina (admin) reads Dave\'s lines', 'deny', () => getDocs(query(collection(G, 'adminLog'), where('adminId', '==', 'dave'))));
await t('Dave (super admin) reads Gina\'s staff record', 'allow', () => getDoc(doc(D, 'admins/gina')));
await t('Gina (admin) reads Dave\'s staff record', 'deny', () => getDoc(doc(G, 'admins/dave')));
await t('Gina (admin) turns herself into the super admin', 'deny', () => updateDoc(doc(G, 'admins/gina'), { superAdmin: true }));
await t('Gina (admin) turns Dave off', 'deny', () => updateDoc(doc(G, 'admins/dave'), { active: false }));
await t('Dave (super admin) turns himself off', 'deny', () => updateDoc(doc(D, 'admins/dave'), { active: false }));
await t('Dave (super admin) renames Gina', 'deny', () => updateDoc(doc(D, 'admins/gina'), { name: 'x' }));
await t('Dave (super admin) turns Gina off', 'allow', () => updateDoc(doc(D, 'admins/gina'), { active: false }));
await t('Gina (turned off) lists every profile', 'deny', () => getDocs(collection(G, 'users')));
await t('Gina (turned off) still reads her own staff record', 'allow', () => getDoc(doc(G, 'admins/gina')));
await t('Dave (super admin) turns Gina back on', 'allow', () => updateDoc(doc(D, 'admins/gina'), { active: true }));
await t('Gina (admin) lists every profile again', 'allow', () => getDocs(collection(G, 'users')));
await t('Hana (turned off) reads the reports', 'deny', () => getDocs(collection(H, 'reports')));

// Reports (X2) and Manage (X5)
// ---------- An admin and a reported payment ----------
// Alice hosts, Carol receives, Bob pays, Erin is another member (covered in 'cover').
// Dave and Gina are admins, Hana is a turned-off admin, Ivan an admin who is a member too.
{
  const [E, I] = [db('erin'), db('ivan')];
  const P = (id, o = {}) => pay(id, { method: 'benefitPay', hasProof: true, sentAt: ago(4), ...o });
  const ids = ['byBob', 'byCarol', 'byAlice', 'late', 'untaken', 'solved', 'back', 'others', 'erins', 'none', 'wrongPay', 'wrongJam', 'two1', 'two2', 'extra', 'done1'];
  const base = { ...running, memberIds: ['alice', 'bob', 'carol', 'erin', 'ivan'], memberCount: 5, turns: { carol: 1, alice: 2, bob: 3, erin: 4, ivan: 5 }, startDate: ago(6) };
  const payments = Object.fromEntries(ids.map((id) => [id, P(id)]));
  payments.cover = P('cover', { kind: 'cover', memberId: 'erin' });
  payments.done1 = P('done1', { status: 'confirmed', answeredBy: 'carol', answeredAt: ago(1) });
  payments.ivans = P('ivans', { memberId: 'ivan', payerId: 'ivan' });
  payments.forIvan = P('forIvan', { kind: 'cover', memberId: 'ivan' });
  const rep = (payment, by, o = {}) => ({ id: `${payment}_${by}`, reporterId: by, reporterName: by, module: 'jamiya', groupId: 'rj', groupName: 'x', paymentId: payment,
    reason: 'I paid but it isn\'t confirmed', details: '', status: 'open', handlerId: 'gina', handlerName: 'Gina', createdAt: ago(1), ...o });
  await env.withSecurityRulesDisabled(async (ctx) => {
    const f = ctx.firestore();
    await setDoc(doc(f, 'admins/ivan'), { name: 'Ivan' });
    await setDoc(doc(f, 'jamiyas/rj'), { ...base, payments });
    await setDoc(doc(f, 'jamiyas/rjDone'), { ...base, status: 'completed', currentRound: 5, startDate: ago(150), payments: { fin: P('fin'), fin2: P('fin2') } });
    await setDoc(doc(f, 'jamiyas/rjGina'), { ...base, hostId: 'gina', memberIds: [...base.memberIds, 'gina'], payments: { hosted: P('hosted') } });
    for (const [j, list] of [['rj', Object.values(payments)], ['rjDone', [P('fin'), P('fin2')]]])
      for (const p of list) await setDoc(doc(f, `jamiyas/${j}/paymentProofs/${p.id}`), { id: p.id, payerId: p.payerId, receiverId: p.receiverId, reference: 'BP-1', imageBase64: 'abc' });
    for (const r of [rep('byBob', 'bob'), rep('byCarol', 'carol'), rep('byAlice', 'alice'), rep('late', 'bob'), rep('untaken', 'bob', { handlerId: null }),
      rep('solved', 'bob', { status: 'resolved' }), rep('back', 'bob'), rep('others', 'bob', { handlerId: 'dave' }), rep('erins', 'erin'),
      rep('wrongPay', 'bob', { paymentId: 'none' }), rep('wrongJam', 'bob', { groupId: 'm1' }), rep('two1', 'bob'), rep('two2', 'bob'), rep('extra', 'bob'),
      rep('done1', 'bob'), rep('cover', 'bob'), rep('ivans', 'ivan', { handlerId: 'ivan' }), rep('forIvan', 'bob', { handlerId: 'ivan' }),
      rep('fin', 'bob', { groupId: 'rjDone' }), rep('hosted', 'bob', { groupId: 'rjGina' })])
      await setDoc(doc(f, `reports/${r.id}`), r);
  });
  const proof = (d, id, j = 'rj') => getDoc(doc(d, `jamiyas/${j}/paymentProofs/${id}`));
  for (const [id, who] of [['byBob', 'payer'], ['byCarol', 'receiver'], ['byAlice', 'host']])
    await t(`Gina took the ${who}'s report: reads the proof`, 'allow', () => proof(G, id));
  await t('Gina reads the proof in a completed Jamiya', 'allow', () => proof(G, 'fin', 'rjDone'));
  await t('Gina reads a proof nobody reported', 'deny', () => proof(G, 'none'));
  await t('Gina reads the proof before anyone took the report', 'deny', () => proof(G, 'untaken'));
  await t('Gina reads the proof after the report was resolved', 'deny', () => proof(G, 'solved'));
  await t('Gina gives the report back', 'allow', () => updateDoc(doc(G, 'reports/back_bob'), { handlerId: null, handlerName: null }));
  await t('Gina reads the proof after giving the report back', 'deny', () => proof(G, 'back'));
  await t('Gina reads the proof of a report Dave took', 'deny', () => proof(G, 'others'));
  await t('Gina reads the proof after a report by a member who is not in the payment', 'deny', () => proof(G, 'erins'));
  await t('Gina reads the proof when the report names another payment', 'deny', () => proof(G, 'wrongPay'));
  await t('Gina reads the proof when the report names another Jamiya', 'deny', () => proof(G, 'wrongJam'));
  await t('Dave (super admin, did not take it) reads the proof', 'deny', () => proof(D, 'byBob'));
  await t('Erin (not an admin) reads the proof', 'deny', () => proof(E, 'byBob'));
  await env.withSecurityRulesDisabled(async (ctx) => updateDoc(doc(ctx.firestore(), 'reports/two2_bob'), { handlerId: 'hana' }));
  await t('Hana (turned-off admin) reads the proof', 'deny', () => proof(H, 'two2'));
  await t('Gina lists the proofs', 'deny', () => getDocs(collection(G, 'jamiyas/rj/paymentProofs')));
  await t('Gina changes a proof', 'deny', () => updateDoc(doc(G, 'jamiyas/rj/paymentProofs/byBob'), { reference: 'x' }));

  // Reports with the fixed id
  const mine = (o = {}) => rep('new1', 'bob', { handlerId: null, handlerName: null, createdAt: Timestamp.now(), ...o });
  await t('Carol takes the id of Bob\'s report', 'deny', () => sendGroupReport(C, 'new1_bob', mine({ reporterId: 'carol' })));
  await t('Bob cannot submit the first group report without a hold', 'deny', () => setDoc(doc(B, 'reports/new1_bob'), mine()));
  await t('Bob reports his payment', 'allow', () => sendGroupReport(B, 'new1_bob', mine()));
  await t('Bob reports it again under the same id', 'deny', () => sendGroupReport(B, 'new1_bob', mine()));
  await t('Bob reports it again under a new id', 'allow', () => sendGroupReport(B, 'again1', mine({ id: 'again1' })));
  await t('Gina takes Bob\'s report', 'allow', () => takeGroupReport(G, 'rj', 'new1_bob', 'gina'));
  await t('Gina releases the assignment', 'allow', () => releaseGroupReport(G, 'rj', 'new1_bob'));
  await t('Gina points a report at another payment', 'deny', () => updateDoc(doc(G, 'reports/erins_erin'), { paymentId: 'none' }));
  await t('Gina changes who reported it', 'deny', () => updateDoc(doc(G, 'reports/erins_erin'), { reporterId: 'bob' }));

  // Answering
  await t('Gina answers a payment nobody reported', 'deny', () => answer(G, 'rj', 'none', 'gina'));
  await t('Gina answers before anyone took the report', 'deny', () => answer(G, 'rj', 'untaken', 'gina'));
  await t('Gina answers after the report was resolved', 'deny', () => answer(G, 'rj', 'solved', 'gina'));
  await t('Gina answers after giving the report back', 'deny', () => answer(G, 'rj', 'back', 'gina'));
  await t('Gina answers on a report Dave took', 'deny', () => answer(G, 'rj', 'others', 'gina'));
  await t('Gina answers on Erin\'s report', 'deny', () => answer(G, 'rj', 'erins', 'gina'));
  await t('Gina answers one that Carol answered', 'deny', () => answer(G, 'rj', 'done1', 'gina', 'rejected'));
  await t('Gina answers in Carol\'s name', 'deny', () => answer(G, 'rj', 'byBob', 'carol'));
  await t('Gina answers and changes the method', 'deny', () => updateDoc(doc(G, 'jamiyas/rj'), { 'payments.extra.status': 'confirmed', 'payments.extra.answeredBy': 'gina',
    'payments.extra.answeredAt': Timestamp.now(), 'payments.extra.method': 'cash', paymentEdited: 'extra' }));
  await t('Gina answers and changes the round too', 'deny', () => updateDoc(doc(G, 'jamiyas/rj'), { 'payments.extra.status': 'confirmed', 'payments.extra.answeredBy': 'gina',
    'payments.extra.answeredAt': Timestamp.now(), currentRound: 2, paymentEdited: 'extra' }));
  await t('Gina answers two payments at once', 'deny', () => updateDoc(doc(G, 'jamiyas/rj'), { 'payments.two1.status': 'confirmed', 'payments.two1.answeredBy': 'gina',
    'payments.two1.answeredAt': Timestamp.now(), 'payments.byAlice.status': 'confirmed', 'payments.byAlice.answeredBy': 'gina', 'payments.byAlice.answeredAt': Timestamp.now(), paymentEdited: 'two1' }));
  await t('Gina adds a payment', 'deny', () => send(G, 'rj', pay('added')));
  await t('Gina removes every payment', 'deny', () => updateDoc(doc(G, 'jamiyas/rj'), { payments: {} }));
  await t('Ivan (admin) answers his own payment', 'deny', () => answer(I, 'rj', 'ivans', 'ivan'));
  await t('Ivan (admin) answers a payment that covers him', 'deny', () => answer(I, 'rj', 'forIvan', 'ivan'));
  await t('Gina (admin) answers in a Jamiya she hosts', 'deny', () => answer(G, 'rjGina', 'hosted', 'gina'));
  await t('Alice (host) answers a reported payment', 'deny', () => answer(A, 'rj', 'late', 'alice'));
  await t('Gina answers: received', 'allow', () => answer(G, 'rj', 'byBob', 'gina'));
  await t('Gina answers: not received', 'allow', () => answer(G, 'rj', 'byCarol', 'gina', 'rejected'));
  await t('Gina answers a cover', 'allow', () => answer(G, 'rj', 'cover', 'gina'));
  await t('Gina changes her answer', 'deny', () => answer(G, 'rj', 'byBob', 'gina', 'rejected'));
  await t('Carol answers after 4 days', 'allow', () => answer(C, 'rj', 'late', 'carol'));
  await t('Completed: Gina answers', 'allow', () => answer(G, 'rjDone', 'fin', 'gina', 'rejected'));
  await t('Completed: Bob pays again after that', 'allow', () => send(B, 'rjDone', pay('again', { kind: 'repayment' })));
  await t('Completed: Carol answers', 'allow', () => answer(C, 'rjDone', 'fin2', 'carol'));

  // Changing a wrong answer, once
  const old = (id, status, o = {}) => P(id, { status, answeredBy: 'carol', answeredAt: ago(1), ...o });
  const fixes = [old('no1', 'rejected'), old('no2', 'rejected'), old('no3', 'rejected'), old('noHost', 'rejected', { answeredBy: 'alice' }), old('noAdmin', 'rejected', { answeredBy: 'dave' }),
    old('noTwo', 'rejected'), old('noThree', 'rejected'), old('noDave', 'rejected'), old('cash', 'confirmed', { method: 'cash', hasProof: false }), old('cashBob', 'confirmed'), old('cashAdmin', 'confirmed', { answeredBy: 'dave' }),
    old('let', 'confirmed', { kind: 'forgiven' }), old('noSecond', 'rejected'), old('cash2', 'confirmed'), old('noKeep', 'rejected')];
  await env.withSecurityRulesDisabled(async (ctx) => {
    const f = ctx.firestore();
    await setDoc(doc(f, 'jamiyas/rjFix'), { ...base, payments: Object.fromEntries(fixes.map((p) => [p.id, p])) });
    await setDoc(doc(f, 'jamiyas/rjFix/paymentProofs/noSecond'), { id: 'noSecond', payerId: 'bob', receiverId: 'carol', reference: 'BP-1', imageBase64: 'abc' });
    const fix = { groupId: 'rjFix' }, second = (p, by, o = {}) => rep(p, by, { ...fix, id: `${p}_${by}_2`, ...o });
    for (const r of [rep('no1', 'bob', fix), rep('no3', 'bob', fix), rep('noHost', 'bob', fix), rep('noAdmin', 'bob', fix), rep('noTwo', 'bob', { ...fix, handlerId: 'dave' }),
      rep('noThree', 'bob', { ...fix, status: 'resolved' }), rep('cash', 'carol', fix), rep('cashBob', 'bob', fix), rep('cashAdmin', 'carol', fix), rep('let', 'carol', fix),
      rep('noSecond', 'bob', { ...fix, status: 'resolved' }), second('noSecond', 'alice'), second('cash2', 'carol'), rep('noDave', 'bob', fix), rep('noKeep', 'bob', fix)])
      await setDoc(doc(f, `reports/${r.id}`), r);
  });
  await t('Gina changes "didn\'t receive" to received', 'allow', () => answer(G, 'rjFix', 'no1', 'gina'));
  await t('Gina changes it back', 'deny', () => answer(G, 'rjFix', 'no1', 'gina', 'rejected'));
  await t('Dave keeps "didn\'t receive" on a report Gina took', 'deny', () => answer(D, 'rjFix', 'noKeep', 'dave', 'rejected'));
  await t('Gina keeps "didn\'t receive"', 'allow', () => answer(G, 'rjFix', 'noKeep', 'gina', 'rejected'));
  await t('Gina changes that decision to received', 'deny', () => answer(G, 'rjFix', 'noKeep', 'gina'));
  await t('Gina keeps one nobody reported', 'deny', () => answer(G, 'rjFix', 'no2', 'gina', 'rejected'));
  await t('Gina changes one nobody reported', 'deny', () => answer(G, 'rjFix', 'no2', 'gina'));
  await t('Gina changes the host\'s older answer', 'allow', () => answer(G, 'rjFix', 'noHost', 'gina'));
  await t('Gina changes what another admin decided', 'deny', () => answer(G, 'rjFix', 'noAdmin', 'gina'));
  await t('Gina changes one on a report Dave took', 'deny', () => answer(G, 'rjFix', 'noTwo', 'gina'));
  await t('Gina changes one after its report was resolved', 'deny', () => answer(G, 'rjFix', 'noThree', 'gina'));
  await t('Dave changes one on a report Gina took', 'deny', () => answer(D, 'rjFix', 'noDave', 'dave'));
  await t('Carol changes her own answer', 'deny', () => answer(C, 'rjFix', 'no3', 'carol'));
  await t('Bob makes his refused payment received', 'deny', () => answer(B, 'rjFix', 'no3', 'bob'));
  await t('Carol takes back cash she marked by mistake', 'deny', () => answer(C, 'rjFix', 'cash', 'carol', 'rejected'));
  await t('Gina changes and edits the receiver', 'deny', () => updateDoc(doc(G, 'jamiyas/rjFix'), { 'payments.cash.status': 'rejected', 'payments.cash.answeredBy': 'gina',
    'payments.cash.answeredAt': Timestamp.now(), 'payments.cash.receiverId': 'alice', paymentEdited: 'cash' }));
  await t('Gina changes cash Carol marked by mistake to not paid', 'allow', () => answer(G, 'rjFix', 'cash', 'gina', 'rejected'));
  await t('Gina makes a payment not paid when only Bob reported it', 'deny', () => answer(G, 'rjFix', 'cashBob', 'gina', 'rejected'));
  await t('Gina makes another admin\'s received not paid', 'deny', () => answer(G, 'rjFix', 'cashAdmin', 'gina', 'rejected'));
  await t('Gina brings back a forgiven debt', 'deny', () => answer(G, 'rjFix', 'let', 'gina', 'rejected'));
  await t('Gina reads the proof from a second report', 'allow', () => proof(G, 'noSecond', 'rjFix'));
  await t('Gina decides from the host\'s second report', 'allow', () => answer(G, 'rjFix', 'noSecond', 'gina'));
  await t('Gina undoes a wrong "paid" from Carol\'s second report', 'allow', () => answer(G, 'rjFix', 'cash2', 'gina', 'rejected'));
  await t('Bob sends his second report', 'allow', () => sendGroupReport(B, 'new1_bob_2', mine({ id: 'new1_bob_2' })));
  await t('Carol uses Bob\'s second report id', 'deny', () => sendGroupReport(C, 'new2_bob_2', mine({ id: 'new2_bob_2', paymentId: 'new2', reporterId: 'carol' })));

  // Only the admin who took a report works on it
  const put = (id, o = {}) => env.withSecurityRulesDisabled(async (ctx) => setDoc(doc(ctx.firestore(), `reports/${id}`), rep('x', 'bob', { id, ...o })));
  await put('own1'); await put('own2', { handlerId: null, handlerName: null }); await put('own3'); await put('own4', { status: 'resolved' }); await put('own5');
  const closing = (note, by) => ({ status: 'resolved', outcome: 'noAction', adminNote: note, resolvedAt: Timestamp.now(), resolvedById: by, resolvedByName: by });
  await t('Gina gives it back', 'allow', () => updateDoc(doc(G, 'reports/own1'), { handlerId: null, handlerName: null }));
  await t('Dave takes it now', 'allow', () => takeGroupReport(D, 'rj', 'own1', 'dave'));
  await t('Dave gives the assignment back', 'allow', () => releaseGroupReport(D, 'rj', 'own1'));
  await t('Gina resolves her report with a warning', 'allow', () => updateDoc(doc(G, 'reports/own3'), { ...closing('Late', 'gina'), outcome: 'warning', aboutUserId: 'carol', aboutName: 'Carol' }));
  await t('Dave cannot auto-close another admin’s report while its group still exists', 'deny', () => updateDoc(doc(D, 'reports/own5'), closing('The group was deleted', 'dave')));

  await t('Dave (admin) cannot close a reported Jamiya without taking it', 'deny', () => updateDoc(doc(D, 'jamiyas/rj'), { status: 'completed' }));
  // The last round ends with a payment still waiting.
  await env.withSecurityRulesDisabled(async (ctx) => setDoc(doc(ctx.firestore(), 'jamiyas/rjLast'), { ...running, currentRound: 3, startDate: ago(65), payments: { w: P('w', { round: 3, receiverId: 'bob', memberId: 'alice', payerId: 'alice' }) } }));
  await t('Bob finishes it while a payment waits', 'allow', () => updateDoc(doc(B, 'jamiyas/rjLast'), { status: 'completed' }));
}

// An admin and a reported Qattah payment (31 Dec): only from a report, only the admin who took it
{
  const G = db('gina'), at = Timestamp.now();
  const P = (id, o = {}) => ({ id, payerId: 'bob', amount: 10000, method: 'cash', status: 'sent', sentAt: past, hasProof: false, ...o });
  const Q = (o = {}) => ({ title: 'Dinner', kind: 'equal', hostId: 'alice', participantIds: ['alice', 'bob', 'carol'], invitedIds: [], status: 'open', total: 30000,
    shares: { alice: 10000, bob: 10000, carol: 10000 }, paid: { alice: 10000 }, createdAt: past, ...o });
  const byHost = (status) => ({ status, answeredBy: 'alice', answeredAt: past });
  const rc = (qid, o = {}) => ({ payerId: 'bob', amount: 10000, method: 'cash', module: 'qattah', groupId: qid, status: 'succeeded', recordedBy: 'alice', createdAt: past, ...o });
  // One Qattah per case: the payment `x${n}`, who reported it, and who took the report.
  const make = async (qid, q, report, receipt) => env.withSecurityRulesDisabled(async (ctx) => {
    const f = ctx.firestore();
    await setDoc(doc(f, `qattahs/${qid}`), Q(q));
    if (receipt) await setDoc(doc(f, `payments/${qid}p`), rc(qid, receipt));
    if (report) {
      const { by, second, ...o } = report;
      const id = `${qid}p_${by}${second ? '_2' : ''}`;
      await setDoc(doc(f, `reports/${id}`), { id, reporterId: by, reporterName: by, module: 'qattah', groupId: qid, paymentId: `${qid}p`, reason: 'x', status: 'open', handlerId: 'gina', ...o });
    }
  });
  const one = (qid, o) => ({ payments: { [`${qid}p`]: P(`${qid}p`, o) } });
  const ans = (qid, status, by = 'gina') => ({ [`payments.${qid}p.status`]: status, [`payments.${qid}p.answeredBy`]: by, [`payments.${qid}p.answeredAt`]: at, paymentEdited: `${qid}p` });
  const receive = (ctx, qid, by = 'gina', o = {}, more = {}) => { const b = writeBatch(ctx);
    b.update(doc(ctx, `qattahs/${qid}`), { ...ans(qid, 'confirmed', by), 'paid.bob': 10000, lastPaymentId: `${qid}p`, ...more });
    b.set(doc(ctx, `payments/${qid}p`), rc(qid, { createdAt: serverTimestamp(), ...o })); return b.commit(); };
  const refuse = (ctx, qid, by = 'gina') => updateDoc(doc(ctx, `qattahs/${qid}`), ans(qid, 'rejected', by));
  const back = (ctx, qid, { by = 'gina', payment = true, left = deleteField(), receipt = true, more = {} } = {}) => { const b = writeBatch(ctx);
    b.update(doc(ctx, `qattahs/${qid}`), { ...(payment ? ans(qid, 'rejected', by) : { paymentEdited: `${qid}p` }), 'paid.bob': left, ...more });
    if (receipt) b.update(doc(ctx, `payments/${qid}p`), { status: 'failed' }); return b.commit(); };
  const paid = { alice: 10000, bob: 10000 };

  await make('qa1', one('qa1'), { by: 'bob' });
  // Only the admin handling the specific report can decide a disputed Qattah payment.
  await t('Qattah report: Dave decides one Gina took', 'deny', () => receive(D, 'qa1', 'dave'));
  await t('Qattah report: Gina receives more than the payment', 'deny', () => receive(G, 'qa1', 'gina', { amount: 20000 }));
  await t('Qattah report: Gina says received', 'allow', () => receive(G, 'qa1'));
  await t('Qattah report: Alice (host) sees that receipt', 'allow', () => getDoc(doc(A, 'payments/qa1p')));
  await make('qa2', one('qa2'), { by: 'alice' });
  await t('Qattah report: Gina says not received, from the host\'s report', 'allow', () => refuse(G, 'qa2'));
  await make('qa3', one('qa3'));
  await t('Qattah, no report: Gina says received', 'deny', () => receive(G, 'qa3'));
  await make('qa4', one('qa4'), { by: 'bob', handlerId: null });
  await t('Qattah report given back: Gina says received', 'deny', () => receive(G, 'qa4'));
  await make('qa5', one('qa5'), { by: 'bob', status: 'resolved' });
  await t('Qattah report resolved: Gina says received', 'deny', () => receive(G, 'qa5'));

  await make('qb1', one('qb1', byHost('rejected')), { by: 'bob' });
  await t('Host said it didn\'t arrive: Bob makes it received', 'deny', () => receive(B, 'qb1', 'bob'));
  await t('Host said it didn\'t arrive: Gina changes it to received', 'allow', () => receive(G, 'qb1'));
  await make('qb6', one('qb6', byHost('rejected')), { by: 'bob' });
  await t('Host said it didn\'t arrive: Gina keeps it as not received', 'allow', () => refuse(G, 'qb6'));
  await make('qb2', one('qb2', byHost('rejected')));
  await t('Host said it didn\'t arrive, no report: Gina changes it', 'deny', () => receive(G, 'qb2'));
  await make('qb3', one('qb3', byHost('rejected')), { by: 'bob', second: true });
  await t('Host said it didn\'t arrive: Gina decides from Bob\'s second report', 'allow', () => receive(G, 'qb3'));
  await make('qb4', one('qb4', { ...byHost('rejected'), answeredBy: 'dave' }), { by: 'bob' });
  await make('qb5', { ...one('qb5', byHost('rejected')), status: 'closed' }, { by: 'bob' });
  await t('Closed Qattah: Gina changes it to received', 'allow', () => receive(G, 'qb5'));

  await make('qc1', { ...one('qc1', byHost('confirmed')), paid, status: 'closed', closeRequestedAt: past, closeApprovals: ['bob'], hiddenFor: ['bob'] }, { by: 'alice' }, {});
  const clear = { status: 'open', closeRequestedAt: deleteField(), closeApprovals: [], hiddenFor: [] };
  await t('Confirmed by mistake: Alice takes it back herself', 'deny', () => back(A, 'qc1', { by: 'alice', more: clear }));
  await t('Confirmed by mistake: Dave does it on Gina\'s report', 'deny', () => back(D, 'qc1', { by: 'dave', more: clear }));
  await t('Confirmed by mistake: Gina changes only the receipt', 'deny', () => updateDoc(doc(G, 'payments/qc1p'), { status: 'failed' }));
  await t('Confirmed by mistake: Gina takes back only a part', 'deny', () => back(G, 'qc1', { left: 5000, more: clear }));
  await t('Confirmed by mistake: Gina changes it to not paid and it opens again', 'allow', () => back(G, 'qc1', { more: clear }));
  await t('Confirmed by mistake: Bob records it again', 'allow', () => updateDoc(doc(B, 'qattahs/qc1'), { 'payments.again': P('again', { sentAt: at }), paymentEdited: 'again' }));
  await t('Confirmed by mistake: Gina makes the receipt paid again', 'deny', () => updateDoc(doc(G, 'payments/qc1p'), { status: 'succeeded' }));
  await make('qc2', { ...one('qc2', byHost('confirmed')), paid }, { by: 'bob' }, {});
  await t('Confirmed, only Bob reported it: Gina changes it to not paid', 'deny', () => back(G, 'qc2'));

  await make('qd1', { paid }, { by: 'alice' }, {});
  await t('Marked as paid by mistake: Dave does it on Gina\'s report', 'deny', () => back(D, 'qd1', { payment: false }));
  await t('Marked as paid by mistake: Gina changes it to not paid', 'allow', () => back(G, 'qd1', { payment: false }));
  await t('Marked as paid by mistake: Gina does it twice', 'deny', () => back(G, 'qd1', { payment: false }));

  // Marked as paid, closed, reported, changed to not paid, marked again, several times. The receipt is
  // saved late (when the host reports it), after the Qattah closed.
  await make('qr1', { ...one('qr1', { status: 'rejected', answeredBy: 'gina', answeredAt: at }), paymentEdited: 'qr1p',
    participantIds: ['alice', 'bob'], total: 20000, shares: { alice: 10000, bob: 10000 } });
  for (const n of [1, 2, 3]) {
    const id = `qr1cash${n}`;
    await t(`Again ${n}: Alice marks Bob as paid`, 'allow', () => updateDoc(doc(A, 'qattahs/qr1'), { 'paid.bob': 10000 }));
    await t(`Again ${n}: Alice closes it`, 'allow', () => updateDoc(doc(A, 'qattahs/qr1'), { status: 'closed' }));
    await t(`Again ${n}: Alice saves the missing receipt`, 'allow', () => setDoc(doc(A, `payments/${id}`),
      { id, payerId: 'bob', amount: 10000, method: 'cash', module: 'qattah', groupId: 'qr1', status: 'succeeded', createdAt: serverTimestamp(), recordedBy: 'alice' }));
    await t(`Again ${n}: Alice saves the same receipt twice`, 'deny', () => setDoc(doc(A, `payments/${id}`),
      { id, payerId: 'bob', amount: 10000, method: 'cash', module: 'qattah', groupId: 'qr1', status: 'succeeded', createdAt: serverTimestamp(), recordedBy: 'alice' }));
    await t(`Again ${n}: Alice reports it`, 'allow', () => sendGroupReport(A, `${id}_alice`,
      { id: `${id}_alice`, reporterId: 'alice', reporterName: 'alice', module: 'qattah', groupId: 'qr1', paymentId: id, reason: 'x', status: 'open' }));
    await t(`Again ${n}: Gina takes the report`, 'allow', () => takeGroupReport(G, 'qr1', `${id}_alice`, 'gina'));
    await t(`Again ${n}: Gina changes it to not paid`, 'allow', () => { const b = writeBatch(G);
      b.update(doc(G, 'qattahs/qr1'), { paymentEdited: id, 'paid.bob': deleteField(), status: 'open' });
      b.update(doc(G, `payments/${id}`), { status: 'failed' }); return b.commit(); });
  }
  await make('qd2', { paid }, null, {});
  await t('Marked as paid, no report: Gina changes it to not paid', 'deny', () => back(G, 'qd2', { payment: false }));
  await make('qd3', { paid: { ...paid, carol: 10000 } }, { by: 'alice' }, {});

  await make('qe1', { shares: { alice: 10000, bob: 0, carol: 20000 }, paid: { alice: 10000, bob: 0 } });
  await t('No report needed: Gina removes someone who owes nothing', 'allow', () => updateDoc(doc(G, 'qattahs/qe1'), { participantIds: arrayRemove('bob'), 'shares.bob': deleteField(), 'paid.bob': deleteField() }));
  await t('No report needed: Gina closes a Qattah', 'allow', () => updateDoc(doc(G, 'qattahs/qe1'), { status: 'closed' }));
}

await env.withSecurityRulesDisabled(async (ctx) => setDoc(doc(ctx.firestore(), 'reports/rp1'), { reporterId: 'alice', reporterName: 'Alice', reason: 'Late', status: 'open' }));
await t('Dave (admin) resolves a report', 'allow', () => updateDoc(doc(D, 'reports/rp1'), { status: 'resolved', outcome: 'warning', adminNote: 'Talked to them', handlerId: 'dave', handlerName: 'Dave' }));
await t('Alice edits her own report after it was resolved', 'deny', () => updateDoc(doc(A, 'reports/rp1'), { status: 'open' }));
await t('Dave (admin) pauses Jam\'iya', 'allow', () => setDoc(doc(D, 'appConfig/features'), { jamiyaPaused: true, lammahPaused: false, qattahPaused: false }));
await t('Bob pauses Lammah', 'deny', () => setDoc(doc(B, 'appConfig/features'), { lammahPaused: true }));
await t('Bob reads which features are paused', 'allow', () => getDoc(doc(B, 'appConfig/features')));
await t('Bob creates a Jam\'iya while it is paused', 'deny', () => setDoc(doc(B, 'jamiyas/p1'), { ...jam, hostId: 'bob', memberIds: ['bob'] }));
await t('Dave (admin) turns Jam\'iya back on', 'allow', () => setDoc(doc(D, 'appConfig/features'), { jamiyaPaused: false, lammahPaused: false, qattahPaused: false }));
await t('Bob creates a Jam\'iya again', 'allow', () => setDoc(doc(B, 'jamiyas/p2'), { ...jam, hostId: 'bob', memberIds: ['bob'] }));
const ann = (by) => ({ id: 'a1', title: 'Payments are slow', body: '', adminId: by, adminName: 'Dave', isActive: true, createdAt: serverTimestamp() });
await t('Dave (admin) posts an announcement', 'allow', () => setDoc(doc(D, 'announcements/a1'), ann('dave')));
await t('Bob reads the announcements', 'allow', () => getDocs(collection(B, 'announcements')));
await t('Bob posts an announcement', 'deny', () => setDoc(doc(B, 'announcements/a2'), ann('bob')));
await t('Dave (admin) ends the announcement', 'allow', () => updateDoc(doc(D, 'announcements/a1'), { isActive: false }));
await t('Dave (admin) deletes an announcement', 'deny', () => del(D, 'announcements/a1'));

// A swap between two members: whoever completes it tells the host.
await env.withSecurityRulesDisabled(async (ctx) => setDoc(doc(ctx.firestore(), 'jamiyas/swapHost'), { ...jam, status: 'active', currentRound: 1, memberIds: ['alice', 'bob', 'carol'], turns: { alice: 1, bob: 3, carol: 2 } }));
const swapNote = (from) => ({ title: 'Bob and Carol swapped rounds 2 and 3', body: 'Family Circle', isRead: false, kind: 'swapAccepted', module: 'jamiya', groupId: 'swapHost', fromUserId: from, createdAt: serverTimestamp() });
await t('Bob tells the host about his swap with Carol', 'allow', () => setDoc(doc(B, 'users/alice/notifications/swapHost1'), swapNote('bob')));
await t('Bob tells the host as if he were Carol', 'deny', () => setDoc(doc(B, 'users/alice/notifications/swapHost2'), swapNote('carol')));
await t('Erin (not a member) tells the host about a swap', 'deny', () => setDoc(doc(db('erin'), 'users/alice/notifications/swapHost3'), swapNote('erin')));

// ---------- Qattah payments the host checks ----------
const qsendProof = (d, qid, p, proof = {}) => {
  const b = writeBatch(d);
  b.update(doc(d, `qattahs/${qid}`), { [`payments.${p.id}`]: p, paymentEdited: p.id });
  b.set(doc(d, `qattahs/${qid}/paymentProofs/${p.id}`), { id: p.id, payerId: p.payerId, reference: 'BP-1', imageBase64: 'abc', createdAt: serverTimestamp(), ...proof });
  return b.commit();
};
// The host answers: confirmed raises `paid` and saves the receipt in the same write.
const qconfirm = (d, qid, id, payer, amount, newPaid, by = 'alice', receiptOver = {}) => {
  const b = writeBatch(d);
  b.update(doc(d, `qattahs/${qid}`), { [`payments.${id}.status`]: 'confirmed', [`payments.${id}.answeredBy`]: by,
    [`payments.${id}.answeredAt`]: Timestamp.now(), paymentEdited: id, [`paid.${payer}`]: newPaid, lastPaymentId: id });
  b.set(doc(d, `payments/${id}`), { payerId: payer, amount, method: 'benefitPay', module: 'qattah', groupId: qid, status: 'succeeded', recordedBy: by, ...receiptOver });
  return b.commit();
};
const qreject = (d, qid, id, by = 'alice') => updateDoc(doc(d, `qattahs/${qid}`),
  { [`payments.${id}.status`]: 'rejected', [`payments.${id}.answeredBy`]: by, [`payments.${id}.answeredAt`]: Timestamp.now(), paymentEdited: id });
await env.withSecurityRulesDisabled(async (ctx) => {
  const f = ctx.firestore();
  await setDoc(doc(f, 'qattahs/w1'), { ...qat });
  await setDoc(doc(f, 'qattahs/w2'), { ...qat, kind: 'target', total: 0, target: 50000, shares: {}, paid: {} });
  await setDoc(doc(f, 'qattahs/w3'), { ...qat, status: 'closed' });
  await setDoc(doc(f, 'qattahs/w4'), { ...qat, kind: 'itemised', shares: {}, picks: {}, paid: {} });
  await setDoc(doc(f, 'qattahs/w5'), { ...qat, kind: 'target', total: 0, target: 50000, shares: {}, paid: {}, status: 'closed',
    payments: { late: qpay('late', { amount: 3000 }) } });
});
await t('Alice opens a collection Bob can leave', 'allow', () => setDoc(doc(A, 'qattahs/leavePay'), { ...qat, kind: 'flexible', total: 0, shares: {}, paid: {} }));
await t('Bob sends a payment before leaving', 'allow', () => qsend(B, 'leavePay', qpay('beforeLeave', { amount: 3000 })));
await t('Bob leaves after sending a payment', 'allow', () => updateDoc(doc(B, 'qattahs/leavePay'), { leftIds: ['bob'] }));
await t('Bob pays directly after leaving', 'deny', () => payQ(B, 'bob', 'leavePay', 'leftDirect', 3000, 3000));
await t('Bob sends a payment after leaving', 'deny', () => qsend(B, 'leavePay', qpay('leftSend', { amount: 3000 })));
await t('Alice confirms the payment Bob sent before leaving', 'allow', () => qconfirm(A, 'leavePay', 'beforeLeave', 'bob', 3000, 3000));
await t('Bob undoes leaving', 'allow', () => updateDoc(doc(B, 'qattahs/leavePay'), { leftIds: [] }));
await t('Bob pays directly after returning', 'allow', () => payQ(B, 'bob', 'leavePay', 'leftDirect', 6000, 3000));
await t('Bob records a cash payment for the host to check', 'allow', () => qsend(B, 'w1', qpay('wp1')));
await t('Bob records a BenefitPay payment with its proof', 'allow', () => qsendProof(B, 'w1', qpay('wp2', { method: 'benefitPay', hasProof: true })));
await t('Bob records a bank transfer without its proof', 'deny', () => qsend(B, 'w1', qpay('wp3', { method: 'bankTransfer', hasProof: true })));
await t('Bob saves a BenefitPay proof with no screenshot', 'deny', () => qsendProof(B, 'w1', qpay('wp4', { method: 'benefitPay', hasProof: true }), { imageBase64: null }));
await t('Bob saves a screenshot that is too big', 'deny', () => qsendProof(B, 'w1', qpay('wp5', { method: 'benefitPay', hasProof: true }), { imageBase64: 'a'.repeat(700001) }));
await t('Bob records a payment already confirmed', 'deny', () => qsend(B, 'w1', qpay('wp6', { status: 'confirmed' })));
await t('Bob records a payment in Carol\'s name', 'deny', () => qsend(B, 'w1', qpay('wp7', { payerId: 'carol' })));
await t('Bob records more than his share', 'deny', () => qsend(B, 'w1', qpay('wp8', { amount: 20000 })));
await t('Bob records a payment of 0', 'deny', () => qsend(B, 'w1', qpay('wp9', { amount: 0 })));
await t('Bob backdates a payment', 'deny', () => qsend(B, 'w1', qpay('wp10', { sentAt: ago(3) })));
await t('Bob records a payment and marks himself paid too', 'deny', () => updateDoc(doc(B, 'qattahs/w1'), { 'payments.wp11': qpay('wp11'), paymentEdited: 'wp11', 'paid.bob': 10000 }));
await t('Bob changes another payment while recording his', 'deny', () => updateDoc(doc(B, 'qattahs/w1'), { 'payments.wp12': qpay('wp12'), 'payments.wp1.status': 'confirmed', paymentEdited: 'wp12' }));
await t('Erin (not in it) records a payment', 'deny', () => qsend(E, 'w1', qpay('wp13', { payerId: 'erin' })));
await t('Bob records a payment in a closed Qattah', 'deny', () => qsend(B, 'w3', qpay('wp14')));
await t('Bob records a payment in a receipt split', 'deny', () => qsend(B, 'w4', qpay('wp15')));
await t('Bob records a payment for the items he chose (receipt)', 'allow', () => updateDoc(doc(B, 'qattahs/w4'),
  { 'payments.wp18': qpay('wp18', { amount: 2500 }), paymentEdited: 'wp18', 'picks.bob': { i1: 100 }, 'shares.bob': 2500 }));
await t('Bob records a receipt payment that is not what his items cost', 'deny', () => updateDoc(doc(B, 'qattahs/w4'),
  { 'payments.wp19': qpay('wp19', { amount: 1000 }), paymentEdited: 'wp19', 'picks.bob': { i1: 100 }, 'shares.bob': 2500 }));
await t('Bob records a receipt payment and marks it paid too', 'deny', () => updateDoc(doc(B, 'qattahs/w4'),
  { 'payments.wp20': qpay('wp20', { amount: 2500 }), paymentEdited: 'wp20', 'picks.bob': { i1: 100 }, 'shares.bob': 2500, 'paid.bob': 2500 }));
await t('Bob records a receipt payment and changes Carol\'s items', 'deny', () => updateDoc(doc(B, 'qattahs/w4'),
  { 'payments.wp21': qpay('wp21', { amount: 2500 }), paymentEdited: 'wp21', 'picks.bob': { i1: 100 }, 'shares.bob': 2500, 'picks.carol': { i2: 100 } }));
await t('Bob records a receipt payment without choosing any items', 'deny', () => updateDoc(doc(B, 'qattahs/w4'),
  { 'payments.wp22': qpay('wp22', { amount: 2500 }), paymentEdited: 'wp22', 'picks.bob': {}, 'shares.bob': 2500 }));
await t('Alice (host) records a payment for herself', 'deny', () => qsend(A, 'w1', qpay('wp16', { payerId: 'alice' })));
await t('Bob contributes to a target collection for the host to check', 'allow', () => qsend(B, 'w2', qpay('wp17', { amount: 3000 })));
await t('Bob reads his own proof', 'allow', () => getDoc(doc(B, 'qattahs/w1/paymentProofs/wp2')));
await t('Alice (host) reads the proof', 'allow', () => getDoc(doc(A, 'qattahs/w1/paymentProofs/wp2')));
await t('Carol reads Bob\'s proof', 'deny', () => getDoc(doc(C, 'qattahs/w1/paymentProofs/wp2')));
await t('Bob confirms his own payment', 'deny', () => qconfirm(B, 'w1', 'wp1', 'bob', 10000, 10000, 'bob'));
await t('Carol confirms Bob\'s payment', 'deny', () => qconfirm(C, 'w1', 'wp1', 'bob', 10000, 10000, 'carol'));
await t('Alice confirms it but says Bob answered', 'deny', () => qconfirm(A, 'w1', 'wp1', 'bob', 10000, 10000, 'bob'));
await t('Alice confirms it without the receipt', 'deny', () => updateDoc(doc(A, 'qattahs/w1'), { 'payments.wp1.status': 'confirmed', 'payments.wp1.answeredBy': 'alice', 'payments.wp1.answeredAt': Timestamp.now(), paymentEdited: 'wp1', 'paid.bob': 10000, lastPaymentId: 'wp1' }));
await t('Alice confirms but raises Bob\'s paid by too much', 'deny', () => qconfirm(A, 'w1', 'wp1', 'bob', 10000, 20000));
await t('Alice confirms with a receipt for the wrong amount', 'deny', () => qconfirm(A, 'w1', 'wp1', 'bob', 5000, 10000));
await t('Alice confirms she received it', 'allow', () => qconfirm(A, 'w1', 'wp1', 'bob', 10000, 10000));
await t('Alice answers the same payment again', 'deny', () => qreject(A, 'w1', 'wp1'));
await t('Alice says she did not receive the other one', 'allow', () => qreject(A, 'w1', 'wp2'));
await t('Bob reads his receipt', 'allow', () => getDoc(doc(B, 'payments/wp1')));
await t('Bob says his own payment was not received', 'deny', () => qreject(B, 'w1', 'wp17', 'bob'));
await t('Alice confirms a payment after the target closed', 'allow', () => qconfirm(A, 'w5', 'late', 'bob', 3000, 3000));

// Collections: people are invited and answer first
const inv = { ...qat, kind: 'flexible', total: 0, shares: {}, paid: {}, participantIds: ['alice', 'bob', 'carol'], invitedIds: ['bob', 'carol'] };
await t('Alice creates a collection and invites Bob and Carol', 'allow', () => setDoc(doc(A, 'qattahs/in1'), inv));
await t('Alice creates a collection saying Carol already accepted', 'deny', () => setDoc(doc(A, 'qattahs/in2'), { ...inv, invitedIds: ['bob'] }));
await t('Alice creates a split with invited people', 'deny', () => setDoc(doc(A, 'qattahs/in3'), { ...qat, invitedIds: ['bob', 'carol'] }));
await t('Bob gives before accepting', 'deny', () => payQ(B, 'bob', 'in1', 'ri1', 5000, 5000));
await t('Bob accepts for Carol', 'deny', () => updateDoc(doc(B, 'qattahs/in1'), { invitedIds: ['bob'] }));
await t('Alice (host) accepts for Bob', 'deny', () => updateDoc(doc(A, 'qattahs/in1'), { invitedIds: ['carol'] }));
await t('Bob accepts', 'allow', () => updateDoc(doc(B, 'qattahs/in1'), { invitedIds: ['carol'] }));
await t('Bob declines after accepting', 'deny', () => updateDoc(doc(B, 'qattahs/in1'), { participantIds: ['alice', 'carol'] }));
await t('Carol declines and takes Bob out', 'deny', () => updateDoc(doc(C, 'qattahs/in1'), { invitedIds: [], participantIds: ['alice'] }));
await t('Alice adds Erin without inviting her', 'deny', () => updateDoc(doc(A, 'qattahs/in1'), { participantIds: ['alice', 'bob', 'carol', 'erin'] }));
await t('Alice adds Erin as invited', 'allow', () => updateDoc(doc(A, 'qattahs/in1'), { participantIds: ['alice', 'bob', 'carol', 'erin'], invitedIds: ['carol', 'erin'] }));
await t('Alice removes Erin again', 'allow', () => updateDoc(doc(A, 'qattahs/in1'), { participantIds: ['alice', 'bob', 'carol'], invitedIds: ['carol'] }));
await t('Carol declines', 'allow', () => updateDoc(doc(C, 'qattahs/in1'), { invitedIds: [], participantIds: ['alice', 'bob'] }));
await t('Bob gives after accepting', 'allow', () => payQ(B, 'bob', 'in1', 'ri2', 5000, 5000));
await t('Alice removes Bob, who gave', 'deny', () => updateDoc(doc(A, 'qattahs/in1'), { participantIds: ['alice', 'carol'], invitedIds: ['carol'] }));
await env.withSecurityRulesDisabled(async (ctx) => {
  await setDoc(doc(ctx.firestore(), 'users/nadia'), { role: 'member', status: 'limited' });
  await setDoc(doc(ctx.firestore(), 'qattahs/in4'), { ...inv, participantIds: ['alice', 'nadia', 'bob'], invitedIds: ['nadia', 'bob'] });
});
await t('Nadia (restricted) accepts a collection', 'deny', () => updateDoc(doc(db('nadia'), 'qattahs/in4'), { invitedIds: ['bob'] }));
await t('Nadia (restricted) declines it', 'allow', () => updateDoc(doc(db('nadia'), 'qattahs/in4'), { invitedIds: ['bob'], participantIds: ['alice', 'bob'] }));

// Until someone else has paid, the host can add and remove people
const half = { participantIds: ['alice', 'bob'], shares: { alice: 15000, bob: 15000 }, paid: { alice: 15000 } };
await env.withSecurityRulesDisabled(async (ctx) => {
  for (const id of ['pe1', 'pe2', 'pe6']) await setDoc(doc(ctx.firestore(), `qattahs/${id}`), qat);
  await setDoc(doc(ctx.firestore(), 'qattahs/pe3'), rec);
  await setDoc(doc(ctx.firestore(), 'qattahs/pe4'), { ...qat, kind: 'custom', paid: {}, linkedLammahId: 'l1' });
  await setDoc(doc(ctx.firestore(), 'qattahs/pe5'), { ...qat, status: 'closed' });
});
await t('Bob removes Carol with new shares', 'deny', () => updateDoc(doc(B, 'qattahs/pe1'), half));
await t('Alice removes Carol but keeps her share', 'deny', () => updateDoc(doc(A, 'qattahs/pe1'), { participantIds: ['alice', 'bob'] }));
await t('Alice changes the total with the people', 'deny', () => updateDoc(doc(A, 'qattahs/pe1'), { ...half, total: 1 }));
await t('Alice marks Bob paid while editing people', 'deny', () => updateDoc(doc(A, 'qattahs/pe1'), { ...half, paid: { alice: 15000, bob: 15000 } }));
await t('Alice removes Carol and divides again', 'allow', () => updateDoc(doc(A, 'qattahs/pe1'), half));
await t('Alice removes everyone', 'deny', () => updateDoc(doc(A, 'qattahs/pe1'), { participantIds: ['alice'], shares: { alice: 30000 }, paid: { alice: 30000 } }));
await t('Bob pays, then Alice removes him', 'deny', () => payQ(B, 'bob', 'pe2', 'rp1', 10000, 10000)
  .then(() => updateDoc(doc(A, 'qattahs/pe2'), { participantIds: ['alice', 'carol'], shares: { alice: 15000, carol: 15000 }, paid: { alice: 15000 } })));
// The way the app saves it: only the entries that changed, and the removed person's deleted.
await t('Alice removes Bob from pe6, field by field', 'allow', () => updateDoc(doc(A, 'qattahs/pe6'), {
  participantIds: arrayRemove('bob'), 'shares.bob': deleteField(), 'shares.alice': 15000, 'shares.carol': 15000, 'paid.alice': 15000 }));
await t('Alice adds Erin to pe6, field by field', 'allow', () => updateDoc(doc(A, 'qattahs/pe6'), {
  participantIds: arrayUnion('erin'), 'shares.erin': 10000, 'shares.alice': 10000, 'shares.carol': 10000, 'paid.alice': 10000 }));
await t('Alice adds Erin to a receipt', 'allow', () => updateDoc(doc(A, 'qattahs/pe3'), { participantIds: ['alice', 'bob', 'carol', 'erin'] }));
await t('Alice edits the people of a Lammah cost', 'deny', () => updateDoc(doc(A, 'qattahs/pe4'), { ...half, paid: {} }));
await t('Alice edits the people of a closed Qattah', 'deny', () => updateDoc(doc(A, 'qattahs/pe5'), half));

// Any member who has joined adds people to a waiting Jam'iya, always as invited
const ap = { ...jam, memberCount: 6, memberIds: ['alice', 'bob', 'carol'], invitedIds: ['carol'], turns: { alice: 1, bob: 2 } };
const fresh = (id, o = {}) => env.withSecurityRulesDisabled((ctx) => setDoc(doc(ctx.firestore(), `jamiyas/${id}`), { ...ap, ...o }));
const add = (d, id, people, o = {}) => updateDoc(doc(d, `jamiyas/${id}`), { memberIds: [...ap.memberIds, ...people], invitedIds: ['carol', ...people], ...o });
await env.withSecurityRulesDisabled(async (ctx) => {
  await setDoc(doc(ctx.firestore(), 'users/lim'), { ...profile('lim'), status: 'limited' });
  await setDoc(doc(ctx.firestore(), 'appConfig/features'), { jamiyaPaused: false });
});
await fresh('ap1'); await fresh('ap2', { status: 'active', startDate: past, currentRound: 1 });
await fresh('ap3', { memberIds: [...ap.memberIds, 'lim'] });
await fresh('ap4', { memberIds: ['alice', 'bob'], invitedIds: [] });
await t('Add people: Carol, still invited', 'deny', () => add(C, 'ap1', ['mona']));
await t('Add people: someone outside', 'deny', () => add(db('zoe'), 'ap1', ['mona']));
await t('Add people: someone outside adds herself as invited', 'deny', () => add(db('zoe'), 'ap1', ['zoe']));
await t('Add people: signed out', 'deny', () => add(anon, 'ap1', ['mona']));
await t('Add people: after the start', 'deny', () => add(B, 'ap2', ['mona']));
await t('Add people: more than the places', 'deny', () => add(B, 'ap1', ['m1', 'm2', 'm3', 'm4']));
await t('Add people: without inviting them', 'deny', () => updateDoc(doc(B, 'jamiyas/ap1'), { memberIds: [...ap.memberIds, 'mona'] }));
await t('Add people: one invited, one straight in', 'deny', () => updateDoc(doc(B, 'jamiyas/ap1'), { memberIds: [...ap.memberIds, 'mona', 'dana'], invitedIds: ['carol', 'mona'] }));
await t('Add people: invited but not in the members', 'deny', () => updateDoc(doc(B, 'jamiyas/ap1'), { invitedIds: ['carol', 'mona'] }));
await t('Add people: makes a joined member invited again', 'deny', () => updateDoc(doc(B, 'jamiyas/ap1'), { memberIds: [...ap.memberIds, 'mona'], invitedIds: ['carol', 'mona', 'alice'] }));
await t('Add people: the same person twice', 'deny', () => add(B, 'ap1', ['mona', 'mona']));
await t('Add people: takes Carol out', 'deny', () => updateDoc(doc(B, 'jamiyas/ap1'), { memberIds: ['alice', 'bob', 'mona'], invitedIds: ['mona'] }));
await t('Add people: accepts for Carol', 'deny', () => updateDoc(doc(B, 'jamiyas/ap1'), { memberIds: [...ap.memberIds, 'mona'], invitedIds: ['mona'] }));
await t('Add people: gives them a turn', 'deny', () => add(B, 'ap1', ['mona'], { 'turns.mona': 3 }));
await t('Add people: raises the places', 'deny', () => add(B, 'ap1', ['mona'], { memberCount: 9 }));
await t('Add people: changes the name', 'deny', () => add(B, 'ap1', ['mona'], { name: 'X' }));
await t('Add people: a restricted member', 'deny', () => updateDoc(doc(db('lim'), 'jamiyas/ap3'), { memberIds: [...ap.memberIds, 'lim', 'mona'], invitedIds: ['carol', 'mona'] }));
await env.withSecurityRulesDisabled((ctx) => setDoc(doc(ctx.firestore(), 'appConfig/features'), { jamiyaPaused: true }));
await t('Add people: while Jam\'iya is paused', 'deny', () => add(B, 'ap1', ['mona']));
await env.withSecurityRulesDisabled((ctx) => setDoc(doc(ctx.firestore(), 'appConfig/features'), { jamiyaPaused: false }));
await t('Add people: Bob, a member', 'allow', () => add(B, 'ap1', ['mona', 'dana']));
await t('Add people: Bob tells Mona', 'allow', () => setDoc(doc(B, 'users/mona/notifications/ap'), { id: 'ap', kind: 'invitation', module: 'jamiya', groupId: 'ap1', fromUserId: 'bob', title: 'Bob invited you', body: '', isRead: false }));
await t('Add people: Bob tells someone he did not add', 'deny', () => setDoc(doc(B, 'users/zoe/notifications/ap'), { id: 'ap', kind: 'invitation', module: 'jamiya', groupId: 'ap1', fromUserId: 'bob', title: 'Bob invited you', body: '', isRead: false }));
await t('Add people: Mona accepts for herself', 'allow', () => updateDoc(doc(db('mona'), 'jamiyas/ap1'), { invitedIds: ['carol', 'dana'] }));
await t('Add people: Bob removes Dana', 'deny', () => updateDoc(doc(B, 'jamiyas/ap1'), { memberIds: arrayRemove('dana'), invitedIds: ['carol'] }));
await t('Add people: Alice (host) removes Dana', 'allow', () => updateDoc(doc(A, 'jamiyas/ap1'), { memberIds: arrayRemove('dana'), invitedIds: ['carol'] }));
await t('Add people: the first one, with nobody invited yet', 'allow', () => updateDoc(doc(B, 'jamiyas/ap4'), { memberIds: ['alice', 'bob', 'mona'], invitedIds: ['mona'] }));

// Without a turn: ask for someone's month. If they agree, they take a free one
const gv = { ...jam, memberCount: 6, memberIds: ['alice', 'bob', 'carol', 'dave', 'erin'], invitedIds: ['erin'], turns: { alice: 1, bob: 2 } };
const ask = (from, to, toRound, o = {}) => ({ id: 'x', fromUserId: from, toUserIds: [to], kind: 'direct', status: 'pending', toRound, createdAt: serverTimestamp(), ...o });
const room = (id, o = {}, r = {}) => env.withSecurityRulesDisabled(async (ctx) => {
  await setDoc(doc(ctx.firestore(), `jamiyas/${id}`), { ...gv, ...o });
  await setDoc(doc(ctx.firestore(), `jamiyas/${id}/swapRequests/r`), ask('carol', 'bob', 2, r));
});
const give = (d, id, turns, { j = {}, r = { status: 'accepted', acceptedBy: 'bob' } } = {}) => {
  const b = writeBatch(d);
  b.update(doc(d, `jamiyas/${id}`), { ...Object.fromEntries(Object.entries(turns).map(([k, v]) => [`turns.${k}`, v])), turnRequest: 'r', ...j });
  if (r) b.update(doc(d, `jamiyas/${id}/swapRequests/r`), r);
  return b.commit();
};
await room('g1');
const mk = (d, id, r) => setDoc(doc(d, `jamiyas/g1/swapRequests/${id}`), r);
await t('Ask for a month: Carol, without a turn, asks Bob', 'allow', () => mk(C, 'a1', ask('carol', 'bob', 2)));
await t('Ask for a month: one Bob does not hold', 'deny', () => mk(C, 'a2', ask('carol', 'bob', 3)));
await t('Ask for a month: Alice, who has a turn, leaves hers out', 'deny', () => mk(A, 'a3', ask('alice', 'bob', 2)));
await t('Ask for a month: Erin, only invited', 'deny', () => mk(db('erin'), 'a4', ask('erin', 'bob', 2)));
await t('Ask for a month: someone outside', 'deny', () => mk(db('zoe'), 'a5', ask('zoe', 'bob', 2)));
await t('Ask for a month: two people at once', 'deny', () => mk(C, 'a6', ask('carol', 'bob', 2, { toUserIds: ['bob', 'alice'] })));
await t('Ask for a month: Carol asks as Dave', 'deny', () => mk(C, 'a7', ask('dave', 'bob', 2)));
await t('Ask for a month: a free one', 'deny', () => mk(C, 'a8', ask('carol', 'dave', 5)));
await room('g2', { status: 'active', currentRound: 1, startDate: past });
await t('Ask for a month: after the start', 'deny', () => setDoc(doc(C, 'jamiyas/g2/swapRequests/a9'), ask('carol', 'bob', 2)));
await t('Give my month: after the start', 'deny', () => give(B, 'g2', { carol: 2, bob: 4 }));
await t('Give my month: Alice\'s instead', 'deny', () => give(B, 'g1', { carol: 1, bob: 4 }));
await t('Give my month: taking one that is taken', 'deny', () => give(B, 'g1', { carol: 2, bob: 1 }));
await t('Give my month: keeping it too', 'deny', () => give(B, 'g1', { carol: 2 }));
await t('Give my month: left without a turn', 'deny', () => give(B, 'g1', { carol: 2, bob: deleteField() }));
await t('Give my month: out of range', 'deny', () => give(B, 'g1', { carol: 2, bob: 7 }));
await t('Give my month: round 0', 'deny', () => give(B, 'g1', { carol: 2, bob: 0 }));
await t('Give my month: to Dave, who did not ask', 'deny', () => give(B, 'g1', { dave: 2, bob: 4 }));
await t('Give my month: Dave gets one too', 'deny', () => give(B, 'g1', { carol: 2, bob: 4, dave: 5 }));
await t('Give my month: moving Alice as well', 'deny', () => give(B, 'g1', { carol: 2, bob: 4, alice: 5 }));
await t('Give my month: changing the name too', 'deny', () => give(B, 'g1', { carol: 2, bob: 4 }, { j: { name: 'X' } }));
await t('Give my month: request left open', 'deny', () => give(B, 'g1', { carol: 2, bob: 4 }, { r: null }));
await t('Give my month: request declined instead', 'deny', () => give(B, 'g1', { carol: 2, bob: 4 }, { r: { status: 'declined' } }));
await t('Give my month: Carol takes it herself', 'deny', () => give(C, 'g1', { carol: 2, bob: 4 }));
await t('Give my month: Dave does it for Bob', 'deny', () => give(D, 'g1', { carol: 2, bob: 4 }));
await room('g3', { turns: { alice: 1, bob: 2, carol: 3 } });
await t('Give my month: Carol has a turn now', 'deny', () => give(B, 'g3', { carol: 2, bob: 4 }));
await room('g4', { invitedIds: ['carol'] });
await t('Give my month: to someone only invited', 'deny', () => give(B, 'g4', { carol: 2, bob: 4 }));
await room('g5', {}, { status: 'cancelled' });
await t('Give my month: the request was cancelled', 'deny', () => give(B, 'g5', { carol: 2, bob: 4 }));
await t('Give my month: Bob agrees and takes month 4', 'allow', () => give(B, 'g1', { carol: 2, bob: 4 }));
await t('Give my month: a second time', 'deny', () => give(B, 'g1', { carol: 4, bob: 5 }));
await room('g6', { turns: { alice: 1, bob: 2 } }, { toUserIds: ['alice'], toRound: 1 });
await t('Give my month: Alice, the host, agrees', 'allow', () => give(A, 'g6', { carol: 1, alice: 6 }, { r: { status: 'accepted', acceptedBy: 'alice' } }));
await env.withSecurityRulesDisabled(async (ctx) => {
  const many = Array.from({ length: 24 }, (_, i) => `p${i + 1}`);
  await setDoc(doc(ctx.firestore(), 'jamiyas/g24'), { ...gv, hostId: 'p1', memberCount: 24, memberIds: many, invitedIds: [], turns: Object.fromEntries(many.slice(0, 23).map((p, i) => [p, i + 1])) });
  await setDoc(doc(ctx.firestore(), 'jamiyas/g24/swapRequests/r'), ask('p24', 'p9', 9));
});
await t('Give my month: with 24 members', 'allow', () => give(db('p9'), 'g24', { p24: 9, p9: 24 }, { r: { status: 'accepted', acceptedBy: 'p9' } }));

// Qattah: reminders per person, leaving a collection, hiding my amount, undo of removing it
{
  const rq = (ctx, qid) => doc(ctx, `qattahs/${qid}`);
  const hourAgo = Timestamp.fromDate(new Date(Date.now() - 61 * 60000));
  const gift = { ...qat, kind: 'target', total: 0, target: 50000, shares: {}, paid: { bob: 5000 } };
  await env.withSecurityRulesDisabled(async (ctx) => {
    const f = ctx.firestore();
    await setDoc(rq(f, 'n1'), { ...qat });
    await setDoc(rq(f, 'n1b'), { ...qat });
    await setDoc(rq(f, 'n1closed'), { ...qat, status: 'closed' });
    await setDoc(rq(f, 'n2'), gift);
    await setDoc(rq(f, 'n3'), { ...gift, closeRequestedAt: Timestamp.now(), closeApprovals: [], paid: { bob: 5000, carol: 1000 }, leftIds: ['bob'] });
    await setDoc(rq(f, 'n4'), { ...gift, paid: {}, invitedIds: ['carol'] });
    await setDoc(rq(f, 'n5'), { ...gift, paid: {}, leftIds: ['bob'] });
    await setDoc(doc(f, 'qattahs/n1/paymentReminders/carol'), { id: 'carol', lastSentAt: hourAgo, sentBy: 'alice' });
  });
  let n = 0;
  const nudge = (ctx, qid, who, by, stamp = {}) => {
    const b = writeBatch(ctx);
    if (stamp) b.set(doc(ctx, `qattahs/${qid}/paymentReminders/${who}`), { id: who, lastSentAt: serverTimestamp(), sentBy: by, ...stamp });
    b.set(doc(ctx, `users/${who}/notifications/nudge${n++}`), { title: 'Reminder', isRead: false, kind: 'reminder', module: 'qattah', groupId: qid, fromUserId: by, createdAt: serverTimestamp() });
    return b.commit();
  };
  await t('Qattah reminder: Alice (host) reminds only Bob', 'allow', () => nudge(A, 'n1', 'bob', 'alice'));
  await t('Qattah reminder: Bob again straight away', 'deny', () => nudge(A, 'n1', 'bob', 'alice'));
  await t('Qattah reminder: without a stamp', 'deny', () => nudge(A, 'n1', 'bob', 'alice', null));
  await t('Qattah reminder: Carol, 61 minutes after her last one', 'allow', () => nudge(A, 'n1', 'carol', 'alice'));
  await t('Qattah reminder: with the phone\'s clock', 'deny', () => nudge(A, 'n1b', 'bob', 'alice', { lastSentAt: hourAgo }));
  await t('Qattah reminder: Bob (not the host) reminds Carol', 'deny', () => nudge(B, 'n1', 'carol', 'bob'));
  await t('Qattah reminder: someone who isn\'t in it', 'deny', () => nudge(A, 'n1', 'erin', 'alice'));
  await t('Qattah reminder: for a voluntary collection', 'deny', () => nudge(A, 'n2', 'carol', 'alice'));
  await t('Qattah reminder: after it closed', 'deny', () => nudge(A, 'n1closed', 'bob', 'alice'));
  await t('Qattah reminder: Alice reads the stamps', 'allow', () => getDocs(collection(A, 'qattahs/n1/paymentReminders')));
  await t('Qattah reminder: Bob reads his stamp', 'deny', () => getDoc(doc(B, 'qattahs/n1/paymentReminders/bob')));
  await t('Qattah reminder: Alice deletes a stamp', 'deny', () => deleteDoc(doc(A, 'qattahs/n1/paymentReminders/bob')));

  await t('Leaving: Bob takes Carol out', 'deny', () => updateDoc(rq(B, 'n2'), { leftIds: ['carol'] }));
  await t('Leaving: Alice (host) marks Bob as left', 'deny', () => updateDoc(rq(A, 'n2'), { leftIds: ['bob'] }));
  await t('Leaving: Bob leaves, taking his money out', 'deny', () => updateDoc(rq(B, 'n2'), { leftIds: ['bob'], 'paid.bob': deleteField() }));
  await t('Leaving: Bob leaves a collection he gave to', 'allow', () => updateDoc(rq(B, 'n2'), { leftIds: ['bob'] }));
  await t('Leaving: Bob undoes Carol\'s membership with his', 'deny', () => updateDoc(rq(B, 'n2'), { leftIds: ['carol'] }));
  await t('Leaving: Bob undoes it', 'allow', () => updateDoc(rq(B, 'n2'), { leftIds: [] }));
  await t('Leaving: Bob leaves a split', 'deny', () => updateDoc(rq(B, 'n1'), { leftIds: ['bob'] }));
  await t('Leaving: Alice (host) leaves her own', 'deny', () => updateDoc(rq(A, 'n2'), { leftIds: ['alice'] }));
  await t('Leaving: Carol, only invited, declines instead', 'deny', () => updateDoc(rq(C, 'n4'), { leftIds: ['carol'] }));
  await t('Leaving: Alice brings Bob back without asking', 'deny', () => updateDoc(rq(A, 'n5'), { leftIds: [] }));
  await t('Leaving: Alice invites Bob again', 'allow', () => updateDoc(rq(A, 'n5'), { leftIds: [], invitedIds: ['bob'] }));
  await t('Leaving: Bob accepts again', 'allow', () => updateDoc(rq(B, 'n5'), { invitedIds: [] }));
  await t('Leaving: Carol\'s yes closes it, without Bob who left', 'allow', () => updateDoc(rq(C, 'n3'), { closeApprovals: ['carol'], status: 'closed' }));
  await t('Leaving: Bob undoes it after it closed', 'allow', () => updateDoc(rq(B, 'n3'), { leftIds: [] }));
  await t('Leaving: Bob leaves a closed one', 'deny', () => updateDoc(rq(B, 'n3'), { leftIds: ['bob'] }));
  await t('A new collection with someone already out', 'deny', () => setDoc(rq(A, 'n6'), { ...gift, paid: {}, leftIds: ['bob'] }));

  await t('Hidden amount: Bob hides his', 'allow', () => updateDoc(rq(B, 'n2'), { hiddenAmountIds: ['bob'] }));
  await t('Hidden amount: Bob hides Carol\'s', 'deny', () => updateDoc(rq(B, 'n2'), { hiddenAmountIds: ['bob', 'carol'] }));
  await t('Hidden amount: Alice (host) shows it again', 'deny', () => updateDoc(rq(A, 'n2'), { hiddenAmountIds: [] }));
  await t('Hidden amount: Alice (host) hides hers', 'allow', () => updateDoc(rq(A, 'n2'), { hiddenAmountIds: ['bob', 'alice'] }));
  await t('Hidden amount: Alice (host) hides Carol\'s', 'deny', () => updateDoc(rq(A, 'n2'), { hiddenAmountIds: ['bob', 'alice', 'carol'] }));
  await t('Hidden amount: Alice (host) shows hers again', 'allow', () => updateDoc(rq(A, 'n2'), { hiddenAmountIds: ['bob'] }));
  await t('Hidden amount: Alice (host) in a split', 'deny', () => updateDoc(rq(A, 'n1'), { hiddenAmountIds: ['alice'] }));
  await t('Hidden amount: Bob shows it again', 'allow', () => updateDoc(rq(B, 'n2'), { hiddenAmountIds: [] }));
  await t('Hidden amount: Bob in a split', 'deny', () => updateDoc(rq(B, 'n1'), { hiddenAmountIds: ['bob'] }));

  await t('Undo of removing it: Bob puts back his own', 'allow', () => updateDoc(rq(B, 'c1'), { hiddenFor: ['alice'] }));
  await t('Undo of removing it: Bob puts back Alice\'s', 'deny', () => updateDoc(rq(B, 'c1'), { hiddenFor: [] }));
}

// Qattah: joining with a code (target, flexible, and a receipt where everyone picks)
{
  const q = (ctx, id) => doc(ctx, `qattahs/${id}`);
  const base = { title: 'Gift', hostId: 'alice', participantIds: ['alice', 'bob'], status: 'open', total: 0, shares: {}, paid: {}, items: [] };
  const target = { ...base, kind: 'target', target: 50000, joinCode: 'Q-AAAA2' };
  const flexible = { ...base, kind: 'flexible', joinCode: 'Q-AAAA3' };
  const items = { ...base, kind: 'itemised', total: 8000, items: [{ id: 'a', name: 'Pizza', unitPrice: 4000, quantity: 2 }], joinCode: 'Q-AAAA4' };
  const split = { ...base, kind: 'equal', total: 2000, shares: { alice: 1000, bob: 1000 }, paid: { alice: 1000 } };
  const both = (ctx, id, data, code, entry = {}) => {
    const b = writeBatch(ctx);
    if (data) b.set(q(ctx, id), data, { merge: true });
    b.set(doc(ctx, `joinCodes/${code}`), { id: code, module: 'qattah', groupId: id, hostId: 'alice', ...entry });
    return b.commit();
  };
  const [H, L] = [db('hala'), db('jlim')]; // Hala is in none of them; the other is restricted
  const join = (ctx, id, people) => updateDoc(q(ctx, id), { participantIds: people });
  await env.withSecurityRulesDisabled(async (ctx) => {
    const f = ctx.firestore();
    await setDoc(doc(f, 'users/hala'), profile('hala'));
    await setDoc(doc(f, 'users/jlim'), { ...profile('jlim'), status: 'limited' });
    await setDoc(doc(f, 'appConfig/features'), { jamiyaPaused: false, lammahPaused: false, qattahPaused: false });
    for (const [id, data] of Object.entries({
      j1: { ...target, paid: { bob: 5000 } }, j2: flexible,
      j3: { ...items, picks: { bob: { a: 2520 } }, shares: { bob: 4000 }, paid: { bob: 4000 } },
      jold: { ...flexible, joinCode: null }, joldclosed: { ...flexible, joinCode: null, status: 'closed' }, jeq: split,
      jbad: { ...split, joinCode: 'Q-AAAA5' }, jfinal: { ...items, shares: { bob: 8000 } },
      jlinked: { ...flexible, linkedLammahId: 'l1' }, jclosed: { ...flexible, status: 'closed' },
      jfull: { ...flexible, participantIds: ['alice', ...Array.from({ length: 49 }, (_, i) => `x${i}`)] },
      jinv: { ...flexible, invitedIds: ['bob'] }, jleft: { ...flexible, leftIds: ['bob'] },
    })) await setDoc(q(f, id), data);
    await setDoc(doc(f, 'joinCodes/QAAAA2'), { id: 'QAAAA2', module: 'qattah', groupId: 'j1', hostId: 'alice' });
  });

  // Creating the code
  await t('Join code: a new target collection', 'allow', () => both(A, 'k1', { ...target, joinCode: 'Q-BBBB2' }, 'QBBBB2'));
  await t('Join code: a new flexible collection', 'allow', () => both(A, 'k2', { ...flexible, joinCode: 'Q-BBBB3' }, 'QBBBB3'));
  await t('Join code: a new pick-your-items receipt', 'allow', () => both(A, 'k3', { ...items, joinCode: 'Q-BBBB4' }, 'QBBBB4'));
  await t('Join code: a new equal split with one', 'deny', () => both(A, 'k4', { ...split, joinCode: 'Q-BBBB5' }, 'QBBBB5'));
  await t('Join code: a new equal split without one', 'allow', () => setDoc(q(A, 'k5'), split));
  await t('Join code: a new custom split with one', 'deny', () => setDoc(q(A, 'k6'), { ...split, kind: 'custom', joinCode: 'Q-BBBB6' }));
  await t('Join code: an entry for an equal split', 'deny', () => both(A, 'jeq', null, 'QBBBB6'));
  await t('Join code: an entry that isn\'t its code', 'deny', () => both(A, 'j2', null, 'QBBBB7'));
  await t('Join code: Bob makes an entry for Alice\'s', 'deny', () => both(B, 'j2', null, 'QAAAA3', { hostId: 'bob' }));
  await t('Join code: Alice makes the entry for hers', 'allow', () => both(A, 'j2', null, 'QAAAA3'));
  await t('Join code: an odd one', 'deny', () => setDoc(q(A, 'k7'), { ...flexible, joinCode: 'hello' }));
  await t('Join code: Bob adds one to an older Qattah', 'deny', () => updateDoc(q(B, 'jold'), { joinCode: 'Q-CCCC2' }));
  await t('Join code: Alice adds one to an older Qattah', 'allow', () => both(A, 'jold', { joinCode: 'Q-CCCC2' }, 'QCCCC2'));
  await t('Join code: Alice changes it', 'deny', () => updateDoc(q(A, 'jold'), { joinCode: 'Q-CCCC3' }));
  await t('Join code: Alice removes it', 'deny', () => updateDoc(q(A, 'jold'), { joinCode: deleteField() }));
  await t('Join code: added to a closed one', 'deny', () => updateDoc(q(A, 'joldclosed'), { joinCode: 'Q-CCCC4' }));
  await t('Join code: added to an equal split', 'deny', () => updateDoc(q(A, 'jeq'), { joinCode: 'Q-CCCC5' }));

  // The preview
  await t('Join preview: Hala looks up the code', 'allow', () => getDoc(doc(H, 'joinCodes/QAAAA2')));
  for (const id of ['j1', 'j2', 'j3']) await t(`Join preview: Hala opens ${id}`, 'allow', () => getDoc(q(H, id)));
  for (const id of ['jeq', 'jbad', 'jfinal', 'jlinked', 'jclosed']) await t(`Join preview: Hala opens ${id}`, 'deny', () => getDoc(q(H, id)));
  await t('Join preview: signed out', 'deny', () => getDoc(q(anon, 'j2')));
  await t('Join preview: Hala lists everyone\'s', 'deny', () => getDocs(collection(H, 'qattahs')));
  await t('Join preview: Hala lists the open ones', 'deny', () => getDocs(query(collection(H, 'qattahs'), where('kind', '==', 'flexible'))));
  await t('Join preview: Hala lists her own', 'allow', () => getDocs(query(collection(H, 'qattahs'), where('participantIds', 'array-contains', 'hala'))));

  await env.withSecurityRulesDisabled(async (ctx) => {
    const f = ctx.firestore();
    await setDoc(q(f, 'reviewJoin'), { ...flexible, invitedIds: ['bob'] });
    await setDoc(q(f, 'clearJoin'), { ...flexible, invitedIds: ['bob'] });
    await setDoc(doc(f, 'groupReviews/reviewJoin'), { groupId: 'reviewJoin' });
  });
  await t('Hala cannot join during review', 'deny', () => join(H, 'reviewJoin', ['alice', 'bob', 'hala']));
  await t('Bob can accept without a review', 'allow', () => updateDoc(q(B, 'clearJoin'), { invitedIds: [] }));
  await t('Bob cannot accept during review', 'deny', () => updateDoc(q(B, 'reviewJoin'), { invitedIds: [] }));
  await t('Bob can decline during review', 'allow', () => updateDoc(q(B, 'reviewJoin'), { invitedIds: [], participantIds: ['alice'] }));
  await env.withSecurityRulesDisabled((ctx) => del(ctx.firestore(), 'groupReviews/reviewJoin'));
  await t('Hala joins after review', 'allow', () => join(H, 'reviewJoin', ['alice', 'hala']));

  // Joining
  await t('Join: Hala adds Erin instead', 'deny', () => join(H, 'j2', ['alice', 'bob', 'erin']));
  await t('Join: Hala brings Erin', 'deny', () => join(H, 'j2', ['alice', 'bob', 'hala', 'erin']));
  await t('Join: Hala takes Bob\'s place', 'deny', () => join(H, 'j2', ['alice', 'hala']));
  await t('Join: Hala adds herself twice', 'deny', () => join(H, 'j2', ['alice', 'bob', 'hala', 'hala']));
  await t('Join: Hala marks herself as paid', 'deny', () => updateDoc(q(H, 'j2'), { participantIds: ['alice', 'bob', 'hala'], 'paid.hala': 1000 }));
  await t('Join: Hala takes Bob\'s items', 'deny', () => updateDoc(q(H, 'j3'), { participantIds: ['alice', 'bob', 'hala'], picks: { hala: { a: 2520 } } }));
  await t('Join: a restricted account', 'deny', () => join(L, 'j2', ['alice', 'bob', 'jlim']));
  for (const id of ['jeq', 'jbad', 'jfinal', 'jlinked', 'jclosed']) await t(`Join: Hala joins ${id}`, 'deny', () => join(H, id, ['alice', 'bob', 'hala']));
  await t('Join: Hala is number 51', 'deny', () => updateDoc(q(H, 'jfull'), { participantIds: arrayUnion('hala') }));
  await env.withSecurityRulesDisabled((ctx) => setDoc(doc(ctx.firestore(), 'appConfig/features'), { qattahPaused: true }));
  await t('Join: while Qattah is paused', 'deny', () => join(H, 'j2', ['alice', 'bob', 'hala']));
  await env.withSecurityRulesDisabled((ctx) => setDoc(doc(ctx.firestore(), 'appConfig/features'), { qattahPaused: false }));
  await t('Join: Hala, a target Bob already gave to', 'allow', () => join(H, 'j1', ['alice', 'bob', 'hala']));
  await t('Join: Hala, a flexible collection', 'allow', () => join(H, 'j2', ['alice', 'bob', 'hala']));
  await t('Join: Hala, a receipt Bob already paid for', 'allow', () => join(H, 'j3', ['alice', 'bob', 'hala']));
  await t('Join: Hala again', 'deny', () => join(H, 'j2', ['alice', 'bob', 'hala', 'hala']));
  await t('Join: Bob, invited, uses the code', 'allow', () => updateDoc(q(B, 'jinv'), { invitedIds: [] }));
  await t('Join: Bob, who had left, uses the code', 'allow', () => updateDoc(q(B, 'jleft'), { leftIds: [] }));

  // Then on the receipt
  const paid = (id, extra = {}) => ({ [`payments.${id}`]: { id, payerId: 'hala', amount: 4000, method: 'cash', status: 'sent', sentAt: Timestamp.now(), hasProof: false }, paymentEdited: id, ...extra });
  await t('Join: Hala changes Bob\'s items', 'deny', () => updateDoc(q(H, 'j3'), paid('w1', { 'picks.hala': { a: 2520 }, 'shares.hala': 4000, 'picks.bob': { a: 1 } })));
  await t('Join: Hala picks what is left and records her payment', 'allow', () => updateDoc(q(H, 'j3'), paid('w2', { 'picks.hala': { a: 2520 }, 'shares.hala': 4000 })));
  await t('Join: Hala tells Alice she joined', 'allow', () => setDoc(doc(H, 'users/alice/notifications/joined1'), { title: 'Hala joined', isRead: false, kind: 'general', module: 'qattah', groupId: 'j2', fromUserId: 'hala', createdAt: serverTimestamp() }));
}

// Lammah: while it's reported, only the admin who took the report changes it (31 Dec, Sarah)
{
  const Z = db('zain'); // a second admin; Dave is the super admin
  const seed = (id, handlerId, extra = {}) => env.withSecurityRulesDisabled(async (ctx) => {
    const f = ctx.firestore();
    await setDoc(doc(f, 'admins/zain'), {});
    await setDoc(doc(f, `lammahs/${id}`), { ...lam, participantIds: ['alice', 'bob'], invitedIds: [], ...extra });
    if (handlerId === undefined) return;
    await setDoc(doc(f, `reports/rep${id}`), { reporterId: 'bob', reporterName: 'Bob', module: 'lammah', groupId: id, reason: 'x', status: 'open', ...(handlerId ? { handlerId } : {}) });
    await setDoc(doc(f, `groupHolds/${id}`), { id, reportId: `rep${id}` });
  });
  const L = (u, id) => doc(u, `lammahs/${id}`);
  await seed('la1');
  await t('Lammah: an admin removes Bob, nothing reported', 'allow', () => updateDoc(L(Z, 'la1'), { participantIds: ['alice'] }));
  await t('Lammah: a normal admin cannot delete it, nothing reported', 'deny', () => del(Z, 'lammahs/la1'));
  await seed('la2', null);
  await seed('la3', 'zain');
  await t('Lammah: Zain, who took it, removes Bob', 'allow', () => updateDoc(L(Z, 'la3'), { participantIds: ['alice'], adminReportId: 'repla3' }));
  await t('Lammah: Alice (host) still edits it while it is reported', 'allow', () => updateDoc(L(A, 'la3'), { title: 'Beach day' }));
  await t('Lammah: Zain, who took it, cancels it', 'allow', () => updateDoc(L(Z, 'la3'), { stage: 'completed', adminReportId: 'repla3' }));
  await t('Lammah: Zain, who took it, cannot delete it as a normal admin', 'deny', () => del(Z, 'lammahs/la3'));
  await seed('la4', 'zain', { adminReportId: 'repla4' });
  await t('Lammah: Zain gives the report back', 'allow', () => updateDoc(doc(Z, 'reports/repla4'), { handlerId: deleteField() }));
}

// Lammah: it closes once only one person is left (the host's app does it)
{
  const seed = (id, extra = {}) => env.withSecurityRulesDisabled((ctx) =>
    setDoc(doc(ctx.firestore(), `lammahs/${id}`), { ...lam, participantIds: ['alice', 'bob'], invitedIds: [], availability: {}, ...extra }));
  await seed('alone1');
  await t('Lammah: Bob leaves and closes it himself', 'deny', () => updateDoc(doc(B, 'lammahs/alone1'), { participantIds: ['alice'], stage: 'completed' }));
  await t('Lammah: Bob leaves, only Alice (host) is left', 'allow', () => updateDoc(doc(B, 'lammahs/alone1'), { participantIds: ['alice'] }));
  await t('Lammah: Alice, the only one left, closes it', 'allow', () => updateDoc(doc(A, 'lammahs/alone1'), { stage: 'completed' }));
  await seed('alone2');
  await t('Lammah: Alice removes Bob, the last member, and it closes', 'allow', () => updateDoc(doc(A, 'lammahs/alone2'), { participantIds: ['alice'], stage: 'completed' }));
  await seed('alone3');
  await t('Lammah: Alice hands it to Bob before leaving', 'allow', () => updateDoc(doc(A, 'lammahs/alone3'), { hostId: 'bob' }));
  await t('Lammah: Alice tells Bob it closed', 'allow', () => setDoc(doc(A, 'users/bob/notifications/alone3'), { title: 'Farm was closed', isRead: false, kind: 'general', module: 'lammah', groupId: 'alone3', referenceId: 'lammahClosed', fromUserId: 'alice', createdAt: Timestamp.now() }));
  await t('Lammah: Alice leaves', 'allow', () => updateDoc(doc(A, 'lammahs/alone3'), { participantIds: ['bob'] }));
  await t('Lammah: Bob, the host and only one left, closes it', 'allow', () => updateDoc(doc(B, 'lammahs/alone3'), { stage: 'completed' }));
  await seed('gone1');
  await t('Lammah: Alice tells Bob she cancelled it', 'allow', () => setDoc(doc(A, 'users/bob/notifications/gone1'), { title: 'Alice cancelled Farm', isRead: false, kind: 'general', module: 'lammah', groupId: 'gone1', referenceId: 'lammahCancelled', fromUserId: 'alice', createdAt: Timestamp.now() }));
  await t('Lammah: Alice deletes it', 'allow', () => deleteDoc(doc(A, 'lammahs/gone1')));
}

// Under review: nobody new gets in, everything else carries on
{
  const R = db('rana');
  const inv2 = { ...inv, participantIds: ['alice', 'rana', 'bob'], invitedIds: ['rana'] };
  const split = { ...qat, participantIds: ['alice', 'bob'], shares: { alice: 15000, bob: 15000 }, paid: { alice: 15000 } };
  const three = { participantIds: ['alice', 'bob', 'erin'], shares: { alice: 10000, bob: 10000, erin: 10000 }, paid: { alice: 10000 } };
  await env.withSecurityRulesDisabled(async (ctx) => {
    const f = ctx.firestore();
    await deleteDoc(doc(f, 'appConfig/features'));
    await setDoc(doc(f, 'users/rana'), { role: 'member', status: 'active' });
    for (const k of ['rv', 'ok']) {
      await setDoc(doc(f, `jamiyas/${k}J`), { ...jam, memberCount: 6, memberIds: ['alice', 'bob', 'rana'], invitedIds: ['rana'] });
      await setDoc(doc(f, `lammahs/${k}L`), { ...lam, participantIds: ['alice', 'bob', 'rana'], invitedIds: ['rana'] });
      await setDoc(doc(f, `qattahs/${k}C`), { ...inv2, joinCode: 'Q-7K2Q9' });
      await setDoc(doc(f, `qattahs/${k}S`), split);
    }
    for (const id of ['rvJ', 'rvL', 'rvC', 'rvS']) await setDoc(doc(f, `groupReviews/${id}`), { id, adminId: 'gina' });
  });
  // The app stops joining and adding under review (GroupReview.ensureOpen); the rules leave the
  // team's joining checks as they were (31 Dec, Sarah). Without a review all of it works.
  for (const [k, want] of [['ok', 'allow']]) {
    const n = (what) => `Review (off): ${what}`;
    await t(n('Carol joins the Jamiya with the code'), want, () => updateDoc(doc(C, `jamiyas/${k}J`), { memberIds: arrayUnion('carol') }));
    await t(n('Bob invites Erin to the Jamiya'), want, () => updateDoc(doc(B, `jamiyas/${k}J`), { memberIds: arrayUnion('erin'), invitedIds: arrayUnion('erin') }));
    await t(n('Alice (host) invites Hala to the Jamiya'), want, () => updateDoc(doc(A, `jamiyas/${k}J`), { memberIds: arrayUnion('hala'), invitedIds: arrayUnion('hala') }));
    await t(n('Rana accepts the Jamiya'), want, () => updateDoc(doc(R, `jamiyas/${k}J`), { invitedIds: arrayRemove('rana') }));
    await t(n('Carol joins the Lammah with the code'), want, () => updateDoc(doc(C, `lammahs/${k}L`), { participantIds: arrayUnion('carol') }));
    await t(n('Alice (host) invites Erin to the Lammah'), want, () => updateDoc(doc(A, `lammahs/${k}L`), { participantIds: arrayUnion('erin'), invitedIds: arrayUnion('erin') }));
    await t(n('Rana accepts the Lammah'), want, () => updateDoc(doc(R, `lammahs/${k}L`), { invitedIds: arrayRemove('rana') }));
    await t(n('Carol joins the collection with the code'), want, () => updateDoc(doc(C, `qattahs/${k}C`), { participantIds: arrayUnion('carol') }));
    await t(n('Rana accepts the collection'), want, () => updateDoc(doc(R, `qattahs/${k}C`), { invitedIds: arrayRemove('rana') }));
    await t(n('Alice (host) adds Erin to a split'), want, () => updateDoc(doc(A, `qattahs/${k}S`), three));
  }
  await t('Review (on): Alice renames the Jamiya', 'allow', () => updateDoc(doc(A, 'jamiyas/rvJ'), { name: 'New name' }));
  await t('Review (on): Rana declines the Jamiya', 'allow', () => updateDoc(doc(R, 'jamiyas/rvJ'), { memberIds: arrayRemove('rana'), invitedIds: arrayRemove('rana') }));
  await t('Review (on): Bob edits the Lammah as before', 'allow', () => updateDoc(doc(B, 'lammahs/rvL'), { 'availability.bob': [] }));
  await t('Review (on): Rana declines the Lammah', 'allow', () => updateDoc(doc(R, 'lammahs/rvL'), { participantIds: arrayRemove('rana'), invitedIds: arrayRemove('rana') }));
  await t('Review (on): Alice takes Rana out of the collection', 'allow', () => updateDoc(doc(A, 'qattahs/rvC'), { participantIds: ['alice', 'bob'], invitedIds: [] }));
}

// Jam'iya and Qattah: the same, while a report is open only the admin who took it (31 Dec, Sarah)
{
  const Z = db('zain'); // a normal admin (added above); Dave is the super admin
  const kinds = {
    jamiya: ['jamiyas', { ...jam, memberIds: ['alice', 'bob'] }, { memberIds: ['alice'] }, { status: 'completed' }],
    qattah: ['qattahs', { ...qat, participantIds: ['alice', 'bob'], shares: {}, paid: {} }, { participantIds: ['alice'] }, { status: 'closed' }],
  };
  for (const [module, [coll, base, remove, close]] of Object.entries(kinds)) {
    const seed = (id, handlerId) => env.withSecurityRulesDisabled(async (ctx) => {
      const f = ctx.firestore();
      await setDoc(doc(f, `${coll}/${id}`), base);
      if (handlerId === undefined) return;
      await setDoc(doc(f, `reports/rep${id}`), { reporterId: 'bob', reporterName: 'Bob', module, groupId: id, reason: 'x', status: 'open', ...(handlerId ? { handlerId } : {}) });
      await setDoc(doc(f, `groupHolds/${id}`), { id, reportId: `rep${id}` });
    });
    const [a, b, c] = ['1', '2', '3'].map(n => `ga${module}${n}`);
    const g = (u, id) => doc(u, `${coll}/${id}`);
    await seed(a);
    await t(`${module}: an admin removes Bob, nothing reported`, 'allow', () => updateDoc(g(Z, a), remove));
    await t(`${module}: an admin closes it, nothing reported`, 'allow', () => updateDoc(g(Z, a), close));
    await t(`${module}: a normal admin cannot delete it, nothing reported`, 'deny', () => del(Z, `${coll}/${a}`));
    await seed(b, null);
    await seed(c, 'zain');
    await t(`${module}: Zain, who took it, removes Bob`, 'allow', () => updateDoc(g(Z, c), { ...remove, adminReportId: `rep${c}` }));
    await t(`${module}: Zain gives the report back`, 'allow', () => updateDoc(doc(Z, `reports/rep${c}`), { handlerId: deleteField() }));
    await t(`${module}: Dave takes it now`, 'allow', () => takeGroupReport(D, c, `rep${c}`, 'dave'));
    await t(`${module}: Dave, who has it now, closes it`, 'allow', () => updateDoc(g(D, c), { ...close, adminReportId: `rep${c}` }));
    await t(`${module}: Dave, who has it now, deletes it`, 'allow', () => del(D, `${coll}/${c}`));
  }
}

// Title boundaries (create and rename); unrelated writes retain old, longer names.
{
  const short = 'A'.repeat(30), long = 'B'.repeat(31);
  for (const [collectionName, seed, field] of [
    ['jamiyas', jam, 'name'], ['lammahs', lam, 'title'], ['qattahs', qat, 'title']
  ]) {
    const ref = (id) => doc(A, collectionName + '/' + id);
    await t(collectionName + ': 30 characters accepted', 'allow', () => setDoc(ref('name30'), { ...seed, [field]: short }));
    await t(collectionName + ': 31 characters rejected', 'deny', () => setDoc(ref('name31'), { ...seed, [field]: long }));
    await t(collectionName + ': rename to 31 characters rejected', 'deny', () => updateDoc(ref('name30'), { [field]: long }));
    await t(collectionName + ': rename to 30 characters accepted', 'allow', () => updateDoc(ref('name30'), { [field]: 'C'.repeat(30) }));
  }
}
// Group ownership: a second admin cannot claim another report about the same group,
// even in a concurrent transaction, or manage/close a group without its own assignment.
{
  const Z = db('zain');
  for (const [module, coll, seed, field, close] of [
    ['jamiya', 'jamiyas', { ...jam, memberIds: ['alice', 'bob'] }, 'name', { status: 'completed' }],
    ['lammah', 'lammahs', { ...lam, participantIds: ['alice', 'bob'], invitedIds: [] }, 'title', { stage: 'completed' }],
    ['qattah', 'qattahs', qat, 'title', { status: 'closed' }]
  ]) {
    const id = 'lock-' + module, r1 = id + '-one', r2 = id + '-two';
    const group = u => doc(u, coll + '/' + id);
    await env.withSecurityRulesDisabled(async ctx => {
      const f = ctx.firestore();
      await setDoc(doc(f, coll + '/' + id), seed);
      for (const r of [r1, r2]) await setDoc(doc(f, 'reports/' + r),
        { id: r, reporterId: 'bob', groupId: id, module, status: 'open', reason: 'x' });
      await setDoc(doc(f, 'groupHolds/' + id), { id, reportId: r1 });
    });
    await t(module + ': cannot edit before taking a report', 'deny', () => updateDoc(group(Z), close));
    await t(module + ': cannot claim without the group lock', 'deny', () => updateDoc(doc(Z, 'reports/' + r1), { handlerId: 'zain' }));
    await t(module + ': first admin claims', 'allow', () => takeGroupReport(Z, id, r1, 'zain'));
    await t(module + ': second admin cannot claim another report', 'deny', () => takeGroupReport(D, id, r2, 'dave'));
    await t(module + ': second admin cannot close group', 'deny', () => updateDoc(group(D), { ...close, adminReportId: r1 }));
    await t(module + ': second admin cannot steal handler', 'deny', () => updateDoc(doc(D, 'reports/' + r1), { handlerId: 'dave' }));
    await t(module + ': second admin cannot delete reported group', 'deny', () => del(D, coll + '/' + id));
    await t(module + ': member/host ordinary rename unaffected', 'allow', () => updateDoc(group(A), { [field]: 'Updated name' }));
    await t(module + ': first admin claims second report too', 'allow', () => takeGroupReport(Z, id, r2, 'zain'));
    await t(module + ': first admin releases one report', 'allow', () => releaseGroupReport(Z, id, r1));
    await t(module + ': lock still belongs to first admin', 'deny', () => takeGroupReport(D, id, r1, 'dave'));
    await t(module + ': assigned admin closes group', 'allow', () => updateDoc(group(Z), { ...close, adminReportId: r2 }));
    await t(module + ': first admin releases last report', 'allow', () => releaseGroupReport(Z, id, r2));
    await t(module + ': second admin can take released report', 'allow', () => takeGroupReport(D, id, r1, 'dave'));
    await t(module + ': super admin records assignment before deletion', 'allow', () => updateDoc(group(D), { adminReportId: r1 }));
    await t(module + ': assigned super admin deletes', 'allow', () => del(D, coll + '/' + id));
  }
}
const failed = results.filter(r => !r.pass);
for (const r of results) console.log(`${r.pass ? 'PASS' : 'FAIL'}  expect ${r.expect.padEnd(5)} got ${r.got.padEnd(5)}  ${r.name}`);
console.log(`\n${results.length - failed.length} of ${results.length} passed`);
await env.cleanup();
process.exit(failed.length ? 1 : 0);
