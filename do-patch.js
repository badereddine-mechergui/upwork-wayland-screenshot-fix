#!/usr/bin/env node
/*
 * do-patch.js <source-app.asar> <dest-app.asar> <helper-abs-path> <daemon-abs-path>
 *
 * Extracts the Upwork app.asar and applies two surgical patches to out/main/main.js:
 *
 *   1. Screenshots: replaces the single line where the tracker bails out on
 *      Wayland (drawing the gray "not supported" placeholder) so it instead
 *      captures the real screen via <helper-abs-path> (the XDG Screenshot portal).
 *
 *   2. Activity counts: wraps UTANative.getInputInfo() so keyboard/mouse counts
 *      come from <daemon-abs-path>, a kernel-level evdev counter, instead of the
 *      built-in X11/XInput2 counter that on Wayland only sees XWayland apps and
 *      therefore massively undercounts. Falls back to the native counts if the
 *      daemon has no data yet, so it never crashes or reports a bogus zero.
 *
 * Then repacks to <dest-app.asar>. Idempotent when run from a clean (.orig) source.
 */
const path = require('path');
const os = require('os');
const fs = require('fs');
const asar = require('@electron/asar');

const [, , SRC, DEST, HELPER, DAEMON] = process.argv;
if (!SRC || !DEST || !HELPER || !DAEMON) {
  console.error('usage: do-patch.js <src.asar> <dest.asar> <helper-abs-path> <daemon-abs-path>');
  process.exit(2);
}

const MAIN = 'out/main/main.js';

// ---- Patch 1: the Wayland screenshot gate ---------------------------------

// The exact minified line where Upwork short-circuits on Wayland:
const OLD_SNAP = 'if(this.c.utaNative.isWayland())return J.screenSnap={},J.activeProcessName=null,J.activeWindowTitle=null,J.processes=[],J;';

// Replacement: capture the real screen via the portal helper (synchronous,
// ~0.7s, no prompt). Any failure returns {} -> original placeholder behavior,
// so the tracker never crashes.
const SNAP = '(function(){try{'
  + 'var cp=require("child_process"),fs=require("fs"),os=require("os"),pa=require("path");'
  + 'var out=pa.join(os.tmpdir(),"upwork-snap-"+process.pid+".jpg");'
  + 'var wh=cp.execFileSync(' + JSON.stringify(HELPER) + ',[out],{timeout:20000,encoding:"utf8"}).trim().split("x");'
  + 'var b=fs.readFileSync(out);try{fs.unlinkSync(out)}catch(e){}'
  + 'return{blob:b,filename:"s"+Date.now().toString(36)+".jpg",width:parseInt(wh[0])||1920,height:parseInt(wh[1])||1080};'
  + '}catch(e){return{};}})()';

const NEW_SNAP = 'if(this.c.utaNative.isWayland())return J.screenSnap=' + SNAP
  + ',J.activeProcessName=null,J.activeWindowTitle=null,J.processes=[],J;';

// ---- Patch 2: the keyboard/mouse activity counter -------------------------

// The exact minified UTANative.getInputInfo() wrapper. Its minified identifiers
// (native module, assert, logger) differ between 5.8.0 builds, so we list each
// known build; exactly one variant must match exactly once (see applyInput).
const INPUT_IDS = [
  { mod: 'Je', as: 'Q', log: 'Xe' },  // 5.8.0.35
  { mod: 'Qe', as: 'Z', log: 'Je' },  // 5.8.0 (later build)
];
const oldInput = (v) => 'getInputInfo(){const L=' + v.mod + '.default.getInputInfo();return(0,' + v.as + '.default)("number"==typeof L.keyboardActivity),(0,' + v.as + '.default)("number"==typeof L.mouseActivity),(0,' + v.as + '.default)(null!=L.last&&"object"==typeof L.last&&!1===Array.isArray(L.last)),' + v.log + '.debug("UTANative.getInputInfo",L),L}';

