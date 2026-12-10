# Benah: project status and every change so far

Last updated: **10 December 2026** · Branch **`dev`** at **`6601e21`** (`firebase-fix` merged) · **Latest Firestore rules live on benah-34f97**
Maintained by Fatima Ahmed with Claude Code · Full technical brief: `BENAH_PROJECT.md`

---

## 1. At a glance

| | |
|---|---|
| App | Benah (بينّه): native iOS app (SwiftUI, iOS 26+, iPhone and iPad) for Jam'iya, Lammah and Qattah |
| Team | 5-person university project (Section05, Group05), designed in Figma |
| Repository | github.com/FatemaKhunji/Benah |
| Fatima Ahmed's work | `fatima/my-edits` (local only) → **`firebase-fix`** (on GitHub, a new branch) |
| `main` | **Never touched** |
| `dev` | Contains `firebase-fix` (merged as `6601e21`); changes reach it only through pull requests |
| Firebase project | **benah-34f97** (Auth, Firestore, Analytics; Blaze plan) |
| Apple signing | Free Personal Team `QY2X5N554M`: works on Fatima Ahmed's iPhone; no remote push |
| Business time zone | Asia/Bahrain (UTC+3) for every date, deadline and "today" |
| Money | **Simulated payments only.** No real money ever moves |

### What works today

