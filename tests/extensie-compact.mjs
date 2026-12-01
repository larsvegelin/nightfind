/*
 * Test van de compacte opbouw (extensie 1.52): één kolom, vakken in plaats van tabs.
 *
 *   node tests/extensie-compact.mjs
 *
 * Gecontroleerd in de echte extensie:
 *  1. een lege taak toont het begin-scherm met drie keuzes, het paneel is smal;
 *  2. "Stappen zelf kiezen" opent het vak "Stap toevoegen", zoeken filtert de soorten;
 *  3. na het toevoegen van een stap sluit het vak en staat de stap in de lijst;
 *  4. het ⋯-menu opent Instellingen; het startmenu heeft de vier manieren van starten;
 *  5. "Test 1 regel" start één regel stap voor stap; tijdens de run zijn Pauze en Stop te zien.
 */
import { createRequire } from 'module';
import fs from 'fs';
import os from 'os';
import path from 'path';
import http from 'http';

const require = createRequire(import.meta.url);
const { chromium } = require('playwright');

const res = [];
function ok(naam, cond, extra) { res.push((cond ? 'PASS ' : 'FAIL ') + naam + (extra !== undefined ? '  -> ' + String(extra).slice(0, 300) : '')); console.log(res[res.length - 1]); }

const hier = path.dirname(new URL(import.meta.url).pathname);
const exe = process.env.PARSELAB_CHROMIUM || (fs.existsSync('/opt/pw-browsers/chromium') ? '/opt/pw-browsers/chromium' : undefined);
const profiel = fs.mkdtempSync(path.join(os.tmpdir(), 'pl-cp-'));
const EXT = fs.mkdtempSync(path.join(os.tmpdir(), 'pl-cp-kopie-'));
fs.cpSync(path.resolve(hier, '..', 'extension'), EXT, { recursive: true });
const mf = JSON.parse(fs.readFileSync(path.join(EXT, 'manifest.json'), 'utf8'));
mf.host_permissions = ['http://127.0.0.1/*'];
fs.writeFileSync(path.join(EXT, 'manifest.json'), JSON.stringify(mf, null, 2));

const POORT = Number(process.env.PARSELAB_CP_PORT || 9171);
const site = 'http://127.0.0.1:' + POORT;
const web = http.createServer((req, r2) => { r2.writeHead(200, { 'content-type': 'text/html; charset=utf-8' }); r2.end('<!doctype html><meta charset="utf-8"><title>Start</title><h1>Startpagina</h1><p>Voorbeeld.</p>'); });
await new Promise(r => web.listen(POORT, '127.0.0.1', r));

const ctx = await chromium.launchPersistentContext(profiel, Object.assign({ args: [`--disable-extensions-except=${EXT}`, `--load-extension=${EXT}`, '--no-sandbox'], viewport: { width: 1400, height: 900 } }, exe ? { executablePath: exe } : { channel: 'chromium' }));
let sw = ctx.serviceWorkers()[0] || await ctx.waitForEvent('serviceworker', { timeout: 30000 });
const p = await ctx.newPage();
const fouten = []; p.on('pageerror', e => fouten.push(e.message));
await p.goto(site + '/', { waitUntil: 'load' });
const zichtbaar = () => p.evaluate(() => { const h = document.getElementById('wt-scraper-host'); return !!h && h.getBoundingClientRect().width > 0; });
for (let k = 0; k < 30 && !(await zichtbaar()); k++) {
  if (k % 10 === 0) { const tabId = await sw.evaluate(async u => { const t = (await chrome.tabs.query({})).find(x => (x.url || '').startsWith(u)); return t ? t.id : null; }, site); await sw.evaluate(async i => { try { await togglePanel({ id: i, url: undefined }); } catch (e) {} }, tabId); }
  await p.waitForTimeout(500);
}
await p.waitForTimeout(800);
const in_ = (f, a) => p.evaluate(f, a);
const zien = sel => in_(new Function('return (function(){ const e = document.getElementById("wt-scraper-host").shadowRoot.querySelector(' + JSON.stringify(sel) + '); if (!e) return false; const r = e.getBoundingClientRect(); return r.width > 0 && r.height > 0; })()'));
const klik = sel => in_(new Function('const e = document.getElementById("wt-scraper-host").shadowRoot.querySelector(' + JSON.stringify(sel) + '); if (e) e.click(); return !!e;'));

// 1. Begin-scherm
const breedte = await in_(() => Math.round(document.getElementById('wt-scraper-host').getBoundingClientRect().width));
ok('het paneel is smal (één kolom)', breedte <= 480, breedte + ' px');
ok('een lege taak toont het begin-scherm', await zien('#wt-begin'));
ok('de tabs zijn weg', !(await zien('.wt-tabs')));
ok('Start staat onderaan in beeld', await zien('#flow-run'));
ok('Pauze en Stop zijn verborgen zolang er niets loopt', !(await zien('#flow-pause')) && !(await zien('#flow-stop')));

