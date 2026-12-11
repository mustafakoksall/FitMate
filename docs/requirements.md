# Workout Tracker — Software Requirements Specification (v1)

Dec 9, 2026 · @mustafa

## 1. Overview

Version 1 is a personal, offline app for iPhone and Mac for logging strength and cardio workouts and body measurements. It is installed without the App Store, and all data stays on the device.

**Purpose.** Replace notes and spreadsheets with one place to log sessions, see them on a calendar, browse exercises by muscle, and track progress over time.

**In scope for v1**

- Workout sessions with a live stopwatch, holding any mix of weight and cardio exercises
- Routines (workout templates) built from library exercises, like Lego blocks
- Body metrics recorded whenever the user wants, each with its timestamp
- A view-only calendar of past sessions and measurements
- An exercise library with a clickable front/back body map, male and female
- Statistics: max weight PR, estimated 1RM, cardio pace and distance, body-measurement trends
- Settings: units, language, theme, editable profile, export and backup

**Out of scope for v1** (kept in mind so the design can grow into them later)

- App Store release, accounts, cloud sync
- GPS tracking, heart rate, Strava or other platform integrations
- Rest timers, notifications, exercise videos and instructions
- Planning future workouts on the calendar

> Why write scope down: an explicit "out of scope" list stops features from creeping in mid-build. It also tells the design which future features it must not block.

## 2. Glossary

Each term below has exactly one meaning in this document and in the code. A shared vocabulary (the "ubiquitous language" of domain-driven design) stops one word from meaning two things.

| Term | Meaning |
| --- | --- |
| Exercise | A movement in the library, such as Bench Press or Running. It has a type and, for weight exercises only, the muscles it works. |
| Exercise type | Weight (with the subtypes free weight and bodyweight) or Cardio (running, cycling, walking, swimming). |
| Session | One workout on one date. It has a start time, an end time and an ordered list of exercise entries. |
| Exercise entry | One exercise performed inside a session. |
| Set | One weight entry row: reps and weight. Bodyweight sets store only the added weight. |
| Effective load | The weight used for statistics. It is the logged weight for free weights, and body weight on the session date plus added weight for bodyweight exercises. |
| Cardio entry | One cardio activity in a session: duration, distance, pace and elevation gain. |
| Routine | A reusable template: an ordered list of exercises. Starting a session from a routine pre-fills its exercises. |
| Max weight PR | The highest effective load ever logged for an exercise, across all sessions. |
| e1RM | Estimated one-rep max: the weight the user could probably lift once, estimated from a set of several reps. |
| Measurement | One timestamped body-metric record, such as a weight or a waist circumference. |

## 3. Platform and technology decision

Decided: a native app written in Swift with SwiftUI, in one multiplatform Xcode project that builds for both macOS and iOS. Development starts with the Mac version. The iPhone version is tested in the iPhone Simulator, then installed on the phone from Xcode. The options considered and the reasons for this choice are in Doc.

**Technology stack**

| Layer | Choice | Why |
| --- | --- | --- |
| Language | Swift | Apple's language. Strong types catch mistakes such as kg and lb mix-ups at compile time. |
| Screens | SwiftUI | One toolkit for Mac and iPhone, with live previews in Xcode |
| Local database | SwiftData | Apple's built-in on-device database. Models are plain Swift classes, and schema migrations are supported. |
| Charts | Swift Charts | Built into macOS and iOS |
| Body map | Our own SVG artwork, converted to SwiftUI shapes, one per muscle | Free to use, sharp on any screen, and each shape can be tapped |
| Translations | Xcode String Catalogs | English and Turkish text kept outside the code |
| Backup | JSON export and import through the system file picker | A readable backup file that can also move data between Mac and iPhone |
| Tests | Swift Testing | Unit tests for the calculations in section 6 |
| Version control | Git, with a private GitHub repository | A full history of changes, and a way to undo mistakes |

**Installing without the App Store**

- Development and testing happen on the Mac and in the iPhone Simulator. Both are free, with no time limit.
- The app is installed on the iPhone from Xcode with a free Apple ID ("Personal Team"). It stops opening 7 days after each install and must be reinstalled from Xcode. Data is kept as long as the app is not deleted. A free account allows up to 3 of your own apps per device.
- The Apple Developer Program ($99 a year) removes the 7-day limit. It is required for an App Store release.

**Architecture.** The code has three layers. The *domain* layer holds calculations and rules in plain Swift, with no screen or database code, and both Mac and iPhone use it unchanged. The *storage* layer is the only code that talks to SwiftData, behind repository protocols. The *screen* layer holds the SwiftUI views, and it is the only layer that differs between Mac and iPhone. *Why: each change touches one layer. A new device only needs new screens, and iCloud sync later only changes storage.*

