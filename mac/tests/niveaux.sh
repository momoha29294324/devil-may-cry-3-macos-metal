#!/bin/sh
# niveaux.sh <dossier> : vitesse des 4 niveaux du remaster dans une seule partie (la puce ralentit parfois : ne jamais comparer deux parties)
cd "$(dirname "$0")/../.."; pgrep -f 'MacOS/DMC3$' >/dev/null && { echo "un jeu tourne déjà"; exit 1; }
P=1.5:2:1:1; DMC3_REMASTER=3 mac/tests/bench.sh "$1" "$P:3,$P:0,$P:1,$P:2,$P:3,$P:0,$P:3" > /dev/null 2>&1
python3 - "$1/log.txt" <<'P'
import re,sys,collections
lv=None;d=collections.OrderedDict();skip=0
for l in open(sys.argv[1],errors='replace'):
    m=re.search(r'\[banc\].*remaster (\d)',l)
    if m: lv=m[1]; skip=1; continue
    m=re.search(r'GPU ([\d.]+) ms \(scène ([\d.]+), remaster ([\d.]+), agrandir ([\d.]+), générer ([\d.]+), interface ([\d.]+)\).*: ([\d.]+) images/s',l)
    if m and lv is not None:
        if skip: skip-=1; continue
        d.setdefault(lv,[]).append([float(x) for x in m.groups()])
for k in sorted(d):
    v=d[k]; print('niveau',k,' '.join(f'{n} {sorted(c)[len(c)//2]:.2f}' for n,c in zip(('total','scène','remaster','agrandir','générer','interface','img/s'),zip(*v))),f'({len(v)} s)')
P
