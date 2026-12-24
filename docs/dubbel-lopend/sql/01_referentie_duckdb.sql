/* =========================================================================
   DUBBEL LOPEND – PROV × VOLMACHT
   Referentie-implementatie in DuckDB (1.x / 2.x)
   -------------------------------------------------------------------------
   Deze SQL doet exact wat het HTML-dashboard (dubbel-lopend-check.html)
   doet. Hij is per polis vergeleken met de Excel-export van het dashboard
   op 8 combinaties van instellingen (zie ../README.md, hoofdstuk 12).

   Opbouw (de nummers verwijzen naar de stappen in README.md):
     0  instellingen + handmatige redencorrecties
     1  brontabellen (één rij per regel uit het .exp-bestand)
     2  hulpfuncties: opschonen, sleutel, plaatsvervanger, royement, datum
     3  VOCOL: regels → kantoor per relatie → records → zoekindex
     4  PROCO: regels → records → één rij per polis
     5  koppelen + uitkomst (Goed / Checken / #N/B) + kantoor/agent
     6  filters, KPI's en tellers
   ========================================================================= */


-- -------------------------------------------------------------------------
-- 0. Instellingen (dezelfde knoppen als in het dashboard)
-- -------------------------------------------------------------------------
CREATE OR REPLACE TABLE dl_param (
    slim            BOOLEAN NOT NULL,  -- vinkje "Negeer spaties, punten, streepjes en voorloopnullen" (standaard aan)
    royed_overslaan BOOLEAN NOT NULL,  -- vinkje "Geroyeerde polissen overslaan" (standaard aan)
    splits_per      VARCHAR NOT NULL,  -- 'kantoor' (standaard) of 'agent'
    prov_van DATE, prov_tm DATE,       -- filter Ingangsdatum PROV, grenzen inclusief; NULL = geen grens
    vol_van  DATE, vol_tm  DATE        -- filter Ingangsdatum volmacht (van de getoonde volmachtpolis)
);
INSERT INTO dl_param VALUES (TRUE, TRUE, 'kantoor', NULL, NULL, NULL, NULL);

-- Handmatige correcties op wijzigingsredenen (de klikbare redenen in het dashboard).
-- Leeg = de standaardregel geldt (code 40 t/m 49 of een omschrijving met "royement").
CREATE OR REPLACE TABLE dl_reden_override (
    reden_sleutel VARCHAR PRIMARY KEY,  -- dl_reden_sleutel(reden): kleine letters, spaties samengevoegd
    geroyeerd     BOOLEAN NOT NULL
);


-- -------------------------------------------------------------------------
-- 1. Brontabellen: één rij per regel uit het .exp-bestand, alles als tekst.
--    bronregel = regelnummer in het bestand (kopregel = 1, eerste data = 2).
--    De volgorde is nodig: "eerste" betekent overal "eerste in het bestand".
-- -------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS stg_vocol (
    bronregel         INTEGER NOT NULL,
    kantoorcode       VARCHAR,  -- A  Relatie->Kantoorcode
    agent             VARCHAR,  -- B  Relatie->Agent op relatienivo (code)
    agent_oms         VARCHAR,  -- C  RelatieOms->Agent op relatienivo (omschrijving)
    relatienummer     VARCHAR,  -- D  Relatie->Relatienummer
    naam              VARCHAR,  -- E  Relatie->Voorletters/voorvoegsels/achternaam
    polisnummer       VARCHAR,  -- F  Polis->Polisnummer
    maatschappij      VARCHAR,  -- G  Polis->Maatschappij (omschrijving)
    branche_code      VARCHAR,  -- H  Polis->Branche (code)
    branche           VARCHAR,  -- I  Polis->Branche (omschrijving)
    wijzigingsreden   VARCHAR,  -- J  Polis->Wijzigingsreden (omschrijving; een code mag ook)
    ingangsdatum      VARCHAR,  -- K  Polis->Ingangsdatum
    wijzigingsdatum   VARCHAR,  -- L
    premievervaldatum VARCHAR,  -- M
    hoofdvervaldatum  VARCHAR,  -- N
    incassobedrag     VARCHAR,  -- O
    opmaakdatum       VARCHAR,  -- P
    medewerker        VARCHAR,  -- Q
    wacht_jn          VARCHAR,  -- R
    medewerker_2      VARCHAR,  -- S
    dekking           VARCHAR,  -- T  Dekking->Dekking (één regel per dekking!)
    polisnr_oude_mij  VARCHAR   -- U  Polis->Polisnr. oude mij.
);

