#!/usr/bin/env python3
"""Envoi groupé à Nano Banana 3 (Vertex « batch », moitié prix, sans refus 429).

Toujours en 2K : une réponse de plus de 10 Mo est jetée par Google (« Request payload size exceeds the limit »), et une image 4K en fait jusqu'à 26.
Une texture par image, sauf les originaux de 256 et moins des décors : quatre par image. Relief : quatre par image.

  lot.py envoyer <plan.json> <tout> <travail> <nom du lot> [couleur|hauteur] [étages, ex. 1,2] [début de nom de fichier, ex. st00,m01]
  lot.py suivre  <travail>            état des lots, et range les réponses arrivées dans <travail>/brut
  lot.py total   <travail>            dépense réelle, d'après les jetons comptés par Google

Chaque texture n'est demandée qu'une fois. Plafond : PLAFOND dollars (55 par défaut), lots en cours compris ; au-delà, rien ne part.
"""
import base64, concurrent.futures as cf, io, json, os, re, shutil, subprocess, sys, urllib.error, urllib.parse, urllib.request
import numpy as np
from PIL import Image
from generer import MODEL, NOTES, PROMPT, canvas, token

PROJECT = os.environ.get('PROJET') or subprocess.check_output(['gcloud', 'config', 'get-value', 'project'], text=True, stderr=subprocess.DEVNULL).strip()
API = f'https://aiplatform.googleapis.com/v1/projects/{PROJECT}/locations/global/batchPredictionJobs'
GRID = ("This image is a 2 x 2 grid of FOUR INDEPENDENT texture maps, edge to edge, from a 3D game. Treat each quarter as its own picture: never blend, align or "
        "continue anything from one quarter into another, and keep the two dividing lines exactly at the middle. For each quarter: ")
SIZE, GUESS = {'couleur': '2K', 'hauteur': '2K'}, {'couleur': 0.034, 'hauteur': 0.034}
RATE = {'image': 15e-6, 'text': 3.75e-6, 'input': 0.75e-6}   # dollars par jeton, tarif groupé
FACE = (" If there is a human face, it is a stylised action-game character: keep exactly the same person, age, expression, eye shape, eyebrows and mouth; "
        "clean natural skin, no added stubble, freckles or wrinkles.")


def call(url, body=None):
    r = urllib.request.Request(url, json.dumps(body).encode() if body else None, {'Authorization': 'Bearer ' + token(), 'Content-Type': 'application/json'})
    try:
        return json.load(urllib.request.urlopen(r, timeout=60))
    except urllib.error.HTTPError as e:
        sys.exit(f'{e.code} {e.read().decode()[:500]}')


def gs(*a):
    return subprocess.run(['gcloud', 'storage', *a, '--project', PROJECT, '-q'], check=True, capture_output=True, text=True).stdout


def ledger(work):
    p = work + '/lots.json'
    return json.load(open(p)) if os.path.exists(p) else {}


def save(work, data):
    json.dump(data, open(work + '/lots.json.tmp', 'w'), indent=1)
    os.replace(work + '/lots.json.tmp', work + '/lots.json')


def spent(work):
    return sum(j.get('cost', j['guess']) for j in ledger(work).values())


def tile(job):
    folder, name, work, k, kind = job
    if kind == 'couleur':
        return canvas(np.array(Image.open(f'{folder}/{name}').convert('RGB')), 1.0)[0]
    return Image.open(f'{work}/brut/{k}_couleur.png').convert('RGB').resize((1024, 1024), Image.LANCZOS)


