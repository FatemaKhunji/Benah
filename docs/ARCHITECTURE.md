# Architecture

## Folders (MVVM)

```
Benah/
├── App/                    Start of the app and shared state
│   ├── BenahApp.swift          @main entry point
│   ├── AppEnvironment.swift    Firebase or sample data?
│   └── AppSession.swift        who is signed in + all services (store, auth, analytics, uploads, notifications)
├── Models/                 M: data shapes (Codable structs) saved in Firestore
├── ViewModels/             VM: @Observable classes that load data and handle taps
│   ├── LoadState.swift         loading / loaded / empty / failed
│   └── …ViewModel.swift        one per screen (copy HomeViewModel's shape)
├── Views/                  V: SwiftUI screens
│   ├── DesignSystem/           tokens from Figma: colours, fonts, spacing, icons
│   ├── Components/             shared pieces: buttons, fields, badges, tab bar, empty/error/loading…
│   ├── Shell/                  RootView (routing) + MainTabView (tabs / iPad sidebar)
│   ├── Developer/              Design system gallery, Backend check
│   ├── Lammah/                 plan a gathering (see docs/LAMMAH.md)
│   └── <Feature>/              e.g. Jamiya/, Qattah/ (added by each task)
├── Services/               Talking to Firebase / Cloudinary
│   ├── DataStore.swift         generic read / write / listen (FirestoreService)
│   ├── AuthService.swift       phone sign-in
│   ├── NotificationService.swift   NotificationService.send(…) that everyone calls
│   ├── AnalyticsService.swift  Firebase Analytics events
│   ├── ImageUploadService.swift    Cloudinary photo upload
│   ├── PaymentService.swift    simulated payments: save record, mark group paid, notify
│   └── SampleData/             Figma sample people & groups (used without Firebase)
├── Resources/              Fonts, app icon, launch logo, colours (Assets.xcassets)
└── Info.plist              launch screen + camera permission text
firebase/                   Firestore security rules + indexes
docs/                       These guides
```

**Rule of thumb:** a View never talks to Firebase. It reads its ViewModel; the ViewModel calls
`session.store`, `session.notifications`, `session.imageUploader`, `session.analytics`.

### Writing a new screen (template)

```swift
// ViewModels/JamiyaListViewModel.swift
@Observable @MainActor
final class JamiyaListViewModel {
    private(set) var state: LoadState<[Jamiya]> = .loading
    private let session: AppSession
    init(session: AppSession) { self.session = session }

    func start() async {
        guard let uid = session.userId else { return }
        do {
            for try await items in session.store.listen(Jamiya.self, in: FirestorePath.jamiyas,
                                                        whereArray: "memberIds", contains: uid) {
                state = .from(items)
            }
        } catch { state = .failed(error.localizedDescription) }
    }
}

// Views/Jamiya/JamiyaListView.swift
struct JamiyaListView: View {
    @Environment(AppSession.self) private var session
    @State private var viewModel: JamiyaListViewModel?

    var body: some View {
        Group {
            if let viewModel {
                LoadStateView(viewModel.state, retry: { await viewModel.start() }) { jamiyas in
                    List(jamiyas) { Text($0.name) }
                } empty: {
                    EmptyStateView(icon: .jamiya, module: .jamiya, title: "No Jam'iya yet",
                                   message: "Start a savings circle with people you trust.")
                }
            }
        }
        .trackScreen("JamiyaList")
        .task {
            let model = JamiyaListViewModel(session: session)
            viewModel = model
            await model.start()
        }
    }
}
```

## How data flows

```
 Screen (SwiftUI View)
   │  reads  @Environment(AppSession.self)
   ▼
 AppSession ──── auth:  AuthService   (FirebaseAuthService | SampleAuthService)
   │
   └──────────── store: DataStore     (FirestoreDataStore  | SampleDataStore)
                          │
                          ▼
                 Cloud Firestore (free Spark plan)
```

* Screens never import Firebase. Their view models call `session.store.get / set / list / listen`.
* Photos: `session.imageUploader.upload(image, folder:)` → Cloudinary link, saved in Firestore as a string.
* Notifications: `session.notifications.send(to:kind:module:title:body:)` (one shared API).
* Payments: build a `PaymentRequest` (`.jamiyaRound`, `.qattahShare`, `.lammahCosts`) and present
  `PaymentFlowView(request:)`. It calls `session.payments.pay(…)`, which saves `payments/{id}`,
  marks you as paid on the group and notifies the host.
* That's why the app can run on sample data: only `AppEnvironment` decides which store is used.
* `listen` gives live updates: when another member pays, your screen updates by itself.

## Firestore data model

Money is stored as **fils** (an integer): BHD 10.000 → `10000`. See `Models/Money.swift`.

| Path | Model | Notes |
|---|---|---|
| `users/{uid}` | `AppUser` | name, phone, language, `role` (member/admin), `status` (active/limited) |
| `users/{uid}/people/{id}` | `Person` | "Your people" |
| `users/{uid}/savedGroups/{id}` | `SavedGroup` | e.g. "Ahmed family" |
| `users/{uid}/notifications/{id}` | `AppNotification` | in-app notifications |
| `jamiyas/{id}` | `Jamiya` | `memberIds`, `turns` (uid → turn), `paidThisRound` |
| `jamiyas/{id}/swapRequests/{id}` | `SwapRequest` | direct or group swap |
| `lammahs/{id}` | `Lammah` | candidate dates, availability, votes, venues |
| `qattahs/{id}` | `Qattah` | kind, shares, paid, receipt items |
| `joinRequests/{id}` | `JoinRequest` | joining any group with a code |
| `payments/{id}` | `PaymentRecord` | **simulated** payments (status, method, reference) |
| `reports/{id}` | `Report` | "Report a problem", resolved by an admin |
| `admins/{uid}` | (empty doc) | exists = staff account; added by hand in the console |

"My groups" queries use array membership, e.g. *jamiyas where `memberIds` contains my uid*.

## Security

`firebase/firestore.rules` is the real protection: the server checks it on every request.
Summary: you can edit only your own profile (not your role or status), only group members can
update a group, restricted (limited) accounts can't create groups, and only admins resolve reports
or restrict accounts.

## Design ↔ code

| Figma | Code |
|---|---|
| Variables `Benah · Color` (Light/Dark) | `Color.benah.*` (`DesignSystem/Colors.swift`) |
| `Benah · Spacing & Radius` | `Space.*`, `Radius.*` |
| Text styles (`Title/1`, `Body/M`, …) | `.benahFont(.title1)`, `.benahFont(.bodyM)` |
| Elevation styles | `.elevation(.card / .raised / .sheet)` |
| Components page | `Components/` |
| `Logo / Benah mark` | `BenahLogo` |
| Screen `Home_FatimaAlrafaei_202406461` | `Views/Home/HomeView.swift` + `ViewModels/HomeViewModel.swift` |

Motion follows the *Handoff · interactions & motion* page, and every animation respects
**Reduce Motion** (`@Environment(\.accessibilityReduceMotion)`).
