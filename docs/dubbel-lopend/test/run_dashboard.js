// Draait het dashboard headless voor een reeks instellingen en bewaart KPI's, tellers en de Excel-export.
const { chromium } = require('playwright');
const fs = require('fs'), path = require('path');
// Gebruik: node run_dashboard.js <werkmap met data/> <pad naar dubbel-lopend-check.html> <pad naar xlsx.full.min.js>
const [ROOT, HTML, LIB] = process.argv.slice(2).map(p => path.resolve(p));
const DATA = path.join(ROOT, 'data'), OUT = path.join(ROOT, 'dash');
fs.mkdirSync(OUT, { recursive: true });

const CONFIGS = [
  { id: 'C1', prov: 'PROCO_test.exp', smart: true, royed: true },
  { id: 'C2', prov: 'PROCO_test.exp', smart: false, royed: true },
  { id: 'C3', prov: 'PROCO_test.exp', smart: true, royed: false },
  { id: 'C4', prov: 'PROCO_test.exp', smart: false, royed: false },
  { id: 'C5', prov: 'PROCO_test_reden.exp', smart: true, royed: true },
  { id: 'C6', prov: 'PROCO_test_reden.exp', smart: true, royed: true, toggle: ['herstel royement', 'royement door client', '4'] },
  { id: 'C7', prov: 'PROCO_test.exp', smart: true, royed: true, groupBy: 'agent' },
  { id: 'C8', prov: 'PROCO_test.exp', smart: true, royed: true, provFrom: '2010-01-01', provTo: '2020-12-31', volFrom: '2020-01-01' }
];

(async () => {
  const browser = await chromium.launch();
  for (const c of CONFIGS) {
    const ctx = await browser.newContext({ viewport: { width: 1440, height: 1000 }, acceptDownloads: true });
    const page = await ctx.newPage();
    const errors = [];
    page.on('pageerror', e => errors.push(e.message));
    await page.route(/cdn\.|cdnjs\./, r => r.fulfill({ body: fs.readFileSync(LIB), contentType: 'application/javascript' }));
    await page.goto('file://' + HTML);
    await page.waitForFunction(() => !!window.XLSX);
    await page.setInputFiles('.ds[data-ds="vol"] input', [path.join(DATA, 'VOCOL_test.exp'), path.join(DATA, c.prov)]);
    await page.waitForSelector('#resBody:not([hidden])', { timeout: 120000 });
    if (!c.smart) await page.uncheck('#optSmart');
    if (!c.royed) await page.uncheck('#optRoyed');
    if (c.groupBy === 'agent') await page.click('#groupBy button[data-v="agent"]');
    if (c.toggle) {
      await page.click('#royedList summary');
      for (const k of c.toggle) await page.click(`#reasons .rsn[data-k="${k}"]`);
    }
    for (const [sel, key] of [['#fProvFrom', 'provFrom'], ['#fProvTo', 'provTo'], ['#fVolFrom', 'volFrom'], ['#fVolTo', 'volTo']]) {
      if (c[key]) { await page.fill(sel, c[key]); await page.dispatchEvent(sel, 'change'); }
    }
    await page.selectOption('#fStatus', 'alle');
    const res = {
      config: c,
      files: { vol: await page.textContent('.ds[data-ds="vol"] .fname'), prov: await page.textContent('.ds[data-ds="prov"] .fname') },
      kpi: await page.$$eval('.kpi', els => Object.fromEntries(els.map(e => [e.dataset.s, e.querySelector('.k-v').textContent.replace(/\./g, '')]))),
      kpiSub: await page.$$eval('.kpi', els => Object.fromEntries(els.map(e => [e.dataset.s, e.querySelector('.k-s').textContent]))),
      chips: await page.$$eval('.chip', els => els.map(e => ({ g: e.dataset.g, label: e.querySelector('span').textContent, dub: e.querySelector('.c').textContent.replace(/\./g, '') }))),
      meta: (await page.textContent('#formula')).replace(/\s+/g, ' ').trim(),
      royed: await page.textContent('#royedSummary'),
      reasons: await page.$$eval('#reasons .rsn', bs => bs.map(b => ({ key: b.dataset.k, on: b.classList.contains('on'), text: b.textContent.trim().replace(/\s+/g, ' ') }))),
      volCard: (await page.textContent('.ds[data-ds="vol"] .ds-meta')).replace(/\s+/g, ' ').trim(),
      provCard: (await page.textContent('.ds[data-ds="prov"] .ds-meta')).replace(/\s+/g, ' ').trim(),
      errors
    };
    const [dl] = await Promise.all([page.waitForEvent('download'), page.click('#btnExport')]);
    await dl.saveAs(path.join(OUT, `${c.id}.xlsx`));
    fs.writeFileSync(path.join(OUT, `${c.id}.json`), JSON.stringify(res, null, 1));
    console.log(c.id, JSON.stringify(res.kpi), '|', res.meta.slice(80, 260), '| errors:', errors.length);
    await ctx.close();
  }
  await browser.close();
})().catch(e => { console.error(e); process.exit(1); });
