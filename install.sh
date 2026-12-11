#!/usr/bin/env bash
# Direct-clone installer (for users installing without Homebrew).
# Homebrew users should run:
#   brew install cshum/tap/lunar-hdmi-wake-fix && lunar-hdmi-wake-fix setup

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

mkdir -p "$HOME/.local/bin"
chmod +x \
  "$REPO_DIR/bin/lunar-hdmi-wake-fix" \
  "$REPO_DIR/bin/lunar-ddc-wake-guard.sh" \
  "$REPO_DIR/bin/lunar-ddc-watch.sh"

ln -sfn "$REPO_DIR/bin/lunar-hdmi-wake-fix" "$HOME/.local/bin/lunar-hdmi-wake-fix"
ln -sfn "$REPO_DIR/bin/lunar-ddc-wake-guard.sh" "$HOME/.local/bin/lunar-ddc-wake-guard.sh"
ln -sfn "$REPO_DIR/bin/lunar-ddc-watch.sh" "$HOME/.local/bin/lunar-ddc-watch.sh"
echo "Linked CLI and scripts into ~/.local/bin/"

exec "$HOME/.local/bin/lunar-hdmi-wake-fix" setup "$@"
