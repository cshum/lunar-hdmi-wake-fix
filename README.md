# lunar-hdmi-wake-fix

Fix and safety net for [Lunar](https://lunar.fyi/) DDC/CI brightness and volume control over Apple Silicon HDMI (tested on MacBook Pro M2 Pro + HDMI-only LG UltraFine).

## Root Cause

On Apple Silicon HDMI links, enabling Lunar's built-in wake/responsiveness automation (`detectResponsiveness`, `autoRestartOnFailedDDC`, `delayDDCAfterWake`, `reapplyValuesAfterWake`):
1. Poisons the HDMI DDC/I²C channel ~15s after display wake (channel is alive at `+8s`, then drops when `waitAfterWakeSeconds` triggers).
2. Causes periodic overnight hang dumps (`/tmp/Lunar_*.sample.txt`) and repeated Lunar restarts while the display is asleep.

Disabling those four settings eliminates the post-wake DDC drop on this link (the monitor retains its own backlight across sleep).

## Install (Homebrew — Recommended)

```bash
brew install cshum/tap/lunar-hdmi-wake-fix
lunar-hdmi-wake-fix setup
```

`lunar-hdmi-wake-fix setup` handles the steps Homebrew's sandbox cannot touch during `brew install`:
1. Applies the HDMI-safe Lunar preferences (quits Lunar, writes `defaults`, relaunches).
2. Wires `~/.wakeup` (backing up any existing custom `~/.wakeup`) and starts `sleepwatcher`.
3. Starts the background display-wake watcher (`brew services start lunar-hdmi-wake-fix`).

Pass `--skip-lunar-prefs` to skip modifying/restarting Lunar, or `--skip-sleepwatcher` to skip `sleepwatcher`.

### Install from source (without Homebrew)

```bash
git clone https://github.com/cshum/lunar-hdmi-wake-fix.git ~/Developer/lunar-hdmi-wake-fix
~/Developer/lunar-hdmi-wake-fix/install.sh
```

## Usage

```bash
# Check Lunar prefs, CoreGraphics display state, live DDC brightness/volume, services, and recent logs
lunar-hdmi-wake-fix status

# Run a controlled 15s display standby/wake test
lunar-hdmi-wake-fix test

# Run the recovery ladder immediately
lunar-hdmi-wake-fix repair

# Watch live wake-guard logs
tail -f ~/Library/Logs/lunar-ddc-wake-guard.log
```

## What's Inside

- **`bin/lunar-hdmi-wake-fix`** — CLI entrypoint (`setup`, `status`, `repair`, `test`, `uninstall`).
- **`bin/lunar-ddc-wake-guard.sh`** — Safety-net recovery ladder:
  - Atomic lockdir (`mkdir` + stale-PID cleanup) so `sleepwatcher` and the display watcher never collide.
  - Direct macOS CoreGraphics check (`CGGetOnlineDisplayList` / `CGDisplayIsAsleep` via `/usr/bin/python3`) — never hangs when Lunar is wedged and aborts cleanly if the display goes back to sleep.
  - Wraps every Lunar CLI call in `/usr/bin/timeout 10` (with fallback to `/Applications/Lunar.app/Contents/MacOS/Lunar @` if Lunar's CLI isn't installed); skips straight to `restart_app` (SIGTERM → SIGKILL) on `HANG`.
  - Read-only DDC probes with strict integer validation (`0..100`) and automatic log rotation (500 lines).
- **`bin/lunar-ddc-watch.sh`** — Event-driven display-wake watcher streaming Lunar's `kCGSDisplayDidWake` log lines (covers screen lock/unlock and display sleep/wake). Drops `log stream`'s header and stale pipe-buffered lines (`>10s`), debounces by event timestamp, and spawns the guard asynchronously so the reader never stalls.

## Uninstall

```bash
lunar-hdmi-wake-fix uninstall
brew uninstall lunar-hdmi-wake-fix
```

(To also stop `sleepwatcher`: `brew services stop sleepwatcher`.)

## License

MIT
