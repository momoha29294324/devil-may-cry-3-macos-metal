#!/bin/sh
# test.sh <dossier> <secondes> <script d'entrées> <images à capturer> : partie automatique, son coupé, sauvegardes à part.
# Images : numéro, ou relatif à un événement (missao+300). DMC3_FAST_UNTIL=missao : avance rapide jusqu'au combat.
# Plusieurs essais peuvent tourner en même temps pour comparer des images, jamais pour mesurer la vitesse.
cd "$(dirname "$0")/.."; S="$1"; mkdir -p "$S"
DMC3_LOG_STDERR=1 DMC3_REPORT_DIR="$S" DMC3_AUDIO_DRIVER=${DRV:-dummy} DMC3_SAVE_DIR="$S/saves" DMC3_HD_TEXTURES="${DMC3_HD_TEXTURES:-$PWD/build/textures-hd}" DMC3_PIPELINE_CACHE="${DMC3_PIPELINE_CACHE:-$S/cache-metal}" DMC3_SCREENSHOT_DIR="$S" DMC3_SCREENSHOT="$4" DMC3_WATCHDOG=$2 DMC3_INPUT_SCRIPT="$3" build/DMC3.app/Contents/MacOS/DMC3 > /dev/null 2>&1
echo "exit $?"; cp "$(ls -d "$S"/rapports/20* | tail -1)/journal.txt" "$S/log.txt"; for f in "$S"/*.rgba; do [ -e "$f" ] || continue; python3 -I scripts/rgba_to_png.py "$f" "${f%.rgba}.png" >/dev/null && rm "$f"; done
grep -nE '\[crash\]|n.o traduz|falhou|\[input\]|error|erreur|ERROR|refus' "$S/log.txt" | sort -u -k2 | cut -c1-200 | head -30
