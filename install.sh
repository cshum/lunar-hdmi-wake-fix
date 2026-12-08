#!/usr/bin/env bash
# Install and wire up the Lunar HDMI wake fix on macOS.
#
# Usage:
#   ./install.sh                    # Full install (symlinks + launchd + sleepwatcher + Lunar prefs)
#   ./install.sh --skip-lunar-prefs # Update symlinks + LaunchAgent without restarting Lunar

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SKIP_LUNAR_PREFS=0
for arg in "$@"; do
  case "$arg" in
    --skip-lunar-prefs) SKIP_LUNAR_PREFS=1 ;;
    -h|--help)
      echo "Usage: $0 [--skip-lunar-prefs]"
      exit 0
      ;;
    *)
      echo "Unknown option: $arg" >&2
      exit 1
      ;;
  esac
done

UID_NUM="$(id -u)"
PLIST_LABEL="com.cshum.lunar-ddc-watch"
PLIST_DST="$HOME/Library/LaunchAgents/${PLIST_LABEL}.plist"

mkdir -p "$HOME/.local/bin" "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"

chmod +x \
  "$REPO_DIR/bin/lunar-ddc-wake-guard.sh" \
  "$REPO_DIR/bin/lunar-ddc-watch.sh" \
  "$REPO_DIR/hooks/wakeup"

ln -sfn "$REPO_DIR/bin/lunar-ddc-wake-guard.sh" "$HOME/.local/bin/lunar-ddc-wake-guard.sh"
ln -sfn "$REPO_DIR/bin/lunar-ddc-watch.sh" "$HOME/.local/bin/lunar-ddc-watch.sh"
ln -sfn "$REPO_DIR/hooks/wakeup" "$HOME/.wakeup"
echo "Linked scripts -> ~/.local/bin/ and ~/.wakeup"

sed "s|__HOME__|$HOME|g" "$REPO_DIR/launchd/${PLIST_LABEL}.plist.template" >"$PLIST_DST"
plutil -lint "$PLIST_DST" >/dev/null
launchctl bootout "gui/${UID_NUM}/${PLIST_LABEL}" 2>/dev/null || true
sleep 1
launchctl bootstrap "gui/${UID_NUM}" "$PLIST_DST"
echo "Loaded LaunchAgent: $PLIST_LABEL"

if command -v brew >/dev/null 2>&1; then
  if ! brew list sleepwatcher >/dev/null 2>&1; then
    echo "Installing sleepwatcher via Homebrew..."
    brew install sleepwatcher
  fi
  if ! brew services list | awk '$1 == "sleepwatcher" && $2 == "started" { found=1 } END { exit !found }'; then
    brew services start sleepwatcher
    echo "Started brew service: sleepwatcher"
  else
    echo "brew service sleepwatcher already started"
  fi
else
  echo "Warning: Homebrew not found; skipping sleepwatcher setup" >&2
fi

if [ "$SKIP_LUNAR_PREFS" -eq 0 ]; then
  echo "Applying Lunar HDMI wake preferences..."
  osascript -e 'tell application "Lunar" to quit' 2>/dev/null || true
  sleep 3
  pkill -9 -f '/Applications/Lunar.app/Contents/MacOS/Lunar' 2>/dev/null || true
  sleep 1
  defaults write fyi.lunar.Lunar detectResponsiveness   -bool false
  defaults write fyi.lunar.Lunar autoRestartOnFailedDDC -bool false
  defaults write fyi.lunar.Lunar delayDDCAfterWake      -bool false
  defaults write fyi.lunar.Lunar reapplyValuesAfterWake -bool false
  open -a Lunar
  echo "Relaunched Lunar with HDMI-safe wake prefs"
fi

echo "Done. Log: ~/Library/Logs/lunar-ddc-wake-guard.log"