Sources: [Apple, Choosing a Membership](https://developer.apple.com/support/compare-memberships).

## 4. Functional requirements

Each requirement has an ID (such as FR-WL-1) so tests, tasks and commits can point to it. "Must" means required for v1. Notes in *italics* explain the reason behind a choice.

### 4.1 Workout logging (WL)

- **FR-WL-1** The user must be able to start a free session with no routine, or start one from a routine. A free session is never saved as a routine automatically. On Finish the user may choose "Save as routine", but doesn't have to.
- **FR-WL-2** A session must show a live stopwatch from Start to Finish. *The app stores the start timestamp and computes elapsed time from the clock, rather than counting ticks. iOS suspends apps in the background, so a tick counter would lose time; a timestamp does not.*
- **FR-WL-3** The user must be able to edit a session's start and end time afterwards, or enter both by hand for a past session.
- **FR-WL-4** A session must hold exercise entries of any type, in an order the user can change, up to 50 exercise entries and 100 sets in total per session. Reaching a limit shows a message. *The limits are far above any real workout. They keep screens fast and catch runaway input, such as a stuck button.*
- **FR-WL-5** For a weight entry, the user adds sets, each with reps (whole number of 1 or more) and weight (0 or more, in the display unit).
- **FR-WL-6** For a bodyweight exercise, the user types only the added weight (0 allowed). The set is shown as "BW + 10 kg" (or "BW" when nothing is added), with the effective load beside it, for example "= 85 kg". The effective load uses the latest body-weight measurement on or before the session date (section 6).
- **FR-WL-7** If a bodyweight exercise is logged and no body-weight measurement exists, the app must ask the user to enter their current weight.
- **FR-WL-8** When a set beats the exercise's max weight PR, the app must mark it as a new PR.
- **FR-WL-9** Finished sessions must stay editable and deletable. Deleting asks for confirmation.
- **FR-WL-10** An unfinished session must survive the app being closed and resume where it was.
- **FR-WL-11** A running stopwatch stops at 24 hours and asks the user to set the real end time. *This catches a session left open by mistake.*

### 4.2 Routines (RT)

- **FR-RT-1** The user must be able to create, rename, reorder, duplicate and delete routines.
- **FR-RT-2** A routine is an ordered list of library exercises, like stacking Lego blocks. Each item may hold an optional planned set count.
- **FR-RT-3** Starting a session from a routine copies its exercises into the session. *It copies rather than links, so editing a routine later never changes past sessions.*

### 4.3 Cardio (CA)

- **FR-CA-1** Cardio activities: running, cycling, walking, swimming.
- **FR-CA-2** A cardio entry must have its own stopwatch, or a duration typed by hand.
- **FR-CA-3** The user enters distance, pace and elevation gain by hand. All three are optional except distance. *Pace is typed, not calculated, because users usually copy it from Strava or a watch, whose moving-time pace differs from total time divided by distance.*
- **FR-CA-4** Pace is shown as min/km for running and walking, min/100 m for swimming, and km/h for cycling. Swimming distance is shown in metres (D-4).

### 4.4 Body metrics (BM)

- **FR-BM-1** The user can record any subset of: weight, height, and the circumferences of neck, shoulders, chest, waist and hips, and the left and right circumferences of arm, forearm, leg (thigh) and calf as separate values.
- **FR-BM-2** Each record stores its own date and time. There is no daily reminder or schedule.
- **FR-BM-3** Body fat % must be calculated, never typed, using the US Navy method (section 6). If an input is missing, the app shows which one is needed.
- **FR-BM-4** Records must be editable and deletable.

### 4.5 Calendar (CL)

- **FR-CL-1** A month view, with weeks starting on Monday.
- **FR-CL-2** Each day shows markers: one colour for weight sessions, one for cardio, one for measurements.
- **FR-CL-3** Tapping a day lists that day's sessions and measurements. Tapping one opens its detail.
- **FR-CL-4** The calendar is view-only: it never creates planned workouts in v1.

### 4.6 Exercise library (EX)

- **FR-EX-1** A body map with front and back views, and a male/female toggle. It defaults to the sex in the profile.
- **FR-EX-2** Tapping a muscle region highlights it and lists the weight exercises that work it, primary muscles first.
- **FR-EX-3** Each exercise stores its name, type and equipment. Weight exercises (free weight and bodyweight) also store their primary and secondary muscles. There are no videos or instructions.
- **FR-EX-4** The list can be filtered by equipment, exercise type and muscle, and searched by name.
- **FR-EX-5** The user can create, edit and delete custom exercises. Built-in exercises can be hidden but not deleted.
- **FR-EX-6** An exercise that appears in logged sessions cannot be deleted, only hidden. *This keeps history and statistics intact (referential integrity).*
- **FR-EX-7** Cardio exercises work no muscle group in the app. They never appear on the body map, and are found through the Cardio filter or search.
- **FR-EX-8** Every exercise list (the library, and the picker used when adding an exercise to a session or routine) shows a Recent group at the top: the 10 most recently logged exercises, newest first. *The order comes from session dates, so no extra field has to be stored.*
- *The muscle regions and exercise names follow MuscleWiki's structure. The body map artwork itself must be our own drawing, because MuscleWiki's illustrations are copyrighted. Exercise names such as "Bench Press" are generic and free to use.*

### 4.7 Statistics (ST)

- **FR-ST-1** For a chosen weight exercise: a line chart of the best effective load per session over time, with the all-time max weight PR highlighted.
- **FR-ST-2** For the same exercise: a line chart of the best e1RM per session.
- **FR-ST-3** For a chosen cardio activity: distance and pace over time.
- **FR-ST-4** For a chosen body metric: its value over time, including calculated body fat %.
- **FR-ST-5** Every chart has a time-range filter: 1 month, 3 months, 1 year, all time.

### 4.8 Settings and profile (SE)

- **FR-SE-1** Units: metric by default, with a switch to imperial (lb, mi, in, ft). Data is always stored in metric units. Switching changes only the units shown and typed; values are converted at the screen.
- **FR-SE-2** Language: English or Turkish.
- **FR-SE-3** Theme: light or dark, with a switch.
- **FR-SE-4** Profile: height, birth date and sex. All three can be edited at any time. A height change is also saved as a height measurement, so past body-fat values keep using the height that was true then.
- **FR-SE-5** Export a full backup as one JSON file, and export sessions and measurements as CSV for spreadsheets.
- **FR-SE-6** Import a JSON backup, after a confirmation that it replaces the current data.
- **FR-SE-7** Show the date of the last backup, with a reminder in Settings if it is more than 14 days old.

## 5. Data model

The app stores nine record types plus one link table. Every PR, e1RM and body-fat value is calculated from them when shown, never saved.

&#91;embedded content: data model · 9 record types\]

Read it from left to right: a session owns its exercise entries, each entry owns its sets, and each entry points to one exercise in the library.

- **Computed, not stored.** Statistics read the stored sets and measurements, and calculate PRs, e1RM and body fat each time a chart or screen opens. Nothing extra has to be saved for them to appear. *A saved copy would go wrong whenever an old set is edited or deleted; a calculated value is always correct. With about 1,000 sessions the calculation takes milliseconds. If it ever gets slow, a cache can be added that is rebuilt from the sets, which stay the single source of truth.*
- **IDs.** Every record has a random UUID. *Backups can be merged, and a future cloud sync needs IDs that never collide.*
- **Timestamps** are stored as ISO 8601 in UTC and shown in local time.
- **Hiding instead of deleting** exercises (isHidden) keeps old sessions readable (FR-EX-6).
- **ExerciseMuscle** (exerciseId, muscleId, role) is its own table, because one exercise works many muscles and one muscle has many exercises.

## 6. Calculations

All calculations are pure functions in one module, with unit tests. They always work in metric units and are converted only for display.

### 6.1 Effective load

Free-weight sets use the logged weight. Bodyweight sets add the user's body weight, taken from the latest weight measurement on or before the session's start time:

```latex
L_{\text{bodyweight}} = W_{\text{body}}(t_{\text{session}}) + W_{\text{added}}
```

*Using the body weight at that date, not today's, means a pull-up PR from last year is not rewritten when the user's weight changes.*

### 6.2 Max weight PR

The max weight PR of an exercise is the highest effective load over every set ever logged for it. Reps do not affect it. On a tie, the earliest set keeps the PR. It is computed from the sets, never stored, so editing or deleting an old set always gives a correct PR.

### 6.3 Estimated one-rep max (Epley)

```latex
\text{e1RM} = L \times \left(1 + \frac{r}{30}\right)
```

L is the effective load and r is the reps. One rep gives L itself. The estimate gets less reliable as reps go up, so the rep count decides how it is shown (CALC-1). The chart plots the best e1RM of each session.

- **CALC-1** e1RM by rep count:
  - 1 to 12 reps: the e1RM is shown normally.
  - 13 to 20 reps: the e1RM is shown, marked "rough estimate".
  - 21 reps or more: no e1RM, and the set is left out of the e1RM chart.

  The best e1RM of a session is the highest value from its sets of 1 to 20 reps. If that value comes from a set of 13 to 20 reps, its chart point is marked as a rough estimate with a different marker. *Showing high-rep values, clearly marked, is more useful than hiding them; past 20 reps the formula says little about a single-rep max.*

### 6.4 Body fat % (US Navy method, centimetres)

Men:

```latex
\text{BF\%} = \frac{495}{1.0324 - 0.19077\,\log_{10}(\text{waist} - \text{neck}) + 0.15456\,\log_{10}(\text{height})} - 450
```

Women:

```latex
\text{BF\%} = \frac{495}{1.29579 - 0.35004\,\log_{10}(\text{waist} + \text{hip} - \text{neck}) + 0.22100\,\log_{10}(\text{height})} - 450
```

- Inputs come from the same measurement record. Missing inputs are taken from the latest earlier record, and the result shows which dates it used.
- Sex comes from the profile. Height comes from the latest height on or before that date.
- The result is rounded to 0.1%. It is an estimate, and the app says so beside the value.

### 6.5 Units

Stored units: kilograms, kilometres, metres (elevation), centimetres, seconds, and pace in seconds per km. Conversion factors are exact by definition: 1 lb = 0.45359237 kg, 1 mi = 1.609344 km, 1 in = 2.54 cm, 1 ft = 0.3048 m. *Storing one canonical unit means switching units never changes the data. Values are stored unrounded and only rounded on screen (weights to 0.1, circumferences to 0.1), so a kg to lb to kg round trip does not drift.*

## 7. Non-functional requirements

These describe *how well* the app must work, rather than what it does. Each one is phrased so it can be checked.

| ID | Area | Requirement |
| --- | --- | --- |
| NFR-1 | Offline | Every feature works in airplane mode after the first install. |
| NFR-2 | Privacy | No data leaves the device except through a file the user exports. No analytics and no accounts. |
| NFR-3 | Durability | Data is stored on the device with SwiftData. Every write is saved immediately, never only on Finish. Backups are covered by FR-SE-5 to FR-SE-7. |
| NFR-4 | Performance | Logging a set takes one tap after typing. Any screen opens in under 1 second with 5 years of data (about 1,000 sessions). |
| NFR-5 | Usability | One-handed use at the gym: number keypad for numbers, tap targets of at least 44 × 44 pt, last session's values shown as hints. |
| NFR-6 | Localisation | No user-facing text in code; all text in Xcode String Catalogs, in EN and TR. Dates and decimals follow the chosen language (Turkish uses a comma for decimals). |
| NFR-7 | Maintainability | Calculations covered by unit tests. Database changes go through numbered schema migrations, so old data upgrades safely. |
| NFR-8 | Portability | Storage sits behind repository interfaces, so iCloud sync can be added later without rewriting screens. |
| NFR-9 | Accessibility | Both themes meet WCAG AA contrast. Body-map regions have text labels for VoiceOver. |

## 8. Assumptions, decisions and roadmap

### 8.1 Assumptions

These fill gaps the answers did not cover. Each one can be changed.

- A-1: Past sessions and measurements can be edited from the calendar detail. "View-only" means no planning, not read-only history.
- A-2: Height is kept in the profile and also as dated measurements (FR-SE-4), so it never conflicts.
- A-4: Theme has two options only, light and dark, with no "follow system" option.
- A-5: The week starts on Monday and this is fixed, not a setting.

### 8.2 Decisions

- D-1 Platform: a native app in Swift and SwiftUI, in one multiplatform Xcode project. The Mac version comes first, and the iPhone version is tested in the iPhone Simulator (section 3).
- D-2 Left and right: arm, forearm, leg and calf are recorded as separate left and right values (FR-BM-1).
- D-3 Body map muscle regions, the same as MuscleWiki. Front: chest, front delts, biceps, forearms, abs, obliques, quads, adductors, calves. Back: traps, rear delts, triceps, lats, mid back, lower back, glutes, hamstrings, calves.
- D-4 Swimming is part of v1, with distance in metres and pace in min/100 m.

### 8.3 Roadmap after v1

- v1.1: rest timer, "follow system" theme, more chart types (weekly volume, workout frequency)
- v2: import from Strava or Apple Health; planning workouts on the calendar; reminders
- v3: iCloud sync between Mac and iPhone; App Store release through the paid Apple Developer Program
