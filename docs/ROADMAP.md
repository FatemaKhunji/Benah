# Roadmap

Tasks and owners live in the team sheet *Implementation Tasks – Pick Your Tasks*.
This page tracks what the **Foundation** tasks delivered, so the team knows what to build on.

| ID | Task | Status | Where |
|---|---|---|---|
| F1 | Xcode project & GitHub repo | Done | iOS 26+, iPhone + iPad, MVVM folders, `.gitignore`, README. Branch protection: GitHub settings |
| F2 | Firebase & Cloudinary setup | Done* | Auth, Firestore, Analytics via SPM; `Services/ImageUploadService.swift`. *Each dev adds their own GoogleService-Info.plist / Cloudinary.plist |
| F3 | Data model & Firestore structure | Done, team to review | `Models/`, `docs/ARCHITECTURE.md` |
| F4 | Design system & shared components | Done | `Views/DesignSystem/`, `Views/Components/` (incl. empty / loading / error) |
| F5 | App name, icon & launch screen | Done | Assets: AppIcon, LaunchLogo, LaunchBackground; `Info.plist` |
| F6 | App shell & navigation | Done | `Views/Shell/`: tabs (iPhone), NavigationSplitView (iPad), routing by login + role |
| F7 | Shared services | Done | `DataStore` (FirestoreService), `AuthService`, `NotificationService` |
| A5 | Profile | Done | `Views/Profile/`: profile (grouped sections), Personal details, Preferences (language, appearance, notifications) |
| H5 | Your lists (saved lists of people) | Done (owner: Sarah) | `Views/Groups/`, `ViewModels/YourGroupsViewModel.swift`; Home "Your Lists", Profile → Your lists, list buttons in the Jam'iya and Qattah people picker |
| X1 | Admin tabs & Overview | In progress (owner: Sarah) | `Views/Admin/`: Overview (numbers, last 5 weeks, newest reports), Profile; staff log in with email, accounts made in the Firebase console (`docs/ADMIN_SETUP.md`) |
| X3 | Admin Accounts & Groups | In progress (owner: Sarah) | `Views/Admin/AdminAccountsView`, `AdminPersonView`, `AdminGroupsView`, `AdminGroupDetailView`, `Services/AdminService.swift`: restrict / lift (timed), deactivate / reactivate (member sees `AccountDeactivatedView` only), remove a member, close, delete; action log in `adminLog` |
| X2 | Admin Reports | In progress (owner: Sarah) | `Views/Admin/AdminReportsView`, `AdminReportDetailView`: open / resolved, no action / warning / restrict, reporter and member told |
| X4 | Admin Profile & Preferences | In progress (owner: Sarah) | `AdminProfileView`, Preferences without member alerts |
| X5+ | Admin Manage | In progress (owner: Sarah) | `AdminManageView`: pause a feature (`appConfig/features`), announcements, action log; members see `PausedBanner` / `AnnouncementBanner` |
| X5 | Firestore security rules | Draft (owner: Sarah) | `firebase/firestore.rules` (admins may list users and reports, restrict, manage groups, write the action log) |

## For the feature owners

* Put screens in `Views/<Feature>/`, view models in `ViewModels/`.
* Replace the placeholder for your tab in `Views/Shell/MainTabView.swift` → `screen(for:)`.
* Need a new field on a model? Make it **optional** (`var coverURL: String?`) so documents saved before it still load, and tell the team (F3 is shared).
* Use `EmptyStateView`, `ErrorStateView`, `SkeletonList` / `LoadStateView` for your states.
* Work on a branch, open a pull request into `dev`, get it reviewed, then merge.
