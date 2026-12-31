# Benah (بينّه): full project brief

Last updated: 2026-12-10 (latest rules deployed from `dev`) · Maintained by Fatima Ahmed (with Claude Code)

Use this file to brief another assistant. It describes what the app is, how it is built, where things stand and what changed on Fatima Ahmed's machine.

---

## 1. What the app is

Benah is a **native iOS app (SwiftUI, not Flutter)** for iPhone and iPad. It lets trusted people pool money and time. It is a 5-person university team project (Section05, Group05), designed in Figma.

| Module | What it does | State |
|---|---|---|
| **Jam'iya** | Rotating savings group: everyone pays monthly, one member receives the pot each round | Working end to end on real Firebase data |
| **Lammah** | Plan a gathering (date and place everyone can make) | Not finished ("coming soon") |
| **Qattah** | Split a bill or collect money (equal, custom, target, flexible, scanned receipt) | Not finished ("coming soon") |
| Home, Notifications, Profile, Onboarding, Auth | Shared screens | Working |

Payments (Apple Pay, BenefitPay, card) are **recorded**: a payment record is saved in Firestore, no money moves.

---

## 2. Tech stack

| Part | Choice |
|---|---|
| Language / UI | Swift, SwiftUI, `@Observable` view models (MVVM) |
| Minimum iOS | 26.0, iPhone + iPad (iPad uses a sidebar) |
| Backend | Firebase project **benah-34f97**: Auth (phone + email/password), Firestore, Analytics. Now on the **Blaze** plan (real SMS tested on a physical iPhone) |
| Time | All Jam'iya dates in **Bahrain time** (`Asia/Bahrain`, UTC+3) via `Models/BenahTime.swift`; Firestore stores absolute Timestamps |
| Tests | `BenahTests` (XCTest, 35 tests) + `BenahUITests` (XCUITest, 4 tests) + Firestore rules tests (Node, 61 tests), all on the local Firebase emulators |
| Packages | Firebase iOS SDK via Swift Package Manager |
| Photos | Cloudinary (free, unsigned preset), optional `Benah/Cloudinary.plist` |
| Receipt scanning | Apple Vision, on device |
| Notifications | In-app only (stored in `users/{uid}/notifications`), no push |
| Fonts | Plus Jakarta Sans, Inter, Readex Pro (OFL) |
| Bundle ID | `com.benah.app` |

Secrets kept out of git (`.gitignore`): `Benah/GoogleService-Info.plist`, `Benah/Cloudinary.plist`. Without `GoogleService-Info.plist` the app stops at launch on purpose (no demo/sample mode any more).

---

## 3. Folder structure (MVVM)

```
Benah/
├── App/            BenahApp (@main), AppDelegate (Firebase phone-auth forwarding),
│                   AppEnvironment (starts Firebase), AppSession (signed-in user + services),
│                   EmulatorSupport (Debug only: tests run on local emulators)
├── Models/         Codable structs: User, Jamiya, Lammah, Qattah, Activity, Money, Lookup…
│                   BenahTime (Bahrain clock), JamiyaSchedule (rounds, due dates, notices)
├── ViewModels/     One @Observable class per screen (Home, LogIn, PhoneEntry, VerificationCode,
│                   Name, Profile, Notifications, AuthFlow, LoadState)
├── Views/
│   ├── DesignSystem/   Colours, typography, spacing, icons (from Figma)
│   ├── Components/     Buttons, fields, cards, chips, badges, tab bar, toasts, empty/error/loading
│   ├── Shell/          RootView (routing by login) + MainTabView (tabs / iPad sidebar)
│   ├── Auth/           Welcome, phone entry, SMS code, name, password, log in, Face ID
│   ├── Onboarding/     Splash, onboarding pages
│   ├── Home/           Home + Notifications
│   ├── Jamiya/         Create flow, waiting room, choose turn, invite, join with code,
│   │                   active / completed views, swaps, terms
│   └── Profile/        Profile, personal details, preferences
├── Services/       AuthService, DataStore + FirestoreDataStore, JamiyaService, JamiyaReminders,
│                   NotificationService, AnalyticsService, BiometricService,
│                   ImageUploadService (Cloudinary), PhoneContacts
└── Resources/      Fonts, Assets (app icon, launch logo, colours)
firebase/           firestore.rules, firestore.indexes.json
docs/               GETTING_STARTED.md, ARCHITECTURE.md, ROADMAP.md
BenahTests/         BenahScheduleTests (dates/time zones), FirebaseSyncTests (multi-user, emulators)
```