// Merge kernel-level counts from the evdev daemon into L. Spawns the daemon on
// demand (detached, single-instance) when its count file is missing or stale.
// We keep a per-process monotonic accumulator on globalThis, seeded from the
// native count at switch-over, so the value never jumps DOWN (a downward jump
// would make the tracker's per-segment delta go negative).
const MERGE = '(function(){try{'
  + 'var fs=require("fs"),os=require("os"),pa=require("path"),cp=require("child_process");'
  + 'var cf=pa.join(process.env.XDG_RUNTIME_DIR||os.tmpdir(),"upwork-input-count");'
  + 'var st=null;try{st=fs.statSync(cf)}catch(e){}'
  + 'if(!st||(Date.now()-st.mtimeMs)>5000){try{cp.spawn(' + JSON.stringify(DAEMON) + ',[cf],{detached:true,stdio:"ignore"}).unref()}catch(e){}}'
  + 'if(!st)return;'
  + 'var d;try{d=JSON.parse(fs.readFileSync(cf,"utf8"))}catch(e){return}'
  + 'if(typeof d.kb!=="number"||typeof d.mouse!=="number")return;'
  + 'var g=globalThis,s=g.__upwIn;'
  + 'if(!s){s=g.__upwIn={pk:d.kb,pm:d.mouse,ak:L.keyboardActivity,am:L.mouseActivity}}'
  + 'var dk=d.kb-s.pk;if(dk<0)dk=0;s.ak+=dk;s.pk=d.kb;'
  + 'var dm=d.mouse-s.pm;if(dm<0)dm=0;s.am+=dm;s.pm=d.mouse;'
  + 'L.keyboardActivity=s.ak;L.mouseActivity=s.am;'
  + '}catch(e){}})()';

const newInput = (v) => 'getInputInfo(){const L=' + v.mod + '.default.getInputInfo();'
  + '(0,' + v.as + '.default)("number"==typeof L.keyboardActivity),(0,' + v.as + '.default)("number"==typeof L.mouseActivity),(0,' + v.as + '.default)(null!=L.last&&"object"==typeof L.last&&!1===Array.isArray(L.last));'
  + MERGE + ';'
  + 'return ' + v.log + '.debug("UTANative.getInputInfo",L),L}';

// ---- Apply ----------------------------------------------------------------

function applyOne(code, label, oldStr, newStr) {
  const count = code.split(oldStr).length - 1;
  if (count !== 1) {
    console.error('ERROR: expected exactly 1 match for the ' + label + ', found ' + count
      + '. Upwork version changed; patch needs updating.');
    process.exit(4);
  }
  return code.replace(oldStr, newStr);
}

// Exactly one known variant must be present (each still matched exactly once).
function applyInput(code) {
  const hits = INPUT_IDS.filter((v) => code.split(oldInput(v)).length - 1 > 0);
  if (hits.length !== 1) {
    console.error('ERROR: expected exactly 1 known getInputInfo variant, found ' + hits.length
      + '. Upwork version changed; patch needs updating.');
    process.exit(4);
  }
  return applyOne(code, 'getInputInfo activity counter', oldInput(hits[0]), newInput(hits[0]));
}

const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'upw-asar-'));
try {
  asar.extractAll(SRC, tmp);
  const mainPath = path.join(tmp, MAIN);
  let code = fs.readFileSync(mainPath, 'utf8');

  if (code.indexOf('upwork-snap-') !== -1 || code.indexOf('upwork-input-count') !== -1) {
    console.error('ERROR: source app.asar already appears patched. Use the .orig backup.');
    process.exit(3);
  }

  code = applyOne(code, 'Wayland screenshot gate', OLD_SNAP, NEW_SNAP);
  code = applyInput(code);
  fs.writeFileSync(mainPath, code);

  asar.createPackage(tmp, DEST).then(() => {
    console.log('OK: patched asar written to ' + DEST);
    process.exit(0);
  }).catch((e) => { console.error('pack failed:', e); process.exit(5); });
} catch (e) {
  console.error('patch failed:', e);
  process.exit(1);
}
