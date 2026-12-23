"""Copie dans l'app toutes les bibliothèques hors système (SDL3, FFmpeg et leurs dépendances) et corrige les chemins."""
import os, shutil, subprocess, sys
app = sys.argv[1]; exe = f'{app}/Contents/MacOS/DMC3'; fw = f'{app}/Contents/Frameworks'
shutil.rmtree(fw, ignore_errors=True); os.makedirs(fw)
run = lambda *a: subprocess.run(a, check=True, capture_output=True, text=True).stdout
def deps(f): return [l.split()[0] for l in run('otool', '-L', f).splitlines()[1:]]
def locate(d, origin):
    if d.startswith(('/usr/lib/', '/System/')): return None
    if d.startswith('/'): return d
    name = d.split('/', 1)[1]
    for base in (os.path.dirname(origin), '/opt/homebrew/lib'):
        if os.path.exists(f'{base}/{name}'): return f'{base}/{name}'
    raise SystemExit(f'introuvable : {d} (depuis {origin})')
done, todo = {}, [(exe, exe)]
while todo:
    target, origin = todo.pop()
    for d in deps(origin):
        src = locate(d, origin)
        if not src: continue
        name = os.path.basename(d)
        if os.path.realpath(src) == os.path.realpath(origin): continue
        if name not in done:
            shutil.copy(os.path.realpath(src), f'{fw}/{name}'); os.chmod(f'{fw}/{name}', 0o755)
            done[name] = 1; run('install_name_tool', '-id', f'@rpath/{name}', f'{fw}/{name}'); todo.append((f'{fw}/{name}', os.path.realpath(src)))
        run('install_name_tool', '-change', d, f'@executable_path/../Frameworks/{name}', target)
print(f'{len(done)} bibliothèques embarquées')
for n in done: run('codesign', '--force', '-s', '-', f'{fw}/{n}')
bad = [(f, d) for f in [exe] + [f'{fw}/{n}' for n in done] for d in deps(f)[(0 if f == exe else 1):] if 'homebrew' in d]
assert not bad, bad
