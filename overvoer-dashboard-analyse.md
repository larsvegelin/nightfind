# Functionele analyse — Overvoer Dashboard (de Waerdse)

**Doel van dit document:** volledige beschrijving van wat het Overvoer Dashboard doet — alle invoerregels, kolomkoppelingen, filtervoorwaarden, berekeningen en exports — zodat dezelfde logica één-op-één in een SQL-omgeving kan worden nagebouwd. Bij elke regel staat de exacte voorwaarde en waar relevant een SQL-vertaling. Achteraan staan gevalideerde testgevallen met verwachte uitkomsten om de SQL-implementatie tegen te controleren.

**Versie:** beschrijft de laatst geleverde versie van `overvoer-dashboard.html` (download in de chat). Alle genoemde berekeningen zijn in de browser geverifieerd met testdata; de verwachte uitkomsten staan in §13.

---

## 1. Overzicht en architectuur

Het dashboard is één standalone HTML-bestand (geen server, geen database) met **twee gescheiden onderdelen**, elk met een eigen databron, eigen filters, eigen KPI's en een eigen CSV-export:

| Onderdeel (tab) | Betekenis | Databron | Kenmerkende kolomstructuur |
|---|---|---|---|
| **Overgevoerd · PRETO** | Polissen die al zijn overgevoerd | `PRETO.exp` | `Polis->Incassobedrag` = bedrag **per termijn**; bevat `Polis->2e maatschappij` (oude maatschappij) en `Polis->Ingangsdatum` |
| **Overvoervoorraad · PO123** | Polissen die nog overgevoerd kunnen worden | `PO123.exp` | `PolisJaar->…`-kolommen; `PolisJaar->Incassobedrag` = bedrag **per jaar**; bevat `Polis->Hoofdvervaldatum (polis)` en `Polis->Termijn` |

Verwerkingspijplijn per onderdeel (volgorde is belangrijk voor de SQL-vertaling):

```
bestand inlezen → parsen (delimiter/codering) → kolomkoppeling op headernaam
      → rijfilters (alle actieve filters, AND-logica)
      → [alleen PO123] overvoer-eligibiliteit (modus + overvoermaand)
      → ONTDUBBELEN op polisnummer (alleen voor KPI's en grafieken)
      → KPI's + grafieken (over unieke polissen)
      → tabel + CSV-export (over ALLE gefilterde regels, niet ontdubbeld)
```

> **Kernpunt voor SQL:** KPI's en grafieken rekenen over **unieke polisnummers** (één representatieve regel per polis); de lijst/CSV bevat **alle** regels die door de filters komen. Dit zijn in SQL twee verschillende queries (of één query met `ROW_NUMBER()`), zie §7 en §11.

---

## 2. Inlezen en parsen van de bron

### 2.1 Bestandsformaat
- Delimited tekst (`.exp`). **Delimiter wordt automatisch bepaald** op de eerste niet-lege regel: het teken met de meeste voorkomens uit {TAB, `;`, `|`} wint; alleen als geen van die drie voorkomt wordt `,` gebruikt (komma is bewust laatste keus omdat NL-bedragen een decimale komma hebben).
- Regel 1 = header (celwaarden getrimd); alle volgende regels = data. Volledig lege regels worden genegeerd.
- Velden mogen in dubbele aanhalingstekens staan; `""` binnen een gequoted veld is een letterlijke `"`; regeleinden binnen quotes blijven behouden.
- Een eventuele BOM aan het begin wordt verwijderd.
- Codering: keuze van de gebruiker, **Windows-1252 (standaard)** of UTF-8. Geen autodetectie.

### 2.2 Datumparsing (overal identiek, tijdzonevrij / UTC)
Een celwaarde wordt in deze volgorde geprobeerd; eerste treffer wint, anders is de datum "onbekend" (NULL):

| # | Vorm | Regel | Voorbeeld |
|---|---|---|---|
| 1 | 8 cijfers `jjjjmmdd` | maand 01–12, dag 01–31 | `20250401` → 01-04-2025 |
| 2 | Getal 20000–80000 | **Excel-serieel**: aantal dagen sinds 30-12-1899 | `45000` → 15-03-2023 |
| 3 | `dd-mm-jjjj` (ook `/` of `.` als scheider) | 2-cijferig jaar → `+2000`; maand 1–12 verplicht | `05-06-24` → 05-06-2024 |
| 4 | `jjjj-mm-dd` (ook `/` of `.`) | ISO-volgorde | `2025-12-31` → 31-12-2025 |

> **SQL:** als de brontabel al echte datumtypes heeft is dit niet nodig; levert de bron tekst of Excel-seriëlen, dan is regel 2 `DATEADD(day, serieel, '1899-12-30')` (T-SQL) resp. `DATE '1899-12-30' + serieel` (Postgres).

