#!/usr/bin/env bash
# ============================================================
# Antigravity v1.23.2 - FileWatch Infinite Reconnect Loop Fix
# Linux Ubuntu Port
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
#   2. Run: chmod +x antigravity-filewatch-fix.sh && ./antigravity-filewatch-fix.sh
#      (Use sudo if installed globally via deb/apt)
#   3. Reopen Antigravity
#
# RESTORE: 
#   The script creates a .bak file. To restore:
#   cp path/to/main.js.bak.* path/to/main.js
#
# Tested on: Antigravity v1.23.2 (build April 14-16, 2026)
# Author: Community fix - Linux port
# ============================================================

set -e

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color

# Find the jetskiAgent main.js in common Linux installation paths
POSSIBLE_PATHS=(
    "/opt/Antigravity/resources/app/out/jetskiAgent/main.js"
    "/opt/antigravity/resources/app/out/jetskiAgent/main.js"
    "$HOME/.local/share/Antigravity/resources/app/out/jetskiAgent/main.js"
    "$HOME/.config/Antigravity/resources/app/out/jetskiAgent/main.js"
    "/usr/lib/antigravity/resources/app/out/jetskiAgent/main.js"
    "/usr/share/antigravity/resources/app/out/jetskiAgent/main.js"
    "/usr/local/antigravity/resources/app/out/jetskiAgent/main.js"
)

JETSKI_PATH=""
for p in "${POSSIBLE_PATHS[@]}"; do
    if [ -f "$p" ]; then
        JETSKI_PATH="$p"
        break
    fi
done

if [ -z "$JETSKI_PATH" ]; then
    echo -e "${RED}ERROR: Cannot find jetskiAgent main.js${NC}"
    echo "Checked the following paths:"
    for p in "${POSSIBLE_PATHS[@]}"; do
        echo "  $p"
    done
    echo ""
    echo "If Antigravity is installed elsewhere, please edit this script to update the path."
    exit 1
fi

# Require root permissions if the file is in a system directory and we don't have write access
if [ ! -w "$JETSKI_PATH" ]; then
    echo -e "${YELLOW}The target file ($JETSKI_PATH) is not writable by the current user.${NC}"
    echo -e "${YELLOW}Please run this script as root or with sudo.${NC}"
    exit 1
fi

# Check if Antigravity is running
if pgrep -i "antigravity" > /dev/null; then
    echo -e "${YELLOW}WARNING: Antigravity is still running.${NC}"
    read -p "Close all Antigravity windows first, then press Enter to continue..."
    if pgrep -i "antigravity" > /dev/null; then
        echo -e "${RED}ERROR: Antigravity is still running. Please close it completely.${NC}"
        exit 1
    fi
fi

# Create backup
TIMESTAMP=$(date +"%Y%m%d_%H%M%S")
BACKUP_PATH="${JETSKI_PATH}.bak.${TIMESTAMP}"
cp "$JETSKI_PATH" "$BACKUP_PATH"
echo -e "${GREEN}Backup created: $BACKUP_PATH${NC}"

# Check if already patched
if grep -q "_maxR=10" "$JETSKI_PATH"; then
    echo -e "${CYAN}This file has already been patched! No changes needed.${NC}"
    rm "$BACKUP_PATH"
    exit 0
fi

echo -e "Reading and patching ${CYAN}$JETSKI_PATH${NC}..."

# Use Python 3 for reliable multi-line string replacement (avoiding Bash escaping chaos)
set +e
python3 - "$JETSKI_PATH" <<'EOF'
import sys

file_path = sys.argv[1]
original = r'''async function iPa(e){let{createStream:t,onMessage:r,abort:n,onDisconnect:a,label:i="[reconnectableStream]",retryTimeoutMs:s=1e3}=e;for(;!n.signal.aborted;){try{console.log(`${i} connecting...`);let o=t(n.signal);for await(let u of o)r(u)}catch(o){if(n.signal.aborted)return;console.error(`${i} stream error:`,o)}a?.(),n.signal.aborted||(console.warn(`${i} disconnected, retrying in ${s}ms...`),await new Promise(o=>setTimeout(o,s)))}}'''