CREATE TABLE IF NOT EXISTS stg_proco (
    bronregel             INTEGER NOT NULL,
    ingangsdatum          VARCHAR,  -- A  Polis->Ingangsdatum
    relatienummer_b       VARCHAR,  -- B  Relatie->Relatienummer (wordt niet gebruikt)
    relatienummer         VARCHAR,  -- C  Relatie->Relatienummer (deze wordt vergeleken)
    polisnummer           VARCHAR,  -- D  Polis->Polisnummer (deze wordt opgezocht)
    voorletters           VARCHAR,  -- E
    voorvoegsels          VARCHAR,  -- F
    achternaam            VARCHAR,  -- G
    straat                VARCHAR,  -- H
    huisnummer            VARCHAR,  -- I
    huisnummer_toevoeging VARCHAR,  -- J
    postcode              VARCHAR,  -- K
    woonplaats            VARCHAR,  -- L
    geboortedatum         VARCHAR,  -- M
    agent                 VARCHAR,  -- N  Relatie->Agent op relatienivo
    branche               VARCHAR,  -- O  PolisOms->Branche
    maatschappij          VARCHAR,  -- P  PolisOms->Maatschappij
    hoofdvervaldatum      VARCHAR,  -- Q
    termijn               VARCHAR,  -- R
    verzekerd_bedrag      VARCHAR,  -- S
    gewicht               VARCHAR,  -- T
    kenteken              VARCHAR,  -- U
    meldcode              VARCHAR,  -- V
    kilometrage           VARCHAR,  -- W
    cataloguswaarde       VARCHAR,  -- X
    dagwaarde             VARCHAR,  -- Y
    bruto_premie          VARCHAR,  -- Z
    netto_premie          VARCHAR,  -- AA
    assurantiebelasting   VARCHAR,  -- AB
    incassobedrag         VARCHAR,  -- AC
    bm_terugvaltrede      VARCHAR,  -- AD
    gezinssamenstelling   VARCHAR,  -- AE
    dekking_1             VARCHAR,  -- AF DekkingOms->Dekking 1
    polis_dekking_1       VARCHAR,  -- AG PolisOms->Dekking 1
    soort_relatie         VARCHAR,  -- AH
    polisnr_oude_mij      VARCHAR,  -- AI (wordt niet gebruikt)
    wijzigingsreden       VARCHAR,  -- OPTIONEEL: staat niet in de standaard PROCO-selectie (dan NULL laten)
    kantoorcode           VARCHAR   -- OPTIONEEL: staat niet in de standaard PROCO-selectie (dan NULL laten)
);

/* Voorbeeld: .exp-bestand direct inlezen (tab-gescheiden, zonder tekstscheidingsteken).
   Zet threads op 1 zodat row_number() de bestandsvolgorde volgt.

   SET threads = 1;
   INSERT INTO stg_vocol
   SELECT row_number() OVER () + 1, *
   FROM read_csv('VOCOL.exp', delim = '\t', header = false, skip = 1, quote = '', escape = '',
                 all_varchar = true, null_padding = true, columns = {
       'a':'VARCHAR','b':'VARCHAR','c':'VARCHAR','d':'VARCHAR','e':'VARCHAR','f':'VARCHAR','g':'VARCHAR',
       'h':'VARCHAR','i':'VARCHAR','j':'VARCHAR','k':'VARCHAR','l':'VARCHAR','m':'VARCHAR','n':'VARCHAR',
       'o':'VARCHAR','p':'VARCHAR','q':'VARCHAR','r':'VARCHAR','s':'VARCHAR','t':'VARCHAR','u':'VARCHAR'});
   (idem voor stg_proco met 35 kolommen + NULL, NULL voor de optionele kolommen)
*/


-- -------------------------------------------------------------------------
-- 2. Hulpfuncties
-- -------------------------------------------------------------------------
-- 2a. Opschonen: spaties (ook harde spatie) aan begin en eind weg; NULL wordt ''.
CREATE OR REPLACE MACRO dl_t(x) AS
    coalesce(regexp_replace(x, '^[\s\x{00A0}]+|[\s\x{00A0}]+$', '', 'g'), '');

-- 2b. Vergelijkingssleutel voor polis- en relatienummers.
--     exact: hoofdletters;  slim: ook spaties . - / _ , weg en voorloopnullen weg ('000' wordt '0').
CREATE OR REPLACE MACRO dl_slim_basis(x) AS
    regexp_replace(upper(dl_t(x)), '[\s\x{00A0}.\-/_,]', '', 'g');
