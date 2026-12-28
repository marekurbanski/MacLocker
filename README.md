# MacLocker

<p><img src="docs/icon.png" width="128" align="right"></p>

**Locks your Mac when you walk away with your watch or phone, and unlocks it when you come back.**

MacLocker lives in the menu bar. Every few seconds it checks the Bluetooth signal of your devices
(a watch, a phone, headphones - anything paired with the Mac). When the signal gets weak, you've
walked away, and the screen locks. When the signal is strong again, you're back, and MacLocker
types your password on the lock screen for you.

- Works with Apple Watch, iPhone and iPad (Bluetooth LE - nothing to pair, no prompts) and with
  classic Bluetooth devices paired with the Mac (Android phones and watches, headphones...).
- Several devices: the Mac stays unlocked while **any** of them is near.
- All settings in the menu bar: add / remove devices, signal levels, timing, password.
- **Keep awake**: optionally stops the Mac from sleeping (separately on the power adapter and on
  battery), so Wi-Fi, VPN and SSH sessions stay connected - with an optional background ping. It can
  also keep the display on, so the screen saver doesn't start. Works with locking disabled, too.
- Launch at Login, one-command installer, updates from the menu, your data stays on your Mac.

<p align="center">
  <img src="screenshots/main_menu.png" width="300" alt="MacLocker menu">
  &nbsp;
  <img src="screenshots/settings.png" width="480" alt="MacLocker settings">
</p>

## How it works

1. **Measuring the distance.** MacLocker reads the device's signal strength (RSSI, in dBm).
   About -40 dBm is "on the desk", about -60 is a few metres, -80 and below is "in another room".
   - **Bluetooth LE** (Apple Watch, iPhone, iPad): the devices send short broadcasts all the time;
     MacLocker only listens to them, it never connects. Devices signed in to the same Apple Account
     as the Mac keep the same identifier, even though their Bluetooth address changes every few
     minutes. A device not heard for 20 seconds counts as away. The signal is the median of the last
     few seconds, so single spikes don't lock the Mac.
   - **Classic Bluetooth** (paired devices): the Mac connects to the device and reads the signal of
     the connection. If it can't connect, the device counts as away. MacLocker never starts a new
     pairing.
2. **Locking.** When no device has a signal of at least the *lock level* for a few checks in a row
   (2 checks, about 6 s by default), MacLocker locks the screen - the same as Control-Command-Q.
3. **Unlocking.** When any device has a signal of at least the *unlock level*, MacLocker wakes the
   display and types your password on the lock screen, then Return.
   - By default it only unlocks a screen that **it** locked. If you lock the Mac yourself, or close
     the lid, it stays locked until you unlock it (you can change this in Settings).
   - It types only while the lock screen is shown, never into an app.
   - If the password doesn't work twice in a row, it stops trying until you unlock by hand.
4. **Two levels, no flicker.** The unlock level is higher than the lock level. Between them
   nothing happens, so the Mac doesn't lock and unlock again and again at the edge of the range.
5. **A moment after unlocking.** After the screen is unlocked (by you or by MacLocker), it isn't
   locked again for a few seconds (5 s by default, *After unlocking* in Settings).
6. **Enable / Disable.** One switch in the menu turns locking and unlocking off and on. It works
   at once, even in the middle of a check. Keep Awake is separate and works either way.

## Keep awake

*Keep Awake ▸ On Power Adapter / On Battery* in the menu (or the *Keep Awake* tab in Settings)
stops the Mac from going to sleep when it's idle, even if System Settings says it should. It works
like `caffeinate -i`:

<p align="center"><img src="screenshots/keep_awake.png" width="480" alt="MacLocker Keep Awake settings"></p>

- the **computer keeps running** - Wi-Fi, VPN tunnels, SSH sessions, downloads and syncing stay on;
- the **display still turns off and the screen still locks** as set in System Settings (unless you
  keep the display on, see below);
- closing the lid or choosing Sleep in the Apple menu still puts the Mac to sleep;
- it follows the power source: plug the adapter in or out, and it switches on or off by itself;
- it doesn't depend on *Enable / Disable*: it works also when locking is disabled.

