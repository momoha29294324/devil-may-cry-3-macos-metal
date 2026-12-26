#!/usr/bin/env python3
"""Textures HD du remaster (niveau 2), avec Nano Banana 3 sur Google Cloud (couleur en 4K, relief en 2K).

  generer.py <dossier des textures d'origine> <dossier de travail> [motif...]

Les originaux viennent de DMC3_DUMP_TEXTURES=1 (noms tex_<empreinte>_3d_f<format>_<l>x<h>.png). Chaque réponse payée est gardée
dans <travail>/brut et n'est jamais redemandée ; la dépense est notée dans <travail>/depenses.txt. Rien ici ne va dans git.
Besoin de numpy, pillow et scipy, et de gcloud connecté.
"""
import base64, concurrent.futures as cf, io, json, os, random, re, subprocess, sys, time, urllib.request, urllib.error
import numpy as np
from tramage import clean
from PIL import Image, ImageFilter

MODEL = 'gemini-nano-banana-3'
# très demandé (erreurs 429) : chaque refus passe au projet suivant. Ce modèle n'existe qu'en « global ».
# PROJETS_VERTEX : fichier {"projects": ["..."]} ; sans lui, le projet courant de gcloud
RELAY = os.path.expanduser(os.environ.get('PROJETS_VERTEX', ''))
SIZE = {'couleur': os.environ.get('COULEUR', '4K'), 'hauteur': '2K'}      # COULEUR=2K : deux fois moins cher, assez pour les personnages
PRICE = {k: {'2K': 0.052, '4K': 0.115}[v] for k, v in SIZE.items()}
PROMPT = {
    'couleur': (
        "This is a low-resolution texture map from a 3D scene (it is wrapped on geometry, so its layout must not change). "
        "Restore it as a high-resolution photographic texture. Keep every element at exactly the same position, size, orientation and colour: "
        "the result must line up pixel for pixel with the input when scaled down. Same overall brightness, same contrast, no added lighting, "
        "no new objects, no text changes, no border, no crop. The input is a tiny, heavily compressed texture: square blocks, stair-stepped edges, "
        "speckles and dither patterns are compression artefacts, not material. Remove them completely: edges become clean and continuous, "
        "surfaces become the real material they depict. Replace the blur with crisp fine material detail "
        "(wood grain, scratches, plaster grain, rust, metal wear, cloth weave, skin pores, leather creases). Flat empty areas stay flat."),
    'hauteur': (
        "Convert this texture into its height map (displacement map) for a physically based material. Greyscale only: white is raised, black is "
        "recessed, mid grey is the flat surface. Judge relief from the real material, not from its colour: gaps between planks, cracks, seams, "
        "engravings are dark; raised frames, rivets, ribs, folds are light; painted colours, stains and prints are flat. Keep fine grain and "
        "scratches as subtle relief. Every element stays at exactly the same position and size, pixel for pixel. No lighting, no shadows."),
}


# consignes propres à certaines textures. Pour en refaire une : la noter ici et retirer ses deux fichiers de <travail>/brut
NOTES = json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'consignes.json')))


def projets():
    if RELAY:
        return json.load(open(RELAY))['projects']
    return [subprocess.check_output(['gcloud', 'config', 'get-value', 'project'], text=True, stderr=subprocess.DEVNULL).strip()]


def token():
    return subprocess.check_output(['gcloud', 'auth', 'print-access-token'], text=True).strip()


def ask(kind, image, projects, auth, more='', instead=None):
    buffer = io.BytesIO()
    image.save(buffer, 'PNG')
    body = {'contents': [{'role': 'user', 'parts': [{'inlineData': {'mimeType': 'image/png', 'data': base64.b64encode(buffer.getvalue()).decode()}},
                                                    {'text': (instead or PROMPT[kind]) + more}]}],
            'generationConfig': {'responseModalities': ['IMAGE'], 'imageConfig': {'aspectRatio': '1:1', 'imageSize': SIZE[kind]}}}
    turn = random.randrange(len(projects))
    for attempt in range(40):
        project = projects[(turn + attempt) % len(projects)]
        url = f'https://aiplatform.googleapis.com/v1/projects/{project}/locations/global/publishers/google/models/{MODEL}:generateContent'
        request = urllib.request.Request(url, json.dumps(body).encode(), {'Authorization': 'Bearer ' + auth, 'Content-Type': 'application/json'})
        try:
            with urllib.request.urlopen(request, timeout=600) as r:
                answer = json.load(r)
            break
        except urllib.error.HTTPError as e:
            text = e.read().decode()[:300]
            print(f'   {project} : {e.code}', flush=True)
            if e.code not in (403, 404, 429, 500, 503) or attempt == 39:
                raise RuntimeError(f'{e.code} {text}')
            time.sleep((0.5 if (attempt + 1) % len(projects) else 6) * random.uniform(0.6, 1.4))
    for c in answer.get('candidates', []):
        for part in c.get('content', {}).get('parts', []):
            if 'inlineData' in part:
                return Image.open(io.BytesIO(base64.b64decode(part['inlineData']['data']))).convert('RGB')
    raise RuntimeError('pas d’image : ' + str([c.get('finishReason') for c in answer.get('candidates', [])]) + str(answer.get('promptFeedback', '')))