CREATE OR REPLACE MACRO dl_sleutel(x, slim) AS CASE
    WHEN dl_t(x) = '' THEN ''
    WHEN NOT slim THEN upper(dl_t(x))
    WHEN regexp_matches(dl_slim_basis(x), '^0+$') THEN '0'
    ELSE ltrim(dl_slim_basis(x), '0')
END;

-- 2c. Plaatsvervanger in "Polisnr. oude mij." (geen echt polisnummer).
--     Hoofdletters, alles behalve A-Z en 0-9 weg; dan leeg, alleen nullen, of een woord uit de lijst.
CREATE OR REPLACE MACRO dl_alfanum(x) AS
    regexp_replace(upper(coalesce(x, '')), '[^A-Z0-9]', '', 'g');
CREATE OR REPLACE MACRO dl_is_plaatsvervanger(x) AS (
       dl_alfanum(x) = ''
    OR regexp_matches(dl_alfanum(x), '^0+$')
    OR dl_alfanum(x) IN ('ONBEKEND', 'ONB', 'NVT', 'NB', 'NA', 'GEEN', 'NIETBEKEND', 'NIETVANTOEPASSING',
                         'LEEG', 'NIHIL', 'NONE', 'NULL', 'NIEUW', 'X', 'XX', 'XXX')
);

-- 2d. Wijzigingsreden → geroyeerd?
--     Begint de reden met een getal van hoogstens 3 cijfers (voorloopnullen tellen niet): geroyeerd als 40 t/m 49.
--     Anders tekst: 'herstel'/'ongedaan'/'terugdraai' = actief; 'royement'/'royering'/'geroyeerd'/'royeren' = geroyeerd.
CREATE OR REPLACE MACRO dl_reden_sleutel(x) AS
    lower(regexp_replace(dl_t(x), '[\s\x{00A0}]+', ' ', 'g'));
CREATE OR REPLACE MACRO dl_reden_cijfers(x) AS
    regexp_extract(dl_t(x), '^([0-9]+)', 1);
CREATE OR REPLACE MACRO dl_reden_standaard(x) AS CASE
    WHEN dl_reden_cijfers(x) <> '' AND length(ltrim(dl_reden_cijfers(x), '0')) <= 3
        THEN CAST(coalesce(nullif(ltrim(dl_reden_cijfers(x), '0'), ''), '0') AS INTEGER) BETWEEN 40 AND 49
    WHEN regexp_matches(lower(dl_t(x)), 'herstel|ongedaan|terugdraai') THEN FALSE
    ELSE regexp_matches(lower(dl_t(x)), 'royement|royering|geroyeerd|royeren')
END;

-- 2e. Datum lezen zoals het dashboard (anders NULL; de tekst blijft dan apart bewaard).
CREATE OR REPLACE MACRO dl_ymd(y, m, d) AS
    CASE WHEN y BETWEEN 1900 AND 2200 THEN try_cast(printf('%04d-%02d-%02d', y, m, d) AS DATE) END;