### 2.3 Bedragparsing (NL-notatie)
- Verwijder `€`, spaties en harde spaties; `(bedrag)` = negatief.
- Bevat de waarde **punt én komma** → punt = duizendtal, komma = decimaal (`1.234,56` → 1234.56).
- Alleen **komma** → decimaal (`12,50` → 12.5).
- Alleen **punt(en)** → als de laatste groep precies 3 cijfers heeft en alles cijfers is: duizendtallen (`1.234` → 1234); anders decimaal (`12.50` → 12.5).
- Niet-parsebaar of leeg → `0`.

> **SQL:** `CAST(REPLACE(REPLACE(bedrag,'.',''),',','.') AS DECIMAL(18,2))` voor zuivere NL-notatie; de punt-heuristiek is alleen nodig bij gemengde bronnen.

---

## 3. Kolomkoppeling (op headernaam, nooit op positie)

Elke logische variabele wordt aan een kolom gekoppeld door de **headernaam** te normaliseren en te matchen. Normalisatie: kleine letters, dubbele spaties samengevoegd, getrimd. Daarnaast wordt het **suffix** gebruikt: het deel ná de laatste `->` (bijv. suffix van `PolisOms->Branche` = `branche`). Kolomvolgorde of kolomletter is dus irrelevant — kolommen mogen verschuiven zolang de headers gelijk blijven.

Regels per veld, in volgorde van voorkeur (eerste treffer wint):

| Logisch veld | Regel 1 | Regel 2 (fallback) | Regel 3 (fallback) |
|---|---|---|---|
| **Polisnummer** | suffix = `polisnummer` | — | — |
| **Naam relatie** | suffix = `voorletters/voorvoegsels/achternaam` | suffix bevat `voorletters` *(vangt afgekapte header `…/a`)* | — |
| **Relatienummer** | suffix = `relatienummer` | suffix bevat `relatienummer` | suffix bevat `relatie` én (`nummer` of `nr`) |
| **Agent / kantoor** | header = `relatieoms->agent op relatienivo` | header = `relatie->agent op relatienivo` of suffix = `agent op relatienivo` | — *(omschrijving heeft voorrang op code)* |
| **Maatschappij (code)** | suffix = `maatschappij` (eerste) | — | — |
| **Oude maatschappij** *(PRETO)* | suffix = `2e maatschappij` | — | — |
| **Maatschappij-omschrijving** *(PO123)* | kolom met `oms->`-prefix én `maatschappij` in suffix, zonder `2e` (dus `PolisOms->Maatschappij`) | de kolom **direct ná** `Polis->Maatschappij` | de code-kolom zelf |
| **Branche (code)** | suffix = `branche (code)` | suffix = `branche` zonder `oms->`-prefix (`Polis->Branche`) | suffix = `branche` |
| **Branche-omschrijving** | kolom met `oms->`-prefix en suffix **exact** `branche` (`PolisOms->Branche`) — expliciet **niet** `hoofdbranche` | suffix = `branche (omschrijving)` | suffix bevat `branche` maar niet `hoofd` |
| **Hoofdbranche** | kolom met `oms->`-prefix en `hoofdbranche` in suffix (`PolisOms->Hoofdbranche`) | elke suffix met `hoofdbranche` | — |
| **Ingangsdatum** | suffix = `ingangsdatum` | — | — |
| **Premievervaldatum** | suffix = `premievervaldatum` | — | — |
| **Hoofdvervaldatum** | suffix bevat `hoofdvervaldatum` *(vangt ook `hoofdvervaldatum polis`)* | — | — |
| **Incassobedrag** | suffix = `incassobedrag` *(PO123: `PolisJaar->Incassobedrag`)* | het "totaal"-veld (zie hieronder) | — |
| **Incassobedrag (totaal)** | suffix = `incassobedrag (totaal)` | suffix bevat `incassobedrag` én `totaal` | — |
| **Termijn** | suffix = `termijn` | suffix bevat `termijn` (bv. `betaaltermijn`) | — |
| **Soort relatie (privé/zakelijk)** | header bevat één van: `particulier`, `zakelijk`, `prive`, `privé`, `relatiesoort`, `soort relatie`, `p/z`, `klantsoort`, `doelgroep` | suffix bevat `soort` maar niet `polis` | **Waarde-scan**: de kolom waarvan ≥ 60 % van de gevulde waarden (steekproef eerste 300 regels, minimaal 2 gevuld) normaliseert naar Privé/Zakelijk (§4.1) |

Het dashboard toont de gekozen koppeling per veld onder **"Kolomkoppeling controleren"**; velden die niet gevonden zijn staan daar als "— niet gevonden —". Een filter waarvan de bronkolom ontbreekt wordt **niet getoond** en legt dus **geen** beperking op (bv. geen betaaltermijn-filter als er geen termijn-kolom is).

---

## 4. Normalisaties

### 4.1 Privé/zakelijk (`soortLabel`)
Waarde → label, case-insensitief, in deze volgorde (volgorde is relevant):

```
leeg / NULL                                            → '(onbekend)'
exact 'p'  OF bevat 'partic' | 'prive' | 'privé' | 'priv' → 'Privé'
exact 'z'  OF bevat 'zakel' | 'bedrijf' | 'zzp' | 'zak'   → 'Zakelijk'
anders                                                  → ruwe waarde (getrimd)
```

