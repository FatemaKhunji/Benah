# Benah · بينّه

An iPhone and iPad app for trusted people pooling money and time:

- **Jam'iya**: a rotating savings group (everyone pays monthly, one member receives the pot each month)
- **Lammah**: plan a gathering (pick a date and a place everyone can make)
- **Qattah**: split a bill or collect money (equal, custom, target, flexible, scanned receipt)

Built with **SwiftUI** (iOS 26+, iPhone and iPad, MVVM) and **Firebase** (free Spark plan) + **Cloudinary** (free) for photos, from the Figma file *Section05 – Group05*.

## Start here

| I want to… | Read |
|---|---|
| Run the app for the first time | [docs/GETTING_STARTED.md](docs/GETTING_STARTED.md) |
| Understand the folders and how data flows | [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) |
| See what is done and how to add a feature | [docs/ROADMAP.md](docs/ROADMAP.md) |

## What is simulated (to stay free)

| In the design | In the app |
|---|---|
| SMS login code | A **new random code every time**. Sample data shows it on the code screen as a pretend SMS. Firebase sends real SMS on the paid Blaze plan; Firebase **test phone numbers** send nothing and use code `482915` |
| Password (backup if SMS fails) | Firebase Email/Password sign-in, linked to the phone number (users never see an email). Sample test password: `Benah2026` |
| Face ID | Real (Apple LocalAuthentication, free). Simulator: Features → Face ID → Enrolled |
| Apple Pay / BenefitPay / Visa | Payments are **simulated**, but saved in Firestore so the group sees who paid |
| Receipt scanning | Apple Vision reads the receipt **on the phone**; the photo is not uploaded |
| Push notifications | **In-app** notifications only (push needs the paid Apple Developer Program) |

## Credits

Fonts: Plus Jakarta Sans, Inter, Readex Pro, all under the SIL Open Font License (see `Benah/Resources/Fonts`).
