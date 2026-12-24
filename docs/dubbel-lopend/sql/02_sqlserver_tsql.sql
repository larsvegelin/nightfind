/* =========================================================================
   DUBBEL LOPEND – PROV × VOLMACHT
   SQL Server-versie (T-SQL, SQL Server 2017 of nieuwer)
   -------------------------------------------------------------------------
   Zelfde logica als 01_referentie_duckdb.sql (die is per polis getest tegen
   het dashboard). Deze versie is regel voor regel daarvan afgeleid; de
   hulpfuncties zijn los getest op duizenden waarden (zie README.md, H12),
   maar het script als geheel is niet op een SQL Server uitgevoerd.
   Test het daarom eerst met de testgevallen uit README.md (hoofdstuk 11).

   Opbouw: 0 instellingen · 1 brontabellen · 2 hulpfuncties ·
           3 VOCOL · 4 PROCO · 5 koppelen + uitkomst · 6 filters/KPI's/tellers
   Tussenresultaten staan in #tijdelijke tabellen, zodat je elke stap kunt bekijken.
   ========================================================================= */
SET NOCOUNT ON;
GO

-- -------------------------------------------------------------------------
-- 1. Brontabellen (één keer aanmaken). Eén rij per regel uit het .exp-bestand.
--    bronregel = regelnummer in het bestand (kopregel = 1, eerste data = 2).
-- -------------------------------------------------------------------------
IF OBJECT_ID('dbo.stg_vocol') IS NULL
CREATE TABLE dbo.stg_vocol (
    bronregel         INT IDENTITY(2, 1) NOT NULL PRIMARY KEY,  -- volgt de bestandsvolgorde bij BULK INSERT
    kantoorcode       NVARCHAR(400), agent        NVARCHAR(400), agent_oms        NVARCHAR(400),  -- A B C
    relatienummer     NVARCHAR(400), naam         NVARCHAR(400), polisnummer      NVARCHAR(400),  -- D E F
    maatschappij      NVARCHAR(400), branche_code NVARCHAR(400), branche          NVARCHAR(400),  -- G H I
    wijzigingsreden   NVARCHAR(400), ingangsdatum NVARCHAR(400), wijzigingsdatum  NVARCHAR(400),  -- J K L
    premievervaldatum NVARCHAR(400), hoofdvervaldatum NVARCHAR(400), incassobedrag NVARCHAR(400), -- M N O
    opmaakdatum       NVARCHAR(400), medewerker   NVARCHAR(400), wacht_jn         NVARCHAR(400),  -- P Q R
    medewerker_2      NVARCHAR(400), dekking      NVARCHAR(400), polisnr_oude_mij NVARCHAR(400)   -- S T U
);
IF OBJECT_ID('dbo.stg_proco') IS NULL
CREATE TABLE dbo.stg_proco (
    bronregel             INT IDENTITY(2, 1) NOT NULL PRIMARY KEY,
    ingangsdatum          NVARCHAR(400), relatienummer_b NVARCHAR(400), relatienummer NVARCHAR(400),   -- A B C
    polisnummer           NVARCHAR(400), voorletters     NVARCHAR(400), voorvoegsels  NVARCHAR(400),   -- D E F
    achternaam            NVARCHAR(400), straat          NVARCHAR(400), huisnummer    NVARCHAR(400),   -- G H I
    huisnummer_toevoeging NVARCHAR(400), postcode        NVARCHAR(400), woonplaats    NVARCHAR(400),   -- J K L
    geboortedatum         NVARCHAR(400), agent           NVARCHAR(400), branche       NVARCHAR(400),   -- M N O
    maatschappij          NVARCHAR(400), hoofdvervaldatum NVARCHAR(400), termijn      NVARCHAR(400),   -- P Q R
    verzekerd_bedrag      NVARCHAR(400), gewicht         NVARCHAR(400), kenteken      NVARCHAR(400),   -- S T U
    meldcode              NVARCHAR(400), kilometrage     NVARCHAR(400), cataloguswaarde NVARCHAR(400), -- V W X
    dagwaarde             NVARCHAR(400), bruto_premie    NVARCHAR(400), netto_premie  NVARCHAR(400),   -- Y Z AA
    assurantiebelasting   NVARCHAR(400), incassobedrag   NVARCHAR(400), bm_terugvaltrede NVARCHAR(400),-- AB AC AD
    gezinssamenstelling   NVARCHAR(400), dekking_1       NVARCHAR(400), polis_dekking_1 NVARCHAR(400), -- AE AF AG
    soort_relatie         NVARCHAR(400), polisnr_oude_mij NVARCHAR(400),                                -- AH AI
    wijzigingsreden       NVARCHAR(400) NULL,  -- OPTIONEEL (niet in standaard PROCO)
    kantoorcode           NVARCHAR(400) NULL   -- OPTIONEEL (niet in standaard PROCO)
);
IF OBJECT_ID('dbo.dl_reden_override') IS NULL
CREATE TABLE dbo.dl_reden_override (   -- handmatige correcties op wijzigingsredenen (leeg = standaardregel)
    reden_sleutel NVARCHAR(400) COLLATE Latin1_General_BIN2 NOT NULL PRIMARY KEY,  -- = dbo.dl_reden_sleutel(reden)
    geroyeerd     BIT NOT NULL
);
GO
/* Inlezen (voorbeeld): .exp is tab-gescheiden tekst zonder tekstscheidingsteken.
   Laad via een view zonder de IDENTITY-kolom, zodat bronregel de bestandsvolgorde volgt.

   CREATE OR ALTER VIEW dbo.stg_vocol_laad AS SELECT kantoorcode, agent, agent_oms, relatienummer, naam, polisnummer,
       maatschappij, branche_code, branche, wijzigingsreden, ingangsdatum, wijzigingsdatum, premievervaldatum,
       hoofdvervaldatum, incassobedrag, opmaakdatum, medewerker, wacht_jn, medewerker_2, dekking, polisnr_oude_mij
       FROM dbo.stg_vocol;
   TRUNCATE TABLE dbo.stg_vocol;
   BULK INSERT dbo.stg_vocol_laad FROM 'C:\import\VOCOL.exp'
       WITH (FIRSTROW = 2, FIELDTERMINATOR = '\t', ROWTERMINATOR = '0x0a',
             CODEPAGE = '65001',        -- UTF-8; Windows-1252: CODEPAGE = '1252'; UTF-16: DATAFILETYPE = 'widechar'
             TABLOCK);
   (idem voor stg_proco; laat wijzigingsreden/kantoorcode weg uit de laad-view als ze niet in het bestand staan)
   Let op: zitten er lege regels in het bestand, dan klopt bronregel niet meer met het regelnummer;
   de volgorde blijft wel goed, en alleen de volgorde doet ertoe. */


