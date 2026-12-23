#!/bin/sh
# Ouvre l'app installée, en plein écran, directement au combat de la mission 1 (menus passés par le pilote auto), puis laisse la
# manette. Sauvegardes à part, dans build/partie-test : ne touche pas aux vraies.
cd "$(dirname "$0")/.."; pgrep -f 'MacOS/DMC3$' >/dev/null && { echo "déjà ouvert"; exit 1; }
B="$(python3 mac/tests/k.py 1 | tr ',' '\n' | grep -v missao | paste -sd, -)"
mkdir -p build/partie-test
open -n ~/Applications/DMC3.app --env DMC3_FULLSCREEN=1 --env DMC3_PAUSE_HIDDEN=1 --env DMC3_FAST_UNTIL=missao --env DMC3_SCRIPT_UNTIL=missao --env DMC3_INPUT_SCRIPT="$B" --env DMC3_SAVE_DIR="$PWD/build/partie-test"