Rule: a View never calls Firebase.

Writes that several members can make at once (`JamiyaService`) go through `DataStore.update`: a Firestore **transaction** that saves only the fields that changed (map entries like `paidThisRound.<uid>`, `arrayUnion`/`arrayRemove` for member lists), so simultaneous changes never overwrite each other. New documents use `DataStore.create`, which sets `createdAt` to the **server** time. Views read their ViewModel; ViewModels call `session.store`, `session.auth`, `session.notifications`, `session.analytics`, `session.imageUploader`.

### Firestore collections

| Path | Holds |
|---|---|
| `users/{uid}` | Profile (name, phone, optional email) |
| `users/{uid}/people`, `/savedGroups`, `/notifications` | Per-user contacts, saved groups, in-app notifications |
| `phoneIndex/{8 digits}` | Find a user by Bahrain number (for invites) |
| `loginEmails/{8 digits}` | Number → verified email, so number + password keeps working |
| `joinCodes/{code}` | Join code (J-XXXXX) → Jam'iya |
| `jamiyas/{id}` (+ `/swapRequests`) | Jam'iya: members, turns, rounds, status |
| `payments` | Payment records |
| `joinRequests`, `lammahs`, `qattahs`, `reports`, `admins` | Other features |

Rules live in `firebase/firestore.rules`; publish them with `firebase deploy --only firestore:rules --project benah-34f97` after the rules tests pass. No composite indexes are needed (every query is a single-field `array-contains`), so `firestore.indexes.json` is empty on purpose.

---

## 4. Sign-in design

1. **Phone + SMS code** (Bahrain only, `+973` + 8 digits). Firebase sends the code and returns a verification ID; the user types the code.
2. **Password backup**: each account also gets a hidden login address `973XXXXXXXX@phone.benah.app` linked to the same Firebase user, so "number + password" works.
3. **Optional email**: confirmed by a link; afterwards "email + password" also works.
4. **Face ID** unlock (optional).

### Real SMS on a physical iPhone (set up 2026-12-10)

Before Firebase sends an SMS it checks the request comes from the real app:

- **Silent push (APNs)**: needs the paid Apple Developer Program, a Push Notifications capability and an APNs key uploaded to Firebase. **Not available**: the personal Apple team used for device testing (`QY2X5N554M`) is a free Personal Team.
- **reCAPTCHA fallback**: Firebase opens a short web check in the app, then sends the SMS. **This is what Benah uses.** It needs the "encoded app ID" URL scheme `app-1-226606497398-ios-5f230dac1b97ac0a626957` in `Info.plist` (already present).

Code in place: `AppDelegate` forwards the APNs token, silent pushes and reCAPTCHA return links to Firebase Auth; `AuthService.sendCode` presents reCAPTCHA from the top-most screen (`TopScreenPresenter`); clear errors for SMS quota, closed check, failed app check, no connection.

---

## 5. Git and branches

Upstream: `github.com/FatemaKhunji/Benah` (owner Fatima Khunji). Feature branches → PR into `dev` → `main`.

