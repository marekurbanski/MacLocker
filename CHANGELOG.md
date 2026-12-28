# Changelog

## 1.4 - 2026-12-29

### Changed
- **The menu stays open when you change an option**, so you can change several one after another without clicking the
  menu bar icon every time. The check marks change at once. This applies to *Enable / Disable*,
  *Keep Awake ▸*, turning devices on and off, *Launch at Login* and *Updates ▸ Check Automatically*.
- After a change the menu closes by itself when you don't use the mouse or the keyboard for 10 seconds. A click outside
  the menu or Esc closes it right away, as before. Commands and windows close the menu as before.
- The lines that say what MacLocker does right now (locking, *Keep Awake*) are updated in the open menu too.

## 1.3 - 2026-12-23

### Updates
- **Checked every hour.** With *Updates ▸ Check Automatically* (on by default) MacLocker asks GitHub for a new
  version shortly after it starts and then every hour. Before it was once a day.
- **A window shows what's new.** It opens by itself, with the version you have, the new version and the list of
  changes. It doesn't take the keyboard focus, so it never catches what you type,
  and it waits while the screen is locked.
- **Red until you choose.** While a new version is waiting, the menu bar icon blinks red, and so does *Updates* in
  its menu. Closing the window without choosing doesn't stop it. With *Reduce motion* turned on in System Settings it
  stays red instead of blinking.
- **Three choices.** *Update* installs the new version and restarts MacLocker. *Later* is quiet for a day.
  *Don't Notify Me About This Version* ends the windows and the blinking for that version; the next one is
  announced as usual.
- **Check Now always answers** and also shows a version you didn't want to be notified about.
- **Update to …** is now inside the *Updates* menu, and the list of changes is easier to read.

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
