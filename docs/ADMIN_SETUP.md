# Making an administrator account (Firebase console)

Admins are staff. They never sign up in the app: an owner (a team member with access to
the Firebase project **baneh-dedd9**) creates each admin account in the Firebase console.
Admins then log in on the normal Log in screen with **"Log in with email instead"**.

Nobody sends or knows anyone else's password.

## 1. Create the login (Authentication)
1. Firebase console → **Authentication → Users → Add user**.
2. Email: the admin's email (for this project a Gmail; later a work email).
3. Password: anything long and random. Nobody will use it.
4. **Copy the User UID** of the new row.
5. On that row: **⋮ → Reset password**. Firebase emails the admin a link to choose
   their own password. (Tell them to check Spam.)

## 2. Create the profile (Firestore → `users`)
**Add document**, Document ID = the UID, with these fields:

| Field | Type | Value |
| --- | --- | --- |
| `firstName` | string | e.g. Sarah |
| `surname` | string | e.g. Admin |
| `phone` | string | *(empty)* |
| `email` | string | the admin's email |
| `isEmailVerified` | boolean | true |
| `language` | string | `en` |
| `notificationsEnabled` | boolean | true |
| `role` | string | `admin` |
| `status` | string | `active` |
| `createdAt` | timestamp | now |

## 3. Give staff access (Firestore → `admins`)
**Add document**, Document ID = the same UID. A field is optional (e.g. `name` = Sarah Admin).

`role: admin` makes the app show the admin tabs; `admins/{uid}` is what the security
rules check before letting anyone read all reports or list users. Both are needed.

## Backups
- Forgot password: "Forgot your password?" on Log in (with email) sends a reset link.
- Lost email or left the team: the owner deletes the `admins/{uid}` document and
  disables the user in Authentication (⋮ → Disable account).
- Keep at least two admins, so one can always help the other.

⚠️ Never click **Upgrade / Blaze**. Everything here works on the free Spark plan.
