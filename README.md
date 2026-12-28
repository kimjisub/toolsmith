<p align="center">
  <img src="App/Main/Assets.xcassets/AppIcon.appiconset/icon_256x256@2x.png" width="128" height="128" alt="Toolsmith icon">
</p>

<h1 align="center">Toolsmith</h1>

<p align="center">
  The Mac utilities you actually use, in one small native app you put together yourself.<br>
  Switch features on or off, choose what the menu bar shows, add your own.
</p>

<p align="center">
  <b>English</b> · <a href="README.ko.md">한국어</a>
</p>

<p align="center">
  <img src="docs/images/en/panel-monitor.png" width="300" alt="The menu bar panel showing the system monitor">
  <img src="docs/images/en/panel-sound.png" width="520" alt="The menu bar panel showing Sound">
</p>
<p align="center"><sub>The menu bar panel: the system monitor, and Sound with each app's volume, output and effects.</sub></p>

## Why

Utility subscriptions bundle dozens of apps. Some of them almost do what you need; others do far more than you need; all of them cost every month. Toolsmith is the other way round: one app, the features as modules you switch on, and the source to change or extend any of them. A feature that is off does nothing at all: no background work, no permission prompts, no shortcuts, nothing in the menus.

The app speaks English and Korean. It follows your Mac's language, or choose one in Settings → General → Language.

## Features

Every feature is a module you can turn off in Settings → Features.

- **Launcher.** Press <kbd>⌥</kbd> <kbd>Space</kbd> anywhere for a dark glass prompt. Open apps, run any action by name (Korean initial-consonant search works), press <kbd>⌘</kbd> + a number to run a row. Every shortcut can be reassigned.
- **Clipboard history.** <kbd>⌥</kbd> <kbd>V</kbd> opens everything you copied: text, links, images and files, with previews. Search, pin, paste into the app you were in, or add arrows, boxes and text to an image (<kbd>⌘</kbd> <kbd>E</kbd>). Passwords, apps you exclude and copies from your iPhone are never recorded. History stays on your Mac until you clear it or choose a period.
<p align="center">
  <img src="docs/images/en/launcher.png" width="560" alt="The launcher finding window layouts">
</p>
<p align="center"><sub>The launcher: type part of a name in English or Korean, press ↵ or ⌘ + a number.</sub></p>

<p align="center">
  <img src="docs/images/en/clipboard.png" width="820" alt="Clipboard history">
</p>
<p align="center"><sub>Clipboard history (⌥V): what you copied, newest first, with the app it came from.</sub></p>

