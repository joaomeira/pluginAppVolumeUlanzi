import { spawn } from 'child_process';
import fs from 'fs';
import path from 'path';
import { fileURLToPath } from 'url';

import UlanziApi from './ulanzi-api/index.js';

const PLUGIN_UUID = 'br.com.meyrx.appvolume';
const __dirname = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.join(__dirname, '..');

// ---- log em arquivo (pasta do plugin) --------------------------------------------
const LOG_FILE = path.join(ROOT, 'appvolume-plugin.log');
try { if (fs.statSync(LOG_FILE).size > 256 * 1024) fs.writeFileSync(LOG_FILE, ''); } catch {}
function log(msg) {
  try { fs.appendFileSync(LOG_FILE, `[${new Date().toISOString()}] ${msg}\n`); } catch {}
}
process.on('uncaughtException', (e) => log(`uncaughtException: ${e.stack || e}`));
process.on('unhandledRejection', (e) => log(`unhandledRejection: ${e?.stack || e}`));

const _warn = console.warn;
console.warn = (...a) => { if (typeof a[0] === 'string' && (a[0].startsWith('[ULANZIDECK] send') || a[0].startsWith('===---setSettings'))) return; _warn(...a); };

// ---- helper do Windows (volume por programa + popup) ----------------------------------
// Um só PowerShell fica rodando: recebe comandos por stdin e avisa o estado por stdout.
const SYS = process.env.SystemRoot || 'C:\\Windows';
const POWERSHELL = path.join(SYS, 'System32', 'WindowsPowerShell', 'v1.0', 'powershell.exe');
const HELPER = path.join(__dirname, 'helpers', 'audio.ps1');

let helper = null;
let state = null; // último estado: { kind, name, exe, pid, vol, muted, tile, tileUp, tileDown, tileMute }
let lastConfig = '';

function startHelper() {
  if (helper) return;
  const child = spawn(POWERSHELL, ['-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-STA', '-File', HELPER, '-ParentPid', String(process.pid)],
    { windowsHide: true, stdio: ['pipe', 'pipe', 'pipe'] });
  helper = child;
  lastConfig = '';
  let buf = '';
  child.stdout.setEncoding('utf8');
  child.stdout.on('data', (d) => {
    buf += d;
    let i;
    while ((i = buf.indexOf('\n')) >= 0) {
      const line = buf.slice(0, i).trim().replace(/^\uFEFF/, '');
      buf = buf.slice(i + 1);
      if (!line.startsWith('{')) continue;
      let m;
      try { m = JSON.parse(line); } catch { continue; }
      if (m.t === 'state') { state = m; renderAll(); }
      else if (m.t === 'ready') log('helper de áudio pronto');
      else if (m.t === 'error') log(`helper: ${m.msg}`);
    }
  });
  let err = '';
  child.stderr.on('data', (d) => { err += d; if (err.length > 4000) err = err.slice(-4000); });
  child.stdin.on('error', () => {});
  child.once('exit', (code) => {
    log(`helper de áudio saiu (código ${code})${err.trim() ? `: ${err.trim().slice(0, 600)}` : ''}`);
    if (helper === child) helper = null;
    setTimeout(() => { if (actions.size) startHelper(); }, 2000);
  });
}
process.once('exit', () => { try { helper && helper.kill(); } catch {} });

function command(line) {
  startHelper();
  try { helper.stdin.write(`${line}\n`); } catch (e) { log(`falha ao falar com o helper: ${e.message}`); }
}

// ---- configurações -----------------------------------------------------------
const $UD = new UlanziApi();
const actions = new Map(); // context -> { kind, settings, active, ... }

const kindOf = (uuid) => {
  const k = String(uuid || '').split('.').pop();
  return ['dial', 'up', 'down', 'mute'].includes(k) ? k : 'up';
};

function ensure(jsn) {
  const ctx = jsn.context;
  let a = actions.get(ctx);
  if (!a) {
    a = { kind: kindOf(jsn.uuid), settings: {}, active: true, lastSent: '', keyEvents: false, down: false, repeat: null, repeatStart: null,
      dialPressed: false, dialTurned: false };
    actions.set(ctx, a);
  }
  if (jsn.param && typeof jsn.param === 'object') a.settings = { ...a.settings, ...jsn.param };
  return a;
}

