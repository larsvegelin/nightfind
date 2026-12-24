"""Genereert VOCOL/PROCO .exp-testbestanden (tab, CRLF, UTF-8) met vaste randgevallen + willekeurige bulk."""
import os, random, sys

OUT = sys.argv[1]
os.makedirs(OUT, exist_ok=True)
random.seed(20261224)

VOL_H = "Relatie->Kantoorcode	Relatie->Agent op relatienivo	RelatieOms->Agent op relatienivo	Relatie->Relatienummer	Relatie->Voorletters/voorvoegsels/a	Polis妧>Polisnummer	Polis妧↴>Maatschappij	Polis妧>Branche	Polis妧↴>Branche	Polis妧↴>Wijzigingsreden	Polis妧>Ingangsdatum	Polis妧>Wijzigingsdatum	Polis妧>Premievervaldatum	Polis妧>Hoofdvervaldatum polis	Polis妧>Incassobedrag	Polis妧>Opmaakdatum polis	Polis妧↴>Medewerker	Polis妧↴>Wacht j/n	Polis妧↴>Medewerker	Dekking->Dekking	Polis妧>Polisnr. oude mij.".split("\t")
PROV_H = "Polis->Ingangsdatum	Relatie->Relatienummer	Relatie->Relatienummer	Polis->Polisnummer	Relatie->Voorletters	Relatie->Voorvoegsels	Relatie->Achternaam	Relatie->Straat	Relatie->Huisnummer	Relatie->Huisnummer toevoeging	Relatie->Postcode	Relatie->Woonplaats	Relatie->Geboortedatum	Relatie->Agent op relatienivo	PolisOms->Branche	PolisOms->Maatschappij	Polis->Hoofdvervaldatum polis	Polis->Termijn	Dekking->Verzekerd bedrag	Polis->Gewicht	Polis->Kenteken	Polis->Meldcode	PolisOms->Kilometrage (code)	Polis->Cataloguswaarde	Polis->Dagwaarde	Dekking->Bruto premie	Dekking->Netto premie (=excl.kosten	Polis妧>Assurantiebelasting	Polis妧>Incassobedrag	Polis->B/M terugvaltrede	Polis->Gezinssamenstelling	DekkingOms->Dekking  1	PolisOms->Dekking  1	RelatieOms->Soort relatie	Polis妧>Polisnr. oude mij.".split("\t")
assert len(VOL_H) == 21 and len(PROV_H) == 35

def vol(kantoor='5', agent='5', agoms='Assurantiekantoor W. Verheijen', rel='37', naam='A.F.J. Arts', polis='800000000',
        mij='De Waerdse Ass. B.V.', reden='Nieuwe polis', ingang='1-2-2020', medew='I. Zuurbier', dekking='2010', oud=''):
    return [kantoor, agent, agoms, rel, naam, polis, mij, '2103', 'Personenauto', reden, ingang, ingang, ingang, ingang,
            '733,55', ingang, medew, 'Nee', medew, dekking, oud]

def prov(ingang='1-1-2015', rel='2', polis='', vl='', vv='', an='Provisie Diverse', agent='1', branche='Auto', mij='Provinciale',
         postcode='1111AA', woonplaats='Coevorden', kenteken='', dekking='WA', reden=None, kantoor=None):
    r = [ingang, rel, rel, polis, vl, vv, an, 'Dorpsstraat', '1', '', postcode, woonplaats, '1-1-1970', agent, branche, mij,
         '1-1-2027', '12', '0', '0', kenteken, '', '', '0', '0', '100', '90', '10', '110', '', '', dekking, '', 'Particulier', '']
    return r, reden, kantoor

vols, provs = [], []