def send(plan, folder, work, name, kind='couleur', tiers='1,2,3', only=''):
    plan, lots = json.load(open(plan)), ledger(work)
    if name in lots:
        sys.exit('ce lot existe déjà')
    users = json.load(open(folder + '/liste.json'))
    asked = {k for j in lots.values() if j['kind'] == kind and j['state'] != 'échec' for g in j['groups'].values() for k in g}
    have = {n[:16] for n in os.listdir(work + '/brut') if n.endswith(f'_{kind}.png')}
    groups = []
    for t in tiers.split(','):
        keys = [k for k in plan['tiers'][t] if k not in asked and k not in have and (not only or any(u.startswith(tuple(only.split(','))) for u in users[k]))]
        if kind == 'hauteur':
            keys = [k for k in keys if os.path.exists(f'{work}/brut/{k}_couleur.png')]
        big = lambda k: kind == 'couleur' and (t == '1' or max(map(int, re.search(r'_(\d+)x(\d+)\.png', plan['files'][k]).groups())) > 256)
        groups += [[k] for k in keys if big(k)]
        keys = [k for k in keys if not big(k)]
        groups += [keys[i:i + 4] for i in range(0, len(keys), 4)]
    guess = len(groups) * GUESS[kind]
    limit = float(os.environ.get('PLAFOND', 55))
    print(f'{len(groups)} images, {sum(map(len, groups))} textures, environ {guess:.2f} $ ; déjà engagé {spent(work):.2f} $')
    if not groups or spent(work) + guess > limit:
        sys.exit('rien à envoyer' if not groups else f'plafond de {limit} $ dépassé : rien envoyé')
    os.makedirs(work + '/lots', exist_ok=True)
    path = f'{work}/lots/{name}.jsonl'
    with open(path, 'w') as f:
        with cf.ProcessPoolExecutor(6) as pool:
            ready = pool.map(tile, [(folder, plan['files'][k], work, k, kind) for g in groups for k in g], chunksize=4)
            sheets = [[next(ready) for _ in g] for g in groups]
        for i, (g, tiles) in enumerate(zip(groups, sheets)):
            if len(g) == 1:
                image, text = tiles[0], PROMPT[kind] + (FACE if kind == 'couleur' else '')
            else:
                image = Image.new('RGB', (2048, 2048))
                for q in range(4):   # planche incomplète : la dernière texture remplit les cases vides
                    image.paste(tiles[min(q, len(tiles) - 1)], (q % 2 * 1024, q // 2 * 1024))
                text = GRID + re.sub(r'^This is a low-resolution texture map.*?must not change\)\. ', '', PROMPT[kind])
            b = io.BytesIO()
            image.save(b, 'JPEG', quality=96, subsampling=0)
            f.write(json.dumps({'key': f'{name}-{i}', 'request': {
                'contents': [{'role': 'user', 'parts': [{'inlineData': {'mimeType': 'image/jpeg', 'data': base64.b64encode(b.getvalue()).decode()}}, {'text': text}]}],
                'generationConfig': {'responseModalities': ['IMAGE'], 'imageConfig': {'aspectRatio': '1:1', 'imageSize': SIZE[kind]}},
                'labels': {'lot': f'{name}-{i}'}}}) + '\n')
    bucket = open(work + '/lots/seau.txt').read().strip()
    gs('cp', path, f'{bucket}/{name}/entree.jsonl')
    job = call(API, {'displayName': name, 'model': f'publishers/google/models/{MODEL}',
                     'inputConfig': {'instancesFormat': 'jsonl', 'gcsSource': {'uris': [f'{bucket}/{name}/entree.jsonl']}},
                     'outputConfig': {'predictionsFormat': 'jsonl', 'gcsDestination': {'outputUriPrefix': f'{bucket}/{name}/sortie'}}})
    lots[name] = dict(job=job['name'], kind=kind, state='en cours', guess=guess, groups={f'{name}-{i}': g for i, g in enumerate(groups)}, bucket=bucket)
    save(work, lots)
    os.remove(path)
    print('envoyé :', job['name'].rsplit('/', 1)[-1], job.get('state'))


def collect(work, name, job):
    # par l'API et non par « gcloud storage cp », qui échoue ici sans le dire (gcloud-crc32c absent)
    os.makedirs(f'{work}/lots/{name}', exist_ok=True)
    bucket, auth = job['bucket'][5:], {'Authorization': 'Bearer ' + token()}
    root = f'https://storage.googleapis.com/storage/v1/b/{bucket}/o'
    listed = json.load(urllib.request.urlopen(urllib.request.Request(f'{root}?prefix={name}/sortie/', headers=auth), timeout=60)).get('items', [])
    for i, o in enumerate(x for x in listed if x['name'].endswith('.jsonl')):
        with urllib.request.urlopen(urllib.request.Request(f"{root}/{urllib.parse.quote(o['name'], safe='')}?alt=media", headers=auth), timeout=600) as r, open(f'{work}/lots/{name}/{i}.jsonl', 'wb') as f:
            shutil.copyfileobj(r, f)
    cost, good, failed, why = 0, 0, [], job.setdefault('pourquoi', {})
    for root, _, files in os.walk(f'{work}/lots/{name}'):
        for n in files:
            if not n.endswith('.jsonl'):
                continue
            for line in open(os.path.join(root, n)):
                a = json.loads(line)
                a.pop('request', None) if a.get('key') else None
                key = a.get('key') or a.get('request', {}).get('labels', {}).get('lot')
                use = (a.get('response') or {}).get('usageMetadata', {})
                images = sum(x['tokenCount'] for x in use.get('candidatesTokensDetails', []) if x.get('modality') == 'IMAGE')
                cost += images * RATE['image'] + (use.get('candidatesTokenCount', 0) - images + use.get('thoughtsTokenCount', 0)) * RATE['text'] + use.get('promptTokenCount', 0) * RATE['input']
                part = next((p['inlineData']['data'] for c in (a.get('response') or {}).get('candidates', []) for p in c.get('content', {}).get('parts', []) if 'inlineData' in p), None)
                if not part:
                    ended = [c.get('finishReason') for c in (a.get('response') or {}).get('candidates', [])]
                    why[key] = str((a.get('status') or {}).get('message') if isinstance(a.get('status'), dict) else a.get('status') or ended)[:160]
                    failed.append(key)
                    continue
                im = Image.open(io.BytesIO(base64.b64decode(part))).convert('RGB')
                g = job['groups'][key]
                w = im.width // 2
                for q, k in enumerate(g):
                    (im if len(g) == 1 and not (job['kind'] == 'hauteur') else im.crop((q % 2 * w, q // 2 * w, (q % 2 + 1) * w, (q // 2 + 1) * w))
                     ).save(f"{work}/brut/{k}_{job['kind']}.png", compress_level=1)
                    good += 1
    return cost, good, failed


def follow(work):
    lots = ledger(work)
    for name, j in lots.items():
        if j['state'] == 'en cours':
            s = call('https://aiplatform.googleapis.com/v1/' + j['job'])
            state = s['state']
            if state in ('JOB_STATE_SUCCEEDED', 'JOB_STATE_PARTIALLY_SUCCEEDED', 'JOB_STATE_CANCELLED', 'JOB_STATE_EXPIRED'):   # arrêté : ce qui est fini est livré
                j['cost'], good, j['failed'] = collect(work, name, j)
                for k in j['failed']:
                    j['groups'].pop(k, None)   # pourront être redemandées
                j['state'], j['images'] = 'reçu', len(j['groups'])
                print(f"{name} : {good} textures reçues, {len(j['failed'])} images manquées, {j['cost']:.2f} $")
            elif state == 'JOB_STATE_FAILED':
                j['state'], j['cost'] = 'échec', 0
                print(name, ':', state, str(s.get('error'))[:300])
            else:
                j['stats'] = {k: int(v) for k, v in s.get('completionStats', {}).items()}
                print(name, ':', state, j['stats'])
            save(work, lots)
    print('engagé en tout : %.2f $' % spent(work))


if __name__ == '__main__':
    {'envoyer': send, 'suivre': follow, 'total': lambda w: print('%.2f $' % spent(w))}[sys.argv[1]](*sys.argv[2:])