// 2. Stap toevoegen
await klik('[data-begin="hand"]'); await p.waitForTimeout(200);
ok('"Stappen zelf kiezen" opent het vak Stap toevoegen', await zien('#tab-hand') && !(await zien('#wt-begin')));
await in_(() => { const z = document.getElementById('wt-scraper-host').shadowRoot.querySelector('#wt-stapzoek'); z.value = 'adres'; z.dispatchEvent(new Event('input')); });
const gefilterd = await in_(() => [...document.getElementById('wt-scraper-host').shadowRoot.querySelectorAll('#wt-quick .sk-b')].filter(b => b.offsetParent).map(b => b.textContent.trim()));
ok('zoeken op "adres" laat "Ga naar adres" zien', gefilterd.includes('Ga naar adres') && gefilterd.length < 6, gefilterd.join(', '));
await klik('[data-quick="goto"]'); await p.waitForTimeout(300);
await in_(u => { const i = document.getElementById('wt-scraper-host').shadowRoot.querySelector('#wt-ask-url'); i.value = u; }, site + '/klant?id={{id}}');
await klik('#wt-ask .wt-btn.primary'); await p.waitForTimeout(400);
ok('na het toevoegen sluit het vak', !(await zien('#tab-hand')));
ok('de stap staat in de lijst', await in_(() => document.getElementById('wt-scraper-host').shadowRoot.querySelectorAll('#flow-steps .stprow').length) === 1);
ok('het begin-scherm is weg zodra er een stap is', !(await zien('#wt-begin')) && await zien('#tab-flow'));

// 3. Menu's
await klik('#wt-meer'); await p.waitForTimeout(150);
ok('⋯ opent het menu', await zien('#wt-meer-menu'));
await klik('#wt-meer-menu [data-meer="instellingen"]'); await p.waitForTimeout(300);
ok('Instellingen gaat open via ⋯', await in_(() => document.getElementById('wt-scraper-host').shadowRoot.querySelector('#wt-instel').open) && !(await zien('#wt-meer-menu')));
await klik('#wt-startmenu-knop'); await p.waitForTimeout(150);
const startopties = await in_(() => [...document.getElementById('wt-scraper-host').shadowRoot.querySelectorAll('#wt-startmenu [data-modus]')].map(b => b.dataset.modus));
ok('het startmenu heeft de vier manieren van starten', JSON.stringify(startopties) === JSON.stringify(['alles', 'test5', 'stap5', 'stap1']), startopties.join(', '));
await klik('#wt-startmenu-knop'); await p.waitForTimeout(100);

// 4. Test 1 regel: stap voor stap
const lijst = path.join(os.tmpdir(), 'pl-cp-lijst.csv'); fs.writeFileSync(lijst, 'id\n1\n2\n3\n');
await p.locator('#flow-file').setInputFiles(lijst); await p.waitForTimeout(600);
await klik('#wt-test');
let stapbalk = false, loopt = false;
for (let k = 0; k < 20 && !(stapbalk && loopt); k++) {
  await p.waitForTimeout(300);
  await in_(() => { const h = document.getElementById('wt-scraper-host'); const a = h.shadowRoot.querySelector('#wt-ask'); if (a && a.style.display !== 'none') { const b = a.querySelector('.wt-btn.primary'); if (b && /ja|start|doorgaan|begin/i.test(b.textContent)) b.click(); } });
  stapbalk = await zien('#stap-balk'); loopt = await zien('#flow-stop');
}
ok('"Test 1 regel" start stap voor stap', stapbalk, await in_(() => (document.getElementById('wt-scraper-host').shadowRoot.querySelector('#stap-balk') || {}).textContent || '').then(t => t.replace(/\s+/g, ' ').slice(0, 120)));
ok('tijdens de run staan Pauze en Stop er, en Test niet', loopt && !(await zien('#wt-test')));
ok('"Test 1 regel" verandert de standaard (Alles automatisch) niet', await in_(() => document.getElementById('wt-scraper-host').shadowRoot.querySelector('#flow-modus').value) === 'alles');
await klik('#flow-stop'); await p.waitForTimeout(800);
ok('geen JavaScript-fouten', fouten.length === 0, fouten.join(' | '));

await ctx.close(); web.close();
const fout = res.filter(r => r.startsWith('FAIL'));
console.log('\n' + (res.length - fout.length) + '/' + res.length + ' geslaagd');
if (fout.length) process.exit(1);