| Branch | Content |
|---|---|
| `main` | Foundation only (F1–F7) |
| `dev` | Foundation + Jam'iya (5 Dec) |
| `feature/remove-sample-data` | **Newest team work** (10 Dec): real Firebase data only, join with code, same-day start |
| `feature/firebase-real-data`, `feature/phone-login`, `feature/payments`, `feature/qattah`, `Lammah`, `feature/onboarding`, `feature/home-notifications` | Other in-progress features |
| **`my-edits`** | **Fatima Ahmed's local branch**, cut from `feature/remove-sample-data`. Not connected to GitHub; plain `git push` disabled so nothing reaches the team repo by accident |
| **`firebase-fix`** | Cut from `my-edits`; Firebase audit fixes + tests. **On GitHub** (pushed 2026-12-10 by `fatimax-11`, a new branch; `main`, `dev` and all team branches untouched): https://github.com/FatemaKhunji/Benah/tree/firebase-fix |

### Commits on `my-edits` and `firebase-fix`

| Commit | Change |
|---|---|
| `876f31d` | Build fix: removed a target-level `IPHONEOS_DEPLOYMENT_TARGET = $(RECOMMENDED_…)` (resolved to iOS 15) added by upstream `5aa423f`; it broke the build with "only available in iOS 17.0". Team branch still has this bug |
| `4c89925` | Real SMS on device: removed Debug-only `isAppVerificationDisabledForTesting` (it blocked real numbers), reCAPTCHA presenter, new error messages |
| `2360487` | Added this brief |
| `6261514` | (`firebase-fix`) Bahrain time for every schedule, deadline, display and the date picker |
| `bfb1877` | (`firebase-fix`) Firestore transactions writing only changed fields; server timestamps; one auto start / notice; friendly "turn just taken" |
| `7027b4e` | (`firebase-fix`) Rules: unique turns (+4 rules tests) |
| `5ad6c54` | (`firebase-fix`) `BenahTests` target (24 tests), emulator config, shared scheme, Xcode 26.6 settings |
| `0e0cf14` | (`firebase-fix`) Audit write-up; first push, remote matched local |
| `1d71c98` | (`firebase-fix`) Final status after the push |
| `83cb8a1` | (`firebase-fix`) Rules deployment recorded |
| `227f8f9` | (`firebase-fix`) Fix calendar start date, contacts permission and Home invitations (manual-test issues 1–4) |
| `b013152` | (`firebase-fix`) Regression tests for the four issues (unit + emulator) |
| `dbf3d0f` | (`firebase-fix`) `BenahUITests` target + Debug-only emulator demo mode |
| `287628c` | (`firebase-fix`) This write-up (section 7) |
| `38f7607` | (`firebase-fix`) Jam'iya: reminder bell, device notifications, turn changes, swap requests |

---

## 6. Firebase audit (2026-12-10, branch `firebase-fix`)

### Connection status per feature

| Feature | Firebase | Verified by |
|---|---|---|
| Phone sign-in (real SMS) | Firebase Auth, reCAPTCHA fallback | Fatima Ahmed on a physical iPhone |
| Email/password + sign out / back in | Firebase Auth | `testCreatedJamiyaPersistsAfterSignOutAndBackIn` |
| User profiles | `users/{uid}` | sync tests (create, read after re-login) |
| Create / edit / delete Jam'iya | `jamiyas`, `joinCodes` | sync tests |
| Invitations (invite, accept, decline, remind) | `jamiyas` + notifications | `testInvitationAcceptDeclineAndNotifications` |
| Join with code | `joinCodes` → `jamiyas` | `testJoinWithCodeFromAnotherAccount` |
| Turn selection (incl. same turn at once) | `jamiyas.turns` + rules | `testTwoMembersPickTheSameTurnAtOnceOnlyOneGetsIt` |
| Auto start on start date | `jamiyas` transaction | `testAutoStartRunsOnceWhenTwoMembersOpenItTogether` |
| Payments (recorded) | `payments` + `paidThisRound` | `testEveryoneCanPayAtTheSameMomentAndNoPaymentIsLost` |
| Mark paid, remind, next round, complete | `jamiyas` + notifications | `testHostMarksPaidRemindsAndRunsAllRoundsToCompletion` |
| Direct and group swaps | `swapRequests` + `turns` | `testDirectAndGroupSwaps` |
| Live sync between members | snapshot listeners | `testChangesShowUpLiveForOtherMembers` |
| Privacy (non-members) | security rules | `testNonMembersCannotReadOrChangeAnActiveJamiya` + rules tests |
| In-app notifications | `users/{uid}/notifications` (server time) | several sync tests |
| Saved groups ("Your Groups") | `users/{uid}/savedGroups` (read only) | Read path only: **no screen creates saved groups yet**, so Home shows the empty state |
| Lammah, Qattah | — | Not finished (unchanged) |

