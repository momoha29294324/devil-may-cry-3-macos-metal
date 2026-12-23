#!/bin/sh
# compresser.sh <dossier des PNG> [sortie] : textures HD au format lu par le jeu, par défaut build/textures-hd, que lisent les essais (mac/test.sh)
D=$(cd "$(dirname "$0")"; pwd); B="$D/../../build/compresser"
[ "$B" -nt "$D/compresser.mm" ] || clang++ -std=c++20 -O2 -fobjc-arc -w "$D/compresser.mm" -framework Foundation -framework ImageIO -framework CoreGraphics -o "$B" || exit 1
"$B" "$1" "${2:-$D/../../build/textures-hd}"
