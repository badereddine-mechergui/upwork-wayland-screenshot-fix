#!/bin/bash
# uninstall-patch.sh - Revert the Upwork screenshot patch.
#   Run with:  sudo ./uninstall-patch.sh
set -euo pipefail

if [ "$(id -u)" -ne 0 ]; then
    echo "Please run with sudo:  sudo ./uninstall-patch.sh" >&2
    exit 1
fi

ASAR="/opt/Upwork/resources/app.asar"
ORIG="${ASAR}.orig"

if pgrep -f '/opt/Upwork/upwork' >/dev/null; then
    echo "Quit Upwork completely first, then re-run." >&2
    exit 1
fi

if [ -f "$ORIG" ]; then
    install -m 0644 "$ORIG" "$ASAR"
    rm -f "$ORIG"
    echo "Restored original app.asar."
else
    echo "No backup ($ORIG) found -- nothing to restore." >&2
fi

rm -f /opt/Upwork/upwork-portal-snap
echo "Removed capture helper. Patch reverted."