### Fixes

| Problem found | Fix |
|---|---|
| Every Jam'iya change overwrote the whole document: two members acting at once lost one change (tests: 2 of 4 simultaneous payments lost) | `DataStore.update` transactions writing only changed fields |
| Two members could hold the same turn (rules allowed it) | Rule `uniqueTurns()` + transaction check; friendly "That turn was just taken" |
| Auto start and automatic notices could run twice when two members open the Jam'iya together | Claimed inside a transaction (one "has started" / one reminder) |
| All dates used the phone's time zone: deadlines and "today" moved for a phone abroad | `BenahTime` (Asia/Bahrain) for every calculation, display and the date picker |
| Local "due tomorrow" reminder used phone wall-clock time | Scheduled at an absolute moment (18:00 Bahrain the day before) |
| `createdAt` came from the phone's clock | Server timestamps on new notifications, payments, swap requests and Jam'iyas |
| No automated tests for the app | `BenahTests` target + shared scheme; emulators configured in `firebase.json` |

### Running the tests

```bash
# once: Java 21 (in ~/.local/jdk) and the test tools
cd firebase/tests && npm install --legacy-peer-deps && cd ../..
export JAVA_HOME=~/.local/jdk/Contents/Home PATH=$JAVA_HOME/bin:$PATH
# security rules (85 tests)
(cd firebase/tests && npm test)
# app tests on the emulators (48 unit/sync tests)
firebase/tests/node_modules/.bin/firebase emulators:exec --only auth,firestore --project demo-benah \
  "xcodebuild test -project Benah.xcodeproj -scheme Benah -destination 'platform=iOS Simulator,name=iPhone 17'"
# UI tests (7): scheme BenahUITests2; reset first for a fresh demo account
xcrun simctl keychain booted reset; xcrun simctl uninstall booted com.benah.app
firebase/tests/node_modules/.bin/firebase emulators:exec --only auth,firestore --project demo-benah \
  "xcodebuild test -project Benah.xcodeproj -scheme BenahUITests2 -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:BenahUITests/JamiyaImprovementsUITests"
# ManualFixesUITests: same, in its own emulator session, after a clean install also run
#   xcrun simctl privacy booted grant contacts com.benah.app   (its first test expects full access)
# prepared Cloud Function logic (6 tests, nothing deployed)
(cd functions && npm test)
```

