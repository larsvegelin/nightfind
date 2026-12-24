"""Vergelijkt de hulpfuncties: dashboard (JS uit de HTML) vs DuckDB-macro's vs letterlijke simulatie van de T-SQL-functies.
Gebruik: python3 vergelijk_hulpfuncties.py <dubbel-lopend-check.html> <01_referentie_duckdb.sql> <werkmap>"""
import json, random, re, subprocess, sys, os, datetime as dt
import duckdb

HTML, DUCKSQL, WORK = sys.argv[1], sys.argv[2], sys.argv[3]
random.seed(7)

# ------------------------------------------------------------------ corpus
keys = ['', ' ', '0', '00', '000', '0001004', '1004', 'AB-1005', 'ab 1005', 'ab.1030', '10.22', '10-23', '1023 ', ' 0116', '116',
        '0-0', '.', '-', '/_,', '00A', 'A00', '0 0 1', 'é01', '#12', '12#', '1,000', '0,5', 'x', 'X', '  007  ', '0.0.7']
alpha = '0123456789 .-/_,AbXé#'
keys += [''.join(random.choice(alpha) for _ in range(random.randint(0, 10))) for _ in range(3000)]
oud = ['onbekend', 'Onbekend', 'ONBEKEND ', 'n.v.t.', 'N.V.T', 'nvt', 'n.b.', 'NB', 'na', 'N/A', 'geen', 'niet bekend', 'Niet van toepassing',
       'leeg', 'nihil', 'none', 'NULL', 'nieuw', 'Nieuw!', 'x', 'XX', 'xxx', 'xxxx', '-', '--', '?', '...', '0', '0000', '0-0', '0.00',
       '1', '01', 'a', '123', 'onbekend1', 'é', 'Ö', 'ñ']
oud += [''.join(random.choice('onbekdtv.-/ 0123xNBé') for _ in range(random.randint(0, 9))) for _ in range(2000)]
reasons = ['', '40', '049', '0040', '4', '1234', '41 Royement', '41-royement', 'Herstel royement', 'royement', 'ROYEMENT DOOR CLIENT',
           'Royering', '  Royement   door\tclient ', '00', '0', '000', 'terugdraaien royement', 'Royement ongedaan', '45abc', '450',
           '39', '50', '049 einde', '1000 royement', 'geroyeerd', 'Royeren', 'Wijziging', 'Nieuwe polis', 'Overlijden', '7 royement',
           '044', '0049', '00049', '999', '0999', '10000']
reasons += [random.choice(['', '0', '00', '4', '40', '49', '123', '1234']) + random.choice(['', ' ', '-', 'x']) +
            random.choice(['', 'royement', 'Herstel royement', 'nieuw', 'ROYERING', 'ongedaan']) for _ in range(1500)]
dates = ['', '1-9-2008', '01-09-2008', '1/9/08', '1.9.2008', '1 9 2008', '2008-09-01', '2008/9/1', '2008.9.1', '01092008', '19012019',
         '20190101', '20191399', '45000', '45000.75', '0', '2958465', '2958466', '13-13-2020', '29-2-2021', '29-2-2020', '31-4-2020',
         '1-1-49', '1-1-50', '1-1-1899', '1-1-2201', '1-1-2200', '1-2-2020 10:00', '1-2-2020T10', '2020-02-01 00:00:00', 'abc',
         '1-2-202', '1-2-20201', '12-2020', '1--2-2020', ' 1-2-2020 ', '01-01-0000', '00000000', '31122019', '99999999', '1.5',
         '20190101.0', '1-2-20 x', '010203', '1/2/3', '2019-13-01', '2019-1-32', '19000101', '22001231', '22001232', '00020190101',
         '1-1-2020abc', '1-1-20abc', '1-1-2020 ', '\u00a01-1-2020']
for _ in range(3000):
    d, m, y = random.randint(0, 32), random.randint(0, 13), random.choice([random.randint(1890, 2210), random.randint(0, 99)])
    f = random.random()
    if f < 0.3: s = f'{d}-{m}-{y}'
    elif f < 0.45: s = f'{d:02d}/{m:02d}/{y}'
    elif f < 0.55: s = f'{y}-{m}-{d}'
    elif f < 0.65: s = f'{d:02d}{m:02d}{y:04d}'
    elif f < 0.75: s = f'{y:04d}{m:02d}{d:02d}'
    elif f < 0.85: s = str(random.randint(0, 3000000)) + random.choice(['', '.5', '.25'])
    else: s = f'{d}.{m}.{y}' + random.choice(['', ' 10:00', 'x', ' '])
    dates.append(s)
