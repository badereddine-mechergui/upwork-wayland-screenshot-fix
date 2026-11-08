# Upwork Wayland Screenshot & Activity Fix

**Make the Upwork desktop time-tracker capture real screenshots *and* count your
real keystrokes/mouse clicks on GNOME Wayland.**

On a pure GNOME Wayland session (Ubuntu 26.04, Fedora 43+, and similar), Upwork's
tracker cannot take screenshots. Instead of your screen, your Work Diary shows a
gray *“Upwork Screenshots are not supported on Wayland, please switch to Xorg”*
placeholder — or a black image. Modern GNOME no longer ships an Xorg session to
switch to, so the official advice is a dead end.

On the same sessions the **keystroke and mouse-click counts are wrong too** — the
tracker reports only a few, no matter how much you type or click. Its built-in
counter uses X11, which on Wayland runs through XWayland and only sees input to
legacy X11 apps; everything you type into native-Wayland apps (modern Firefox,
Chrome, GNOME Terminal, most Electron apps…) is invisible to it.

This project fixes **both**:

- **Real, genuine screenshots** by routing Upwork's capture through the one
  screen-capture API GNOME actually permits: the **XDG Desktop Portal**.
- **Accurate keystroke/click counts** by reading the **kernel input layer**
  (`/dev/input`), below X11/Wayland, so *all* physical input is counted.

Nothing is faked — it records your actual screen and your actual input, exactly
what Upwork's tracker is meant to record — and it is fully reversible.

> **Status:** Verified working end-to-end on Ubuntu 26.04 (GNOME Wayland) with
> Upwork **5.8.0.35** — screenshots captured and uploaded, and keystroke/click
> counts accurate in the Work Diary. A later 5.8.0 build (different minified
> identifiers) is also recognized by `do-patch.js`.

---

## Table of contents