```sql
CASE
  WHEN soort IS NULL OR LTRIM(RTRIM(soort)) = '' THEN '(onbekend)'
  WHEN LOWER(soort) = 'p' OR LOWER(soort) LIKE '%partic%' OR LOWER(soort) LIKE '%priv%' THEN 'Privé'
  WHEN LOWER(soort) = 'z' OR LOWER(soort) LIKE '%zakel%'  OR LOWER(soort) LIKE '%bedrijf%'
       OR LOWER(soort) LIKE '%zzp%' OR LOWER(soort) LIKE '%zak%' THEN 'Zakelijk'
  ELSE LTRIM(RTRIM(soort))
END AS soort_norm
```
*(De privé-tak staat vóór de zakelijk-tak; `%priv%` dekt zowel `prive` als `privé`.)*

### 4.2 Termijn (`termijnOf` — voor berekeningen)
```
termijn ∈ {1, 3, 6, 12}  → die waarde
termijn > 0 (afwijkend)  → die waarde
anders (leeg/0/ongeldig) → 12   (fallback: jaarlijks)
```
```sql
CASE WHEN termijn IN (1,3,6,12) THEN termijn
     WHEN termijn > 0           THEN termijn
     ELSE 12 END AS termijn_norm
```
Betekenislabels: 1 = Maandelijks, 3 = Per kwartaal, 6 = Halfjaarlijks, 12 = Jaarlijks. Voor het **filter** (niet de berekening) geldt de ruwe waarde: leeg/ongeldig = token `''` en valt buiten elke specifieke termijnkeuze.

### 4.3 Maandindex (basis van alle maandvergelijkingen)
```
maandindex(datum) = jaar(datum) × 12 + (maandnummer(datum) − 1)
```
Alleen jaar en maand tellen; **de dag van de maand speelt nergens een rol**.

```sql
YEAR(d) * 12 + MONTH(d) - 1          -- T-SQL
EXTRACT(YEAR FROM d)*12 + EXTRACT(MONTH FROM d) - 1   -- ANSI/Postgres
```

---

## 5. Filters (voorwaarden op regel-niveau)

Alle filters werken als **AND** over de regels. Elk meervoudig filter is een checklist met de knoppen Alles/Geen en heeft deze uniforme semantiek:

> **"Alles aangevinkt" (de beginstand) = géén voorwaarde** — er wordt dan geen WHERE-clausule toegepast, ook niet op regels met waarden die niet in de lijst staan (bv. een afwijkende termijn 2 bij het vaste lijstje 1/3/6/12).
> **Deelselectie = `waarde IN (aangevinkte waarden)`** op het genormaliseerde token van de regel.

Tokens per filter:

| Filter | Token van een regel | Opties in de lijst |
|---|---|---|
| Privé / zakelijk | `soortLabel(soortkolom)` (§4.1) | **Vast**: `Privé`, `Zakelijk` + eventuele andere waargenomen genormaliseerde waarden |
| Agent | getrimde celwaarde agent-/kantoorkolom | unieke waarden uit de data; leeg = `(leeg)` |
| (Oude) maatschappij | getrimde celwaarde van de maatschappijkolom van dat onderdeel | unieke waarden; leeg = `(leeg)` |
| Hoofdbranche *(alleen PO123)* | getrimde celwaarde `PolisOms->Hoofdbranche` | unieke waarden |
| Branche *(alleen PO123 als filter)* | getrimde celwaarde `PolisOms->Branche` | unieke waarden |
| Maand *(alleen PRETO)* | `JJJJ-MM` van de **ingangsdatum**; niet-parsebaar/leeg = token `''` (`(geen datum)`) | unieke maanden uit de data, nieuwste eerst |
| Betaaltermijn | ruwe termijn als tekst (`'1'`,`'3'`,…); ongeldig/leeg = `''` | **Vast**: `1`, `3`, `6`, `12` (Maandelijks/Per kwartaal/Halfjaarlijks/Jaarlijks) |

Filteroverzicht per onderdeel:

| | PRETO (Overgevoerd) | PO123 (Overvoervoorraad) |
|---|---|---|
| Privé/zakelijk | ✔ | ✔ |
| Agent | ✔ | ✔ |
| Maatschappij | ✔ — **Oude maatschappij** = kolom `Polis->2e maatschappij` | ✔ — **Maatschappij** = kolom `PolisOms->Maatschappij` |
| Hoofdbranche | — | ✔ (`PolisOms->Hoofdbranche`) |
| Branche | — (wel als uitsplitsing in grafiek/kolom) | ✔ (`PolisOms->Branche`) |
| Maand | ✔ op **ingangsdatum** (datagedreven lijst) | — (vervangen door overvoermoment, §6) |
| Betaaltermijn | ✔ vast 1/3/6/12 | ✔ vast 1/3/6/12 |
| Overvoermoment | — | ✔ (§6) |

