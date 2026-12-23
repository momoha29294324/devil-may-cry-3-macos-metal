#!/bin/sh
# compression.sh <dossier des PNG> : vérifie toutes les textures installées contre leurs originaux (sens et couleurs)
cd "$(dirname "$0")/../.."; T="$PWD/build/textures-hd"; X=build/compression
[ $X -nt mac/tests/compression.mm ] || clang++ -std=c++20 -O2 -fobjc-arc -w mac/tests/compression.mm -framework Metal -framework AppKit -o $X || exit 1
ls "$1"/*.png | xargs -P 6 -I{} sh -c 'n=$(basename "$1" .png); r=$('$X' "$1" "$2/$n.hd") || echo "ÉCHEC $n $r"' _ {} "$T"; echo "$(ls "$1"/*.png | wc -l | tr -d ' ') textures vérifiées"
