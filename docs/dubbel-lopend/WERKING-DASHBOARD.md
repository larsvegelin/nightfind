# Dubbel lopend – PROV × Volmacht: zo werkt het dashboard

Het dashboard (`dubbel-lopend-check.html`) controleert of polissen dubbel lopen: een polis die is overgezet naar de volmacht, terwijl de oude provinciale polis nog actief is. Je laadt twee ANVA-selecties in en het dashboard laat per polis zien of hij dubbel loopt, per kantoor, met filters en een Excel-export.

De bestanden worden alleen in je eigen browser gelezen. Er wordt niets geüpload of opgeslagen.

> Wil je de controle nabouwen in SQL? De volledige rekenregels en kant-en-klare SQL staan in [`README.md`](README.md) en de map [`sql/`](sql/).

---

## 1. Wat het controleert

Bij het overzetten naar de volmacht krijgt de nieuwe volmachtpolis het oude provinciale polisnummer in het veld **Polisnr. oude mij.** Het dashboard zoekt elk provinciaal polisnummer op in dat veld:

| Situatie | Controle | Dubbel lopend | Betekenis |
|---|---|---|---|
| Gevonden, **zelfde** relatienummer | **Goed** | Ja | Zeker dubbel lopend, dezelfde klant. Actie: oude PROV-polis royeren |
| Gevonden, **ander** relatienummer | **Checken** | Ja | Waarschijnlijk dubbel, maar op een andere relatie. Handmatig nakijken |
| Niet gevonden | **#N/B** | Nee | Loopt niet dubbel |

> "Goed" betekent dus niet "geen probleem". Het betekent dat de koppeling betrouwbaar is: de polis loopt **wél** dubbel.

Dit is dezelfde controle als de Excel-formules `X.ZOEKEN(PROV!D; VOLMACHT!U; VOLMACHT!D)` en `ALS(…=PROV!C; "Goed"; "Checken")`, met deze verbeteringen:

- **Per polis:** één uitkomst per polis in plaats van per dekkingsregel.
- **Slim vergelijken:** `0001004` = `1004` en `AB-1005` = `ab 1005` (aan/uit).
- **Geen schijntreffers:** "onbekend", "n.v.t." en vergelijkbare waarden tellen niet als oud polisnummer.
- **Geroyeerde polissen tellen niet mee:** wijzigingsreden 40 t/m 49 (aan/uit).
- **Meerdere treffers:** "Goed" zodra één van de gevonden volmachtpolissen hetzelfde relatienummer heeft.
- **Groepering en filters:** splitsen per kantoor of agent, filters op ingangsdatum, export met een tabblad per kantoor.

---

## 2. Wat je nodig hebt

| Selectie | Wat | Belangrijkste kolommen |
|---|---|---|
| **VOCOL** (volmacht) | ANVA-selectie van de volmachtpolissen, 21 kolommen | A Kantoorcode, D Relatienummer, F Polisnummer, J Wijzigingsreden, K Ingangsdatum, **U Polisnr. oude mij.** |
| **PROCO** (provinciaal) | ANVA-selectie van de provinciale polissen, 35 kolommen | A Ingangsdatum, **C Relatienummer**, **D Polisnummer**, N Agent |

- **Bestandsformaat:** het liefst het **.exp-bestand** uit ANVA. Excel (.xlsx/.xls) en CSV werken ook.
- **Internet:** alleen nodig voor Excel-bestanden en de Excel-export (daarvoor laadt het dashboard de Excel-lezer SheetJS). Een .exp-bestand wordt ook zonder internet gelezen.
- **Tip:** voeg **Polis->Wijzigingsreden** toe aan selectie PROCO. Dan kunnen ook geroyeerde provinciale polissen worden overgeslagen (zie 4.2).

---

## 3. Stap voor stap

### Stap 1 – Openen

Open `dubbel-lopend-check.html` in Chrome, Edge of Firefox, of gebruik de pagina in Claude.

### Stap 2 – Selecties laden

Bovenaan staan twee vakken: **Volmacht (VOCOL)** en **Provinciaal (PROCO)**.

- **Laden:** sleep het bestand in het vak, of klik in het vak om een bestand te kiezen.
- **Beide tegelijk:** je mag **beide bestanden tegelijk** in één vak slepen. Het dashboard herkent zelf welke welke is, aan de kolomnamen en aan "vocol"/"proco" in de bestandsnaam.
- **Verkeerd vak:** sleep je een bestand in het verkeerde vak, dan verplaatst het dashboard het naar het goede vak, met de melding "herkend als …".
- **Excel met twee tabbladen:** heeft één Excel beide selecties op aparte tabbladen, dan worden beide vakken gevuld. Met **Tabblad** kies je zelf een ander blad.
- **Voortgang:** bij grote bestanden zie je hoe ver het inlezen is (in %).

