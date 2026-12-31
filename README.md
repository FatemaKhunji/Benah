BENAH (بينّه) - README
IT8108 Mobile Programming, Section 05, Group 05

1. APP NAME
Benah (بينّه)

2. GITHUB LINK (public repository)
https://github.com/FatemaKhunji/Benah
Branches: main and dev have the same app (only README.md differs)

3. GROUP MEMBERS
Fatema Abdulla Husain - 202407497
Fatima Ahmed          - 202407451
Fatima Alrafaei       - 202406461
Ghufran Shehab        - 202406259
Sarah Aljannusani     - 202405883

4. LIBRARIES, PACKAGES AND EXTERNAL CODE
- Firebase iOS SDK 12.19.3 (Swift Package Manager): FirebaseAuth, FirebaseFirestore, FirebaseAnalytics
  https://github.com/firebase/firebase-ios-sdk
- Fonts: Plus Jakarta Sans, Inter and Readex Pro (SIL Open Font License, licences in Benah/Resources/Fonts)
- Only for testing the Firestore rules, not part of the app: firebase-tools, firebase, @firebase/rules-unit-testing

5. STEPS TO SET UP THE PROJECT
Needed: a Mac with Xcode 26 or newer, an iOS 26 simulator and an internet connection.
1. Unzip the project and open Benah.xcodeproj.
2. Wait until Xcode has downloaded the Swift packages. The first time takes a few minutes.
   If needed: File > Packages > Resolve Package Versions.
3. Choose the Benah scheme and an iPhone simulator, then press Cmd+R.
4. Log in with a test account from section 7.
Backend: no setup is needed. Benah/GoogleService-Info.plist is included and connects the app to our
Firebase project.
Payments are recorded: people pay outside the app (BenefitPay, bank transfer or cash), then record the
payment in Benah. The app does not move money itself.

6. SIMULATORS USED FOR TESTING
iPhone 14 Pro Max, iPhone 15 Pro Max, iPhone 17e, iPhone 17, iPhone 18 Pro, iPhone 18 Pro Max,
iPad Air (6th generation) 11-inch, and other iPhone and iPad simulators

7. TEST ACCOUNTS
Members: on the Log in screen, enter the mobile number and password.

  Name              Mobile number   Password
  Abbas Ahmed       34429910        a12345678
  Noor Ahmed        33449576        N1234567
  Fatima Ahmed      33272311        Fa123456
  Fatema Khunji     36936998        fk123456
  Fatima Alrafaei   38797842        fr123456
  Ghufran Shehab    34672438        Gs123456
  Sarah Aljannusani 33383378        s1234567

Admins: on the Log in screen, tap "Log in with email instead", then enter the email and password.

  Sarah Aljannusani (super admin)
    Email:    Adminbenah@gmail.com
    Password: @061000531
  Fatima Ahmed
    Email:    benah.admin.fatimaahmed@gmail.com
    Password: Fatimaadmin11
  Ghufran Shehab
    Email:    benah.admin.ghufranshehab@gmail.com
    Password: GsAdmin123456
  Fatema Husain
    Email:    benah.admin.fatemahusain@gmail.com
    Password: Fatema@12345
  Fatima Alrafaei
    Email:    benah.admin.fatimaalrafaei@gmail.com
    Password: 1Dhtusm@
