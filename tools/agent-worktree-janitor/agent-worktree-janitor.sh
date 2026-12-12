#!/bin/bash
# agent-worktree-janitor: keeps the git worktrees Claude Code leaves under
# <repo>/.claude/worktrees/ (subagent agent-* ones and the desktop app's session
# ones) from filling the disk. Runs daily from launchd. --dry-run only prints.
#
# Four passes:
#  1. Slim: in worktrees idle SLIM_DAYS, delete rebuildable folders at the root
#     (node_modules, .next, out, dist...) but only when git ignores them, so no
#     tracked file or work is touched. The folder's mtime is restored afterwards
#     so slimming never counts as activity.
#  2. Scratch: in worktrees idle IDLE_DAYS, delete git-ignored scratch folders
#     (SCRATCH_DIRS, default .local: agent downloads and run outputs) even when
#     the worktree is kept for uncommitted work. Symlinks are left alone.
#  3. Remove: worktrees idle IDLE_DAYS with no uncommitted/untracked changes and
#     no commits outside the default branch or a remote. `git worktree remove`
#     without --force (refuses on any leftover change); the branch is kept.
#     Ignored files (.local, caches) go with it.
#  4. Alert: if free disk drops under MIN_FREE_GB, a macOS notification and the
#     biggest folders under ROOT in the log.
set -uo pipefail

ROOT=${ROOT:-$HOME/claude}
IDLE_DAYS=${IDLE_DAYS:-10}
SLIM_DAYS=${SLIM_DAYS:-3}
MIN_FREE_GB=${MIN_FREE_GB:-60}
SCRATCH_DIRS=${SCRATCH_DIRS:-".local"}
SLIM_DIRS=${SLIM_DIRS:-"node_modules .next out dist build .turbo .vercel/output .svelte-kit .parcel-cache .seo-card-cache"}
DRY=0; [ "${1:-}" = "--dry-run" ] && DRY=1
now=$(date +%s)
log() { echo "$(date '+%F %T') $*"; }
g() { git --no-optional-locks -C "$wt" "$@"; }   # never rewrite the index

find "$ROOT" -mindepth 4 -maxdepth 4 -type d -path '*/.claude/worktrees/*' -prune 2>/dev/null |
while read -r wt; do
  [ -f "$wt/.git" ] || continue
  gitdir=$(g rev-parse --absolute-git-dir 2>/dev/null) || continue
  last=$(g log -1 --format=%ct 2>/dev/null || echo 0)
  for f in "$gitdir/index" "$gitdir/HEAD" "$wt"; do
    [ -e "$f" ] && m=$(stat -f %m "$f") && [ "$m" -gt "$last" ] && last=$m
  done
  idle=$(( (now - last) / 86400 ))

  # 1. Slim
  if [ "$idle" -ge "$SLIM_DAYS" ]; then
    wtm=$(stat -f %m "$wt")
    for d in $SLIM_DIRS; do
      [ -d "$wt/$d" ] || continue
      g check-ignore -q "$d" || continue
      size=$(du -sh "$wt/$d" 2>/dev/null | cut -f1)
      if [ $DRY = 1 ]; then log "DRY: slim $wt/$d ($size)"; continue; fi
      rm -rf "${wt:?}/$d" && log "slimmed $wt/$d ($size, idle ${idle}d)"
    done
    [ $DRY = 1 ] || touch -m -t "$(date -r "$wtm" +%Y%m%d%H%M.%S)" "$wt"
  fi

  [ "$idle" -ge "$IDLE_DAYS" ] || continue

  # 2. Scratch
  wtm=$(stat -f %m "$wt")
  for d in $SCRATCH_DIRS; do
    [ -d "$wt/$d" ] && [ ! -L "$wt/$d" ] || continue
    g check-ignore -q "$d" || continue
    size=$(du -sh "$wt/$d" 2>/dev/null | cut -f1)
    if [ $DRY = 1 ]; then log "DRY: scratch $wt/$d ($size)"; continue; fi
    rm -rf "${wt:?}/$d" && log "scratched $wt/$d ($size, idle ${idle}d)"
  done
  [ $DRY = 1 ] || touch -m -t "$(date -r "$wtm" +%Y%m%d%H%M.%S)" "$wt"

  # 3. Remove
  [ -z "$(g status --porcelain 2>/dev/null)" ] || { log "keep $wt: uncommitted changes"; continue; }
  def=$(g symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null || echo main)
  unique=$(g rev-list --count HEAD --not "$def" --remotes 2>/dev/null || echo 1)
  [ "$unique" = 0 ] || { log "keep $wt: $unique commits not on $def or a remote"; continue; }
  size=$(du -sh "$wt" 2>/dev/null | cut -f1)
  if [ $DRY = 1 ]; then log "DRY: remove $wt (idle ${idle}d, $size)"; continue; fi
  main=$(dirname "$(g rev-parse --path-format=absolute --git-common-dir)")
  git -C "$main" worktree remove "$wt" && log "removed $wt (idle ${idle}d, $size)" || log "git refused $wt"
done

# 4. Alert
free=$(df -g "$HOME" | awk 'NR==2{print $4}')
if [ "$free" -lt "$MIN_FREE_GB" ]; then
  log "LOW DISK: ${free} GB free (threshold ${MIN_FREE_GB}). Biggest under $ROOT:"
  du -sh -x "$ROOT"/*/ "$ROOT"/*/.claude/worktrees 2>/dev/null | sort -rh | head -8 | sed 's/^/    /'
  [ $DRY = 1 ] || osascript -e "display notification \"Quedan ${free} GB libres. Detalle en ~/Library/Logs/agent-worktree-janitor.log\" with title \"Disco casi lleno\" sound name \"Basso\"" 2>/dev/null
fi
log "done (${free} GB free)"
