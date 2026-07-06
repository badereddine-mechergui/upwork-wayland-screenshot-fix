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

# Stop and remove the input-counting daemon + its scratch files.
pkill -f 'upwork-input-daemon' 2>/dev/null || true
rm -f /opt/Upwork/upwork-input-daemon
RUN_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u "${SUDO_USER:-$USER}")}"
rm -f "$RUN_DIR"/upwork-input-count "$RUN_DIR"/upwork-input-count.tmp "$RUN_DIR"/upwork-input-daemon.lock
rm -f /tmp/upwork-input-count /tmp/upwork-input-count.tmp /tmp/upwork-input-daemon.lock

echo "Removed capture helper and input daemon. Patch reverted."
echo "(Your 'input' group membership was left as-is; remove it manually if you"
echo " want:  sudo gpasswd -d \"${SUDO_USER:-\$USER}\" input )"
