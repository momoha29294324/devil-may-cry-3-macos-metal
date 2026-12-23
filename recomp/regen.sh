#!/bin/sh
# régénère recomp/ppc à partir de x360/DMC3.xex
cd "$(dirname "$0")/.." && tools/XenonRecomp/build/XenonRecomp/XenonRecomp x360/DMC3_recomp.toml tools/XenonRecomp/XenonUtils/ppc_context.h > recomp/recomp_log.txt
grep -v Recompiling recomp/recomp_log.txt | sort | uniq -c | sort -rn | head -20
grep -l 'debugtrap' recomp/ppc/ppc_recomp.*.cpp | head
