# Changelog

What changed in each version of Q. Q shows the latest of it in Settings, under **What's new**. [بالعربي](CHANGELOG.ar.md)

## 1.3.1 — 2026-12-29

### Fixed
- On a small screen the whole panel could run past the bottom edge; it now shrinks to fit
- The pin shows on the cards of the short panel too
- The same file uploaded twice in a row: the second upload could go unseen
- Two files uploading at once without the program saying how far they are: each was given everything the Mac sent, and now they share it
- Claude: a dialog you open yourself, like /model, while Claude is working no longer counts as "waiting for you"
- Network speed could fall to zero for a moment on a very fast connection

## 1.3 — 2026-12-28

### New
- A short panel opens first: a thin strip with the vital figures and only what is going on now. Swipe down on it with two fingers to pull everything out, swipe up to fold it back
- Pin a card's figure beside the closed notch: in the whole panel, point at the card and click the pin
- Q tells you when a new version is out, and installs it when you say so. It asks GitHub when it starts and once a day after, and you can turn that off
- The latest of these changes, in Settings
- Claude Code is found wherever nvm, volta, bun or asdf put it
- Battery temperature on newer versions of macOS

### Fixed
- The open panel held about 300 MB of memory; it now holds about 40
- Closed, Q uses less than half the processor time it did
- Network speed fell to zero for a moment after every 4 GB
- Claude: a session with a background command was shown as still working, a dialog you opened while it was idle counted as "waiting for you", and older versions showed no detail during a long command
- Timers of a working session and of the next event stood still while the panel was open
- Claude limits: old figures were shown as current when Claude Code stopped answering, and an account without plan limits was offered a sign-in
- Uploads: a copy to another disk could show as an upload, a stalled one showed hours left, and "Uploaded" could come minutes before the last bytes had left
- With a VPN on, the network card could name the wrong port; disk speed counted disk images twice
- Arabic: the percent and degree signs sat on the wrong side, and a line beginning with an English name came out of order
- Removing the status line of Q 1.1 could leave a stray comma in Claude Code's settings
- Installed in your own Applications folder, Q never asked for location or started at login

## 1.2 — 2026-12-28

### New
- Claude limits no longer need a terminal: Q asks Claude Code itself, and shows each model's own weekly limit too. If Claude Code is not signed in, the card has a Sign in button
- If you had pressed Connect in 1.1, your own status line is put back the first time 1.2 opens

### Fixed
- An upload that ended while the browser kept the file open stayed at 100% and gave no notice
- Plugging a network adapter in or out could show a false speed for a moment
- Claude Code appeared in the internet list under its version number
- A notice could stay on screen for as long as the pointer was left on it

## 1.1 — 2026-12-28

### New
- Notices under the notch when an upload ends, Claude finishes or needs you, or an event is about to start
- Disk: free space, speed, and the apps using it
- Battery: health, cycles, and the levels of connected Bluetooth devices
- Now playing, from any app, with its controls
- Your next calendar event
- Claude's 5-hour and weekly limits
- A switch in Settings for every card and every notice

## 1.0 — 2026-12-28

### New
- First release: CPU, GPU, memory and network in the notch, upload progress, the apps using the internet, followed apps, and Claude Code sessions
