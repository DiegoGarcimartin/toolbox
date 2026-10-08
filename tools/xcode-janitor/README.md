# xcode-janitor

Xcode only ever grows. Every simulator you (or a coding agent) boot keeps its installed apps and caches forever, every Xcode update leaves the previous simulator runtime behind, and DerivedData piles up one folder per project and per git worktree. On a Mac where agents build and screenshot iOS apps all day, that went from nothing to 33 GB in a month.

xcode-janitor runs once a day from launchd and keeps only what you are actually testing with.

## What it does

| Step | Rule |
|---|---|
| Simulator runtimes | Per platform, keeps only the newest Ready one. When a new iOS ships, the old runtime goes. |
| Orphan simulators | `simctl delete unavailable`: devices whose runtime no longer exists. |
| Idle simulators | Not booted for 3 days and holding over 200 MB → `simctl erase`: back to ~17 MB, same name and UDID, so scripts that target it keep working. |
| Custom simulators | Name differs from its device type (e.g. «QA iPhone 17 Pro», created by a script or an agent) and not booted for 14 days → deleted. |
| DerivedData | Project folders untouched for 7 days → deleted; Xcode rebuilds them on the next build. |
| DeviceSupport | Symbols copied for each OS version of physical devices you plug in: keeps only the newest. |

Thresholds are environment variables at the top of the script (`IDLE_DAYS`, `DELETE_DAYS`, `DERIVED_DAYS`).

## Install

```bash
./install.sh
```

Requires macOS, Xcode (or its command line tools) and `jq`. Preview without touching anything:

```bash
~/Library/Scripts/xcode-janitor.sh --dry-run
```

Log: `~/Library/Logs/xcode-janitor.log`. The installer prints the uninstall command.

## What it cannot do

- **Never touches a booted simulator.** A run that coincides with a long test session skips that device until the next day.
- **Erasing removes the app installed on the simulator** and its data (logins, local DBs, onboarding state). The next build reinstalls the app; state you set up by hand in the simulator is gone after 3 idle days.
- **Default-named simulators are never deleted**, only erased, because Xcode does not recreate them on its own.
- **Disk freed can be less than `du` reports.** Simulator data is partly APFS clones of the runtime image, so erasing 22 GB of `du` freed about 9 GB of real disk in the first run.
- Does not uninstall old Xcode versions or clean `~/Library/Caches`; those are yours to manage.