UI tests use demo mode (Debug only): launch argument `-BenahEmulatorDemo` signs the app in as
"Fatima Demo" on the **local** emulators with one hosted Jam'iya and one pending invitation from
"Huda Ali" (linked to the simulator's sample contact Anna Haro; "Sara" to Kate Bell). For a fresh
demo account (new invitation) run `xcrun simctl keychain booted reset` first. Light/dark:
`xcrun simctl ui booted appearance dark`. Not in Release builds (checked: the strings are absent).

### Status

- Branch `firebase-fix` is on GitHub: https://github.com/FatemaKhunji/Benah/tree/firebase-fix (open a pull request into `dev` to merge it: https://github.com/FatemaKhunji/Benah/pull/new/firebase-fix).
- **Firestore rules deployed to production (benah-34f97) on 2026-12-10** with `firebase deploy --only firestore:rules --project benah-34f97` (only the rules; no data, indexes, Auth, billing or other services touched). Before deploying: the live rules were backed up (outside the repo, `~/Desktop/Benah-rules-backup/firestore.rules.production-2026-12-10.rules`), found identical to the team's latest (`feature/remove-sample-data`), so the only change was the unique-turn rule; the 61 rules tests passed, Firebase validated the file, and the 2 live Jam'iyas had no duplicate turns. After deploying, the live rules were read back and match `firebase/firestore.rules` on this branch.
- **Latest rules deployed from `dev` to production (benah-34f97) on 2026-12-10, 20:40 UTC** (`dev` at `6601e21`, "Merge firebase-fix into dev"). Rules only, with `firebase deploy --only firestore:rules --project benah-34f97` run from a clean checkout of `dev`; no data, Cloud Functions, indexes, billing or Apple signing touched. Steps:
  1. Backup of the live rules before deploying: `~/Desktop/Benah-rules-backup/firestore.rules.production-before-dev-deploy-2026-12-10.rules` (ruleset `79f5bb7b-…`, released 09:53 UTC). It was exactly the unique-turn version deployed earlier that day, so nobody had changed production in between.
  2. Compared with `dev`: +49 / −6 lines, all from section 8 (invitation reminders with the 30-minute limit, notification sender check, device documents, swap request checks).
  3. All **85/85** rules tests passed on the emulator; Firebase compiled the file without errors.
  4. After deploying, the live ruleset (`9f306cfe-…`) was read back: **byte-identical** to `firebase/firestore.rules` on `dev` (SHA-256 `5223e7a6…e1cd`).
- To roll back: copy a backup file over `firebase/firestore.rules` and run `firebase deploy --only firestore:rules --project benah-34f97`.
- Still to do: a two-phone test (join, pay at the same moment, swap).

In Xcode, ⌘U runs the same tests; the Firebase sync tests are skipped unless the emulators are running. Tests never touch the real project.

---

## 7. Manual-test fixes (2026-12-10, branch `firebase-fix`)

Four issues found by Fatima Ahmed testing the app by hand, with their root causes:

| # | Issue | Root cause | Fix |
|---|---|---|---|
| 1 | Create Jam'iya calendar opened on January 2027 on Dec 10, 2026 | The default start date was "today + 1 month" | `Jamiya.defaultStartDate()` = today 00:00 Bahrain. Calendar opens on the current month with today picked; earlier days disabled; the schedule line follows the picked day (month-end rules unchanged) |
| 2 | Big "Invite from your contacts" card at the top of Invite members | The picker showed a full card while permission was not asked | Native prompt shown once when Create Jam'iya is pressed (`PhoneContacts.requestAccessIfNeeded`); never again once answered. The Invite screen keeps its design in every state; declined → one quiet line ("Contacts are off… Settings") and creating with the join code still works |
| 3 | Limited ("Select Contacts") access couldn't be extended | Limited was treated as "all", with no way to add more and no refresh | `Access.limited` state; "Add more" opens iOS's `contactAccessPicker`, "Settings" to manage or allow all, `ContactAccessButton` while searching; reloads on `CNContactStoreDidChange` and when coming back from Settings. Each person listed once (`PhoneContacts.rows` / `displayRows`); `invite` ignores repeats |
| 4 | A pending invitation showed under In progress on Home | Home only filtered out completed Jam'iyas, unlike the Jam'iya tab | One grouping for both screens (`Jamiya.listGroup`). Home has an Invitations section (badge, "Huda Ali invited you · …"), rows open accept/decline; invitations aren't counted in progress; accepted → moves by its Firebase status; declined → gone from both (live listeners) |

Test results (2026-12-10, iPhone 17 simulator, iOS 26):
- `BenahTests` **35/35** (13 calendar, 12 Firebase sync incl. 1 new, 10 new regression). Red check: with the old start date and the old Home filter put back, the 4 targeted tests failed (37 assertions); with the fixes, they pass.
- `BenahUITests` **4/4** on the emulators: calendar + invite step (light and dark), contacts not asked → prompt on Create → declined → still created (light and dark), limited access through iOS's own screens + "Add more" refresh (dark), accept an invitation from Home (light). Screenshots checked by eye.
- Rules **61/61** (rules unchanged, not redeployed). Release build OK.
- Not done: tests on a physical iPhone; the decline-from-Home path was checked by the emulator test, not tapped in the UI.

## 8. Reminders, device notifications, turn changes and swaps (2026-12-10, branch `firebase-fix`)

**Invitation reminders.** The host sees a small bell beside each invited member who hasn't answered (`MemberRow.onRemind`). It disappears once they accept, decline or are removed, because they leave `invitedIds`. Tapping it shows "Reminder sent to Huda". `JamiyaService.remindInvitation` writes two documents in one batch: the stamp `jamiyas/{id}/inviteReminders/{memberId}` (`lastSentAt` = **server time**, `sentBy`) and an `invitationReminder` notification. The rules allow a new stamp only from the host, only for an invited member, only stamped `request.time`, and only 30 minutes after the last one. The notification is allowed only together with a fresh stamp (`getAfter`), so a modified app can't skip the limit either. Too soon → "You reminded Huda 10 minutes ago. You can remind again in 20 minutes." Swipe-to-remind still works and goes through the same path.

**Device notifications.** This is `Services/DeviceNotifications.swift`.
- **Local** (works now, free Apple account). While the app runs, `LocalNotifier` listens to the account's notifications and shows a banner with sound and the badge for new invitations, reminders, swap requests and swap answers.
  - No flood on first launch; each one is shown once (the notification id is the request id).
  - The text never contains amounts.
  - Tapping it opens the Jam'iya, invitation or swap request (`NotificationRouter` → Jam'iya tab). The in-app list does the same.
  - iOS permission is asked only after creating, joining or accepting a Jam'iya, or asking for a swap; never at launch.
