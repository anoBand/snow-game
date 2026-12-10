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

async function run(query, name, until, extraMs, act) {
  const ctx = await browser.newContext({ viewport: { width: 1280, height: 720 } });
  const page = await ctx.newPage();
  const logs = [];
  page.on('console', (m) => logs.push(`[${m.type()}] ${m.text()}`));
  page.on('pageerror', (e) => logs.push(`[pageerror] ${e.message}`));
  const t0 = Date.now();
  await page.goto(`http://localhost:8099/index.html${query}`);
  await page.waitForFunction((u) => window.__seen && window.__seen.includes(u), until, { timeout: 90000 }).catch(() => {});
  await page.waitForTimeout(extraMs);
  if (act) await act(page);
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

const only = process.argv[4]; // 이름 일부(예: zone3)만 돌리기
const scenes = [
  ['', 'menu', 'Godot Engine v', 2500],
  ['?zone=0&demo', 'zone1-barracks', 'DEMO_DONE', 800],
  ['?zone=1&demo', 'zone2-parade', 'DEMO_DONE', 800],
  ['?zone=2&demo', 'zone3-entry', 'DEMO_DONE', 800],
  ['?zone=3&demo', 'zone4-runway', 'DEMO_DONE', 300],
  ['?zone=4&demo', 'zone5-highway', 'DEMO_DONE', 300],
  ['?zone=5&demo', 'zone6-base', 'DEMO_DONE', 300],
  ['?storm', 'storm', 'SHIVER', 400],
  ['?zone=3&shop', 'shop', 'Godot Engine v', 3000],
  ['?zone=5&ending', 'ending', 'Godot Engine v', 4500],
  // 개발용 단축키: 2(코인 +1만) → 3(개통) → 4(다음 구역, 다시 불러옴) → 5(다음 도구)
  ['?autostart&dev', 'devkeys', 'ZONE_READY', 1500, async (page) => {
    await page.focus('canvas');
    for (const k of ['Digit2', 'Digit3']) { await page.keyboard.press(k); await page.waitForTimeout(700); }
    await page.keyboard.press('Digit4');
    await page.waitForFunction(() => (window.__seen.match(/ZONE_READY/g) || []).length >= 2, null, { timeout: 60000 });
    await page.waitForTimeout(2000);
    await page.focus('canvas');
    await page.keyboard.press('Digit5');
    await page.waitForTimeout(1500);
  }],
];
for (const [q, name, until, extra, act] of scenes) {
  if (only && !name.includes(only)) continue;
  await run(q, name, until, extra, act);
}
await browser.close();
server.close();
process.exit(failed ? 1 : 0);