---

## 6. Overvoermoment en eligibiliteit (PO123) — de kernlogica

### 6.1 Besturing
- **Overvoermodus**: twee knoppen, **geen van beide staat standaard aan**.
  - *Geen keuze gemaakt* (beginstand) → **geen datumrestrictie**; alle (overige-filters-passerende) polissen worden getoond; de overvoermaand-keuze is uitgeschakeld.
  - **Tussentijds** → opzegging op elk moment: **geen datumrestrictie** (identiek resultaat als "geen keuze", maar expliciet gekozen).
  - **Per premievervaldatum** → de eligibiliteitsregel van §6.2 geldt; de overvoermaand-keuze is actief.
- **Overvoermaand**: vaste keuzelijst **januari 2026 t/m december 2027** (24 maanden; niet datagedreven). Standaardwaarde = de huidige maand, geklemd op dat bereik.

### 6.2 De eligibiliteitsregel (modus "Per premievervaldatum")

Een polis is **geschikt voor overvoer in de gekozen overvoermaand** als haar vervalmoment-cyclus in die maand valt, bepaald door **hoofdvervaldatum + betaaltermijn**:

```
ankerdatum  = hoofdvervaldatum        (als die kolom bestaat en de waarde parsebaar is)
              anders premievervaldatum (fallback)
              geen van beide parsebaar → NIET geschikt

t           = termijn_norm            (§4.2: 1/3/6/12, afwijkend >0, anders 12)

GESCHIKT  ⟺  ( maandindex(overvoermaand) − maandindex(ankerdatum) ) mod t = 0
```

- De dag van de ankerdatum doet er niet toe; alleen jaar+maand.
- De regel werkt in beide richtingen (anker vóór of ná de overvoermaand), omdat de cyclus zich periodiek herhaalt: een deelbaarheidstest.
- Betekenis per termijn: **12** → alleen de hoofdvervalmaand zelf (elk jaar); **6** → hoofdvervalmaand en +6 maanden; **3** → elke 3 maanden vanaf de hoofdvervalmaand; **1** → elke maand.

Voorbeelden (alle geverifieerd, zie §13):

| Polis | Termijn | Hoofdvervaldatum | Geschikte maanden |
|---|---|---|---|
| Jaarpolis | 12 | 01-10-2026 | alleen oktober (okt 2026, okt 2027, …) |
| Halfjaarpolis | 6 | 01-04-2026 | april en oktober |
| Kwartaalpolis | 3 | 01-01-2026 | januari, april, juli, oktober |
| Maandpolis | 1 | (elke) | iedere maand |
| Jaarpolis | 12 | 01-04-2026 | alleen april |

### 6.3 SQL-vertaling

```sql
-- parameter: @overvoermaand DATE (bv. '2026-10-01', de 1e van de gekozen maand)
-- kolommen: hoofdvervaldatum (DATE, nullable), premievervaldatum (DATE, nullable), termijn (INT, nullable)

WITH basis AS (
  SELECT p.*,
         COALESCE(p.hoofdvervaldatum, p.premievervaldatum) AS ankerdatum,
         CASE WHEN p.termijn IN (1,3,6,12) THEN p.termijn
              WHEN p.termijn > 0           THEN p.termijn
              ELSE 12 END                                   AS termijn_norm
  FROM po123 p
)
SELECT *
FROM basis
WHERE ankerdatum IS NOT NULL
  AND ( (YEAR(@overvoermaand)*12 + MONTH(@overvoermaand))
      - (YEAR(ankerdatum)   *12 + MONTH(ankerdatum)) ) % termijn_norm = 0;
```

> **Let op modulo met negatieve getallen:** het verschil kan negatief zijn (anker ná de overvoermaand). Voor de **gelijk-aan-nul**-test is dat onschadelijk — in T-SQL, MySQL en Postgres is `-6 % 3 = 0`. Vergelijk je ooit met een andere rest dan 0, gebruik dan de veilige vorm `((verschil % t) + t) % t`.

> In de modus **Tussentijds** (en zolang er geen modus is gekozen) vervalt deze hele WHERE-conditie.

---

## 7. Ontdubbelen op polisnummer (alleen voor KPI's en grafieken)

- Sleutel = **getrimd polisnummer**. Binnen de gefilterde set geldt de **eerste regel (bronvolgorde)** per polisnummer als representant.
- Regels met een **leeg** polisnummer tellen elk afzonderlijk mee (elke lege regel is zijn eigen "polis").
- **KPI's en grafieken** rekenen uitsluitend over de representanten (dubbeltellingen van premies bij meerdere regels per polis worden zo voorkomen).
- **De tabel en de CSV-export** bevatten *alle* gefilterde regels, niet ontdubbeld. (De tabel rendert maximaal 1000 regels op het scherm; de CSV bevat altijd alles.)

