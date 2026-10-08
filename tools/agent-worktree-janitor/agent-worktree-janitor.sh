#!/bin/bash
# agent-worktree-janitor: removes the git worktrees Claude Code subagents leave
# behind (<repo>/.claude/worktrees/agent-*) once they are idle and hold no work.
# Runs daily from launchd. Pass --dry-run to only print what it would do.
# A worktree is removed only if ALL of these hold:
#   - no activity for IDLE_DAYS (last commit, index and checkout all older)
#   - no uncommitted or untracked changes
#   - no commits that are not already on the default branch or a remote
# Removal is `git worktree remove` without --force, which refuses on any leftover
# change, and the branch is kept, so nothing committed can be lost.
set -uo pipefail

ROOT=${ROOT:-$HOME/claude}
IDLE_DAYS=${IDLE_DAYS:-10}
DRY=0; [ "${1:-}" = "--dry-run" ] && DRY=1
now=$(date +%s)
log() { echo "$(date '+%F %T') $*"; }

find "$ROOT" -maxdepth 4 -type d -path '*/.claude/worktrees/agent-*' -prune 2>/dev/null |
while read -r wt; do
  [ -f "$wt/.git" ] || continue
  gitdir=$(git -C "$wt" rev-parse --absolute-git-dir 2>/dev/null) || continue
  last=$(git -C "$wt" log -1 --format=%ct 2>/dev/null || echo 0)
  for f in "$gitdir/index" "$gitdir/HEAD" "$wt"; do
    [ -e "$f" ] && m=$(stat -f %m "$f") && [ "$m" -gt "$last" ] && last=$m
  done
  idle=$(( (now - last) / 86400 ))
  [ "$idle" -ge "$IDLE_DAYS" ] || continue
  [ -z "$(git -C "$wt" status --porcelain 2>/dev/null)" ] || { log "keep $wt: uncommitted changes"; continue; }
  def=$(git -C "$wt" symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null || echo main)
  unique=$(git -C "$wt" rev-list --count HEAD --not "$def" --remotes 2>/dev/null || echo 1)
  [ "$unique" = 0 ] || { log "keep $wt: $unique commits not on $def or a remote"; continue; }
  size=$(du -sh "$wt" 2>/dev/null | cut -f1)
  if [ $DRY = 1 ]; then log "DRY: remove $wt (idle ${idle}d, $size)"; continue; fi
  main=$(dirname "$(git -C "$wt" rev-parse --path-format=absolute --git-common-dir)")
  git -C "$main" worktree remove "$wt" && log "removed $wt (idle ${idle}d, $size)" || log "git refused $wt"
done
log "done"