### Stap 3 – Het bestandsvak controleren

Na het inlezen toont elk vak:

- **aantal regels:** het aantal niet-lege regels in het bestand.
- **Kopregel:** het regelnummer van de kolomnamen. Meestal 1. `0` betekent "geen kopregel"; dan gebruikt het dashboard de vaste kolomindeling.
- **Kolomlabels:** per belangrijk veld de kolomletter waarin het gevonden is.

| Kleur | Betekenis |
|---|---|
| zwart | gevonden op kolomnaam |
| oranje | kolomnaam niet herkend, vaste kolomletter gebruikt: even controleren |
| rood | **niet gevonden**: kies de kolom zelf onder **Kolommen aanpassen** |

Verplicht zijn:

- **VOCOL:** Polisnr. oude mij. en Relatienummer.
- **PROCO:** Polisnummer en Relatienummer.

Verder kun je de volgende meldingen zien:

- **"Let op: dit bestand lijkt meer op de … selectie":** het bestand zit waarschijnlijk in het verkeerde vak.
- **"Geen enkele regel heeft een ingevuld Polisnr. oude mij.":** in VOCOL staat alleen "onbekend" of niets, dus er kan niets dubbel lopen.
- **"Geen gegevensregels gevonden":** het bestand is niet goed gelezen. Kijk bij **Bestandsinfo** (hoofdstuk 7).

### Stap 4 – De controle

Zodra beide vakken in orde zijn, verschijnt **Controle**.

**Bovenaan de instellingen**

| Instelling | Standaard | Wat het doet |
|---|---|---|
| **Splits per** Kantoor / Agent | Kantoor | waarop de knoppen, de kolom en de export worden gegroepeerd |
| **Negeer spaties, punten, streepjes en voorloopnullen** | aan | uit = exacte vergelijking, zoals X.ZOEKEN |
| **Geroyeerde polissen overslaan** | aan | wijzigingsreden 40 t/m 49 telt niet mee (zie 4.2) |

**De tegels.** Klik op een tegel om de tabel daarop te filteren.

| Tegel | Telt |
|---|---|
| PROV-polissen | alle provinciale polissen in de selectie (na datumfilter en gekozen kantoor) |
| **Dubbel lopend** | Goed + Checken, met het percentage van alle polissen |
| Goed | zelfde relatienummer |
| Checken | ander relatienummer |
| Niet gevonden | #N/B, loopt niet dubbel |

**De filters**

- **Ingangsdatum PROV** en **Ingangsdatum volmacht:** van / t/m, inclusief. Onder het veld staat welke datums in het bestand voorkomen. Polissen **zonder datum** vallen weg zodra je een datumfilter instelt. Bij het volmachtfilter valt ook alles weg wat niet gevonden is.
- **Toon:** Dubbel lopend (standaard), Alleen Checken, Alleen Goed, Niet gevonden, of Alle PROV-polissen.
- **Zoeken:** op polisnummer, relatienummer, naam, postcode, kenteken of woonplaats, ook in de gevonden volmachtpolissen. Meerdere woorden moeten allemaal voorkomen.
- **Filters wissen:** zet alles terug naar de standaard.

**De kantoorknoppen.** Per kantoor (of agent) staat het aantal dubbel lopende polissen. Klik erop om alleen dat kantoor te zien.

**De regel met de formule.** Daar zie je welke kolommen worden vergeleken, bijvoorbeeld `X.ZOEKEN(PROV!D; VOLMACHT!U; VOLMACHT!D)`. Ook staat er hoeveel regels zijn ingelezen, hoeveel daarvan een oud polisnummer hebben, hoeveel "onbekend" e.d. zijn genegeerd en hoeveel unieke PROV-polissen er zijn.

### Stap 5 – De tabel lezen

Eén regel per provinciale polis. Kolomkoppen met een paarse streep bovenaan horen bij PROCO, met een blauwe streep bij VOCOL.