```sql
WITH gefilterd AS ( /* §5 + §6 voorwaarden */ ),
genummerd AS (
  SELECT g.*,
         ROW_NUMBER() OVER (
           PARTITION BY CASE WHEN LTRIM(RTRIM(polisnummer)) = '' OR polisnummer IS NULL
                             THEN CONCAT('__rij', CAST(bron_rijnr AS VARCHAR(20)))  -- lege polisnrs apart laten tellen
                             ELSE LTRIM(RTRIM(polisnummer)) END
           ORDER BY bron_rijnr                                                      -- eerste voorkomen wint
         ) AS rn
  FROM gefilterd g
)
SELECT * FROM genummerd WHERE rn = 1;   -- = de "representanten"
```

---

## 8. Premieberekeningen — het belangrijkste verschil tussen PRETO en PO123

### 8.1 Grondslag per onderdeel

| | PRETO | PO123 |
|---|---|---|
| Incasso-kolom | `Polis->Incassobedrag` (fallback: `Polis->Incassobedrag (totaal)` als de eerste 0/leeg is) | `PolisJaar->Incassobedrag` |
| Betekenis incasso | bedrag **per betaaltermijn** | bedrag **per jaar** (de `PolisJaar`-kolommen zijn jaarcijfers) |
| **Premie per jaar** (per polis) | `incasso × (12 / termijn_norm)` | `incasso` (ongewijzigd — géén vermenigvuldiging!) |
| **Termijnpremie** (per polis) | n.v.t. (niet getoond) | `incasso ÷ (12 / termijn_norm)` = `incasso × termijn_norm / 12` |

Termijnpremie-tabel (PO123):

| termijn | deelfactor | formule |
|---|---|---|
| 1 (maand) | **÷ 12** | `incasso / 12` |
| 3 (kwartaal) | **÷ 4** | `incasso / 4` |
| 6 (halfjaar) | **÷ 2** | `incasso / 2` |
| 12 (jaar) | **÷ 1** | `incasso` |

```sql
-- PO123
incasso                             AS premie_per_jaar,
CAST(incasso * termijn_norm / 12.0 AS DECIMAL(18,2)) AS termijnpremie
-- PRETO
CAST(incasso * 12.0 / termijn_norm AS DECIMAL(18,2)) AS jaarpremie
```
*(Deel door `12.0`, niet `12`, om integerdeling te vermijden.)*

### 8.2 KPI's (beide onderdelen; berekend over de representanten van §7)

| KPI | Formule |
|---|---|
| **Aantal polissen** | aantal representanten (= aantal unieke polisnummers in de selectie) |
| **Premie per jaar** | `SOM(premie_per_jaar)` over de representanten |
| **Gemiddelde premie** | `Premie per jaar ÷ Aantal polissen` (0 bij lege selectie) — de gemiddelde **jaarpremie** per polis |

```sql
SELECT COUNT(*)                            AS aantal_polissen,
       SUM(premie_per_jaar)                AS premie_per_jaar,
       CASE WHEN COUNT(*) = 0 THEN 0
            ELSE SUM(premie_per_jaar) / COUNT(*) END AS gemiddelde_premie
FROM representanten;
```

Afronding: alle sommen lopen over **onafgeronde** waarden; alleen de weergave rondt af op 2 decimalen (NL-notatie: duizendtallen met punt, decimalen met komma, `€`-prefix). Doe in SQL hetzelfde: rekenen op `DECIMAL`, afronden uitsluitend bij presentatie.

---

## 9. Grafieken (alleen PRETO)

- Drie staafdiagrammen over de **representanten** van de actieve selectie:
  1. **Per kantoor** — groepering op de agent-/kantoorkolom (omschrijving als die bestaat, anders code);
  2. **Per oude maatschappij** — groepering op `Polis->2e maatschappij`;
  3. **Per branche** — groepering op de branche-omschrijving.
- Lege groepswaarde telt mee als `(leeg)`.
- Metriek-schakelaar (geldt voor alle drie tegelijk): **Aantal polissen** (COUNT) of **Premie per jaar** (SOM van de PRETO-jaarpremie).
- Sortering aflopend op waarde; de top 12 wordt getoond; "+ N meer… (toon alles)" klapt uit naar alle groepen, "toon minder" weer in.

```sql
SELECT COALESCE(NULLIF(LTRIM(RTRIM(kantoor)),''),'(leeg)') AS groep,
       COUNT(*)            AS aantal_polissen,
       SUM(jaarpremie)     AS premie_per_jaar
FROM representanten
GROUP BY COALESCE(NULLIF(LTRIM(RTRIM(kantoor)),''),'(leeg)')
ORDER BY 2 DESC;    -- of ORDER BY 3 DESC voor de premie-variant
```

---

## 10. Tabellen en CSV-exports

Gemeenschappelijke exportregels: scheidingsteken **`;`**, regeleinden CRLF, bestand begint met een UTF-8 BOM; velden met `;`, `"` of regeleinde worden gequote (interne `"` verdubbeld); **datums als `dd-mm-jjjj`**; **bedragen met 2 decimalen en een komma** (zonder duizendtalpunten). De export bevat exact de actieve selectie (zelfde voorwaarden als het scherm), zonder de 1000-regel-weergavelimiet.

