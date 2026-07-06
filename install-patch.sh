#!/bin/bash
# install-patch.sh - Patch Upwork so its time-tracker captures real screenshots
# on GNOME Wayland (via the XDG Screenshot portal). Reversible: see uninstall-patch.sh
#
#   Run with:  sudo ./install-patch.sh
#
set -euo pipefail

if [ "$(id -u)" -ne 0 ]; then
    echo "Please run with sudo:  sudo ./install-patch.sh" >&2
    exit 1
fi

RU="${SUDO_USER:-$USER}"
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ASAR="/opt/Upwork/resources/app.asar"
ORIG="${ASAR}.orig"
HELPER_DST="/opt/Upwork/upwork-portal-snap"

[ -f "$ASAR" ] || { echo "Not found: $ASAR (is Upwork installed in /opt/Upwork?)" >&2; exit 1; }

# 1. Upwork must be closed (its files are in use / it may re-cache).
if pgrep -f '/opt/Upwork/upwork' >/dev/null; then
    echo "Upwork is running. Quit it completely (tray icon -> Quit), then re-run." >&2
    exit 1
fi

# 2. The helper runs as YOU (Upwork's process). Make sure its Python deps
#    (dbus-next + Pillow) exist -- auto-installing them if they don't, so this
#    script is the ONLY command a fresh machine needs.
py_has_deps() { sudo -u "$RU" -H python3 -c 'import dbus_next, PIL' 2>/dev/null; }
if ! py_has_deps; then
    echo "Installing capture dependencies (Pillow, dbus-next)..."
    # Prefer distro packages (we're already root); fall back to pip --user.
    if command -v apt-get >/dev/null 2>&1; then
        apt-get install -y python3 python3-pil python3-dbus-next >/dev/null 2>&1 || true
    fi
    if ! py_has_deps; then
        sudo -u "$RU" -H python3 -m pip install --user --break-system-packages \
            dbus-next Pillow >/dev/null 2>&1 || true
    fi
    if ! py_has_deps; then
        echo "Could not install the Python dependencies automatically." >&2
        echo "Install them manually, then re-run:" >&2
        echo "    pip3 install --user --break-system-packages dbus-next Pillow" >&2
        echo "  (or: sudo apt install python3-pil python3-dbus-next)" >&2
        exit 1
    fi
fi

# 2b. Node.js repacks the asar. Make sure it and this repo's @electron/asar dep
#     are present -- auto-running 'npm install' if the module is missing.
if ! command -v node >/dev/null 2>&1 || ! command -v npm >/dev/null 2>&1; then
    echo "Node.js and npm are required to repack app.asar." >&2
    echo "Install them, then re-run:  sudo apt install nodejs npm" >&2
    exit 1
fi
if [ ! -d "$DIR/node_modules/@electron/asar" ]; then
    echo "Installing Node dependency (@electron/asar)..."
    if ! sudo -u "$RU" -H npm --prefix "$DIR" install >/dev/null 2>&1; then
        echo "'npm install' failed. Run it manually in $DIR, then re-run this script." >&2
        exit 1
    fi
fi

# 3. Ensure we have a PRISTINE backup of the CURRENT version.
#    If the installed app.asar is not yet patched (fresh install, or Upwork
#    just auto-updated and overwrote our patch), (re)back it up so we always
#    patch the current version -- never restore a stale one.
if grep -qa 'upwork-snap-' "$ASAR"; then
    # Already patched: keep the existing pristine backup.
    if [ ! -f "$ORIG" ]; then
        echo "app.asar is patched but its backup is missing." >&2
        echo "Reinstall Upwork to get a clean app.asar, then re-run this script." >&2
        exit 1
    fi
    echo "Already patched; reusing backup $ORIG"
else
    # Pristine (fresh install / post-update): snapshot it as the backup.
    cp -a "$ASAR" "$ORIG"
    echo "Backed up current version -> $ORIG"
fi

# 4. Build the patched asar FROM the pristine backup (idempotent), as your user
#    so it uses this project's ./node_modules/@electron/asar and your Node.
BUILD="$(sudo -u "$RU" -H mktemp --tmpdir upwork-patched-XXXXXX.asar)"
trap 'rm -f "$BUILD"' EXIT
echo "Building patched app.asar..."
sudo -u "$RU" -H node "$DIR/do-patch.js" "$ORIG" "$BUILD" "$HELPER_DST"

# 5. Install helper + patched asar.
install -m 0755 "$DIR/upwork-portal-snap" "$HELPER_DST"
install -m 0644 "$BUILD" "$ASAR"

echo
echo "============================================================"
echo " Done. Upwork now captures real screenshots on Wayland."
echo
echo " Launch Upwork NORMALLY (app menu, or just: upwork) -- no"
echo " launcher script or env tricks needed anymore."
echo
echo " Start tracking time on an hourly contract, then check your"
echo " Work Diary. To preview what will be captured, run:"
echo "     ./upwork-portal-snap /tmp/preview.jpg && xdg-open /tmp/preview.jpg"
echo
echo " To undo:  sudo ./uninstall-patch.sh"
echo " NOTE: Upwork app UPDATES overwrite /opt/Upwork -- just re-run"
echo "       this script after any Upwork update."
echo "============================================================"
