# FitMate

An offline workout tracker for Mac and iPhone, written in Swift and SwiftUI. Log strength and cardio sessions, record body measurements and follow your progress. All data stays on your device: no account, no analytics, no network calls.

The Xcode project and scheme are named `WorkoutTracker`.

## Features

- **Workouts:** log weight, bodyweight and cardio exercises in one session, with a live stopwatch and automatic personal-record detection.
- **Routines:** build reusable templates and start a session from them.
- **Exercise library:** 82 built-in exercises plus your own, with search, filters and a tappable front/back body map.
- **Body:** record weight, height and circumferences. Body fat is estimated with the US Navy method.
- **Calendar:** see past sessions and measurements by month.
- **Stats:** charts for max weight, estimated one-rep max, cardio distance and pace, and body metrics.
- **Settings:** metric or imperial units, English or Turkish, light or dark theme.
- **Backup:** export and import everything as JSON, and export CSV files for spreadsheets.

## Build and run

You need a Mac with Xcode; the project is currently built with Xcode 27.3. There are no third-party packages to install.

1. Clone the repository and open `WorkoutTracker.xcodeproj`.
2. Choose the `WorkoutTracker` scheme and **My Mac** or an iPhone simulator.
3. Press **Run**.

To build and test from the terminal:

```bash
xcodebuild -scheme WorkoutTracker -destination 'platform=macOS' build
xcodebuild -scheme WorkoutTracker -destination 'platform=macOS' test
```

To run it on your own iPhone, select your Apple ID team under **Signing & Capabilities**.

## Project structure

| Folder | Contents |
| --- | --- |
| `WorkoutTracker/Domain` | Calculations and rules in plain Swift |
| `WorkoutTracker/Storage` | SwiftData models, migrations and repositories |
| `WorkoutTracker/Features` | SwiftUI screens |
| `WorkoutTrackerTests` | Swift Testing unit tests |
| `docs` | Requirements and the body map preview page |

Values are stored in metric units and converted only for display. Personal records, estimated one-rep max and body fat are calculated when needed, never stored.

See the [requirements specification](docs/requirements.md) for the full behaviour, formulas and roadmap.