- **Remote push** (prepared, **not active**). `users/{uid}/devices/{deviceId}` holds one document per signed-in device, readable only by its owner. It is removed on sign-out (`AppSession.signOut()` is now async). `functions/` has the push function: it re-checks sender and recipient on the server, never sends twice, collapses duplicates and removes dead tokens. It is not in `firebase.json` and not deployed. Steps and costs are in `docs/remote-push/README.md`. No APNs key or server credential is in the app or the repo.

**Changing turns before the start.** In Choose your turn, a member with a turn can pick a free one. One transaction takes the new turn and releases the old one; the unique-turn rule still applies. Direct changes stop on the start day (Bahrain calendar, `Jamiya.allowsDirectTurnChange`) or once the Jam'iya isn't waiting; after that the screen says to ask for a swap.

**Swap requests (the existing system, extended).**
- On a turn someone else holds, **Request swap** opens a sheet. It shows both members' turns and payout dates now and after the swap, and says payment days and amounts don't change. The recipient's request screen shows the same.
- Direct requests now record `toRound`. Before sending, the app re-reads the requests: one pending request per sender, and no request back to someone who already asked you. The rules require the request to be `pending` and to match the turns both members hold now. Afterwards only the two members can answer or cancel, only while it's pending, and the turns in it can't be edited.
- Accepting re-checks both owners and that both turns can still be swapped, inside the transaction. A stale request is closed (`invalidated`), and other requests that no longer match are closed after a swap.
- Declining or cancelling leaves both turns unchanged. Cancelling tells the recipient (`swapCancelled`); accepting tells both members.
- The waiting room shows incoming requests (accept or decline) and your own pending request with Cancel. During the rotation, swaps work as before; completed or paid-out turns can never be swapped.