corpus = {'key': keys, 'oud': oud, 'reason': reasons, 'date': dates}
json.dump(corpus, open(os.path.join(WORK, 'corpus.json'), 'w'))

# ------------------------------------------------------------------ JS (uit de HTML)
html = open(HTML, encoding='utf-8').read()
def grab(start, end):
    i = html.index(start); j = html.index(end, i); return html[i:j]
js = '\n'.join([
    grab('const pad = ', '\n\nfunction colLetter'),
    grab('// Datums intern', '/* ---------- Kolommen'),
    grab('// Waarden in "Polisnr. oude mij."', 'function collectReasons'),
])
js += r"""
const corpus = JSON.parse(require('fs').readFileSync(process.argv[2], 'utf8'));
const out = {
  key_smart: corpus.key.map(v => normKey(v.trim ? v.trim() : v, true)),
  key_exact: corpus.key.map(v => normKey(v.trim ? v.trim() : v, false)),
  placeholder: corpus.oud.map(v => isPlaceholder(v.trim())),
  reason_key: corpus.reason.map(v => normReason(v)),
  reason_royed: corpus.reason.map(v => reasonDefault(v)),
  date: corpus.date.map(v => { const r = parseDate(v.trim()); return typeof r === 'number' ? fmtDate(r) : null; })
};
process.stdout.write(JSON.stringify(out));
"""
open(os.path.join(WORK, 'helpers.js'), 'w', encoding='utf-8').write(js)
JS = json.loads(subprocess.check_output(['node', os.path.join(WORK, 'helpers.js'), os.path.join(WORK, 'corpus.json')]))

# ------------------------------------------------------------------ DuckDB-macro's
con = duckdb.connect()
con.execute(open(DUCKSQL, encoding='utf-8').read())
def duck(expr, vals):
    con.execute('CREATE OR REPLACE TEMP TABLE c(i INTEGER, v VARCHAR)')
    con.executemany('INSERT INTO c VALUES (?, ?)', list(enumerate(vals)))
    return [r[0] for r in con.execute(f'SELECT {expr} FROM c ORDER BY i').fetchall()]
DK = {
  'key_smart': duck('dl_sleutel(v, TRUE)', keys), 'key_exact': duck('dl_sleutel(v, FALSE)', keys),
  'placeholder': duck('dl_is_plaatsvervanger(dl_t(v))', oud),
  'reason_key': duck('dl_reden_sleutel(v)', reasons), 'reason_royed': duck('dl_reden_standaard(v)', reasons),
  'date': [d.strftime('%d-%m-%Y') if d else None for d in duck('dl_datum(v)', dates)],
}

# ------------------------------------------------------------------ simulatie van de T-SQL-functies (letterlijk nagebouwd)
def patindex_not(chars, s):              # PATINDEX('%[^chars]%', s) -> 1-based, 0 = niet gevonden
    for i, ch in enumerate(s, 1):
        if ch not in chars: return i
    return 0
def rtrim_sp(s): return s.rstrip(' ')
def LEN(s): return len(rtrim_sp(s))      # LEN negeert spaties aan het eind
def substring(s, start, n):              # SUBSTRING(s, start, n), 1-based
    if start < 1: n += start - 1; start = 1
    return s[start - 1:start - 1 + max(n, 0)]
DIG = set('0123456789')
def t_dl_t(x):
    if x is None: return ''
    for ch in ('\u00a0', '\t', '\r', '\n'): x = x.replace(ch, ' ')
    return x.strip(' ')
def t_sleutel(x, slim):
    s = t_dl_t(x).upper()
    if not slim or s == '': return s
    for ch in ' .-/_,': s = s.replace(ch, '')
    if s == '': return ''
    if patindex_not('0', s) == 0: return '0'
    return substring(s, patindex_not('0', s), 4000)
