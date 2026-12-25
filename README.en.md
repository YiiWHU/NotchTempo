<p align="center"><img src="docs/images/icon.png" width="88" alt="NotchTempo"></p>
<h1 align="center">NotchTempo</h1>
<p align="center"><strong>Your music. Your Mac. One notch.</strong></p>
<p align="center"><a href="https://github.com/YiiWHU/NotchTempo/releases/latest">Download</a> · <a href="README.md">简体中文</a> · <a href="https://github.com/YiiWHU/NotchTempo/issues">Report a problem</a> · <a href="LICENSE">MITNC-1.0</a></p>

Hover just below the MacBook notch to control Apple Music or QQ Music, reconnect headphones and check CPU, memory and power. Move away to dismiss the panel. On an external display or a Mac without a notch, use the waveform menu bar icon.

**macOS 12 or later · Apple silicon and Intel · Chinese interface**

![Hover, connect headphones, play, skip, inspect CPU cores and dismiss the panel](docs/images/demo.gif)

The animation uses the native test panel with simulated pointer actions, tracks, artwork, audio devices and sensor data.

## Install

1. Download the file ending in `-macOS-universal.zip` from [Releases](https://github.com/YiiWHU/NotchTempo/releases/latest). The standalone app includes its own sampler.
2. Unzip the archive, move `NotchTempo.app` to Applications and launch it. Look for the waveform in the menu bar.
3. Choose **显示面板** to open the panel, **音乐来源** to select the active player and **默认播放器** to choose which app opens when both players have quit.

The binaries are ad hoc signed and have not been notarized by Apple. If macOS blocks the download, you can review and build the source locally. When upgrading from Desk Pulse, quit the old app first. NotchTempo uses a separate bundle ID, so grant permissions and choose your preferences again.

> **System volume** affects all apps using the selected output. NotchTempo leaves the current volume alone at launch. Switching to headphones sets it to **25%**. Switching back to speakers or another adjustable output sets it to **0%**, even with the panel closed. Manual changes persist until the next output transition. Quitting does not undo volume changes.

## Controls

- **Music** — Auto mode prefers the player producing audio. Choose a fixed player from the waveform menu if needed. Click the cover to open the player, or use the previous, play, pause and next buttons. The open panel checks playback each second.
- **Headphones** — Click **连接耳机** to reconnect the last paired Bluetooth headset used for audio. If there is no saved device, the app looks for a recently used paired headset. It never turns on Bluetooth or pairs a new device. Per-app audio routing is available on macOS 14.2 and later when reported by the system.
- **Meters** — Click CPU to see per-core load, available frequencies and the last 28 samples. Green and blue segments show performance and efficiency core contributions to total utilization. Click memory to open Activity Monitor.
- **Appearance** — Toggle **降低背景透明度** for a more opaque backdrop. The panel follows the system appearance. Builds using macOS SDK 26 or later use Liquid Glass on macOS 26 and newer, with a frosted glass fallback.

## Permissions and privacy

| Feature | Access |
| --- | --- |
| Apple Music | Allow NotchTempo to control Music under System Settings → Privacy & Security → Automation. |
| QQ Music | Use **打开设置** on the card or **QQ 音乐控制设置…** in the player menu. Allow control of QQ Music in the system permission panel. Older versions of macOS use Accessibility. A new local build may require renewed permission. |
| Bluetooth | Grant Bluetooth access when prompted during a reconnect attempt. Pair new devices in macOS first. |

QQ Music support was tested with its Chinese UI in version 11.12.0. The visible playback bar takes precedence over a read-only lookup in the local recent-play history. If a skipped track lingers, open the main QQ Music window. Layout and database changes may affect detection.

The app stores preferences and the last headset name and address locally. Apple Music supplies artwork directly. For QQ Music, NotchTempo requests covers from `y.gtimg.cn` using an album identifier. It does not attach account information or playlists. Thumbnails are cached in memory.

## Measurement limits

The panel samples every three seconds. CPU usage uses about 350 ms of active time data. On supported Apple silicon, frequency estimates depend on private IOReport interfaces and may reflect requested speeds under throttling. Memory usage estimates anonymous pages less purgeable pages, plus wired and compressed memory.

On supported MacBooks, plugged-in power uses `SystemLoad`, excluding battery charging and adapter losses. On battery, the reading estimates discharge power from current and voltage. The ring tops out at 50 W while the number can go higher. Missing readings appear as a dash.

## Build and test

Install Xcode or Command Line Tools. The standalone app uses AppKit, WebKit, Core Audio, Bluetooth frameworks, SQLite and a shared Objective-C sampler.

```sh
git clone https://github.com/YiiWHU/NotchTempo.git
cd NotchTempo
bash native-app/build.sh
open NotchTempo.app
```

```sh
bash scripts/test.sh
# Requires a built app and a logged-in graphical session
bash scripts/test.sh --ui
bash scripts/package.sh
(cd dist && shasum -a 256 -c SHA256SUMS.txt)
```

The package script creates three archives and a checksum file in `dist/`. The desktop widget and the native app share [the view](notchtempo.widget/index.jsx) and [sampler](notchtempo.widget/lib/metrics.m).

## Optional desktop widget

Install [Übersicht](https://tracesof.net/uebersicht/), unpack the `-Uebersicht.zip` release and move the entire `notchtempo.widget` directory into **Open Widgets Folder**. Keep its name. Use **Refresh All Widgets** if needed. Configure **Interaction Shortcut** and hold the shortcut to interact with the widget. Grant automation access to Music when prompted.

The widget offers the meters and Apple Music controls. The standalone app adds notch hover, QQ Music, system volume and Bluetooth reconnect.

## Support and license

To uninstall, quit from the waveform menu and remove the app from Applications. For the widget, remove its folder from Übersicht. When [reporting issues](https://github.com/YiiWHU/NotchTempo/issues), include macOS, chip, player and app versions plus steps to reproduce. Redact identifiers and personal playback history.

NotchTempo is source-available under the [MIT + NO CLAUDE License](LICENSE) (`LicenseRef-MITNC-1.0`). Section 2 excludes Anthropic and other defined parties. Retain the notices and exclusions when redistributing. The full license governs, including the provision for independent users in section 2(c).

See the [Chinese guide](README.md) for technical references and acknowledgements.
