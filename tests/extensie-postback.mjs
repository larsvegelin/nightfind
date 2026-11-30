/*
 * Test: een flow op een ASP.NET-achtig portaal met postbacks (extensie 1.51).
 *
 *   node tests/extensie-postback.mjs
 *   FLOW=pad/naar/taak.json IDS='{"wijzig":"…"}' node tests/extensie-postback.mjs   (eigen taak en id's)
 *
 * De flow (tests/fixtures/flow-postback.json) wordt geïmporteerd via "Taak importeren", net als in het
 * paneel. Hij doet per regel: Ga naar adres uit "Linkje" → wachten → Wijzigen (postback) → wachten →
 * e-mail invullen → Titulatuur en Aanhef aanklikken → keuze "2" → Verzenden (postback) → wachten.
 *
 * Het nagebootste portaal antwoordt traag op een postback (2,5 s), zoals een echt portaal. Gecontroleerd:
 *  1. de taak is te importeren en blijft bewaard;
 *  2. er wordt nooit geklikt terwijl een postback nog loopt (geen dubbele verzoeken);
 *  3. de wachtstappen gebeuren echt op de nieuwe pagina (tijd tussen "Wijzigen" en "Verzenden");
 *  4. een relatie met een extra rij in de tabel: het e-mailadres komt toch in het juiste veld;
 *  5. een "Wijzigen" waarvan de postback pas na 1,8 s start: het wachten begint op de nieuwe pagina opnieuw;
 *  6. een link die niet bestaat (404) en een titulatuur die niet op de pagina staat: die regels worden
 *     overgeslagen, de rest gaat door, en het rapport na afloop noemt per regel de stap en de reden;
 *  7. "Deze opnieuw doen" zet alleen de niet-voltooide regels klaar.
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
const BRON = path.resolve(hier, '..', 'extension');
const FLOW = process.env.FLOW || path.join(hier, 'fixtures', 'flow-postback.json');
const ID = Object.assign({ wijzig: 'm_MC_btnWijzig', email: 'm_MC_k1_5001', tit: 'm_MC_row1_7001', aanhef: 'm_MC_row1_7002', keuze: 'm_MC_k2_6001', pad: '/portaal/' }, JSON.parse(process.env.IDS || '{}'));
const SCHAAL = Number(process.env.SCHAAL || 0.1);   // wachtstappen korter, zodat de test niet minuten duurt
const naam = id => id.replace(/^m_MC_/, 'm$MC$');

const exe = process.env.PARSELAB_CHROMIUM || (fs.existsSync('/opt/pw-browsers/chromium') ? '/opt/pw-browsers/chromium' : undefined);
const profiel = fs.mkdtempSync(path.join(os.tmpdir(), 'pl-pb-'));
const EXT = fs.mkdtempSync(path.join(os.tmpdir(), 'pl-pb-kopie-'));
fs.cpSync(BRON, EXT, { recursive: true });
const mf = JSON.parse(fs.readFileSync(path.join(EXT, 'manifest.json'), 'utf8'));
mf.host_permissions = ['http://127.0.0.1/*'];
fs.writeFileSync(path.join(EXT, 'manifest.json'), JSON.stringify(mf, null, 2));

// ---------- Het nagebootste portaal ----------
const POORT = Number(process.env.PARSELAB_PB_PORT || 9131);
const site = 'http://127.0.0.1:' + POORT;
const NIET_GEVONDEN = new Set(['71105404']);
const EXTRA_RIJ = new Set(['71105011']);     // deze relatie heeft een rij extra boven in de tabel
const LATE_POSTBACK = new Set(['71105030']); // "Wijzigen" start de postback pas na 1,8 s
const opgeslagen = {}, bezig = {}, overlap = [], tijden = {};
const sleep = ms => new Promise(r => setTimeout(r, ms));
const pagina = (titel, body) => '<!doctype html><meta charset="utf-8"><title>' + titel + '</title><body style="font:14px system-ui;margin:20px"><script>function MutExChkList(){}</script>' + body + '</body>';
const radio = (groep, id, waarde) => '<span><input type="radio" id="' + id + '" name="' + groep + '" value="' + waarde + '"><label for="' + id + '">' + waarde + '</label></span> ';
function bekijk(rel, melding) {
  const laat = LATE_POSTBACK.has(rel) ? ' onclick="event.preventDefault();var b=this;setTimeout(function(){b.form.requestSubmit(b)},1800)"' : '';
  return pagina('Relatie ' + rel, '<form method="post" action="Zoeken.aspx?tab=relatie"><h1>Relatie ' + rel + '</h1>' + (melding ? '<p id="melding">' + melding + '</p>' : '') +
    '<input type="submit" name="' + naam(ID.wijzig) + '" value="Wijzigen" id="' + ID.wijzig + '" class="btn-block btn-primary button_mutatie padding_10"' + laat + '></form>');
}
function bewerk(rel) {
  const rijen = [];
  if (EXTRA_RIJ.has(rel)) rijen.push('<tr><td>Extra veld</td><td></td><td class="cel"></td><td><input type="text" name="m$MC$k1_extra" id="m_MC_k1_extra" class="field form-control"></td></tr>');
  for (let r = 1; r <= 60; r++) {
    if (r === 36) rijen.push('<tr><td>E-mail adres</td><td></td><td class="cel"></td><td><input name="' + naam(ID.email) + '" type="text" id="' + ID.email + '" class="field form-control"></td></tr>');
    else if (r === 40) rijen.push('<tr id="' + ID.tit + '"><td>Titulatuur</td><td></td><td class="cel">' + radio('tit', 'tit_1', 'Dhr.') + radio('tit', 'tit_2', 'Mevr.') + radio('tit', 'tit_3', 'Fam.') + '</td><td></td></tr>');
    else if (r === 41) rijen.push('<tr id="' + ID.aanhef + '"><td>Aanhef</td><td></td><td class="cel">' + radio('aanhef', 'ah_1', 'Geachte heer') + radio('aanhef', 'ah_2', 'Geachte mevrouw') + '</td><td></td></tr>');
    else if (r === 51) rijen.push('<tr><td>Keuze</td><td></td><td><table id="' + ID.keuze + '"><tbody><tr><td><span><input id="' + ID.keuze + '_0" type="radio" name="' + naam(ID.keuze) + '" value="1" onclick="MutExChkList(this);"><label for="' + ID.keuze + '_0">1</label></span></td><td><span><input id="' + ID.keuze + '_1" type="radio" name="' + naam(ID.keuze) + '" value="2" onclick="MutExChkList(this);"><label for="' + ID.keuze + '_1">2</label></span></td></tr></tbody></table></td><td></td></tr>');
    else rijen.push('<tr><td>Veld ' + r + '</td><td></td><td class="cel"></td><td><input type="text" name="m$MC$k1_9' + r + '" id="m_MC_k1_9' + r + '" class="field form-control"></td></tr>');
  }
  return pagina('Relatie ' + rel + ' wijzigen', '<form method="post" action="Zoeken.aspx?tab=relatie"><h1>Relatie ' + rel + ' wijzigen</h1><table id="m_MC_tbl1"><tbody>' + rijen.join('') + '</tbody></table>' +
    '<div id="m_MC_pnlVerzendenBtns"><input type="submit" name="m$MC$btnVerzend" value="Verzenden" id="m_MC_btnVerzend" class="btn btn-primary btn-verderrelatie"></div></form>');
}
const rel = req => ((req.headers.cookie || '').match(/rel=(\d+)/) || [])[1] || '';
const web = http.createServer(async (req, r2) => {
  const u = new URL(req.url, site);
  const stuur = (code, html, kop) => { r2.writeHead(code, Object.assign({ 'content-type': 'text/html; charset=utf-8' }, kop || {})); r2.end(html); };
  if (u.pathname.endsWith('/RelatieDetails.aspx')) {
    const n = u.searchParams.get('req') || '';
    if (NIET_GEVONDEN.has(n)) return stuur(404, pagina('Niet gevonden', '<h1>Relatie niet gevonden</h1>'));
    return stuur(302, '', { location: ID.pad + 'Zoeken.aspx?tab=relatie', 'set-cookie': 'rel=' + n + '; Path=/' });
  }
  if (u.pathname.endsWith('/Zoeken.aspx')) {
    const n = rel(req);
    if (req.method === 'GET') { await sleep(400); return stuur(200, n ? bekijk(n) : pagina('Zoeken', '<h1>Zoeken</h1><p>Kies een relatie.</p>')); }
    let body = ''; for await (const d of req) body += d;
    const f = new URLSearchParams(body);
    if (bezig[n]) overlap.push(n + ': ' + [...f.keys()].filter(k => /btn/.test(k)).join(','));
    bezig[n] = (bezig[n] || 0) + 1;
    try {
      await sleep(2500);   // een traag portaal
      if (f.has(naam(ID.wijzig))) { const html = bewerk(n); r2.on('finish', () => { (tijden[n] = tijden[n] || {}).bewerk = Date.now(); }); return stuur(200, html); }
      if (f.has('m$MC$btnVerzend')) {
        (tijden[n] = tijden[n] || {}).verzend = Date.now() - 2500;   // moment dat Verzenden werd ingedrukt
        opgeslagen[n] = { email: f.get(naam(ID.email)) || '', tit: f.get('tit') || '', aanhef: f.get('aanhef') || '', keuze: f.get(naam(ID.keuze)) || '', extra: f.get('m$MC$k1_extra') };
        return stuur(200, bekijk(n, 'Wijziging verzonden'));
      }
      return stuur(200, bekijk(n));
    } finally { bezig[n]--; }
  }
  stuur(404, pagina('404', '<h1>404</h1>'));
});
await new Promise(r => web.listen(POORT, '127.0.0.1', r));

// ---------- De taak: zoals geëxporteerd, met het adres van dit testportaal en kortere wachttijden ----------
const taak = JSON.parse(fs.readFileSync(FLOW, 'utf8').replace(/^﻿/, ''));
const opSite = v => typeof v === 'string' ? v.replace(/^https?:\/\/[^/]+/i, site) : v;
taak.steps.forEach(s => { s.pageUrl = opSite(s.pageUrl); if (s.url) s.url = opSite(s.url); if (s.type === 'wait' && s.ms) s.ms = Math.round(s.ms * SCHAAL); });
taak.startUrl = opSite(taak.startUrl);
const taakPad = path.join(os.tmpdir(), 'pl-pb-taak.json');
fs.writeFileSync(taakPad, JSON.stringify(taak, null, 2));
const wachtTussen = taak.steps.slice(taak.steps.findIndex(s => s.selector === '#' + ID.wijzig) + 1, taak.steps.findIndex(s => s.selector === '#m_MC_btnVerzend')).filter(s => s.type === 'wait').reduce((a, s) => a + s.ms, 0);

// ---------- Browser met de extensie ----------
const start = exe ? { executablePath: exe } : { channel: 'chromium' };
const ctx = await chromium.launchPersistentContext(profiel, Object.assign({ args: [`--disable-extensions-except=${EXT}`, `--load-extension=${EXT}`, '--no-sandbox'], viewport: { width: 1400, height: 950 } }, start));
let sw = ctx.serviceWorkers()[0];
if (!sw) { try { sw = await ctx.waitForEvent('serviceworker', { timeout: 30000 }); } catch (e) { ok('extensie geladen', false, 'geen service worker'); await ctx.close(); web.close(); process.exit(1); } }
const p = await ctx.newPage();
const paginaFouten = []; p.on('pageerror', e => paginaFouten.push(e.message));
const paneel = sel => p.evaluate(s => { const h = document.getElementById('wt-scraper-host'); const el = h && h.shadowRoot.querySelector(s); return el ? el.textContent.replace(/\s+/g, ' ').trim() : null; }, sel).catch(() => null);
const klik = sel => p.evaluate(s => { const h = document.getElementById('wt-scraper-host'); const el = h && h.shadowRoot.querySelector(s); if (!el) return false; el.click(); return true; }, sel).catch(() => false);
async function openPaneel(url) {
  await p.goto(url, { waitUntil: 'load' }); await p.bringToFront(); await p.waitForTimeout(250);
  const zichtbaar = () => p.evaluate(() => { const h = document.getElementById('wt-scraper-host'); return !!h && getComputedStyle(h).display !== 'none' && h.getBoundingClientRect().width > 0; });
  for (let k = 0; k < 30 && !(await zichtbaar()); k++) {
    if (k % 10 === 0) { const tabId = await sw.evaluate(async u => { const t = (await chrome.tabs.query({})).find(x => (x.url || '').startsWith(u)); return t ? t.id : null; }, url); await sw.evaluate(async i => { try { await togglePanel({ id: i, url: undefined }); } catch (e) {} }, tabId); }
    await p.waitForTimeout(500);
  }
  if (!(await zichtbaar())) throw new Error('paneel niet zichtbaar op ' + url);
  await p.waitForTimeout(600);
}

await openPaneel(site + ID.pad + 'Zoeken.aspx?tab=relatie');

// 1. Taak importeren
await p.evaluate(() => { const r = document.getElementById('wt-scraper-host').shadowRoot; const b = r.querySelector('#flow-alleweg'); if (b) b.click(); });
await p.waitForTimeout(200); await klik('#wt-ask .wt-btn.primary'); await p.waitForTimeout(300);
await p.locator('#flow-import').setInputFiles(taakPad);
await p.waitForTimeout(800);
const logImport = await paneel('#flow-log') || '';
ok('taak geïmporteerd', new RegExp('Taak geïmporteerd: ' + taak.steps.length + ' stappen').test(logImport), logImport.slice(0, 120));
const bewaard = await sw.evaluate(async () => { const a = await chrome.storage.local.get(null); const k = Object.keys(a).find(x => a[x] && Array.isArray(a[x].steps) && x !== 'wt-run'); return k ? a[k].steps.length : 0; });
ok('de geïmporteerde taak is meteen bewaard', bewaard === taak.steps.length, bewaard);

// De lijst, met ";" zoals Nederlandse Excel hem opslaat.
const link = n => site + ID.pad + 'RelatieDetails.aspx?req=' + n + '&s=A&origin=10002';
const LIJST = [
  ['71105009', 'a@voorbeeld.nl', 'Dhr.', 'Geachte heer'],
  ['71105011', 'b@voorbeeld.nl', 'Mevr.', 'Geachte mevrouw'],   // extra rij in de tabel
  ['71105404', 'c@voorbeeld.nl', 'Dhr.', 'Geachte heer'],       // link bestaat niet
  ['71105020', 'd@voorbeeld.nl', 'Prof.', 'Geachte heer'],      // titulatuur staat niet op de pagina
  ['71105030', 'e@voorbeeld.nl', 'Fam.', 'Geachte mevrouw']     // postback start pas na 1,8 s
];
const csvPad = path.join(os.tmpdir(), 'pl-pb-lijst.csv');
fs.writeFileSync(csvPad, 'Linkje;Relatie->E-mail adres;Titulatuur;Aanhef\n' + LIJST.map(r => [link(r[0])].concat(r.slice(1)).join(';')).join('\n') + '\n');
await p.locator('#flow-file').setInputFiles(csvPad);
await p.waitForTimeout(800);
ok('de lijst is geladen', /5 regels/.test(await paneel('#flow-csvinfo') || ''), await paneel('#flow-csvinfo'));

// 2. Draaien tot het rapport er staat (de run gaat over veel paginawissels heen)
await sw.evaluate(async () => { await chrome.storage.local.remove(['wt-run', 'pl-rapport']); });
await klik('#flow-run');
const t0 = Date.now(); let rapport = null;
while (Date.now() - t0 < 300000) {
  await p.waitForTimeout(1000);
  await p.evaluate(() => { const h = document.getElementById('wt-scraper-host'); if (!h) return; const ask = h.shadowRoot.querySelector('#wt-ask'); if (ask && ask.style.display !== 'none') { const b = ask.querySelector('.wt-btn.primary'); if (b && /ja|start|doorgaan|begin/i.test(b.textContent)) b.click(); } }).catch(() => {});
  rapport = await sw.evaluate(async () => (await chrome.storage.local.get('pl-rapport'))['pl-rapport'] || null);
  const run = await sw.evaluate(async () => (await chrome.storage.local.get('wt-run'))['wt-run'] || null);
  if (rapport && (!run || !run.running)) break;
}
console.log('  (run duurde ' + Math.round((Date.now() - t0) / 1000) + ' s)');
await p.waitForTimeout(1000);

// 3. Wat kwam er bij het portaal aan?
const zonderExtra = o => o && JSON.stringify({ email: o.email, tit: o.tit, aanhef: o.aanhef, keuze: o.keuze });
ok('regel 1 is helemaal goed verwerkt', zonderExtra(opgeslagen['71105009']) === JSON.stringify({ email: 'a@voorbeeld.nl', tit: 'Dhr.', aanhef: 'Geachte heer', keuze: '2' }), JSON.stringify(opgeslagen['71105009']));
ok('regel 2 (extra rij): e-mail in het juiste veld, het extra veld leeg', JSON.stringify(opgeslagen['71105011']) === JSON.stringify({ email: 'b@voorbeeld.nl', tit: 'Mevr.', aanhef: 'Geachte mevrouw', keuze: '2', extra: '' }), JSON.stringify(opgeslagen['71105011']));
ok('regel 5 (late postback) is helemaal goed verwerkt', zonderExtra(opgeslagen['71105030']) === JSON.stringify({ email: 'e@voorbeeld.nl', tit: 'Fam.', aanhef: 'Geachte mevrouw', keuze: '2' }), JSON.stringify(opgeslagen['71105030']));
ok('regel 3 en 4 zijn niet verzonden', !opgeslagen['71105404'] && !opgeslagen['71105020'], Object.keys(opgeslagen).join(', '));
ok('nooit geklikt terwijl een postback nog liep', overlap.length === 0, overlap.join(' | '));
const gaten = Object.keys(tijden).filter(n => tijden[n].bewerk && tijden[n].verzend).map(n => n + ': ' + (tijden[n].verzend - tijden[n].bewerk) + ' ms');
ok('de wachtstappen tussen Wijzigen en Verzenden gebeurden op de nieuwe pagina (≥ ' + wachtTussen + ' ms)', gaten.length === 3 && Object.keys(tijden).filter(n => tijden[n].verzend).every(n => tijden[n].verzend - tijden[n].bewerk >= wachtTussen * 0.95), gaten.join(', '));

// 4. Het rapport
const regels = rapport ? rapport.regels : [];
ok('rapport: 5 regels, 3 voltooid', regels.length === 5 && regels.filter(x => x.status === 'voltooid').length === 3, JSON.stringify(regels.map(x => x.pass + ':' + x.status)));
const r3 = regels.find(x => x.pass === 3) || {}, r4 = regels.find(x => x.pass === 4) || {};
ok('rapport: regel 3 — stap 1, pagina niet gevonden (HTTP 404)', r3.status === 'niet voltooid' && r3.stap === 1 && /pagina niet gevonden \(HTTP 404\)/.test(r3.reden), JSON.stringify(r3).slice(0, 250));
ok('rapport: regel 4 — bij "Klik op: Titulatuur", waarde staat niet op de pagina', r4.status === 'niet voltooid' && /Titulatuur/.test(r4.naam) && /Prof\..*staat niet op de pagina/.test(r4.reden), JSON.stringify(r4).slice(0, 250));
const kaart = await paneel('#flow-rapport') || '';
ok('het rapport staat in het paneel', /3 van 5 regels voltooid/.test(kaart) && /2 niet voltooid/.test(kaart) && /HTTP 404/.test(kaart) && /Prof\./.test(kaart), kaart.slice(0, 300));
ok('het rapport herkent de regel aan het nummer uit de link', /3req=71105404/.test(kaart) && /4req=71105020/.test(kaart), kaart.slice(0, 300));
if (process.env.SCHERM) {   // schermafbeelding van het rapport (bv. voor de uitleg)
  const box = await p.evaluate(() => { const e = document.getElementById('wt-scraper-host').shadowRoot.querySelector('#flow-rapport'); e.scrollIntoView({ block: 'center' }); const r = e.getBoundingClientRect(); return { x: r.x - 6, y: r.y - 6, width: r.width + 12, height: r.height + 12 }; });
  await p.waitForTimeout(300); await p.screenshot({ path: process.env.SCHERM, clip: box });
}
const logEind = await paneel('#flow-log') || '';
ok('het logboek noemt de niet-voltooide regels', /2 niet helemaal voltooid: 3, 4/.test(logEind), (logEind.match(/\d+ niet helemaal voltooid[^.]*/) || [logEind.slice(-200)])[0]);

