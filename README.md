<div align="center">

<img src="docs/assets/icon.png" width="128" alt="Orbit icon" />

# Orbit

**Every Mac utility, in one orbit.**

[![Release](https://img.shields.io/github/v/release/3x-haust/Orbit?sort=semver&style=flat-square&color=ff6b35&label=release)](https://github.com/3x-haust/Orbit/releases)
[![macOS](https://img.shields.io/badge/macOS-15%2B-000000?style=flat-square&logo=apple&logoColor=white)](#requirements)
[![Swift](https://img.shields.io/badge/Swift-6-F05138?style=flat-square&logo=swift&logoColor=white)](https://swift.org)
[![License](https://img.shields.io/badge/license-MIT-white?style=flat-square)](LICENSE)

[**Download**](https://github.com/3x-haust/Orbit/releases) · [Features](#features) · [Build from source](#build-from-source)

**English** · [한국어](README.ko.md)

<br/>

<img src="docs/assets/hero.png" alt="Orbit" width="100%" />

<br/><br/>

<a href="https://github.com/3x-haust/Orbit/raw/main/docs/promo/orbit-promo-16x9-en.mp4">
  <img src="docs/promo/orbit-promo.gif" alt="Orbit launch film" width="100%" />
</a>

<sub><a href="https://github.com/3x-haust/Orbit/raw/main/docs/promo/orbit-promo-16x9-en.mp4">▶︎ Watch the launch film (with sound)</a></sub>

</div>

<br/>

Orbit replaces a dock full of single-purpose menu bar apps with one fast, native app. Screenshots, clipboard history, a launcher, window snapping, translation, menu bar hiding, keep-awake, per-app volume, system monitoring and more — all reachable from one **ring** that opens around your pointer.

Black and white, with a single orange accent. Native SwiftUI + AppKit, no Electron, no accounts, no telemetry.

## Features

<table>
<tr>
<td width="50%"><img src="docs/assets/tile-capture.png" alt="Capture" /></td>
<td width="50%"><img src="docs/assets/tile-windows.png" alt="Windows" /></td>
</tr>
<tr>
<td><img src="docs/assets/tile-menubar.png" alt="Menu Bar" /></td>
<td><img src="docs/assets/tile-translate.png" alt="Translate" /></td>
</tr>
<tr>
<td><img src="docs/assets/tile-sound.png" alt="Sound" /></td>
<td><img src="docs/assets/tile-system.png" alt="System" /></td>
</tr>
<tr>
<td><img src="docs/assets/tile-awake.png" alt="Keep Awake" /></td>
<td><img src="docs/assets/tile-displays.png" alt="Displays" /></td>
</tr>
</table>

### Essentials

| | |
|---|---|
| 🪐 **Orbit Ring** | Hold a shortcut or the middle mouse button — a ring of actions opens around your pointer. 3–12 slots, presets, drag-and-drop editing. |
| 🔍 **Launcher** | ⌥Space. Apps, Orbit commands, open windows, the front app's menu commands, files, calculator, units, currency, clipboard and snippets — all from one search field. |
| 📸 **Capture** | Area, window, full screen, timed and scrolling captures (keeps up with fast scrolls). Selection keys: ⇧ lock ratio, ⌥ from center, Space to move, Tab for presets, R for the last area, and C/S/E/P/T/V/L to pick what happens. Screen recording with click highlights. An editor with arrows, text, blur, pixelate, spotlight, magnifier, ruler and color picker. Live Text and OCR. Pin captures as references with opacity, click-through, text copying and translation controls. |
| 📋 **Clipboard** | Searchable history of text, images, files and colors. Single click pastes. |
| ☑ **To-Dos** | ⌥⇧N adds a local task. ⌥⇧D opens a pinnable list by the pointer. Use ↑/↓ to select, Return to edit and ⌘Return to complete. Manage projects and custom statuses in To-Dos, or search titles, notes, projects, types, statuses and priorities in Launcher. |
| 🪟 **Windows** | Halves, thirds, quarters, center and maximize from the keyboard — aware of Stage Manager and multiple displays. |
| 🌐 **Translate** | Press ⌘C twice in any app. Google, DeepL (your key) or Apple, with automatic language detection. When Google fails, Orbit can use an already installed Apple language pair offline. |
| ✍️ **Snippets** | Type an abbreviation, get the full text. |
| 🔐 **Passwords** | An end-to-end encrypted vault (PBKDF2 + Secret Key, AES-GCM per item), Touch ID, Watchtower and browser import. |

### Utilities

| | |
|---|---|
| 🔊 **Sound** | Per-app volume and EQ, plus a system-wide EQ. |
| 🔳 **Notch** | Arrange music, calendar, and [AI usage](docs/notch-ai-usage.md) widgets on Home. The notch also shows timers, charging, AirPods, HUDs, and a file shelf. |
| 🎵 **Now Playing** | Controls in the notch with album art and a banner when the song changes; pauses music while a video plays. |
| ⌨️ **Input** | Separate scroll directions for the mouse and trackpad, and a keyboard-cleaning lock. |
| ☕️ **Keep Awake** | Sessions by time, until a time or while an app runs — even with the lid closed. |
| ✦ **Menu Bar** | Hides icons for real (no « chevron), brings one back on demand, plus a menu bar calendar. |
| 🔲 **Hot Corners** | Any action on any corner. |
| 🖐 **Gestures** | Three- to five-finger taps, three- and four-finger swipes, TipTap, extra mouse buttons and key combos (even ⌘⌘) run anything: Orbit actions, shortcuts, apps, links, Shortcuts or scripts — everywhere or per app. |
| 🏃 **Runner** | A tiny animated CPU meter in the menu bar. |
| 🙂 **Face Unlock** | Fill in macOS password prompts with your face. |
| 🗂 **Shelf** | A drop zone that grows out of the notch or screen edge. |

### Mac

| | |
|---|---|
| 🧩 **Apps** | Every app in a searchable grid, by category. |
| 📈 **System** | CPU, memory, GPU, disk, network, battery, temperatures and fans — tap any card for a per-process breakdown. |
| 🖥 **Displays** | Brightness and volume for external monitors over DDC, with native-style HUDs. |
| 🔋 **Battery** | Charge limit and sailing mode. |
| 🧹 **Storage** | See what takes space and clean what's safe to clean. Uninstall apps with their leftovers. |
| 🗜 **Archives** | Zip, 7z and more — names stay readable on Windows. Quick Look previews for folders and archives. |
| 🔁 **File Tools** | Drag files and press ⇧: a ring opens under the pointer — drop on a format to convert, or press ⇧ again for tools. Pictures, PDFs, documents, video and audio. Crop, add a background, compress, redact, strip metadata, split and merge PDFs. All on your Mac; originals are never touched. |

## Install

1. Download `Orbit-<version>.dmg` (or the `.zip`) from the [releases page](https://github.com/3x-haust/Orbit/releases).
2. Open it and drag **Orbit** into **Applications**.
3. Launch Orbit. It lives in the menu bar; the setup page walks you through the permissions it needs.

Orbit updates itself from GitHub Releases. You can turn automatic checks and installs on or off in **General › Updates**.

Versions up to 1.7.0 update through 1.7.1 before installing 1.7.2 or later. If automatic installation is off, choose **Check for Updates** and install again after 1.7.1 restarts. If you chose **Later** for 1.7.1, use **General › Updates** to check again. The new app ID is `dev.3xhaust.Orbit`; saved preferences and files are kept. macOS may ask you to allow permissions, archive associations, Quick Look or Keychain access again. If you used **Open at login**, check that switch in **General** after updating and turn it back on if it is off.

> [!NOTE]
> Releases are signed but not notarized. If macOS says it can't verify the developer, right-click Orbit.app › **Open**, or allow it in **System Settings › Privacy & Security**.

### Permissions

| Permission | Used for |
|---|---|
| Accessibility | Window management, shortcuts, the ring, snippets, menu bar |
| Screen Recording | Capture, recording, color picker, menu bar previews |
| Full Disk Access | Hiding menu bar icons for real, storage analysis |
| Camera | Face Unlock (on-device only) |
| Calendars | Events in the menu bar calendar and the notch |
| Notifications | Optional, requested only when you enable an alert for a timed to-do. |
| Bluetooth | AirPods and device notices in the notch |

Orbit has no account, no server and no analytics. To-Dos stores a local SwiftData database in `~/Library/Application Support/Orbit/Todo/`. Orbit does not import, change or sync Apple Reminders. Tasks from the earlier Reminders-based preview remain in Apple Reminders. Translation, optional AI usage checks and updates can contact their respective providers.

### Task board

Open **To-Dos → Board**. The board fills the right pane and defaults to the
current Monday–Sunday week by due date. Use the arrows to change weeks or
**All dates** to include undated tasks. Progress excludes cancelled tasks.
New tasks default to today, or to Monday when viewing another week.

The four main columns stay visible even when empty. Other statuses appear when
they have matching cards. Use **Filter → Show all statuses** to include empty
custom columns, or **Filter → Jump to column** to reach an off-screen status.
Use **+** on a column to create a task there. Drag a card between columns or
use **… → Move to status**. Click a card to edit it. Markdown checklist lines
(`- [ ] Test` and `- [x] Build`) in Notes show a progress bar on the card.

Project selection and search apply to both views. Smart lists apply only to List;
the board includes completed and cancelled tasks. Cards follow the same automatic
ordering as the list, not a manual ordering within a column.

### Quick task entry

New to-dos put the cursor in the title field and default to today without a time or alert. Type and press Return to save. Pick a different date or clear it with × to keep the task undated.

Create a project named **Orbit** in To-Dos → … → Manage Projects. Press ⌥⇧N, enter `明天下午3点修复登录异常 #Orbit !0 /bug` and review the result before pressing Return. The task is due tomorrow at 15:00, with priority P0 and type Bug. Alerts are opt-in. Turn off Smart input to save the literal text.

- Chinese date prefixes include `今天`, `下周一` and `30分钟后`. Use the date picker for other dates.
- Separate suffixes with spaces: `#Project name` for an existing unarchived project, `!0` through `!3` (P0 highest, P2 default), and `/task`, `/bug`, `/feature`, `/opt`, `/docs`, `/research` or `/idea`. Unknown project names stay in the title.
- All To-Dos shows open tasks. Use the status menu to see cancelled tasks. Select an archived project explicitly to see its tasks, or restore it in Manage Projects.

## Requirements

- macOS 15 Sequoia or later (Liquid Glass and Apple Translation need macOS 26)
- Apple silicon or Intel (tested on M-series MacBooks)

## Build from source

```bash
brew install xcodegen
git clone https://github.com/3x-haust/Orbit.git
cd Orbit
xcodegen generate
python3 tools/i18n.py          # merges Korean and Simplified Chinese strings
open Orbit.xcodeproj
```

Set your own team in `project.yml` (`DEVELOPMENT_TEAM` and `CODE_SIGN_IDENTITY`) before building — Orbit's helper (fan control, battery) and Quick Look extension need a real signing identity.

### Notarize a Release app

Build Orbit using the [release instructions](docs/releasing.md). The script discovers the app's embedded code from the bundle, so it works across Orbit releases with different versions, bundle IDs, and helper layouts. It takes a Developer ID Application identity and a [notarytool keychain profile](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow). For distribution, use the Orbit release team's identity because the updater and fan helper verify the team ID.

```bash
mkdir -p dist
python3 tools/dmg/sign-and-notarize.py build-rel/Build/Products/Release/Orbit.app dist/notarized \
  --identity "$SIGN_IDENTITY" --keychain-profile "$NOTARY_PROFILE"
```

The script signs a copy, submits it to Apple, and writes the stapled app to the new output directory after Gatekeeper verification. To distribute a ZIP, package that stapled copy.

### Project layout

```
Orbit/
├── App/            # main window, pages, settings search
├── Core/           # shortcuts, event taps, keep-awake, updater
├── Design/         # palette, components
└── Modules/        # one folder per feature (Capture, Clipboard, MenuBar, …)
FanHelper/          # privileged helper for SMC (fans, charging)
OrbitQuickLook/     # Quick Look extension for folders and archives
NowPlayingAdapter/  # media remote bridge
tools/              # i18n merge, settings index, icon rendering
```

## Contributing

Issues and pull requests are welcome. Please keep the style: native APIs, no heavy dependencies, black and white with orange used sparingly, and every string in English with Korean and Simplified Chinese translations in `tools/i18n/`.

## License

[MIT](LICENSE) © 3x-haust
