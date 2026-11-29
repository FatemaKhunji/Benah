# Lammah

Lammah means planning a gathering together. The screens follow Figma section **04 · Lammah** (66 frames).
Many frames are states of the same screen, so they share one view in the code.

## How a Lammah moves along

```
People first:  add days ─► everyone adds free times ─► matches ─┬─► date vote ─► results ─┐
                                                                 ├─► one time works ───────┤
                                                                 └─► no time works ─┬─ ask the group ─┤
                                                                                    └─ pick new dates (back to start)
               ┌───────────────────────────────────────────────────────────────────────────┘
               ▼
          choose places ─► venue vote ─► final check (attendance, costs, reminders) ─► confirmed ─► completed

Place first:   place + its free times ─► everyone ticks times ─► date vote (tie: host picks) ─► final check ─► …
```

The stage is saved on the Lammah (`Lammah.Stage`). Opening a Lammah shows the screen for its stage
(`LammahStageView`). When someone else moves it on, your screen changes by itself.

## Files (`Benah/Features/Lammah/`)

| File | What's in it | Figma frames |
|---|---|---|
| `LammahHomeView.swift` | Lammah tab, rows, invitations, join with a code, navigation | LammahHome-*, JoinLammahWithCode, InvitationDeclined |
| `CreateLammahFlow.swift` | Creating a Lammah, people first or place first | Create-*, LInviteMembers, AvailabilityCalendar, ReviewAvailability, PlaceFirst-ChooseThePlace/VenueSlots/Invite |
| `InvitePeople.swift` | "Who is invited?" and the add-people sheet | InviteMembers-HudaAdded |
| `LammahCalendar.swift` | Month calendar and the "parts of the day" sheet | TimeRangeForADay, OnlyTheDaysTheOrganiserPicked… |
| `AvailabilityViews.swift` | Adding your days, waiting for others | Invitation-PickYourFreeDays, Invitation-WaitingForOthers, PlaceFirst-MemberAvailability |
| `DateDecisionViews.swift` | Matches, asking the group, new dates, votes and results | Matching-*, AskTheGroup…, GroupVote-…, PickNewDates, VoteOnADate, VoteResults, PlaceFirst-VoteResults |
| `VenueViews.swift` | Adding, suggesting and voting on places | Venue-*, PlaceDetails-* |
| `PlanViews.swift` | Final check, details, attendance, participants, costs | ConfirmedPlan, *-FinalCheck, LammahDetails-*, AttendanceChildren, Participants, OptionalCostsSetup, CostBreakdownReview |
| `LammahLogic.swift` | Dates and times as text, finding matches, counting votes, splitting costs | n/a |
| `LammahFeed.swift` | Live list of your Lammahs and people's names, saving | n/a |

## Times of day

The day is split as in the design: Morning 8 am – 12 pm · Dhuhr 12 – 3 pm · Asr 3 – 6 pm ·
Maghrib 6 – 8 pm · Isha 8 – 11 pm. "All day" is 8 am – 11 pm.

## Costs

A place can be free or cost money: a price, an optional deposit (part of the price) and optional
insurance (returned after). The split is equal or weighted, where an adult is 1.0 share and a child is 0.5.
Example from Figma: BHD 180 + BHD 80 = BHD 260 for 8 adults + 4 children = 10 shares, so one share is
BHD 26. Fatima (1 adult + 2 children = 2 shares) pays BHD 52.

"Create linked Qattah" makes a Qattah with each household's share. The Qattah screens come in the
Qattah branch.

## Trying it with the sample data

Without Firebase the app signs in as Fatima Ahmed. The sample data in `SampleData+Lammah.swift` uses
the Figma dates (November/December 2026):

| Lammah | Try |
|---|---|
| Family Winter Camp | Vote → results → confirm → Al Rawda / Jaw Beach / majlis → venue vote → final check (set 2 children) → Confirm Lammah |
| Neighbours' dinner | No time works → *Ask the group* or *Extend the date range* |
| Cousins' farm night | Place first: vote for Fri 11 Dec → it's a tie → choose one → final check |
| Huda's graduation dinner | Invitation: Accept → pick your days → waiting for others |
| Padel & karak night | A confirmed Lammah where you are a guest |
| Eid brunch | A completed Lammah |

Other members don't act in the sample data, so the organiser can move on early: for example
**See the best times** on the waiting screen or **Confirm** on the vote results.

## Not in this branch

- Push notifications and in-app notifications for Lammah events (home-notifications branch)
- The Qattah screens behind "Open Qattah" (Qattah branch)
- Arabic text (arabic-rtl branch)
- Closing votes automatically at the deadline. For now the organiser confirms the result.
