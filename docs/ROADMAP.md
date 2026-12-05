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
| L1–L8 | Lammah | Done | `Views/Lammah/`, `Services/SampleData/SampleData+Lammah.swift`, see [LAMMAH.md](LAMMAH.md) |
| A5 | Profile | Done | `Views/Profile/`: profile (grouped sections), Personal details, Preferences (language, appearance, notifications) |
| P1 | Payment flow (simulated) | Done | `Views/Payments/`, `ViewModels/PaymentViewModel.swift`, `Services/PaymentService.swift`. Try it: Profile → Developer → Payments demo (Debug builds) |
| P2 | Payment variants | Done | `PaymentRequest.jamiyaRound` / `.qattahShare` (receipt bill) / `.lammahCosts` in `Models/PaymentRequest.swift` |
| X5 | Firestore security rules | Draft (owner: Sarah) | `firebase/firestore.rules` |

## For the feature owners

* Put screens in `Views/<Feature>/`, view models in `ViewModels/`.
* Replace the placeholder for your tab in `Views/Shell/MainTabView.swift` → `screen(for:)`.
* Need a new field on a model? Make it **optional** (`var coverURL: String?`) so documents saved before it still load, and tell the team (F3 is shared).
* Use `EmptyStateView`, `ErrorStateView`, `SkeletonList` / `LoadStateView` for your states.
* Need a "Pay" button? Build a `PaymentRequest` and show `PaymentFlowView` (see the top of `Views/Payments/PaymentFlowView.swift`).
* Work on a branch, open a pull request into `dev`, get it reviewed, then merge.