- **Drop Shelf.** Start dragging anything and a shelf comes out at the edge of the screen. Leave files, folders, text, links and images on it, then drag them where they go; several files dropped together travel as one stack. Files stay where they are (the shelf follows them when they move), Quick Look, Show in Finder, pin and copy are a right click away, and the clipboard goes on the shelf from the launcher. Off until you turn it on.
- **Snippets.** Save messages you write again and again and paste them into the app in use. Put `{name}` in the text and you are asked for the value when you paste.
- **Window snapping.** 18 layouts (halves, thirds, quarters, center, next display, restore) from the launcher or shortcuts.
- **Screen capture and recording.** Area, window, full-screen and scrolling captures, annotation, text recognition, color picker, pixel ruler, MP4 and GIF recording.
- **AI answers.** Type <kbd>.</kbd> in the launcher to ask a question; answers are searched on the web and cite their sources. Uses your own [OpenRouter](https://openrouter.ai) key, kept in the Keychain.
- **System monitor.** CPU, memory, disk, network, battery, temperature and power in the menu bar; per-core load, top apps, power flow, sensors, Wi-Fi/VPN details and history up to 28 days in the panel.
- **Screen time.** How long you spent in each app, by hour and over the week. Recorded only on your Mac, deleted after 90 days.
- **Battery charge limit.** Charge to a limit, then sail on the adapter (no charging, no draining) until the battery falls a few points below it; a lower limit pauses at the level instead of draining. Discharge to the limit and charge to 100% only when you ask. A small administrator helper does the work, on the firmware's own switches or macOS's charge limit.
- **Quick Switches.** Keep the Mac awake for a set time or until you turn it off, change macOS's energy mode (automatic, low power, high power), and black out the screen with the keyboard locked to wipe both; hold <kbd>esc</kbd> to finish. The energy mode is set by the same small helper as the charge limit.
- **Displays.** Each display's size, HiDPI included (also the sizes System Settings hides), refresh rate, rotation, the main display, mirroring, and switching a display off while it stays plugged in. Brightness and contrast of monitors over DDC, also from the keyboard's brightness keys; a monitor that does not answer is dimmed by darkening its picture. Virtual displays for screen sharing, recording at a set size or a Mac without a monitor, and any monitor drawn sharp at any size through a HiDPI virtual display. Off until you turn it on.

### One menu bar panel

Every menu bar item opens the same panel on its feature's page: the monitor, the latest copies, capture actions. Choose which items show, their order, their style (icon, value, graph) and whether they share one slot, with a live preview in Settings → Menu Bar.

<p align="center">
  <img src="docs/images/en/settings-features.png" width="410" alt="Settings, Features">
  <img src="docs/images/en/settings-menu-bar.png" width="410" alt="Settings, Menu Bar">
</p>
<p align="center"><sub>Settings → Features switches whole features on and off; Settings → Menu Bar picks the items, their order and their style.</sub></p>

## Install

Requires **macOS 26 or later** on **Apple silicon**.

With [Homebrew](https://brew.sh):

```sh
brew tap kimjisub/tap
brew trust kimjisub/tap   # Homebrew asks you to trust a third-party tap once
brew install --cask toolsmith
```

Or by hand:

1. Download the latest `Toolsmith-<version>.dmg` from [Releases](https://github.com/kimjisub/toolsmith/releases).
2. Open it and drag **Toolsmith** to Applications.
3. Launch it. A short guide asks for Accessibility (window snapping and pasting) and the optional permissions.

Releases are signed with a Developer ID and notarized by Apple, and update themselves from this repository's releases (Settings → About can turn that off).

## Command line

The app carries a command line tool, `toolsmith`, that does what the app's controls do (the cask links it into your PATH; otherwise it is at `/Applications/Toolsmith.app/Contents/Helpers/toolsmith`). It talks to the running app, starting it if needed, and only as the same user.

```sh
toolsmith status                     # version and the features that run
toolsmith charge status [--json]     # what the battery is doing, limit, helper, other charge apps
toolsmith charge limit 80            # 50-100, or off
toolsmith charge sailing 5           # 2, 5, 10, 15 or 20 points
toolsmith charge discharge on|off
toolsmith charge topup on|off
toolsmith charge helper install --wait
toolsmith charge helper uninstall
toolsmith display list [--json]      # every display: size, refresh rate, rotation, brightness
toolsmith display mode 3 2560x1440@60
toolsmith display brightness main 70
toolsmith display virtual add 1920x1080 --hidpi
toolsmith display scale 3 3200x1800  # draw at any size; off to stop
toolsmith shelf add ~/Downloads/a.pdf b.png   # put files on the drop shelf (one stack)
toolsmith shelf list [--json]
```

`toolsmith <command> --help` lists the rest. Installing the helper still needs one approval from a person in System Settings → General → Login Items: macOS does not let a program give it. Exit codes: 0 done, 1 refused or failed, 2 not understood.

Coding agents driving the tool: [skills/toolsmith-cli/SKILL.md](skills/toolsmith-cli/SKILL.md) covers the commands, the helper's approval step, the limit's semantics, how to check the real state with `pmset`, and the display commands.

## Privacy

- Everything the app records (clipboard history, snippets, screen time, monitor history, settings) stays under `~/Library/Application Support/kim.jisub.toolsmith`, readable only by you.
- Network: your AI questions go to OpenRouter only when you ask; the network details may ask Cloudflare for your public IP (can be turned off); the update check reads this repository's releases. Nothing else leaves your Mac. No analytics.
- The system monitor reads only what macOS allows without administrator rights. The charge-limit helper for older Macs is opt-in and runs only the commands it understands.

## Build from source

```bash
brew install xcodegen
scripts/build.sh --test          # development build + tests
open build/Release/Toolsmith.app
scripts/build.sh --release       # what users get (no development aids)
```

The Xcode project is generated from `project.yml`. Pure logic lives in `App/Kit` with XCTest coverage; the app and its UI in `App/Main`; the charge helper in `App/Helper`.

To distribute your own signed build, change the identity block at the top of `project.yml` (`APP_NAME`, `APP_BUNDLE_ID`, `APP_TEAM_ID`, `APP_UPDATE_REPOSITORY`, `APP_COPYRIGHT`) and pass your signing identity to `scripts/release.sh` (see [docs/release.md](docs/release.md)).

## Add a feature

A feature is one folder and one line in `ModuleRegistry`. The settings page, the shortcuts, the permission list and the menu bar follow from what the module declares. See [CONTRIBUTING.md](CONTRIBUTING.md) for the module guide and the design system.

## Maintainers

Toolsmith is built and maintained by [Jisub Kim](https://github.com/kimjisub) and [Wonjun Lee](https://github.com/workoutplz).

## Contributing

Issues and pull requests are welcome; see [CONTRIBUTING.md](CONTRIBUTING.md). Report security problems privately as described in [SECURITY.md](SECURITY.md).

## License

[MIT](LICENSE) © 2026 Jisub Kim, Wonjun Lee
