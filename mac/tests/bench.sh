#!/bin/sh
# bench.sh <dossier> [réglages] : vitesse de plusieurs réglages dans une seule partie (un seul jeu ouvert !)
# réglage = scène:sortie:agrandir:générer, en multiples de 720p
cd "$(dirname "$0")/../.."
L="${2:-2:2:0:0,2:2:1:0,1.5:2.3625:1:0,1.5:2.3625:1:1,1.5:3:1:0,1.5:3:1:1,3:3:0:0,2:3:1:1}"; N=$(echo "$L" | tr ',' '\n' | wc -l)
DMC3_BENCH="$L" DMC3_FAST_UNTIL=missao mac/test.sh "$1" $((17 + N * 4)) "$(python3 mac/tests/k.py 1)" "$3" | grep -v input
grep -a '^\[banc\]\|\[metal\] GPU' "$1/log.txt" | sed -n '/banc/,$p' | cut -c1-150