-- -------------------------------------------------------------------------
-- 2. Hulpfuncties
-- -------------------------------------------------------------------------
-- 2a. Opschonen: harde spatie/tab/regeleinde → spatie, spaties aan begin en eind weg; NULL wordt ''.
CREATE OR ALTER FUNCTION dbo.dl_t (@x NVARCHAR(4000)) RETURNS NVARCHAR(4000) AS
BEGIN
    RETURN COALESCE(LTRIM(RTRIM(REPLACE(REPLACE(REPLACE(REPLACE(@x COLLATE Latin1_General_BIN2,
               NCHAR(160), N' '), NCHAR(9), N' '), NCHAR(13), N' '), NCHAR(10), N' '))), N'');
END;
GO
-- 2b. Vergelijkingssleutel. exact (@slim = 0): hoofdletters.
--     slim (@slim = 1): ook spatie . - / _ , weg en voorloopnullen weg ('000' → '0').
CREATE OR ALTER FUNCTION dbo.dl_sleutel (@x NVARCHAR(4000), @slim BIT) RETURNS NVARCHAR(4000) AS
BEGIN
    DECLARE @s NVARCHAR(4000) = UPPER(dbo.dl_t(@x));
    IF @slim = 0 OR @s = N'' RETURN @s;
    SET @s = REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(@s COLLATE Latin1_General_BIN2,
                 N' ', N''), N'.', N''), N'-', N''), N'/', N''), N'_', N''), N',', N'');
    IF @s = N'' RETURN N'';
    IF @s COLLATE Latin1_General_BIN2 NOT LIKE N'%[^0]%' RETURN N'0';                -- alleen nullen
    RETURN SUBSTRING(@s, PATINDEX(N'%[^0]%', @s COLLATE Latin1_General_BIN2), 4000);  -- voorloopnullen weg
END;
GO
-- 2c. Alleen A-Z en 0-9 overhouden (na hoofdletters), voor de plaatsvervanger-test.
CREATE OR ALTER FUNCTION dbo.dl_alfanum (@x NVARCHAR(4000)) RETURNS NVARCHAR(4000) AS
BEGIN
    DECLARE @u NVARCHAR(4000) = UPPER(COALESCE(@x, N'')) COLLATE Latin1_General_BIN2, @r NVARCHAR(4000) = N'',
            @i INT = 1, @n INT, @c NCHAR(1);
    SET @n = DATALENGTH(@u) / 2;
    WHILE @i <= @n
    BEGIN
        SET @c = SUBSTRING(@u, @i, 1);
        IF @c COLLATE Latin1_General_BIN2 LIKE N'[A-Z0-9]' SET @r = @r + @c;
        SET @i = @i + 1;
    END;
    RETURN @r;
END;
GO
-- 2d. Plaatsvervanger in "Polisnr. oude mij." (1 = geen echt polisnummer).
CREATE OR ALTER FUNCTION dbo.dl_is_plaatsvervanger (@x NVARCHAR(4000)) RETURNS BIT AS
BEGIN
    DECLARE @a NVARCHAR(4000) = dbo.dl_alfanum(@x);
    RETURN CASE WHEN @a COLLATE Latin1_General_BIN2 NOT LIKE N'%[^0]%'   -- leeg of alleen nullen
                  OR @a IN (N'ONBEKEND', N'ONB', N'NVT', N'NB', N'NA', N'GEEN', N'NIETBEKEND', N'NIETVANTOEPASSING',
                            N'LEEG', N'NIHIL', N'NONE', N'NULL', N'NIEUW', N'X', N'XX', N'XXX')
                THEN 1 ELSE 0 END;
