// Teste do plugin sem o Ulanzi Studio real: sobe um Ulanzi falso, um processo tocando silêncio
// (para ter uma sessão de áudio), gira o dial / aperta os botões e confere o volume.
// Imagens de cada etapa vão para dev/shots/.
import { WebSocketServer } from '../br.com.meyrx.ulanzi.appvolume.ulanziPlugin/node_modules/ws/wrapper.mjs';
import { spawn, execFileSync } from 'child_process';
import fs from 'fs';
import os from 'os';
import path from 'path';
import { fileURLToPath } from 'url';

const DEV = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.join(DEV, '..', 'br.com.meyrx.ulanzi.appvolume.ulanziPlugin');
const HOST_PORT = 23909;
const U = 'br.com.meyrx.appvolume';
const wait = (ms) => new Promise((r) => setTimeout(r, ms));
const until = async (cond, ms = 15000) => { const end = Date.now() + ms; while (Date.now() < end) { if (cond()) return true; await wait(100); } return false; };

// ---- processo de teste com uma sessão de áudio (1 s de silêncio em loop)
const n = 44100, buf = Buffer.alloc(44 + n * 2);
buf.write('RIFF', 0); buf.writeUInt32LE(36 + n * 2, 4); buf.write('WAVEfmt ', 8); buf.writeUInt32LE(16, 16); buf.writeUInt16LE(1, 20); buf.writeUInt16LE(1, 22);
buf.writeUInt32LE(44100, 24); buf.writeUInt32LE(88200, 28); buf.writeUInt16LE(2, 32); buf.writeUInt16LE(16, 34); buf.write('data', 36); buf.writeUInt32LE(n * 2, 40);
const wav = path.join(os.tmpdir(), 'appvolume-silencio.wav'); fs.writeFileSync(wav, buf);
const player = spawn('powershell.exe', ['-NoProfile', '-Command', `(New-Object System.Media.SoundPlayer '${wav}').PlayLooping(); Start-Sleep 90`], { stdio: 'ignore' });

// ---- Ulanzi Studio falso
const icons = {}, feedback = {};
const host = new WebSocketServer({ port: HOST_PORT, host: '127.0.0.1' });
let hws;
const send = (cmd, kind, key, extra = {}) => hws.send(JSON.stringify({ cmd, uuid: `${U}.${kind}`, key, actionid: 'a' + key, ...extra }));
host.on('connection', (ws) => {
  hws = ws;
  ws.on('message', (raw) => {
    const m = JSON.parse(raw);
    if (m.cmd === 'state') for (const s of m.param.statelist) (icons[s.key] ||= []).push(s.data);
    else if (m.cmd === 'setFeedback') (feedback[m.key] ||= []).push(m.layout);
  });
});

const p = spawn(process.execPath, ['plugin/app.js', '127.0.0.1', String(HOST_PORT), 'pt_BR'], { cwd: ROOT, stdio: ['ignore', 'pipe', 'pipe'] });
let perr = ''; p.stderr.on('data', (d) => (perr += d));
const shots = path.join(DEV, 'shots'); fs.mkdirSync(shots, { recursive: true });
const last = (key) => (icons[key] || []).at(-1) || '';
const fb = (key) => (feedback[key] || []).at(-1)?.title?.text ?? '';
const snap = (name, key) => { const [h, b] = last(key).split(','); fs.writeFileSync(path.join(shots, `${name}.${h.includes('svg') ? 'svg' : 'png'}`), Buffer.from(b, 'base64')); };
const results = [];
const check = (name, cond, info = '') => results.push(`${cond ? 'OK  ' : 'FALHOU'} ${name}${info ? `  (${info})` : ''}`);
const vol = () => { const t = fb('0_0'); return t.endsWith('%') ? Number(t.slice(0, -1)) : NaN; };

