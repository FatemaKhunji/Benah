# Sprint summary: Fatima Husain

Project: **Benah** (SwiftUI, iOS 26, iPhone + iPad, MVVM, Firebase free plan)
Repository: https://github.com/FatemaKhunji/Benah

---

## 1. Tasks / goals for the week

From the team task sheet ("Implementation Tasks – Pick Your Tasks"):

| ID | Task | Status |
|---|---|---|
| F1 | Xcode project & GitHub repo | Done, merged to `main` |
| F2 | Firebase & Cloudinary setup | Done, merged to `main` |
| F3 | Data model & Firestore structure | Done, merged. Team review pending |
| F4 | Design system & shared components | Done, merged to `main` |
| F5 | App name, icon & launch screen | Done, merged to `main` (icon updated again this sprint, see below) |
| F6 | App shell & navigation | Done, merged to `main` |
| F7 | Shared services (data store, auth, notifications) | Done, merged to `main` |
| P1 | Payment flow (simulated) | Done, pull request open (#6) |
| P2 | Payment variants (receipt bill, Lammah costs) | Done, pull request open (#6) |
| A5 | Profile | Done, merged to `dev` (#8) |
| Extra | New Jam'iya icon, light/dark app icon, Home reset to empty placeholder | Done, merged to `dev` (#8) |
| Extra | Repository organisation: all feature pull requests retargeted to `dev` and conflicts fixed | Done |

---

## 2. Features and screens, and what each does now

**Foundation (F1–F7)**: the base the whole group builds on.
- App shell: 5 floating tabs on iPhone, sidebar on iPad, routing by sign-in state and role.
- Design system from Figma: colours (light and dark), fonts (Plus Jakarta Sans, Inter, Readex Pro), spacing, radius, icons.
- Shared components: buttons, text field, badges, chips, avatar, toggles, toast, tab bar, logo, empty / loading / error states.
- Data models for users, Jam'iya, Lammah, Qattah, notifications, payments, reports. Money is stored as whole fils, shown as "BHD 50.000".
- Services: Firebase data store, sample-data store (runs without Firebase), phone sign-in, in-app notifications, Analytics, Cloudinary photo upload.
- Firestore security rules, launch screen, app icon, docs for setup.

**Payments (P1, P2)**, from the Figma section "07 · Shared payments":
- Payment review: summary card, breakdown, "Pay with" list (Apple Pay, BenefitPay, Visa •••• 4821).
- Confirm pop-up per method. Apple Pay and BenefitPay approve themselves after a moment (simulated).
- Processing screen, then **Paid** receipt (reference, date, method) or **Payment didn't go through** with Try again / Use another method.
- Three variants: Jam'iya monthly round, receipt bill share, Lammah costs.
- No real money moves. The payment is still saved in Firestore, the group is marked as paid, the host is notified, and Analytics logs it.
- "Payments demo" screen (Profile → Developer, test builds only) to try all three.

**Profile (A5)**, from Figma Profile / EditProfile / LanguageNotifications / SignOut:
- Header with initials avatar, name, phone, Hosting and Participating counts.
- Grouped sections like iPhone Settings: Account (Personal details, Your people), Settings (Preferences, Privacy & security), Developer (test builds only), Sign out with confirmation.
- Personal details: edit first name, surname, email (with validation). The phone number is locked.
- Preferences: language, appearance (System / Light / Dark, applies at once), 5 notification switches, accessibility info.
- Your people and Privacy & security open "coming soon" screens.

**Icons**
- New Jam'iya icon (people in a circle) used everywhere, drawn to match the other icons, module colour unchanged.
- App icon now has a light and a dark version. The Tinted style is made by iOS from the light icon.

---

## 3. Screenshots

(Add your own screenshots here from the simulator.)
Suggested: Profile, Personal details, Preferences, Payment review, Confirm pop-up, Processing, Paid receipt, Payment failed, tab bar with the new Jam'iya icon, app icon in light and dark.

---

## 4. Files created or changed

**Foundation** (82 files, about 5,900 lines). Main ones:
- Models: `Money.swift`, `UserModels.swift`, `Module.swift`, `JamiyaModels.swift`, `LammahModels.swift`, `QattahModels.swift`, `ActivityModels.swift`
- Services: `DataStore.swift`, `FirestoreDataStore.swift`, `SampleDataStore.swift`, `AuthService.swift`, `NotificationService.swift`, `AnalyticsService.swift`, `ImageUploadService.swift`, `SampleData/SampleData.swift`
- View models: `LoadState.swift`, `BackendCheckViewModel.swift`
- Views: `Views/DesignSystem/` (6 files), `Views/Components/` (12 files), `Views/Shell/RootView.swift`, `Views/Shell/MainTabView.swift`, `Views/Developer/`
- App: `BenahApp.swift`, `AppEnvironment.swift`, `AppSession.swift`
- Other: `firebase/firestore.rules`, `Info.plist`, fonts, asset catalog, `docs/` guides

**Payments (P1, P2)**
- Models: `Models/PaymentRequest.swift` (new), `Models/ActivityModels.swift` (PaymentRecord gets `reference`, `paidTo`)
- Service: `Services/PaymentService.swift` (new), `App/AppSession.swift` (adds `session.payments`)
- View model: `ViewModels/PaymentViewModel.swift` (new)
- Views: `Views/Payments/PaymentFlowView.swift`, `PaymentDialogView.swift`, `PaymentStatusViews.swift`, `PaymentDemoView.swift` (all new)

**Profile and icons (#8)**
- Models: `Models/AppAppearance.swift` (new), `Models/UserModels.swift` (notification topics)
- View model: `ViewModels/ProfileViewModel.swift` (new; Profile, Personal details and Preferences)
- Views: `Views/Profile/ProfileView.swift`, `PersonalDetailsView.swift`, `PreferencesView.swift` (new), `Views/DesignSystem/ModuleIconShapes.swift` (Jam'iya icon), `Views/Shell/MainTabView.swift`
- App: `App/BenahApp.swift` (applies the appearance setting)
- Assets: `AppIcon-light.png`, `AppIcon-dark.png`

---

## 5. Commits (GitHub links)

Base: https://github.com/FatemaKhunji/Benah/commit/

**Foundation**
- [`1d446f0`](https://github.com/FatemaKhunji/Benah/commit/1d446f0) Add app foundation: design system, components, models, Firebase
- [`f58228f`](https://github.com/FatemaKhunji/Benah/commit/f58228f) Fix text field argument order
- [`ecba95e`](https://github.com/FatemaKhunji/Benah/commit/ecba95e) Fix toast crash (environment order)
- [`8cf3fa0`](https://github.com/FatemaKhunji/Benah/commit/8cf3fa0) Finish foundation tasks F1–F7
- Pull requests: [#1](https://github.com/FatemaKhunji/Benah/pull/1) and [#2](https://github.com/FatemaKhunji/Benah/pull/2), both merged

**Payments**
- [`90eefda`](https://github.com/FatemaKhunji/Benah/commit/90eefda) Add simulated payment flow and variants (P1, P2)
- Pull request: [#6](https://github.com/FatemaKhunji/Benah/pull/6) (open, into `dev`)

**Profile, icons, Home reset**
- [`9a383cb`](https://github.com/FatemaKhunji/Benah/commit/9a383cb) New Jam'iya icon, empty Home placeholder, Profile screens (A5)
- [`0d745bb`](https://github.com/FatemaKhunji/Benah/commit/0d745bb) Profile: remove Verified badge, shorter texts
- [`e760257`](https://github.com/FatemaKhunji/Benah/commit/e760257) Profile: stats as two columns with a divider
- [`eb6a827`](https://github.com/FatemaKhunji/Benah/commit/eb6a827) Home: remove notification bell
- [`bf839c2`](https://github.com/FatemaKhunji/Benah/commit/bf839c2) App icon: light, dark and tinted versions
- [`3e89f9a`](https://github.com/FatemaKhunji/Benah/commit/3e89f9a) App icon: drop custom tinted version
- Pull request: [#8](https://github.com/FatemaKhunji/Benah/pull/8), merged into `dev`

**Repository organisation (conflict fixes so the group's pull requests merge into `dev`)**
- [`70add77`](https://github.com/FatemaKhunji/Benah/commit/70add77) Onboarding (#4)
- [`56f43b8`](https://github.com/FatemaKhunji/Benah/commit/56f43b8) Lammah (#3)
- [`7fa478d`](https://github.com/FatemaKhunji/Benah/commit/7fa478d) Jam'iya + Lammah duplicate names (#5)
- [`a72f7ba`](https://github.com/FatemaKhunji/Benah/commit/a72f7ba) Home (#7)
- [`00965d1`](https://github.com/FatemaKhunji/Benah/commit/00965d1) Payments (#6)

---

## 6. How my work connects to the rest of the group's app

- **Everyone builds on the foundation.** Every teammate's screens use my design system, components, models and services. Jam'iya, Lammah, Qattah, Home and Onboarding all use `Color.benah`, `BenahButton`, `StatusBadge`, `session.store`, and so on.
- **App shell.** `MainTabView` is where each feature plugs into its tab: Jam'iya (`JamiyaHomeView`), Lammah (`LammahTab`), Home (`HomeView`) and Profile (`ProfileView`). I merged these together when I fixed the conflicts.
- **Payments are shared.** Jam'iya, Qattah and Lammah call `PaymentRequest.jamiyaRound / .qattahShare / .lammahCosts` and show `PaymentFlowView`. This replaces three separate pay screens. The payment writes to the same Firestore group documents their screens read, so their screens update live.
- **Notifications.** A payment sends an in-app notification through `NotificationService`, which the Home and Notifications screens (H1, H2) display.
- **Profile** reads and saves the same `AppUser` that sign-in and registration (A2–A4) create. Appearance, language and notification choices are saved on that profile.
- **Branch workflow.** All feature branches now target `dev` and contain the latest `dev`, so they merge without conflicts. After testing, `dev` goes into `main`.

---

## Honest notes (check before submitting)

- The code was written and syntax-checked with an AI assistant (Claude Code), and the commits are marked "Claude" as author with the session link. I directed the work, built and tested on my Mac, and merged the pull requests.
- The task list in section 1 follows the team sheet. Check the IDs and wording against the sheet before you submit.
- Payments (P1, P2) is not merged into `dev` yet. Update that line after you merge #6.
