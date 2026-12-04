// Gera as imagens da loja (resources/*.png) com botões e popups desenhados pelo próprio plugin,
// usando só programas que vêm com o Windows. Precisa do Chrome ou Edge (ou CHROME=<caminho>).
import { spawn, execFileSync } from 'child_process';
import fs from 'fs';
import os from 'os';
import path from 'path';
import { fileURLToPath, pathToFileURL } from 'url';

const DEV = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.join(DEV, '..');
const PLUGIN = path.join(ROOT, 'br.com.meyrx.ulanzi.appvolume.ulanziPlugin');
const OUT = path.join(ROOT, 'resources');
const CHROME = process.env.CHROME || [
  'C:/Program Files/Google/Chrome/Application/chrome.exe',
  'C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe',
].find((p) => fs.existsSync(p));
if (!CHROME) throw new Error('Chrome/Edge não encontrado. Defina CHROME=<caminho>.');
const EDGE = 'C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe';
const WMP = 'C:\\Program Files\\Windows Media Player\\wmplayer.exe';

// ---- helper do plugin desenhando botões e popups
const h = spawn('powershell.exe', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-File', path.join(PLUGIN, 'plugin', 'helpers', 'audio.ps1')], { stdio: ['pipe', 'pipe', 'inherit'] });
const queue = [];
let buf = '';
h.stdout.setEncoding('utf8');
h.stdout.on('data', (d) => { buf += d; let i; while ((i = buf.indexOf('\n')) >= 0) { const l = buf.slice(0, i).trim(); buf = buf.slice(i + 1); if (l.startsWith('{')) { const m = JSON.parse(l); if (m.t === 'render') queue.shift()?.(m); } } });
const render = (vol, muted, exe, cfg = 'none 1 1 bottom 1500 1') => new Promise((r) => { queue.push(r); h.stdin.write(`config ${cfg}\nrender ${vol} ${muted ? 1 : 0} ${exe}\n`); });
const png = (b64) => `data:image/png;base64,${b64}`;

const edge = await render(35, false, EDGE);
const wmp = await render(80, false, WMP);
const wmpMute = await render(80, true, WMP);
const onlyBar = await render(62, false, EDGE, 'none 0 1 bottom 1500 1.25');
h.stdin.end();

const W = 1280, H = 720;
const page = (body) => `<!doctype html><html><head><meta charset="utf-8"><style>
  * { box-sizing: border-box; margin: 0; }
  html, body { width: ${W}px; height: ${H}px; overflow: hidden; }
  body { background: radial-gradient(circle at 75% 30%, #14304a 0%, #10141a 55%, #0a0b0f 100%);
         color: #f2f2f5; font-family: 'Segoe UI', Arial, sans-serif; display: flex; align-items: center; padding: 0 80px; gap: 64px; }
  h1 { font-size: 76px; font-weight: 800; letter-spacing: -2px; line-height: 1; }
  h2 { font-size: 30px; font-weight: 400; color: #a9c4cf; margin-top: 12px; }
  h3 { font-size: 46px; font-weight: 800; letter-spacing: -1px; line-height: 1.1; }
  p  { font-size: 22px; color: #93a3ab; margin-top: 26px; line-height: 1.45; max-width: 470px; }
  ul { margin-top: 26px; padding-left: 0; list-style: none; }
  li { font-size: 22px; color: #c3d0d6; margin: 12px 0; }
  li b { color: #4cc9f0; }
  .text { flex: 1; }
  .col { display: flex; flex-direction: column; align-items: center; gap: 34px; }
  .deck { display: grid; grid-template-columns: repeat(2, 160px); gap: 20px; padding: 24px; border-radius: 28px;
          background: #050507; box-shadow: 0 30px 80px rgba(0,0,0,.6), inset 0 0 0 2px #22262d; }
  .deck img { width: 160px; height: 160px; border-radius: 20px; display: block; }
  .pop { border-radius: 22px; box-shadow: 0 24px 60px rgba(0,0,0,.65), 0 0 0 1px #2a2e37; display: block; }
  .desk { width: 560px; height: 440px; border-radius: 18px; position: relative; overflow: hidden;
          background: linear-gradient(160deg, #24364a, #182230 60%, #10161f); box-shadow: 0 30px 80px rgba(0,0,0,.6), 0 0 0 2px #22262d; }
  .win { position: absolute; border-radius: 10px; background: #1d222b; box-shadow: 0 10px 30px rgba(0,0,0,.5); }
  .win::before { content: ''; display: block; height: 26px; background: #262c37; border-radius: 10px 10px 0 0; }
  .shot { width: 470px; border-radius: 18px; box-shadow: 0 30px 80px rgba(0,0,0,.6), 0 0 0 2px #22262d; display: block; }
  figcaption { font-size: 20px; color: #a9c4cf; text-align: center; margin-top: 12px; }
</style></head><body>${body}</body></html>`;

// ---- print da tela de configuração (com um $UD falso)
function inspectorShot(tmp) {
  const dir = path.join(PLUGIN, 'property-inspector', 'volume').replace(/\\/g, '/') + '/';
  let html = fs.readFileSync(dir + 'inspector.html', 'utf8');
  const stub = `<script>const H={};window.$UD={uuid:'br.com.meyrx.appvolume.dial',connect(){},onConnected(f){H.c=f},onAdd(f){H.add=f},onParamFromApp(){},sendParamFromPlugin(){},sendToPlugin(){}};</script>`;
  html = html.replace(/<script src="[^"]*libs[^"]*"><\/script>\s*/g, '')
    .replace('<script>\n    (function', `${stub}<script>\n    (function`)
    .replace('</body>', `<script>H.c();</script></body>`)
    .replace('<head>', `<head><base href="file:///${dir}">`)
    .replace('</style>', 'body{background:#232329;color:#ddd} #hint{display:none!important}</style>');
  const f = path.join(tmp, 'pi.html');
  fs.writeFileSync(f, html);
  const out = path.join(tmp, 'pi.png');
  execFileSync(CHROME, ['--headless=new', '--disable-gpu', '--hide-scrollbars', '--allow-file-access-from-files', '--window-size=480,445', '--virtual-time-budget=1500', `--screenshot=${out}`, pathToFileURL(f).href], { stdio: 'ignore' });
  return `data:image/png;base64,${fs.readFileSync(out).toString('base64')}`;
}

const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'appvolume-store-'));
const pi = inspectorShot(tmp);

