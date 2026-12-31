# Dubbel lopend – PROV × Volmacht: analyse van de rekenlogica

Dit document beschrijft precies wat het dashboard `dubbel-lopend-check.html` berekent, met welke voorwaarden en in welke volgorde. Het is bedoeld om de controle in een SQL-omgeving na te bouwen.

- **Bron van de waarheid:** de code van het dashboard (versie op branch `claude/peaceful-mayer-n0o90y`, commit `e219709`).
- **Meegeleverd:**
  - [`sql/01_referentie_duckdb.sql`](sql/01_referentie_duckdb.sql): referentie-SQL, per polis getest tegen het dashboard;
  - [`sql/02_sqlserver_tsql.sql`](sql/02_sqlserver_tsql.sql): dezelfde logica voor SQL Server;
  - [`test/`](test/): testdata en controlescripts.
- **Status:** de DuckDB-SQL geeft op 8 combinaties van instellingen exact dezelfde uitkomst als het dashboard, kolom voor kolom, per polis (hoofdstuk 13). De T-SQL is daarvan afgeleid; de hulpfuncties zijn los getest, maar het script als geheel is niet op een SQL Server uitgevoerd.

## Inhoud

1. [In één oogopslag](#1-in-één-oogopslag)
2. [De twee selecties](#2-de-twee-selecties)
3. [Instellingen](#3-instellingen)
4. [Stap 1 – Opschonen](#4-stap-1--opschonen)
5. [Stap 2 – Vergelijkingssleutel](#5-stap-2--vergelijkingssleutel)
6. [Stap 3 – VOCOL voorbereiden](#6-stap-3--vocol-voorbereiden)
7. [Stap 4 – PROCO voorbereiden](#7-stap-4--proco-voorbereiden)
8. [Stap 5 – Koppelen en uitkomst (Goed / Checken / #N/B)](#8-stap-5--koppelen-en-uitkomst-goed--checken--nb)
9. [Stap 6 – Kantoor en agent](#9-stap-6--kantoor-en-agent)
10. [Stap 7 – Filters, KPI's, tellers en export](#10-stap-7--filters-kpis-tellers-en-export)
11. [Datums lezen](#11-datums-lezen)
12. [Testgevallen](#12-testgevallen)
13. [Hoe dit is gecontroleerd](#13-hoe-dit-is-gecontroleerd)
14. [De SQL gebruiken](#14-de-sql-gebruiken)
15. [Randgevallen en bewuste keuzes](#15-randgevallen-en-bewuste-keuzes)
16. [Verschillen met de oorspronkelijke Excel](#16-verschillen-met-de-oorspronkelijke-excel)
17. [Begrippen](#17-begrippen)

---

## 1. In één oogopslag

**Doel:** provinciale polissen vinden die nog lopen, terwijl ze al zijn overgezet naar de volmacht. Bij het overzetten krijgt de nieuwe volmachtpolis het oude provinciale polisnummer in het veld **Polisnr. oude mij.** Staat dat nummer nog als actieve polis in de provinciale selectie, dan loopt de polis dubbel.

**De kernregel:**

| | |
|---|---|
| Zoeken | `PROCO.Polisnummer` (kolom D) = `VOCOL.Polisnr. oude mij.` (kolom U) |
| Gevonden? | Ja → **Dubbel lopend = Ja**. Nee → **#N/B** (loopt niet dubbel) |
| Controle | Relatienummer PROCO (kolom C) = relatienummer van de gevonden volmachtpolis (kolom D)? Ja → **Goed**, nee → **Checken** |

Dat is de Excel-formule `=X.ZOEKEN(PROV!D; VOLMACHT!U; VOLMACHT!D)` met `=ALS(C2=A2;"Goed";"Checken")`, aangevuld met:

- **polissen in plaats van regels:** één uitkomst per PROV-polis, niet per dekkingsregel;
- **slim vergelijken:** spaties, punten, streepjes, schuine strepen, liggende streepjes, komma's en voorloopnullen negeren (aan/uit);
- **plaatsvervangers:** waarden als "onbekend" en "n.v.t." tellen niet als oud polisnummer;
- **geroyeerd:** polissen met wijzigingsreden 40 t/m 49 tellen niet mee (aan/uit);
- **meerdere treffers:** "Goed" zodra één van de gevonden volmachtpolissen hetzelfde relatienummer heeft;
- **groepering:** per kantoor (of agent), plus filters op ingangsdatum.

> **Let op de betekenis van "Goed":** "Goed" betekent *niet* "geen probleem". Het betekent dat de koppeling betrouwbaar is: de polis loopt **wél** dubbel en het gaat om dezelfde klant. Dubbel lopend = Goed + Checken.

```mermaid
flowchart TD
  V["VOCOL.exp (volmacht)"] --> V1["Opschonen, lege regels weg"]
  V1 --> VK["Kantoor per relatie (uit alle regels)"]
  V1 --> V2["Alleen regels met een echt oud polisnummer"]
  V2 --> V3["Opeenvolgende dekkingsregels samenvoegen"]
  V3 --> V4{"Geroyeerd? (reden 40-49)"}
  V4 -- "actief" --> VI["Zoekindex: oud polisnr → unieke volmachtpolissen"]
  P["PROCO.exp (provinciaal)"] --> P1["Opschonen, lege regels weg"]
  P1 --> P2["Regels zonder polisnummer weg"]
  P2 --> P3["Opeenvolgende dekkingsregels samenvoegen"]
  P3 --> P4{"Geroyeerd?"}
  P4 -- "actief" --> P5["Eén rij per PROV-polis"]
  P5 --> K{"Polisnr PROV = oud polisnr volmacht?"}
  VI --> K
  K -- "nee" --> NB["#N/B (niet dubbel)"]
  K -- "ja, zelfde relatienr" --> G["Goed (dubbel lopend)"]
  K -- "ja, ander relatienr" --> C["Checken (dubbel lopend)"]
  G --> KT["Kantoor/agent bepalen, filters, KPI's"]
  C --> KT
  NB --> KT
  VK --> KT
```

---

## 2. De twee selecties

Beide komen als **.exp-bestand** uit ANVA: tab-gescheiden tekst met een kopregel. Elk bestand bevat **één regel per dekking**, dus een polis staat er vaak meerdere keren in.

### 2.1 VOCOL – volmachtselectie (21 kolommen)

| Kol | ANVA-veld | Staging-kolom | Gebruikt voor |
|---|---|---|---|
| A | Relatie->Kantoorcode | `kantoorcode` | kantoor per relatie (H9); export "Kantoorcode volmacht" |
| B | Relatie->Agent op relatienivo | `agent` | agent als de PROV-polis er geen heeft (H9) |
| C | RelatieOms->Agent op relatienivo | `agent_oms` | label bij splitsen per agent ("5 – Assurantiekantoor …") |
| D | Relatie->Relatienummer | `relatienummer` | **Goed/Checken**-vergelijking; kantoor per relatie |
| E | Relatie->Voorletters/voorvoegsels/a… | `naam` | naam als de PROV-polis geen naam heeft |
| F | Polis->Polisnummer | `polisnummer` | getoond; bepaalt wat "één volmachtpolis" is |
| G | Polis↴->Maatschappij (omschrijving) | `maatschappij` | getoond |
| H | Polis->Branche (code) | `branche_code` | niet gebruikt |
| I | Polis↴->Branche (omschrijving) | `branche` | getoond |
| J | Polis↴->Wijzigingsreden (omschrijving) | `wijzigingsreden` | **geroyeerd ja/nee** (H6.5); getoond |
| K | Polis->Ingangsdatum | `ingangsdatum` | getoond; filter "Ingangsdatum volmacht" |
| L–P | Wijzigingsdatum, Premievervaldatum, Hoofdvervaldatum, Incassobedrag, Opmaakdatum | – | niet gebruikt voor de controle |
| Q | Polis↴->Medewerker | `medewerker` | export "Medewerker volmacht" |
| R–S | Wacht j/n, Medewerker (2e) | – | niet gebruikt |
| T | Dekking->Dekking | `dekking` | niet gebruikt (dit veld is de reden van meerdere regels per polis) |
| U | Polis->Polisnr. oude mij. | `polisnr_oude_mij` | **de zoeksleutel** |

### 2.2 PROCO – provinciale selectie (35 kolommen)

De .exp heeft **geen** kolom "Komt dubbel voor" (die stond alleen in de handmatige Excel). Daardoor verschuift alles vanaf kolom E één plaats ten opzichte van die Excel.

| Kol | ANVA-veld | Staging-kolom | Gebruikt voor |
|---|---|---|---|
| A | Polis->Ingangsdatum | `ingangsdatum` | getoond; filter "Ingangsdatum PROV" |
| B | Relatie->Relatienummer | `relatienummer_b` | **niet** gebruikt (de formule gebruikt C) |
| C | Relatie->Relatienummer | `relatienummer` | **Goed/Checken**-vergelijking; kantoor via relatie |
| D | Polis->Polisnummer | `polisnummer` | **de zoeksleutel** |
| E–G | Voorletters, Voorvoegsels, Achternaam | `voorletters`, `voorvoegsels`, `achternaam` | naam (met spaties aan elkaar) |
| H–J | Straat, Huisnummer, Toevoeging | – | niet gebruikt |
| K | Postcode | `postcode` | export; zoeken |
| L | Woonplaats | `woonplaats` | export; zoeken |
| M | Geboortedatum | – | niet gebruikt |
| N | Relatie->Agent op relatienivo | `agent` | splitsen per agent; export "Agent PROV" |
| O | PolisOms->Branche | `branche` | getoond |
| P | PolisOms->Maatschappij | `maatschappij` | getoond |
| Q | Hoofdvervaldatum polis | `hoofdvervaldatum` | export |
| R–T | Termijn, Verzekerd bedrag, Gewicht | – | niet gebruikt |
| U | Kenteken | `kenteken` | export; zoeken |
| V–AI | Meldcode … Polisnr. oude mij. | – | niet gebruikt |
| *(optioneel)* | Polis->Wijzigingsreden | `wijzigingsreden` | geroyeerd ja/nee, **alleen als je deze kolom aan selectie PROCO toevoegt** |
| *(optioneel)* | Relatie->Kantoorcode | `kantoorcode` | kantoor direct, **alleen als je deze kolom toevoegt** |

### 2.3 Hoe het dashboard het bestand leest (alleen relevant voor het inlezen)

In SQL laad je de bestanden in vaste staging-tabellen (H14). Ter volledigheid doet het dashboard dit:

- **Bestandssoort:** bepaald aan de eerste bytes, niet aan de extensie. `PK` = .xlsx, `D0 CF 11 E0` = .xls, beginnend met `<` = HTML/XML. Alles anders is tekst.
- **Tekenset:**
  - BOM `EF BB BF` = UTF-8; `FF FE` = UTF-16LE; `FE FF` = UTF-16BE;
  - zonder BOM: meer dan 25% nul-bytes in de eerste 4.000 bytes = UTF-16;
  - anders UTF-8, tenzij dat ongeldig is: dan Windows-1252.
- **Scheidingsteken:** tab, `;`, `,` of `|`, gekozen op het mediane aantal per regel over de eerste 60 niet-lege regels.
- **Aanhalingstekens:** bij tab worden ze alleen weggehaald als ze het hele veld omsluiten.
- **Kopregel:** van de eerste 25 regels de regel met de meeste herkende kolomnamen (minstens 3; bij gelijke stand de bovenste). Zonder zo'n regel: "geen kopregel" en vaste kolomletters.
- **Kolommen herkennen:** op naam, namelijk het deel na de laatste `>`, kleine letters, alleen a-z0-9. Lukt dat niet, dan geldt de vaste letter uit 2.1/2.2. Tekens als `妧` en `↴` in de kopnamen worden genegeerd.
- **Vak:** welk vak (VOCOL of PROCO) volgt uit kenmerkende kolomnamen en uit "vocol"/"proco" in de bestands- of bladnaam.
- **Opslag:** van VOCOL bewaart het dashboard alleen wat de controle nodig heeft, zodat ook bestanden van honderden MB passen. Dat verandert niets aan de uitkomst.

---

## 3. Instellingen

| Dashboard | SQL-parameter | Standaard | Effect |
|---|---|---|---|
| Vinkje "Negeer spaties, punten, streepjes en voorloopnullen" | `slim` | aan | welke sleutel wordt vergeleken (H5) |
| Vinkje "Geroyeerde polissen overslaan" | `royed_overslaan` | aan | wijzigingsreden 40 t/m 49 telt niet mee (H6.5, H7) |
| Klik op een wijzigingsreden | tabel `dl_reden_override` | leeg | zet één reden handmatig op geroyeerd of actief |
| "Splits per Kantoor / Agent" | `splits_per` | kantoor | welke groep in de kolom en de KPI's (H9) |
| Ingangsdatum PROV van / t/m | `prov_van`, `prov_tm` | leeg | filter, grenzen inclusief (H10.1) |
| Ingangsdatum volmacht van / t/m | `vol_van`, `vol_tm` | leeg | filter op de getoonde volmachtpolis (H10.1) |
| Toon (status) en Zoeken | – | dubbel lopend, leeg | alleen weergave/export (H10.2) |

In het dashboard worden de instellingen bewaard in de browser (localStorage). De filters niet.

---

## 4. Stap 1 – Opschonen

Voor elk veld, in beide selecties:

1. **Spaties weg:** spaties aan begin en eind weg (in het dashboard: alle soorten witruimte, ook de harde spatie).
2. **Leeg wordt `''`:** een leeg veld wordt een lege tekst.
3. **Lege regels weg:** regels waarin geen enkel veld iets bevat, worden overgeslagen en tellen nergens mee.

In SQL: `dl_t(x)` (DuckDB) of `dbo.dl_t(x)` (SQL Server). Alle volgende stappen werken op de opgeschoonde waarden. De volgorde van de regels in het bestand (`bronregel`) blijft bewaard: die is nodig, want "de eerste" betekent overal **de eerste in het bestand** (H15).

---

## 5. Stap 2 – Vergelijkingssleutel

Polisnummers, oude polisnummers en relatienummers worden **niet** rechtstreeks vergeleken, maar via een sleutel:

| Stand | Regel |
|---|---|
| **exact** (vinkje uit) | opgeschoonde waarde in hoofdletters |
| **slim** (vinkje aan, standaard) | hoofdletters, dan **spatie `.` `-` `/` `_` `,`** weg (ook harde spatie en tab), dan **voorloopnullen** weg. Bestaat de waarde alleen uit nullen, dan blijft `0` over |

| Waarde | exact | slim |
|---|---|---|
| `0001004` | `0001004` | `1004` |
| `AB-1005` | `AB-1005` | `AB1005` |
| `ab 1005` | `AB 1005` | `AB1005` |
| `10.22` | `10.22` | `1022` |
| `1023 ` | `1023` | `1023` |
| `000` | `000` | `0` |
| `0-0` | `0-0` | `0` |
| `é01` | `É01` | `É01` (alleen *voor*loopnullen) |

- **Altijd tekst:** "exact" is iets ruimer dan Excel. Het getal `1004` en de tekst `"1004"` zijn gelijk, en hoofdletters tellen niet.
- **Lege sleutel:** een lege sleutel koppelt nooit.
- **Relatienummer:** valt onder dezelfde regel, dus bij "slim" is `0116` gelijk aan `116`.

SQL: `dl_sleutel(x, slim)`.

---

## 6. Stap 3 – VOCOL voorbereiden

### 6.1 Plaatsvervangers in "Polisnr. oude mij."

Een oud polisnummer telt **niet** als het na deze bewerking leeg is, alleen nullen bevat of in de lijst staat:

- bewerking: hoofdletters, en alles behalve `A-Z` en `0-9` weg;
- lijst: `ONBEKEND, ONB, NVT, NB, NA, GEEN, NIETBEKEND, NIETVANTOEPASSING, LEEG, NIHIL, NONE, NULL, NIEUW, X, XX, XXX`.

Voorbeelden van plaatsvervangers: `onbekend`, `n.v.t.`, `N/A`, `niet bekend`, `-`, `?`, `...`, `0`, `0000`, `0.00`, `Nieuw!`, `x`.

Geen plaatsvervanger: `1`, `01`, `a`, `xxxx`, `onbekend1`.

Regels met een plaatsvervanger worden geteld ("× onbekend e.d. genegeerd"), maar komen niet in de zoekindex. Een lege waarde telt niet als plaatsvervanger, maar doet ook niet mee. SQL: `dl_is_plaatsvervanger(x)`.

### 6.2 Kantoor per relatie

Uit **alle** niet-lege VOCOL-regels, dus ook die zonder oud polisnummer, wordt per relatienummer de kantoorcode bepaald.

- **Sleutel:** de vergelijkingssleutel uit H5.
- **Waarde:** de kantoorcode van de **eerste regel in het bestand** met die relatiesleutel en een **niet-lege** kantoorcode.
- **Leeg relatienummer:** regels met een leeg relatienummer of een lege relatiesleutel doen niet mee.

SQL: view `dl_rel_kantoor` (DuckDB) of `#rel_kantoor` (SQL Server). Gebruik: H9.

### 6.3 Omschrijving per agent

Per agentcode (kolom B, exacte tekst) geldt de **eerste niet-lege** omschrijving (kolom C) in bestandsvolgorde. Alleen voor het label bij "Splits per Agent". SQL: `dl_agent_oms` / `#agent_oms`.

### 6.4 Records: dekkingsregels samenvoegen

1. **Echt oud polisnummer:** alleen regels met een niet-leeg oud polisnummer dat geen plaatsvervanger is.
2. **Samenvoegen:** binnen die regels worden **opeenvolgende** regels (in bestandsvolgorde) met precies hetzelfde *polisnummer*, *relatienummer* en *oud polisnummer* één record. Dat zijn de opgeschoonde waarden, hoofdlettergevoelig. Het record krijgt de gegevens van de eerste regel; `n_regels` = het aantal samengevoegde regels.
3. **Effect:** dit samenvoegen verandert de uitkomst niet. Het bepaalt wel twee tellers ("volmachtpolissen met oud polisnr" en "… geroyeerd") en welke regel als eerste telt.

SQL: `dl_vol_records` / `#vol_records`.

### 6.5 Geroyeerd (wijzigingsreden 40 t/m 49)

Alleen als **royed_overslaan** aan staat. Per record (de eerste regel ervan) wordt de wijzigingsreden beoordeeld:

1. **Lege reden:** actief.
2. **Handmatige correctie:** staat de reden in de correctietabel, dan geldt die. De sleutel is: opgeschoond, kleine letters, meerdere spaties tot één.
3. **Reden begint met een getal:** het gaat om het getal aan het begin, vóór het eerste niet-cijfer. Heeft dat getal zonder voorloopnullen hoogstens 3 cijfers, dan is het een code: **40 t/m 49 = geroyeerd**, anders actief.
4. **Anders, tekst:**
   - bevat de tekst (kleine letters) `herstel`, `ongedaan` of `terugdraai`: **actief**;
   - bevat de tekst `royement`, `royering`, `geroyeerd` of `royeren`: **geroyeerd**;
   - anders actief.

| Reden | Uitkomst | Waarom |
|---|---|---|
| `41` / `041` / `0041` / `41 Royement` | geroyeerd | code 41 |
| `40`, `49 einde` | geroyeerd | code 40 / 49 |
| `4`, `39`, `50`, `450` | actief | code buiten 40–49 |
| `1234` | actief | 4 cijfers = geen code; tekst zonder "royement" |
| `1234 royement` | geroyeerd | geen code, wel "royement" in de tekst |
| `Royement door client`, `Royement`, `Royering`, `geroyeerd` | geroyeerd | tekstregel |
| `Herstel royement`, `Royement ongedaan` | actief | herstel/ongedaan gaat voor |
| `Nieuwe polis`, `Wijziging`, `Overlijden` | actief | geen royementwoord |

> In de VOCOL-selectie staat bij Wijzigingsreden de **omschrijving**, niet de code. De tekstregel is dus de praktijk. Staat er een codekolom náást de omschrijving, dan kiest het dashboard automatisch de kolom met de meeste cijferwaarden (de code).

SQL: `dl_reden_standaard(x)`, `dl_reden_sleutel(x)`, tabel `dl_reden_override`.

### 6.6 Zoekindex

1. **Welke records:** alle **niet-geroyeerde** records met een niet-lege oud-polisnummersleutel.
2. **Uniek per oud polisnummer:** per sleutel van het oude polisnummer blijven de **unieke volmachtpolissen** over. "Uniek" betekent: per sleutel van het volmachtpolisnummer telt **het eerste record in bestandsvolgorde**.
3. **Zonder polisnummer:** records zonder (sleutel van) polisnummer tellen **elk apart**.
4. **Volgorde:** de volgorde van de treffers is die van dat eerste record in het bestand.

SQL: `dl_vol_index` / `#vol_index`.

---

## 7. Stap 4 – PROCO voorbereiden

1. **Zonder polisnummer:** regels zonder polisnummer worden overgeslagen en geteld ("PROV-regels zonder polisnummer overgeslagen").
2. **Samenvoegen:** **opeenvolgende** regels met hetzelfde polisnummer en relatienummer (opgeschoonde waarden, hoofdlettergevoelig) worden één record, met `n_regels`.
3. **Geroyeerd:** per record, met dezelfde regel als 6.5, maar alleen als de PROCO-selectie een kolom Wijzigingsreden heeft. De standaard PROCO-selectie heeft die niet; dan is er niets geroyeerd.
4. **Lege sleutel:** in de stand "slim" kan een polisnummer als `-` een lege sleutel opleveren; zo'n record telt ook als "zonder polisnummer".
5. **Eén rij per polis:** van de **niet-geroyeerde** records met een niet-lege sleutel blijft per polisnummersleutel **het eerste record in bestandsvolgorde** over. Daarvan komen relatienummer, naam, datum enzovoort. `regels` = de som van `n_regels` van **alle niet-geroyeerde** records met die sleutel, ook niet-opeenvolgende.
6. **Telling geroyeerd:** "PROV-polissen geroyeerd" = het aantal **verschillende** polissleutels met minstens één geroyeerd record.

> Randgeval: de geroyeerd-test gebeurt per record, vóór het ontdubbelen. Een polis met één actief en één geroyeerd record komt in de uitkomst (met het actieve record) én telt als geroyeerd. In de praktijk hebben alle regels van een polis dezelfde reden. Zie testgeval P28.

SQL: `dl_prov_records` en `dl_prov_polissen` / `#prov_records` en `#prov_polissen`.

---

## 8. Stap 5 – Koppelen en uitkomst (Goed / Checken / #N/B)

Voor elke PROV-polis uit stap 4:

1. **Treffers:** alle volmachtpolissen uit de zoekindex waarvan de *oud-polisnummersleutel* gelijk is aan de *polisnummersleutel* van de PROV-polis.
2. **Treffers (aantal)** = het aantal van die volmachtpolissen.
3. **Zelfde relatie:** een treffer waarvan de relatiesleutel gelijk is aan de relatiesleutel van de PROV-polis (alleen als die niet leeg is).
4. **Getoonde volmachtpolis:** de **eerste treffer met zelfde relatie**, anders **de eerste treffer** (in bestandsvolgorde). Alle "… volmacht"-kolommen komen van deze polis.
5. **Uitkomst:**

| Situatie | Controle | Dubbel lopend |
|---|---|---|
| geen treffer | `#N/B` | Nee |
| minstens één treffer met zelfde relatie | `Goed` | Ja |
| wel treffers, geen met zelfde relatie | `Checken` | Ja |

### 8.1 Uitkomstkolommen

| Kolom (dashboard/export) | SQL-kolom | Bron / berekening |
|---|---|---|
| Kantoor (of Agent) | `groep` | H9 |
| Dubbel lopend | `dubbel_lopend` | Ja/Nee, zie hierboven |
| Controle | `controle` | Goed / Checken / #N/B |
| Relatienr PROV | `relatienr_prov` | PROCO C (eerste record) |
| Polisnr PROV | `polisnr_prov` | PROCO D (eerste record) |
| Ingangsdatum PROV | `ingangsdatum_prov` (+ `_tekst`) | PROCO A, gelezen volgens H11; onleesbaar blijft tekst |
| Naam | `naam` | voorletters + voorvoegsels + achternaam (niet-lege delen, met spatie); leeg → naam van de getoonde volmachtpolis |
| Branche PROV / Maatschappij PROV | `branche_prov`, `maatschappij_prov` | PROCO O / P |
| Wijzigingsreden PROV | `wijzigingsreden_prov` | alleen getoond als de kolom gevuld is |
| Relatienr volmacht (X.ZOEKEN) | `relatienr_vol` | VOCOL D van de getoonde volmachtpolis |
| Polisnr volmacht | `polisnr_vol` | VOCOL F (in het dashboard met "+n" bij meer treffers) |
| Ingangsdatum volmacht | `ingangsdatum_vol` (+ `_tekst`) | VOCOL K |
| Maatschappij / Branche / Wijzigingsreden volmacht | `maatschappij_vol`, `branche_vol`, `wijzigingsreden_vol` | VOCOL G / I / J |
| Treffers | `treffers` | aantal unieke volmachtpolissen met dit oude nummer |
| *Alleen in export:* Postcode, Woonplaats, Kenteken, Agent PROV, Hoofdvervaldatum PROV | `postcode`, `woonplaats`, `kenteken`, `agent_prov`, `hoofdvervaldatum_prov` | PROCO K, L, U, N, Q |
| Kantoorcode volmacht, Medewerker volmacht | `kantoorcode_vol`, `medewerker_vol` | VOCOL A, Q van de getoonde polis |
| Alle volmacht polisnrs | `alle_vol_polisnrs` | polisnummers van alle treffers, in treffervolgorde, gescheiden door `, ` (lege polisnummers doen mee als lege tekst) |
| Alle volmacht relatienrs | `alle_vol_relatienrs` | unieke relatienummers (exacte tekst) van de treffers, in volgorde van eerste voorkomen |
| Regels in PROV | `regels_prov` | aantal PROV-regels van deze polis (H7, stap 5) |
| Rij PROV / Rij volmacht | `rij_prov`, `rij_vol` | regelnummer in het bestand van het gebruikte record |

---

## 9. Stap 6 – Kantoor en agent

**Kantoor** van een PROV-polis, de eerste niet-lege van:

1. de kantoorcode in de PROCO-selectie zelf (alleen als je die kolom toevoegt);
2. het **kantoor van de relatie** uit VOCOL (6.2), via de relatiesleutel van de PROV-polis;
3. de kantoorcode van de **getoonde volmachtpolis**;
4. anders leeg.

**Agent:** de agent van de PROV-polis (PROCO N), anders die van de getoonde volmachtpolis, anders leeg.

**Label in de kolom "Kantoor"/"Agent" en op de knoppen:**

| | Label |
|---|---|
| leeg | `Onbekend` |
| kantoor alleen cijfers (bijv. `5`) | `Kantoor 5` |
| kantoor met letters (bijv. `HQ`) | `HQ` |
| agent met omschrijving die anders is dan de code | `5 – Assurantiekantoor W. Verheijen` (en-streepje) |
| agent zonder omschrijving | de code |

> Waarom zo? De PROCO-selectie heeft geen kantoorcode. De kantoorcode is een eigenschap van de relatie, dus haalt het dashboard die bij dezelfde relatie in VOCOL op. Bij "Checken" kan de relatie van de PROV-polis in VOCOL ontbreken; dan valt het terug op het kantoor van de gevonden volmachtpolis. Testgevallen P13 en P14 laten het verschil zien.

SQL: kolommen `groep`, `kantoor`, `agent` in `dl_resultaat` / `#resultaat`.

---

## 10. Stap 7 – Filters, KPI's, tellers en export

### 10.1 Datumfilters

- **Ingangsdatum PROV:** als `van` of `t/m` is ingevuld, telt een polis alleen mee als hij een **leesbare** ingangsdatum heeft binnen de grenzen (inclusief). Zonder datum valt hij buiten het filter.
- **Ingangsdatum volmacht:** als ingevuld, telt een polis alleen mee als er een **getoonde volmachtpolis** is met een leesbare ingangsdatum binnen de grenzen. Polissen zonder treffer (#N/B) vallen dan dus altijd weg.
- Beide filters gelden samen (EN).

SQL: `dl_resultaat_gefilterd` (DuckDB) of het eerste resultaat in 6a (SQL Server).

### 10.2 Alleen in de weergave (niet nodig in SQL)

| Filter | Werking |
|---|---|
| Toon | `Dubbel lopend` (standaard) = Goed + Checken; `Alleen Checken`; `Alleen Goed`; `Niet gevonden`; `Alle PROV-polissen` |
| Zoeken | Woorden gescheiden door spaties; **elk** woord moet ergens voorkomen (deel van de tekst, hoofdletters maken niet uit). Gezocht wordt in: polisnr PROV, relatienr PROV, naam, postcode, kenteken, woonplaats, en polis- en relatienummers van **alle** treffers |
| Knoppen per kantoor | beperkt tabel en KPI's tot één groep |
| Sorteren | klikken op een kolomkop; anders de volgorde van de PROCO-selectie |

### 10.3 KPI-tegels

Berekend over de polissen **na de datumfilters en de gekozen groep**, maar **vóór** Toon en Zoeken:

| Tegel | Berekening |
|---|---|
| PROV-polissen | aantal polissen |
| Dubbel lopend | Goed + Checken; percentage = dubbel lopend / PROV-polissen × 100, op 1 decimaal |
| Goed | aantal Goed |
| Checken | aantal Checken |
| Niet gevonden | aantal #N/B |

De knoppen per kantoor tonen het aantal dubbel lopend per groep, na de datumfilters. SQL: `dl_kpi` (per groep + `Totaal`).

### 10.4 Tellers (informatieregels)

| Tekst in het dashboard | SQL (`dl_tellers`) | Definitie |
|---|---|---|
| "N volmachtregels" | `vol_regels` | niet-lege VOCOL-regels |
| "waarvan N met een oud polisnummer" | `vol_regels_met_oud_polisnr` | regels met een echt oud polisnummer (vóór de geroyeerd-test) |
| "(N× "onbekend" e.d. genegeerd)" | `vol_regels_plaatsvervanger` | regels met een plaatsvervanger |
| "N unieke PROV-polissen" | `prov_polissen` | rijen in de uitkomst (na geroyeerd) |
| "N PROV-regels zonder polisnummer overgeslagen" | `prov_regels_zonder_polisnr` | zie H7 |
| "VOCOL: N van M volmachtpolissen met oud polisnr geroyeerd" | `vol_records_geroyeerd`, `vol_records_met_oud_polisnr` | records (6.4) die geroyeerd zijn / alle records |
| "PROCO: N PROV-polissen geroyeerd" | `prov_polissen_geroyeerd` | verschillende polissleutels met een geroyeerd record |
| "N regels" (bij PROCO) | `prov_regels` | niet-lege PROCO-regels |

### 10.5 Excel-export ("Excel per kantoor")

- **Tabblad "Samenvatting":**
  - bestanden en instellingen, en welke redenen als geroyeerd zijn overgeslagen;
  - per groep: PROV-polissen, Dubbel lopend, Goed, Checken, Niet gevonden, plus een totaalregel;
  - geldt na de **datumfilters**, maar **zonder** Toon en Zoeken.
- **Tabblad "Alle kantoren"** (of "Alle agenten") **en één tabblad per groep:** de polissen na datumfilters **én** Toon **én** Zoeken, met de kolommen uit 8.1.
  - De kolommen "Wijzigingsreden PROV/volmacht" alleen als er iets in staat.
- **Getallen:** tekst als `1001` wordt een getal; `0001004` blijft tekst. Datums worden echte Excel-datums (`dd-mm-jjjj`).
- **Volgorde:** de volgorde van de PROCO-selectie, of de gekozen sortering.
- **Tabbladnamen:** maximaal 31 tekens; `[]:*?/\` worden `-`.

> **Nieuwe omgeving:** het voorstel is om in plaats van deze Excel te exporteren naar **CSV en PDF**, zoals bij de andere dashboards. De voorwaarden (kolommen, formaat, voorloopnullen, indeling van de PDF) staan in [`WERKING-DASHBOARD.md`](WERKING-DASHBOARD.md), hoofdstuk 8.

---

## 11. Datums lezen

Geldt voor ingangsdatums en de hoofdvervaldatum. De regels worden **in deze volgorde** geprobeerd; levert een regel een ongeldige datum op, dan volgt de volgende:

| # | Vorm | Voorbeelden | Toelichting |
|---|---|---|---|
| 1 | `d-m-jjjj` of `d-m-jj` | `1-9-2008`, `01/09/08`, `1.9.2008`, `1 9 2008`, `1-2-2020 10:00` | scheidingsteken `-` `/` `.` of spatie; dag en maand 1–2 cijfers; jaar precies 2 of 4 cijfers; daarna mag tekst volgen die met een niet-cijfer begint. **Jaar < 100** (ook `0049`): < 50 → 20jj, anders 19jj |
| 2 | `jjjj-m-d` | `2008-09-01`, `2008/9/1` | scheidingsteken `-` `/` of `.` |
| 3 | `ddmmjjjj` | `01092008` | precies 8 cijfers, niet beginnend met `19` of `20` |
| 4 | `jjjjmmdd` | `20080901` | getal (eventueel met `.0`) tussen 19000101 en 22001231 |
| 5 | Excel-serienummer | `45000` → 15-03-2023 | getal > 0 en < 2958466: dagen sinds 30-12-1899 (decimalen worden afgekapt) |

- **Geldigheid:** het jaar moet 1900–2200 zijn (regel 1–4) en de datum moet bestaan; `31-2-2020` is ongeldig.
- **Onleesbaar:** de waarde blijft dan als tekst staan, telt niet als datum en valt buiten datumfilters.

SQL: `dl_datum(x)`.

---

## 12. Testgevallen

### 12.1 Vaste gevallen (P01–P30)

De testdata maak je met [`test/make_testdata.py`](test/make_testdata.py). Dat levert `VOCOL_test.exp`, `PROCO_test.exp` en `PROCO_test_reden.exp`; die laatste heeft extra kolommen Polis->Wijzigingsreden en Relatie->Kantoorcode. De eerste 35 PROCO-regels zijn vaste gevallen; daarna volgt willekeurige bulk.

Kolommen: uitkomst bij **slim** (standaard), **exact**, **geroyeerd niet overslaan** en **PROCO met reden-kolom**; daarna treffers, getoonde volmachtpolis, groep en PROV-regels bij de standaardinstelling. "—" = de polis valt weg (geroyeerd).

| Geval | PROV-polisnr | slim | exact | royed uit | met reden | treffers | getoonde vol.polis | groep | regels | Wat het test |
|---|---|---|---|---|---|---|---|---|---|---|
| P01 | 1001 | Goed | Goed | Goed | Goed | 1 | 900101 | Kantoor 5 | 1 | gewone match, zelfde relatie |
| P02 | 1002 | Checken | Checken | Checken | Checken | 1 | 900102 | Kantoor 9 | 1 | match, andere relatie |
| P03 | 1003 | #N/B | #N/B | #N/B | #N/B | 0 | – | Onbekend | 1 | geen match, relatie onbekend in VOCOL |
| P04 | 0001004 | Goed | #N/B | Goed | Goed | 1 | 900104 | Kantoor 5 | 1 | voorloopnullen |
| P05 | AB-1005 | Goed | #N/B | Goed | Goed | 1 | 900105 | Kantoor 5 | 1 | streepje/spatie/hoofdletters (`ab 1005`) |
| P06 | 1006 | Goed | Goed | Goed | Goed | 2 | 900162 | Kantoor 5 | 1 | 2 treffers; zelfde relatie pas bij de **tweede** → Goed (Excel zou Checken geven) |
| P07 | 1007 | #N/B | #N/B | Goed | #N/B | 0 | – | Kantoor 5 | 1 | volmachtpolis "Royement door client" |
| P08 | 1008 | Goed | Goed | Goed | Goed | 1 | 900108 | Kantoor 5 | 1 | "Herstel royement" = actief |
| P09 | ONBEKEND | #N/B | #N/B | #N/B | #N/B | 0 | – | Kantoor 5 | 1 | "onbekend" als oud polisnr wordt nooit geïndexeerd |
| P10 | 1010 | Goed | Goed | Goed | Goed | 1 | 900110 | Kantoor 5 | 3 | 2 opeenvolgende + 1 losse regel later → 1 polis, 3 regels |
| P11 | *(leeg)* | – | – | – | – | – | – | – | – | PROV zonder polisnummer → overgeslagen |
| P12 | 1012 | Goed | Goed | Goed | — | 1 | 900112 | Kantoor 5 | 1 | PROV-reden 43 → weg als de reden-kolom er is |
| P13 | 1013 | Checken | Checken | Checken | Checken | 1 | 900131 | **Kantoor 7** | 1 | kantoor via de relatie (7), niet van de gevonden polis (9) |
| P14 | 1014 | Checken | Checken | Checken | Checken | 1 | 900114 | Kantoor 9 | 1 | relatie niet in VOCOL → kantoor van gevonden polis |
| P15 | 1015 | #N/B | #N/B | #N/B | #N/B | 0 | – | Onbekend | 1 | geen match, geen kantoor |
| P16 | 1016 | Goed | Checken | Goed | Goed | 1 | 900116 | Kantoor 5 | 1 | relatienr `0116` vs `116` |
| P17 | 1017 | Goed | Goed | Goed | Goed | 1 | 900117 | Kantoor 5 | 1 | volmachtpolis met 3 dekkingsregels → 1 treffer |
| P18 | 1018 | Goed | Goed | Goed | Goed | 1 | 900118 | Kantoor 5 | 1 | dezelfde volmachtpolis twee keer, los van elkaar → 1 treffer |
| P19 | 1019 | Checken | Checken | Checken | Checken | 2 | *(leeg)* | Kantoor 5 | 1 | 2 volmachtregels zonder polisnummer → 2 treffers |
| P20 | 1020 | Goed | Goed | Goed | Goed | 2 | 900201 | Kantoor 5 | 1 | 2 polissen, beide zelfde relatie → de eerste |
| P21 | 1021 | Goed | Goed | Goed | Goed | 1 | 900121 | Kantoor 5 | 1 | geen ingangsdatum → valt weg zodra een PROV-datumfilter is ingesteld |
| P22 | 1022 | Goed | #N/B | Goed | Goed | 1 | 900122 | Kantoor 5 | 1 | punt in oud polisnr (`10.22`) |
| P23 | 10-23 | Goed | #N/B | Goed | Goed | 1 | 900123 | Kantoor 5 | 1 | streepje in PROV; spatie achter oud polisnr telt nooit |
| P24 | – | – | – | – | – | – | – | – | – | oud polisnr `-`, `0000`, `n.v.t.`, `Nieuw`, `x` → allemaal plaatsvervanger |
| P25 | 1251 / 1252 / 1253 / 1254 | Goed | Goed | Goed | — / Goed / Goed / — | 1 | 90121 / 90122 / 90123 / 90124 | Kantoor 5 | 1 | PROV-reden `040` (weg), `4` (actief), `1234` (actief), `49 einde` (weg) |
| P26 | 1261 / 1262 / 1263 | Goed | Goed | Goed | Goed | 1 | 90261 / 90262 / 90263 | Kantoor 5 | 1 | datums `2019-07-01` → 01-07-2019, `05/06/19` → 05-06-2019, `31-2-2020` → blijft tekst |
| P27 | 1027 | Goed | Goed | Goed | Goed | 1 | 900129 | Kantoor 5 | 1 | per agent: label "3 – Agent Oost" (eerste niet-lege omschrijving) |
| P28 | 1028 | Goed | Goed | Goed | Goed | 1 | 900281 | Kantoor 5 | 2 (met reden: 1) | eerst actieve regel, later losse regel met reden 43 → blijft in de uitkomst én telt als geroyeerd |
| P29 | 1029 | Goed | Goed | Goed | Goed | 1 | 900291 | Kantoor 5 | 1 | volmacht: eerste record "Royement", later losse actieve regel → telt |
| P30 | AB1030 | Goed | #N/B | Goed | Goed | 1 | 900130 | Kantoor 5 | 1 | `ab.1030` vs `AB1030` |

### 12.2 Totalen van de volledige testset

| Run | Instelling | PROV-polissen | Dubbel lopend | Goed | Checken | #N/B |
|---|---|---|---|---|---|---|
| C1 | slim, geroyeerd overslaan (standaard) | 1.479 | 527 | 372 | 155 | 952 |
| C2 | exact, geroyeerd overslaan | 1.479 | 425 | 260 | 165 | 1.054 |
| C3 | slim, geroyeerd niet overslaan | 1.479 | 757 | 575 | 182 | 722 |
| C4 | exact, geroyeerd niet overslaan | 1.479 | 614 | 404 | 210 | 865 |
| C5 | PROCO met reden + kantoorcode, standaard | 842 | 324 | 233 | 91 | 518 |
| C6 | als C5 + correcties: "herstel royement" → geroyeerd, "royement door client" → actief, "4" → geroyeerd | 603 | 221 | 162 | 59 | 382 |
| C7 | als C1, splitsen per agent | 1.479 | 527 | 372 | 155 | 952 |
| C8 | als C1 + PROV van 01-01-2010 t/m 31-12-2020 + volmacht vanaf 01-01-2020 | 55 | 55 | 46 | 9 | 0 |

Tellers bij C1:

| Teller | Waarde |
|---|---|
| vol_regels | 6.437 |
| vol_regels_met_oud_polisnr | 3.083 |
| vol_regels_plaatsvervanger | 2.154 |
| vol_records_met_oud_polisnr | 1.357 |
| vol_records_geroyeerd | 586 |
| prov_regels | 3.117 |
| prov_regels_zonder_polisnr | 122 |
| prov_polissen | 1.479 |

Bij C5 is daarnaast `prov_polissen_geroyeerd` = 681.

Per kantoor bij C1:

| Kantoor | PROV-polissen | Dubbel lopend | Goed | Checken | #N/B | % |
|---|---|---|---|---|---|---|
| Kantoor 12 | 318 | 121 | 84 | 37 | 197 | 38,1 |
| Kantoor 5 | 346 | 142 | 105 | 37 | 204 | 41,0 |
| Kantoor 7 | 318 | 129 | 90 | 39 | 189 | 40,6 |
| Kantoor 9 | 320 | 125 | 86 | 39 | 195 | 39,1 |
| Onbekend | 177 | 10 | 7 | 3 | 167 | 5,6 |

Een SQL-implementatie die hier op uitkomt, rekent op deze testset hetzelfde als het dashboard.

---

## 13. Hoe dit is gecontroleerd

| Controle | Wat | Uitkomst |
|---|---|---|
| **Volledig, per polis** | Dashboard headless gedraaid (Chromium) op de testset, met 8 instellingen (C1–C8); Excel-export + KPI's + tellers vergeleken met `01_referentie_duckdb.sql` | **Alles gelijk**: elke polis, elke kolom (28–29), KPI's, aantallen per groep en alle tellers |
| **Werkt de vergelijking?** | Twee bewuste fouten in een kopie van de SQL (geen "zelfde relatie eerst"; geen voorloopnullen weghalen) | Beide gevonden, met de juiste polissen |
| **Hulpfuncties** | De functies uit de HTML zelf (Node), de DuckDB-macro's en een letterlijke nabouw van de T-SQL-functies, op 13.228 waarden (sleutels, plaatsvervangers, redenen, datums) | **0 verschillen**, na twee correcties in de datumregel (jaar < 100 bij 4 cijfers; `20190101.0`) |
| **T-SQL-syntax** | Alle batches en alle 53 expressies in de functies door de T-SQL-parser van sqlglot | De rekenbatch (27 statements) en alle 53 expressies: zonder fouten. De functies als geheel kan sqlglot niet lezen (het mist procedurele T-SQL, ook bij geldige voorbeelden) |
| **Inlezen** | DuckDB `read_csv` uit het voorbeeld vs. regel-voor-regel inlezen | Zelfde 6.437 regels, zelfde volgorde en waarden |

**Niet gedaan:** het T-SQL-script is niet op een echte SQL Server uitgevoerd (die is hier niet beschikbaar). Draai daarom eerst de testset (H12) erdoorheen. Alle scripts staan in [`test/`](test/README.md).

---

## 14. De SQL gebruiken

### 14.1 Bestanden

| Bestand | Voor | Status |
|---|---|---|
| `sql/01_referentie_duckdb.sql` | DuckDB 1.x/2.x; ook bruikbaar als leesbare specificatie | getest (H13) |
| `sql/02_sqlserver_tsql.sql` | SQL Server 2017+ (TRIM/CONCAT_WS/STRING_AGG) | afgeleid; hulpfuncties getest; niet uitgevoerd |

### 14.2 Stappen → objecten

| Stap | DuckDB (view) | SQL Server (#tabel) |
|---|---|---|
| Instellingen | `dl_param`, `dl_reden_override` | `DECLARE @…`, `dbo.dl_reden_override` |
| Brondata | `stg_vocol`, `stg_proco` | `dbo.stg_vocol`, `dbo.stg_proco` |
| 1 Opschonen VOCOL | `dl_vol_regels` | `#vol_regels` |
| 6.2 Kantoor per relatie | `dl_rel_kantoor` | `#rel_kantoor` |
| 6.3 Agentomschrijving | `dl_agent_oms` | `#agent_oms` |
| 6.4–6.5 Records + geroyeerd | `dl_vol_records` | `#vol_records` |
| 6.6 Zoekindex | `dl_vol_index` | `#vol_index` |
| 1 Opschonen PROCO | `dl_prov_regels` | `#prov_regels` |
| 7 Records + geroyeerd | `dl_prov_records` | `#prov_records` |
| 7 Eén rij per polis | `dl_prov_polissen` | `#prov_polissen` |
| 8 Treffers | `dl_treffers`, `dl_treffers_per_polis` | `#treffers`, `#treffers_per_polis` |
| 8–9 Uitkomst | `dl_resultaat` | `#resultaat` |
| 10.1 Datumfilters | `dl_resultaat_gefilterd` | 6a |
| 10.3 KPI's | `dl_kpi` | 6b |
| 10.4 Tellers | `dl_tellers` | 6c |

### 14.3 Inlezen

- **`bronregel` is verplicht:** dat is het regelnummer in het bestand (kopregel = 1). Zonder bestandsvolgorde is "de eerste" niet te bepalen.
  - In SQL Server: `IDENTITY(2,1)` + `BULK INSERT` via een view (voorbeeld in het script).
  - In DuckDB: `read_csv` + `row_number() OVER ()` met `threads = 1` (voorbeeld in het script).
- **Tekst laden:** laad alles als tekst, tab-gescheiden, **zonder tekstscheidingsteken**, kopregel overslaan.
- **Tekenset:** UTF-8 = `CODEPAGE = '65001'`; Windows-1252 = `CODEPAGE = '1252'`; UTF-16 = `DATAFILETYPE = 'widechar'`.
- **Optionele PROCO-kolommen:** Wijzigingsreden en Kantoorcode mogen NULL zijn.

### 14.4 Draaien

**DuckDB:**

```sql
-- brontabellen vullen, dan:
.read sql/01_referentie_duckdb.sql
UPDATE dl_param SET slim = TRUE, royed_overslaan = TRUE, splits_per = 'kantoor';
SELECT * FROM dl_resultaat_gefilterd WHERE status <> 'nb' ORDER BY rij_prov;  -- dubbel lopend
SELECT * FROM dl_kpi ORDER BY groep = 'Totaal', groep;
SELECT * FROM dl_tellers;
```

**SQL Server:**

1. Voer het script één keer uit: dit maakt de tabellen en functies.
2. Vul `dbo.stg_vocol` en `dbo.stg_proco`.
3. Pas de `DECLARE`-regels onder "0. Instellingen" aan en voer het deel vanaf daar uit.

Je krijgt drie resultaten: lijst, KPI's, tellers.

### 14.5 Andere SQL-dialecten

- **PostgreSQL:**
  - `CREATE MACRO` wordt `CREATE FUNCTION … LANGUAGE sql IMMUTABLE`;
  - `regexp_matches(x, p)` wordt `x ~ p`; `arg_min(a, b)` wordt `(array_agg(a ORDER BY b))[1]`;
  - `try_cast` vervang je door een functie met een uitzondering;
  - `regexp_replace(…, 'g')` en `string_agg(… ORDER BY …)` werken hetzelfde.
- **Snowflake/BigQuery:** vergelijkbaar. Let op hoe regex-flags en `try_to_date` werken.

### 14.6 Prestaties

- **Sleutels één keer uitrekenen:** het script zet tussenresultaten in tabellen en maakt indexen op `oud_sleutel` en `pol_sleutel`.
- **Scalar functions (SQL Server):** die worden pas vanaf SQL Server 2019 *inlined*. `dl_alfanum` (de plaatsvervanger-test) gebruikt een lus en is de traagste. Wil je meer snelheid, maak dan een berekende kolom of draai de test alleen op niet-lege `polisnr_oude_mij`; dat laatste doet het script al.
- **Gemeten (DuckDB):** 643.700 VOCOL-regels + 93.510 PROCO-regels kosten ongeveer 2 seconden voor de uitkomst en KPI's, en 4 seconden voor de tellers, op 4 processorkernen. Voor SQL Server is niet gemeten.

---

## 15. Randgevallen en bewuste keuzes

1. **"Eerste" = eerste in het bestand.** Dat bepaalt:
   - welke volmachtpolis getoond wordt bij meerdere treffers;
   - welk PROV-record de gegevens levert;
   - welk kantoor bij een relatie hoort;
   - welke agentomschrijving geldt.

   Zonder `bronregel` is dit niet reproduceerbaar.

2. **Samenvoegen alleen bij opeenvolgende regels**, en hoofdlettergevoelig op de opgeschoonde tekst. Niet-opeenvolgende dubbele regels worden later toch ontdubbeld (op sleutel). Het verschil zit alleen in de tellers en in welk record "het eerste" is.
3. **Geroyeerd per record, niet per polis** (H7, P28 en P29). Wil je in SQL liever per polis beslissen ("geroyeerd als het eerste record geroyeerd is"), dan wijkt de uitkomst alleen af bij polissen met verschillende redenen per regel. Leg dat dan vast als bewuste afwijking.
4. **Getoonde relatie van een volmachtpolis = die van het eerste record.** Staat dezelfde volmachtpolis met verschillende relatienummers in VOCOL, dan telt alleen de eerste.
5. **Kantoor via de relatie uit alle VOCOL-regels**, ook regels zonder oud polisnummer en geroyeerde regels.
6. **Plaatsvervangers en datums:**
   - een plaatsvervanger wordt herkend op de *A-Z/0-9-inhoud*, dus `N/A` = `NA` en `Nieuw!` = `NIEUW`;
   - letters met accent tellen daarbij niet mee, `É` valt weg;
   - jaartallen onder 100 in een datum worden aangevuld (`1-1-0049` → 2049);
   - Excel-serienummers worden zonder jaartalcontrole omgerekend: `1132019` geeft een datum in het jaar 4999. Komt in ANVA-exports niet voor.
7. **SQL Server-specifiek:**
   - `dbo.dl_t` maakt van een harde spatie of tab *in* een waarde een gewone spatie; het dashboard laat die binnenin staan. Alleen relevant in de stand "exact";
   - `UPPER('ß')` blijft `ß` (in JavaScript wordt het `SS`);
   - vergelijkingen gebruiken `Latin1_General_BIN2`, zodat een hoofdletter- of accentongevoelige databasecollatie de uitkomst niet verandert.
8. **De Excel "X.ZOEKEN" geeft #N/B als niets gevonden wordt.** In het dashboard en in de SQL is dat de status `nb`, met de tekst `#N/B`.
9. **Relatienummer kolom B** van PROCO wordt nergens gebruikt; alleen kolom C (zoals in de oorspronkelijke formule).
10. **Een PROV-polis zonder treffer** heeft geen volmachtgegevens. Bij een ingesteld volmacht-datumfilter valt hij dus altijd weg.

---

## 16. Verschillen met de oorspronkelijke Excel

| Onderwerp | Excel (X.ZOEKEN + ALS) | Dashboard / SQL |
|---|---|---|
| Per wat | per regel (dekkingsregels geven dubbelen) | per polis (één uitkomst per PROV-polis) |
| Meerdere treffers | alleen de eerste telt | Goed zodra één treffer dezelfde relatie heeft; aantal treffers zichtbaar |
| Vergelijken | exact, getal ≠ tekst | als tekst; "slim" negeert spaties, leestekens en voorloopnullen |
| "onbekend" als oud polisnr | telt mee | genegeerd (plaatsvervanger) |
| Geroyeerd | geen filter | wijzigingsreden 40 t/m 49 wordt overgeslagen (aan/uit) |
| Kantoor | niet aanwezig | via de relatie, anders de gevonden volmachtpolis |
| Kolomindeling PROV | met "Komt dubbel voor" in E | .exp zonder die kolom; herkenning op kolomnaam |

---

## 17. Begrippen

| Begrip | Betekenis |
|---|---|
| **VOCOL** | ANVA-selectie van de volmacht |
| **PROCO** | ANVA-selectie van de provinciale polissen |
| **Oud polisnummer** | VOCOL-veld "Polisnr. oude mij.": het polisnummer bij de vorige maatschappij |
| **Dubbel lopend** | de PROV-polis staat als oud polisnummer bij een volmachtpolis, en beide zijn actief |
| **Goed** | dubbel lopend, zelfde relatienummer: zeker dezelfde klant |
| **Checken** | dubbel lopend, ander relatienummer: handmatig nakijken |
| **#N/B** | niet gevonden: loopt niet dubbel |
| **Sleutel** | genormaliseerde waarde om nummers te vergelijken (H5) |
| **Plaatsvervanger** | waarde in het oude-polisnummerveld die geen nummer is ("onbekend", "n.v.t.", …) |
| **Record** | één of meer opeenvolgende regels van dezelfde polis, samengevoegd |
| **Treffer** | een unieke volmachtpolis waarvan het oude polisnummer gelijk is aan het PROV-polisnummer |
| **Geroyeerd** | wijzigingsreden 40 t/m 49 (of omschrijving met "royement"): polis loopt niet meer |
| **bronregel** | regelnummer in het .exp-bestand; bepaalt "de eerste" |
