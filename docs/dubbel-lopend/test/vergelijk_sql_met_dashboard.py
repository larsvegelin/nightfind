"""Vergelijkt de referentie-SQL (DuckDB) met de Excel-export + KPI's van het dashboard, per instelling.
Gebruik: python3 vergelijk_sql_met_dashboard.py <werkmap met data/ en dash/> <pad naar 01_referentie_duckdb.sql>"""
import datetime as dt, json, os, re, sys
import duckdb, openpyxl

ROOT = sys.argv[1]
SQL = sys.argv[2]
DATA, DASH = os.path.join(ROOT, 'data'), os.path.join(ROOT, 'dash')

VOL_COLS = ['kantoorcode', 'agent', 'agent_oms', 'relatienummer', 'naam', 'polisnummer', 'maatschappij', 'branche_code',
            'branche', 'wijzigingsreden', 'ingangsdatum', 'wijzigingsdatum', 'premievervaldatum', 'hoofdvervaldatum',
            'incassobedrag', 'opmaakdatum', 'medewerker', 'wacht_jn', 'medewerker_2', 'dekking', 'polisnr_oude_mij']
PROV_COLS = ['ingangsdatum', 'relatienummer_b', 'relatienummer', 'polisnummer', 'voorletters', 'voorvoegsels', 'achternaam',
             'straat', 'huisnummer', 'huisnummer_toevoeging', 'postcode', 'woonplaats', 'geboortedatum', 'agent', 'branche',
             'maatschappij', 'hoofdvervaldatum', 'termijn', 'verzekerd_bedrag', 'gewicht', 'kenteken', 'meldcode', 'kilometrage',
             'cataloguswaarde', 'dagwaarde', 'bruto_premie', 'netto_premie', 'assurantiebelasting', 'incassobedrag',
             'bm_terugvaltrede', 'gezinssamenstelling', 'dekking_1', 'polis_dekking_1', 'soort_relatie', 'polisnr_oude_mij',
             'wijzigingsreden', 'kantoorcode']

def read_exp(path, ncols):
    rows = []
    with open(path, encoding='utf-8', newline='') as f:
        lines = f.read().split('\n')
    for i, line in enumerate(lines):
        line = line[:-1] if line.endswith('\r') else line
        if i == 0 or not line:
            continue
        cells = line.split('\t')
        cells = (cells + [None] * ncols)[:ncols]
        rows.append([i + 1] + cells)
    return rows

def load(con, prov_file):
    con.execute('DROP TABLE IF EXISTS stg_vocol'); con.execute('DROP TABLE IF EXISTS stg_proco')
    script = open(SQL, encoding='utf-8').read()
    con.execute(script)  # maakt (lege) staging + alle views
    con.executemany(f'INSERT INTO stg_vocol VALUES ({",".join(["?"] * 22)})', read_exp(os.path.join(DATA, 'VOCOL_test.exp'), 21))
    extended = 'reden' in prov_file
    prov_rows = read_exp(os.path.join(DATA, prov_file), 37 if extended else 35)
    if not extended:
        prov_rows = [r + [None, None] for r in prov_rows]
    con.executemany(f'INSERT INTO stg_proco VALUES ({",".join(["?"] * 38)})', prov_rows)

def norm(v):
    if v is None: return ''
    if isinstance(v, (dt.datetime, dt.date)): return v.strftime('%Y-%m-%d')
    if isinstance(v, float) and v.is_integer(): return str(int(v))
    return str(v)

EXPORT_MAP = {
    'Dubbel lopend': 'dubbel_lopend', 'Controle': 'controle', 'Relatienr PROV': 'relatienr_prov', 'Polisnr PROV': 'polisnr_prov',
    'Ingangsdatum PROV': 'ingangsdatum_prov', 'Naam': 'naam', 'Branche PROV': 'branche_prov', 'Maatschappij PROV': 'maatschappij_prov',
    'Wijzigingsreden PROV': 'wijzigingsreden_prov', 'Relatienr volmacht (X.ZOEKEN)': 'relatienr_vol', 'Polisnr volmacht': 'polisnr_vol',
    'Ingangsdatum volmacht': 'ingangsdatum_vol', 'Maatschappij volmacht': 'maatschappij_vol', 'Branche volmacht': 'branche_vol',
    'Wijzigingsreden volmacht': 'wijzigingsreden_vol', 'Treffers': 'treffers', 'Postcode': 'postcode', 'Woonplaats': 'woonplaats',
    'Kenteken': 'kenteken', 'Agent PROV': 'agent_prov', 'Hoofdvervaldatum PROV': 'hoofdvervaldatum_prov',
    'Kantoorcode volmacht': 'kantoorcode_vol', 'Medewerker volmacht': 'medewerker_vol', 'Alle volmacht polisnrs': 'alle_vol_polisnrs',
    'Alle volmacht relatienrs': 'alle_vol_relatienrs', 'Regels in PROV': 'regels_prov', 'Rij PROV': 'rij_prov', 'Rij volmacht': 'rij_vol'}
DATE_TEXT = {'ingangsdatum_prov': 'ingangsdatum_prov_tekst', 'ingangsdatum_vol': 'ingangsdatum_vol_tekst',
             'hoofdvervaldatum_prov': 'hoofdvervaldatum_prov_tekst'}

def num(s):
    return int(s.replace('.', '')) if s else 0

