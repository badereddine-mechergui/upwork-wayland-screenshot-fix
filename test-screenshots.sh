#!/bin/bash
# test-screenshots.sh - Preview exactly what Upwork will capture after the patch.
# Runs the portal capture helper and tells you whether the result is a real
# screenshot or black/blank. Run this any time (no Upwork login needed).
set -uo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUT="/tmp/upwork-snap-preview.jpg"

echo "Capturing a test screenshot via the GNOME portal..."
if DIMS="$("$DIR/upwork-portal-snap" "$OUT" 75)"; then
    python3 - "$OUT" "$DIMS" <<'PY'
import sys
from PIL import Image
im = Image.open(sys.argv[1]).convert('RGB')
c = im.resize((160,160)).getcolors(160*160) or []
real = len(c) > 10
print(f"  file:          {sys.argv[1]}")
print(f"  dimensions:    {sys.argv[2]}")
print(f"  unique colors: {len(c)}")
print(f"  RESULT:        {'REAL SCREENSHOT ✅  (patch will work)' if real else 'BLACK/BLANK ❌'}")
PY
    echo
    echo "Open it to see for yourself:  xdg-open $OUT"
else
    echo "  Capture FAILED. Check that python3 + dbus-next + Pillow are installed" >&2
    echo "  and that you are on a GNOME Wayland session." >&2
    exit 1
fi
