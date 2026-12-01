# FocusPomo

A minimal Pomodoro timer for Apple Watch, built with SwiftUI. Start a focus session from your wrist, get a tap when it's time to break, and keep the day's progress at a glance.


## Features

- **Focus and break cycles** with adjustable durations (focus 1–90 min, break 1–30 min)
- **Digital Crown control** for durations on the settings page
- **Auto-start option** to roll straight into the next phase, or pause between phases
- **Alerts when your wrist is down**: a local notification is scheduled for the end of each phase
- **Haptic feedback** when a phase completes
- **Drift-free timing**: the countdown is based on an end date, not a decrementing counter, and catches up correctly after the app is suspended
- **Daily session count** that resets each day
- **Saved preferences** for durations and auto-start between launches
- **Accessibility**: VoiceOver labels for the time and progress, plus Dynamic Type support for the timer text

## Requirements

- Xcode 15 or later
- watchOS 10.0 or later
- An Apple Watch or the watchOS simulator

## Getting started

1. Clone the repository:
   ```bash
   git clone https://github.com/darshdacore-lang/FocusPomo-watch-app-.git
   cd FocusPomo-watch-app-
   ```
2. Open the project in Xcode.
3. Select the **Watch App** scheme and a watch simulator or paired device.
4. Press **Run** (⌘R).

The first time you start a timer, the watch asks for permission to send notifications. If you decline, the timer still works while the app is open, but you won't get an alert when a phase ends with the wrist down.

## Usage

| Where | What you can do |
| --- | --- |
| **Timer page** | Start or pause the timer, and see the current phase, time remaining, progress, and today's session count |
| **Settings page** (swipe up or turn the Digital Crown) | Adjust focus and break durations, toggle auto-start, reset the current phase, or skip to the next one |

Durations are locked while the timer is running. Skipping a focus session does not count it toward your daily total.

## Project structure

```
FocusPomo (Darsh ver) Watch App/
├── FocusPomo__Darsh_ver_App.swift   # App entry point
├── ContentView.swift                # Timer and settings UI
├── TimerModel.swift                 # Timer state, phase logic, persistence, notifications
└── Assets.xcassets
```

### Architecture

All timer logic lives in `TimerModel`, an `@Observable` class, and `ContentView` only renders its state. The model takes its dependencies through its initializer, so the clock and storage can be swapped out:

```swift
let model = TimerModel(
    defaults: UserDefaults(suiteName: "test")!,
    now: { fixedDate },
    notificationsEnabled: false
)
```

Key design decisions:

- **End-date timing.** The running timer stores the date it will finish and recomputes the remaining time on every tick, so it stays accurate even if ticks are delayed.
- **Chained phase transitions.** The next phase begins at the previous phase's end date, not at the moment the app noticed it had finished. If the app was suspended across several phases, the model fast-forwards through them, capped at a few transitions before resetting.
- **Stored phase length.** The length of the current phase is captured when it begins, so changing a duration setting never distorts the progress bar.

## Known limitations

- watchOS suspends the app shortly after the wrist is lowered. Background alerts rely on the scheduled notification, which covers the end of the current phase only. The timer catches up when the app returns to the foreground.
- The timer does not run in a background extended runtime session.

## Roadmap

- [ ] Complication or Smart Stack widget showing the countdown
- [ ] Optional long break after several focus sessions
- [ ] Unit tests for `TimerModel` using the injectable clock
- [ ] Session history

## Contributing

Issues and pull requests are welcome. For larger changes, please open an issue first to discuss what you'd like to change.

## License

Add a license to this repository, for example MIT, and reference it here.
