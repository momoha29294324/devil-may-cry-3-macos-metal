#!/bin/sh
# banc.sh <image.scene> <sortie.png> [vue] : rejoue une image enregistrée (DMC3_REMASTER_DUMP) dans les effets du remaster, sans le jeu.
# Écrit l'image finale et le temps de chaque passe.
cd "$(dirname "$0")/../.."; B=build/banc
if [ ! -f $B ] || [ -n "$(find runtime/remaster* mac/tests/banc.mm -newer $B)" ]; then
  clang++ -std=c++20 -O2 -fobjc-arc -w -I runtime mac/tests/banc.mm runtime/remaster.mm -framework Metal -framework Foundation -framework AppKit -o $B || exit 1
fi
$B "$@"
