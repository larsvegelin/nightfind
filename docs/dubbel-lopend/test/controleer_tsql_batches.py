import re, sys, sqlglot
from sqlglot import exp
src = open(sys.argv[1], encoding='utf-8').read()
batches = [b for b in re.split(r'^\s*GO\s*$', src, flags=re.M) if b.strip()]
ok = 0
for i, b in enumerate(batches, 1):
    body = re.sub(r'/\*.*?\*/', '', b, flags=re.S)
    if not re.sub(r'--[^\n]*', '', body).strip():
        continue
    try:
        stmts = sqlglot.parse(body, read='tsql', error_level=sqlglot.ErrorLevel.RAISE)
        kinds = [type(s).__name__ for s in stmts if s is not None]
        unparsed = [s for s in stmts if isinstance(s, exp.Command)]
        print(f'batch {i:2d}: OK  ({len(kinds)} statements{", let op: " + str(len(unparsed)) + " als Command" if unparsed else ""})')
        for u in unparsed: print('      Command:', u.sql(dialect='tsql')[:90])
        ok += 1
    except Exception as e:
        print(f'batch {i:2d}: FOUT {str(e)[:400]}')
print('batches zonder fout:', ok, 'van', len(batches))