# ---------------- vaste randgevallen (nummers P01..P30 in de documentatie) ----------------
# P01 gewoon: zelfde relatie -> Goed
provs.append(prov('1-3-2018', '101', '1001', 'J.', '', 'Jansen', reden='10'))
vols.append(vol(rel='101', polis='900101', oud='1001', ingang='1-3-2024'))
# P02 andere relatie -> Checken
provs.append(prov('2-3-2018', '102', '1002', 'K.', '', 'Klaassen', reden='10'))
vols.append(vol(rel='999', polis='900102', oud='1002', kantoor='9'))
# P03 geen treffer -> #N/B
provs.append(prov('3-3-2018', '103', '1003', 'L.', '', 'Lammers', reden='10'))
# P04 voorloopnullen in PROV (slim: Goed, exact: #N/B)
provs.append(prov('4-3-2018', '104', '0001004', 'M.', 'de', 'Mol', reden='10'))
vols.append(vol(rel='104', polis='900104', oud='1004'))
# P05 streepje/spatie/hoofdletters (slim: Goed, exact: #N/B)
provs.append(prov('5-3-2018', '105', 'AB-1005', 'N.', '', 'Nijhof', reden='10'))
vols.append(vol(rel='105', polis='900105', oud='ab 1005'))
# P06 twee volmachtpolissen, zelfde relatie pas als tweede -> Goed, treffers 2, getoond = 2e
provs.append(prov('6-3-2018', '106', '1006', 'O.', '', 'Oosting', reden='10'))
vols.append(vol(rel='777', polis='900161', oud='1006', kantoor='9'))
vols.append(vol(rel='106', polis='900162', oud='1006'))
# P07 volmachtpolis geroyeerd (omschrijving) -> #N/B als 'geroyeerd overslaan' aan
provs.append(prov('7-3-2018', '107', '1007', 'P.', '', 'Prins', reden='10'))
vols.append(vol(rel='107', polis='900107', oud='1007', reden='Royement door client'))
# P08 'Herstel royement' telt als actief -> Goed
provs.append(prov('8-3-2018', '108', '1008', 'Q.', '', 'Quint', reden='10'))
vols.append(vol(rel='108', polis='900108', oud='1008', reden='Herstel royement'))
# P09 PROV-polisnummer 'ONBEKEND' matcht nooit (plaatsvervangers worden niet geïndexeerd)
provs.append(prov('9-3-2018', '109', 'ONBEKEND', 'R.', '', 'Ritsema', reden='10'))
vols.append(vol(rel='109', polis='900109', oud='onbekend'))
# P10 PROV-polis met 2 opeenvolgende + 1 losse dekkingsregel later -> 1 resultaat, regels 3
provs.append(prov('10-3-2018', '110', '1010', 'S.', '', 'Smit', reden='10', dekking='WA'))
provs.append(prov('10-3-2018', '110', '1010', 'S.', '', 'Smit', reden='10', dekking='Casco'))
vols.append(vol(rel='110', polis='900110', oud='1010'))
# P11 PROV zonder polisnummer -> overgeslagen
provs.append(prov('11-3-2018', '111', '', 'T.', '', 'Terpstra', reden='10'))
# P12 PROV-polis geroyeerd (code 43, alleen in bestand met reden-kolom) -> overgeslagen
provs.append(prov('12-3-2018', '112', '1012', 'U.', '', 'Udo', reden='43'))
vols.append(vol(rel='112', polis='900112', oud='1012'))
# P13 kantoor via relatie (rel 113 staat in VOCOL bij kantoor 7, regel zonder oud polisnr); treffer bij rel 555 kantoor 9 -> Checken, kantoor 7
provs.append(prov('13-3-2018', '113', '1013', 'V.', '', 'Visser', reden='10'))
vols.append(vol(rel='113', polis='900113', oud='onbekend', kantoor='7'))
vols.append(vol(rel='555', polis='900131', oud='1013', kantoor='9'))
# P14 kantoor van gevonden volmachtpolis (rel 114 niet in VOCOL) -> Checken, kantoor 9
provs.append(prov('14-3-2018', '114', '1014', 'W.', '', 'Wolters', reden='10'))
vols.append(vol(rel='666', polis='900114', oud='1014', kantoor='9'))
# P15 geen treffer en relatie onbekend in VOCOL -> kantoor Onbekend
provs.append(prov('15-3-2018', '115', '1015', 'X.', '', 'Xander', reden='10'))
# P16 relatienummer met voorloopnul (slim: Goed, exact: Checken)
provs.append(prov('16-3-2018', '0116', '1016', 'Y.', '', 'Yildiz', reden='10'))
vols.append(vol(rel='116', polis='900116', oud='1016'))
# P17 volmachtpolis met 3 opeenvolgende dekkingsregels -> treffers 1
provs.append(prov('17-3-2018', '117', '1017', 'Z.', '', 'Zuidema', reden='10'))
for d in ('2010', '2030', '2040'):
    vols.append(vol(rel='117', polis='900117', oud='1017', dekking=d))
