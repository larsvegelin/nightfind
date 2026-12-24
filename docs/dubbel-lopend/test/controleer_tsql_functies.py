"""Controleert de syntax van elke expressie in de T-SQL-functies (sqlglot kan procedurele T-SQL niet aan, losse expressies wel)."""
import re, sys, sqlglot
src = open(sys.argv[1], encoding='utf-8').read()
funcs = re.findall(r'CREATE OR ALTER FUNCTION (dbo\.\w+).*?\bAS\s*\nBEGIN\n(.*?)\nEND;\s*\nGO', src, flags=re.S)
def split_stmts(body):
    out, cur, depth, q = [], '', 0, False
    for ch in body:
        if ch == "'" : q = not q
        if not q:
            if ch == '(': depth += 1
            if ch == ')': depth -= 1
            if ch == ';' and depth == 0:
                out.append(cur.strip()); cur = ''; continue
        cur += ch
    if cur.strip(): out.append(cur.strip())
    return out
def to_selects(st):
    st = re.sub(r'--[^\n]*', '', st).strip()
    st = re.sub(r'^\s*(BEGIN|END)\b\s*', '', st).strip()
    res = []
    while st:
        m = re.match(r'^IF\s+(.*?)\s+(RETURN\b.*|BEGIN\b.*|SET\b.*)$', st, flags=re.S | re.I)
        if m:
            res.append(f'SELECT CASE WHEN {m.group(1)} THEN 1 END'); st = m.group(2).strip()
            st = re.sub(r'^BEGIN\b', '', st).strip(); continue
        m = re.match(r'^WHILE\s+(.*?)\s+BEGIN\b(.*)$', st, flags=re.S | re.I)
        if m:
            res.append(f'SELECT CASE WHEN {m.group(1)} THEN 1 END'); st = m.group(2).strip(); continue
        m = re.match(r'^DECLARE\s+(.*)$', st, flags=re.S | re.I)
        if m:
            parts, cur, d = [], '', 0
            for ch in m.group(1):
                d += ch == '('; d -= ch == ')'
                if ch == ',' and d == 0: parts.append(cur); cur = ''; continue
                cur += ch
            parts.append(cur)
            for part in parts:
                if '=' in part: res.append('SELECT ' + part.split('=', 1)[1])
            break
        m = re.match(r'^SET\s+@\w+\s*=\s*(.*)$', st, flags=re.S | re.I)
        if m: res.append('SELECT ' + m.group(1)); break
        m = re.match(r'^RETURN\s+(.*)$', st, flags=re.S | re.I)
        if m: res.append('SELECT ' + m.group(1)); break
        res.append(st); break
    return res
total = bad = 0
for name, body in funcs:
    n = 0
    for st in split_stmts(body):
        for sel in to_selects(st):
            if not sel.strip(): continue
            total += 1; n += 1
            try:
                sqlglot.parse_one(sel, read='tsql')
            except Exception as e:
                bad += 1; print('  FOUT in', name, '|', sel[:120].replace('\n', ' '), '|', str(e).splitlines()[0][:80])
    print(f'{name:28s} {n} expressies gecontroleerd')
print(f'functies: {len(funcs)}, expressies: {total}, fouten: {bad}')
