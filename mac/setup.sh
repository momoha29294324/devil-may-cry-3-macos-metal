#!/bin/sh
# Prépare tout depuis un dépôt propre. Usage : mac/setup.sh [dossier contenant DMC3.xex et Media/]
# Prérequis Homebrew : cmake ninja sdl3 ffmpeg
set -e
cd "$(dirname "$0")/.."
GAME="${1:-$HOME/Library/Application Support/DMC3}"
[ -r "$GAME/DMC3.xex" ] || { echo "DMC3.xex introuvable dans : $GAME"; exit 1; }
ln -sfn "$GAME/DMC3.xex" x360/DMC3.xex; ln -sfn "$GAME/Media" x360/Media
[ -e x360/DMC3.pe ] || python3 -I scripts/xex_extract.py x360/DMC3.xex x360/DMC3.pe
if [ ! -d tools/XenonRecomp ]; then
    git clone -q https://github.com/hedge-dev/XenonRecomp.git tools/XenonRecomp
    git -C tools/XenonRecomp checkout -q ddd128bcca99fe8bfbb99bea583c972351fa6ace
    git -C tools/XenonRecomp submodule update -q --init --recursive
    git -C tools/XenonRecomp apply ../../mac/patches/xenonrecomp-dmc3.patch
fi
F=tools/SDL3-3.4.18/src/render/SDL_render_debug_font.h
[ -e $F ] || { mkdir -p "$(dirname $F)"; curl -fsSL https://raw.githubusercontent.com/libsdl-org/SDL/release-3.4.18/src/render/SDL_render_debug_font.h -o $F; }
cmake -S tools/XenonRecomp -B tools/XenonRecomp/build -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_POLICY_VERSION_MINIMUM=3.5 >/dev/null 2>&1
cmake --build tools/XenonRecomp/build --target XenonRecomp XenonAnalyse >/dev/null
mkdir -p recomp/ppc && recomp/regen.sh
cmake -S mac -B build/mac -G Ninja -DCMAKE_BUILD_TYPE=None -DCMAKE_PREFIX_PATH=/opt/homebrew >/dev/null
mac/build.sh