# P18 zelfde volmachtpolis los van elkaar in het bestand (2e komt verderop) -> treffers 1
provs.append(prov('18-3-2018', '118', '1018', 'A.', '', 'Aalders', reden='10'))
vols.append(vol(rel='118', polis='900118', oud='1018'))
# P19 twee volmachtregels zonder polisnummer met hetzelfde oude nummer -> treffers 2
provs.append(prov('19-3-2018', '119', '1019', 'B.', '', 'Bakker', reden='10'))
vols.append(vol(rel='888', polis='', oud='1019'))
vols.append(vol(rel='889', polis='', oud='1019'))
# P20 twee verschillende volmachtpolissen, beide zelfde relatie -> Goed, treffers 2, getoond = 1e
provs.append(prov('20-3-2018', '120', '1020', 'C.', '', 'Claassen', reden='10'))
vols.append(vol(rel='120', polis='900201', oud='1020'))
vols.append(vol(rel='120', polis='900202', oud='1020'))
# P21 PROV zonder ingangsdatum -> valt buiten elk datumfilter
provs.append(prov('', '121', '1021', 'D.', '', 'Dekker', reden='10'))
vols.append(vol(rel='121', polis='900121', oud='1021'))
# P22 punten in oud polisnr (slim: Goed)
provs.append(prov('22-3-2018', '122', '1022', 'E.', '', 'Evers', reden='10'))
vols.append(vol(rel='122', polis='900122', oud='10.22'))
# P23 streepje in PROV, spatie achter oud polisnr (exact: #N/B want '10-23' <> '1023')
provs.append(prov('23-3-2018', '123', '10-23', 'F.', '', 'Faber', reden='10'))
vols.append(vol(rel='123', polis='900123', oud='1023 '))
# P24 plaatsvervangers in oud polisnr: '-', '0000', 'n.v.t.', 'Nieuw', 'x'
for o in ('-', '0000', 'n.v.t.', 'Nieuw', 'x'):
    vols.append(vol(rel='124', polis='9001240', oud=o))
# P25 PROV-redenen: '040' (geroyeerd), '4' (actief), '1234' (actief), '49 einde' (geroyeerd)
provs.append(prov('25-3-2018', '125', '1251', 'G.', '', 'Gerritsen', reden='040'))
provs.append(prov('25-3-2018', '125', '1252', 'G.', '', 'Gerritsen', reden='4'))
provs.append(prov('25-3-2018', '125', '1253', 'G.', '', 'Gerritsen', reden='1234'))
provs.append(prov('25-3-2018', '125', '1254', 'G.', '', 'Gerritsen', reden='49 einde'))
for p in ('1251', '1252', '1253', '1254'):
    vols.append(vol(rel='125', polis='9012' + p[-1], oud=p))
# P26 datumformaten in PROV: jjjj-mm-dd, dd/mm/jj, ongeldig (31-2-2020)
provs.append(prov('2019-07-01', '126', '1261', 'H.', '', 'Hoekstra', reden='10'))
provs.append(prov('05/06/19', '126', '1262', 'H.', '', 'Hoekstra', reden='10'))
provs.append(prov('31-2-2020', '126', '1263', 'H.', '', 'Hoekstra', reden='10'))
for p in ('1261', '1262', '1263'):
    vols.append(vol(rel='126', polis='9026' + p[-1], oud=p))
