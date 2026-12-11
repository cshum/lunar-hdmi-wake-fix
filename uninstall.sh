#!/usr/bin/env bash
# Direct-clone uninstaller.

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [ -x "$REPO_DIR/bin/lunar-hdmi-wake-fix" ]; then
  "$REPO_DIR/bin/lunar-hdmi-wake-fix" uninstall
fi

for target in \
  "$HOME/.local/bin/lunar-hdmi-wake-fix" \
  "$HOME/.local/bin/lunar-ddc-wake-guard.sh" \
  "$HOME/.local/bin/lunar-ddc-watch.sh"; do
  if [ -L "$target" ]; then
    rm -f "$target"
    echo "Removed symlink: $target"
  fi
done