END;
GO
-- 2e. Sleutel van een wijzigingsreden: kleine letters, spaties samengevoegd.
CREATE OR ALTER FUNCTION dbo.dl_reden_sleutel (@x NVARCHAR(4000)) RETURNS NVARCHAR(4000) AS
BEGIN
    RETURN LOWER(REPLACE(REPLACE(REPLACE(dbo.dl_t(@x) COLLATE Latin1_General_BIN2, N' ', N' ' + NCHAR(1)), NCHAR(1) + N' ', N''), NCHAR(1), N''));
END;
GO
-- 2f. Standaardregel geroyeerd (1) of actief (0).
--     Begint de reden met een getal van hoogstens 3 cijfers (voorloopnullen tellen niet): geroyeerd als 40 t/m 49.
--     Anders tekst: herstel/ongedaan/terugdraai = actief; royement/royering/geroyeerd/royeren = geroyeerd.
CREATE OR ALTER FUNCTION dbo.dl_reden_standaard (@x NVARCHAR(4000)) RETURNS BIT AS
BEGIN
    DECLARE @s NVARCHAR(4000) = dbo.dl_t(@x);
    DECLARE @cijfers NVARCHAR(4000) = LEFT(@s, PATINDEX(N'%[^0-9]%', (@s + N'x') COLLATE Latin1_General_BIN2) - 1);
    IF @cijfers <> N''
    BEGIN
        DECLARE @kern NVARCHAR(4000) = SUBSTRING(@cijfers, PATINDEX(N'%[^0]%', (@cijfers + N'x') COLLATE Latin1_General_BIN2), 4000);
        IF LEN(@kern) <= 3
            RETURN CASE WHEN CAST(COALESCE(NULLIF(@kern, N''), N'0') AS INT) BETWEEN 40 AND 49 THEN 1 ELSE 0 END;
    END;
    DECLARE @l NVARCHAR(4000) = LOWER(@s);
    IF @l LIKE N'%herstel%' OR @l LIKE N'%ongedaan%' OR @l LIKE N'%terugdraai%' RETURN 0;
    IF @l LIKE N'%royement%' OR @l LIKE N'%royering%' OR @l LIKE N'%geroyeerd%' OR @l LIKE N'%royeren%' RETURN 1;
    RETURN 0;
END;
GO
-- 2g. Datum lezen zoals het dashboard. Ongeldig of onbekend formaat → NULL (de tekst blijft apart bewaard).
CREATE OR ALTER FUNCTION dbo.dl_ymd (@y INT, @m INT, @d INT) RETURNS DATE AS
BEGIN
    IF @y NOT BETWEEN 1900 AND 2200 OR @m NOT BETWEEN 1 AND 12 OR @d NOT BETWEEN 1 AND 31 RETURN NULL;
    RETURN TRY_CONVERT(DATE, CONCAT(@y, N'-', RIGHT(N'0' + CAST(@m AS NVARCHAR(2)), 2), N'-', RIGHT(N'0' + CAST(@d AS NVARCHAR(2)), 2)), 23);