# P27 agentomschrijving: agent 3 heeft eerst een lege omschrijving, later 'Agent Oost'
vols.append(vol(rel='127', polis='900127', oud='', agent='3', agoms=''))
vols.append(vol(rel='127', polis='900128', oud='', agent='3', agoms='Agent Oost'))
provs.append(prov('27-3-2018', '127', '1027', 'I.', '', 'Ingen', agent='3', reden='10'))
vols.append(vol(rel='127', polis='900129', oud='1027', agent='3', agoms='Agent Oost'))
# P28 PROV-polis met eerst actieve, later geroyeerde losse regel -> wel resultaat én geteld als geroyeerd
provs.append(prov('28-3-2018', '128', '1028', 'J.', '', 'Jonker', reden='10'))
vols.append(vol(rel='128', polis='900281', oud='1028'))
# P29 volmachtpolis: eerste record geroyeerd, latere losse regel actief -> actieve regel telt
provs.append(prov('29-3-2018', '129', '1029', 'K.', '', 'Kok', reden='10'))
vols.append(vol(rel='129', polis='900291', oud='1029', reden='Royement'))
# P30 oud polisnr in kleine letters met punt: 'ab.1030' vs PROV 'AB1030'
provs.append(prov('30-3-2018', '130', 'AB1030', 'L.', '', 'Lont', reden='10'))
vols.append(vol(rel='130', polis='900130', oud='ab.1030'))

N_FIXED_PROV = len(provs)

# ---------------- willekeurige bulk ----------------
def fmt_variant(n, kind):
    s = str(n)
    if kind == 'zeros':
        return '00' + s
    if kind == 'dots':
        return s[:-3] + '.' + s[-3:]
    if kind == 'dash':
        return s[:3] + '-' + s[3:]
    if kind == 'space':
        return s + ' '
    return s

def rand_date():
    y, m, d = random.randint(1995, 2025), random.randint(1, 12), random.randint(1, 28)
    r = random.random()
    if r < 0.70: return f'{d}-{m}-{y}'
    if r < 0.82: return f'{d:02d}-{m:02d}-{y}'
    if r < 0.88: return f'{y}-{m:02d}-{d:02d}'
    if r < 0.93: return ''
    if r < 0.96: return f'{d:02d}/{m:02d}/{str(y)[2:]}'
    return '30-2-2021'  # ongeldig -> blijft tekst

PROV_REASONS = ['10', '11', '43', '040', 'Royement', 'Herstel royement', 'Nieuwe polis', '', '1234 Royement', '4', '49 einde']
VOL_REASONS = ['Royement door client', 'Royement', 'Herstel royement', 'Nieuwe polis', 'Wijziging', 'Overlijden', '41', '45 Royement maatschappij', '']
AGENTS = {'1': 'Agent Noord', '2': 'Agent Zuid', '4': 'Agent West', '5': 'Assurantiekantoor W. Verheijen', '6': ''}

