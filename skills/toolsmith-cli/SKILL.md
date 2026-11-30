---
name: toolsmith-cli
description: "Use when driving toolsmith from a terminal or agent: charge limit, helper, status. Verify with pmset."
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

## Give everything back

```sh
toolsmith charge helper uninstall
```

Restores normal charging and macOS's own limit values, then unregisters the helper. Check with `charge helper status` (`notInstalled`) and `pmset -g battlimit`.
