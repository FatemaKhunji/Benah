# Benah · بينّه

An iPhone and iPad app for trusted people who share money and time.

| Module | What it does |
|---|---|
| **Jam'iya** | A rotating savings group: everyone pays in each round, and one member receives the pot |
| **Lammah** | Plans a gathering: members share their free days, vote on a date and a place, and split the costs |
| **Qattah** | Splits a bill or collects money: equal, custom, target, flexible, or by items on a scanned receipt |
| **Admin** | Separate staff tabs: overview, reports, accounts, groups, feature pauses and announcements |

Benah is written in Swift and SwiftUI (MVVM), with Firebase as the backend.
Payments are **simulated**: they are recorded in the app, but no real money moves.

## GitHub link

<https://github.com/FatemaKhunji/Benah>

## Group members

Section05, Group05

| Name | Student ID |
|---|---|
| Fatema Khunji | 202407497 |
| Fatima Ahmed | 202407451 |
| Fatima Alrafaei | 202406461 |
| Ghufran Shehab | 202406259 |
| Sarah Aljannusani | 202405883 |

## Libraries, packages and external code

### Packages (Swift Package Manager)

| Package | Version | Used for |
|---|---|---|
| [Firebase iOS SDK](https://github.com/firebase/firebase-ios-sdk) | 12.19.3 | **FirebaseAuth** (phone, password and email login), **FirebaseFirestore** (database), **FirebaseAnalytics** (usage events) |

Xcode downloads it automatically, along with the Google packages it depends on.

### External services

| Service | Used for |
|---|---|
| [Firebase](https://firebase.google.com) | Accounts, database and analytics |
| [Cloudinary](https://cloudinary.com) | Photo uploads, called through its web API (no package) |

### Fonts

[Plus Jakarta Sans](https://fonts.google.com/specimen/Plus+Jakarta+Sans), [Inter](https://fonts.google.com/specimen/Inter) and [Readex Pro](https://fonts.google.com/specimen/Readex+Pro), all under the SIL Open Font License. The licences are in `Benah/Resources/Fonts`.

### Apple frameworks

| Framework | Used for |
|---|---|
| SwiftUI, UIKit, Observation | Screens and app state |
| Swift Charts | Charts |
| Vision, VisionKit, Core Image, PDFKit | Reading receipts, on the device |
| AVFoundation, PhotosUI | Camera and photo picker |
| WidgetKit, ActivityKit, App Intents | "Up next" widget and Live Activities |
| EventKit | Adding events to the Calendar app |
| Contacts, ContactsUI, MessageUI | Inviting people |
| LocalAuthentication, Security, CryptoKit | Face ID, Keychain and the app PIN |
| UserNotifications | Notifications on the device |
| Network | Detecting when the phone is offline |

### Development tools

Used only to test the Firestore security rules, and not part of the app: `firebase-tools`, `firebase` and `@firebase/rules-unit-testing` (Node.js).

## Setting up the project

### Requirements

- A Mac with **Xcode 26 or newer** and an iOS 26 simulator
- An internet connection

### Run the app

1. Clone the repository and open the project:

   ```bash
   git clone -b dev https://github.com/FatemaKhunji/Benah.git
   cd Benah
   open Benah.xcodeproj
   ```

2. Wait for Xcode to finish downloading the Firebase packages. The first time takes a few minutes.
3. Choose the **Benah** scheme and an iPhone or iPad simulator, then press **⌘R**.
4. Log in with one of the [test accounts](#test-accounts).

### Backend

**No backend setup is needed.** `Benah/GoogleService-Info.plist` is included and connects the app to the team's Firebase project (`benah-34f97`), where login and the database are already set up.

<details>
<summary><b>Optional: turn on photo uploads (Cloudinary)</b></summary>

The Cloudinary settings are not in the repository. Everything else works without them.

1. In Cloudinary, create an upload preset with **Signing mode: Unsigned**.
2. Copy `docs/Cloudinary.example.plist` to `Benah/Cloudinary.plist`.
3. Fill in your cloud name and preset name.

</details>

<details>
<summary><b>Optional: run on a real iPhone</b></summary>

1. Copy the signing template:

   ```bash
   cp Config/Local.xcconfig.template Config/Local.xcconfig
   ```

2. In `Config/Local.xcconfig`, set `DEVELOPMENT_TEAM` to your Apple Team ID and `BENAH_BUNDLE_ID` to a bundle ID nobody else uses. Don't change the Signing & Capabilities tab.
3. Connect the iPhone, select it in Xcode and press **⌘R**.

</details>

<details>
<summary><b>Optional: use your own Firebase project</b></summary>

1. Create a project in the [Firebase console](https://console.firebase.google.com) and add an iOS app with the bundle ID `com.benah.app`.
2. Replace `Benah/GoogleService-Info.plist` with the file you download. In `Benah/Info.plist`, replace the URL scheme that starts with `app-1-` with your own encoded app ID (Project settings → your iOS app).
3. In **Authentication → Sign-in method**, turn on **Phone** and **Email/Password**. To log in without real SMS, add a number and code under **Phone numbers for testing**.
4. Create a **Firestore** database in production mode.
5. Publish the security rules:

   ```bash
   npx firebase-tools login
   npx firebase-tools deploy --only firestore:rules --project YOUR_PROJECT_ID
   ```

6. Create the admin account by following [docs/ADMIN_SETUP.md](docs/ADMIN_SETUP.md). Admins can't sign up in the app.

</details>

## Simulators used for testing

- iPhone 14 Pro Max
- iPhone 15 Pro Max
- iPhone 17
- iPhone 17e
- iPhone 17 Pro
- iPhone 17 Pro Max
- iPhone 18 Pro
- iPhone 18 Pro Max

To try Face ID in a simulator, choose **Features → Face ID → Enrolled**. Simulators have no camera, so pick a saved photo to scan a receipt.

## Test accounts

### Admin accounts

On the Log in screen, tap **Log in with email instead**, then enter the email and password. The admin tabs open in place of the member tabs.

| Name | Email | Password |
|---|---|---|
| Sarah Aljannusani (super admin) | `Adminbenah@gmail.com` | `@061000531` |
| Fatima Ahmed | `benah.admin.fatimaahmed@gmail.com` | `Fatimaadmin11` |
| Ghufran Shehab | `benah.admin.ghufranshehab@gmail.com` | `GsAdmin123456` |
| Fatema Husain | `benah.admin.fatemahusain@gmail.com` | `Fatema@12345` |
| Fatima Alrafaei | `benah.admin.fatimaalrafaei@gmail.com` | `1Dhtusm@` |

The super admin can also see every admin's actions and deactivate other admins.

### Member accounts

On the Log in screen, enter the mobile number and password.

| Name | Mobile number | Password |
|---|---|---|
| Abbas Ahmed | `34429910` | `a12345678` |
| Noor Ahmed | `33449576` | `N1234567` |
| Fatima Ahmed | `33272311` | `Fa123456` |
| Fatema Khunji | `36936998` | `fk123456` |
| Fatima Alrafaei | `38797842` | `fr123456` |
| Ghufran Shehab | `34672438` | `Gs123456` |
| Sarah Aljannusani | `33383378` | `s1234567` |

## More documentation

- [Architecture](docs/ARCHITECTURE.md): folders, data model and security
- [Admin setup](docs/ADMIN_SETUP.md): creating staff accounts and what admins can do
- [Firestore rules tests](firebase/tests/README.md): running the security rules tests
