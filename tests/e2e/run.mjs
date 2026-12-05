// 웹 빌드 확인: 헤드리스 Chromium(WebGL2, SwiftShader)에서 열고 오류·스크린샷을 남긴다.
// 사용: node run.mjs <빌드 폴더> <스크린샷 폴더>
import { chromium } from 'playwright';
import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';

const root = path.resolve(process.argv[2] || 'build/web');
const out = path.resolve(process.argv[3] || 'shots');
fs.mkdirSync(out, { recursive: true });
const types = { '.html': 'text/html', '.js': 'text/javascript', '.wasm': 'application/wasm', '.pck': 'application/octet-stream', '.png': 'image/png' };
const server = http.createServer((req, res) => {
  let p = decodeURIComponent(new URL(req.url, 'http://x').pathname);
  if (p === '/') p = '/index.html';
  const f = path.join(root, p);
  if (!f.startsWith(root) || !fs.existsSync(f)) { res.writeHead(404); res.end(); return; }
  res.writeHead(200, { 'Content-Type': types[path.extname(f)] || 'application/octet-stream' });
  fs.createReadStream(f).pipe(res);
});
await new Promise((r) => server.listen(8099, r));

const browser = await chromium.launch({ args: ['--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--ignore-gpu-blocklist'] });
let failed = false;

async function run(query, name, until, extraMs) {
  const ctx = await browser.newContext({ viewport: { width: 1280, height: 720 } });
  const page = await ctx.newPage();
  const logs = [];
  page.on('console', (m) => logs.push(`[${m.type()}] ${m.text()}`));
  page.on('pageerror', (e) => logs.push(`[pageerror] ${e.message}`));
  const t0 = Date.now();
  await page.goto(`http://localhost:8099/index.html${query}`);
  await page.waitForFunction((u) => window.__seen && window.__seen.includes(u), until, { timeout: 90000 }).catch(() => {});
  await page.waitForTimeout(extraMs);
  const file = path.join(out, `${name}.png`);
  await page.screenshot({ path: file });
  const errs = logs.filter((l) => l.startsWith('[error]') || l.startsWith('[pageerror]') || /SCRIPT ERROR|ERROR:/.test(l));
  console.log(`== ${name} (${query || '기본'}) ${((Date.now() - t0) / 1000).toFixed(1)}s → ${file}`);
  for (const l of logs.slice(0, 40)) console.log('   ', l.slice(0, 300));
  if (errs.length) { failed = true; console.log(`   오류 ${errs.length}개`); }
  await ctx.close();
}

// Godot가 console.log로 내는 문자열을 페이지 안에서 모아 둔다
await browser.contexts(); // noop
const initScript = `window.__seen='';const _l=console.log;console.log=function(...a){window.__seen+=a.join(' ')+'\\n';_l.apply(console,a)};`;
const origNewContext = browser.newContext.bind(browser);
browser.newContext = async (o) => { const c = await origNewContext(o); await c.addInitScript(initScript); return c; };

const only = process.argv[4];
if (!only) {
await run('', 'menu', 'Godot Engine v', 2500);
await run('?demo', 'demo', 'DEMO_DONE', 1500);
await run('?storm', 'storm', 'SHIVER', 400);
}
await run('?shop', 'shop', 'Godot Engine v', 3000);
if (!only) await run('?talk', 'talk', 'TALK_READY', 600);
await browser.close();
server.close();
process.exit(failed ? 1 : 0);
