# Create the 5 team accounts (real names and numbers)

This guide sets up one Benah account for each of the 5 team members, using
your real names and real Bahrain mobile numbers.

**How the codes work.** Each number is added in Firebase as a *test number*
with a fixed 6-digit code. Firebase then sends no real SMS: you type the code
you chose. This is free, works on the Simulator, and needs no paid plan.
Before Benah goes public, delete these test numbers so real SMS codes take
over.

---

## Part 1: Firebase console (once, about 5 minutes)

Open <https://console.firebase.google.com> and choose the project **benah-34f97**.

### 1. Allow Bahrain numbers
1. In the left menu, open **Build → Authentication**.
2. Open the **Settings** tab, then **SMS region policy**.
3. Choose **Allow**, add **Bahrain (+973)**, and click **Save**.
   (Without this step, every number shows "SMS unable to be sent until this
   region enabled by the app developer.")

### 2. Add your 5 numbers as test numbers
1. Still in Authentication, open the **Sign-in method** tab and click **Phone**.
2. Open **Phone numbers for testing**.
3. For each person, add the number with `+973` in front, and a 6-digit code:

   | Person | Number | Code |
   |---|---|---|
   | 1. ________ | +973 ________ | ______ |
   | 2. ________ | +973 ________ | ______ |
   | 3. ________ | +973 ________ | ______ |
   | 4. ________ | +973 ________ | ______ |
   | 5. ________ | +973 ________ | ______ |

   Give each person a different code and keep the codes private to the team.
   Anyone who knows a number and its code can sign in as that person.
4. Click **Save**.

You can delete the old made-up test numbers (3379 2300 and 3941 6800) if you like.

---

## Part 2: In the app (repeat for each person, about 2 minutes each)

Run Benah in Xcode on the Simulator (or on a phone).

1. On the welcome screen, tap **Create account**.
2. **What's your mobile number?** Type the 8 digits (without +973) and tap **Continue**.
3. **Enter the code.** Type that person's 6-digit code from the table above.
4. **What's your name?**
   - **First name** and **Surname**: the person's real name.
   - **Email (optional)**: leave it empty for now. If you fill it in, Firebase emails
     a confirmation link to that address, and email login works once the link is opened.
   - **Create a password**: at least 8 characters, with at least one letter and one number.
   - Tap **Create account**.
5. **Unlock Benah with Face ID?** Tap **Turn on Face ID** or **Not now**. Either is fine.
   (On the Simulator: Features → Face ID → Enrolled, then Matching Face to pass the check.)
6. You land on the home screen, which is empty because nobody has a group yet.
7. Before the next person: **Profile → Sign out** (confirm **Sign out**), then start again at step 1.

---

## Part 3: Check it worked (in the Firebase console)

- **Authentication → Users**: 5 rows, one per number. A row also shows a hidden
  login address like `973XXXXXXXX@phone.benah.app`: that is what lets the
  number + password login work. You will never see the passwords anywhere,
  by design: Firebase only keeps a scrambled form of them.
- **Firestore Database → Data → users**: 5 documents with each person's name and number.
- **Firestore Database → Data → phoneIndex**: 5 documents, one per number. The app
  uses them to find people by number when inviting them to a group.

## Logging in later

On the welcome screen, tap **I already have an account**. Log in with:
- the number and password, or
- **Log in with a code instead**, using the number and its code from Part 1.

## Before Benah goes public

Delete the 5 test numbers in Authentication → Sign-in method → Phone. The
accounts stay, and from then on Firebase texts a real code to each number.
Real SMS needs the Firebase **Blaze** (pay-as-you-go) plan.