def wraps(a):
    """la texture se répète-t-elle ? (bord gauche dans la suite du bord droit, et haut / bas)"""
    f = a.astype(np.float32)
    def axis(m):
        inner = np.abs(np.diff(m, axis=1)).mean() + 0.5
        return np.abs(m[:, 0] - m[:, -1]).mean() < inner * 2.2
    return axis(f), axis(f.transpose(1, 0, 2))


def canvas(rgb, force=0):
    """image carrée envoyée au modèle : marge de 1/8 (continuation du motif s'il se répète, sinon bord prolongé)"""
    if force:
        rgb = (clean(rgb / 255, force) * 255 + 0.5).clip(0, 255).astype(np.uint8)
    h, w = rgb.shape[:2]
    side = max(w, h)
    m = side // 8
    wx, wy = wraps(rgb)
    padded = np.pad(rgb, ((0, 0), (m, m), (0, 0)), mode='wrap' if wx else 'edge')
    padded = np.pad(padded, ((m, m), (0, 0), (0, 0)), mode='wrap' if wy else 'edge')
    full = np.zeros((side + 2 * m, side + 2 * m, 3), np.uint8)
    full[:padded.shape[0], :padded.shape[1]] = padded
    # les blocs de compression et le tramage sont adoucis avant l'envoi : le modèle les prendrait pour de la matière
    big = Image.fromarray(full).filter(ImageFilter.MedianFilter(3)).resize((1024, 1024), Image.BICUBIC)
    return big.filter(ImageFilter.GaussianBlur(1024 / (side + 2 * m) * 0.45)), m, side


def main():
    source, work, patterns = sys.argv[1], sys.argv[2], sys.argv[3:]
    os.makedirs(work + '/brut', exist_ok=True)
    auth = token()
    projects = projets()
    jobs = []
    first = os.environ.get('DABORD', '').split(',')   # empreintes à faire en premier
    for name in sorted(os.listdir(source), key=lambda n: (not any(k and k in n for k in first), n)):
        m = re.match(r'tex_([0-9A-F]{16})_3d_f\d+_(\d+)x(\d+)\.png', name)
        if not m or (patterns and not any(p in name for p in patterns)):
            continue
        if m[1] not in NOTES['_sans_ia']:
            jobs.append((m[1], os.path.join(source, name)))

    def run(key, path):
        color, height = (f'{work}/brut/{key}_{k}.png' for k in ('couleur', 'hauteur'))
        done = []
        for kind, target in (('couleur', color), ('hauteur', height)):
            if os.path.exists(target):
                continue
            # le relief se lit sur la texture déjà refaite
            image = canvas(np.array(Image.open(path).convert('RGB')), NOTES['_nettoyer'].get(key, 0))[0] if kind == 'couleur' else Image.open(color).resize((1536, 1536), Image.LANCZOS)
            ask(kind, image, projects, auth, ' ' + NOTES.get(key, '') if kind == 'couleur' else '').save(target)
            with open(work + '/depenses.txt', 'a') as f:
                f.write(f'{PRICE[kind]}\n')
            done.append(kind)
        return ' et '.join(done) or 'déjà fait'

    with cf.ThreadPoolExecutor(int(os.environ.get('A_LA_FOIS', 8))) as pool:
        futures = {pool.submit(run, *j): j for j in jobs}
        for f in cf.as_completed(futures):
            print(futures[f][0], f.exception() or f.result(), flush=True)
    if os.path.exists(work + '/depenses.txt'):
        print('dépensé en tout : %.2f $' % sum(map(float, open(work + '/depenses.txt'))))


if __name__ == '__main__':
    main()
