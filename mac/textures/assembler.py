#!/usr/bin/env python3
"""Textures HD du remaster : des réponses de generer.py aux images finales. compresser.sh en fait ensuite les fichiers lus par le jeu.

  [PLAN=plan.json] assembler.py <dossier des originaux> <dossier de travail> <dossier de sortie> [motif...]

Couleurs et disposition restent celles du jeu : les grandes formes viennent de l'original, seul le détail fin vient de l'image refaite.
Si l'image refaite ne tombe pas en face de l'original, la texture est refusée (elle garde alors sa version d'origine).
"""
import concurrent.futures as cf, json, os, re, sys
import numpy as np
from PIL import Image
from scipy import ndimage as nd
from tramage import clean

LIMIT = 2048          # côté maximal d'une texture HD
Image.MAX_IMAGE_PIXELS = None
NOTES = json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'consignes.json')))


OLD = set(NOTES['_salle_1'])      # textures de la première salle


def load(path):
    return np.asarray(Image.open(path), np.float32) / 255


def resize(a, w, h):
    f = Image.LANCZOS
    if a.ndim == 2:
        return np.asarray(Image.fromarray(a).resize((w, h), f))
    return np.stack([np.asarray(Image.fromarray(a[..., c]).resize((w, h), f)) for c in range(a.shape[2])], -1)


def wraps(a):
    def axis(m):
        inner = np.abs(np.diff(m, axis=1)).mean() + 0.002
        return np.abs(m[:, 0] - m[:, -1]).mean() < inner * 2.2
    return axis(a), axis(a.transpose(1, 0, 2))


def blur(a, s, mode):
    return np.stack([nd.gaussian_filter(a[..., c], s, mode=mode) for c in range(a.shape[2])], -1)


def seam(a, wx, wy):
    """raccord exact d'une texture qui se répète : fondu avec elle-même décalée, sur 1/32 de chaque bord"""
    for axis, on in ((1, wx), (0, wy)):
        if not on:
            continue
        n = a.shape[axis]
        k = n // 32
        a = np.moveaxis(a, axis, 0).copy()
        gap = a[0] - a[-1]
        t = (np.linspace(0.5, 0, k) ** 1).reshape(-1, *([1] * (a.ndim - 1)))
        a[:k] -= gap * t
        a[-k:] += gap * t[::-1]
        a = np.moveaxis(a, 0, axis)
    return a


