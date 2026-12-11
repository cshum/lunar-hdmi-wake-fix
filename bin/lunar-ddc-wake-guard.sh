#!/bin/bash
# Repair Lunar's DDC channel after a display/system wake.
#
# Safety net for HDMI-only external monitors on Apple Silicon:
# - Uses an atomic lockdir so sleepwatcher (~/.wakeup) and lunar-ddc-watch.sh
#   cannot race or kill each other's Lunar restarts.
# - Uses CoreGraphics (without calling Lunar CLI) to verify an external display
#   is both attached AND awake before probing or escalating.
# - Wraps every Lunar CLI call in timeout; a timeout (HANG) skips straight to
#   restarting Lunar (SIGTERM -> SIGKILL) instead of wasting time on refresh.
# - Reads only; never writes DDC controls here.

set -u
export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"

LOG="$HOME/Library/Logs/lunar-ddc-wake-guard.log"
LOCKDIR="$HOME/Library/Logs/.lunar-ddc-wake-guard.lock"
TARGET="${LUNAR_TARGET:-external}"
SETTLE="${SETTLE:-10}"   # seconds to let the display finish re-negotiating
SOURCE="${SOURCE:-manual}"
TMO=10                   # per-CLI-call ceiling; hitting it = app wedged
MAX_LOG_LINES=500

mkdir -p "$HOME/Library/Logs"

log() {
  printf '%s [%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$SOURCE" "$*" >>"$LOG"
}

rotate_log() {
  if [ -f "$LOG" ]; then
    local lines
    lines="$(wc -l <"$LOG" 2>/dev/null || echo 0)"
    if [ "${lines:-0}" -gt "$MAX_LOG_LINES" ]; then
      tail -n $((MAX_LOG_LINES / 2)) "$LOG" >"$LOG.tmp" 2>/dev/null && mv -f "$LOG.tmp" "$LOG"
    fi
  fi
}

# Locate Lunar CLI or fall back directly to Lunar.app's built-in CLI entrypoint.
if [ -n "${LUNAR_BIN:-}" ] && [ -x "$LUNAR_BIN" ]; then
  LUNAR_CMD=("$LUNAR_BIN")
elif [ -x "$HOME/.local/bin/lunar" ]; then
  LUNAR_CMD=("$HOME/.local/bin/lunar")
elif command -v lunar >/dev/null 2>&1; then
  LUNAR_CMD=("$(command -v lunar)")
elif [ -x "/Applications/Lunar.app/Contents/MacOS/Lunar" ]; then
  LUNAR_CMD=("/Applications/Lunar.app/Contents/MacOS/Lunar" "@")
else
  log "error: Lunar CLI and /Applications/Lunar.app not found"
  exit 1
fi

acquire_lock() {
  if mkdir "$LOCKDIR" 2>/dev/null; then
    printf '%s\n' "$$" >"$LOCKDIR/pid"
    return 0
  fi

  # Check if existing lock owner is stale (dead PID)
  local old_pid=""
  [ -f "$LOCKDIR/pid" ] && old_pid="$(cat "$LOCKDIR/pid" 2>/dev/null || true)"
  if [ -n "$old_pid" ] && kill -0 "$old_pid" 2>/dev/null; then
    return 1
  fi

  # Stale lock: remove and retry once
  rm -rf "$LOCKDIR" 2>/dev/null || true
  if mkdir "$LOCKDIR" 2>/dev/null; then
    printf '%s\n' "$$" >"$LOCKDIR/pid"
    return 0
  fi
  return 1
}

release_lock() {
  local owner=""
  [ -f "$LOCKDIR/pid" ] && owner="$(cat "$LOCKDIR/pid" 2>/dev/null || true)"
  if [ "$owner" = "$$" ]; then
    rm -rf "$LOCKDIR" 2>/dev/null || true
  fi
}

if ! acquire_lock; then
  log "skip: another guard run is already active"
  exit 0
fi
trap release_lock EXIT
rotate_log

lunar_running() {
  pgrep -f '/Applications/Lunar.app/Contents/MacOS/Lunar' >/dev/null 2>&1
}

# Queries macOS CoreGraphics directly (never touches Lunar):
#   "awake"  -> at least one external display is online and awake
#   "asleep" -> external display(s) online, but all are asleep
#   "none"   -> no external display online
external_display_state() {
  /usr/bin/python3 -c '
import ctypes
cg = ctypes.CDLL("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics")
cg.CGGetOnlineDisplayList.argtypes = [ctypes.c_uint32, ctypes.POINTER(ctypes.c_uint32), ctypes.POINTER(ctypes.c_uint32)]
cg.CGDisplayIsBuiltin.argtypes = [ctypes.c_uint32]
cg.CGDisplayIsBuiltin.restype = ctypes.c_bool
cg.CGDisplayIsAsleep.argtypes = [ctypes.c_uint32]
cg.CGDisplayIsAsleep.restype = ctypes.c_bool
buf = (ctypes.c_uint32 * 16)()
cnt = ctypes.c_uint32(0)
if cg.CGGetOnlineDisplayList(16, buf, ctypes.byref(cnt)) != 0:
    print("unknown")
    raise SystemExit(0)
ext = [buf[i] for i in range(cnt.value) if not cg.CGDisplayIsBuiltin(buf[i])]
if not ext:
    print("none")
elif any(not cg.CGDisplayIsAsleep(d) for d in ext):
    print("awake")
else:
    print("asleep")
' 2>/dev/null || printf 'unknown'
}

