---
name: toolsmith-cli
description: "Use when driving toolsmith from a terminal or agent: charge limit, helper, displays (size, refresh, rotation, brightness over DDC, virtual and scaled displays), the drop shelf, status. Verify with pmset and system_profiler."
---

# toolsmith CLI

`toolsmith` is the command line tool inside Toolsmith.app (`Contents/Helpers/toolsmith`; the Homebrew cask `kimjisub/tap/toolsmith` links it into the PATH). It forwards its arguments to the running app over a socket only the same user can reach, starting the app first if needed, so a command does exactly what the same control in the app does. Help and unknown commands are answered without the app.

Check it is there and the app answers:

```sh
command -v toolsmith || ls /Applications/Toolsmith.app/Contents/Helpers/toolsmith
toolsmith status --json        # version and the features that run
```

Output is English and stable; add `--json` anywhere for structured output. Exit codes: 0 done, 1 refused or failed, 2 not understood (usage). Refusals and usage go to standard error.

## Commands

`toolsmith --help`:

| Command | Does |
|---|---|
| `status` | The app's version and which features run |
| `charge …` | Battery charging, see below |
| `display …` | Displays, see [Displays](#displays) |
| `shelf …` | The drop shelf, see [Drop shelf](#drop-shelf) |

`toolsmith charge --help`:

| Command | Does |
|---|---|
| `charge status` | What the battery is doing, the limit, the helper, other charge apps (also plain `charge`) |
| `charge limit <50-100\|off>` | Charge limit; 100 or `off` charges to full |
| `charge sailing <2\|5\|10\|15\|20>` | Points under the limit before charging again |
| `charge discharge on\|off` | Run from the battery down to the limit while plugged in |
| `charge topup on\|off` | Charge to 100% and keep it there until unplugged |
| `charge helper status` | Whether the administrator helper is installed and running |
| `charge helper install [--wait]` | Register (or update) the helper; `--wait` waits up to 10 minutes for approval |
| `charge helper uninstall` | Give charging and macOS's limit back, then remove the helper |

`limit`, `sailing`, `discharge` and `topup` need the helper running; otherwise they exit 1 and say to install it. Each prints the state after the change, the same report as `charge status`.

## The helper

Charging is controlled by a root launchd daemon inside the app. Its state is the `helper` field of `charge status --json`:

- `notInstalled`: run `toolsmith charge helper install`.
- `needsApproval`: registered, but macOS waits for a person to allow it in System Settings → General → Login Items → Allow in the Background → Toolsmith. No program can give this approval. An unattended or remote agent must hand this one step to a human and then re-check `charge helper status`.
- `running`: ready.
- `outdated`: older than the app; `helper install` replaces it.
- `unsupportedMac`, `unsupportedBuild`, `noBattery`, `failed`: nothing to control (see `helperDetail` and `error`).

## Semantics that bite

- **A limit below the current level holds, it does not drain.** On the adapter the battery is paused where it is ("Paused at 80%") and only comes down with use on battery. To bring it down while plugged in, run `toolsmith charge discharge on`. The discharge ends by itself at the limit, and the limit holds from there. `charge limit` prints a `hint:` line (`hint` in JSON) when this applies.
- **Sailing**: after reaching the limit the battery sails on the adapter and charges again only once it falls more than the sailing points below the limit (default 5).
- **topup** lifts the limit until the adapter comes off; it wins over a discharge.
- **Safety floor 15%**: at or below it the battery charges whatever was asked, and a discharge is dropped.
- **macOS's own limit** (System Settings → Battery) offers only 80-100. On Macs whose firmware no longer has the charge controller's keys (macOS 26.7+, 27), the helper's `nativeLimit` method writes macOS's limit directly and can set any value, including targets under 80. Elsewhere the method is `keys`.
- **Settle time**: with `nativeLimit`, macOS applies a new target at its next evaluation; allow about 150 seconds before judging. A target macOS never takes within that window makes the helper stop writing (it reports an error).
- **One charge app at a time.** While another charge app runs (AlDente and the like), toolsmith writes nothing and lists it under `conflicts`. Quit the other app; do not run them side by side.

## Verify the real state

Do not trust a command's exit code alone; read the state back, and independently of toolsmith where possible:

```sh
toolsmith charge status --json   # activity, summary, level, onAdapter, limit, sailing, helper, method, systemLimit, conflicts, error
pmset -g battlimit               # chargeSocLimitSoc = the limit macOS enforces; chargeSocLimitReason
pmset -g batt                    # level, "AC attached", charging / not charging / discharging
```

- `activity`: `charging`, `holding`, `discharging`, `toppingUp`, `onBattery`.
- With `nativeLimit`, `systemLimit` and `chargeSocLimitSoc` should equal the plan's target: the limit while charging or discharging, the current level while holding above it. No entry in `pmset -g battlimit` means no limit (100).
- A battery drawing from the adapter but "not charging" at the limit is holding; a falling level with "AC attached" is a discharge.

## Displays

The Displays feature is off until switched on (Settings → Features). While it is off, `toolsmith display …` exits 1 and says so.

`toolsmith display --help`:

| Command | Does |
|---|---|
| `display list` | Every display: id, name, kind (`builtIn`, `external`, `virtual`), main, size, pixels, refresh rate, rotation, origin, mirroring, scaling, brightness, contrast, volume (also plain `display`) |
| `display modes <display> [--all]` | The sizes a display offers; `*` marks the current one. `--all` adds the low-resolution copies of HiDPI sizes |
| `display mode <display> <W>x<H>[@<Hz>] [--hidpi\|--lowres]` | Set the size; HiDPI when the size has it unless `--lowres`; the current refresh rate when it has it, else the highest |
| `display refresh <display> <Hz>` | Another refresh rate at the current size |
| `display rotate <display> <0\|90\|180\|270>` | Turn the picture (only displays that can turn; virtual ones cannot) |
| `display main <display>` | Make it the main display (menu bar and Dock); the arrangement shifts so it sits at 0,0 |
| `display mirror <display> <other>\|off` | Show the other display's picture on it, or stop |
| `display disable <display>` / `enable <display>` | Switch a display off while it stays plugged in, or on again. For the login session only; the last display stays on |
| `display brightness\|contrast\|volume <display> <0-100>` | Built-in display, a monitor over DDC, or (brightness only) by darkening the picture |
| `display virtual list` / `virtual add <W>x<H> [--hidpi] [--hz 30\|60\|120] [--name <n>]` / `virtual remove <id\|name>` | Virtual displays; kept in the app's settings and plugged in again whenever the feature runs |
| `display scale <display> <W>x<H>\|off` | Draw a monitor at any size, sharp: a HiDPI virtual display of that size is made and the monitor mirrors it |

`<display>` is an id from `display list`, `main`, `builtin`, or part of a name. Ids change when a display is plugged in again; names repeat for identical monitors (`DELL U2725QE`, `DELL U2725QE(1)`), so use ids in scripts and read them from `display list --json` first.

Things that bite:

- **Changes are immediate.** The screen puts a new refresh rate back after 15 seconds unless kept; the command line does not, so a wrong `refresh` can leave a monitor dark until you set it back.
- **DDC levels arrive a few seconds after the feature starts** (and after a monitor is plugged in). Until then an external monitor has no brightness in `display list`; a monitor that never answers gets brightness by darkening its picture (`brightnessMethod: software`), which macOS undoes when the app quits.
- **A monitor may report a level and ignore it.** Monitors without speakers often report a volume; after the first write the value is read back, and when it did not change the command exits 1 and the level is no longer listed.
- **Everything the feature did is undone when it is switched off or the app quits**: virtual and scaling displays are unplugged, displays it switched off come back, darkening is undone. Sizes, refresh rates, rotation, the main display and mirroring are settings of the Mac and stay.
- **Scaling** takes the monitor's place in the arrangement (and the main display's role, if it had it). While scaled, `mode` and `mirror` on that monitor are refused; `scale <display> off` first.

Verify independently:

```sh
toolsmith display list --json
system_profiler SPDisplaysDataType   # "UI Looks like", "Mirror", "Online"; virtual displays appear by name
```

## Drop shelf

The Drop Shelf feature is off until switched on (Settings → Features).

| Command | Does |
|---|---|
| `shelf list` | Entries, newest first: number, title, kind (`files`, `text`, `link`, `image`), pinned, id, and the paths (also plain `shelf`) |
| `shelf add <path>...` | Put files or folders on the shelf; several in one command make one stack. Relative paths are taken from the folder the command runs in |
| `shelf text <text>` | Put a piece of text on the shelf |
| `shelf remove <number\|id>` | Take an entry off (numbers as `shelf list` prints them; they shift as entries come and go, so read them first) |
| `shelf clear [--all]` | Take off everything but pinned entries (`--all`: pinned too) |
| `shelf show` / `shelf hide` | Bring the shelf out at the screen's edge, or put it away |

- The shelf holds references: removing an entry or clearing never touches the files themselves. Images that came without a file, and files received from apps that hand files over by promise (Mail attachments, Photos), live in the shelf's folder and are deleted with their entry.
- Moved and renamed files are followed; deleted files leave the shelf the next time it is read (`shelf list` reads it).
- Adding the same files, text or link again moves the existing entry to the top instead of repeating it.

## Give everything back

```sh
toolsmith charge helper uninstall
```

Restores normal charging and macOS's own limit values, then unregisters the helper. Check with `charge helper status` (`notInstalled`) and `pmset -g battlimit`.

Displays: switch the feature off in Settings → Features (or quit the app). Virtual and scaling displays go away and switched-off displays come back; check with `system_profiler SPDisplaysDataType`.