### 10.1 PRETO — `overgevoerd_PRETO_export.csv`
- **Alle oorspronkelijke bronkolommen** (originele headers), plus één berekende kolom **`Jaarpremie (berekend)`** = `incasso × 12/termijn_norm`.
- Herformattering per kolomtype: elke kolom waarvan het suffix `datum` bevat → `dd-mm-jjjj` (indien parsebaar); elke kolom waarvan het suffix `bedrag` bevat → NL-decimaal.

### 10.2 PO123 — `overvoervoorraad_PO123_export.csv` (vaste kolommenset)

| # | CSV-kolom | Bron / berekening |
|---|---|---|
| 1 | Polisnummer | `Polis->Polisnummer` |
| 2 | Naam | naam-relatiekolom (`Voorletters/voorvoegsels/achternaam`, ook afgekapt) |
| 3 | Relatienummer | `Relatie->Relatienummer` (met fallback-herkenning, §3) |
| 4 | Kantoor | agent-/kantoorkolom (`[RelatieOms->]Agent op relatienivo`) |
| 5 | Maatschappij | `PolisOms->Maatschappij` |
| 6 | Hoofdbranche | `PolisOms->Hoofdbranche` |
| 7 | Branche | `PolisOms->Branche` |
| 8 | Premievervaldatum | datum, `dd-mm-jjjj` |
| 9 | Hoofdvervaldatum | datum, `dd-mm-jjjj` (leeg als kolom ontbreekt) |
| 10 | Betaaltermijn | label: `Maandelijks (1)` / `Per kwartaal (3)` / `Halfjaarlijks (6)` / `Jaarlijks (12)` / `Termijn N (N)`; leeg bij onbekend |
| 11 | Premie per jaar | `PolisJaar->Incassobedrag` (NL-decimaal) |
| 12 | Termijnpremie | **berekend**: `incasso × termijn_norm / 12` (NL-decimaal) |

Schermtabellen tonen dezelfde informatie (PRETO: polisnummer, naam, agent/kantoor, oude maatschappij, branche, ingangsdatum, termijn, incasso (totaal), jaarpremie; PO123: polisnummer, naam, kantoor, maatschappij, hoofdbranche, branche, premievervaldatum, hoofdvervaldatum, termijn, premie p/jaar, termijnpremie).

---

## 11. Complete SQL-sjablonen

### 11.1 PO123 — overvoervoorraad met eligibiliteit en KPI's

```sql
-- Parameters:
--   @overvoermaand DATE  (1e van de maand; alleen gebruikt in modus 'per premievervaldatum')
--   @modus VARCHAR(20)   ('vervaldatum' | 'tussentijds' | '' )
--   filterlijsten; een filter "alles aangevinkt" laat je weg.

WITH basis AS (
  SELECT p.*,
         CASE WHEN p.termijn IN (1,3,6,12) THEN p.termijn
              WHEN p.termijn > 0 THEN p.termijn ELSE 12 END          AS termijn_norm,
         COALESCE(p.hoofdvervaldatum, p.premievervaldatum)           AS ankerdatum,
         /* soort-normalisatie, zie §4.1 */
         CASE WHEN p.soort IS NULL OR LTRIM(RTRIM(p.soort))='' THEN '(onbekend)'
              WHEN LOWER(p.soort)='p' OR LOWER(p.soort) LIKE '%partic%' OR LOWER(p.soort) LIKE '%priv%' THEN 'Privé'
              WHEN LOWER(p.soort)='z' OR LOWER(p.soort) LIKE '%zakel%' OR LOWER(p.soort) LIKE '%bedrijf%'
                   OR LOWER(p.soort) LIKE '%zzp%' OR LOWER(p.soort) LIKE '%zak%' THEN 'Zakelijk'
              ELSE LTRIM(RTRIM(p.soort)) END                         AS soort_norm
  FROM po123 p
),
gefilterd AS (
  SELECT *
  FROM basis
  WHERE 1=1
    -- elk blok alleen opnemen wanneer dat filter een DEELselectie is:
    AND soort_norm            IN (/* 'Privé','Zakelijk',... */)
    AND agent                 IN (/* ... */)
    AND maatschappij_oms      IN (/* ... */)
    AND hoofdbranche          IN (/* ... */)
    AND branche_oms           IN (/* ... */)
    AND CAST(termijn AS VARCHAR(10)) IN (/* '1','3','6','12' — deelkeuze */)
    -- eligibiliteit, alleen bij @modus = 'vervaldatum':
    AND ankerdatum IS NOT NULL
    AND ( (YEAR(@overvoermaand)*12 + MONTH(@overvoermaand))
        - (YEAR(ankerdatum)*12   + MONTH(ankerdatum)) ) % termijn_norm = 0
),
representanten AS (
  SELECT *, ROW_NUMBER() OVER (
           PARTITION BY CASE WHEN polisnummer IS NULL OR LTRIM(RTRIM(polisnummer))=''
                             THEN CONCAT('__rij', CAST(bron_rijnr AS VARCHAR(20)))
                             ELSE LTRIM(RTRIM(polisnummer)) END
           ORDER BY bron_rijnr) AS rn
  FROM gefilterd
)
-- KPI's:
SELECT COUNT(*)                                      AS aantal_polissen,
       SUM(incasso)                                  AS premie_per_jaar,     -- incasso = al jaarbedrag!
       CASE WHEN COUNT(*)=0 THEN 0
            ELSE SUM(incasso)/COUNT(*) END           AS gemiddelde_premie
FROM representanten WHERE rn = 1;

-- De lijst / CSV (niet ontdubbeld):
SELECT polisnummer, naam, relatienummer, agent AS kantoor, maatschappij_oms AS maatschappij,
       hoofdbranche, branche_oms AS branche, premievervaldatum, hoofdvervaldatum,
       termijn, incasso AS premie_per_jaar,
       CAST(incasso * termijn_norm / 12.0 AS DECIMAL(18,2)) AS termijnpremie
FROM gefilterd;
```

