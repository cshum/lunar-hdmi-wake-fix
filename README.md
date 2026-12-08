# lunar-hdmi-wake-fix

Fix and safety net for [Lunar](https://lunar.fyi/) DDC/CI brightness and volume control over Apple Silicon HDMI (tested on MacBook Pro M2 Pro + HDMI-only LG ULTRAFINE).

## Root Cause

On Apple Silicon HDMI links, enabling Lunar's built-in wake/responsiveness automation (`detectResponsiveness`, `autoRestartOnFailedDDC`, `delayDDCAfterWake`, `reapplyValuesAfterWake`):
1. Poisons the HDMI DDC/I²C channel ~15s after display wake (channel is alive at `+8s`, then dies when `waitAfterWakeSeconds` triggers).
2. Causes periodic overnight hang dumps (`/tmp/Lunar_*.sample.txt`) and repeated Lunar restarts while the display is asleep.

Disabling those four settings eliminates the post-wake DDC drop on this link (the monitor retains its own backlight across sleep).

## What This Repo Installs

1. **Lunar preferences** (applied while Lunar is quit):
   - `detectResponsiveness = false`
   - `autoRestartOnFailedDDC = false`
   - `delayDDCAfterWake = false`
   - `reapplyValuesAfterWake = false`
2. **Hardened wake guard** (`bin/lunar-ddc-wake-guard.sh` → `~/.local/bin/lunar-ddc-wake-guard.sh`):
   - Atomic lockdir (`mkdir` + stale-PID recovery) so `sleepwatcher` and the display watcher never race or kill each other's Lunar restarts.
   - Queries macOS CoreGraphics (`CGGetOnlineDisplayList` / `CGDisplayIsAsleep`) directly via `/usr/bin/python3` — works even when Lunar is wedged and aborts cleanly if the external display goes back to sleep.
   - Wraps every Lunar CLI call in `/usr/bin/timeout 10`; jumps straight to `restart_app` (SIGTERM → SIGKILL) on `HANG`.
   - Read-only DDC probes with strict integer validation (`0..100`) and automatic log rotation (500 lines).
3. **Display-wake watcher** (`bin/lunar-ddc-watch.sh` → `~/.local/bin/lunar-ddc-watch.sh` + LaunchAgent `com.cshum.lunar-ddc-watch`):
   - Streams Lunar's `kCGSDisplayDidWake` notifications (covers screen lock/unlock and display sleep/wake).
   - Ignores `log stream`'s startup header, parses embedded event timestamps to discard stale pipe-buffered lines (`>10s`), debounces by event time (`10s`), and runs the wake guard asynchronously so the reader never stalls.
4. **System-wake hook** (`hooks/wakeup` → `~/.wakeup` via Homebrew `sleepwatcher`).

## Install

```bash
./install.sh
```

To re-link scripts and reload the LaunchAgent without restarting Lunar or touching prefs:

```bash
./install.sh --skip-lunar-prefs
```

## Verify & Operate

```bash
# Watch wake events & guard checks
tail -f ~/Library/Logs/lunar-ddc-wake-guard.log

# Check live DDC brightness & volume
timeout 10 ~/.local/bin/lunar ddc external BRIGHTNESS read
timeout 10 ~/.local/bin/lunar ddc external 0x62 read

# Run a controlled display standby/wake test
pmset displaysleepnow; sleep 15; caffeinate -u -t 2

# Manual recovery run
~/.local/bin/lunar-ddc-wake-guard.sh

# Check LaunchAgent status
launchctl print gui/$(id -u)/com.cshum.lunar-ddc-watch | head -8
```

## Uninstall

```bash
./uninstall.sh
```