// 5. Het rapport blijft staan na opnieuw openen
await openPaneel(site + ID.pad + 'Zoeken.aspx?tab=relatie');
ok('het rapport staat er weer na opnieuw openen', /3 van 5 regels voltooid/.test(await paneel('#flow-rapport') || ''), (await paneel('#flow-rapport') || '').slice(0, 120));

// 6. Alleen de niet-voltooide regels opnieuw
await klik('#flow-rapport [data-rap="opnieuw"]'); await p.waitForTimeout(300); await klik('#wt-ask .wt-btn.primary'); await p.waitForTimeout(600);
const info = await paneel('#flow-csvinfo') || '';
const nuLijst = await sw.evaluate(async () => { const a = await chrome.storage.local.get(null); const k = Object.keys(a).find(x => Array.isArray(a[x]) && a[x].length && a[x][0] && 'Linkje' in a[x][0]); return k ? a[k].map(r => r.Linkje.replace(/.*req=(\d+).*/, '$1')) : []; });
ok('"Deze opnieuw doen" zet regel 3 en 4 klaar', JSON.stringify(nuLijst) === JSON.stringify(['71105404', '71105020']) && /2 regels/.test(info), JSON.stringify(nuLijst) + ' · ' + info.slice(0, 80));
ok('geen JavaScript-fouten op de pagina', paginaFouten.length === 0, paginaFouten.join(' | '));

await ctx.close(); web.close();
const fouten = res.filter(r => r.startsWith('FAIL'));
console.log('\n' + (res.length - fouten.length) + '/' + res.length + ' geslaagd');
if (fouten.length) process.exit(1);