| Module / feature | State |
|---|---|
| Sign-in: phone + real SMS (reCAPTCHA path), number + password, optional email, Face ID | ✅ Working (real SMS tested on Fatima Ahmed's iPhone) |
| Jam'iya: create, invite, join with code, accept/decline, choose turn, auto start, pay (simulated), mark paid, next round, complete | ✅ Working on real Firebase data |
| Jam'iya: swaps (direct and group) during the rotation | ✅ Working |
| **New:** reminder bell, change turn before start, swap requests before start, device notifications | ✅ Built, tested, and their rules are live in production (10 Dec) |
| Home: activities, Invitations section, In progress | ✅ Working |
| In-app notifications | ✅ Working |
| Notifications on the phone while the app is running (local) | ✅ Working |
| Notifications while the app is closed (remote push) | ⏸ Prepared only. Needs a paid Apple account, see section 6 |
| Lammah, Qattah | ❌ Not finished ("coming soon"); not marked complete |
| Saved groups ("Your Groups") | ⚠️ Shown on Home, but nothing creates them yet |

---

## 2. Changes WITH Firebase (backend, data, security rules)

These change how the app reads and writes Firestore, what the server allows, or what is stored.

### 2.1 Data safety when several members act at once (commit `bfb1877`)
| Problem | Fix |
|---|---|
| Every Jam'iya change overwrote the whole document, so two members acting at once lost one change (tested: 2 of 4 simultaneous payments were lost) | All shared writes go through Firestore **transactions** that save only the fields that changed (per-member map entries, `arrayUnion` / `arrayRemove`) |
| Auto start and automatic notices could run twice when two members opened the Jam'iya together | Claimed inside a transaction: one "has started", one reminder |
| `createdAt` came from the phone's clock | **Server timestamps** on Jam'iyas, notifications, payments and swap requests |

### 2.2 Security rules (`firebase/firestore.rules`)
| Rule | State in production |
|---|---|
| Each turn belongs to at most one member (`uniqueTurns`) (commit `7027b4e`) | ✅ **Deployed** to benah-34f97 on 10 Dec 2026 (backup of the earlier live rules: `~/Desktop/Benah-rules-backup/`) |
| Invitation reminders: host only, invited members only, server time only, **at most one every 30 minutes** per member per Jam'iya | ✅ **Deployed** 10 Dec 2026, 20:40 UTC (from `dev`, see section 5) |
| Notifications: a named sender must be the signed-in person; a reminder must be saved together with a fresh reminder stamp | ✅ **Deployed** 10 Dec 2026, 20:40 UTC (from `dev`, see section 5) |
| Devices (`users/{uid}/devices`): only the owner can read or write | ✅ **Deployed** 10 Dec 2026, 20:40 UTC (from `dev`, see section 5) |
| Swap requests: created `pending` and matching the turns both members hold now; only the two members answer or cancel, only while pending; turns in the request can't be edited | ✅ **Deployed** 10 Dec 2026, 20:40 UTC (from `dev`, see section 5) |

### 2.3 New Firestore data
| Path | What it holds |
|---|---|
| `jamiyas/{id}/inviteReminders/{memberId}` | When the host last reminded that member (`lastSentAt`, server time) |
| `users/{uid}/devices/{deviceId}` | One document per signed-in device (for remote push later); removed on log-out |
| `jamiyas/{id}/swapRequests/{id}` | New fields: `toRound` (the other member's turn when asked) and `invalidated` (closed because the turns changed) |
| `users/{uid}/notifications/{id}` | New kinds `invitationReminder` and `swapCancelled`; new field `fromUserId` (the sender) |

Older app versions skip the new notification kinds safely; no existing data was changed or deleted.

### 2.4 Jam'iya features that use Firebase
- **Reminder bell** (host): a bell beside each invited member who hasn't answered. It disappears after they accept, decline or are removed. "Reminder sent to Huda", or within 30 minutes: "You reminded Huda 10 minutes ago. You can remind again in 20 minutes." The limit is enforced by the server, not just the app.
- **Change turn before the start**: move to a free turn in one transaction (old turn released at the same moment). Allowed until the start day (Bahrain calendar); after that, only swaps.
- **Swap requests before the start (and during the rotation)**:
  - "Request swap" on a turn someone else holds shows both members' turns and payout dates now and after the swap.
  - Accept / Decline for the recipient, Cancel for the sender, pending requests shown in the waiting room.
  - Turns change only on accept, in one transaction, after re-checking both owners and that both turns can still be swapped.
  - No duplicate or opposite requests; a request whose turns changed can't be accepted and is closed.
  - Completed or paid-out turns are never swapped. Payment dates and amounts never change.
  - Both members are notified when it's resolved; the recipient is told if the sender cancels.
- **Invitations / join with code / turns / payments / rounds / swaps**: all verified against the Firebase emulators with several accounts at once (section 4).

### 2.5 Remote push (prepared, NOT deployed)
- `functions/`: Cloud Function that would send a push for each new notification. It re-checks sender and recipient on the server, never sends twice, collapses duplicates and removes dead device tokens. It is **not** listed in `firebase.json` and **not** deployed.
- `docs/remote-push/README.md`: the steps to turn it on.
- No APNs key, server credential or `GoogleService-Info.plist` is in the app or the repository.

---

## 3. Changes WITHOUT Firebase (app only: build, UI, logic, device)

These change the app itself and work the same whatever the backend does.

### 3.1 Setup and build
| Commit | Change |
|---|---|
| `876f31d` | Build fix: removed a target-level iOS 15 deployment override (from upstream `5aa423f`) that broke the build. **The team branch still has this bug** |
| (local only) | Signing set to Fatima Ahmed's Personal Team `QY2X5N554M`. This commit is **not** in the rewritten GitHub history: `dev` signs with team `L4M86HNFY2`. Left unchanged on purpose |
| `4c89925` | Real SMS on a physical iPhone: removed a Debug-only setting that blocked real numbers; reCAPTCHA screen presenter; clear error messages (SMS quota, cancelled check, no connection) |

### 3.2 Bahrain time everywhere (commit `6261514`)
- Every schedule, deadline, "today", display and the date picker uses Asia/Bahrain, so a phone abroad sees the same dates.
- The "payment due tomorrow" phone reminder fires at a fixed moment (18:00 Bahrain the day before).

### 3.3 Manual-test fixes (commit `227f8f9`)
| # | Issue Fatima Ahmed found | Fix |
|---|---|---|
| 1 | Create Jam'iya calendar opened on January 2027 on 10 Dec 2026 | Opens on the current month with **today** picked; past days disabled |
| 2 | Big "Invite from your contacts" card on the Invite screen | iOS contacts prompt shown once when **Create** is pressed; Invite screen keeps its design; declining still lets you create with the join code |
| 3 | Limited ("Select Contacts") access couldn't be extended | "Add more" (iOS picker), Settings link, live refresh; each person listed once |
| 4 | Pending invitation shown under In progress on Home | New **Invitations** section on Home; invitations no longer counted in progress |

### 3.4 Device notifications (local, works with the free Apple account)
- While the app is running: banner, sound and app-icon badge for new invitations, reminders, swap requests and swap answers.
- Tapping a notification opens the right Jam'iya, invitation or swap request.
- **No amounts** in notification text (it can show on a locked screen).
- iOS permission is asked only at a meaningful moment (after creating, joining or accepting a Jam'iya, or asking for a swap), never at first launch.
- Not shown while the app is closed (that needs remote push, section 6).

### 3.5 UI additions (Figma style kept, light and dark mode)
- Bell button on member rows (host only), reminder toasts and cooldown message.
- "Request swap", "Requested" and "Cancel" on the Choose your turn screen; confirmation sheet with turns and payout dates.
- Incoming swap screen now shows "Now" and "After the swap" with payout dates.
- Waiting room: incoming swap banners and your own pending request with Cancel.
- Log out is now asynchronous (removes this device's registration first, at most 3 seconds).

### 3.6 Testing tools (Debug builds only, never in Release)
- Demo mode `-BenahEmulatorDemo`: signs in as "Fatima Demo" on the **local** emulators with sample people (Huda, Sara), an Office Circle with pending invitees, and a Weekend Circle with a pending swap request.
- `-BenahDemoLiveInvite`: Sara sends a live invitation 15 seconds after launch (to test the phone banner).
- Checked: none of these strings are in the Release build.

---

## 4. Tests (all on the iPhone 17 simulator and the local Firebase emulators; never production)

| Suite | Result | Covers |
|---|---|---|
| App unit + multi-account sync tests (`BenahTests`) | **48 / 48** | Dates and time zones, transactions, two members picking the same turn at once, simultaneous payments, auto start, swaps, reminder cooldown and a bypass attempt, turn change, start-day cutoff, swap accept/decline/cancel, simultaneous and opposite swap requests, device privacy |
| Firestore rules tests | **85 / 85** | Who can read and write every collection, unique turns, reminder limit, swap request rules, device privacy |
| Push-function logic | **6 / 6** | Sender/recipient checks, no duplicates, no amounts, dead tokens |
| UI tests (`BenahUITests`, scheme `BenahUITests2`) | **7 / 7** in light and dark (re-run after renaming the demo account to "Fatima Demo": 6 / 7, the limited-contacts test hit a simulator accessibility timeout; re-check pending) | Calendar, contacts (asked / declined / limited), accept an invitation from Home, reminder bell + cooldown, request / cancel / accept a swap, a live phone banner opening the invitation |
| **Total** | **146 / 146** (before the rename) | |

Also checked: Release build for a real iPhone signs with the Personal Team, with no push entitlement; phone sign-in code (AppDelegate) unchanged.

Not tested here: real SMS after these changes and a real two-phone session; please do a quick SMS login on your iPhone.

---

## 5. Production rules deployment (10 Dec 2026): done

Approved by Fatima Ahmed: **rules only**, from `dev`.

| Step | Result |
|---|---|
| Source | `dev` at `6601e21` ("Merge firebase-fix into dev"), deployed from a clean checkout of `dev` |
| Backup of the live rules | `~/Desktop/Benah-rules-backup/firestore.rules.production-before-dev-deploy-2026-12-10.rules` (ruleset `79f5bb7b-…`, released 09:53 UTC). Identical to the unique-turn rules deployed that morning: nobody had changed production in between |
| Comparison live → `dev` | +49 / −6 lines: invitation reminders (30-minute limit), notification sender check, device documents, swap request checks |
| Rules tests | **85 / 85** passed on the emulator; Firebase compiled the file without errors |
| Deploy | `firebase deploy --only firestore:rules --project benah-34f97` → "released rules … Deploy complete!" (20:40 UTC) |
| Verification | Live ruleset `9f306cfe-…` read back: **byte-identical** to `firebase/firestore.rules` on `dev` (SHA-256 `5223e7a6…e1cd`) |
| Not touched | Production data, Cloud Functions, indexes, billing, Apple signing, the uncommitted Xcode project files |
| Roll back | Copy a backup file over `firebase/firestore.rules`, then `firebase deploy --only firestore:rules --project benah-34f97` |

Still open: a two-phone test on real iPhones (reminder, swap request, live banner).

---

## 6. Turning on notifications while the app is closed (remote push)

Needs, in order (each one only with Fatima Ahmed's approval):
1. Apple Developer Program (paid). The free Personal Team can't receive push.
2. Push Notifications capability in Xcode.
3. APNs key uploaded in the Firebase console (never in the repository).
4. Add the FirebaseMessaging package and the prepared code snippet.
5. Deploy the Cloud Function (`functions/`). The project is already on Blaze; functions are billed past the free tier.
6. Test on a real iPhone with the app closed.

Until then: **remote push has never been delivered or verified.**

---

## 7. Known limits

| Area | Limit |
|---|---|
| Payments | Simulated only |
| Notifications | On the phone only while the app runs; in-app list always works |
| Automatic notices / auto start | Run from the first member's app that opens the Jam'iya (no server job) |
| Free Apple team | App on a real iPhone expires after 7 days (re-run from Xcode) |
| Lammah, Qattah | Not finished |
| Saved groups | Nothing creates them yet |

---

## 8. Xcode project note (10 Dec, after `38f7607`)

The BenahUITests target and its `BenahUITests2` scheme were removed in Xcode by mistake. Both were restored from commit `38f7607`, and the UI test target builds again. One extra, uncommitted scheme (`BenahTests.xcscheme`) is still in the folder; it is harmless.

Signing: `dev` on GitHub uses Apple team `L4M86HNFY2`; this Mac's local copy keeps the Personal Team `QY2X5N554M` so the app still runs on Fatima Ahmed's iPhone. Not changed by the deployment.

---

## 9. Commit history on `firebase-fix`

| Commit | Change |
|---|---|
| `876f31d` | Build fix (iOS deployment target) |
| `4c89925` | Real SMS on device |
| `2360487` | Project brief |
| `6261514` | Bahrain time everywhere |
| `bfb1877` | Firestore transactions, server timestamps |
| `7027b4e` | Unique-turn rule (+ rules tests) |
| `5ad6c54` | `BenahTests` target, emulator setup |
| `0e0cf14`, `1d71c98`, `83cb8a1` | Audit write-up, push, rules deployment record |
| `227f8f9` | Manual-test fixes (calendar, contacts, Home invitations) |
| `b013152` | Regression tests for those fixes |
| `dbf3d0f` | `BenahUITests` target + demo mode |
| `287628c` | Write-up of the manual-test fixes |
| **`38f7607`** | Reminder bell, device notifications, turn changes, swap requests (+ rules, tests, prepared remote push) |

---

## 10. Rules followed throughout

- Never pushed or merged into `main`, `dev` or team branches; no force-push.
- Never deleted or modified production records; production rules deployed only with explicit approval.
- Never committed `GoogleService-Info.plist`, keys or credentials.
- No billing changes, no Apple purchase, no Cloud Functions deployed.
- Simulated payments kept; Lammah and Qattah not marked complete.