const num = (v, def, min, max) => { const n = Number(v); return Number.isFinite(n) && n >= min && n <= max ? n : def; };
const POSITIONS = ['top', 'center', 'bottom', 'topright', 'bottomright'];
const FALLBACKS = ['master', 'last', 'none'];

function opts(a) {
  const s = a.settings;
  return {
    step: num(s.step, a.kind === 'dial' ? 2 : 5, 1, 25),
    popup: s.popup !== 'no',
    showName: s.showName !== 'no',
    showVolume: s.showVolume !== 'no',
    position: POSITIONS.includes(s.position) ? s.position : 'bottom',
    duration: num(s.duration, 1500, 500, 5000),
    size: num(s.size, 1, 0.75, 1.5),
    fallback: FALLBACKS.includes(s.fallback) ? s.fallback : 'master',
  };
}

// Manda a configuração do botão que está sendo usado (só quando muda)
function configure(a) {
  const o = opts(a);
  const line = `config ${o.fallback} ${o.showName ? 1 : 0} ${o.showVolume ? 1 : 0} ${o.position} ${o.duration} ${o.size}`;
  if (line !== lastConfig) { lastConfig = line; command(line); }
  return o;
}

// ---- ações -------------------------------------------------------------------
function adjust(ctx, sign, mult = 1) {
  const a = actions.get(ctx);
  if (!a) return;
  const o = configure(a);
  command(`adjust ${sign * o.step * mult} ${o.popup ? 1 : 0}`);
}

function mute(ctx) {
  const a = actions.get(ctx);
  if (!a) return;
  const o = configure(a);
  command(`mute ${o.popup ? 1 : 0}`);
}

// Botões + e -: segurando, repete
function keyDown(ctx) {
  const a = actions.get(ctx);
  if (!a) return;
  a.keyEvents = true;
  if (a.kind === 'mute') { mute(ctx); return; }
  const sign = a.kind === 'down' ? -1 : 1;
  stopRepeat(a);
  adjust(ctx, sign);
  a.repeatStart = setTimeout(() => { a.repeat = setInterval(() => adjust(ctx, sign), 140); }, 450);
}
function keyUp(ctx) {
  const a = actions.get(ctx);
  if (a) stopRepeat(a);
}
function stopRepeat(a) {
  clearTimeout(a.repeatStart);
  clearInterval(a.repeat);
  a.repeatStart = a.repeat = null;
}
// "run": só vale se o Ulanzi não mandar keydown/keyup
function onRunEvent(ctx) {
  const a = actions.get(ctx);
  if (!a || a.keyEvents) return;
  setTimeout(() => {
    if (a.keyEvents) return;
    if (a.kind === 'mute' || a.kind === 'dial') mute(ctx);
    else adjust(ctx, a.kind === 'down' ? -1 : 1);
  }, 250);
}

// Dial: girar muda o volume; apertar (sem girar) liga/desliga o mudo; girar apertado vai mais rápido
function dialRotate(ctx, dir, held) {
  const a = actions.get(ctx);
  if (!a) return;
  if (held || a.dialPressed) a.dialTurned = true;
  adjust(ctx, dir === 'left' ? -1 : 1, held ? 3 : 1);
}
function dialDown(ctx) {
  const a = actions.get(ctx);
  if (!a) return;
  a.dialPressed = true;
  a.dialTurned = false;
}
function dialUp(ctx) {
  const a = actions.get(ctx);
  if (!a) return;
  if (a.dialPressed && !a.dialTurned) mute(ctx);
  a.dialPressed = false;
}

