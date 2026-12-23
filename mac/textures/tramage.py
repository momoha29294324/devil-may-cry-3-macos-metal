"""Enlève le tramage et les blocs de la PS2 (palettes de 16 ou 256 couleurs) sans manger les contours."""
import numpy as np
from scipy import ndimage as nd


def clean(rgb, force=1.0, mode='nearest'):
    """rgb en 0..1, à la taille d'origine. Filtre bilatéral guidé par une image déjà adoucie, répété : les points isolés
    partent, les vrais contours (plus larges qu'un texel) restent."""
    a = np.asarray(rgb, np.float32)
    guide = np.stack([nd.median_filter(a[..., c], 3, mode=mode) for c in range(3)], -1)
    guide = np.stack([nd.gaussian_filter(guide[..., c], 0.6 * force, mode=mode) for c in range(3)], -1)
    h, w = a.shape[:2]
    pad = lambda m: np.pad(m, ((3, 3), (3, 3), (0, 0)), 'wrap' if mode == 'wrap' else 'edge')
    source = pad(a)
    for _ in range(3):
        around = pad(guide)
        total = np.zeros((h, w), np.float32)
        out = np.zeros_like(a)
        for dy in range(-3, 4):
            for dx in range(-3, 4):
                near = np.exp(-(dx * dx + dy * dy) / (2 * (1.5 * force) ** 2))
                at = np.s_[3 - dy:3 - dy + h, 3 - dx:3 - dx + w]
                weight = near * np.exp(-((around[at] - guide) ** 2).sum(-1) / (2 * 0.09 ** 2))
                out += source[at] * weight[..., None]
                total += weight
        guide = out / total[..., None]
    return guide
