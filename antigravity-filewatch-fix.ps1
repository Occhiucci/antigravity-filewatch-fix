# ============================================================
# Antigravity v1.23.2 - FileWatch Infinite Reconnect Loop Fix
# ============================================================
# 
# PROBLEM: The iPa (reconnectableStream) function in jetskiAgent/main.js
# retries every 1 second forever with no backoff and no retry limit.
# This floods the backend with requests and triggers "Our servers are 
# experiencing high traffic" errors that interrupt agent processing.
#
# FIX: Adds exponential backoff (1s->2s->4s->...->60s max), random jitter,
# and a 10-retry consecutive failure limit. Resets on successful connection.
#
# USAGE: 
#   1. Close ALL Antigravity windows
#   2. Run: powershell -ExecutionPolicy Bypass -File antigravity-filewatch-fix.ps1
#   3. Reopen Antigravity
#
# RESTORE: 
#   The script creates a .bak file. To restore:
#   Copy-Item "path\to\main.js.bak.*" "path\to\main.js" -Force
#
# Tested on: Antigravity v1.23.2 (build April 14-16, 2026)
# Author: Community fix - posted on Reddit
# ============================================================

$ErrorActionPreference = "Stop"

# Find the jetskiAgent main.js
$jetskiPath = "$env:LOCALAPPDATA\Programs\Antigravity\resources\app\out\jetskiAgent\main.js"

if (-not (Test-Path $jetskiPath)) {
    Write-Host "ERROR: Cannot find jetskiAgent at:" -ForegroundColor Red
    Write-Host "  $jetskiPath"
    Write-Host ""
    Write-Host "If Antigravity is installed elsewhere, edit the path in this script."
    exit 1
}

# Check if Antigravity is running
$procs = Get-Process -Name "Antigravity" -ErrorAction SilentlyContinue
if ($procs) {
    Write-Host "WARNING: Antigravity is still running ($($procs.Count) processes)." -ForegroundColor Yellow
    Write-Host "Close all Antigravity windows first, then press Enter to continue..."
    Read-Host
    
    $procs = Get-Process -Name "Antigravity" -ErrorAction SilentlyContinue
    if ($procs) {
        Write-Host "ERROR: Antigravity is still running. Please close it completely." -ForegroundColor Red
        exit 1
    }
}

# Create backup
$backupPath = "$jetskiPath.bak.$(Get-Date -Format 'yyyyMMdd_HHmmss')"
Copy-Item $jetskiPath $backupPath
Write-Host "Backup created: $backupPath" -ForegroundColor Green

# Read the file
Write-Host "Reading jetskiAgent/main.js ($([math]::Round((Get-Item $jetskiPath).Length / 1MB, 1)) MB)..."
$content = [System.IO.File]::ReadAllText($jetskiPath)

# Check if already patched
if ($content.Contains('_maxR=10')) {
    Write-Host "This file has already been patched! No changes needed." -ForegroundColor Cyan
    Remove-Item $backupPath  # Remove unnecessary backup
    exit 0
}

# Original buggy code (infinite retry loop, 1s fixed interval, no limit)
$original = 'async function iPa(e){let{createStream:t,onMessage:r,abort:n,onDisconnect:a,label:i="[reconnectableStream]",retryTimeoutMs:s=1e3}=e;for(;!n.signal.aborted;){try{console.log(`${i} connecting...`);let o=t(n.signal);for await(let u of o)r(u)}catch(o){if(n.signal.aborted)return;console.error(`${i} stream error:`,o)}a?.(),n.signal.aborted||(console.warn(`${i} disconnected, retrying in ${s}ms...`),await new Promise(o=>setTimeout(o,s)))}}'

# Patched code with:
# - Exponential backoff (1s, 2s, 4s, 8s, 16s, 32s, 60s cap)
# - Random jitter (0-1s) to prevent thundering herd
# - Max 10 consecutive retries before stopping
# - Retry counter resets on successful connection
$patched = 'async function iPa(e){let{createStream:t,onMessage:r,abort:n,onDisconnect:a,label:i="[reconnectableStream]",retryTimeoutMs:s=1e3}=e;let _rc=0,_maxR=10,_maxD=6e4;for(;!n.signal.aborted;){try{console.log(`${i} connecting...`);let o=t(n.signal);_rc=0;for await(let u of o)r(u)}catch(o){if(n.signal.aborted)return;_rc++;if(_rc>_maxR){console.error(`${i} max retries (${_maxR}) reached, stopping reconnect loop.`);return}console.error(`${i} stream error (attempt ${_rc}/${_maxR}):`,o)}a?.();if(!n.signal.aborted){let _d=Math.min(s*Math.pow(2,_rc-1),_maxD)+Math.random()*1e3;console.warn(`${i} disconnected, retrying in ${Math.round(_d)}ms (attempt ${_rc}/${_maxR})...`);await new Promise(o=>setTimeout(o,_d))}}}'

if (-not $content.Contains($original)) {
    Write-Host "ERROR: Could not find the target code pattern." -ForegroundColor Red
    Write-Host "This script was built for Antigravity v1.23.2 (April 2026)."
    Write-Host "Your version may be different. Check your version:"
    
    $pkgJson = "$env:LOCALAPPDATA\Programs\Antigravity\resources\app\package.json"
    if (Test-Path $pkgJson) {
        $pkg = Get-Content $pkgJson | ConvertFrom-Json
        Write-Host "  Installed version: $($pkg.version)" -ForegroundColor Yellow
    }
    
    # Restore backup since we didn't change anything
    Remove-Item $backupPath
    exit 1
}

# Apply the patch
$newContent = $content.Replace($original, $patched)
[System.IO.File]::WriteAllText($jetskiPath, $newContent)

# Verify
$verify = [System.IO.File]::ReadAllText($jetskiPath)
if ($verify.Contains('_maxR=10')) {
    Write-Host ""
    Write-Host "========================================" -ForegroundColor Green
    Write-Host "  PATCH APPLIED SUCCESSFULLY!" -ForegroundColor Green
    Write-Host "========================================" -ForegroundColor Green
    Write-Host ""
    Write-Host "Changes made to iPa (reconnectableStream):"
    Write-Host "  [+] Exponential backoff: 1s -> 2s -> 4s -> ... -> 60s max"
    Write-Host "  [+] Random jitter: +0~1s to prevent thundering herd"
    Write-Host "  [+] Max 10 consecutive retries (was: infinite)"
    Write-Host "  [+] Counter resets on successful connection"
    Write-Host "  [+] Improved log messages with attempt counter"
    Write-Host ""
    Write-Host "Now restart Antigravity to apply the fix." -ForegroundColor Cyan
    Write-Host ""
    Write-Host "To UNDO this patch, run:" -ForegroundColor Yellow
    Write-Host "  Copy-Item '$backupPath' '$jetskiPath' -Force"
} else {
    Write-Host "ERROR: Verification failed. Restoring backup..." -ForegroundColor Red
    Copy-Item $backupPath $jetskiPath -Force
    Write-Host "Original file restored."
    exit 1
}