### 11.2 PRETO — overgevoerd met KPI's en uitsplitsingen

```sql
WITH basis AS (
  SELECT p.*,
         CASE WHEN p.termijn IN (1,3,6,12) THEN p.termijn
              WHEN p.termijn > 0 THEN p.termijn ELSE 12 END AS termijn_norm,
         CASE WHEN COALESCE(p.incassobedrag,0) <> 0 THEN p.incassobedrag
              ELSE p.incassobedrag_totaal END               AS incasso_basis,
         /* soort_norm zoals in 11.1 */
         ...
  FROM preto p
),
gefilterd AS (
  SELECT *,
         incasso_basis * 12.0 / termijn_norm AS jaarpremie
  FROM basis
  WHERE 1=1
    AND soort_norm      IN (/* deelkeuze */)
    AND agent           IN (/* deelkeuze */)
    AND oude_maatschappij IN (/* deelkeuze; kolom 'Polis->2e maatschappij' */)
    AND CAST(termijn AS VARCHAR(10)) IN (/* deelkeuze */)
    -- maandfilter op ingangsdatum (deelkeuze van JJJJ-MM-waarden):
    AND FORMAT(ingangsdatum,'yyyy-MM') IN (/* '2026-01', ... */)   -- T-SQL; Postgres: TO_CHAR(ingangsdatum,'YYYY-MM')
),
representanten AS ( /* identiek aan 11.1 */ )
SELECT COUNT(*)            AS aantal_polissen,
       SUM(jaarpremie)     AS premie_per_jaar,
       CASE WHEN COUNT(*)=0 THEN 0 ELSE SUM(jaarpremie)/COUNT(*) END AS gemiddelde_premie
FROM representanten WHERE rn = 1;

-- Grafiek-uitsplitsing (voorbeeld per oude maatschappij):
SELECT COALESCE(NULLIF(LTRIM(RTRIM(oude_maatschappij)),''),'(leeg)') AS groep,
       COUNT(*) AS aantal, SUM(jaarpremie) AS premie_per_jaar
FROM representanten WHERE rn = 1
GROUP BY COALESCE(NULLIF(LTRIM(RTRIM(oude_maatschappij)),''),'(leeg)')
ORDER BY aantal DESC;   -- of premie_per_jaar DESC
```

---

## 12. Verschillen-overzicht, aannames en randgevallen

### 12.1 PRETO vs PO123 in één tabel

| Aspect | PRETO (Overgevoerd) | PO123 (Overvoervoorraad) |
|---|---|---|
| Maatschappij-dimensie | **Oude maatschappij** (`Polis->2e maatschappij`) | `PolisOms->Maatschappij` (omschrijving, niet de code) |
| Datumfilter | maand van **ingangsdatum** (datagedreven) | **overvoermoment**: vaste maanden jan 2026–dec 2027 + modus |
| Eligibiliteit | — | `(maandindex(overvoermaand) − maandindex(anker)) mod termijn = 0`; anker = hoofdvervaldatum, fallback premievervaldatum |
| Incasso-betekenis | per termijn | **per jaar** |
| Premie per jaar | `incasso × 12/termijn` | `incasso` |
| Termijnpremie | — | `incasso × termijn/12` (÷12, ÷4, ÷2, ÷1) |
| Grafieken | ja (kantoor / oude mij / branche; aantal of premie p/jaar; top 12, uitklapbaar) | nee |
| CSV | alle bronkolommen + jaarpremie | vaste 12-kolommenset (§10.2) |

### 12.2 Aannames en randgevallen (van belang voor de SQL-implementatie)