| Kolom | Inhoud |
|---|---|
| Kantoor / Agent | groep (zie 4.3) |
| Dubbel lopend | Ja / Nee |
| Controle | Goed / Checken / #N/B (beweeg erover voor uitleg) |
| Relatienr, Polisnr, Ingangsdatum PROV | van de provinciale polis |
| Naam, Branche, Maatschappij PROV | van de provinciale polis |
| Wijzigingsreden PROV | alleen als die kolom in PROCO staat en gevuld is |
| Relatienr volmacht (X.ZOEKEN) | relatienummer van de gevonden volmachtpolis |
| Polisnr volmacht | de gevonden volmachtpolis. **+1, +2 …** = er zijn meer; beweeg erover voor de nummers |
| Ingangsdatum, Maatschappij, Branche, Wijzigingsreden volmacht | van de gevonden volmachtpolis |
| Treffers | aantal verschillende volmachtpolissen met dit oude polisnummer |

- **Sorteren:** klik op een kolomkop (nogmaals = omgekeerd).
- **Pagina's:** 100 polissen per pagina, met Vorige / Volgende.

### Stap 6 – Exporteren

- **Excel per kantoor:** maakt `dubbel-lopend_JJJJ-MM-DD.xlsx` met:
  - **Samenvatting:** bestanden, instellingen, overgeslagen geroyeerde polissen, en per kantoor de aantallen (PROV-polissen, dubbel lopend, Goed, Checken, niet gevonden), met totaal. Hier gelden alleen de datumfilters.
  - **Alle kantoren:** alle polissen volgens je filters (datum, Toon, Zoeken), met extra kolommen als postcode, woonplaats, kenteken, agent, alle volmacht-polisnummers en regelnummers in de bronbestanden.
  - **Eén tabblad per kantoor.**
