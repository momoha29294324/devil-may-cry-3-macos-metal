#!/bin/sh
# compile et assemble build/DMC3.app
set -e
cd "$(dirname "$0")/.."
cmake --build build/mac --target DMC3 -j 9 > build/build.log 2>&1 || { grep -E 'error|Undefined|", ref' build/build.log | head -20; exit 1; }
A=build/DMC3.app/Contents; mkdir -p $A/MacOS
cp mac/Info.plist $A/Info.plist; cp build/mac/DMC3 $A/MacOS/DMC3
# icône dessinée par mac/icon.swift ; pour la remplacer, mettre une image carrée dans x360/icone.png (hors git)
if [ ! -f build/DMC3.icns ] || [ mac/icon.swift -nt build/DMC3.icns ] || [ x360/icone.png -nt build/DMC3.icns ]; then
  I=build/DMC3.iconset; rm -rf $I; mkdir -p $I
  swift mac/icon.swift build/icon.png $([ -f x360/icone.png ] && echo x360/icone.png)
  for n in 16 32 128 256 512; do
    sips -z $n $n build/icon.png --out $I/icon_${n}x$n.png >/dev/null; m=$((n * 2)); sips -z $m $m build/icon.png --out $I/icon_${n}x$n@2x.png >/dev/null
  done
  iconutil -c icns $I -o build/DMC3.icns
fi
mkdir -p $A/Resources; cp build/DMC3.icns $A/Resources/DMC3.icns; cp mac/boutons/manette.png $A/Resources/manette.png
python3 mac/bundle.py build/DMC3.app
codesign --force -s - build/DMC3.app 2>/dev/null; echo "ok: build/DMC3.app"
