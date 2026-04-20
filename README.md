# 🔧 Antigravity v1.23.2 — FileWatch Infinite Reconnect Loop Fix

> Community fix for the persistent **"Our servers are experiencing high traffic right now"** error introduced in the Antigravity April 14, 2026 update.

## The Problem

After updating to Antigravity **v1.23.2** (build ~April 14-16, 2026), users started experiencing constant "high traffic" errors that interrupt agent processing. This was widely reported on the [Google AI Developer Forum](https://discuss.ai.google.dev/t/high-traffic-agent-terminated-due-to-error/136980) and Reddit.

### Root Cause

The `iPa` function (`reconnectableStream`) in `jetskiAgent/main.js` has a **broken FileWatch stream** that fails to connect but retries **every 1 second, forever, with no backoff and no retry limit**.

Each open Antigravity window runs its own FileWatch loop, meaning:
- **1 window** = ~2 phantom requests/min
- **5 windows** = ~10 phantom requests/min
- **12+ windows** = enough to trigger rate limiting on your account

These phantom reconnection attempts **compete with your actual agent requests** for the same connection quota, causing the "high traffic" error on legitimate operations.

### Evidence from logs

```
[Manager] [FileWatch:undefined] stream error: ConnectError: [unknown] Failed to fetch
[Manager] [FileWatch:undefined] disconnected, retrying in 1000ms...
[Manager] [FileWatch:undefined] connecting...
# ↑ repeats every ~30 seconds, per window, indefinitely
```

## The Fix

This script patches the `iPa` function to add:

| Feature | Before (buggy) | After (fixed) |
|---------|---------------|---------------|
| **Retry delay** | Fixed 1s forever | Exponential backoff: 1s → 2s → 4s → ... → 60s max |
| **Max retries** | ∞ (infinite loop) | 10 consecutive failures, then stops |
| **Jitter** | None | +0~1s random to prevent thundering herd |
| **Reset** | Never | Counter resets on successful connection |
| **Logging** | Generic | Shows attempt number (e.g., `attempt 3/10`) |

## Usage

### 1. Close Antigravity completely

Make sure all windows are closed.

### 2. Run the fix

```powershell
powershell -ExecutionPolicy Bypass -File antigravity-filewatch-fix.ps1
```

### 3. Restart Antigravity

Open Antigravity normally. The fix is applied.

## Restore / Undo

The script automatically creates a backup (`main.js.bak.YYYYMMDD_HHMMSS`). To undo:

```powershell
# Find your backup
Get-ChildItem "$env:LOCALAPPDATA\Programs\Antigravity\resources\app\out\jetskiAgent\*.bak.*"

# Restore it
Copy-Item "path\to\main.js.bak.XXXXXXXX_XXXXXX" "$env:LOCALAPPDATA\Programs\Antigravity\resources\app\out\jetskiAgent\main.js" -Force
```

## ⚠️ Important Notes

- This fix targets **Antigravity v1.23.2** specifically. It may not work on other versions.
- **Auto-updates will overwrite this fix.** You'll need to re-run the script after each update (until Google ships an official fix).
- To prevent auto-updates: add `"update.mode": "none"` to your Antigravity `settings.json`.
- This is a **community workaround**, not an official fix. Use at your own risk.

## Affected Versions

| Version | Status |
|---------|--------|
| Pre-April 14 builds | ✅ Not affected |
| v1.23.2 (April 14-16, 2026) | ❌ Affected — **this fix applies** |
| Future versions | Unknown — check if `iPa` function still has `retryTimeoutMs:s=1e3` with no backoff |

## How to verify the bug exists on your machine

Check the Antigravity logs at:
```
%APPDATA%\Antigravity\logs\<latest-session>\window*\exthost\google.antigravity\Antigravity.log
```

If you see repeated `[FileWatch:undefined] stream error: ConnectError` entries, you're affected.

## Contributing

If you find a similar issue on **macOS** or **Linux**, feel free to adapt the script and submit a PR.

## License

MIT — do whatever you want with it.
