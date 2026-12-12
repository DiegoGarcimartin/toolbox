# agent-worktree-janitor

Claude Code subagents that run with `isolation: "worktree"` get their own git worktree under `<repo>/.claude/worktrees/agent-*`, and the desktop app gives each session one under `<repo>/.claude/worktrees/<name>`. Many of them stay on disk after the subagent is done, each with its own `node_modules` and build output. In one repo that reached 40 GB in two weeks, and nothing ever removes them.

agent-worktree-janitor runs once a day from launchd and does three things.

## What it does

**1. Slims idle worktrees.** After 3 days without activity it deletes the rebuildable folders at the worktree root: `node_modules`, `.next`, `out`, `dist`, `build`, `.turbo`, `.vercel/output`, `.svelte-kit`, `.parcel-cache`, `.seo-card-cache`. A folder goes only if git ignores it, so tracked files and work in progress are never touched. The worktree keeps its original modification time, so slimming does not count as activity.

**2. Empties scratch folders of idle worktrees.** After 10 days without activity it deletes `.local` (where agents leave downloads and run outputs) when git ignores it, even if the worktree is kept for uncommitted changes. Change the list with `SCRATCH_DIRS`. A `.local` that is a symlink is left alone. This came in on 12 December 2026: worktrees kept for their uncommitted changes held 129 GB of `.local` and the disk fell to 4 GB free.

**3. Removes worktrees that hold no work.** A worktree goes only if all of these hold:

- No activity for 10 days: its last commit, its index and the checkout folder are all older than that.
- No uncommitted or untracked changes.
- No commits that are not already on the default branch or on a remote.

Removal uses `git worktree remove` without `--force`, which refuses if anything is left, and keeps the branch. Ignored files inside the worktree (`.local`, caches) go with it, so anything a doc cites from there has to be copied out first. This covers subagent worktrees (`agent-*`) and the session worktrees the desktop app creates (`.claude/worktrees/<name>`): the app never removes those, and in December 2026 they had filled 150 GB.

**4. Warns when the disk is low.** If free space drops under 60 GB it shows a macOS notification and writes the biggest folders under `ROOT` to the log.

Settings are environment variables at the top of the script: `ROOT` (folder holding your repos, default `~/claude`), `IDLE_DAYS` (10), `SLIM_DAYS` (3), `MIN_FREE_GB` (60) and `SLIM_DIRS`.

## Install

```bash
./install.sh
```

Preview without touching anything:

```bash
~/Library/Scripts/agent-worktree-janitor.sh --dry-run
```

Log: `~/Library/Logs/agent-worktree-janitor.log`.

## What it cannot do

- **Worktrees with unmerged commits stay forever.** It cannot tell abandoned work from work in progress, so a subagent branch nobody merged keeps its worktree until you merge or delete the branch. The log names each one it keeps and why.
- Only looks at `ROOT/<repo>/.claude/worktrees/*`; repos nested deeper are not scanned.
- Big data that lives outside worktrees (database snapshots, model caches) is out of scope. The low-disk warning is what catches it.
- macOS only (launchd, BSD `stat`).
