#!/bin/sh
# shaders.sh : compile les shaders du remaster hors du jeu (moins d'une seconde)
cd "$(dirname "$0")/../.."; T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
cat > "$T/t.mm" <<'M'
#import <Metal/Metal.h>
#include <cstdio>
#include "remaster_shaders.h"
int main() { @autoreleasepool { id<MTLDevice> d = MTLCreateSystemDefaultDevice(); NSError* e = nil; MTLCompileOptions* o = [MTLCompileOptions new];
  o.languageVersion = MTLLanguageVersion3_1; id<MTLLibrary> l = [d newLibraryWithSource:@(RemasterSource) options:o error:&e];
  if (e) fprintf(stderr, "%s\n", e.localizedDescription.UTF8String); if (!l) return 1;
  for (NSString* n in l.functionNames) { e = nil; if (![d newComputePipelineStateWithFunction:[l newFunctionWithName:n] error:&e]) { fprintf(stderr, "%s : %s\n", n.UTF8String, e.localizedDescription.UTF8String); return 1; } }
  printf("shaders : %lu fonctions, ok\n", (unsigned long)l.functionNames.count); } return 0; }
M
clang++ -std=c++20 -fobjc-arc -I runtime "$T/t.mm" -framework Metal -framework Foundation -o "$T/t" && "$T/t"
