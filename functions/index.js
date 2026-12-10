// index.js: Benah's remote push (PREPARED, NOT DEPLOYED).
//
// When a notification document is created in users/{uid}/notifications, this sends it to
// that person's devices through Firebase Cloud Messaging (FCM → APNs), even if the app is
// closed. Deploying it needs: Fatima Ahmed's approval, the Blaze plan (Cloud Functions are billed
// past the free tier), an Apple Developer Program account and an APNs key uploaded in the
// Firebase console (never in this repository). See docs/remote-push/README.md.
//
// Safety:
//  • The sender and recipient are checked again here (push-logic.rejectReason).
//  • `pushedAt` is claimed in a transaction first: a retried function never sends twice.
//  • apns-collapse-id = the notification id: a duplicate delivery replaces the first.
//  • Lock-screen text never contains amounts.
//  • Dead tokens are removed from users/{uid}/devices.

const { onDocumentCreated } = require('firebase-functions/v2/firestore');
const admin = require('firebase-admin');
const { rejectReason, buildMessage, deadTokens } = require('./push-logic');

admin.initializeApp();
const db = admin.firestore();

exports.pushNotification = onDocumentCreated(
  { document: 'users/{uid}/notifications/{noteId}', region: 'europe-west1', retry: true },
  async (event) => {
    const { uid, noteId } = event.params;
    const ref = event.data.ref;

    // Claim it once (a retry or duplicate event finds pushedAt set and stops).
    const note = await db.runTransaction(async (tx) => {
      const snap = await tx.get(ref);
      if (!snap.exists || snap.get('pushedAt')) return null;
      tx.update(ref, { pushedAt: admin.firestore.FieldValue.serverTimestamp() });
      return snap.data();
    });
    if (!note) return;

    const jamiyaSnap = note.groupId ? await db.doc(`jamiyas/${note.groupId}`).get() : null;
    const reason = rejectReason(note, uid, jamiyaSnap && jamiyaSnap.exists ? jamiyaSnap.data() : null);
    if (reason) { console.log(`skip ${noteId}: ${reason}`); return; }

    const devices = await db.collection(`users/${uid}/devices`).where('pushToken', '!=', null).get();
    const tokens = devices.docs.map((d) => d.get('pushToken')).filter(Boolean);
    if (tokens.length === 0) return;

    const unread = (await db.collection(`users/${uid}/notifications`).where('isRead', '==', false).count().get()).data().count;
    const result = await admin.messaging().sendEachForMulticast(buildMessage(noteId, note, tokens, unread));

    const dead = new Set(deadTokens(tokens, result.responses));
    await Promise.all(devices.docs.filter((d) => dead.has(d.get('pushToken'))).map((d) => d.ref.delete()));
  },
);