def t_alfanum(x):
    u = (x or '').upper()
    return ''.join(c for c in u if c in 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789')
PL = {'ONBEKEND', 'ONB', 'NVT', 'NB', 'NA', 'GEEN', 'NIETBEKEND', 'NIETVANTOEPASSING', 'LEEG', 'NIHIL', 'NONE', 'NULL', 'NIEUW', 'X', 'XX', 'XXX'}
def t_plaatsvervanger(x):
    a = t_alfanum(x)
    return patindex_not('0', a) == 0 or a in PL
def t_reden_sleutel(x):
    s = t_dl_t(x).replace(' ', ' \x01').replace('\x01 ', '').replace('\x01', '')
    return s.lower()
def t_reden_standaard(x):
    s = t_dl_t(x)
    cijfers = s[:patindex_not(DIG, s + 'x') - 1]
    if cijfers != '':
        kern = substring(cijfers, patindex_not('0', cijfers + 'x'), 4000)
        if LEN(kern) <= 3:
            return 40 <= int(kern or '0') <= 49
    l = s.lower()
    if 'herstel' in l or 'ongedaan' in l or 'terugdraai' in l: return False
    return any(w in l for w in ('royement', 'royering', 'geroyeerd', 'royeren'))
def t_ymd(y, m, d):
    if y is None or m is None or d is None: return None
    if not (1900 <= y <= 2200 and 1 <= m <= 12 and 1 <= d <= 31): return None
    try: return dt.date(y, m, d)
    except ValueError: return None
def try_int(s):
    return int(s) if s != '' and s.isdigit() else (0 if s == '' else None)   # TRY_CAST('' AS INT) = 0
def t_datum(x):
    s = t_dl_t(x)
    if s == '': return None
    la = patindex_not(DIG, s + 'x') - 1
    s1 = ord(substring(s, la + 1, 1)) if substring(s, la + 1, 1) else None
    r1 = substring(s, la + 2, 4000)
    lb = patindex_not(DIG, r1 + 'x') - 1
    s2 = ord(substring(r1, lb + 1, 1)) if substring(r1, lb + 1, 1) else None
    r2 = substring(r1, lb + 2, 4000)
    lc = patindex_not(DIG, r2 + 'x') - 1
    a = try_int(s[:la if 1 <= la <= 9 else 0]); b = try_int(r1[:lb if 1 <= lb <= 9 else 0]); c = try_int(r2[:lc if 1 <= lc <= 9 else 0])
    if 1 <= la <= 2 and s1 in (45, 47, 46, 32) and 1 <= lb <= 2 and s2 in (45, 47, 46, 32) and lc in (2, 4):
        d = t_ymd(c + (2000 if c < 50 else 1900) if c < 100 else c, b, a)
        if d: return d
    if la == 4 and s1 in (45, 47, 46) and 1 <= lb <= 2 and s2 in (45, 47, 46) and 1 <= lc <= 2:
        d = t_ymd(a, b, c)
        if d: return d
    if LEN(s) == 8 and patindex_not(DIG, s) == 0 and s[:2] not in ('19', '20'):
        d = t_ymd(int(s[4:8]), int(s[2:4]), int(s[:2]))
        if d: return d
    if (s[:1] in DIG and s[-1:] in DIG and LEN(s) - LEN(s.replace('.', '')) <= 1
            and patindex_not(DIG, s.replace('.', '')) == 0 and LEN(s) <= 28):
        from decimal import Decimal
        v = Decimal(s)
        if v == v.to_integral_value(rounding='ROUND_FLOOR') and 19000101 <= v <= 22001231:
            d = t_ymd(int(v // 10000), int(v // 100) % 100, int(v) % 100)
            if d: return d
        if 0 < v < 2958466:
            return dt.date(1899, 12, 30) + dt.timedelta(days=int(v.to_integral_value(rounding='ROUND_FLOOR')))
    return None
TS = {
  'key_smart': [t_sleutel(v, True) for v in keys], 'key_exact': [t_sleutel(v, False) for v in keys],
  'placeholder': [t_plaatsvervanger(t_dl_t(v)) for v in oud],
  'reason_key': [t_reden_sleutel(v) for v in reasons], 'reason_royed': [t_reden_standaard(v) for v in reasons],
  'date': [d.strftime('%d-%m-%Y') if d else None for d in (t_datum(v) for v in dates)],
}

# ------------------------------------------------------------------ vergelijken
src = {'key_smart': keys, 'key_exact': keys, 'placeholder': oud, 'reason_key': reasons, 'reason_royed': reasons, 'date': dates}
total_bad = 0
for k in JS:
    for name, other in (('DuckDB', DK), ('T-SQL', TS)):
        bad = [(src[k][i], JS[k][i], other[k][i]) for i in range(len(JS[k])) if JS[k][i] != other[k][i]]
        total_bad += len(bad)
        print(f'{k:13s} {name:6s}: {len(JS[k]) - len(bad):5d}/{len(JS[k])} gelijk' + ('' if not bad else '  VOORBEELDEN: ' + '; '.join(f'{v!r}: js={a!r} {name}={b!r}' for v, a, b in bad[:4])))
print('TOTAAL VERSCHILLEN:', total_bad)
