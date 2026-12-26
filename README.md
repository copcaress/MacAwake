<div align="center">
  <img src="Assets/AppIcon.png" alt="MacAwake icon" width="128">
  <h1>MacAwake</h1>
  <p><strong>Keep your Mac awake on your terms.</strong></p>
  <p>A native, lightweight macOS menu bar utility for timed sleep overrides.</p>
  <p>
    <a href="https://github.com/copcaress/MacAwake/releases/latest/download/MacAwake.zip"><strong>Download MacAwake</strong></a>
    · <a href="#installation">Installation</a>
    · <a href="README.ru.md">Русский</a>
  </p>
  <p>
    <img alt="macOS 13+" src="https://img.shields.io/badge/macOS-13%2B-111827?style=flat-square&logo=apple">
    <img alt="Universal binary" src="https://img.shields.io/badge/Universal-arm64%20%2B%20x86__64-475569?style=flat-square">
    <a href="LICENSE"><img alt="MIT license" src="https://img.shields.io/badge/License-MIT-64748b?style=flat-square"></a>
  </p>
</div>

MacAwake is for those moments when you need your Mac to keep working through a download, long task, or remote session. Choose how long to stay awake from the menu bar and let the built-in safeguards take care of restoring normal sleep.

<p align="center"><img src="docs/menu.png" alt="MacAwake menu with one-, two-, and four-hour sleep overrides and launch at login" width="340"></p>

## Features

- **Timed sessions** — 1, 2, or 4 hours.
- **Closed-lid operation** — attempts a system-wide sleep override using macOS's power management settings, subject to your Mac and macOS version.
- **Automatic recovery** — restores normal sleep when the session ends, battery charge reaches 30% while unplugged, the app exits, or the system reports serious thermal pressure.
- **Manual stop** — restore normal sleep at any point.
- **Launch at Login** — optional; the application starts in normal-sleep mode.
- Native Swift and AppKit, with English and Russian interfaces.

## Installation

1. Download the [latest MacAwake ZIP](https://github.com/copcaress/MacAwake/releases/latest/download/MacAwake.zip).
2. Unzip it and move **MacAwake.app** into Applications.
3. Open it. A moon icon appears in your menu bar.

The release is a locally ad-hoc-signed Universal app without Apple notarization. If macOS blocks the first launch, verify the download and inspect the source if desired. Apple's [instructions for opening trusted, non-notarized apps](https://support.apple.com/en-us/102445) explain how to use the **Open Anyway** option in Privacy & Security. You can also build from source.

## Usage

1. Click the moon icon and choose a duration.
2. Approve the standard macOS administrator dialog. The app uses that authorization to change the temporary system sleep setting.
3. The lightning-bolt icon indicates that the sleep override is active. Open the menu at any time to see the remaining time or select **Restore normal sleep**.

Use **Launch at Login** in the menu to start the app automatically after sign-in. Starting the app does not automatically disable sleep.

> [!IMPORTANT]
> Keep your Mac on a hard, ventilated surface during an active session. Never put a running, closed-lid Mac into a bag. Battery, thermal, and timeout safeguards do not give a guarantee against overheating or unusual hardware behavior.

## How it works

The app starts an administrator-authorized shell watchdog that sets the system sleep override using macOS's built-in power management utility. That watchdog monitors the app's process, a temporary session marker, the deadline, and battery charge. The app also checks thermal state and asks the watchdog to end the session when the state becomes serious.

The watchdog refuses to take ownership of an already active sleep override. Credentials are handled by the system; MacAwake never stores a password, installs a sudoers rule, or launches a permanent privileged service.

If normal sleep is not restored after an unusual system failure, use **Restore normal sleep** in MacAwake or run the following command in Terminal.

~~~sh
sudo pmset -a disablesleep 0
~~~

Some Macs or macOS releases may ignore or reset the override, particularly when power conditions change. MacAwake reports the observed system state and does not silently re-enable a session that the system ended. Closed-lid behavior should be verified on your own hardware.

## Build from source

Requirements are macOS 13 or later and Xcode Command Line Tools.

~~~sh
git clone https://github.com/copcaress/MacAwake.git
cd MacAwake
./build.sh
open dist/MacAwake.app
~~~

The build creates a locally signed Universal app and a ZIP inside dist/. The watchdog is embedded in the binary at compile time.

Run the watchdog tests:

~~~sh
python3 test-watchdog.py
~~~

The tests use fake system commands and temporary files. They cover session cancellation, battery cutoff, deadline, process exit, termination, competing overrides, and both delayed and failed application of the system flag. They do not change your real power settings.

## Compatibility

The app targets macOS 13+ and builds for arm64 and x86_64. The original implementation was exercised on an Apple silicon Mac running macOS Tahoe 26.4.1. Intel hardware and older macOS releases have not yet been independently tested.

## Uninstall

Restore normal sleep, turn off **Launch at Login** if enabled, quit MacAwake, and remove the app from Applications.

## Related

[GlobeTap](https://github.com/copcaress/GlobeTap) is a separate open-source utility for switching keyboard languages with the Globe/Fn key without the center-screen popup.

The approach to sleep management was inspired by [Lidless](https://github.com/nghialuong/Lidless) and [SleepSwitch](https://github.com/tim0120/SleepSwitch). MacAwake uses its own implementation.

## License

[MIT](LICENSE) © 2026 copcaress
