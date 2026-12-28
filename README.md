<img src="docs/icon.png" width="96" alt="">

# Q

A status screen that lives in the MacBook's notch. Click the notch and it opens. Click any card and it grows to show more.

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
- **Claude limits**: how much of the 5-hour and weekly limits is used (you connect it with one click)
- **Disk and battery**: free space, speed and the apps using the disk; battery health, cycles, and AirPods, mouse or keyboard levels
- **Now playing**: the song or video from any app, with its controls
- **Next event**: from your calendars
- **Settings**: English or Arabic, which cards show, and which notices you get

When something is running, the closed notch shows it at its sides: an upload's percentage, or the speed when something is downloading or uploading. And it tells you for a few seconds when an upload ends, Claude finishes or needs you, or an event is about to start.

<img src="docs/notice.png" width="364" alt="A notice under the notch: Claude finished">

## Install

1. Open `Q.dmg` and drag Q to Applications.
2. Open Q. The app is not notarized by Apple, so macOS blocks it the first time: go to **System Settings > Privacy & Security** and click **Open Anyway**.

3. macOS asks for location access. That is only to show your Wi-Fi network's name, which macOS keeps behind that permission; Q does not read where you are. Say no and everything else still works. It asks for your calendars too, to show your next event.

Q starts with your Mac. Turn that off with the gear.

## How it knows

Everything is read on your Mac, and nothing is sent anywhere.

| | Source |
|---|---|
| CPU, memory | kernel counters; "used" is Activity Monitor's figure |
| GPU | the graphics driver's own statistics |
| Temperature | the SMC's sensors. Checked on an M3 Max; other chips may name theirs differently and show no reading |
| Uploads | how far the app has read into the file, counted only when as many bytes have left the Mac |
| Internet by app | macOS's `nettop`, only while the panel is open |
| Claude | the session files in `~/.claude`. Their format is undocumented and may change |
| Claude limits | Claude Code gives them only to its status line. **Connect** changes that one line in `~/.claude/settings.json` so Q can note the figures and then run your own status line; **Disconnect** puts it back. They update when Claude Code is used in a terminal |
| Now playing | macOS's private MediaRemote, asked through `osascript`, only while the panel is open. An update of macOS may break it |

The JAVE card appears only on a Mac with JAVE, the author's own video editor.

## Build

    ./build.sh       # build/Q.app
    ./make-dmg.sh    # build/Q.dmg
    swift test

`Q --selftest <dir>` clicks through every screen and saves a picture of each.

MIT license.
