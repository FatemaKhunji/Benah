# Making an administrator account (Firebase console)

Admins are staff. They never sign up in the app: an owner (a team member with access to
the Firebase project **benah-34f97**) creates each admin account in the Firebase console.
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

## What an admin can do (task X3)
| Where | Action | What changes |
| --- | --- | --- |
| Accounts → a person | Restrict (7 days, 30 days or until lifted) | `users/{uid}`: `status: limited`, `restrictedUntil` · the reason in `restrictions/{uid}` (only that member and admins can read it) |
| Accounts → a person | Lift restriction | `status: active`, the two fields removed |
| Overview number → Groups → a group | Remove a member | the group's member list (not the host; not someone who paid into a Qattah) |
| … | Close group | Jam'iya / Lammah finished, Qattah closed |
| … | Delete group (only the super admin, with a written reason) | the group and its join code (fake or test groups only). The reason is in `adminLog`, not told to members. Checked in the app; the published rules let any admin |
| Reports → a Lammah report I took | Remove a person or cancel the Lammah (the super admin can also delete it) | the same as above. While any group (Jam'iya, Lammah or Qattah) has an open report, only the admin who took it can use its group controls, until they give it back (checked in the app; the published rules let any admin) |

Each one asks for Face ID, notifies the people affected and adds a line to `adminLog`.
A timed restriction ends by itself: the app and the rules both compare `restrictedUntil`
with the time now. An admin can never make someone an admin from the app.

## Reports and Manage (tasks X2, X5)
- **Reports:** open a report → choose *No action*, *Send a warning* or *Restrict* (pick who
  it's about from the group's members) → Resolve. The reporter is only told it was dealt with.
  Deciding a reported payment closes its report. You can also warn or restrict whoever made the mistake.
- **Under review:** a group's page (or a report about it) → Put under review. Nobody new can be
  added, join or accept an invitation until it ends (checked in the app; for a Qattah the rules check it too). Only
  offered while new people can still get in (e.g. not once a Jam'iya has started).
- **Pause a feature:** Manage → Feature status. Nobody can create or join in that feature
  (the rules check `appConfig/features` too); existing groups keep working.
- **Announcements:** Manage → New announcement. Shows on every member's Home until ended.
  Switch **Important** on (when posting, or later on its row) and members can't close it.
- **Action log:** the super admin: Manage → Action log (every admin's actions). Other admins: Profile → Your actions (only their own). Lines can't be edited or deleted.

## Backups
- Forgot password: "Forgot your password?" on Log in (with email) sends a reset link.
- Lost email or left the team: the owner deletes the `admins/{uid}` document and
  disables the user in Authentication (⋮ → Disable account).
- Keep at least two admins, so one can always help the other.

⚠️ Never click **Upgrade / Blaze**. Everything here works on the free Spark plan.