END;
GO
CREATE OR ALTER FUNCTION dbo.dl_datum (@x NVARCHAR(4000)) RETURNS DATE AS
BEGIN
    DECLARE @s NVARCHAR(4000) = dbo.dl_t(@x), @d DATE, @v DECIMAL(38, 10);
    IF @s = N'' RETURN NULL;
    -- drie getallen met scheidingstekens ertussen: a s1 b s2 c
    DECLARE @la INT = PATINDEX(N'%[^0-9]%', (@s + N'x') COLLATE Latin1_General_BIN2) - 1;
    DECLARE @s1 INT = UNICODE(SUBSTRING(@s, @la + 1, 1));
    DECLARE @r1 NVARCHAR(4000) = SUBSTRING(@s, @la + 2, 4000);
    DECLARE @lb INT = PATINDEX(N'%[^0-9]%', (@r1 + N'x') COLLATE Latin1_General_BIN2) - 1;
    DECLARE @s2 INT = UNICODE(SUBSTRING(@r1, @lb + 1, 1));
    DECLARE @r2 NVARCHAR(4000) = SUBSTRING(@r1, @lb + 2, 4000);
    DECLARE @lc INT = PATINDEX(N'%[^0-9]%', (@r2 + N'x') COLLATE Latin1_General_BIN2) - 1;
    DECLARE @a INT = TRY_CAST(LEFT(@s, CASE WHEN @la BETWEEN 1 AND 9 THEN @la ELSE 0 END) AS INT),
            @b INT = TRY_CAST(LEFT(@r1, CASE WHEN @lb BETWEEN 1 AND 9 THEN @lb ELSE 0 END) AS INT),
            @c INT = TRY_CAST(LEFT(@r2, CASE WHEN @lc BETWEEN 1 AND 9 THEN @lc ELSE 0 END) AS INT);
    -- 1) d-m-jjjj of d-m-jj (scheiding - / . of spatie), eventueel gevolgd door een tijd;
    --    jaar < 100 (ook '0049'): < 50 wordt 20jj, anders 19jj
    IF @la BETWEEN 1 AND 2 AND @s1 IN (45, 47, 46, 32) AND @lb BETWEEN 1 AND 2 AND @s2 IN (45, 47, 46, 32) AND @lc IN (2, 4)
    BEGIN
        SET @d = dbo.dl_ymd(CASE WHEN @c < 100 THEN @c + CASE WHEN @c < 50 THEN 2000 ELSE 1900 END ELSE @c END, @b, @a);
        IF @d IS NOT NULL RETURN @d;
    END;
    -- 2) jjjj-m-d (scheiding - / of .)
    IF @la = 4 AND @s1 IN (45, 47, 46) AND @lb BETWEEN 1 AND 2 AND @s2 IN (45, 47, 46) AND @lc BETWEEN 1 AND 2
    BEGIN
        SET @d = dbo.dl_ymd(@a, @b, @c);
        IF @d IS NOT NULL RETURN @d;
    END;
    -- 3) ddmmjjjj (8 cijfers, niet beginnend met 19 of 20)
    IF LEN(@s) = 8 AND @s COLLATE Latin1_General_BIN2 NOT LIKE N'%[^0-9]%' AND LEFT(@s, 2) NOT IN (N'19', N'20')
    BEGIN
        SET @d = dbo.dl_ymd(CAST(SUBSTRING(@s, 5, 4) AS INT), CAST(SUBSTRING(@s, 3, 2) AS INT), CAST(LEFT(@s, 2) AS INT));
        IF @d IS NOT NULL RETURN @d;
    END;
    -- 4) los getal (eventueel met één punt): jjjjmmdd, anders Excel-serienummer (dagen sinds 30-12-1899)
    IF @s COLLATE Latin1_General_BIN2 LIKE N'[0-9]%' AND RIGHT(@s, 1) COLLATE Latin1_General_BIN2 LIKE N'[0-9]'
       AND LEN(@s) - LEN(REPLACE(@s, N'.', N'')) <= 1
       AND REPLACE(@s, N'.', N'') COLLATE Latin1_General_BIN2 NOT LIKE N'%[^0-9]%' AND LEN(@s) <= 28
    BEGIN
        SET @v = TRY_CAST(@s AS DECIMAL(38, 10));
        IF @v = FLOOR(@v) AND @v BETWEEN 19000101 AND 22001231
        BEGIN
            SET @d = dbo.dl_ymd(CAST(FLOOR(@v / 10000) AS INT), CAST(FLOOR(@v / 100) AS INT) % 100, CAST(@v AS INT) % 100);
            IF @d IS NOT NULL RETURN @d;
        END;
        IF @v > 0 AND @v < 2958466 RETURN DATEADD(DAY, CAST(FLOOR(@v) AS INT), CAST('1899-12-30' AS DATE));
    END;
    RETURN NULL;
END;
GO


-- =========================================================================
-- Vanaf hier: de berekening. Pas de instellingen aan en voer alles in één keer uit.
-- =========================================================================
-- 0. Instellingen (dezelfde knoppen als in het dashboard)
DECLARE @slim            BIT         = 1;          -- 1 = spaties, punten, streepjes en voorloopnullen negeren
DECLARE @royed_overslaan BIT         = 1;          -- 1 = wijzigingsreden 40 t/m 49 (geroyeerd) telt niet mee
DECLARE @splits_per      VARCHAR(10) = 'kantoor';  -- 'kantoor' of 'agent'
DECLARE @prov_van DATE = NULL, @prov_tm DATE = NULL;  -- filter Ingangsdatum PROV (inclusief)
DECLARE @vol_van  DATE = NULL, @vol_tm  DATE = NULL;  -- filter Ingangsdatum volmacht (inclusief)

DROP TABLE IF EXISTS #vol_regels, #rel_kantoor, #agent_oms, #vol_records, #vol_index,
                     #prov_regels, #prov_records, #prov_polissen, #treffers, #treffers_per_polis, #resultaat;

-- -------------------------------------------------------------------------
-- 3. VOCOL
-- -------------------------------------------------------------------------
-- 3a. Opgeschoonde, niet-lege regels.
SELECT bronregel,
       dbo.dl_t(kantoorcode)      AS kantoor,
       dbo.dl_t(agent)            AS agent,
       dbo.dl_t(agent_oms)        AS agent_oms,
       dbo.dl_t(relatienummer)    AS relatienr,
       dbo.dl_t(naam)             AS naam,
       dbo.dl_t(polisnummer)      AS polisnr,
       dbo.dl_t(maatschappij)     AS maatschappij,
       dbo.dl_t(branche)          AS branche,
       dbo.dl_t(wijzigingsreden)  AS reden,
       dbo.dl_t(ingangsdatum)     AS ingang_tekst,
       dbo.dl_datum(ingangsdatum) AS ingang,
       dbo.dl_t(medewerker)       AS medewerker,
       dbo.dl_t(polisnr_oude_mij) AS oud,
       CASE WHEN dbo.dl_t(polisnr_oude_mij) = N'' THEN 0 ELSE dbo.dl_is_plaatsvervanger(polisnr_oude_mij) END AS is_plaatsvervanger,
       CAST(dbo.dl_sleutel(relatienummer, @slim) AS NVARCHAR(400)) COLLATE Latin1_General_BIN2 AS rel_sleutel
