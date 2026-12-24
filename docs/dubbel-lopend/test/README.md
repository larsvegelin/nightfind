# Testen: SQL tegen het dashboard

Met deze scripts is gecontroleerd dat de SQL hetzelfde rekent als `dubbel-lopend-check.html`. De uitleg en de uitkomsten staan in [`../README.md`](../README.md), hoofdstuk 12 en 13.

| Script | Doet |
|---|---|
| `make_testdata.py` | maakt `VOCOL_test.exp`, `PROCO_test.exp` en `PROCO_test_reden.exp` (vaste gevallen P01–P30 + willekeurige bulk, altijd dezelfde) |
| `run_dashboard.js` | draait het dashboard headless voor 8 instellingen (C1–C8) en bewaart de Excel-export, KPI's en tellers |
| `vergelijk_sql_met_dashboard.py` | vergelijkt `01_referentie_duckdb.sql` per polis en per kolom met die export, plus KPI's en tellers |
| `vergelijk_hulpfuncties.py` | vergelijkt sleutel, plaatsvervanger, reden en datum: dashboard vs DuckDB vs nabouw van de T-SQL-functies |
| `controleer_tsql_batches.py`, `controleer_tsql_functies.py` | syntaxcontrole van `02_sqlserver_tsql.sql` met sqlglot |

## Opnieuw draaien

Nodig:

- Python 3 met `duckdb`, `openpyxl` en `sqlglot`;
- Node.js met `playwright` en Chromium;
- `xlsx.full.min.js` (SheetJS) lokaal, bijv. `npm i xlsx@0.18.5`.

Maak eerst de testdata:

```bash
python3 make_testdata.py werk/data
```

Draai daarna het dashboard voor de 8 instellingen:

```bash
node run_dashboard.js werk ../../../dubbel-lopend-check.html node_modules/xlsx/dist/xlsx.full.min.js
```

Vergelijk de SQL met de uitkomst van het dashboard:

```bash
python3 vergelijk_sql_met_dashboard.py werk ../sql/01_referentie_duckdb.sql
```

Vergelijk de hulpfuncties:

```bash
python3 vergelijk_hulpfuncties.py ../../../dubbel-lopend-check.html ../sql/01_referentie_duckdb.sql werk
```

Controleer de syntax van de T-SQL:

```bash
python3 controleer_tsql_batches.py ../sql/02_sqlserver_tsql.sql
```

```bash
python3 controleer_tsql_functies.py ../sql/02_sqlserver_tsql.sql
```

Verwacht: `ALLES GELIJK` en `TOTAAL VERSCHILLEN: 0`. Bij de T-SQL-batches meldt sqlglot fouten in de functies zelf; dat komt doordat het procedurele T-SQL niet kan lezen. De losse expressies (`controleer_tsql_functies.py`) moeten foutloos zijn.
