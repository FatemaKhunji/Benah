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

## GitHub repository

- **Repository:** [FatemaKhunji/Benah](https://github.com/FatemaKhunji/Benah)
- **Application submission branch:** [`dev`](https://github.com/FatemaKhunji/Benah/tree/dev)
- If repository access is restricted, authorised assessors must be invited. Keep credentials in a separate, private assessment submission.

## Group members

Mobile Programming — Section 05, Group 05

| Name | Student ID |
|---|---|
| Fatema Abdulla Husain | 202407497 |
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

## Project setup

These instructions use the `dev` branch, which contains the coursework version of the application.

### Requirements

- A Mac with **Xcode 26 or newer** and an iOS 26 simulator
- An internet connection

### Run the app

1. Clone the repository and open the project:

   ```bash
   cd ~/Documents
   git clone -b dev https://github.com/FatemaKhunji/Benah.git
   cd Benah
   open Benah.xcodeproj
   ```

2. Wait for Xcode to finish resolving and downloading the Swift packages. The first time takes a few minutes. If necessary, select **File → Packages → Resolve Package Versions**.
3. Choose the **Benah** scheme and an iPhone or iPad simulator, then press **⌘R**.
4. Log in using the assessment credentials supplied separately by the project team (see [Test accounts and login](#test-accounts-and-login)).

### Backend

**No additional Firebase setup is needed to connect to the existing coursework backend.** `Benah/GoogleService-Info.plist` is included and connects the app to the team's Firebase project (`benah-34f97`). An internet connection and an authorised test account are needed to test backend-dependent features. Do not commit private service credentials or access tokens.

<details>
<summary><b>Optional: turn on photo uploads (Cloudinary)</b></summary>

The Cloudinary settings are not in the repository. Photo uploads require these settings; other features can be tested without Cloudinary.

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

2. Edit the local file, replacing the example values with your own Apple Team ID and a unique bundle ID:

   ```xcconfig
   DEVELOPMENT_TEAM = YOUR_TEAM_ID
   BENAH_BUNDLE_ID = com.benah.app.yourname
   BENAH_LOCAL_SIGNING = YES
   ```

   `Config/Local.xcconfig` is ignored by Git. Keep shared signing settings unchanged; do not put your personal signing settings in the Xcode project file.
3. Connect your iPhone or iPad, choose it as the run destination in Xcode and press **⌘R**. Physical-device signing may require additional configuration for your Apple account and Firebase app registration.

</details>

<details>
<summary><b>Optional: use your own Firebase project</b></summary>

1. Create a project in the [Firebase console](https://console.firebase.google.com) and add an iOS app with the bundle ID `com.benah.app`.
2. Replace `Benah/GoogleService-Info.plist` with the file you download. In `Benah/Info.plist`, replace the URL scheme that starts with `app-1-` with your own encoded app ID (Project settings → your iOS app).
3. In **Authentication → Sign-in method**, turn on **Phone** and **Email/Password**. To log in without real SMS, add a number and code under **Phone numbers for testing**.
4. Create a **Firestore** database in production mode.
5. Deploy the repository's security rules and indexes to your own Firebase project (not the team's production project):

   ```bash
   npx firebase-tools login
   npx firebase-tools deploy --only firestore:rules,firestore:indexes --project YOUR_PROJECT_ID
   ```

6. Create the admin account by following [docs/ADMIN_SETUP.md](https://github.com/FatemaKhunji/Benah/blob/dev/docs/ADMIN_SETUP.md). Admins can't sign up in the app.

</details>

## Simulators used for testing

The project team reported testing on the following iPhone simulators:

- iPhone 14 Pro Max
- iPhone 15 Pro Max
- iPhone 17e
- iPhone 17
- iPhone 18 Pro
- iPhone 18 Pro Max

To try Face ID in a simulator, choose **Features → Face ID → Enrolled**. Simulators have no camera, so pick a saved photo to scan a receipt.

## Test accounts and login

The following assessment accounts cover member, admin and super-admin workflows. The project team should provide login identifiers and passwords to the authorised lecturer/assessor separately through a private assessment submission. They are not stored in this README.

### Member accounts

On the **Log in** screen, enter the supplied mobile number and password.

| Test account | Role |
|---|---|
| Abbas Ahmed | Member |
| Noor Ahmed | Member |
| Fatima Ahmed | Member |
| Fatema Khunji | Member |
| Fatima Alrafaei | Member |
| Ghufran | Member |
| Sarah | Member |

### Administrator accounts

On the **Log in** screen, tap **Log in with email instead**, then enter the supplied administrator email and password. The administration interface opens instead of the member interface.

| Test account | Role |
|---|---|
| Sarah Aljannusani | Super admin |
| Fatima Ahmed | Admin |
| Ghufran Shehab | Admin |
| Fatema Husain | Admin |
| Fatima Alrafaei | Admin |

The super admin can also view administrator actions and deactivate other administrators. For account creation in a separate Firebase test project, follow [Administrator setup](https://github.com/FatemaKhunji/Benah/blob/dev/docs/ADMIN_SETUP.md).

### Suggested assessment checks

- **Member:** sign in, create or join a group, review the Jam'iya, Lammah and Qattah flows, and verify simulated payment records.
- **Lammah:** submit availability, vote and review the results as a host.
- **Qattah:** test different split types and use a saved receipt image or manual entry.
- **Admin:** review reports, account management, group management and announcements using designated test data.
- **Super admin:** review staff-management controls within the test environment.

### Automated tests

- In Xcode, select the Benah scheme and use **Product → Test** (⌘U) to run the configured unit and UI tests.
- Firestore security rules tests run separately on the Firebase emulator:

  ```bash
  cd firebase/tests
  npm install
  npm test
  ```

  See [Firestore rules tests](https://github.com/FatemaKhunji/Benah/blob/dev/firebase/tests/README.md) for the emulator requirements and instructions.

## More documentation

- [Architecture](https://github.com/FatemaKhunji/Benah/blob/dev/docs/ARCHITECTURE.md): folders, data model and security
- [Admin setup](https://github.com/FatemaKhunji/Benah/blob/dev/docs/ADMIN_SETUP.md): creating staff accounts and what admins can do
- [Firestore rules tests](https://github.com/FatemaKhunji/Benah/blob/dev/firebase/tests/README.md): running the security rules tests
