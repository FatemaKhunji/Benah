import { initializeTestEnvironment } from '@firebase/rules-unit-testing';
import { doc, setDoc, getDoc, getDocs, collection, query, where, updateDoc, arrayUnion, arrayRemove, deleteField, Timestamp } from 'firebase/firestore';
import { readFileSync } from 'fs';
const rules = readFileSync(new URL("../firestore.rules", import.meta.url), "utf8");
const env = await initializeTestEnvironment({ projectId: 'demo-benah', firestore: { rules, host: '127.0.0.1', port: 8080 } });
const results = [];
async function t(name, expect, fn) {
  let got;
  try { await fn(); got = 'allow'; } catch (e) { got = (e.code === 'permission-denied' || /PERMISSION_DENIED/.test(e.message)) ? 'deny' : 'error: ' + e.message; }
  results.push({ name, expect, got, pass: got === expect });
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
// Active round
await env.withSecurityRulesDisabled(async (ctx) => setDoc(doc(ctx.firestore(), 'jamiyas/j2'), { ...jam, memberIds: ['alice', 'bob', 'carol'], turns: { alice: 1 }, startDate: past }));
await t('Bob starts it on the start date when full', 'allow', () => updateDoc(doc(B, 'jamiyas/j2'), { status: 'active', currentRound: 1, 'turns.bob': 2, 'turns.carol': 3 }));
await t('Bob marks himself as paid', 'allow', () => updateDoc(doc(B, 'jamiyas/j2'), { 'paidThisRound.bob': true }));
await t('Bob marks Alice as paid', 'deny', () => updateDoc(doc(B, 'jamiyas/j2'), { 'paidThisRound.alice': true }));
await t('Bob swaps turns with Carol', 'allow', () => updateDoc(doc(B, 'jamiyas/j2'), { 'turns.bob': 3, 'turns.carol': 2 }));
await t('Dave (not a member) reads Alice\'s active Jamiya', 'deny', () => getDoc(doc(D, 'jamiyas/j2')));
await t('Bob takes Alice\'s turn without swapping', 'deny', () => updateDoc(doc(B, 'jamiyas/j2'), { 'turns.bob': 1 }));
// Profiles, payments, notifications
await t('Bob reads Alice\'s profile (names in groups)', 'allow', () => getDoc(doc(B, 'users/alice')));
await t('Bob lists every user profile', 'deny', () => getDocs(collection(B, 'users')));
await t('Bob reads Alice\'s private people list', 'deny', () => getDocs(collection(B, 'users/alice/people')));
await t('Bob sends Alice a notification', 'allow', () => setDoc(doc(B, 'users/alice/notifications/n1'), { title: 'Joined', isRead: false }));
await t('Bob edits Alice\'s notification', 'deny', () => updateDoc(doc(B, 'users/alice/notifications/n1'), { title: 'Edited' }));
await t('Alice records her payment', 'allow', () => setDoc(doc(A, 'payments/p1'), { payerId: 'alice', amount: 50000, groupId: 'j1' }));
await t('Alice lists her own payments', 'allow', () => getDocs(query(collection(A, 'payments'), where('payerId', '==', 'alice'))));
await t('Carol reads Alice\'s payment record', 'deny', () => getDoc(doc(C, 'payments/p1')));
await t('Carol lists all payments', 'deny', () => getDocs(collection(C, 'payments')));
await t('Alice registers her phone in the index', 'allow', () => setDoc(doc(A, 'phoneIndex/97339123456'), { userId: 'alice' }));
await t('Bob overwrites Alice\'s phone entry', 'deny', () => setDoc(doc(B, 'phoneIndex/97339123456'), { userId: 'bob' }));
await t('Bob looks up one number', 'allow', () => getDoc(doc(B, 'phoneIndex/97339123456')));
await t('Bob lists the phone index', 'deny', () => getDocs(collection(B, 'phoneIndex')));
// Login email lookup (number → email), readable before sign-in
const alicePhone = env.authenticatedContext('alice', { phone_number: '+97339123456' }).firestore();
await t('Alice saves her login email for her own number', 'allow', () => setDoc(doc(alicePhone, 'loginEmails/39123456'), { userId: 'alice', email: 'alice@example.com' }));
await t('Bob saves a login email for Alice\'s number', 'deny', () => setDoc(doc(B, 'loginEmails/39123456'), { userId: 'bob', email: 'bob@example.com' }));
await t('Alice saves a login email for a number that isn\'t hers', 'deny', () => setDoc(doc(alicePhone, 'loginEmails/36000000'), { userId: 'alice', email: 'alice@example.com' }));
await t('Signed-out phone looks up one number to log in', 'allow', () => getDoc(doc(anon, 'loginEmails/39123456')));
await t('Signed-out phone lists every login email', 'deny', () => getDocs(collection(anon, 'loginEmails')));
await t('Alice changes her login email', 'allow', () => setDoc(doc(alicePhone, 'loginEmails/39123456'), { userId: 'alice', email: 'alice@example.com' }));

const failed = results.filter(r => !r.pass);
for (const r of results) console.log(`${r.pass ? 'PASS' : 'FAIL'}  expect ${r.expect.padEnd(5)} got ${r.got.padEnd(5)}  ${r.name}`);
console.log(`\n${results.length - failed.length} of ${results.length} passed`);
await env.cleanup();
process.exit(failed.length ? 1 : 0);