1. **Koppeling op headernaam.** Kolomposities zijn irrelevant; in SQL betekent dit dat de staging-laag de kolommen op naam moet mappen volgens §3 (inclusief de afgekapte naam-header en de `PolisOms->`/`2e maatschappij`-voorkeursregels, en de `hoofdbranche`-uitsluiting bij de branchekoppeling).
2. **"Alles aangevinkt = geen filter."** Dus ook regels met waarden búiten de vaste lijstjes (bv. termijn 2, of een soort-waarde die niet naar Privé/Zakelijk normaliseert) zijn zichtbaar zolang het betreffende filter op "alles" staat; een deelkeuze sluit ze uit.
3. **Ontbrekende kolommen degraderen gracieus**: geen soortkolom → geen privé/zakelijk-filter; geen termijnkolom → geen betaaltermijn-filter en `termijn_norm = 12` overal (eligibiliteit wordt dan effectief "jaarlijks op de ankermaand"); geen hoofdvervaldatum → anker = premievervaldatum.
4. **Eligibiliteit zonder ankerdatum** (beide datums leeg/onparsebaar) → polis is **niet** geschikt in de modus per premievervaldatum; in tussentijds/geen-keuze telt hij gewoon mee.
5. **Ontdubbeling**: eerste regel per polisnummer wint (bronvolgorde); lege polisnummers tellen elk afzonderlijk. KPI's/grafieken ontdubbeld; lijst/CSV niet.
6. **Gemiddelde premie** = som jaarpremie ÷ aantal unieke polissen (geen gemiddelde over regels).
7. **Afronden** alleen bij presentatie (2 decimalen); nooit tussentijds afronden (zichtbaar bij termijnpremie `200/12 = 16,666… → € 16,67`).
8. **Datums**: zowel tekst (dd-mm-jjjj e.a.) als Excel-seriëlen worden geaccepteerd; rekenwerk is kalender-gebaseerd (jaar/maand), tijdzonevrij.
9. **Tabelweergave** maximaal 1000 regels; KPI's en CSV altijd de volledige selectie.
10. De oude HTA-/autoload-functionaliteit is verwijderd; inlezen gaat uitsluitend via handmatige upload (sleep of kies), codering Windows-1252 (standaard) of UTF-8.

---

## 13. Gevalideerde testgevallen (gebruik deze om de SQL te controleren)

Alle onderstaande uitkomsten zijn in het dashboard geverifieerd.

### 13.1 Eligibiliteit (PO123, modus per premievervaldatum)
Testset (termijn / hoofdvervaldatum): P1 = 12 / 01-10-2026 · P2 = 6 / 01-04-2026 · P3 = 3 / 01-01-2026 · P4 = 1 / 15-05-2026 · P5 = 12 / 01-04-2026.

| Overvoermaand | Geschikt | Niet geschikt |
|---|---|---|
| oktober 2026 | P1, P2, P3, P4 (**4**) | P5 (jaarpolis april) |
| april 2026 | P2, P3, P4, P5 (**4**) | P1 (jaarpolis oktober) |
| juli 2026 | P3, P4 (**2**) | P1, P2, P5 |
| Tussentijds | alle **5** | — |

### 13.2 Premies PO123 (incasso = jaarbedrag)
Incasso's 300 / 500 / 800 / 200 / 150 bij termijnen 12 / 6 / 3 / 1 / 12:

- **Premie per jaar (KPI)** = 300+500+800+200+150 = **€ 1.950,00** · **Gemiddelde premie** = 1950 ÷ 5 = **€ 390,00**
- **Termijnpremies**: 300→**300,00** (÷1) · 500→**250,00** (÷2) · 800→**200,00** (÷4) · 200→**16,67** (÷12) · 150→**150,00** (÷1)

### 13.3 Premies PRETO (incasso = termijnbedrag)
Incasso's 125,50 / 45 / 200 / 88,75 / 1.250 / 33,33 / 60 bij termijnen 3 / 12 / 6 / 1 / 12 / 3 / 6:

- Jaarpremies: 502,00 · 45,00 · 400,00 · 1.065,00 · 1.250,00 · 133,32 · 120,00
- **Premie per jaar (KPI)** = **€ 3.515,32** · **Gemiddelde premie** = 3.515,32 ÷ 7 = **€ 502,19**

### 13.4 Parsing
- `45000` (Excel-serieel) → **15-03-2023** · `20250401` → 01-04-2025 · `05-06-24` → 05-06-2024
- `1.234,56` → 1234,56 · `1.234` → 1234 · `12.50` → 12,50 · `(1.000,00)` → −1000,00
- Soort: `prive`/`Particulier`/`P` → **Privé**; `zakelijk`/`Bedrijf`/`Z` → **Zakelijk**

### 13.5 Filtergedrag
- Soortfilter "alleen Privé" op 4× Particulier + 3× Zakelijk → 4 polissen; "alleen Zakelijk" → 3.
- Betaaltermijn "alleen Jaarlijks (12)" op de PRETO-set van §13.3 → 2 polissen (45 + 1.250), premie per jaar € 1.295,00.
- Alles aangevinkt bij elk filter → volledige set (geen enkele WHERE).

---

*Einde analyse. Dit document beschrijft de volledige rekenlogica van de laatst geleverde dashboardversie; §11 en §13 samen vormen de specificatie + acceptatietest voor de SQL-implementatie.*
