#!/bin/bash
# test-input-count.sh - Verify the kernel-level keystroke/click counter works.
# Runs the input daemon for ~10 s while you type and click, then reports what it
# counted. No Upwork login needed. Run this any time.
set -uo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# Prefer the installed daemon; fall back to the one in this repo.
DAEMON="/opt/Upwork/upwork-input-daemon"
[ -x "$DAEMON" ] || DAEMON="$DIR/upwork-input-daemon"
# Same location the patched tracker looks in: per-user runtime dir, else /tmp.
CF="${XDG_RUNTIME_DIR:-/tmp}/upwork-input-count"

rm -f "$CF" "$CF.tmp" "${XDG_RUNTIME_DIR:-/tmp}/upwork-input-daemon.lock"
echo "Counting for 10 seconds -- TYPE SOME KEYS and CLICK THE MOUSE now..."
"$DAEMON" "$CF" --test
echo

if [ -f "$CF" ]; then
    python3 - "$CF" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
kb, mouse = int(d.get('kb', 0)), int(d.get('mouse', 0))
print(f"  keystrokes counted:   {kb}")
print(f"  mouse clicks counted: {mouse}")
ok = (kb + mouse) > 0
print(f"  RESULT:               {'WORKING ✅  (real input counted)' if ok else 'ran, but saw NO input ❌'}")
if not ok:
    print("  If you did type/click, something is off -- re-run and press keys during the 10 s.")
PY
else
    echo "  No count file was written -- the daemon could not read /dev/input/event*."
    echo "  You are almost certainly not in the 'input' group yet in THIS session."
    echo "  Fix: log out and back in (or reboot) once, then re-run this test."
    echo "  Check membership with:   id -nG | tr ' ' '\\n' | grep -x input"
    exit 1
fi
