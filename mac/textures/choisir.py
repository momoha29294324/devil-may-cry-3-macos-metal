#!/usr/bin/env python3
"""Choisit les textures qui valent une image d'IA et regroupe les copies : choisir.py <tout> <plan.json> [déjà faites : dossier brut]

Écartés : images unies, ciels étoilés, lueurs blanches, planches d'effets, écrans du mode développeur (st9xx), « TEST ».
Copies : deux textures de même forme et presque identiques partagent une seule image refaite (assembler.py garde les couleurs de chacune).
Étages : 1 personnages et ennemis (une image chacun), 2 décors dans plusieurs fichiers, 3 le reste (quatre par image).
"""
import json, os, re, sys
import numpy as np
from PIL import Image


def main():
    folder, plan = sys.argv[1], sys.argv[2]
    brut = sys.argv[3] if len(sys.argv) > 3 else None
    users = json.load(open(folder + '/liste.json'))
    done = {n[:16] for n in os.listdir(brut) if n.endswith('_couleur.png')} if brut else set()
    keep, why, small = {}, {}, {}
    for n in sorted(os.listdir(folder)):
        m = re.match(r'tex_([0-9A-F]{16})_3d_f\d+_(\d+)x(\d+)', n)
        if not m:
            continue
        k, w, h = m[1], int(m[2]), int(m[3])
        a = np.asarray(Image.open(f'{folder}/{n}').convert('RGBA'), np.float32) / 255
        rgb, al = a[..., :3], a[..., 3]
        who = users[k]
        seen = al > 0.1
        v = rgb[seen] if seen.any() else rgb.reshape(-1, 3)
        light = rgb.mean(-1)
        clear, partial = float((al < 0.98).mean()), float(((al > 0.06) & (al < 0.94)).mean())
        detail = float(np.abs(np.diff(light, axis=1)).mean())
        character = any(re.match(r'(pl|em)', x) for x in who)
        reason = None
        if max(w, h) < 128: reason = 'minuscule'
        elif all(re.match(r'(st9|ss9)', x) for x in who): reason = 'mode développeur'
        elif all('effect' in x for x in who): reason = 'effet'
        elif v.std(0).max() < 0.028: reason = 'unie'
        elif (light < 0.06).mean() > 0.93: reason = 'noire'
        elif clear > 0.6 and (partial > 0.12 or v.std(0).max() < 0.07): reason = 'lueur ou effet'
        elif character and clear > 0.6: reason = 'lueur ou effet'
        elif detail < 0.006: reason = 'dégradé'
        if reason and k not in done:
            why[k] = reason
            continue
        g = np.asarray(Image.open(f'{folder}/{n}').convert('RGB').resize((48, 48), Image.BOX), np.float32).mean(-1)
        g = g - g.mean()
        small[k] = g.ravel() / (np.linalg.norm(g) + 1e-6)
        keep[k] = dict(file=n, w=w, h=h, users=who, character=character)
    # copies : même proportion et mêmes formes
    order = sorted(keep, key=lambda k: (k not in done, -keep[k]['w'] * keep[k]['h'], not keep[k]['character'], -len(keep[k]['users']), k))
    base, copies = [], {}
    for k in order:
        same = [b for b in base if keep[b]['w'] * keep[k]['h'] == keep[b]['h'] * keep[k]['w']]
        best = max(((float(small[b] @ small[k]), b) for b in same), default=(0, None))
        if best[0] > 0.965:
            copies[k] = best[1]
        else:
            base.append(k)
    todo = [k for k in base if k not in done]
    level = lambda k: 1 if keep[k]['character'] or any(keep[c]['character'] for c in copies if copies[c] == k) else 2 if len(keep[k]['users']) > 1 else 3
    tiers = {t: sorted((k for k in todo if level(k) == t), key=lambda k: (keep[k]['users'][0], k)) for t in (1, 2, 3)}
    json.dump(dict(tiers=tiers, copies=copies, files={k: keep[k]['file'] for k in keep}, skipped=why), open(plan, 'w'), indent=0)
    import collections
    print('gardées', len(keep), '; écartées', len(why), dict(collections.Counter(why.values())))
    print('copies', len(copies), '; déjà faites', len(done & set(keep)), '; à faire', {t: len(v) for t, v in tiers.items()})


if __name__ == '__main__':
    main()
