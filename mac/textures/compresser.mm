// compresser <dossier des PNG> <dossier de sortie> : textures HD en ASTC 4x4 avec leurs réductions, format natif des puces Apple.
// Quatre fois moins de mémoire que le RGBA : sans cela, la lecture des textures seule fait perdre les 120 images/s.
// Fichier .hd : "DHD1", largeur, hauteur, niveaux (4 octets chacun), puis les blocs de chaque niveau à la suite.
// Le relief est enregistré à la moitié de la définition de la couleur.
#import <Foundation/Foundation.h>
#import <ImageIO/ImageIO.h>
#include <cmath>
#include <cstdio>
#include <vector>

struct Image { int w = 0, h = 0; std::vector<float> p; };   // RGBA, 0..1

static Image Load(NSString* path)
{
    Image out;
    CGImageSourceRef s = CGImageSourceCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:path], nullptr);
    CGImageRef i = s ? CGImageSourceCreateImageAtIndex(s, 0, nullptr) : nullptr;
    if (!i || CGImageGetBitsPerComponent(i) != 8 || CGImageGetBitsPerPixel(i) > 32) return out;   // 8 bits par couleur seulement
    out.w = int(CGImageGetWidth(i)), out.h = int(CGImageGetHeight(i));
    const size_t n = CGImageGetBitsPerPixel(i) / 8, row = CGImageGetBytesPerRow(i);
    CFDataRef d = CGDataProviderCopyData(CGImageGetDataProvider(i));
    const uint8_t* b = CFDataGetBytePtr(d);
    out.p.assign(size_t(out.w) * out.h * 4, 1);
    for (int y = 0; y < out.h; y++) for (int x = 0; x < out.w; x++) for (size_t c = 0; c < n; c++)
        out.p[(size_t(y) * out.w + x) * 4 + c] = b[y * row + x * n + c] / 255.0f;
    CFRelease(d); CGImageRelease(i); CFRelease(s);
    return out;
}

static Image Half(const Image& a, bool normals)
{
    Image o;
    o.w = std::max(1, a.w / 2), o.h = std::max(1, a.h / 2);
    o.p.resize(size_t(o.w) * o.h * 4);
    for (int y = 0; y < o.h; y++) for (int x = 0; x < o.w; x++)
    {
        float s[4] = {}, k = 0;
        for (int j = 0; j < 2; j++) for (int i = 0; i < 2; i++)
        {
            const float* q = &a.p[(size_t(std::min(y * 2 + j, a.h - 1)) * a.w + std::min(x * 2 + i, a.w - 1)) * 4];
            const float weight = normals ? 1 : q[3] + 1e-3f;   // un pixel transparent ne salit pas les couleurs voisines
            for (int c = 0; c < 3; c++) s[c] += q[c] * weight;
            s[3] += q[3]; k += weight;
        }
        for (int c = 0; c < 3; c++) o.p[(size_t(y) * o.w + x) * 4 + c] = s[c] / k;
        o.p[(size_t(y) * o.w + x) * 4 + 3] = s[3] / 4;
    }
    return o;
}

static NSData* Encode(const Image& a)
{
    std::vector<uint8_t> b(a.p.size());
    bool opaque = true;
    // macOS écrit les fichiers ASTC la dernière ligne en premier : on lui donne l'image retournée pour que la ligne 0 reste en haut
    for (int y = 0; y < a.h; y++) for (int x = 0; x < a.w * 4; x++)
        b[size_t(a.h - 1 - y) * a.w * 4 + x] = uint8_t(std::lround(std::min(1.0f, std::max(0.0f, a.p[size_t(y) * a.w * 4 + x])) * 255));
    for (size_t i = 3; i < b.size(); i += 4) opaque &= b[i] == 255;
    CFDataRef d = CFDataCreate(nullptr, b.data(), b.size());
    CGDataProviderRef provider = CGDataProviderCreateWithCFData(d);
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGImageRef image = CGImageCreate(a.w, a.h, 8, 32, a.w * 4, space, CGBitmapInfo(opaque ? kCGImageAlphaNoneSkipLast : kCGImageAlphaLast), provider, nullptr, false, kCGRenderingIntentDefault);
    NSMutableData* out = [NSMutableData data];
    CGImageDestinationRef t = CGImageDestinationCreateWithData((__bridge CFMutableDataRef)out, CFSTR("org.khronos.astc"), 1, nullptr);
    CGImageDestinationAddImage(t, image, (__bridge CFDictionaryRef)@{ (__bridge NSString*)kCGImagePropertyASTCBlockSize : (__bridge NSString*)kCGImagePropertyASTCBlockSize4x4 });
    const bool ok = CGImageDestinationFinalize(t);
    CFRelease(t); CGImageRelease(image); CGDataProviderRelease(provider); CGColorSpaceRelease(space); CFRelease(d);
    const size_t want = size_t((a.w + 3) / 4) * ((a.h + 3) / 4) * 16;
    if (!ok || out.length != want + 16) return nil;   // 16 octets d'en-tête
    return [out subdataWithRange:NSMakeRange(16, want)];
}

int main(int argc, char** argv)
{
    @autoreleasepool
    {
        if (argc < 3) return 1;
        NSString *from = @(argv[1]), *to = @(argv[2]);
        [NSFileManager.defaultManager createDirectoryAtPath:to withIntermediateDirectories:YES attributes:nil error:nil];
        NSArray<NSString*>* names = [[NSFileManager.defaultManager contentsOfDirectoryAtPath:from error:nil] filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"self endswith '.png'"]];
        __block int done = 0;
        dispatch_apply(names.count, dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^(size_t k) { @autoreleasepool {
            NSString* name = names[k];
            const bool relief = [name containsString:@"_relief"];
            NSString* target = [to stringByAppendingPathComponent:[name.stringByDeletingPathExtension stringByAppendingString:@".hd"]];
            Image a = Load([from stringByAppendingPathComponent:name]);
            if (!a.w) { fprintf(stderr, "illisible : %s\n", name.UTF8String); return; }
            if (relief) a = Half(a, true);
            NSMutableData* out = [NSMutableData data];
            uint32_t header[4] = { 0x31444844, uint32_t(a.w), uint32_t(a.h), 0 };
            [out appendBytes:header length:16];
            for (;;)
            {
                NSData* level = Encode(a);
                if (!level) { if (header[3] < 4) { fprintf(stderr, "échec : %s\n", name.UTF8String); return; } break; }
                [out appendData:level];
                header[3]++;
                if (a.w <= 4 || a.h <= 4) break;
                a = Half(a, relief);
            }
            [out replaceBytesInRange:NSMakeRange(0, 16) withBytes:header];
            [out writeToFile:target atomically:YES];
            __sync_fetch_and_add(&done, 1);
        } });
        printf("%d fichiers sur %lu\n", done, (unsigned long)names.count);
        return done == int(names.count) ? 0 : 1;
    }
}
