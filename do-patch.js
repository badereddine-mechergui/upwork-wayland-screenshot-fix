#!/usr/bin/env node
/*
 * do-patch.js <source-app.asar> <dest-app.asar> <helper-abs-path>
 *
 * Extracts the Upwork app.asar, replaces the single line where the tracker
 * bails out on Wayland (drawing the gray "not supported" placeholder) so that
 * it instead captures the real screen via <helper-abs-path>, then repacks to
 * <dest-app.asar>. Idempotent when run from a clean (.orig) source.
 */
const path = require('path');
const os = require('os');
const fs = require('fs');
const asar = require('@electron/asar');

const [, , SRC, DEST, HELPER] = process.argv;
if (!SRC || !DEST || !HELPER) {
  console.error('usage: do-patch.js <src.asar> <dest.asar> <helper-abs-path>');
  process.exit(2);
}

const MAIN = 'out/main/main.js';

// The exact minified line where Upwork short-circuits on Wayland:
const OLD = 'if(this.c.utaNative.isWayland())return J.screenSnap={},J.activeProcessName=null,J.activeWindowTitle=null,J.processes=[],J;';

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

const NEW = 'if(this.c.utaNative.isWayland())return J.screenSnap=' + SNAP
  + ',J.activeProcessName=null,J.activeWindowTitle=null,J.processes=[],J;';

const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'upw-asar-'));
try {
  asar.extractAll(SRC, tmp);
  const mainPath = path.join(tmp, MAIN);
  let code = fs.readFileSync(mainPath, 'utf8');

  if (code.indexOf('upwork-snap-') !== -1) {
    console.error('ERROR: source app.asar already appears patched. Use the .orig backup.');
    process.exit(3);
  }
  const count = code.split(OLD).length - 1;
  if (count !== 1) {
    console.error('ERROR: expected exactly 1 match for the Wayland gate, found ' + count
      + '. Upwork version changed; patch needs updating.');
    process.exit(4);
  }
  code = code.replace(OLD, NEW);
  fs.writeFileSync(mainPath, code);

  asar.createPackage(tmp, DEST).then(() => {
    console.log('OK: patched asar written to ' + DEST);
    process.exit(0);
  }).catch((e) => { console.error('pack failed:', e); process.exit(5); });
} catch (e) {
  console.error('patch failed:', e);
  process.exit(1);
}