prov_pol = []  # (polisnr-basis, relatienr)
late_prov = []
for i in range(1500):
    base = 5000000 + i
    rel = str(200000 + i // 2)
    kind = random.choices(['plain', 'zeros', 'dots', 'dash', 'ab', 'empty'], [70, 8, 7, 7, 5, 3])[0]
    polis = '' if kind == 'empty' else ('AB' + str(base) if kind == 'ab' else fmt_variant(base, kind))
    relv = ('0' + rel) if random.random() < 0.05 else rel
    reden = random.choice(PROV_REASONS)
    ingang = rand_date()
    agent = random.choice(['1', '2', '4', '5', '6', ''])
    for d in range(random.randint(1, 3)):
        provs.append(prov(ingang, relv, polis, 'A.', random.choice(['', 'van', 'de']), f'Klant{i}', agent=agent,
                          branche=random.choice(['Auto', 'Inboedel', 'Opstal']), postcode=f'{7700 + i % 90}AB',
                          kenteken=f'AB-{i:03d}-C' if i % 4 == 0 else '', dekking=['WA', 'Casco', 'Ongevallen'][d],
                          reden=reden, kantoor=random.choice(['', '5', '7', '12', 'HQ'])))
    if random.random() < 0.05:
        late_prov.append(prov(ingang, relv, polis, 'A.', '', f'Klant{i}', agent=agent, dekking='Rechtsbijstand',
                              reden=random.choice(PROV_REASONS)))
    prov_pol.append((base, rel, polis, kind))

late_vol = []
for j in range(2500):
    vpol = '' if random.random() < 0.02 else str(800000000 + j)
    r = random.random()
    target = None
    if r < 0.40:
        base, rel, polis, kind = random.choice(prov_pol)
        variant = random.choices(['same', 'plain', 'zeros', 'dots', 'lower'], [50, 20, 10, 10, 10])[0]
        if variant == 'same' and polis:
            oud = polis
        elif kind == 'ab' or variant == 'lower':
            oud = ('ab' + str(base)) if kind == 'ab' else str(base)
        else:
            oud = fmt_variant(base, 'zeros' if variant == 'zeros' else ('dots' if variant == 'dots' else 'plain'))
        vrel = rel if random.random() < 0.7 else str(300000 + j)
        if vrel == rel and random.random() < 0.1:
            vrel = '00' + rel
        target = base
    elif r < 0.70:
        oud, vrel = 'onbekend', str(200000 + random.randint(0, 749))
    elif r < 0.90:
        oud, vrel = '', str(200000 + random.randint(0, 749))
    elif r < 0.95:
        oud, vrel = random.choice(['n.v.t.', '-', '0000', 'Nieuw', 'x', 'NB']), str(300000 + j)
    else:
        oud, vrel = str(7000000 + j), str(300000 + j)
    agent = random.choice(list(AGENTS))
    kant = random.choice(['5', '7', '9', '12', ''])
    reden = random.choice(VOL_REASONS)
    ing = rand_date()
    for d in range(random.randint(1, 4)):
        vols.append(vol(kantoor=kant, agent=agent, agoms=AGENTS[agent] if random.random() < 0.9 else '', rel=vrel,
                        naam=f'V. Naam{j}', polis=vpol, mij=random.choice(['De Waerdse', 'ASR', 'NN']), reden=reden,
                        ingang=ing, dekking=str(2010 + d * 10), oud=oud))
    if target is not None and random.random() < 0.10:  # tweede volmachtpolis met hetzelfde oude nummer
        vols.append(vol(kantoor=random.choice(['5', '9']), agent=agent, agoms=AGENTS[agent], rel=random.choice([vrel, str(400000 + j)]),
                        polis=str(810000000 + j), reden=random.choice(VOL_REASONS), ingang=rand_date(), oud=oud))
    if random.random() < 0.03:
        late_vol.append(vol(kantoor=kant, agent=agent, agoms=AGENTS[agent], rel=vrel, polis=vpol, reden=random.choice(VOL_REASONS),
                            ingang=ing, dekking='9999', oud=oud))

# losse regels achteraan (niet-opeenvolgende duplicaten), plus de vaste gevallen P10/P18/P28/P29
provs.append(prov('10-3-2018', '110', '1010', 'S.', '', 'Smit', reden='10', dekking='Rechtsbijstand'))
provs.append(prov('28-3-2018', '128', '1028', 'J.', '', 'Jonker', reden='43', dekking='Rechtsbijstand'))
provs.extend(late_prov)
vols.append(vol(rel='118', polis='900118', oud='1018', dekking='9999'))
vols.append(vol(rel='129', polis='900291', oud='1029', reden='Nieuwe polis', dekking='9999'))
vols.extend(late_vol)

def write(name, header, rows):
    with open(os.path.join(OUT, name), 'w', encoding='utf-8', newline='') as f:
        f.write('\t'.join(header) + '\r\n')
        for r in rows:
            f.write('\t'.join(r) + '\r\n')

write('VOCOL_test.exp', VOL_H, vols)
write('PROCO_test.exp', PROV_H, [p[0] for p in provs])
write('PROCO_test_reden.exp', PROV_H + ['Polis->Wijzigingsreden', 'Relatie->Kantoorcode'],
      [p[0] + [p[1] or '', p[2] or ''] for p in provs])
print('VOCOL regels', len(vols), '| PROCO regels', len(provs), '| vaste PROV-regels', N_FIXED_PROV)