**Tests (2026-12-10, iPhone 17 simulator, local emulators):**
- Unit/sync **48/48**: the 35 before plus 13 new. The new sync tests cover:
  - the server-enforced reminder cooldown and a bypass attempt, host-only reminders, invited members only;
  - atomic turn change and two members moving to the same free turn at once;
  - the start-day cutoff;
  - swap decline, cancel and accept with notifications;
  - simultaneous and opposite swap requests, with stale requests invalidated;
  - device register and unregister and its privacy.
- Rules **85/85** (24 new). Push logic **6/6**.
- UI **7/7** (the 4 earlier plus 3 new: bell, toast and cooldown; Request swap → confirm → cancel → accept an incoming swap; a live invitation shows a device banner and tapping it opens the invitation), in light and dark.
- Production rules for these features were **deployed on 2026-12-10** from `dev` (see section 6, Status). Reminders and the new swap checks now work against benah-34f97.

---

## 9. Fatima Ahmed's Mac setup

| Item | Value |
|---|---|
| Mac | Intel Core i7-9750H, macOS 26.7.3 |
| Xcode | 26.6 at `/Applications/Xcode.app` (`xcode-select` still points at Command Line Tools; run `sudo xcode-select -s /Applications/Xcode.app` once to fix) |
| Simulator | iPhone 17, iOS 26.5 |
| Project | `~/Desktop/Benah` |
| Firebase file | `Benah/GoogleService-Info.plist` installed |

Run: open `Benah.xcodeproj` → pick a device → ⌘R.

---

## 10. Known limits

| Area | Limit |
|---|---|
| Payments | Recorded only, no money moves |
| Push notifications | Local device notifications only while the app is running; nothing while it is closed. Remote push is prepared but needs a paid Apple account, an APNs key and Cloud Functions (Blaze). See `docs/remote-push/README.md` |
| Automatic Jam'iya notices ("payment due tomorrow", "missed") | Sent only around real due dates, by the first member who opens the Jam'iya |
| Free Apple team | App on a real iPhone expires after 7 days (re-run from Xcode); max 3 apps per device |
| Lammah, Qattah | Not finished |
| Saved groups | Displayed on Home but nothing creates them yet |
| Automatic notices / auto start | Still run from the first member's app that opens the Jam'iya (no server); a member's wrong phone clock can make them early or late |

---

## 11. Planning documents (in Fatima Ahmed's Claude account)

- **Benah: repair or rebuild review** (9 Dec): verdict "repair, do not rebuild". Keep screens, design system, Jam'iya module; fix sign-in, Firestore rules, how writes are made and how errors are shown.
- **Benah: create the 5 team accounts and the Jam'iya walkthrough** (10 Dec): presentation script. Clear test data, register the five team numbers, create accounts, run "Family Circle" through joining, payments, swaps and payouts, then "Eid Savings" to show host management.

---

## 12. Change log

| Date | Change |
|---|---|
| 2026-12-10 | Mac set up; repo cloned; `my-edits` created; build fix; signing team; Firebase file installed |
| 2026-12-10 | Real SMS phone login configured for physical iPhone (reCAPTCHA path) |
| 2026-12-10 | Real SMS tested by Fatima Ahmed on her iPhone |
| 2026-12-10 | Firebase + calendar audit on `firebase-fix`: sync fixes, Bahrain time, unique-turn rule, 24 app tests + 61 rules tests all passing on the emulators |
| 2026-12-10 | `firebase-fix` pushed to GitHub (new branch only) |
| 2026-12-10 | Unique-turn Firestore rules deployed to production benah-34f97 (rules only; backed up and verified) |
| 2026-12-10 | Manual-test fixes: calendar opens on today, contacts prompt on Create + limited access, Invitations section on Home; 100 automated tests passing |
| 2026-12-10 | Reminder bell with 30-minute server limit, local device notifications (remote push prepared, not deployed), turn changes before the start, swap requests with payout dates; 146 automated tests passing |
| 2026-12-10 | Latest Firestore rules deployed from `dev` to benah-34f97 (rules only; backed up, 85/85 tests, live rules verified identical) |
