// extraire <paquet> <sortie> : décode les textures sorties des fichiers du jeu avec le décodeur du jeu, pour retrouver l'empreinte exacte
// qu'il calculera. Paquet (extraire.py) : par texture, format Xenos, largeur, hauteur, taille, données. Écrit les PNG et une ligne par texture.
#import <AppKit/AppKit.h>
#include "xenos_texture.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>
int main(int argc, char** argv)
{
    FILE* f = fopen(argv[1], "rb");
    const int endian = argc > 3 ? atoi(argv[3]) : 1;
    uint32_t h[4];
    for (int n = 0; fread(h, 4, 4, f) == 4; n++)
        @autoreleasepool
        {
            std::vector<uint8_t> data(h[3] + 64);
            fread(data.data(), 1, h[3], f);
            renderer::Texture t{};
            t.format = h[0]; t.width = h[1]; t.height = h[2]; t.pitch = h[1]; t.tiled = false; t.endian = endian;
            t.swizzle = 0 | 1 << 3 | 2 << 6 | 3 << 9;
            std::vector<uint32_t> rgba;
            if (xenos::TextureBytes(t) > h[3] || !xenos::DecodeTexture(t, data.data(), rgba)) { printf("%d -\n", n); continue; }
            uint64_t hash = 1469598103934665603ull;
            for (uint32_t c : rgba) hash = (hash ^ c) * 1099511628211ull;
            printf("%d %016llX\n", n, (unsigned long long)hash);
            NSString* path = [NSString stringWithFormat:@"%s/tex_%016llX_3d_f%u_%ux%u.png", argv[2], (unsigned long long)hash, h[0], h[1], h[2]];
            if (!strcmp(argv[2], "-") || [NSFileManager.defaultManager fileExistsAtPath:path]) continue;
            uint8_t* planes[1] = { reinterpret_cast<uint8_t*>(rgba.data()) };
            NSBitmapImageRep* rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:planes pixelsWide:h[1] pixelsHigh:h[2] bitsPerSample:8 samplesPerPixel:4
                hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bitmapFormat:NSBitmapFormatAlphaNonpremultiplied bytesPerRow:h[1] * 4 bitsPerPixel:32];
            [[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:path atomically:YES];
        }
}