- **Kopieer tabel:** kopieert alle getoonde regels (alle pagina's, huidige filters en kantoor). Plak ze direct in Excel.

> Voor de nieuwe omgeving is het voorstel om te exporteren naar **CSV en PDF**, zoals bij de andere dashboards. Zie hoofdstuk 8.

---

## 4. Wat er achter de schermen gebeurt

### 4.1 Van regels naar polissen

- **Eén regel per dekking:** ANVA zet een polis met meerdere dekkingen op meerdere regels. Het dashboard voegt die samen tot één polis. In de export staat hoeveel regels een polis had.
- **Regels zonder polisnummer:** in PROCO worden die overgeslagen en geteld.
- **Plaatsvervangers:** VOCOL-regels zonder echt oud polisnummer doen niet mee aan het zoeken. Denk aan leeg, `onbekend`, `n.v.t.`, `NB`, `geen`, `nieuw`, `-`, `0000`, `x` enzovoort.
- **"Slim" vergelijken:** voor het vergelijken worden spaties, `.`, `-`, `/`, `_`, `,` en voorloopnullen weggelaten en worden hoofd- en kleine letters gelijk behandeld. Dat geldt voor polisnummers, oude polisnummers en relatienummers.

### 4.2 Geroyeerd (wijzigingsreden 40 t/m 49)

Een geroyeerde polis loopt niet meer, dus kan hij niet dubbel lopen. Als het vinkje aan staat:

- **Code:** een wijzigingsreden met code **40 t/m 49** telt als geroyeerd, ook als die met voorloopnul of met tekst erachter staat (`041`, `41 Royement`).
- **Omschrijving:** staat er alleen een omschrijving (zo is het in VOCOL), dan telt een omschrijving met **"royement"**, "royering", "geroyeerd" of "royeren" als geroyeerd. **"Herstel royement"** en "… ongedaan" tellen juist als actief.
- **Effect:** een geroyeerde volmachtpolis telt niet als treffer. Een geroyeerde provinciale polis verdwijnt uit de lijst; dat kan alleen als PROCO een kolom Wijzigingsreden heeft.
- **Zelf aanpassen:** onder **Wijzigingsredenen bekijken / aanpassen** staan alle redenen uit je bestanden, met aantallen.
  - **Rood doorgestreept** = telt als geroyeerd.
  - Klik op een reden om hem om te zetten. Een **\*** betekent dat je hem zelf hebt aangepast.
  - Je keuze wordt onthouden.

### 4.3 Kantoor en agent

De PROCO-selectie heeft geen kantoorcode. Het dashboard bepaalt het kantoor zo:

1. de kantoorcode van **dezelfde relatie** in de VOCOL-selectie (de eerste die gevuld is);
2. anders de kantoorcode van de **gevonden volmachtpolis**;
3. anders **Onbekend**.

Een kantoorcode met alleen cijfers wordt getoond als "Kantoor 5".

Bij **Splits per Agent** geldt de agent van de provinciale polis, anders die van de gevonden volmachtpolis. De omschrijving komt uit VOCOL ("5 – Assurantiekantoor …").

### 4.4 Welke volmachtpolis wordt getoond?

Zijn er meerdere treffers, dan toont het dashboard de **eerste met hetzelfde relatienummer**, anders gewoon de eerste (in de volgorde van het bestand). De andere staan in de tooltip bij "+n" en in de export.

---

## 5. Wat wordt onthouden

In je browser worden onthouden:

- slim vergelijken aan/uit;
- splitsen per kantoor of agent;
- geroyeerde polissen overslaan aan/uit;
- je handmatige aanpassingen van wijzigingsredenen.

**Niet** onthouden: de bestanden en de filters. Na opnieuw openen laad je de bestanden opnieuw.

---

## 6. Snelheid en grote bestanden

- **Snelheid:** een .exp van 1,2 miljoen regels (ruim 250 MB) wordt in een paar seconden gelezen.
- **Geheugen:** van VOCOL bewaart het dashboard alleen de regels met een echt oud polisnummer, plus per relatie het kantoor.
- **Excel:** Excel-bestanden zijn trager dan .exp, omdat ze helemaal in het geheugen worden gelezen.

---

## 7. Problemen oplossen

| Wat je ziet | Wat te doen |
|---|---|
| Bestand wordt niet (goed) gelezen | Open **Bestandsinfo** onder het vak en klik **Kopieer bestandsinfo**. Je krijgt soort bestand, tekenset, scheidingsteken, aantallen en kolomnamen, zonder klantgegevens. Stuur dat door |
| Rood label "Kolom niet gevonden" | Kies de juiste kolom onder **Kolommen aanpassen** |
| Kopregel klopt niet | Vul het juiste regelnummer in bij **Kopregel** (`0` = geen kopregel) |
| Rode balk "De Excel-lezer kon niet worden geladen" | Geen internet of de site wordt geblokkeerd. .exp-bestanden werken wel; Excel openen en exporteren niet |
| Alles is #N/B | Controleer of VOCOL echte oude polisnummers heeft (melding in het vak) en of de juiste kolommen gekozen zijn |
| Geroyeerde provinciale polissen staan er nog in | PROCO heeft geen kolom Wijzigingsreden: voeg die toe aan de selectie |
| Polissen verdwijnen bij een datumfilter | Ze hebben geen (leesbare) ingangsdatum. Het aantal staat onder het datumveld |
| Je zoekt een polis die je niet ziet | Zet **Toon** op "Alle PROV-polissen" en wis het zoekveld |

---

## 8. Voorstel: export als CSV en PDF

**Vraag:** is CSV en PDF genoeg, of is Excel met een tabblad per kantoor nodig?
**Voorstel:** CSV en PDF, zoals bij de andere dashboards.

**Advies: CSV en PDF is genoeg.** Het tabblad per kantoor is gemak, geen extra informatie: elke polis heeft al een kolom *Kantoor*. Je kunt dus in de CSV op kantoor filteren, of per kantoor exporteren door eerst op dat kantoor te filteren. Het moet dan wel aan de voorwaarden hieronder voldoen.

### 8.1 Wat de huidige Excel geeft, en hoe CSV + PDF dat afdekt

| Huidige Excel ("Excel per kantoor") | Met CSV + PDF |
|---|---|
| Tabblad **Samenvatting**: bestanden, instellingen, aantallen per kantoor + totaal | **PDF**, eerste pagina: dezelfde aantallen per kantoor + totaal, met de gebruikte bestanden, instellingen en filters |
| Tabblad **Alle kantoren**: alle polissen, alle kolommen | **CSV**: één regel per polis, dezelfde kolommen, inclusief *Kantoor* |
| **Eén tabblad per kantoor** | CSV of PDF van één kantoor door eerst op dat kantoor te filteren; in de PDF begint elk kantoor op een nieuwe pagina |
| Echte datums en getallen, filterknoppen per kolom | CSV openen in Excel en zelf filteren (let op voorloopnullen, 8.2) |

Excel met een tabblad per kantoor is alleen nodig als kantoren hun lijst echt als één bestand met tabbladen moeten krijgen. Of als gebruikers de CSV niet zelf in Excel willen openen en filteren.

### 8.2 Voorwaarden voor de CSV

1. **Volgt de filters op het scherm:** ingangsdatums, *Toon*, zoeken en het gekozen kantoor. Zo kun je per kantoor exporteren.
2. **Alle kolommen van de huidige export, met dezelfde namen en in dezelfde volgorde:**
   - Kantoor (of Agent), Dubbel lopend, Controle;
   - Relatienr PROV, Polisnr PROV, Ingangsdatum PROV, Naam, Branche PROV, Maatschappij PROV, Wijzigingsreden PROV;
   - Relatienr volmacht (X.ZOEKEN), Polisnr volmacht, Ingangsdatum volmacht, Maatschappij volmacht, Branche volmacht, Wijzigingsreden volmacht, Treffers;
   - Postcode, Woonplaats, Kenteken, Agent PROV, Hoofdvervaldatum PROV;
   - Kantoorcode volmacht, Medewerker volmacht, Alle volmacht polisnrs, Alle volmacht relatienrs;
   - Regels in PROV, Rij PROV, Rij volmacht.

   Wat elke kolom betekent: [`README.md`](README.md), paragraaf 8.1.
3. **Formaat voor een Nederlandse Excel:** puntkomma als scheidingsteken, UTF-8 **met BOM** (anders worden é en ë verminkt), datums als `dd-mm-jjjj`. Velden met een puntkomma of aanhalingsteken staan tussen aanhalingstekens. Dat geldt bijvoorbeeld voor "Alle volmacht polisnrs", waar de nummers met komma's gescheiden zijn.
4. **Voorloopnullen blijven bewaard.** Excel haalt bij dubbelklikken op een CSV voorloopnullen weg (`0001004` wordt `1004`) en zet lange nummers in wetenschappelijke notatie. Polis- en relatienummers moeten dus als tekst binnenkomen. Kies één aanpak, dezelfde als bij de andere dashboards:
   - openen via *Gegevens > Uit tekst/CSV* en die kolommen op *Tekst* zetten; of
   - de nummers in de CSV schrijven als `="0001004"`. Dat werkt in Excel direct, maar is minder netjes voor andere programma's.
5. **Bestandsnaam met datum en eventueel kantoor**, bijvoorbeeld `dubbel-lopend_2026-12-31_kantoor-5.csv`.

### 8.3 Voorwaarden voor de PDF

De PDF is het **overzicht om te delen**; de volledige gegevens staan in de CSV.

1. **Eerste pagina:** de aantallen per kantoor (PROV-polissen, Dubbel lopend, Goed, Checken, Niet gevonden, % dubbel) met totaal, plus de bestanden, de instellingen (slim vergelijken, geroyeerd overslaan, welke redenen als geroyeerd tellen) en de filters.
2. **Daarna per kantoor (nieuwe pagina):** de **dubbel lopende** polissen (Goed en Checken), met een beperkte set kolommen, want alle 29 passen niet op A4:
   - Controle;
   - Relatienr PROV, Polisnr PROV, Naam;
   - Polisnr volmacht, Relatienr volmacht, Ingangsdatum volmacht, Wijzigingsreden volmacht;
   - Treffers.

   Liggend A4, kolomkoppen herhaald op elke pagina.
3. **Volgt dezelfde filters als de CSV.** Staat *Toon* op "Alle PROV-polissen", dan wordt de lijst lang. Overweeg daarom in de PDF altijd alleen Goed + Checken te tonen, en #N/B alleen als aantal.

### 8.4 Wat er verandert ten opzichte van nu

- **Huidig dashboard:** het bestand `dubbel-lopend-check.html` exporteert nu nog naar Excel ("Excel per kantoor"). Het voorstel geldt voor de nieuwe omgeving. Het huidige dashboard kan worden omgebouwd naar CSV + PDF als dat gewenst is.
- **De berekening verandert niet.** Alleen de vorm van de export verschilt.

## 9. Begrippen

| Begrip | Betekenis |
|---|---|
| VOCOL | ANVA-selectie van de volmacht |
| PROCO | ANVA-selectie van de provinciale polissen |
| Polisnr. oude mij. | het polisnummer bij de vorige maatschappij, ingevuld op de volmachtpolis |
| Dubbel lopend | het provinciale polisnummer staat als oud polisnummer bij een actieve volmachtpolis |
| Goed / Checken / #N/B | zelfde relatie / andere relatie / niet gevonden |
| Treffer | een volmachtpolis waarvan het oude polisnummer gelijk is aan het provinciale polisnummer |
| Geroyeerd | wijzigingsreden 40 t/m 49 (of een omschrijving met "royement"): de polis loopt niet meer |
