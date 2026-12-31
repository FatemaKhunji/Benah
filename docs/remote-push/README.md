# Remote push notifications: prepared, not active

**Status (10 Dec 2026):** Benah shows *local* device notifications while the app is running
(`Benah/Services/DeviceNotifications.swift`). It does **not** yet receive remote push while
the app is closed. That needs the steps below, which cost money or need an account Fatima Ahmed
does not have yet. Nothing here has been deployed.

| | Local (active) | Remote push (prepared) |
|---|---|---|
| App open / recently used | ✅ banner, sound, badge | ✅ |
| App closed or suspended | ❌ (shows in the in-app list next launch) | ✅ |
| Needs | nothing extra | Apple Developer Program, APNs key, Cloud Functions (Blaze plan) |

## What is already in place
- `users/{uid}/devices/{deviceId}`: one document per signed-in device, removed on sign-out;
  rules allow only the owner. `pushToken` is `null` until step 3.
- `functions/index.js`: the `pushNotification` function (Firestore trigger on
  `users/{uid}/notifications/{id}`). It re-checks sender and recipient on the server,
  claims `pushedAt` in a transaction (no duplicates), uses the notification id as
  `apns-collapse-id`, never puts amounts on the lock screen and deletes dead tokens.
  Logic tests: `cd functions && npm test`.
- `functions` is **not** listed in `firebase.json`, so `firebase deploy` cannot deploy it
  by accident.

## Steps to turn it on (each needs Fatima Ahmed's approval)
1. **Apple Developer Program** (paid). The free Personal Team cannot use the Push Notifications capability.
2. In Xcode: Signing & Capabilities → **+ Push Notifications** (adds `aps-environment`), and
   Background Modes → *Remote notifications* (already on for phone sign-in).
3. Create an **APNs Auth Key (.p8)** at developer.apple.com and upload it in the Firebase
   console → Project settings → Cloud Messaging. **Never commit the .p8 or put it in the app.**
4. Add the `FirebaseMessaging` package product to the Benah target, then in `AppDelegate`
   (see `AppDelegate+Messaging.swift.txt` in this folder): set `Messaging.messaging().delegate`,
   and on `didReceiveRegistrationToken` set `DeviceRegistry.pushToken = token` and call
   `DeviceRegistry.register`. Keep forwarding the APNs token to `Auth.auth().setAPNSToken`
   for phone sign-in.
5. Upgrade the project to **Blaze** (Cloud Functions need it; billed past the free tier),
   add `"functions": { "source": "functions" }` to `firebase.json`, then
   `cd functions && npm install && firebase deploy --only functions --project benah-34f97`.
6. Test on a real iPhone with the app closed, then turn off the local notifier for kinds the
   server now pushes (otherwise an open app shows both: give the local banner the same
   identifier or skip it when `pushToken != nil`).