await until(() => hws, 5000);
await wait(2000);
const base = { popup: 'yes', step: '2', fallback: 'none', duration: '800' };
send('add', 'dial', '0_0', { param: base });
send('add', 'up', '1_0', { param: {} });
send('add', 'down', '2_0', { param: {} });
send('add', 'mute', '3_0', { param: { popup: 'no' } });
check('botões recebem imagem PNG', await until(() => ['0_0', '1_0', '2_0', '3_0'].every((k) => last(k).startsWith('data:image/png')), 20000));
check('dial recebe setFeedback', await until(() => fb('0_0') !== '', 5000), fb('0_0'));

// força o alvo no processo de teste (só para o teste; no uso real é a janela em foco)
const log = () => fs.readFileSync(path.join(ROOT, 'appvolume-plugin.log'), 'utf8');
fs.appendFileSync(path.join(ROOT, 'appvolume-plugin.log'), '');
// o plugin não expõe "target"; o teste fala direto com o helper por um comando escondido via sendToPlugin
send('sendToPlugin', 'dial', '0_0', { payload: { type: 'testTarget', pid: player.pid } });
await until(() => /PowerShell/i.test(last('0_0').length ? fb('0_0') + ' ' : '') || true, 100);
await wait(1200);
check('volume inicial lido', Number.isFinite(vol()), `${vol()}%`);
const vStart = vol();
// desce para perto da metade, para ter espaço de subir e descer
for (let i = 0; i < 8; i++) { send('dialrotate', 'dial', '0_0', { rotateEvent: 'hold-left' }); await wait(120); }
await until(() => vol() === Math.max(0, vStart - 48), 4000);
const v0 = vol();
snap('01-dial', '0_0'); snap('02-up', '1_0'); snap('03-down', '2_0'); snap('04-mute', '3_0');

send('dialrotate', 'dial', '0_0', { rotateEvent: 'left' }); await wait(150);
send('dialrotate', 'dial', '0_0', { rotateEvent: 'left' });
check('dial para a esquerda: -2 -2', await until(() => vol() === v0 - 4, 4000), `${v0} -> ${vol()}`);
send('dialrotate', 'dial', '0_0', { rotateEvent: 'hold-right' });
check('dial apertado e girado: passo 3x', await until(() => vol() === v0 + 2, 4000), `${vol()}`);
send('dialdown', 'dial', '0_0'); await wait(80); send('dialup', 'dial', '0_0');
check('apertar o dial: mudo', await until(() => fb('0_0') === 'MUDO', 4000), fb('0_0'));
snap('05-dial-mudo', '0_0');
send('keydown', 'mute', '3_0'); send('run', 'mute', '3_0'); await wait(80); send('keyup', 'mute', '3_0');
check('botão mudo: tira o mudo', await until(() => fb('0_0').endsWith('%'), 4000), fb('0_0'));
const v1 = vol();
send('keydown', 'down', '2_0'); send('run', 'down', '2_0'); await wait(80); send('keyup', 'down', '2_0');
check('botão -: passo padrão 5', await until(() => vol() === v1 - 5, 4000), `${v1} -> ${vol()}`);
const v2 = vol();
send('keydown', 'up', '1_0'); await wait(1300); send('keyup', 'up', '1_0');
await wait(500);
check('segurar +: repete', vol() >= v2 + 20, `${v2} -> ${vol()}`);
const v3 = vol(); await wait(800);
check('soltar +: para', vol() === v3);
// volta ao volume de antes
const back = vStart - vol();
for (let i = 0; i < Math.abs(back) / 2; i++) { send('dialrotate', 'dial', '0_0', { rotateEvent: back > 0 ? 'right' : 'left' }); await wait(60); }
await wait(500);

p.kill(); host.close();
try { execFileSync('taskkill', ['/pid', String(player.pid), '/t', '/f'], { stdio: 'ignore' }); } catch {}
console.log(results.join('\n'));
if (perr.trim()) console.log('\nstderr do plugin:\n' + perr.trim().slice(0, 1500));
console.log('\n--- log ---\n' + log().trim().split('\n').slice(-8).join('\n'));
process.exit(results.some((r) => r.startsWith('FALHOU')) ? 1 : 0);
