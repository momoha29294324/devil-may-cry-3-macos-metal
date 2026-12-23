#!/usr/bin/env python3
"""Sort toutes les textures 3D du jeu (décors, personnages, ennemis) de Media/DMC3-0.zip, sans lancer de partie.

  extraire.py <dossier de sortie> [DMC3-0.zip]

Écrit les PNG (mêmes noms et empreintes que DMC3_DUMP_TEXTURES) et liste.json : pour chaque texture, les fichiers du jeu qui s'en servent.
Format : en-tête de type PS3 GTF, données linéaires (voir HEADER). L'interface (id*) est laissée de côté.
"""
import collections, hashlib, json, os, re, struct, subprocess, sys, zipfile

FORMATS = {0x86: 18, 0x87: 19, 0x88: 20, 0x85: 6}


# en-tête d'une texture, où qu'elle soit rangée : format, niveaux, 2D, pas un cube, ordre des couleurs habituel
HEADER = re.compile(rb'\0\0\0\0[\x85-\x88][\x01-\x0d]\x02\x00\x00\x00\xaa\xe4', re.S)


def textures(d):
    for m in HEADER.finditer(d):
        t = m.start()
        w, h = struct.unpack_from('>HH', d, t + 12)
        size = struct.unpack_from('>I', d, t + 0x24)[0]
        if 0 < w <= 4096 and 0 < h <= 4096 and 0 < size <= len(d) - t - 0x54:
            yield d[t:t + 0x54 + size]


def main():
    out = sys.argv[1]
    source = sys.argv[2] if len(sys.argv) > 2 else os.path.expanduser('~/Library/Application Support/DMC3/Media/DMC3-0.zip')
    here = os.path.dirname(os.path.abspath(__file__))
    root = os.path.join(here, '..', '..')
    tool = os.path.join(root, 'build', 'extraire')
    parts = [os.path.join(here, 'extraire.mm'), os.path.join(root, 'runtime', 'xenos_texture.cpp')]
    if not os.path.exists(tool) or any(os.path.getmtime(p) > os.path.getmtime(tool) for p in parts):
        subprocess.check_call(['clang++', '-std=c++20', '-O2', '-fobjc-arc', '-w', '-I', os.path.join(root, 'runtime'), *parts, '-framework', 'AppKit', '-o', tool])
    os.makedirs(out, exist_ok=True)
    seen, users = {}, collections.defaultdict(set)
    archive = zipfile.ZipFile(source)
    with open(out + '/paquet.bin', 'wb') as pack:
        for info in archive.infolist():
            name = info.filename.rsplit('/', 1)[-1]
            if name.startswith('id'):
                continue
            data = archive.read(info)
            for t in textures(data):
                w, h = struct.unpack_from('>HH', t, 12)
                body = t[0x54:0x54 + struct.unpack_from('>I', t, 0x24)[0]]
                k = hashlib.md5(struct.pack('>3H', t[4], w, h) + body).digest()
                if k not in seen:
                    seen[k] = len(seen)
                    pack.write(struct.pack('<4I', FORMATS[t[4]], w, h, len(body)) + body)
                users[seen[k]].add(name.rsplit('.', 1)[0])
    lines = subprocess.check_output([tool, out + '/paquet.bin', out, '0'], text=True).split('\n')
    result = {}
    for line in filter(None, lines):
        n, key = line.split()
        if key != '-':
            result.setdefault(key, set()).update(users[int(n)])
    os.remove(out + '/paquet.bin')
    json.dump({k: sorted(v) for k, v in sorted(result.items())}, open(out + '/liste.json', 'w'), indent=0)
    print(f'{len(result)} textures dans {out}')


if __name__ == '__main__':
    main()
