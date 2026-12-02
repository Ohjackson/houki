# Houki

**Houki** (ほうき, Japanese for *broom*) is a macOS menu bar app that finds and cleans up developer leftovers on your Mac — git worktrees, iOS simulators and runtimes — and keeps an eye on your free disk space.

[한국어](README.ko.md)

> Screenshot coming soon.
> <!-- ![Houki popover](docs/screenshot.png) -->

## What it does

Every cleanup rule is a **module**. Every module goes through the same four stages:

1. **Scan** – find the items that match its rules.
2. **Plan** – list what would be removed, why, and how much space it frees. Nothing changes in this stage.
3. **Apply** – remove what the plan lists. The plan is computed again right before, and anything whose state changed is skipped.
4. **Log** – record what was removed, when, and how many bytes were freed.

| Module | ID | What it does |
| --- | --- | --- |
| Simulators | `simulators` | Keeps one iPhone, iPad and Apple Watch on the newest runtimes; removes old keepers, stale temporary simulators, unavailable simulators and old runtimes |
| Worktrees | `worktrees` | Removes linked git worktrees that are merged, clean, unused and idle. Branches are kept |
| Disk | `disk` | Warns when free space runs low. Never removes anything |

Every module starts in **preview** mode: Houki only shows its plan until you change the mode.

## Requirements

- macOS 14 or later
- Xcode 16 or later (Swift 6)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) to generate the app project: `brew install xcodegen`

## Install (build from source)

```bash
git clone https://github.com/Ohjackson/houki.git
cd houki

# Command-line tool
swift build -c release
cp .build/release/houki /usr/local/bin/

# Menu bar app
cd App
xcodegen generate
xcodebuild -project Houki.xcodeproj -scheme Houki -configuration Release -derivedDataPath ../build/DerivedData build
cp -R ../build/DerivedData/Build/Products/Release/Houki.app /Applications/
```

The app is not sandboxed because it runs `xcrun simctl`, `git`, `lsof`, `ps` and `du`. It is signed ad hoc; the first time, open it with right-click → **Open**.

On first launch, choose your project folders in the popover or in **Settings → General**. Worktrees are found in git repositories inside those folders (up to two levels deep).

## Menu bar app

- **Icon**: a broom. A dot means there is something to clean; red means the disk is almost full.
- **Popover**: free-space bar, a card per module with **Preview** (the items and the reason for each) and **Clean**, the kept simulators and their runtimes, and recent activity.
- **Settings**: turn modules on or off, choose each module's mode, set the day thresholds, add or remove project folders, edit the do-not-delete lists, launch at login.
- **Schedule**: a full check at launch, once a day and whenever you open the popover. Free disk space is checked every hour because it is cheap and can drop quickly.
- **Notifications**: a new plan sends a notification such as “iOS 27.3 installed → clean 3 old simulators and 8 GB runtime”. In `confirm` mode the notification has a **Clean** button. In `auto` mode you are only told what was cleaned.

## Command line

```text
houki scan  [--module <id>] [--root <path>] [--sizes] [--json]
houki plan  [--module <id>] [--root <path>] [--json] [--verbose]
houki apply [--module <id>] [--root <path>] [--yes]
houki log   [--limit N] [--json]
houki config show | mode <module> <preview|confirm|auto> | add-root <path> | remove-root <path>
```

- `plan` never changes anything. `--verbose` also lists what each module decided to keep and why.
- `apply` shows the plan and asks before cleaning (`--yes` skips the question). Modules in `preview` mode are skipped.
- `--root` adds a project folder for that run only.
- The CLI and the app share the same config and history.

## Module rules

### Simulators (`simulators`)

- **Keepers**: one iPhone, one iPad and one Apple Watch on the newest runtime of each platform, named with a prefix (`Houki iPhone`, `Houki iPad`, `Houki Apple Watch`). The device type is the newest model the runtime supports that matches the rule's name patterns (iPhone: `iPhone N Pro`; iPad: `iPad Pro 13-inch`; Apple Watch: `Apple Watch Ultra`). The watch is paired with the kept iPhone. You can change the rules (`keepers`) or use existing simulators instead (`designatedKeepers`).
- **When a new runtime is installed** (e.g. iOS 27.2 → 27.3):
  1. Create the keepers on the new runtime.
  2. Remove the keepers on the old runtime.
  3. Remove the old runtime (`simctl runtime delete`) once no simulator on it is booted or still needed. Otherwise wait for the next check.
- **Temporary simulators** (anything that is not a keeper and not in the do-not-delete list): removed after staying shut down for `staleDays` (default 1). Last use is the modification time of the simulator's data folder (`~/Library/Developer/CoreSimulator/Devices/<UDID>`) or simctl's `lastUsedAt`, whichever is newer.
- **Unavailable simulators** (their runtime is gone): removed with `simctl delete unavailable`.
- Sizes come from the simulator data folder and `simctl runtime list -j`.

### Worktrees (`worktrees`)

