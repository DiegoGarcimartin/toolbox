#!/bin/bash
# xcode-janitor: keeps Xcode's simulator and build folders from growing forever.
# Runs daily from launchd. Pass --dry-run to only print what it would do.
#   1. Simulator runtimes: per platform, keep only the newest; delete older ones.
#   2. Simulators of runtimes that are gone: delete.
#   3. Simulators idle IDLE_DAYS: erase (app data back to ~17 MB, the device stays).
#      Custom-named ones (created by scripts/agents) idle DELETE_DAYS: delete.
#   4. DerivedData project folders untouched for DERIVED_DAYS: delete.
#   5. iOS/watchOS DeviceSupport (physical devices): keep only the newest.
set -uo pipefail

IDLE_DAYS=${IDLE_DAYS:-3}
DELETE_DAYS=${DELETE_DAYS:-14}
DERIVED_DAYS=${DERIVED_DAYS:-7}
ERASE_MIN_BYTES=$((200 * 1024 * 1024))
DRY=0; [ "${1:-}" = "--dry-run" ] && DRY=1
DEV="$HOME/Library/Developer"
now=$(date +%s)

log() { echo "$(date '+%F %T') $*"; }
run() { if [ $DRY = 1 ]; then log "DRY: $*"; else log "$*"; "$@" || log "  failed ($?)"; fi; }
age_days() { echo $(( (now - $1) / 86400 )); }

command -v xcrun >/dev/null && command -v jq >/dev/null || { log "xcrun/jq missing; nothing to do"; exit 0; }
before=$(df -k "$HOME" | awk 'NR==2{print $4}')

# 1. Older runtimes (only once the newest of that platform is Ready)
rt=$(xcrun simctl runtime list -j 2>/dev/null || echo '{}')
for plat in $(jq -r '[.[].platformIdentifier] | unique[]' <<<"$rt"); do
  newest=$(jq -r --arg p "$plat" '[.[] | select(.platformIdentifier==$p and .state=="Ready") | .version] | .[]' <<<"$rt" | sort -V | tail -1)
  [ -n "$newest" ] || continue
  jq -r --arg p "$plat" --arg v "$newest" \
    '.[] | select(.platformIdentifier==$p and .version!=$v and .deletable) | "\(.identifier) \(.version)"' <<<"$rt" |
  while read -r id ver; do
    log "runtime $plat $ver is older than $newest"
    run xcrun simctl runtime delete "$id"
  done
done

# 2. Simulators whose runtime no longer exists
run xcrun simctl delete unavailable

# 3. Idle simulators
types=$(xcrun simctl list devicetypes -j | jq '[.devicetypes[] | {(.identifier): .name}] | add')
xcrun simctl list devices -j | jq -c --argjson t "$types" '
  .devices[][] | select(.isAvailable and .state=="Shutdown" and .lastBootedAt != null)
  | {udid, name, size: (.dataPathSize // 0), booted: .lastBootedAt, custom: (.name != $t[.deviceTypeIdentifier])}' |
while read -r d; do
  udid=$(jq -r .udid <<<"$d"); name=$(jq -r .name <<<"$d"); size=$(jq -r .size <<<"$d")
  booted=$(date -j -u -f "%Y-%m-%dT%H:%M:%SZ" "$(jq -r .booted <<<"$d")" +%s 2>/dev/null) || continue
  idle=$(age_days "$booted")
  if [ "$(jq -r .custom <<<"$d")" = true ] && [ "$idle" -ge "$DELETE_DAYS" ]; then
    log "simulator «$name» (custom) idle ${idle}d"; run xcrun simctl delete "$udid"
  elif [ "$idle" -ge "$IDLE_DAYS" ] && [ "$size" -ge "$ERASE_MIN_BYTES" ]; then
    log "simulator «$name» idle ${idle}d, $((size / 1048576)) MB"; run xcrun simctl erase "$udid"
  fi
done

# 4. Stale DerivedData (Xcode rebuilds it on the next build)
for p in "$DEV/Xcode/DerivedData"/*; do
  [ -d "$p" ] || continue
  case "$p" in *.noindex) continue ;; esac
  [ "$(age_days "$(stat -f %m "$p")")" -ge "$DERIVED_DAYS" ] && run rm -rf "$p"
done

# 5. DeviceSupport: symbols copied per OS version of each physical device you plug in
for ds in "$DEV/Xcode/"*DeviceSupport; do
  [ -d "$ds" ] || continue
  ls -t "$ds" | tail -n +2 | while read -r old; do run rm -rf "$ds/$old"; done
done

after=$(df -k "$HOME" | awk 'NR==2{print $4}')
log "done; free space $((before / 1048576)) GB -> $((after / 1048576)) GB"
