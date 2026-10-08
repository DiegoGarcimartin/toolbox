# agent-worktree-janitor

Claude Code subagents that run with `isolation: "worktree"` get their own git worktree under `<repo>/.claude/worktrees/agent-*`. Many of them stay on disk after the subagent is done, each with its own `node_modules` and build output. In one repo that reached 40 GB in two weeks, and nothing ever removes them.

agent-worktree-janitor runs once a day from launchd and removes the ones that are idle and hold no work.

## Rule

A worktree goes only if all of these hold:

- No activity for 10 days: its last commit, its index and the checkout folder are all older than that.
- No uncommitted or untracked changes.
- No commits that are not already on the default branch or on a remote.

Removal uses `git worktree remove` without `--force`, which refuses if anything is left, and keeps the branch. The session worktrees the desktop app creates (`.claude/worktrees/<name>`, not `agent-*`) are left to the app.

Settings are environment variables at the top of the script: `ROOT` (folder holding your repos, default `~/claude`) and `IDLE_DAYS` (default 10).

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
- Only looks four levels below `ROOT`; repos nested deeper are not scanned.
- macOS only (launchd, BSD `stat`).