INTO #vol_regels
FROM dbo.stg_vocol
WHERE dbo.dl_t(CONCAT(kantoorcode, agent, agent_oms, relatienummer, naam, polisnummer, maatschappij, branche_code, branche,
                      wijzigingsreden, ingangsdatum, wijzigingsdatum, premievervaldatum, hoofdvervaldatum, incassobedrag,
                      opmaakdatum, medewerker, wacht_jn, medewerker_2, dekking, polisnr_oude_mij)) <> N'';

-- 3b. Kantoor per relatie (uit ALLE regels): eerste niet-lege kantoorcode in bestandsvolgorde.
SELECT rel_sleutel, kantoor
INTO #rel_kantoor
FROM (SELECT rel_sleutel, kantoor, ROW_NUMBER() OVER (PARTITION BY rel_sleutel ORDER BY bronregel) AS rn
      FROM #vol_regels WHERE kantoor <> N'' AND rel_sleutel <> N'') x
WHERE rn = 1;

-- 3c. Omschrijving per agentcode: eerste niet-lege omschrijving in bestandsvolgorde.
SELECT agent, agent_oms
INTO #agent_oms
FROM (SELECT agent COLLATE Latin1_General_BIN2 AS agent, agent_oms,
             ROW_NUMBER() OVER (PARTITION BY agent COLLATE Latin1_General_BIN2 ORDER BY bronregel) AS rn
      FROM #vol_regels WHERE agent <> N'' AND agent_oms <> N'') x
WHERE rn = 1;

-- 3d. Records: regels met een echt oud polisnummer; opeenvolgende regels met hetzelfde polisnummer,
--     relatienummer en oud polisnummer (dekkingsregels) worden één record.
WITH bruikbaar AS (
    SELECT * FROM #vol_regels WHERE oud <> N'' AND is_plaatsvervanger = 0
), gemarkeerd AS (
    SELECT *, CASE WHEN polisnr   COLLATE Latin1_General_BIN2 = LAG(polisnr)   OVER (ORDER BY bronregel)
                    AND relatienr COLLATE Latin1_General_BIN2 = LAG(relatienr) OVER (ORDER BY bronregel)
                    AND oud       COLLATE Latin1_General_BIN2 = LAG(oud)       OVER (ORDER BY bronregel)
                   THEN 0 ELSE 1 END AS nieuw
    FROM bruikbaar
), genummerd AS (
    SELECT *, SUM(nieuw) OVER (ORDER BY bronregel ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS record_nr
    FROM gemarkeerd
), met_telling AS (
    SELECT *, ROW_NUMBER() OVER (PARTITION BY record_nr ORDER BY bronregel) AS rn,
              COUNT(*)     OVER (PARTITION BY record_nr)                   AS n_regels
    FROM genummerd
)
SELECT r.bronregel, r.kantoor, r.agent, r.relatienr, r.naam, r.polisnr, r.maatschappij, r.branche, r.reden,
       r.ingang_tekst, r.ingang, r.medewerker, r.oud, r.n_regels, r.rel_sleutel,
       CAST(dbo.dl_sleutel(r.oud, @slim) AS NVARCHAR(400)) COLLATE Latin1_General_BIN2     AS oud_sleutel,
       CAST(dbo.dl_sleutel(r.polisnr, @slim) AS NVARCHAR(400)) COLLATE Latin1_General_BIN2 AS pol_sleutel,
       CAST(CASE WHEN @royed_overslaan = 1 AND r.reden <> N''
                  AND COALESCE(o.geroyeerd, dbo.dl_reden_standaard(r.reden)) = 1 THEN 1 ELSE 0 END AS BIT) AS geroyeerd
INTO #vol_records
FROM met_telling r
LEFT JOIN dbo.dl_reden_override o ON o.reden_sleutel = dbo.dl_reden_sleutel(r.reden)
WHERE r.rn = 1;

-- 3e. Zoekindex: per oud polisnummer de unieke niet-geroyeerde volmachtpolissen (eerste record per polis);
--     records zonder polisnummer tellen elk apart.
SELECT *
INTO #vol_index
FROM (SELECT v.*, ROW_NUMBER() OVER (
                 PARTITION BY v.oud_sleutel,
                              CASE WHEN v.pol_sleutel = N'' THEN N'#' + CAST(v.bronregel AS NVARCHAR(20)) ELSE v.pol_sleutel END
                 ORDER BY v.bronregel) AS rn_polis
      FROM #vol_records v
      WHERE v.geroyeerd = 0 AND v.oud_sleutel <> N'') x
WHERE rn_polis = 1;
CREATE INDEX ix_vol_index ON #vol_index (oud_sleutel, bronregel);


-- -------------------------------------------------------------------------
-- 4. PROCO
-- -------------------------------------------------------------------------
-- 4a. Opgeschoonde, niet-lege regels.
SELECT bronregel,
       dbo.dl_t(ingangsdatum)         AS ingang_tekst,
       dbo.dl_datum(ingangsdatum)     AS ingang,
       dbo.dl_t(relatienummer)        AS relatienr,
       dbo.dl_t(polisnummer)          AS polisnr,
       dbo.dl_t(voorletters)          AS voorletters,
       dbo.dl_t(voorvoegsels)         AS voorvoegsels,
       dbo.dl_t(achternaam)           AS achternaam,
       dbo.dl_t(postcode)             AS postcode,
       dbo.dl_t(woonplaats)           AS woonplaats,
       dbo.dl_t(agent)                AS agent,
       dbo.dl_t(branche)              AS branche,
       dbo.dl_t(maatschappij)         AS maatschappij,
       dbo.dl_t(hoofdvervaldatum)     AS hoofdverval_tekst,
       dbo.dl_datum(hoofdvervaldatum) AS hoofdverval,
       dbo.dl_t(kenteken)             AS kenteken,
       dbo.dl_t(wijzigingsreden)      AS reden,
       dbo.dl_t(kantoorcode)          AS kantoor
INTO #prov_regels
FROM dbo.stg_proco
WHERE dbo.dl_t(CONCAT(ingangsdatum, relatienummer_b, relatienummer, polisnummer, voorletters, voorvoegsels, achternaam, straat,
                      huisnummer, huisnummer_toevoeging, postcode, woonplaats, geboortedatum, agent, branche, maatschappij,
                      hoofdvervaldatum, termijn, verzekerd_bedrag, gewicht, kenteken, meldcode, kilometrage, cataloguswaarde,
                      dagwaarde, bruto_premie, netto_premie, assurantiebelasting, incassobedrag, bm_terugvaltrede,
                      gezinssamenstelling, dekking_1, polis_dekking_1, soort_relatie, polisnr_oude_mij, wijzigingsreden,
                      kantoorcode)) <> N'';

-- 4b. Records: regels met een polisnummer; opeenvolgende regels met hetzelfde polis- en relatienummer worden één record.
WITH bruikbaar AS (
    SELECT * FROM #prov_regels WHERE polisnr <> N''
), gemarkeerd AS (
    SELECT *, CASE WHEN polisnr   COLLATE Latin1_General_BIN2 = LAG(polisnr)   OVER (ORDER BY bronregel)
                    AND relatienr COLLATE Latin1_General_BIN2 = LAG(relatienr) OVER (ORDER BY bronregel)
                   THEN 0 ELSE 1 END AS nieuw
    FROM bruikbaar
), genummerd AS (
    SELECT *, SUM(nieuw) OVER (ORDER BY bronregel ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS record_nr
    FROM gemarkeerd
), met_telling AS (
    SELECT *, ROW_NUMBER() OVER (PARTITION BY record_nr ORDER BY bronregel) AS rn,
              COUNT(*)     OVER (PARTITION BY record_nr)                   AS n_regels
    FROM genummerd
)
SELECT r.bronregel, r.ingang_tekst, r.ingang, r.relatienr, r.polisnr, r.voorletters, r.voorvoegsels, r.achternaam,
       r.postcode, r.woonplaats, r.agent, r.branche, r.maatschappij, r.hoofdverval_tekst, r.hoofdverval, r.kenteken,
       r.reden, r.kantoor, r.n_regels,
       CAST(dbo.dl_sleutel(r.polisnr, @slim) AS NVARCHAR(400)) COLLATE Latin1_General_BIN2   AS pol_sleutel,
       CAST(dbo.dl_sleutel(r.relatienr, @slim) AS NVARCHAR(400)) COLLATE Latin1_General_BIN2 AS rel_sleutel,
       CAST(CASE WHEN @royed_overslaan = 1 AND r.reden <> N''
                  AND COALESCE(o.geroyeerd, dbo.dl_reden_standaard(r.reden)) = 1 THEN 1 ELSE 0 END AS BIT) AS geroyeerd
INTO #prov_records
FROM met_telling r
LEFT JOIN dbo.dl_reden_override o ON o.reden_sleutel = dbo.dl_reden_sleutel(r.reden)
WHERE r.rn = 1;

-- 4c. Eén rij per PROV-polis: eerste niet-geroyeerde record; regels = som over alle niet-geroyeerde records.
SELECT *
INTO #prov_polissen
FROM (SELECT r.*, ROW_NUMBER() OVER (PARTITION BY r.pol_sleutel ORDER BY r.bronregel) AS rn_polis,
                  SUM(r.n_regels) OVER (PARTITION BY r.pol_sleutel)                 AS regels
      FROM #prov_records r
      WHERE r.pol_sleutel <> N'' AND r.geroyeerd = 0) x
WHERE rn_polis = 1;
CREATE INDEX ix_prov_polissen ON #prov_polissen (pol_sleutel);


-- -------------------------------------------------------------------------
-- 5. Koppelen en uitkomst
-- -------------------------------------------------------------------------
-- 5a. Alle treffers: PROV-polisnummer = oud polisnummer van een volmachtpolis (op sleutel).
SELECT p.pol_sleutel AS prov_sleutel,
       v.bronregel   AS vol_regel,
       v.polisnr     AS vol_polisnr,
       v.relatienr   AS vol_relatienr,
       CASE WHEN p.rel_sleutel <> N'' AND v.rel_sleutel = p.rel_sleutel THEN 1 ELSE 0 END AS zelfde_relatie,
       ROW_NUMBER() OVER (PARTITION BY p.pol_sleutel, v.relatienr COLLATE Latin1_General_BIN2 ORDER BY v.bronregel) AS rel_volgnr
INTO #treffers
FROM #prov_polissen p
JOIN #vol_index v ON v.oud_sleutel = p.pol_sleutel;

-- 5b. Per PROV-polis: aantal treffers, eerste treffer met zelfde relatie, eerste treffer, lijsten.
SELECT prov_sleutel,
       COUNT(*)                                                   AS treffers,
       MIN(CASE WHEN zelfde_relatie = 1 THEN vol_regel END)       AS regel_zelfde_relatie,
       MIN(vol_regel)                                             AS regel_eerste,
       STRING_AGG(CAST(vol_polisnr AS NVARCHAR(MAX)), N', ') WITHIN GROUP (ORDER BY vol_regel) AS alle_vol_polisnrs,
       STRING_AGG(CAST(CASE WHEN rel_volgnr = 1 THEN vol_relatienr END AS NVARCHAR(MAX)), N', ')
           WITHIN GROUP (ORDER BY vol_regel)                      AS alle_vol_relatienrs
INTO #treffers_per_polis
FROM #treffers
GROUP BY prov_sleutel;

-- 5c. Uitkomst: één rij per niet-geroyeerde PROV-polis.
WITH basis AS (
    SELECT p.*,
           COALESCE(t.treffers, 0)                              AS treffers,
           t.alle_vol_polisnrs, t.alle_vol_relatienrs,
           COALESCE(t.regel_zelfde_relatie, t.regel_eerste)     AS getoonde_vol_regel,
           CASE WHEN t.treffers IS NULL                THEN 'nb'
                WHEN t.regel_zelfde_relatie IS NOT NULL THEN 'goed'
                ELSE 'checken' END                              AS status
    FROM #prov_polissen p
    LEFT JOIN #treffers_per_polis t ON t.prov_sleutel = p.pol_sleutel
), met_groep AS (
    SELECT b.*,
           v.bronregel AS vol_regel, v.relatienr AS vol_relatienr, v.polisnr AS vol_polisnr, v.ingang AS vol_ingang,
           v.ingang_tekst AS vol_ingang_tekst, v.maatschappij AS vol_maatschappij, v.branche AS vol_branche,
           v.reden AS vol_reden, v.kantoor AS vol_kantoor, v.medewerker AS vol_medewerker, v.naam AS vol_naam,
           COALESCE(NULLIF(b.kantoor, N''), rk.kantoor, NULLIF(v.kantoor, N''), N'')  AS kantoor_afgeleid,
           COALESCE(NULLIF(b.agent, N''), NULLIF(v.agent, N''), N'')                  AS agent_afgeleid,
           CONCAT_WS(N' ', NULLIF(b.voorletters, N''), NULLIF(b.voorvoegsels, N''), NULLIF(b.achternaam, N'')) AS naam_prov
    FROM basis b
    LEFT JOIN #vol_index v    ON v.bronregel = b.getoonde_vol_regel
    LEFT JOIN #rel_kantoor rk ON b.rel_sleutel <> N'' AND rk.rel_sleutel = b.rel_sleutel
)
SELECT
    CASE WHEN @splits_per = 'agent' THEN
             CASE WHEN g.agent_afgeleid = N'' THEN N'Onbekend'
                  WHEN ao.agent_oms IS NOT NULL AND ao.agent_oms <> g.agent_afgeleid COLLATE Latin1_General_BIN2
                       THEN g.agent_afgeleid + N' – ' + ao.agent_oms
                  ELSE g.agent_afgeleid END
         ELSE
             CASE WHEN g.kantoor_afgeleid = N'' THEN N'Onbekend'
                  WHEN g.kantoor_afgeleid NOT LIKE N'%[^0-9]%' THEN N'Kantoor ' + g.kantoor_afgeleid
                  ELSE g.kantoor_afgeleid END
    END                                                     AS groep,
    CASE WHEN g.status = 'nb' THEN N'Nee' ELSE N'Ja' END    AS dubbel_lopend,
    CASE g.status WHEN 'goed' THEN N'Goed' WHEN 'checken' THEN N'Checken' ELSE N'#N/B' END AS controle,
    g.relatienr        AS relatienr_prov,     g.polisnr          AS polisnr_prov,
    g.ingang           AS ingangsdatum_prov,  g.ingang_tekst     AS ingangsdatum_prov_tekst,
    COALESCE(NULLIF(g.naam_prov, N''), g.vol_naam, N'') AS naam,
    g.branche          AS branche_prov,       g.maatschappij     AS maatschappij_prov,
    g.reden            AS wijzigingsreden_prov,
    g.vol_relatienr    AS relatienr_vol,      g.vol_polisnr      AS polisnr_vol,
    g.vol_ingang       AS ingangsdatum_vol,   g.vol_ingang_tekst AS ingangsdatum_vol_tekst,
    g.vol_maatschappij AS maatschappij_vol,   g.vol_branche      AS branche_vol,
    g.vol_reden        AS wijzigingsreden_vol,
    g.treffers,
    g.postcode, g.woonplaats, g.kenteken,
    g.agent            AS agent_prov,
    g.hoofdverval      AS hoofdvervaldatum_prov, g.hoofdverval_tekst AS hoofdvervaldatum_prov_tekst,
    g.vol_kantoor      AS kantoorcode_vol,    g.vol_medewerker   AS medewerker_vol,
    g.alle_vol_polisnrs, g.alle_vol_relatienrs,
    g.regels           AS regels_prov,
    g.bronregel        AS rij_prov,           g.vol_regel        AS rij_vol,
    g.status, g.kantoor_afgeleid AS kantoor, g.agent_afgeleid AS agent
INTO #resultaat
FROM met_groep g
LEFT JOIN #agent_oms ao ON ao.agent = g.agent_afgeleid COLLATE Latin1_General_BIN2;


-- -------------------------------------------------------------------------
-- 6. Filters, KPI's en tellers
-- -------------------------------------------------------------------------
-- 6a. De lijst (zoals tabel en export van het dashboard), met de datumfilters.
SELECT *
FROM #resultaat r
WHERE ((@prov_van IS NULL AND @prov_tm IS NULL)
       OR (r.ingangsdatum_prov IS NOT NULL
           AND (@prov_van IS NULL OR r.ingangsdatum_prov >= @prov_van)
           AND (@prov_tm  IS NULL OR r.ingangsdatum_prov <= @prov_tm)))
  AND ((@vol_van IS NULL AND @vol_tm IS NULL)
       OR (r.rij_vol IS NOT NULL AND r.ingangsdatum_vol IS NOT NULL
           AND (@vol_van IS NULL OR r.ingangsdatum_vol >= @vol_van)
           AND (@vol_tm  IS NULL OR r.ingangsdatum_vol <= @vol_tm)))
--AND r.status <> 'nb'            -- alleen dubbel lopend (standaardweergave van het dashboard)
ORDER BY r.rij_prov;

-- 6b. KPI's per kantoor (of agent) en totaal.
SELECT CASE WHEN GROUPING(groep) = 1 THEN N'Totaal' ELSE groep END AS groep,
       COUNT(*)                                             AS prov_polissen,
       SUM(CASE WHEN status <> 'nb'     THEN 1 ELSE 0 END)  AS dubbel_lopend,
       SUM(CASE WHEN status = 'goed'    THEN 1 ELSE 0 END)  AS goed,
       SUM(CASE WHEN status = 'checken' THEN 1 ELSE 0 END)  AS checken,
       SUM(CASE WHEN status = 'nb'      THEN 1 ELSE 0 END)  AS niet_gevonden,
       ROUND(100.0 * SUM(CASE WHEN status <> 'nb' THEN 1 ELSE 0 END) / NULLIF(COUNT(*), 0), 1) AS pct_dubbel
FROM #resultaat r
WHERE ((@prov_van IS NULL AND @prov_tm IS NULL)
       OR (r.ingangsdatum_prov IS NOT NULL
           AND (@prov_van IS NULL OR r.ingangsdatum_prov >= @prov_van)
           AND (@prov_tm  IS NULL OR r.ingangsdatum_prov <= @prov_tm)))
  AND ((@vol_van IS NULL AND @vol_tm IS NULL)
       OR (r.rij_vol IS NOT NULL AND r.ingangsdatum_vol IS NOT NULL
           AND (@vol_van IS NULL OR r.ingangsdatum_vol >= @vol_van)
           AND (@vol_tm  IS NULL OR r.ingangsdatum_vol <= @vol_tm)))
GROUP BY ROLLUP (groep)
ORDER BY GROUPING(groep), groep;

-- 6c. Tellers (informatieregels in het dashboard).
SELECT
    (SELECT COUNT(*) FROM #vol_regels)                                                 AS vol_regels,
    (SELECT COUNT(*) FROM #vol_regels WHERE oud <> N'' AND is_plaatsvervanger = 0)     AS vol_regels_met_oud_polisnr,
    (SELECT COUNT(*) FROM #vol_regels WHERE oud <> N'' AND is_plaatsvervanger = 1)     AS vol_regels_plaatsvervanger,
    (SELECT COUNT(*) FROM #vol_records)                                                AS vol_records_met_oud_polisnr,
    (SELECT COUNT(*) FROM #vol_records WHERE geroyeerd = 1)                            AS vol_records_geroyeerd,
    (SELECT COUNT(*) FROM #prov_regels)                                                AS prov_regels,
    (SELECT COUNT(*) FROM #prov_regels WHERE polisnr = N'')
      + (SELECT COALESCE(SUM(n_regels), 0) FROM #prov_records WHERE pol_sleutel = N'') AS prov_regels_zonder_polisnr,
    (SELECT COUNT(DISTINCT pol_sleutel) FROM #prov_records WHERE pol_sleutel <> N'' AND geroyeerd = 1) AS prov_polissen_geroyeerd,
    (SELECT COUNT(*) FROM #resultaat)                                                  AS prov_polissen;
