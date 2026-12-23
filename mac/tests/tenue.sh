#!/bin/sh
# tenue.sh <dossier> [secondes] : les 120 images/s tiennent-elles sur un long combat ? Réglages installés, un seul jeu, ne rien faire à côté
cd "$(dirname "$0")/../.."; pgrep -f 'MacOS/DMC3$' >/dev/null && { echo "un jeu tourne déjà"; exit 1; }
DMC3_WINDOW=2560x1440 DMC3_SCALE=1.5 DMC3_METALFX=1 DMC3_FRAMEGEN=1 DMC3_FAST_UNTIL=missao mac/test.sh "$1" ${2:-85} "$(python3 mac/tests/long.py)" 99999 >/dev/null 2>&1
python3 - "$1/log.txt" <<'P'
import re,sys
v=[];on=False;notes=[]
for l in open(sys.argv[1],errors='replace'):
    if 'evento missao' in l: on=True
    if on and re.search(r'satur|chargé|marge',l): notes.append(f'  seconde {len(v)} : {l.strip()}')
    m=re.search(r'GPU ([\d.]+) ms.*générer ([\d.]+).*écran.*?: ([\d.]+) images/s',l)
    if m and on: v.append(tuple(map(float,m.groups())))
v=v[4:]; g=sorted(x[0] for x in v); f=[x[2] for x in v]; c=sorted(x[1] for x in v)
print(f'{len(v)} s ; GPU médiane {g[len(g)//2]}, 95 % {g[int(len(g)*.95)]}, max {g[-1]} ; MetalFX de {c[0]} à {c[-1]} (puce ralentie s\'il monte)')
print(f'secondes à 118 ou plus : {sum(x>=118 for x in f)} ; 110 à 118 : {sum(110<=x<118 for x in f)} ; sous 110 : {sum(x<110 for x in f)}'); print('\n'.join(notes))
P
