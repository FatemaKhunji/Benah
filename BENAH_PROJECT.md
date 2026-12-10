# Benah (بينّه): full project brief

Last updated: 2026-12-10 · Maintained by Fatima Ahmed (with Claude Code)

Use this file to brief another assistant. It describes what the app is, how it is built, where things stand and what changed on Fatima's machine.

---

## 1. What the app is

Benah is a **native iOS app (SwiftUI, not Flutter)** for iPhone and iPad. It lets trusted people pool money and time. It is a 5-person university team project (Section05, Group05), designed in Figma.

| Module | What it does | State |
|---|---|---|
| **Jam'iya** | Rotating savings group: everyone pays monthly, one member receives the pot each round | Working end to end on real Firebase data |
| **Lammah** | Plan a gathering (date and place everyone can make) | Not finished ("coming soon") |
| **Qattah** | Split a bill or collect money (equal, custom, target, flexible, scanned receipt) | Not finished ("coming soon") |
| Home, Notifications, Profile, Onboarding, Auth | Shared screens | Working |

Payments (Apple Pay, BenefitPay, card) are **simulated**: a payment record is saved in Firestore, no money moves.

---

## 2. Tech stack

| Part | Choice |
|---|---|
| Language / UI | Swift, SwiftUI, `@Observable` view models (MVVM) |
| Minimum iOS | 26.0, iPhone + iPad (iPad uses a sidebar) |
| Backend | Firebase project **benah-34f97**: Auth (phone + email/password), Firestore, Analytics. Now on the **Blaze** plan |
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
│                   AppEnvironment (starts Firebase), AppSession (signed-in user + services)
├── Models/         Codable structs: User, Jamiya, Lammah, Qattah, Activity, Money, Lookup…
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
```

Rule: a View never calls Firebase. Views read their ViewModel; ViewModels call `session.store`, `session.auth`, `session.notifications`, `session.analytics`, `session.imageUploader`.

### Firestore collections

| Path | Holds |
|---|---|
| `users/{uid}` | Profile (name, phone, optional email) |
| `users/{uid}/people`, `/savedGroups`, `/notifications` | Per-user contacts, saved groups, in-app notifications |
| `phoneIndex/{8 digits}` | Find a user by Bahrain number (for invites) |
| `loginEmails/{8 digits}` | Number → verified email, so number + password keeps working |
| `joinCodes/{code}` | Join code (J-XXXXX) → Jam'iya |
| `jamiyas/{id}` (+ `/swapRequests`) | Jam'iya: members, turns, rounds, status |
| `payments` | Simulated payment records |
| `joinRequests`, `lammahs`, `qattahs`, `reports`, `admins` | Other features |

Rules live in `firebase/firestore.rules` and are pasted into the Firebase console by hand.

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
| **`my-edits`** | **Fatima's local branch**, cut from `feature/remove-sample-data`. Not connected to GitHub; plain `git push` disabled so nothing reaches the team repo by accident |

### Commits on `my-edits`

| Commit | Change |
|---|---|
| `7e9adee` | Build fix: removed a target-level `IPHONEOS_DEPLOYMENT_TARGET = $(RECOMMENDED_…)` (resolved to iOS 15) added by upstream `5aa423f`; it broke the build with "only available in iOS 17.0". Team branch still has this bug |
| `6c51818` | Signing team set to the device-testing team |
| `fce62f4` | Real SMS on device: removed Debug-only `isAppVerificationDisabledForTesting` (it blocked real numbers), reCAPTCHA presenter, new error messages |

---

## 6. Fatima's Mac setup

| Item | Value |
|---|---|
| Mac | Intel Core i7-9750H, macOS 26.7.3 |
| Xcode | 26.6 at `/Applications/Xcode.app` (`xcode-select` still points at Command Line Tools; run `sudo xcode-select -s /Applications/Xcode.app` once to fix) |
| Simulator | iPhone 17, iOS 26.5 |
| Project | `~/Desktop/Benah` |
| Firebase file | `Benah/GoogleService-Info.plist` installed |

Run: open `Benah.xcodeproj` → pick a device → ⌘R.

---

## 7. Known limits

| Area | Limit |
|---|---|
| Payments | Simulated only |
| Push notifications | None (needs paid Apple account); in-app notifications only |
| Automatic Jam'iya notices ("payment due tomorrow", "missed") | Sent only around real due dates, by the first member who opens the Jam'iya |
| Free Apple team | App on a real iPhone expires after 7 days (re-run from Xcode); max 3 apps per device |
| Lammah, Qattah | Not finished |

---

## 8. Planning documents (in Fatima's Claude account)

- **Benah: repair or rebuild review** (9 Dec): verdict "repair, do not rebuild". Keep screens, design system, Jam'iya module; fix sign-in, Firestore rules, how writes are made and how errors are shown.
- **Benah: create the 5 team accounts and the Jam'iya walkthrough** (10 Dec): presentation script. Clear test data, register the five team numbers, create accounts, run "Family Circle" through joining, payments, swaps and payouts, then "Eid Savings" to show host management.

---

## 9. Change log

| Date | Change |
|---|---|
| 2026-12-10 | Mac set up; repo cloned; `my-edits` created; build fix; signing team; Firebase file installed |
| 2026-12-10 | Real SMS phone login configured for physical iPhone (reCAPTCHA path) |