con = duckdb.connect()
loaded = None
all_ok = True
for cfg_file in sorted(f for f in os.listdir(DASH) if f.endswith('.json')):
    res = json.load(open(os.path.join(DASH, cfg_file)))
    c = res['config']
    if loaded != c['prov']:
        load(con, c['prov']); loaded = c['prov']
    con.execute('DELETE FROM dl_param')
    con.execute('INSERT INTO dl_param VALUES (?, ?, ?, ?, ?, ?, ?)', [
        c['smart'], c['royed'], c.get('groupBy', 'kantoor'), c.get('provFrom'), c.get('provTo'), c.get('volFrom'), c.get('volTo')])
    con.execute('DELETE FROM dl_reden_override')
    for k in c.get('toggle', []):
        # het dashboard draait de standaardwaarde om; hier zetten we de omgedraaide waarde vast
        std = con.execute('SELECT dl_reden_standaard(?)', [k]).fetchone()[0]
        con.execute('INSERT INTO dl_reden_override VALUES (?, ?)', [k, not std])

    # --- per polis vergelijken met de export ---
    wb = openpyxl.load_workbook(os.path.join(DASH, c['id'] + '.xlsx'), read_only=True)
    sheet = wb[wb.sheetnames[1]]
    it = sheet.iter_rows(values_only=True)
    header = next(it)
    exp_rows = [dict(zip(header, r)) for r in it]
    cols = list(con.execute('SELECT * FROM dl_resultaat_gefilterd LIMIT 0').fetch_df().columns)
    sql_rows = con.execute('SELECT * FROM dl_resultaat_gefilterd ORDER BY rij_prov').fetchall()
    sql_by = {norm(r[cols.index('rij_prov')]): dict(zip(cols, r)) for r in sql_rows}
    diffs, checked_cols = [], set()
    exp_keys = set()
    for er in exp_rows:
        key = norm(er['Rij PROV']); exp_keys.add(key)
        sr = sql_by.get(key)
        if sr is None:
            diffs.append(f'rij {key}: niet in SQL'); continue
        for label, v in er.items():
            col = 'groep' if label in ('Kantoor', 'Agent') else EXPORT_MAP.get(label)
            if not col: continue
            checked_cols.add(col)
            sv = sr[col]
            if col in DATE_TEXT and sv is None:
                sv = sr[DATE_TEXT[col]]
            if norm(v) != norm(sv):
                diffs.append(f'rij {key} {col}: dashboard={norm(v)!r} sql={norm(sv)!r}')
    for key in set(sql_by) - exp_keys:
        diffs.append(f'rij {key}: alleen in SQL')

    # --- KPI's, groepen en tellers ---
    kpi = con.execute("SELECT prov_polissen, dubbel_lopend, goed, checken, niet_gevonden FROM dl_kpi WHERE groep = 'Totaal'").fetchone() or (0, 0, 0, 0, 0)
    dash_kpi = tuple(int(res['kpi'][k]) for k in ('alle', 'dubbel', 'goed', 'checken', 'nb'))
    if kpi != dash_kpi: diffs.append(f'KPI totaal: dashboard={dash_kpi} sql={kpi}')
    sql_groups = dict(con.execute("SELECT groep, dubbel_lopend FROM dl_kpi WHERE groep <> 'Totaal'").fetchall())
    for ch in res['chips']:
        if ch['g'] == '__all': continue
        if sql_groups.get(ch['label'], 0) != int(ch['dub']):
            diffs.append(f"groep {ch['label']}: dashboard={ch['dub']} sql={sql_groups.get(ch['label'])}")
    if len([c2 for c2 in res['chips'] if c2['g'] != '__all']) != len(sql_groups):
        diffs.append(f'aantal groepen: dashboard={len(res["chips"]) - 1} sql={len(sql_groups)}')
    t = con.execute('SELECT * FROM dl_tellers').fetchone()
    tn = [d[0] for d in con.description]
    T = dict(zip(tn, t))
    m = re.search(r'([\d.]+) volmachtregels, waarvan ([\d.]+) met een oud polisnummer(?: \(([\d.]+)× .*?genegeerd\))? · ([\d.]+) unieke PROV-polissen(?: · ([\d.]+) PROV-regels zonder polisnummer)?', res['meta'])
    dash_t = {'vol_regels': num(m.group(1)), 'vol_regels_met_oud_polisnr': num(m.group(2)), 'vol_regels_plaatsvervanger': num(m.group(3) or ''),
              'prov_polissen': num(m.group(4)), 'prov_regels_zonder_polisnr': num(m.group(5) or '')}
    if c['royed']:
        mv = re.search(r'VOCOL: ([\d.]+) van ([\d.]+) volmachtpolissen', res['royed'])
        dash_t['vol_records_geroyeerd'] = num(mv.group(1)); dash_t['vol_records_met_oud_polisnr'] = num(mv.group(2))
        mp = re.search(r'PROCO: ([\d.]+) PROV-polis', res['royed'])
        if mp: dash_t['prov_polissen_geroyeerd'] = num(mp.group(1))
    for k, v in dash_t.items():
        if T[k] != v: diffs.append(f'teller {k}: dashboard={v} sql={T[k]}')
    pm = re.search(r'([\d.]+) regels', res['provCard'])
    if pm and num(pm.group(1)) != T['prov_regels']: diffs.append(f"PROV-regels: dashboard={pm.group(1)} sql={T['prov_regels']}")

    ok = not diffs
    all_ok &= ok
    print(f"{c['id']}: {'OK ' if ok else 'VERSCHIL'} | {len(exp_rows)} polissen vergeleken, {len(checked_cols)} kolommen | KPI {kpi} | "
          f"tellers {dict((k, T[k]) for k in dash_t)}")
    for d in diffs[:15]:
        print('    ', d)
    if len(diffs) > 15: print(f'     … en nog {len(diffs) - 15}')
print('ALLES GELIJK' if all_ok else 'ER ZIJN VERSCHILLEN')