**Keep Display On (No Screen Saver)** (optional): while the Mac is kept awake, the display also stays on
and the screen saver doesn't start (like `caffeinate -d`). It works only on the power sources you turned on: with just *On Power Adapter*,
the display still turns off on battery (the menu shows a warning then). It works with locking enabled
and disabled:

- with locking **enabled**, MacLocker still locks the Mac when you walk away. Once the screen is
  locked, the display can turn off as usual;
- with locking **disabled**, an unlocked Mac doesn't lock by itself when idle - lock it yourself
  (*Lock Now*) when you leave it.

It also helps MacLocker: a Mac that doesn't sleep keeps listening for your devices, so it can
unlock as soon as you come back.

**Ping** (optional): while the Mac is kept awake, MacLocker sends one ping to the given address every
N seconds (60 by default). Some VPNs drop a connection that has been idle for a while - use an address
inside the VPN (e.g. your office router), so the ping goes through the tunnel. Only changes (answers /
stopped answering) are written to the log.

You can check it with `pmset -g assertions` in Terminal: MacLocker shows up as
*PreventUserIdleSystemSleep* while it keeps the Mac awake.

## Install

Needs macOS 13 or newer and the Xcode Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/marekurbanski/MacLocker.git
cd MacLocker
./install.sh
```

The installer builds the app, signs it with a local certificate (created once, so macOS
remembers the permissions between updates), puts it in `/Applications` and starts it.
`./install.sh --uninstall` removes it again.

### Updates

*Updates ▸ Check Now* in the menu asks GitHub for the newest [release](https://github.com/marekurbanski/MacLocker/releases).
With *Check Automatically* (on by default) MacLocker also checks by itself shortly after it starts and then every hour.
When there is a new version, a window shows what's new. Until you choose something there, the menu bar icon and
*Updates* in the menu blink red:

<p align="center">
  <img src="screenshots/update_menu.png" width="370" alt="MacLocker: a new version is waiting">
  &nbsp;
  <img src="screenshots/update_window.png" width="430" alt="MacLocker: what's new">
</p>

- **Update** - downloads the source code of that release, builds it on your Mac and restarts the app. It is
  signed with the same local certificate, so macOS keeps the permissions, and your settings stay. If
  something goes wrong, the old version stays (the log is `~/Library/Logs/MacLocker-update.log`);
- **Later** - quiet for a day (or until a restart), then it asks again;
- **Don't Notify Me About This Version** - you won't be told about this version again, only about a newer one.
  *Check Now* still shows it. To never be told about any version, turn off *Check Automatically*.

Just closing the window doesn't stop the blinking: it reminds you until you choose.

The check only reads the public release page on GitHub; nothing about you or your settings is sent.

The app in `/Applications` is updated, not the project folder: run `git pull` before you build from it again,
otherwise you would install the older version.

### First run

1. **Bluetooth** - macOS asks whether MacLocker may use Bluetooth. Allow it.
2. **Settings** opens by itself. Click *Add Device…* and hold your watch or phone right next to
   the Mac: it moves to the top of the list with the strongest signal (Apple devices are named after
   a few seconds - "Apple Watch", "iPhone"). Pick it, *Add*, then *Save*.
   - Apple Watch / iPhone: pick the **Bluetooth LE** entry. They can't be used over classic
     Bluetooth (macOS would ask for a pairing code that never shows up on the device).
   - Other devices (Android, headphones): pair them in System Settings > Bluetooth first, then pick
     the **Classic (paired)** entry.
3. Tip: choose *Disable* in the menu while you look for the right levels (next step), so the Mac
   doesn't lock while you walk around, and *Enable* when you're done.
4. **Find the right levels.** Keep the Settings window open and watch *Strongest signal now*
   (it refreshes every 0.5 s while Settings or the menu is open) while you walk away from the Mac. Set *Lock when weaker than* to the value where you want
   it to lock, and *Unlock when stronger than* a few dBm higher.
5. **Unlocking** (optional): enter your Mac login password in Settings, then allow MacLocker in
   System Settings > Privacy & Security > **Accessibility** (needed to type on the lock screen).
6. Turn on **Launch at Login** in the menu.

If the project is in your Documents folder, macOS may also ask once whether MacLocker can
access it (that's where the `.credentials` folder is).

## The menu

| Item | What it does |
|---|---|
| Device lines | Each device with its signal (refreshed every 0.5 s while the menu is open): *near*, *in range*, *away* or *out of range* |
| Enable / Disable | Turns locking and unlocking on and off (e.g. at home); Keep Awake keeps working |
| Lock Now | Locks the screen |
| Keep Awake ▸ | Don't sleep on the power adapter / on battery, keep the display on (no screen saver), and what it does right now |
| Devices ▸ | Turn devices on / off, *Add Device…*, *Remove* |
| Settings… | Devices, signal levels, timing, password, permissions |
| Open Credentials Folder | The `.credentials` folder in Finder |
| Show Log | `~/Library/Logs/MacLocker.log` - when it locked / unlocked and why |
| Updates ▸ | *Check Now*, *Check Automatically*, the version you have |
| Launch at Login, About, Quit | |

The menu stays open when you turn something on or off, so you can change several options at once. After a change it
closes by itself when you don't use the mouse or the keyboard for 10 seconds.

The menu bar icon shows the state: open padlock - device near, closed padlock - away,
crossed-out padlock - disabled.

## Settings and the .credentials folder

Everything is saved in the `.credentials` folder of this project (the installer stores its path in
the app). Git ignores it, so your addresses and password never end up in the repository.

| File | Contents |
|---|---|
| `.credentials/config.json` | Devices (name, Bluetooth MAC address, on / off), lock and unlock levels, timing |
| `.credentials/password` | Your Mac login password - only if you want automatic unlocking |

Both files can be read only by your user (`chmod 600`, folder `700`). You can also edit
`config.json` by hand (quit and start MacLocker again afterwards):

```json
{
  "devices" : [ { "name" : "My phone", "address" : "a4-c3-f0-12-34-56", "enabled" : true, "kind" : "classic" } ],
  "lockRSSI" : -75,
  "unlockRSSI" : -65,
  "lockAfterChecks" : 2,
  "checkInterval" : 3,
  "autoUnlock" : true,
  "unlockOnlyIfLockedByApp" : true,
  "unlockGraceSeconds" : 5,
  "enabled" : true,
  "keepAwakeOnAC" : true,
  "keepAwakeOnBattery" : false,
  "keepDisplayOn" : false,
  "pingHost" : "10.0.0.1",
  "pingInterval" : 60
}
```

## Security

- **Locking is the safe part** - it works without any password and needs no special permissions.
- **Unlocking means your password is stored in a file.** It's readable only by your user, but
  anyone who can read your files (a backup, a synced folder) can read it too. If the project folder
  is synced with iCloud Drive or another cloud, keep that in mind - or leave the password empty
  and use MacLocker only for locking.
- Bluetooth signal can be relayed or amplified by a determined attacker. Treat automatic
  unlocking as a convenience, not as protection against targeted attacks.

## Troubleshooting

- **Device always "out of range"** - check that it has Bluetooth on and that MacLocker is allowed
  in Privacy & Security > Bluetooth. Classic devices must be paired in System Settings > Bluetooth.
  An Apple Watch broadcasts less when it's off the wrist or asleep - raise your wrist to wake it.
- **macOS asks to confirm a pairing code** - the device was added as classic Bluetooth but can't
  pair that way (Apple Watch). Remove it and add it again as *Bluetooth LE*.
- **Locks while you sit at the Mac** - lower *Lock when weaker than* (e.g. from -70 to -80), or
  raise *Lock after* to more checks.
- **Locks again right after you unlock it** (e.g. you left the watch at home) - raise
  *After unlocking: don't lock for*, or choose *Disable* in the menu.
- **Doesn't unlock** - check the password, and that MacLocker is on in Privacy & Security >
  Accessibility. After a reinstall with a new signature remove the old entry and add it again.
- **What happened?** - *Show Log* in the menu.

## History

Version 0.1 (2021) was a Bash script: the device address and the password were written at the top
of the script, it used `blueutil` to read the signal and AppleScript to lock and type the password.
Version 1.0 is a native menu bar app with settings, several devices, two signal levels and an installer.
See [CHANGELOG.md](CHANGELOG.md).

## Author

Marek - [marek@www2.pl](mailto:marek@www2.pl)

Issues and ideas: [github.com/marekurbanski/MacLocker](https://github.com/marekurbanski/MacLocker)

## License

MIT - see [LICENSE](LICENSE).