const images = {
  'cover.png': page(`
    <div class="text"><h1>Volume do App</h1><h2>para Ulanzi Studio</h2>
      <p>Gire o dial e mude só o volume do programa que está na frente. O botão e um popup na tela mostram <b style="color:#4cc9f0">qual programa</b> e <b style="color:#4cc9f0">quanto</b> está o volume.</p></div>
    <div class="col">
      <div class="deck"><img src="${png(edge.tile)}"><img src="${png(edge.tileUp)}"><img src="${png(edge.tileDown)}"><img src="${png(edge.tileMute)}"></div>
      <img class="pop" src="${png(edge.popup)}">
    </div>`),
  'screenshot-popup.png': page(`
    <div class="desk">
      <div class="win" style="left:30px;top:30px;width:300px;height:210px"></div>
      <div class="win" style="left:220px;top:110px;width:310px;height:220px;outline:3px solid #4cc9f0"></div>
      <img class="pop" style="position:absolute;left:50%;bottom:28px;transform:translateX(-50%)" src="${png(wmp.popup)}">
    </div>
    <div class="text"><h3>Sempre sabe qual programa está mudando</h3>
      <ul>
        <li><b>Popup na tela</b> com o nome, o ícone e o volume</li>
        <li>Mostre só o nome, só a barra ou os dois — ou desligue</li>
        <li><b>Posição</b>, duração e tamanho ajustáveis</li>
        <li>Não rouba o foco nem atrapalha o clique</li>
      </ul></div>`),
  'screenshot-config.png': page(`
    <img class="shot" src="${pi}">
    <div class="text"><h3>Dial ou botões</h3>
      <ul>
        <li><b>Dial</b>: gire para mudar, aperte para o mudo</li>
        <li><b>Botões</b> + e −: segurando, continua mudando</li>
        <li>Botão de <b>mudo</b> do programa</li>
        <li>Sem som no app em foco: volume geral, último app com som ou nada</li>
      </ul>
      <div style="display:flex;gap:18px;margin-top:28px"><img class="pop" style="width:300px" src="${png(onlyBar.popup)}"><img style="width:110px;border-radius:14px" src="${png(wmpMute.tileMute)}"></div>
    </div>`),
};

fs.mkdirSync(OUT, { recursive: true });
for (const [name, html] of Object.entries(images)) {
  const f = path.join(tmp, name.replace('.png', '.html'));
  fs.writeFileSync(f, html);
  execFileSync(CHROME, ['--headless=new', '--disable-gpu', '--hide-scrollbars', `--window-size=${W},${H}`, '--virtual-time-budget=1000', `--screenshot=${path.join(OUT, name)}`, pathToFileURL(f).href], { stdio: 'ignore' });
  console.log('ok', name);
}
fs.rmSync(tmp, { recursive: true, force: true });
