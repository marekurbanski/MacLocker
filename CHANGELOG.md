# Changelog

## 1.2 - 2026-12-20

- Updates: *Check Now* and *Check Automatically* in the menu. A new version can be installed with one
  click, skipped or left for later.

## 1.1 - 2026-12-20

- Keep Awake: new option *Keep Display On (No Screen Saver)*. It works with locking enabled and
  disabled; once the screen is locked, the display can turn off as usual.
- The menu now says that Keep Awake works also when locking is disabled, and warns when the display
  will turn off because Keep Awake is off on the current power source.

## 1.0 - 2026-12-15

- Native menu bar app instead of the Bash script - no `blueutil` or AppleScript needed.
- Apple Watch, iPhone and iPad over Bluetooth LE (only listening, no pairing), and classic
  Bluetooth devices paired with the Mac.
- Several devices (watch, phone...): the Mac stays unlocked while any of them is near.
- Settings window: add / remove devices (live list of nearby devices with their signal, paired
  devices, or type an address),
  lock and unlock signal levels with a live signal readout, check interval, lock delay,
  password, Accessibility status.
- Two signal levels (lock / unlock), so the Mac doesn't flicker at the edge of the range.
- Unlocks only a screen that MacLocker locked (can be changed), types only on the lock screen,
  stops after two failed attempts.
- No locking for a few seconds after the screen is unlocked (5 s by default, can be changed).
- Live signal (every 0.5 s) in the menu and in Settings while they are open.
- Keep awake: no idle sleep on the power adapter and / or on battery (Wi-Fi, VPN, SSH stay
  connected; the display still turns off and locks), optional background ping for idle VPNs.
- Settings in three tabs: Devices, Locking, Keep Awake.
- Enable / Disable works at once, also in the middle of a check.
- Enable / Disable, Lock Now, Launch at Login, About, event log (`~/Library/Logs/MacLocker.log`).
- Settings, MAC addresses and the password are kept in `.credentials/` (ignored by git).
- `install.sh` builds, signs and installs the app (`--uninstall` removes it).

## 0.1 - 2021-03-24

- Bash script: one device, address and password at the top of the script, `blueutil` for the
  signal, AppleScript to lock and type the password.