CREATE OR REPLACE MACRO dl_datum(x) AS coalesce(
    -- 1) d-m-jjjj of d-m-jj (scheiding - / . of spatie), eventueel gevolgd door een tijd;
    --    jaar < 100 (ook '0049'): < 50 wordt 20jj, anders 19jj
    CASE WHEN regexp_matches(dl_t(x), '^(\d{1,2})[-/. ](\d{1,2})[-/. ](\d{4}|\d{2})(?:\D.*)?$') THEN dl_ymd(
        CASE WHEN CAST(regexp_extract(dl_t(x), '^(\d{1,2})[-/. ](\d{1,2})[-/. ](\d{4}|\d{2})(?:\D.*)?$', 3) AS INTEGER) < 100
             THEN CAST(regexp_extract(dl_t(x), '^(\d{1,2})[-/. ](\d{1,2})[-/. ](\d{4}|\d{2})(?:\D.*)?$', 3) AS INTEGER) + CASE WHEN CAST(regexp_extract(dl_t(x), '^(\d{1,2})[-/. ](\d{1,2})[-/. ](\d{4}|\d{2})(?:\D.*)?$', 3) AS INTEGER) < 50 THEN 2000 ELSE 1900 END
             ELSE CAST(regexp_extract(dl_t(x), '^(\d{1,2})[-/. ](\d{1,2})[-/. ](\d{4}|\d{2})(?:\D.*)?$', 3) AS INTEGER) END,
        CAST(regexp_extract(dl_t(x), '^(\d{1,2})[-/. ](\d{1,2})[-/. ]', 2) AS INTEGER),
        CAST(regexp_extract(dl_t(x), '^(\d{1,2})[-/. ]', 1) AS INTEGER)) END,
    -- 2) jjjj-m-d (scheiding - / of .)
    CASE WHEN regexp_matches(dl_t(x), '^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})(?:\D.*)?$') THEN dl_ymd(
        CAST(regexp_extract(dl_t(x), '^(\d{4})', 1) AS INTEGER),
        CAST(regexp_extract(dl_t(x), '^(\d{4})[-/.](\d{1,2})', 2) AS INTEGER),
        CAST(regexp_extract(dl_t(x), '^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})', 3) AS INTEGER)) END,
    -- 3) ddmmjjjj (8 cijfers, niet beginnend met 19 of 20)
    CASE WHEN regexp_matches(dl_t(x), '^\d{8}$') AND NOT regexp_matches(dl_t(x), '^(19|20)') THEN dl_ymd(
        CAST(substr(dl_t(x), 5, 4) AS INTEGER), CAST(substr(dl_t(x), 3, 2) AS INTEGER), CAST(substr(dl_t(x), 1, 2) AS INTEGER)) END,
    -- 4) los getal: jjjjmmdd, anders een Excel-serienummer (dagen sinds 30-12-1899)
    CASE WHEN regexp_matches(dl_t(x), '^\d+(\.\d+)?$')
              AND try_cast(dl_t(x) AS DOUBLE) = floor(try_cast(dl_t(x) AS DOUBLE))
              AND try_cast(dl_t(x) AS DOUBLE) BETWEEN 19000101 AND 22001231 THEN dl_ymd(
        CAST(CAST(try_cast(dl_t(x) AS DOUBLE) AS BIGINT) // 10000 AS INTEGER),
        CAST(CAST(try_cast(dl_t(x) AS DOUBLE) AS BIGINT) // 100 % 100 AS INTEGER),
        CAST(CAST(try_cast(dl_t(x) AS DOUBLE) AS BIGINT) % 100 AS INTEGER)) END,
    CASE WHEN regexp_matches(dl_t(x), '^\d+(\.\d+)?$') AND try_cast(dl_t(x) AS DOUBLE) > 0 AND try_cast(dl_t(x) AS DOUBLE) < 2958466
         THEN DATE '1899-12-30' + CAST(floor(CAST(dl_t(x) AS DOUBLE)) AS INTEGER) END
);


-- -------------------------------------------------------------------------
-- 3. VOCOL (volmacht)
-- -------------------------------------------------------------------------
-- 3a. Opgeschoonde, niet-lege regels.
CREATE OR REPLACE VIEW dl_vol_regels AS
SELECT bronregel,
       dl_t(kantoorcode)      AS kantoor,
       dl_t(agent)            AS agent,
       dl_t(agent_oms)        AS agent_oms,
       dl_t(relatienummer)    AS relatienr,
       dl_t(naam)             AS naam,
       dl_t(polisnummer)      AS polisnr,
       dl_t(maatschappij)     AS maatschappij,
       dl_t(branche)          AS branche,
       dl_t(wijzigingsreden)  AS reden,
       dl_t(ingangsdatum)     AS ingang_tekst,
       dl_datum(ingangsdatum) AS ingang,
       dl_t(medewerker)       AS medewerker,
       dl_t(polisnr_oude_mij) AS oud
FROM stg_vocol
WHERE dl_t(concat_ws('', kantoorcode, agent, agent_oms, relatienummer, naam, polisnummer, maatschappij, branche_code,
                     branche, wijzigingsreden, ingangsdatum, wijzigingsdatum, premievervaldatum, hoofdvervaldatum,
                     incassobedrag, opmaakdatum, medewerker, wacht_jn, medewerker_2, dekking, polisnr_oude_mij)) <> '';

-- 3b. Kantoor per relatie, uit ALLE VOCOL-regels (ook zonder oud polisnummer):
--     de eerste niet-lege kantoorcode in bestandsvolgorde.
CREATE OR REPLACE VIEW dl_rel_kantoor AS
SELECT dl_sleutel(r.relatienr, p.slim) AS rel_sleutel,
       arg_min(r.kantoor, r.bronregel)  AS kantoor
FROM dl_vol_regels r CROSS JOIN dl_param p
WHERE r.kantoor <> '' AND dl_sleutel(r.relatienr, p.slim) <> ''
GROUP BY 1;

-- 3c. Omschrijving per agentcode: de eerste niet-lege omschrijving in bestandsvolgorde.
CREATE OR REPLACE VIEW dl_agent_oms AS
SELECT agent, arg_min(agent_oms, bronregel) AS agent_oms
FROM dl_vol_regels
WHERE agent <> '' AND agent_oms <> ''
GROUP BY agent;

-- 3d. Records: alleen regels met een echt oud polisnummer; opeenvolgende regels met hetzelfde
--     polisnummer + relatienummer + oud polisnummer (dekkingsregels) worden één record (n_regels = aantal).
CREATE OR REPLACE VIEW dl_vol_records AS
WITH bruikbaar AS (
    SELECT * FROM dl_vol_regels WHERE oud <> '' AND NOT dl_is_plaatsvervanger(oud)
), gemarkeerd AS (
    SELECT *, CASE WHEN polisnr = lag(polisnr) OVER w AND relatienr = lag(relatienr) OVER w AND oud = lag(oud) OVER w
                   THEN 0 ELSE 1 END AS nieuw
    FROM bruikbaar WINDOW w AS (ORDER BY bronregel)
), genummerd AS (
    SELECT *, sum(nieuw) OVER (ORDER BY bronregel ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS record_nr
    FROM gemarkeerd
), met_telling AS (
    SELECT *, row_number() OVER (PARTITION BY record_nr ORDER BY bronregel) AS rn,
              count(*)     OVER (PARTITION BY record_nr)                   AS n_regels
    FROM genummerd
)
SELECT r.bronregel, r.kantoor, r.agent, r.relatienr, r.naam, r.polisnr, r.maatschappij, r.branche, r.reden,
       r.ingang_tekst, r.ingang, r.medewerker, r.oud, r.n_regels,
       dl_sleutel(r.oud, p.slim)       AS oud_sleutel,
       dl_sleutel(r.polisnr, p.slim)   AS pol_sleutel,
       dl_sleutel(r.relatienr, p.slim) AS rel_sleutel,
       (p.royed_overslaan AND r.reden <> '' AND coalesce(o.geroyeerd, dl_reden_standaard(r.reden))) AS geroyeerd
FROM met_telling r
CROSS JOIN dl_param p
LEFT JOIN dl_reden_override o ON o.reden_sleutel = dl_reden_sleutel(r.reden)
WHERE r.rn = 1;

-- 3e. Zoekindex: per oud polisnummer de unieke (niet-geroyeerde) volmachtpolissen.
--     Per polis telt het eerste record in bestandsvolgorde; records zonder polisnummer tellen elk apart.
CREATE OR REPLACE VIEW dl_vol_index AS
SELECT * EXCLUDE (rn) FROM (
    SELECT v.*, row_number() OVER (
               PARTITION BY v.oud_sleutel, CASE WHEN v.pol_sleutel = '' THEN '#' || v.bronregel ELSE v.pol_sleutel END
               ORDER BY v.bronregel) AS rn
    FROM dl_vol_records v
    WHERE NOT v.geroyeerd AND v.oud_sleutel <> ''
) WHERE rn = 1;


-- -------------------------------------------------------------------------
-- 4. PROCO (provinciaal)
-- -------------------------------------------------------------------------
-- 4a. Opgeschoonde, niet-lege regels.
CREATE OR REPLACE VIEW dl_prov_regels AS
SELECT bronregel,
       dl_t(ingangsdatum)         AS ingang_tekst,
       dl_datum(ingangsdatum)     AS ingang,
       dl_t(relatienummer)        AS relatienr,
       dl_t(polisnummer)          AS polisnr,
       dl_t(voorletters)          AS voorletters,
       dl_t(voorvoegsels)         AS voorvoegsels,
       dl_t(achternaam)           AS achternaam,
       dl_t(postcode)             AS postcode,
       dl_t(woonplaats)           AS woonplaats,
       dl_t(agent)                AS agent,
       dl_t(branche)              AS branche,
       dl_t(maatschappij)         AS maatschappij,
       dl_t(hoofdvervaldatum)     AS hoofdverval_tekst,
       dl_datum(hoofdvervaldatum) AS hoofdverval,
       dl_t(kenteken)             AS kenteken,
       dl_t(wijzigingsreden)      AS reden,
       dl_t(kantoorcode)          AS kantoor
FROM stg_proco
WHERE dl_t(concat_ws('', ingangsdatum, relatienummer_b, relatienummer, polisnummer, voorletters, voorvoegsels, achternaam,
                     straat, huisnummer, huisnummer_toevoeging, postcode, woonplaats, geboortedatum, agent, branche,
                     maatschappij, hoofdvervaldatum, termijn, verzekerd_bedrag, gewicht, kenteken, meldcode, kilometrage,
                     cataloguswaarde, dagwaarde, bruto_premie, netto_premie, assurantiebelasting, incassobedrag,
                     bm_terugvaltrede, gezinssamenstelling, dekking_1, polis_dekking_1, soort_relatie, polisnr_oude_mij,
                     wijzigingsreden, kantoorcode)) <> '';

-- 4b. Records: regels met een polisnummer; opeenvolgende regels met hetzelfde polisnummer + relatienummer worden één record.
CREATE OR REPLACE VIEW dl_prov_records AS
WITH bruikbaar AS (
    SELECT * FROM dl_prov_regels WHERE polisnr <> ''
), gemarkeerd AS (
    SELECT *, CASE WHEN polisnr = lag(polisnr) OVER w AND relatienr = lag(relatienr) OVER w THEN 0 ELSE 1 END AS nieuw
    FROM bruikbaar WINDOW w AS (ORDER BY bronregel)
), genummerd AS (
    SELECT *, sum(nieuw) OVER (ORDER BY bronregel ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS record_nr
    FROM gemarkeerd
), met_telling AS (
    SELECT *, row_number() OVER (PARTITION BY record_nr ORDER BY bronregel) AS rn,
              count(*)     OVER (PARTITION BY record_nr)                   AS n_regels
    FROM genummerd
)
SELECT r.* EXCLUDE (nieuw, record_nr, rn),
       dl_sleutel(r.polisnr, p.slim)   AS pol_sleutel,
       dl_sleutel(r.relatienr, p.slim) AS rel_sleutel,
       (p.royed_overslaan AND r.reden <> '' AND coalesce(o.geroyeerd, dl_reden_standaard(r.reden))) AS geroyeerd
FROM met_telling r
CROSS JOIN dl_param p
LEFT JOIN dl_reden_override o ON o.reden_sleutel = dl_reden_sleutel(r.reden)
WHERE r.rn = 1;

-- 4c. Eén rij per PROV-polis (sleutel): het eerste niet-geroyeerde record; regels = som van de regels
--     van alle niet-geroyeerde records met die sleutel.
CREATE OR REPLACE VIEW dl_prov_polissen AS
SELECT * EXCLUDE (rn) FROM (
    SELECT r.*, row_number() OVER (PARTITION BY r.pol_sleutel ORDER BY r.bronregel) AS rn,
                sum(r.n_regels) OVER (PARTITION BY r.pol_sleutel)                 AS regels
    FROM dl_prov_records r
    WHERE r.pol_sleutel <> '' AND NOT r.geroyeerd
) WHERE rn = 1;


-- -------------------------------------------------------------------------
-- 5. Koppelen en uitkomst
-- -------------------------------------------------------------------------
-- 5a. Alle treffers: PROV-polisnummer = oud polisnummer van een volmachtpolis (op sleutel).
CREATE OR REPLACE VIEW dl_treffers AS
SELECT p.pol_sleutel                                             AS prov_sleutel,
       v.bronregel                                               AS vol_regel,
       v.polisnr                                                 AS vol_polisnr,
       v.relatienr                                               AS vol_relatienr,
       (p.rel_sleutel <> '' AND v.rel_sleutel = p.rel_sleutel)   AS zelfde_relatie,
       row_number() OVER (PARTITION BY p.pol_sleutel, v.relatienr ORDER BY v.bronregel) AS rel_volgnr
FROM dl_prov_polissen p
JOIN dl_vol_index v ON v.oud_sleutel = p.pol_sleutel;

-- 5b. Per PROV-polis: aantal treffers, eerste treffer met zelfde relatie, eerste treffer, lijsten.
CREATE OR REPLACE VIEW dl_treffers_per_polis AS
SELECT prov_sleutel,
       count(*)                                                        AS treffers,
       min(vol_regel) FILTER (WHERE zelfde_relatie)                    AS regel_zelfde_relatie,
       min(vol_regel)                                                  AS regel_eerste,
       string_agg(vol_polisnr, ', ' ORDER BY vol_regel)                AS alle_vol_polisnrs,
       string_agg(vol_relatienr, ', ' ORDER BY vol_regel) FILTER (WHERE rel_volgnr = 1) AS alle_vol_relatienrs
FROM dl_treffers
GROUP BY prov_sleutel;

-- 5c. De uitkomst: één rij per (niet-geroyeerde) PROV-polis.
CREATE OR REPLACE VIEW dl_resultaat AS
WITH basis AS (
    SELECT p.*,
           coalesce(t.treffers, 0)                                AS treffers,
           t.alle_vol_polisnrs, t.alle_vol_relatienrs,
           coalesce(t.regel_zelfde_relatie, t.regel_eerste)       AS getoonde_vol_regel,
           CASE WHEN t.treffers IS NULL                THEN 'nb'
                WHEN t.regel_zelfde_relatie IS NOT NULL THEN 'goed'
                ELSE 'checken' END                                AS status
    FROM dl_prov_polissen p
    LEFT JOIN dl_treffers_per_polis t ON t.prov_sleutel = p.pol_sleutel
), met_vol AS (
    SELECT b.*, v.bronregel AS vol_regel, v.relatienr AS vol_relatienr, v.polisnr AS vol_polisnr,
           v.ingang AS vol_ingang, v.ingang_tekst AS vol_ingang_tekst, v.maatschappij AS vol_maatschappij,
           v.branche AS vol_branche, v.reden AS vol_reden, v.kantoor AS vol_kantoor, v.agent AS vol_agent,
           v.medewerker AS vol_medewerker, v.naam AS vol_naam
    FROM basis b
    LEFT JOIN dl_vol_index v ON v.bronregel = b.getoonde_vol_regel
), met_groep AS (
    SELECT m.*,
           coalesce(nullif(m.kantoor, ''), rk.kantoor, nullif(m.vol_kantoor, ''), '') AS kantoor_afgeleid,
           coalesce(nullif(m.agent, ''), nullif(m.vol_agent, ''), '')                AS agent_afgeleid,
           concat_ws(' ', nullif(m.voorletters, ''), nullif(m.voorvoegsels, ''), nullif(m.achternaam, '')) AS naam_prov
    FROM met_vol m
    LEFT JOIN dl_rel_kantoor rk ON m.rel_sleutel <> '' AND rk.rel_sleutel = m.rel_sleutel
)
SELECT
    CASE WHEN prm.splits_per = 'agent' THEN
             CASE WHEN g.agent_afgeleid = '' THEN 'Onbekend'
                  WHEN ao.agent_oms IS NOT NULL AND ao.agent_oms <> g.agent_afgeleid THEN g.agent_afgeleid || ' – ' || ao.agent_oms
                  ELSE g.agent_afgeleid END
         ELSE
             CASE WHEN g.kantoor_afgeleid = '' THEN 'Onbekend'
                  WHEN regexp_matches(g.kantoor_afgeleid, '^\d+$') THEN 'Kantoor ' || g.kantoor_afgeleid
                  ELSE g.kantoor_afgeleid END
    END                                                         AS groep,
    CASE WHEN g.status = 'nb' THEN 'Nee' ELSE 'Ja' END          AS dubbel_lopend,
    CASE g.status WHEN 'goed' THEN 'Goed' WHEN 'checken' THEN 'Checken' ELSE '#N/B' END AS controle,
    g.relatienr                                                 AS relatienr_prov,
    g.polisnr                                                   AS polisnr_prov,
    g.ingang                                                    AS ingangsdatum_prov,
    g.ingang_tekst                                              AS ingangsdatum_prov_tekst,
    coalesce(nullif(g.naam_prov, ''), g.vol_naam, '')           AS naam,
    g.branche                                                   AS branche_prov,
    g.maatschappij                                              AS maatschappij_prov,
    g.reden                                                     AS wijzigingsreden_prov,
    g.vol_relatienr                                             AS relatienr_vol,
    g.vol_polisnr                                               AS polisnr_vol,
    g.vol_ingang                                                AS ingangsdatum_vol,
    g.vol_ingang_tekst                                          AS ingangsdatum_vol_tekst,
    g.vol_maatschappij                                          AS maatschappij_vol,
    g.vol_branche                                               AS branche_vol,
    g.vol_reden                                                 AS wijzigingsreden_vol,
    g.treffers,
    g.postcode, g.woonplaats, g.kenteken,
    g.agent                                                     AS agent_prov,
    g.hoofdverval                                               AS hoofdvervaldatum_prov,
    g.hoofdverval_tekst                                         AS hoofdvervaldatum_prov_tekst,
    g.vol_kantoor                                               AS kantoorcode_vol,
    g.vol_medewerker                                            AS medewerker_vol,
    g.alle_vol_polisnrs,
    g.alle_vol_relatienrs,
    g.regels                                                    AS regels_prov,
    g.bronregel                                                 AS rij_prov,
    g.vol_regel                                                 AS rij_vol,
    g.status,
    g.kantoor_afgeleid                                          AS kantoor,
    g.agent_afgeleid                                            AS agent
FROM met_groep g
CROSS JOIN dl_param prm
LEFT JOIN dl_agent_oms ao ON ao.agent = g.agent_afgeleid;


-- -------------------------------------------------------------------------
-- 6. Filters, KPI's en tellers
-- -------------------------------------------------------------------------
-- 6a. Datumfilters (grenzen inclusief; zonder datum valt een polis buiten een ingesteld filter).
CREATE OR REPLACE VIEW dl_resultaat_gefilterd AS
SELECT r.*
FROM dl_resultaat r CROSS JOIN dl_param p
WHERE ((p.prov_van IS NULL AND p.prov_tm IS NULL)
       OR (r.ingangsdatum_prov IS NOT NULL
           AND (p.prov_van IS NULL OR r.ingangsdatum_prov >= p.prov_van)
           AND (p.prov_tm  IS NULL OR r.ingangsdatum_prov <= p.prov_tm)))
  AND ((p.vol_van IS NULL AND p.vol_tm IS NULL)
       OR (r.rij_vol IS NOT NULL AND r.ingangsdatum_vol IS NOT NULL
           AND (p.vol_van IS NULL OR r.ingangsdatum_vol >= p.vol_van)
           AND (p.vol_tm  IS NULL OR r.ingangsdatum_vol <= p.vol_tm)));

-- 6b. KPI's per kantoor (of agent) en totaal — de tegels en het tabblad "Samenvatting".
CREATE OR REPLACE VIEW dl_kpi AS
SELECT CASE WHEN grouping(groep) = 1 THEN 'Totaal' ELSE groep END AS groep,
       count(*)                                     AS prov_polissen,
       count(*) FILTER (WHERE status <> 'nb')       AS dubbel_lopend,
       count(*) FILTER (WHERE status = 'goed')      AS goed,
       count(*) FILTER (WHERE status = 'checken')   AS checken,
       count(*) FILTER (WHERE status = 'nb')        AS niet_gevonden,
       round(100.0 * count(*) FILTER (WHERE status <> 'nb') / nullif(count(*), 0), 1) AS pct_dubbel
FROM dl_resultaat_gefilterd
GROUP BY ROLLUP (groep);

-- 6c. Tellers (de informatieregels onder de tegels en bij "Geroyeerde polissen overslaan").
CREATE OR REPLACE VIEW dl_tellers AS
SELECT
    (SELECT count(*) FROM dl_vol_regels)                                                     AS vol_regels,
    (SELECT count(*) FROM dl_vol_regels WHERE oud <> '' AND NOT dl_is_plaatsvervanger(oud))  AS vol_regels_met_oud_polisnr,
    (SELECT count(*) FROM dl_vol_regels WHERE oud <> '' AND dl_is_plaatsvervanger(oud))      AS vol_regels_plaatsvervanger,
    (SELECT count(*) FROM dl_vol_records)                                                    AS vol_records_met_oud_polisnr,
    (SELECT count(*) FROM dl_vol_records WHERE geroyeerd)                                    AS vol_records_geroyeerd,
    (SELECT count(*) FROM dl_prov_regels)                                                    AS prov_regels,
    CAST((SELECT count(*) FROM dl_prov_regels WHERE polisnr = '')
      + (SELECT coalesce(sum(n_regels), 0) FROM dl_prov_records WHERE pol_sleutel = '') AS BIGINT) AS prov_regels_zonder_polisnr,
    (SELECT count(DISTINCT pol_sleutel) FROM dl_prov_records WHERE pol_sleutel <> '' AND geroyeerd) AS prov_polissen_geroyeerd,
    (SELECT count(*) FROM dl_resultaat)                                                      AS prov_polissen;

/* Gebruik:
   SELECT * FROM dl_resultaat_gefilterd WHERE status <> 'nb' ORDER BY rij_prov;   -- dubbel lopend
   SELECT * FROM dl_kpi ORDER BY groep = 'Totaal', groep;
   SELECT * FROM dl_tellers;
*/