def build(source, work, out, name, key, origin, character):
    raw = load(os.path.join(source, name))
    rgb, alpha = raw[..., :3], raw[..., 3]
    h, w = rgb.shape[:2]
    side, m = max(w, h), max(w, h) // 8
    scale = min(4 if side <= 256 and origin != 'ancien' else 8, LIMIT // side)
    W, H = w * scale, h * scale
    wx, wy = wraps(rgb)
    mode = 'wrap' if wx and wy else 'nearest'
    if key in NOTES['_sans_ia']:
        soft = resize(blur(clean(rgb, NOTES['_sans_ia'][key]), NOTES['_sans_ia'][key], mode), W, H)
        a = np.asarray(Image.fromarray(alpha).resize((W, H), Image.BICUBIC))
        rng = np.random.default_rng(1).random((H, W, 1)) - 0.5      # un soupçon de bruit : pas de marches dans le dégradé
        Image.fromarray((np.dstack([soft, a]) * 255 + 0.5 + np.dstack([rng.repeat(3, -1), rng * 0])).clip(0, 255).astype(np.uint8), 'RGBA').save(f'{out}/{key}.png', compress_level=1)
        for old in (f'{out}/{key}_relief.png',):
            if os.path.exists(old):
                os.remove(old)
        return f'{key} lissée sans IA'
    origin = key if origin == 'ancien' else origin
    force = NOTES['_nettoyer'].get(key, 0 if work_old(work, key) else 1.0)
    if force:
        rgb = clean(rgb, force, mode)

    def crop(kind):
        im = Image.open(f'{work}/brut/{origin}_{kind}.png').convert('RGB')
        u = im.width / (side + 2 * m)
        return np.asarray(im.resize((W, H), Image.LANCZOS, box=(m * u, m * u, (m + w) * u, (m + h) * u)), np.float32) / 255

    hd, base = crop('couleur'), resize(rgb, W, H)
    # tombe-t-elle en face ? corrélation des formes moyennes, avec un petit décalage possible
    small = lambda a: nd.gaussian_filter(np.asarray(Image.fromarray(a.mean(-1)).resize((w, h), Image.BOX)), 1.2)
    a, b = small(hd), small(rgb)
    ya, yb = a - nd.gaussian_filter(a, 8), b - nd.gaussian_filter(b, 8)
    best = max((float((np.roll(ya, (dy, dx), (0, 1)) * yb).sum() / np.sqrt((ya ** 2).sum() * (yb ** 2).sum() + 1e-9)), dx, dy)
               for dx in range(-2, 3) for dy in range(-2, 3))
    if best[0] < 0.55:
        return f'{key} refusée : ne correspond pas ({best[0]:.2f})'
    if best[1] or best[2]:
        hd = np.roll(hd, (best[2] * scale, best[1] * scale), (0, 1))
    s = scale * NOTES['_formes'].get(key, 1.5 if character else 4.0 if force else 2.2)     # tramage : même les formes moyennes viennent de l'image refaite
    grain = NOTES['_grain'].get(key, 1)
    if grain < 1:
        soft = blur(hd, scale * 0.9, mode)
        hd = soft + (hd - soft) * grain
    fused = np.clip(hd + blur(base, s, mode) - blur(hd, s, mode), 0, 1)
    kept = np.zeros((H, W), np.float32)
    for x0, y0, x1, y1 in NOTES['_garder'].get(key, []):
        kept[round(y0 * H):round(y1 * H), round(x0 * W):round(x1 * W)] = 1
    if kept.any():
        own = np.clip(blur(resize(clean(rgb, 1.0, mode), W, H), scale * 0.5, mode), 0, 1)
        fused = own * kept[..., None] + fused * (1 - kept[..., None])
    fused = seam(fused, wx, wy)
    result = np.empty((H, W, 4), np.float32)
    result[..., :3] = fused
    if alpha.min() < 1:
        # contour net sans l'escalier d'origine
        soft = nd.gaussian_filter(np.asarray(Image.fromarray(alpha).resize((W, H), Image.BICUBIC)), scale * 0.35)
        hard = np.mean((alpha < 0.05) | (alpha > 0.95)) > 0.9
        result[..., 3] = np.clip((soft - 0.5) * 3 + 0.5, 0, 1) if hard else np.clip(soft, 0, 1)
    else:
        result[..., 3] = 1
    Image.fromarray((result * 255 + 0.5).astype(np.uint8), 'RGBA').save(f'{out}/{key}.png', compress_level=1)

    painted = os.path.exists(f'{work}/brut/{origin}_hauteur.png')
    if painted or not character:
        if painted:
            z = crop('hauteur').mean(-1)
            if best[1] or best[2]:
                z = np.roll(z, (best[2] * scale, best[1] * scale), (0, 1))
        else:
            # relief sans IA : les creux d'une surface usée sont sombres. Les grandes taches de couleur ne comptent pas, ni les fortes différences
            tone = fused.mean(-1)
            tone = tone / (nd.gaussian_filter(tone, scale * 8, mode=mode) + 0.08)
            z = 0.5 + 0.16 * np.tanh(1.6 * (tone - nd.gaussian_filter(tone, scale * 6, mode=mode)))
        z = seam(z, wx, wy)
        # le grain fin (crépi, tissu) fait scintiller la lumière : il est adouci, les vraies formes restent
        soft = nd.gaussian_filter(z, scale * 0.45, mode=mode)
        z = soft + (nd.gaussian_filter(z, 0.8, mode=mode) - soft) * 0.45
        wide = nd.gaussian_filter(z, scale * 5, mode=mode)
        gx, gy = (nd.sobel(z, axis=k, mode=mode) / 8 for k in (1, 0))
        # pente en texels de l'original : la même force quelle que soit la définition
        strength = scale * 2.6 * grain
        gx, gy = gx * (1 - kept), gy * (1 - kept)
        n = np.stack([-gx * strength, -gy * strength, np.ones_like(z)], -1)
        n /= np.linalg.norm(n, axis=-1, keepdims=True)
        # creux et zones sombres plus mats, parties hautes plus polies
        light = fused.mean(-1)
        rough = np.clip(0.52 - 1.1 * (z - wide) - 0.25 * (light - nd.gaussian_filter(light, scale * 5, mode=mode)) + 0.9 * np.hypot(gx, gy), 0.25, 0.95)
        relief = np.stack([n[..., 0] * 0.5 + 0.5, n[..., 1] * 0.5 + 0.5, rough], -1)
        relief = Image.fromarray((relief * 255 + 0.5).astype(np.uint8), 'RGB')
        if not work_old(work, key):
            relief = relief.resize((W // 2, H // 2), Image.BOX)      # quatre fois moins lourd sur le disque, invisible en jeu
        relief.save(f'{out}/{key}_relief.png', compress_level=1)
    return f'{key} {w}x{h} -> {W}x{H} (accord {best[0]:.2f}{", décalée" if best[1] or best[2] else ""}{", se répète" if wx or wy else ""})'


def work_old(work, key):
    """textures de la première salle, réglées une par une : rien ne doit y changer"""
    return key in OLD


def main():
    source, work, out, patterns = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4:]
    os.makedirs(out, exist_ok=True)
    jobs = []
    plan = json.load(open(os.environ['PLAN'])) if 'PLAN' in os.environ else {'copies': {}, 'tiers': {'1': []}}
    first = set(plan['tiers']['1'])
    for name in sorted(os.listdir(source)):
        m = re.match(r'tex_([0-9A-F]{16})_3d_', name)
        if not m or (patterns and not any(p in name for p in patterns)):
            continue
        origin = plan['copies'].get(m[1], m[1])      # une copie se sert de l'image refaite pour sa jumelle
        if os.path.exists(f'{work}/brut/{origin}_couleur.png') and (not plan['copies'] or m[1] not in OLD):
            jobs.append((source, work, out, name, m[1], 'ancien' if m[1] in OLD else origin, origin in first))
    with cf.ProcessPoolExecutor(5) as pool:
        for f in [pool.submit(build, *j) for j in jobs]:
            print(f.exception() or f.result(), flush=True)


if __name__ == '__main__':
    main()