patched = r'''async function iPa(e){let{createStream:t,onMessage:r,abort:n,onDisconnect:a,label:i="[reconnectableStream]",retryTimeoutMs:s=1e3}=e;let _rc=0,_maxR=10,_maxD=6e4;for(;!n.signal.aborted;){try{console.log(`${i} connecting...`);let o=t(n.signal);_rc=0;for await(let u of o)r(u)}catch(o){if(n.signal.aborted)return;_rc++;if(_rc>_maxR){console.error(`${i} max retries (${_maxR}) reached, stopping reconnect loop.`);return}console.error(`${i} stream error (attempt ${_rc}/${_maxR}):`,o)}a?.();if(!n.signal.aborted){let _d=Math.min(s*Math.pow(2,_rc-1),_maxD)+Math.random()*1e3;console.warn(`${i} disconnected, retrying in ${Math.round(_d)}ms (attempt ${_rc}/${_maxR})...`);await new Promise(o=>setTimeout(o,_d))}}}'''

try:
    with open(file_path, "r", encoding="utf-8") as f:
        content = f.read()
        
    if original not in content:
        sys.exit(2)
        
    new_content = content.replace(original, patched)
    
    with open(file_path, "w", encoding="utf-8") as f:
        f.write(new_content)
        
except Exception as e:
    print(f"Error during patching: {e}")
    sys.exit(1)
EOF

RET=$?
set -e

if [ $RET -eq 2 ]; then
    echo -e "${RED}ERROR: Could not find the target code pattern.${NC}"
    echo "This script was built for Antigravity v1.23.2 (April 2026)."
    echo "Your version may be different."
    
    PKG_JSON="$(dirname "$(dirname "$(dirname "$(dirname "$JETSKI_PATH")")")")/package.json"
    if [ -f "$PKG_JSON" ]; then
        if command -v jq >/dev/null 2>&1; then
            VERSION=$(jq -r '.version' "$PKG_JSON")
        else
            VERSION=$(grep '"version"' "$PKG_JSON" | head -n 1 | cut -d '"' -f 4)
        fi
        echo -e "${YELLOW}  Installed version: $VERSION${NC}"
    fi
    rm "$BACKUP_PATH"
    exit 1
elif [ $RET -ne 0 ]; then
    echo -e "${RED}ERROR: Failed to patch file. Restoring backup...${NC}"
    cp "$BACKUP_PATH" "$JETSKI_PATH"
    exit 1
fi

# Verify
if grep -q "_maxR=10" "$JETSKI_PATH"; then
    echo ""
    echo -e "${GREEN}========================================${NC}"
    echo -e "${GREEN}  PATCH APPLIED SUCCESSFULLY!${NC}"
    echo -e "${GREEN}========================================${NC}"
    echo ""
    echo "Changes made to iPa (reconnectableStream):"
    echo "  [+] Exponential backoff: 1s -> 2s -> 4s -> ... -> 60s max"
    echo "  [+] Random jitter: +0~1s to prevent thundering herd"
    echo "  [+] Max 10 consecutive retries (was: infinite)"
    echo "  [+] Counter resets on successful connection"
    echo "  [+] Improved log messages with attempt counter"
    echo ""
    echo -e "${CYAN}Now restart Antigravity to apply the fix.${NC}"
    echo ""
    echo -e "${YELLOW}To UNDO this patch, run:${NC}"
    if [ ! -w "$JETSKI_PATH" ] && [ "$EUID" -ne 0 ]; then
        echo "  sudo cp \"$BACKUP_PATH\" \"$JETSKI_PATH\""
    else
        echo "  cp \"$BACKUP_PATH\" \"$JETSKI_PATH\""
    fi
else
    echo -e "${RED}ERROR: Verification failed. Restoring backup...${NC}"
    cp "$BACKUP_PATH" "$JETSKI_PATH"
    echo "Original file restored."
    exit 1
fi