- Looks for git repositories in your project folders (depth 2 by default) and lists their linked worktrees with `git worktree list --porcelain`. Main worktrees are never touched.
- **Base branch**: `main`, then `master` (configurable; any revision works, e.g. `origin/main`).
- A worktree is removed only when **all** of these hold:
  1. **Merged**: its branch is an ancestor of the base branch (`git merge-base --is-ancestor`), or every commit's change is already in it (`git cherry` shows no `+`).
  2. **Clean**: `git status --porcelain` is empty.
  3. **Unused**: no process has its working directory or an open file inside it (one system-wide `lsof` per check).
  4. **Idle**: not modified for `idleDays` (default 1).
- If 1, 3 and 4 hold but there are uncommitted changes, the worktree is shown as **needs review** and is never removed, in any mode.
- Removal runs `git worktree remove` (with `--force` only for clean worktrees that need it, e.g. with submodules), then `git worktree prune`. **Branches are kept.**
- When a simulator's name ends with the same number as the worktree folder (folder `107` ↔ simulator `XX-107`), it is listed as a related simulator. Whether it is removed is decided by the simulator rules.

### Disk (`disk`)

- Reads the free space of the data volume (`volumeAvailableCapacityForImportantUsage`).
- Below `warnBytes` (default 100 GB) is a warning, below `criticalBytes` (default 30 GB) is critical. A notification is sent only when the state gets worse.
- `houki scan --sizes` records folder sizes to `sizes.jsonl` (by default the folders directly inside your home folder and inside each project folder). Once two snapshots are at least 12 hours apart, `houki plan` shows the five folders that grew the most. Measuring a whole home folder can take a minute, so the app does not do this in the background.
- It never removes anything.

## Safety

- Booted simulators and folders used by a process are never removed by any rule.
- While `xcodebuild` is running, simulator cleanup is skipped for that run and the reason is logged.
- A fresh install has every module in `preview` mode. Nothing is removed until you change it.
- Right before applying, the plan is computed again; items whose state changed are skipped.
- Worktrees with uncommitted changes are never removed.
- Everything removed is recorded in `history.jsonl`.
- Tests run against recorded command output only; they never touch real simulators or folders.

## Files

Everything lives in `~/Library/Application Support/Houki/` (override with `HOUKI_HOME`):

| File | Contents |
| --- | --- |
| `config.json` | Settings (created with defaults on first run) |
| `history.jsonl` | One line per executed action: `time`, `module`, `item`, `action`, `bytes`, `result`, `message` |
| `sizes.jsonl` | Folder-size snapshots taken with `houki scan --sizes` |

### `config.json`

Every field is optional; missing fields use the defaults below.

```json
{
  "version": 1,
  "projectRoots": ["~/code"],
  "exclusions": {
    "simulators": ["<UDID>"],
    "paths": ["~/code/important-app-work/keep-me"],
    "runtimes": ["iOS 26.4"]
  },
  "modules": {
    "simulators": {
      "enabled": true,
      "mode": "preview",
      "staleDays": 1,
      "keeperPrefix": "Houki ",
      "designatedKeepers": [],
      "deleteOldRuntimes": true,
      "deleteUnavailable": true,
      "keepers": [
        { "role": "iPhone", "platform": "iOS", "productFamily": "iPhone",
          "preferredDeviceTypes": ["^iPhone \\d+ Pro$", "^iPhone \\d+$"] },
        { "role": "iPad", "platform": "iOS", "productFamily": "iPad",
          "preferredDeviceTypes": ["^iPad Pro 13-inch \\(M\\d+\\)$", "^iPad Pro 13-inch"] },
        { "role": "Apple Watch", "platform": "watchOS", "productFamily": "Apple Watch",
          "preferredDeviceTypes": ["^Apple Watch Ultra", "^Apple Watch Series"], "pairWith": "iPhone" }
      ]
    },
    "worktrees": {
      "enabled": true,
      "mode": "preview",
      "idleDays": 1,
      "baseBranches": ["main", "master"],
      "searchDepth": 2,
      "showRelatedSimulators": true
    },
    "disk": {
      "enabled": true,
      "mode": "preview",
      "warnBytes": 100000000000,
      "criticalBytes": 30000000000,
      "sizeTargets": [],
      "sizeDepth": 1,
      "snapshotIntervalHours": 24,
      "topGrowthCount": 5
    }
  }
}
```

Modes: `preview` (only show the plan), `confirm` (clean when you press Clean or run `houki apply`), `auto` (clean on every scheduled check).

## Project layout

```text
Package.swift            HoukiCore library + houki CLI
Sources/HoukiCore/       Module protocol, the three modules, command runner, config and history
Sources/houki/           CLI
Tests/HoukiCoreTests/    Rule tests with recorded command output
App/                     SwiftUI menu bar app (project.yml for XcodeGen)
```

### Adding a module

Implement `CleanupModule` (`scan`, `plan`, `execute`) and add it to `Houki.builtInModules`. The engine handles re-planning before apply, mode checks and the history log. Run every external command through `CommandRunner` so the rules can be tested with recorded output.

## License

[MIT](LICENSE)