- [Why the usual workarounds fail](#why-the-usual-workarounds-fail)
- [How this works](#how-this-works)
- [Requirements](#requirements)
- [Installation](#installation)
- [Verifying it works](#verifying-it-works)
- [Uninstalling](#uninstalling)
- [Keeping it working](#keeping-it-working-upwork-updates)
- [Troubleshooting](#troubleshooting)
- [How it works in detail](#how-it-works-in-detail)
- [Project files](#project-files)
- [Disclaimer](#disclaimer)
- [License](#license)

---

## Why the usual workarounds fail

Upwork (an Electron app) chooses its screenshot strategy with this check:

```js
isWayland() { return !!process.env.WAYLAND_DISPLAY || "wayland" === process.env.XDG_SESSION_TYPE }
if (utaNative.isWayland()) return screenSnap = {};   // → gray "not supported" placeholder
```

This creates a **catch-22** that no environment-variable trick escapes:

| Approach | Result |
|---|---|
| Spoof `XDG_SESSION_TYPE=x11`, unset `WAYLAND_DISPLAY` | `isWayland()` → false, so Upwork captures under **XWayland**, which on GNOME is **solid black** |
| Leave the Wayland environment intact | `isWayland()` → true, so Upwork draws the **gray placeholder** and never even captures |
| `grim` / a fake `org.gnome.Shell.Screenshot` D-Bus bridge | Upwork never calls that API, and `grim` does not work on GNOME/Mutter |

And modern GNOME has **no Xorg session** to fall back to.

## How this works

GNOME *does* allow silent, unattended screen capture through the **XDG Desktop
Portal** (`org.freedesktop.portal.Screenshot`). This fix makes Upwork use it:

1. A small helper, **`upwork-portal-snap`**, captures the real screen through the
   portal and returns a JPEG.
2. A **single, targeted patch** to Upwork's `app.asar` replaces the Wayland
   dead-end so the tracker calls that helper instead of drawing the placeholder.

For **activity counts**, a small background counter, **`upwork-input-daemon`**,
reads the kernel evdev devices (`/dev/input/event*`) and keeps a running total of
keystrokes and mouse-button clicks. A **second targeted patch** wraps Upwork's
`getInputInfo()` so those accurate totals replace the X11 counts. The daemon runs
only while Upwork is running and reads *counts only* — never keystroke content.

Both patches keep a pristine backup, and if either capture ever fails Upwork
simply falls back to its original behavior — it never crashes.

## Requirements

- **GNOME on Wayland** (e.g. Ubuntu 26.04, Fedora 43+)
- **Upwork** installed at `/opt/Upwork` (the official `.deb`)
- **`python3`**, **`node`**, and **`npm`**, plus an internet connection the first time

You do **not** need to install the capture libraries by hand. `install-patch.sh`
auto-installs everything it needs — **dbus-next** and **Pillow** for the capture
helper, and **`@electron/asar`** to repack the app. The input counter uses only
the Python standard library (no extra packages).

The installer also adds you to the **`input`** group so the counter can read
`/dev/input`. **This takes effect only after your next login** — log out and back
in (or reboot) once after installing. Until then, screenshots already work and
the counts simply stay at Upwork's old (undercounted) behavior; nothing breaks.

## Installation

```bash
# 1. Fully quit Upwork (tray icon → Quit).

# 2. From this folder, run the installer. This one command installs any
#    missing dependencies and then patches Upwork:
sudo ./install-patch.sh

# 3. Launch Upwork normally and start tracking on an hourly contract.
```

That's the whole process — a single command. No launcher script and no
environment variables are needed afterward; just start Upwork the normal way.

## Verifying it works

Preview exactly what will be captured, without logging in:

```bash
./test-screenshots.sh          # should report: REAL SCREENSHOT ✅
```

Check the keystroke/click counter (type and click during its 10-second window):

```bash
./test-input-count.sh          # should report: WORKING ✅
```

If it reports it could not read `/dev/input`, you haven't logged out/in since
installing — do that once so your new `input` group membership takes effect.

Then track for a full **~10-minute segment** on an hourly contract and open your
Work Diary for the correct date and contract. Screenshots appear once the
segment closes and syncs (this can take a few minutes — a hard refresh helps).

Check at any time whether the patch is currently active:

```bash
grep -c 'upwork-snap-' /opt/Upwork/resources/app.asar
# 1 = patched and active   |   0 = not patched (see "Keeping it working")
```

## Uninstalling

```bash
sudo ./uninstall-patch.sh
```

This restores the original, unmodified `app.asar` from the backup and revokes
Upwork's portal screenshot permission.

## Keeping it working (Upwork updates)

A **reboot does not remove the patch** — the change is written to disk and
persists across restarts, shutdowns, and logins.

The **only** thing that removes it is an **Upwork app update**, which overwrites
`/opt/Upwork` with a fresh, unpatched copy. After any update, simply re-run:

```bash
sudo ./install-patch.sh
```

The installer keeps a pristine `app.asar.orig` backup and always patches the
current version, so re-running after an update is safe.

**Reinstalled your OS (or wiped your home folder)?** Re-run the installer too.
Besides patching, it grants Upwork (app id `upwork`) permission to take
screenshots in GNOME's portal permission store
(`~/.local/share/flatpak/db/screenshot`). That grant lives in your home folder,
not in `/opt/Upwork`, so a fresh OS loses it even if Upwork is still patched.

## Troubleshooting

| Symptom | Cause & fix |
|---|---|
| `expected exactly 1 match ... found 0` | Your Upwork version differs from the one this patch targets. Upwork's internal code changed; the patch line in `do-patch.js` needs updating for your version. |
| Work Diary shows the **gray placeholder** (640×480) even though `test-screenshots.sh` reports ✅ | GNOME refused Upwork's screenshot request because app id `upwork` has no permission in the portal permission store (common after reinstalling the OS: the grant lives in your home folder). The test passes because your terminal app has its own grant. Re-run `sudo ./install-patch.sh`, or grant it directly from your desktop session: `gdbus call --session --dest org.freedesktop.impl.portal.PermissionStore --object-path /org/freedesktop/impl/portal/PermissionStore --method org.freedesktop.impl.portal.PermissionStore.SetPermission screenshot true screenshot upwork "['yes']"`. No Upwork restart needed. |
| `test-screenshots.sh` reports black / not real | The portal capture isn't working in your session — confirm you are on **GNOME Wayland** (not X11 or another desktop). |
| Keystroke/click counts still low, or `test-input-count.sh` can't read `/dev/input` | You haven't logged out/in since installing, so the new `input` group membership isn't active yet. Log out and back in (or reboot), then re-check with `./test-input-count.sh`. Confirm membership: `id -nG \| tr ' ' '\n' \| grep -x input`. |
| Mouse clicks low but keystrokes fine, on a laptop | Touchpad **tap-to-click** is synthesized above the kernel layer, so the daemon detects taps itself (short, still touch = one click). If taps are still missed, make sure you're running the current `upwork-input-daemon` (re-run `sudo ./install-patch.sh`) and verify with `./test-input-count.sh` while tapping. |
| Screenshot not in Work Diary yet | The current 10-minute segment hasn't closed/synced. Track continuously (don't restart Upwork mid-segment), wait a few minutes, and hard-refresh the diary. |
| “Upwork is running” | Quit Upwork completely from the tray icon, then re-run the installer. |
| Node.js / npm not found | Install them first: `sudo apt install nodejs npm`, then re-run the installer. A per-user Node (nvm, fnm, volta) is found automatically via your interactive shell even though `sudo` hides it. |

If capture ever fails at runtime (missing dependency, portal hiccup), Upwork
falls back to its original placeholder rather than crashing.

## How it works in detail

- **Backup first.** The installer snapshots the current `app.asar` to
  `app.asar.orig` before making any change, so the original is always recoverable.
- **One-line patch.** `do-patch.js` extracts `app.asar`, replaces the exact line
  where the tracker short-circuits on Wayland, and repacks the archive. It refuses
  to run if the expected line isn't found, so it never corrupts an unknown version.
- **Real capture.** `upwork-portal-snap` calls
  `org.freedesktop.portal.Screenshot` (non-interactive), converts the result to
  JPEG, and hands the tracker a screenshot object in the exact shape Upwork's
  uploader expects (`blob`, `filename`, `width`, `height`).
- **Multi-monitor.** The portal captures the whole desktop — the same behavior as
  Upwork's normal “desktop” snapshot.
- **Accurate activity counts.** `upwork-input-daemon` reads `/dev/input/event*`
  and counts key/button *presses* at the kernel layer, writing running totals to
  a small file. The `getInputInfo()` patch merges those totals in via a
  per-process monotonic accumulator, so the tracker's per-segment deltas are
  always correct and never negative. The daemon is single-instance, is spawned on
  demand by the tracker, and exits shortly after Upwork closes — so it isn't a
  standing background input reader. It stores **only counts**, never keystrokes.
  *Caveat:* touchpad **tap-to-click** is synthesized by libinput above the evdev
  layer, so a tap isn't seen as a click; a physical click is. All keystrokes are
  counted.

## Project files

| File | Purpose |
|---|---|
| `install-patch.sh` | Installs dependencies, backs up, adds you to `input`, grants Upwork the portal screenshot permission, and applies both patches (run with `sudo`) |
| `uninstall-patch.sh` | Restores the original `app.asar` and removes the helpers (run with `sudo`) |
| `do-patch.js` | Repacks `app.asar` with the screenshot + activity-count patches |
| `upwork-portal-snap` | Captures the screen via the GNOME Screenshot portal → JPEG |
| `upwork-input-daemon` | Counts real keystrokes/clicks from `/dev/input` (kernel layer) |
| `test-screenshots.sh` | Previews a portal capture and reports real-vs-black |
| `test-input-count.sh` | Runs the counter for 10 s and reports what it counted |

## Disclaimer

This is an **unofficial** workaround, not affiliated with or endorsed by Upwork.
Use it at your own risk and in accordance with Upwork's Terms of Service. The
captured image is your genuine screen — exactly what Upwork's tracker is meant to
record; nothing is faked or altered.

## License

Released under the [MIT License](LICENSE).

© 2026 **Badereddine Mechergui**
