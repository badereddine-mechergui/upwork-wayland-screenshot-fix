# Upwork Wayland Screenshot Fix

**Make the Upwork desktop time-tracker capture real screenshots on GNOME Wayland.**

On a pure GNOME Wayland session (Ubuntu 26.04, Fedora 43+, and similar), Upwork's
tracker cannot take screenshots. Instead of your screen, your Work Diary shows a
gray *“Upwork Screenshots are not supported on Wayland, please switch to Xorg”*
placeholder — or a black image. Modern GNOME no longer ships an Xorg session to
switch to, so the official advice is a dead end.

This project restores **real, genuine screenshots** by routing Upwork's capture
through the one screen-capture API GNOME actually permits: the **XDG Desktop
Portal**. Nothing is faked — it records your actual screen, exactly what Upwork's
tracker is meant to record — and it is fully reversible.

> **Status:** Verified working end-to-end on Ubuntu 26.04 (GNOME Wayland) with
> Upwork **5.8.0.35** — screenshots captured, uploaded, and visible in the Work
> Diary.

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

The change is one line, keeps a pristine backup, and if capture ever fails Upwork
simply falls back to its original behavior — it never crashes.

## Requirements

- **GNOME on Wayland** (e.g. Ubuntu 26.04, Fedora 43+)
- **Upwork** installed at `/opt/Upwork` (the official `.deb`)
- **`python3`**, **`node`**, and **`npm`**, plus an internet connection the first time

You do **not** need to install the capture libraries by hand. `install-patch.sh`
auto-installs everything it needs — **dbus-next** and **Pillow** for the capture
helper, and **`@electron/asar`** to repack the app.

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

This restores the original, unmodified `app.asar` from the backup.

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

## Troubleshooting

| Symptom | Cause & fix |
|---|---|
| `expected exactly 1 match ... found 0` | Your Upwork version differs from the one this patch targets. Upwork's internal code changed; the patch line in `do-patch.js` needs updating for your version. |
| `test-screenshots.sh` reports black / not real | The portal capture isn't working in your session — confirm you are on **GNOME Wayland** (not X11 or another desktop). |
| Screenshot not in Work Diary yet | The current 10-minute segment hasn't closed/synced. Track continuously (don't restart Upwork mid-segment), wait a few minutes, and hard-refresh the diary. |
| “Upwork is running” | Quit Upwork completely from the tray icon, then re-run the installer. |
| Node.js / npm not found | Install them first: `sudo apt install nodejs npm`, then re-run the installer. |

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

## Project files

| File | Purpose |
|---|---|
| `install-patch.sh` | Installs dependencies, backs up, and applies the patch (run with `sudo`) |
| `uninstall-patch.sh` | Restores the original `app.asar` (run with `sudo`) |
| `do-patch.js` | Repacks `app.asar` with the one-line capture patch |
| `upwork-portal-snap` | Captures the screen via the GNOME Screenshot portal → JPEG |
| `test-screenshots.sh` | Previews a portal capture and reports real-vs-black |

## Disclaimer

This is an **unofficial** workaround, not affiliated with or endorsed by Upwork.
Use it at your own risk and in accordance with Upwork's Terms of Service. The
captured image is your genuine screen — exactly what Upwork's tracker is meant to
record; nothing is faked or altered.

## License

Released under the [MIT License](LICENSE).

© 2026 **Badereddine Mechergui**
