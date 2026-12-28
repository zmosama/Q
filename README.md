<img src="docs/icon.png" width="96" alt="">

# Q

A status screen that lives in the MacBook's notch. Click the notch and a thin strip opens with the vital figures and whatever is going on now. Swipe down on it with two fingers and everything opens; swipe up folds it back. Click any card and it grows to show more.

<img src="docs/short.png" width="780" alt="The short panel: CPU, GPU, memory and network in a row, then an upload, a Claude session, the next event and the song playing">

<img src="docs/panel.png" width="780" alt="Q open: CPU, GPU, memory and network cards, the apps using the internet, a file uploading, followed apps and Claude sessions">

**[Download Q.dmg](https://github.com/zmosama/Q/releases/latest/download/Q.dmg)** · Apple silicon, macOS 14 or later · [بالعربي](README.ar.md)

<table><tr>
<td><img src="docs/cpu.png" alt="The CPU card opened: load of each core and the busiest apps"></td>
<td><img src="docs/network.png" alt="The network card opened: connection details and each app's speed"></td>
</tr><tr>
<td><img src="docs/settings.png" alt="Settings: language, visible cards, apps to follow"></td>
<td><img src="docs/arabic.png" alt="The panel in Arabic, right to left"></td>
</tr></table>

- **CPU, GPU and memory**: load, temperature, and the apps using the most
- **Network**: Wi-Fi or cable, download and upload speed, and which apps are using it
- **Uploads**: a real progress bar for a file going up from Chrome, Safari, other browsers, Google Drive, MEGA, `rclone`, `curl` and more
- **Apps**: follow the ones you choose (Final Cut, Premiere, DaVinci, Blender…) and see which are open and working
- **Claude**: what each Claude Code session is doing now, and where
- **Claude limits**: how much of the 5-hour and weekly limits is used
- **Disk and battery**: free space, speed and the apps using the disk; battery health, cycles, and AirPods, mouse or keyboard levels
- **Now playing**: the song or video from any app, with its controls
- **Next event**: from your calendars
- **Settings**: English or Arabic, which cards show, and which notices you get

When something is running, the closed notch shows it at its sides: an upload's percentage, or the speed when something is downloading or uploading. And it tells you for a few seconds when an upload ends, Claude finishes or needs you, or an event is about to start.

To keep a figure beside the notch all the time, open the whole panel, point at its card and click the pin. Up to four fit.

<img src="docs/pinned.png" width="472" alt="The closed notch with network speed, CPU, memory and an upload's progress pinned beside it">

<img src="docs/notice.png" width="364" alt="A notice under the notch: Claude finished">

## Install

1. Open `Q.dmg` and drag Q to Applications.
2. Open Q. The app is not notarized by Apple, so macOS blocks it the first time: go to **System Settings > Privacy & Security** and click **Open Anyway**.

3. macOS asks for location access. That is only to show your Wi-Fi network's name, which macOS keeps behind that permission; Q does not read where you are. Say no and everything else still works. It asks for your calendars too, to show your next event.

Q starts with your Mac. Turn that off with the gear.

## Updates

Q asks GitHub whether a newer version is out when it starts, and once a day after that. When there is one it tells you, and downloads and installs it only when you click **Update**. It installs nothing that is not signed with the same key as the copy you have. You can turn the check off in Settings, where **What's new** shows the latest changes; the whole list is in [CHANGELOG.md](CHANGELOG.md).

Coming from 1.2 or older, install 1.3 yourself this once, the same way as above. macOS asks for location and calendars again that one time, because 1.3 is the first version signed with a lasting key.

<img src="docs/update.png" width="780" alt="Q says a new version is out, with the buttons Not now and Update">

## How it knows

Everything is read on your Mac. The only thing Q contacts is GitHub, when it starts and once a day after, to ask which version is the newest; it sends nothing about you or your Mac.

| | Source |
|---|---|
| CPU, memory | kernel counters; "used" is Activity Monitor's figure |
| GPU | the graphics driver's own statistics |
| Temperature | the SMC's sensors. Checked on an M3 Max; other chips may name theirs differently and show no reading |
| Uploads | how far the app has read into the file, counted only when as many bytes have left the Mac |
| Internet by app | macOS's `nettop`, only while the panel is open |
| Claude | the session files in `~/.claude`. Their format is undocumented and may change |
| Claude limits | Q asks your own Claude Code, which must be signed in (the card has a button for it); the question uses nothing of your plan and Q never sees your sign-in |
| Now playing | macOS's private MediaRemote, asked through `osascript`, only while the panel is open. An update of macOS may break it |

The JAVE card appears only on a Mac with JAVE, the author's own video editor.

## Build

    ./build.sh       # build/Q.app
    ./make-dmg.sh    # build/Q.dmg
    swift test

`Q --selftest <dir>` clicks through every screen and saves a picture of each.

A copy you build yourself is not signed with the key of the releases. On a Mac with no signing identity it is signed without any key: it cannot update itself (the button opens the download page), and macOS asks for its permissions again after each build. `./new-signing-identity.sh` makes a key of your own, kept on your Mac, which `build.sh` then uses and `make-dmg.sh` needs. A copy signed with a key of yours, or with your Apple Development identity, takes updates only from releases signed the same way, so it refuses the official ones.

MIT license.
