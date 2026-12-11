#!/bin/bash
# Event-driven watcher: Lunar logs kCGSDisplayDidWake on every display wake
# (screen lock/unlock, display sleep, system wake) — often several lines within
# ~1s. Parses each line's event timestamp to drop startup headers and any stale
# pipe-buffered lines, debounces by event time, and spawns the wake guard
# asynchronously (protected by the guard's own atomic lock) so the log stream
# reader never stalls.

set -u
export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [ -x "$SCRIPT_DIR/lunar-ddc-wake-guard.sh" ]; then
  GUARD="$SCRIPT_DIR/lunar-ddc-wake-guard.sh"
elif [ -x "$HOME/.local/bin/lunar-ddc-wake-guard.sh" ]; then
  GUARD="$HOME/.local/bin/lunar-ddc-wake-guard.sh"
else
  echo "error: lunar-ddc-wake-guard.sh not found" >&2
  exit 1
fi

LOG="$HOME/Library/Logs/lunar-ddc-wake-guard.log"
STAMP="$HOME/Library/Logs/.lunar-ddc-watch.last"
DEBOUNCE=10  # seconds between distinct wake events
MAX_AGE=10   # drop buffered log lines older than this many seconds

mkdir -p "$HOME/Library/Logs"

/usr/bin/log stream --style compact \
  --predicate 'process == "Lunar" AND eventMessage CONTAINS "kCGSDisplayDidWake"' 2>/dev/null |
while IFS= read -r line; do
  # Ignore log stream header ("Filtering the log data...") and non-event lines
  case "$line" in
    [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]\ *"kCGSDisplayDidWake"*) ;;
    *) continue ;;
  esac

  # Extract leading "YYYY-MM-DD HH:MM:SS" from compact log line
  event_str="${line:0:19}"
  event_ts="$(/bin/date -j -f "%Y-%m-%d %H:%M:%S" "$event_str" "+%s" 2>/dev/null || echo 0)"
  now_ts="$(/bin/date '+%s')"

  # Drop unparseable or stale pipe-buffered lines
  if [ "$event_ts" -le 0 ] || [ $((now_ts - event_ts)) -gt "$MAX_AGE" ]; then
    continue
  fi

  last=0
  [ -f "$STAMP" ] && last="$(cat "$STAMP" 2>/dev/null || echo 0)"
  if [ $((event_ts - last)) -lt "$DEBOUNCE" ]; then
    continue
  fi

  printf '%s' "$event_ts" >"$STAMP"
  printf '%s [watcher] display wake seen\n' "$(/bin/date '+%Y-%m-%d %H:%M:%S')" >>"$LOG"
  SOURCE=watcher SETTLE=6 "$GUARD" </dev/null >/dev/null 2>&1 &
done
