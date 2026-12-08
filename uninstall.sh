#!/usr/bin/env bash
# Remove symlinks and unload the display-wake LaunchAgent.

set -euo pipefail

UID_NUM="$(id -u)"
PLIST_LABEL="com.cshum.lunar-ddc-watch"
PLIST_DST="$HOME/Library/LaunchAgents/${PLIST_LABEL}.plist"

launchctl bootout "gui/${UID_NUM}/${PLIST_LABEL}" 2>/dev/null || true
rm -f "$PLIST_DST"
echo "Unloaded and removed $PLIST_DST"

for target in \
  "$HOME/.local/bin/lunar-ddc-wake-guard.sh" \
  "$HOME/.local/bin/lunar-ddc-watch.sh" \
  "$HOME/.wakeup"; do
  if [ -L "$target" ]; then
    rm -f "$target"
    echo "Removed symlink: $target"
  fi
done

rm -rf "$HOME/Library/Logs/.lunar-ddc-wake-guard.lock" "$HOME/Library/Logs/.lunar-ddc-watch.last"

echo "Done."
echo "Note: sleepwatcher service and Lunar prefs were left untouched."
echo "  Stop sleepwatcher: brew services stop sleepwatcher"
