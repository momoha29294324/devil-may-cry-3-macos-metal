"""Fabrique runtime/buttons_table.h : empreinte et emplacement des boutons Xbox dans les images du jeu.
Entrées (produites une fois avec numpy, Pillow et OpenCV) : tx/ = les PNG extraits de DMC3-0.zip, tx.pkl = leur origine,
hits.pkl = boutons incrustés trouvés par comparaison d'images. Ne contient aucune donnée du jeu, seulement des coordonnées.
Usage : python table.py <dossier de travail> <sortie.h>"""
import os, pickle, sys
import numpy as np
from PIL import Image
from scipy import ndimage
W, OUT = sys.argv[1:3]
u = pickle.load(open(f'{W}/tx.pkl', 'rb')); R = pickle.load(open(f'{W}/hits.pkl', 'rb'))
KIND = {'A': 'Cross', 'B': 'Circle', 'X': 'Square', 'Y': 'Triangle', 'LB': 'L1', 'RB': 'R1', 'LT': 'L2', 'RT': 'R2'}
name = lambda h: os.path.basename(u[h][1][0][0])
rgba = lambda h: np.asarray(Image.open(f'{W}/tx/{h}.png').convert('RGBA'))
def fnv(a):
    v = (a[..., 0].astype(np.uint32) | a[..., 1].astype(np.uint32) << 8 | a[..., 2].astype(np.uint32) << 16); v[a[..., 3] == 0] = 0
    x = 1469598103934665603
    for w in v.ravel().tolist(): x = ((x ^ w) * 1099511628211) & 0xFFFFFFFFFFFFFFFF
    return x
def grow(k, x, y, w, h, m=1): return (k, x - m if x >= m else 0, y - m if y >= m else 0, w + 2 * m, h + 2 * m)
out = {}   # empreinte md5 -> [(genre, x, y, w, h, effacer)]
def sheet(h, cells): out[h] = [grow(*c) + (1,) for c in cells]
sheet('07722ea2a719', [('Circle', 1, 1, 17, 17), ('Triangle', 20, 1, 17, 17), ('Square', 41, 1, 17, 17), ('Cross', 60, 1, 17, 17),
    ('R1', 1, 23, 17, 12), ('R2', 20, 22, 18, 14), ('Up', 60, 20, 19, 19), ('Right', 81, 20, 19, 19), ('Down', 101, 20, 19, 19),
    ('L1', 1, 43, 17, 12), ('L2', 20, 42, 18, 14), ('Left', 60, 40, 19, 19), ('Create', 10, 61, 16, 17), ('Options', 50, 61, 17, 17)])
for h in u:
    if h in ('fa0fc8d61f88', '536ce773e4dd') or name(h)[:5] in ('id435', 'id440') and h in R and sum(q[1] in 'ABXY' for q in R[h]) >= 0 and u[h][0] == (256, 256):
        a = rgba(h); p = a[20, 24]; y = a[20, 72]
        if not (p[3] > 200 and p[0] > 120 and p[0] > 1.5 * p[1] and y[3] > 200 and y[2] < 0.7 * y[1]): continue   # rond rouge puis rond jaune
        sheet(h, [('Circle', 9, 9, 30, 30), ('Triangle', 58, 9, 30, 30), ('Square', 105, 9, 30, 30), ('Cross', 154, 9, 30, 30), ('R1', 6, 58, 37, 23),
            ('R2', 56, 56, 34, 27), ('Right', 150, 54, 35, 35), ('Up', 199, 54, 35, 35), ('L1', 6, 106, 37, 23), ('L2', 56, 104, 34, 27),
            ('Down', 150, 102, 35, 35), ('Left', 199, 102, 35, 35), ('Create', 9, 152, 30, 32), ('Options', 56, 152, 30, 32)])
for h in ('43406a6cb1de', 'c76642a1c24b', '094d6792035a'): sheet(h, [('Cross', 167, 72, 19, 19), ('Triangle', 198, 72, 19, 19), ('Square', 230, 72, 19, 19)])
l, n = ndimage.label(rgba('5230e812eded')[:62, :90, 3] > 60, np.ones((3, 3)))
bars = [(s[1].start, s[0].start, s[1].stop - s[1].start, s[0].stop - s[0].start) for s in ndimage.find_objects(l) if s[1].stop - s[1].start > 30]
print('LB RB', bars); sheet('5230e812eded', [(k,) + b for k, b in zip(('L1', 'R1'), sorted(bars))])
extra = {'id330.pac': 0.86, 'id332J.pac': 0.80, 'id356J.pac': 0.80}
for h, k in R.items():
    if h in out: continue
    p = []
    for v, t, x, y, w, hh in k:
        if t in ('LT', 'RT'): continue   # aucun vrai en dehors de id817V
        if v >= 0.93 or (v >= extra.get(name(h), 9) and t in ('B', 'X')):
            p.append((grow(KIND[t], x, y, 17, 17) if w <= 17 and t in 'ABXY' else grow(KIND[t], x, y, w, hh, 1 if t in 'ABXY' else 0)) + (0,))
    if p: out[h] = p
# la même illustration dans toutes les langues
v817 = [grow(*c) + (0,) for c in (('L2', 308, 127, 28, 17), ('R2', 275, 155, 27, 18), ('R2', 142, 257, 27, 18), ('L2', 105, 275, 27, 18),
    ('R2', 285, 333, 28, 18), ('L2', 324, 367, 27, 18))]
for h in u:
    if name(h).startswith('id817V') and u[h][0] == (512, 512): out[h] = v817
for h in u:
    if name(h) in ('id801.pac', 'id801F.pac', 'id801G.pac', 'id801I.pac', 'id801S.pac') and u[h][0] == (512, 512): out[h] = [('Controls', 0, 0, 512, 512, 0)]
out['5eb6d64eaf7e'] = [('Pad', 10, 10, 237, 153, 1)]
P, E, seen = [], [], set()
for h, p in sorted(out.items(), key=lambda i: name(i[0])):
    f = fnv(rgba(h))
    if f in seen: continue
    seen.add(f); E.append(f'    {{ 0x{f:016X}ull, {len(P)}, {len(p)} }},   // {name(h)}'); P += [f'{{ {q[1]}, {q[2]}, {q[3]}, {q[4]}, {q[0]}, {"true" if q[5] else "false"} }}' for q in p]
with open(OUT, 'w') as o:
    o.write('// Fabriqué par mac/boutons/table.py : ne pas modifier à la main.\nconst Patch Patches[] = {\n')
    for i in range(0, len(P), 3): o.write('    ' + ', '.join(P[i:i + 3]) + ',\n')
    o.write('};\nconst Entry Entries[] = {\n' + '\n'.join(E) + '\n};\n')
print(len(E), 'images', len(P), 'boutons'); print([ (name(h), len(p)) for h, p in out.items() if name(h).startswith(('id817', 'id330', 'id332', 'id435', 'id440', 'id801', 'id960'))])
