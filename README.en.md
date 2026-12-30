![Clamwatch for Apple Watch and iPhone](docs/images/cover.png)

[简体中文](README.md) · [Swift checks](https://github.com/Easyli1120/Clamwatch/actions/workflows/swift.yml) · [Architecture](docs/ARCHITECTURE.md) · [Changelog](CHANGELOG.md)

# Clamwatch

**Why does 72 bpm give a pressure reference of 59?** Clamwatch lets you trace that number back to Apple Health, see how interrupted sleep affects your score and log a drink with one tap.

This SwiftUI app for Apple Watch and iPhone has a Simplified Chinese interface. It appears on your devices as **知息**.

<p align="center">
  <img src="docs/images/watch-pressure.png" width="28%" alt="Heart rate reference of 59, steady, with a separate HRV reading of 54.2 ms">
  &nbsp;
  <img src="docs/images/watch-water.png" width="28%" alt="950 mL logged toward a 2,000 mL goal, with a button to add 300 mL">
  &nbsp;
  <img src="docs/images/watch-sleep.png" width="28%" alt="Sleep score of 92 after 7 hours and 50 minutes asleep">
</p>

These screenshots use simulated data. On iPhone, inspect individual readings, explore sleep stages and review a week of drinks.

## Reproduce three results

```sh
git clone https://github.com/Easyli1120/Clamwatch.git
cd Clamwatch
./Scripts/demo.sh --json
```

On a Mac with Swift installed, this compiles the [walkthrough](Examples/Walkthrough.swift) with the app’s own Swift sources. It checks a heart rate reference of **59**, a six-component sleep score of **72** and a 17:01 drink that moves the reminder to **09:00 the next day**. The simulated night in the walkthrough differs from the one in the screenshots.

## Follow the numbers

### Heart rate and HRV

The watch compares your median heart rate over a six-minute window with your usual rate around the same time of day. It uses samples HealthKit marks as sedentary and requires at least seven comparable days in the preceding 30. Each day carries equal weight.

With a baseline of **66 bpm** and a recent median of **72 bpm**, `50 + 100 × (72 − 66) / 66 ≈ 59.09`. The display rounds to **59** on a 0–100 scale. The label stays at “steady” because the increase is below 10%.

This scale describes relative heart rate. It cannot measure psychological stress or provide a diagnosis. The **54.2 ms** below it comes from a separate HRV measurement (SDNN). HRV and sleep inform the explanation without changing the number. Optional stress alerts require sustained elevation, low HRV in the same period and a sleep comparison.

Clamwatch checks existing records every six minutes in the foreground. Apple Watch controls sampling. When a sedentary heart rate reading reaches 15 minutes, an available value is labeled as previous and no longer qualifies for a stress alert. The value disappears at two hours.

### Sleep continuity

Take two nights with eight hours asleep and 184 seconds awake. One interruption splits the first night into two equal stretches. Three split the second into four equal stretches. For `n` equal stretches, continuity scores `100 / √n`, rounded to **71** and **50** respectively.

The watch reads sleep records offline. The iPhone can supply missing nights or more complete summaries. Clamwatch selects one source per night and only shows a total when all six components are available.

### Hydration

Tap **＋ 300 mL 水** on either device. You have six seconds to undo. By default, water at 14:10 schedules a reminder for 16:10. Tea at 15:00 moves it to 17:00. Undo the tea and it returns to 16:10. Phone entries take effect once they reach the watch.

## Run from source

Run `swift test` from the repository root on macOS. The [Swift package](Package.swift) tests use synthetic data and require no signing or devices.

| Explore | Implementation | Tests |
| --- | --- | --- |
| Heart rate and alerts | [Baseline](Core/PulseEstimate.swift) · [Alert criteria](Core/PressureAssessment.swift) | [Display and expiry](Tests/LivePressureTests.swift) |
| Sleep | [Scoring](Core/SleepScore.swift) · [Source selection](Core/SleepRecordMerge.swift) | [Continuity and totals](Tests/SleepScoreTests.swift) |
| Drinks | [Reminder schedule](Core/HydrationReminderSchedule.swift) | [Undo and day boundaries](Tests/HydrationReminderScheduleTests.swift) |

Open `CalmWatch.xcodeproj` in Xcode with the iOS 27 and watchOS 27 SDKs. Deployment targets are iOS 17 and watchOS 10.

- **Simulator** — Select the `CalmPhone` scheme and an iPhone simulator. In **Edit Scheme → Run → Arguments**, set the environment variable `ZHIXI_PREVIEW=1` and run in Debug.
- **Paired devices** — Copy [the signing template](Config/Local.xcconfig.example) to `Config/Local.xcconfig`. Set `DEVELOPMENT_TEAM` and a unique `ZHIXI_APP_ID`. Check HealthKit signing for both apps and the bundled WidgetKit extension. Enable Developer Mode on both devices. Run `CalmPhone` on the iPhone, then `CalmWatch` on its paired watch. For renewals and account limitations, see the [signing guide](docs/INSTALL.md#配置真机签名).

## Data and documentation

Clamwatch uses read-only HealthKit access and computes results on device. It has no user accounts or backend. Watch Connectivity sends sleep summaries to the watch and recent drinks in both directions. Each device retains its own original drink log.

Read the [architecture](docs/ARCHITECTURE.md) or browse the Chinese guides to [installation](docs/INSTALL.md), [calculations](docs/GUIDE.md), [privacy](PRIVACY.md) and [contributing](CONTRIBUTING.md). Released under the [MIT license](LICENSE).