require_external_awake() {
  local state
  state="$(external_display_state)"
  case "$state" in
    none)
      log "skip: no external display attached"
      exit 0
      ;;
    asleep)
      log "skip: external display is asleep"
      exit 0
      ;;
  esac
}

# Prints integer brightness (0-100), "HANG" on timeout, or nothing on error.
read_brightness() {
  local out rc trimmed
  out="$(/usr/bin/timeout "$TMO" "${LUNAR_CMD[@]}" ddc "$TARGET" BRIGHTNESS read 2>&1)"
  rc=$?
  if [ "$rc" -eq 124 ]; then
    printf 'HANG'
    return 0
  fi
  if [ "$rc" -ne 0 ]; then
    return 0
  fi
  trimmed="$(printf '%s' "$out" | tr -d '[:space:]')"
  case "$trimmed" in
    ''|*[!0-9]*) return 0 ;;
  esac
  if [ "$trimmed" -ge 0 ] && [ "$trimmed" -le 100 ] 2>/dev/null; then
    printf '%s' "$trimmed"
  fi
}

probe() {  # probe [retries] -> value | HANG | empty
  local tries="${1:-1}" v=""
  while [ "$tries" -gt 0 ]; do
    v="$(read_brightness)"
    [ -n "$v" ] && break
    tries=$((tries - 1))
    [ "$tries" -gt 0 ] && sleep 2
  done
  printf '%s' "$v"
}

restart_app() {
  killall Lunar 2>/dev/null || true
  sleep 2
  if lunar_running; then
    log "app ignored SIGTERM (wedged), SIGKILL"
    killall -9 Lunar 2>/dev/null || true
    sleep 2
  fi
  open -a Lunar
  sleep 12
}

sleep "$SETTLE"
require_external_awake

if ! lunar_running; then
  log "Lunar not running, launching"
  open -a Lunar
  sleep 12
  require_external_awake
fi

value="$(probe 1)"
if [ -n "$value" ] && [ "$value" != "HANG" ]; then
  log "ok: channel alive, brightness=$value"
  # Re-check once after 20s to catch any delayed drop.
  sleep 20
  require_external_awake
  value="$(probe 1)"
  if [ -n "$value" ] && [ "$value" != "HANG" ]; then
    log "ok: still alive after 20s, brightness=$value"
    exit 0
  fi
  log "late break: channel died after the initial check"
fi

# If Lunar is wedged (HANG), skip refresh-displays and restart immediately.
if [ "$value" = "HANG" ]; then
  log "app wedged in a DDC wait, restarting Lunar immediately"
else
  # 1. Cheap: refresh display list / restart DDC detection.
  require_external_awake
  /usr/bin/timeout "$TMO" "${LUNAR_CMD[@]}" refresh-displays >/dev/null 2>&1
  sleep 3
  require_external_awake
  value="$(probe 2)"
  if [ -n "$value" ] && [ "$value" != "HANG" ]; then
    log "ok: recovered via refresh-displays, brightness=$value"
    exit 0
  fi
  log "channel still dead after refresh, restarting Lunar"
fi

# 2. Restart the app (invisible apart from the menu-bar icon).
require_external_awake
restart_app
require_external_awake
value="$(probe 2)"
if [ -n "$value" ] && [ "$value" != "HANG" ]; then
  log "ok: recovered after restart, brightness=$value"
  exit 0
fi

# 3. Last resort: force macOS to tear down and re-create the display pipeline.
require_external_awake
log "channel still dead after restart, reconnecting display"
/usr/bin/timeout "$TMO" "${LUNAR_CMD[@]}" disconnect "$TARGET" >/dev/null 2>&1
sleep 4
/usr/bin/timeout "$TMO" "${LUNAR_CMD[@]}" connect "$TARGET" >/dev/null 2>&1
sleep 8

require_external_awake
value="$(probe 2)"
if [ -n "$value" ] && [ "$value" != "HANG" ]; then
  log "ok: recovered via disconnect/connect, brightness=$value"
else
  log "FAIL: DDC still unresponsive (replug the HDMI cable / power-cycle the monitor)"
fi
exit 0
