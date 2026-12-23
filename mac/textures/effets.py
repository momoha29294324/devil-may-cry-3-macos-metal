#!/usr/bin/env python3
"""Fumée, étincelles, traînées et HUD en HD : des planches transparentes, traitées à part des surfaces.

  effets.py <dossier des originaux> <dossier de travail> <dossier de sortie>

L'image est envoyée posée sur du noir. La transparence de l'original reste la base ; seul le détail fin vient de l'image refaite.
Réponses payées gardées dans <travail>/brut, comme generer.py.
"""
import concurrent.futures as cf, glob, json, os, subprocess, sys
import numpy as np
from PIL import Image
from scipy import ndimage as nd
import generer
from generer import NOTES, ask, projets, token
from assembler import blur, resize

SIZE = 1024
COMMON = ("This is a tiny sprite sheet from an action video game, on a pure black background: several separate small pictures. "
          "Redraw it as a clean high-resolution sheet. Every sprite stays at exactly the same position, size, orientation, brightness and colour, "
          "pixel for pixel when scaled down. Pixel squares, stair-steps and noise are compression, remove them. The background stays pure black "
          "(#000000) everywhere it is black, no frame, no grid, no text added, nothing new. ")
OPACITY = {'F3EC5AF2CB2E0A5E': 0.62}     # poussière : une nappe beige qui cachait le combat
SPRITES = {
    '5B08FE81D8236B0C': ('fumee', "Muzzle flashes with hot white cores and orange flame tongues, and small brass bullet casings."),
    '6B9B81CEF7090B76': ('fumee', "Soft star-shaped light glints with thin rays and a smooth halo, and a thin vertical light streak."),
    '71B81597960C54F7': ('fumee', "A burst of fine metal sparks flying from the centre, thin sharp tapered streaks."),
    '7E4C4397BE1C3CEE': ('fumee', "Glowing red demonic runes in a circle, a pale curved blade slash with a soft gradient, a red ornament. Same letters."),
    'B509C681996EF1A5': ('fumee', "Realistic wisps of smoke with fine turbulent filaments and soft edges, thin smoke rings, one smooth round glow."),
    'E55DD198FD90A5A8': ('fumee', "Realistic volumetric smoke puffs with soft fluffy detail and feathered edges, soap-bubble ring, small droplets, thin wisps."),
    'F3EC5AF2CB2E0A5E': ('fumee', "Swirling dust: fine sand grains, dusty vortexes, rings and streaks, soft edges."),
    '85F31376E249D53A': ('solide', "Game interface: ornate gothic digits 0-9, a red demon-face orb, red and gold gems, worn dark silver gothic metal parts, two "
                                   "round metal rings. Crisp engraved metal and polished gems. Digits keep exactly the same shapes."),
}


def main():
    source, work, out = sys.argv[1:4]
    os.makedirs(out, exist_ok=True)
    auth, projects = token(), projets()

    def run(key):
        mode, what = SPRITES[key]
        raw = np.asarray(Image.open(glob.glob(f'{source}/tex_{key}_*')[0]).convert('RGBA'), np.float32) / 255
        rgb, alpha = raw[..., :3], raw[..., 3]
        n = alpha.shape[0]
        m, target = n // 8, f'{work}/brut/{key}_couleur.png'
        flat = np.pad(rgb * alpha[..., None], ((m, m), (m, m), (0, 0)))
        if not os.path.exists(target):
            sent = Image.fromarray((np.clip(resize(flat, SIZE, SIZE), 0, 1) * 255 + 0.5).astype(np.uint8))
            ask('couleur', sent, projects, auth, instead=COMMON + what).save(target)
            open(work + '/depenses.txt', 'a').write(f"{generer.PRICE['couleur']}\n")
        im = Image.open(target).convert('RGB')
        u = im.width / (n + 2 * m)
        hd = np.asarray(im.resize((SIZE, SIZE), Image.LANCZOS, box=(m * u, m * u, (m + n) * u, (m + n) * u)), np.float32) / 255
        scale = SIZE / n
        # couleur sans transparence, prolongée sous les zones vides : pas de liseré noir au bord des sprites
        weight = alpha + 1e-3
        near = blur(rgb * weight[..., None], 1.5, 'nearest') / nd.gaussian_filter(weight, 1.5)[..., None]
        color = np.where(alpha[..., None] > 0.02, rgb, near)
        color, base = np.clip(resize(color, SIZE, SIZE), 0, 1), np.clip(resize(alpha, SIZE, SIZE), 0, 1)
        soft = nd.gaussian_filter(base, scale * 0.5)
        before = np.clip(resize(rgb * alpha[..., None], SIZE, SIZE), 0, 1)
        small = lambda a: nd.gaussian_filter(np.asarray(Image.fromarray(a.mean(-1)).resize((n, n), Image.BOX)), 0.8)
        a, b = small(hd), small(before)
        match = float(np.corrcoef(a.ravel(), b.ravel())[0, 1])
        if match < 0.8:
            return f'{key} refusée : ne correspond pas ({match:.2f})'
        s = scale * 1.6
        fused = np.clip(hd + blur(before, s, 'nearest') - blur(hd, s, 'nearest'), 0, 1)     # posé sur du noir
        if mode == 'fumee':
            tone = np.maximum(blur(color, scale, 'nearest').max(-1), 0.35)
            detail = fused.max(-1) - nd.gaussian_filter(fused.max(-1), s)
            a = np.clip(nd.gaussian_filter(base, s) + detail / tone, 0, 1) * np.clip(soft * 12, 0, 1)
            seen = np.clip(a * 6, 0, 1)[..., None]
            c = np.clip(fused / np.maximum(a, 0.08)[..., None], 0, 1) * seen + color * (1 - seen)
        else:
            a = np.clip((soft - 0.5) * 2.2 + 0.5, 0, 1) if np.mean((alpha < 0.05) | (alpha > 0.95)) > 0.85 else soft
            seen = np.clip(a * 3 - 1, 0, 1)[..., None]
            c = np.clip(fused / np.maximum(a, 0.3)[..., None], 0, 1) * seen + color * (1 - seen)
        a = a * OPACITY.get(key, 1)
        Image.fromarray((np.dstack([c, a]) * 255 + 0.5).astype(np.uint8), 'RGBA').save(f'{out}/{key}.png', compress_level=1)
        return f'{key} {n} -> {SIZE} (accord {match:.2f})'

    with cf.ThreadPoolExecutor(8) as pool:
        jobs = {pool.submit(run, k): k for k in SPRITES}
        for f in cf.as_completed(jobs):
            print(jobs[f], str(f.exception() or f.result())[:120], flush=True)


if __name__ == '__main__':
    main()