// ---- tela dos botões / dial ---------------------------------------------------------
const esc = (s) => String(s).replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
function waitingSvg(label) {
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="196" height="196" viewBox="0 0 196 196"><rect width="196" height="196" fill="#15171d"/>
<path d="M58 80 H80 L106 56 V140 L80 116 H58 Z" fill="#5a5f6e"/><path d="M120 76 Q134 98 120 120" fill="none" stroke="#5a5f6e" stroke-width="8" stroke-linecap="round"/>
<text x="98" y="176" text-anchor="middle" font-family="Arial" font-size="20" font-weight="bold" fill="#9aa0ad">${esc(label)}</text></svg>`;
  return `data:image/svg+xml;base64,${Buffer.from(svg).toString('base64')}`;
}

function viewFor(a) {
  if (!state) return waitingSvg('...');
  const tile = { up: state.tileUp, down: state.tileDown, mute: state.tileMute }[a.kind] || state.tile;
  return tile ? `data:image/png;base64,${tile}` : waitingSvg('...');
}

function render(ctx) {
  const a = actions.get(ctx);
  if (!a || !a.active) return;
  const url = viewFor(a);
  if (url === a.lastSent) return;
  a.lastSent = url;
  if (a.kind === 'dial') {
    const title = !state ? '' : state.kind === 'none' ? 'sem áudio' : state.muted ? 'MUDO' : `${state.vol}%`;
    $UD.send('setFeedback', { ...$UD.decodeContext(ctx), layout: { icon: { value: url }, title: { text: title } } });
  }
  $UD.setBaseDataIcon(ctx, url);
}
function renderAll() { for (const ctx of actions.keys()) render(ctx); }

function clearAction(ctx) {
  const a = actions.get(ctx);
  if (!a) return;
  stopRepeat(a);
  actions.delete(ctx);
}

// ---- eventos do Ulanzi Studio -------------------------------------------------
const safe = (fn) => (jsn) => { try { Promise.resolve(fn(jsn)).catch((e) => log(`erro: ${e.stack || e}`)); } catch (e) { log(`erro: ${e.stack || e}`); } };
const refresh = (jsn) => { const a = ensure(jsn); a.lastSent = ''; startHelper(); configure(a); command('get'); render(jsn.context); };

$UD.connect(PLUGIN_UUID);

$UD.onConnected(safe(() => { log('Conectado ao Ulanzi Studio'); startHelper(); }));
$UD.onClose(safe(() => { log('Ulanzi Studio fechou a conexão; encerrando'); setTimeout(() => process.exit(0), 200); }));

$UD.onAdd(safe(refresh));
$UD.onParamFromApp(safe(refresh));
$UD.onParamFromPlugin(safe(refresh));
$UD.onSetActive(safe((jsn) => {
  const a = ensure(jsn);
  a.active = jsn.active === true || String(jsn.active) === 'true';
  if (a.active) { a.lastSent = ''; render(jsn.context); }
}));
$UD.onRun(safe((jsn) => { ensure(jsn); onRunEvent(jsn.context); }));
$UD.onKeyDown(safe((jsn) => { ensure(jsn); keyDown(jsn.context); }));
$UD.onKeyUp(safe((jsn) => { ensure(jsn); keyUp(jsn.context); }));
$UD.onDialDown(safe((jsn) => { ensure(jsn); dialDown(jsn.context); }));
$UD.onDialUp(safe((jsn) => { ensure(jsn); dialUp(jsn.context); }));
$UD.onDialRotateLeft(safe((jsn) => { ensure(jsn); dialRotate(jsn.context, 'left', false); }));
$UD.onDialRotateRight(safe((jsn) => { ensure(jsn); dialRotate(jsn.context, 'right', false); }));
$UD.onDialRotateHoldLeft(safe((jsn) => { ensure(jsn); dialRotate(jsn.context, 'left', true); }));
$UD.onDialRotateHoldRight(safe((jsn) => { ensure(jsn); dialRotate(jsn.context, 'right', true); }));
$UD.onClear(safe((jsn) => { for (const item of jsn.param || []) clearAction(item.context); }));

// Tela de configuração: botão "Testar popup"
$UD.onSendToPlugin(safe((jsn) => {
  const p = jsn.payload || {};
  const a = actions.get(jsn.context);
  if (p.type === 'testPopup' && a) { configure(a); command('adjust 0 1'); }
  // usado pelo dev/mock.mjs: controla um processo de teste em vez da janela em foco
  else if (p.type === 'testTarget' && Number.isInteger(p.pid) && p.pid >= 0) command(`target ${p.pid}`);
}));

log(`Plugin iniciado (node ${process.version})`);
