// compression <original.png> <fichier.hd> : décode le .hd avec le GPU et le compare au PNG (sens, couleurs, transparence). Sort en erreur
// sous 25 dB. Une image retournée tombe vers 10 dB.
#import <AppKit/AppKit.h>
#import <Metal/Metal.h>
#include <cmath>
#include <cstdio>
#include "../../runtime/hdtextures.mm"
int main(int argc, char** argv)
{
    @autoreleasepool
    {
        hdtextures::device = MTLCreateSystemDefaultDevice();
        id<MTLCommandQueue> q = [hdtextures::device newCommandQueue];
        id<MTLTexture> t = hdtextures::Load(@(argv[2]));
        NSBitmapImageRep* r = [NSBitmapImageRep imageRepWithData:[NSData dataWithContentsOfFile:@(argv[1])]];
        if (!t || !r) return 2;
        const size_t w = t.width, h = t.height, k = r.pixelsWide / w;
        MTLTextureDescriptor* d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm width:w height:h mipmapped:NO];
        d.usage = MTLTextureUsageShaderWrite;
        id<MTLTexture> o = [hdtextures::device newTextureWithDescriptor:d];
        id<MTLLibrary> l = [hdtextures::device newLibraryWithSource:@"#include <metal_stdlib>\nusing namespace metal; kernel void f(uint2 i [[thread_position_in_grid]], texture2d<float> a [[texture(0)]], texture2d<float, access::write> b [[texture(1)]]) { b.write(a.read(i), i); }" options:nil error:nil];
        id<MTLComputePipelineState> p = [hdtextures::device newComputePipelineStateWithFunction:[l newFunctionWithName:@"f"] error:nil];
        id<MTLCommandBuffer> c = [q commandBuffer];
        id<MTLComputeCommandEncoder> e = [c computeCommandEncoder];
        [e setComputePipelineState:p]; [e setTexture:t atIndex:0]; [e setTexture:o atIndex:1];
        [e dispatchThreads:MTLSizeMake(w, h, 1) threadsPerThreadgroup:MTLSizeMake(8, 8, 1)]; [e endEncoding]; [c commit]; [c waitUntilCompleted];
        std::vector<uint8_t> got(w * h * 4);
        [o getBytes:got.data() bytesPerRow:w * 4 fromRegion:MTLRegionMake2D(0, 0, w, h) mipmapLevel:0];
        const int n = int(r.bitsPerPixel / 8); double sum = 0;
        for (size_t y = 0; y < h; y++) for (size_t x = 0; x < w; x++) for (int s = 0; s < 3; s++)
        {
            double v = 0;
            for (size_t j = 0; j < k; j++) for (size_t i = 0; i < k; i++) v += r.bitmapData[(y * k + j) * r.bytesPerRow + (x * k + i) * n + s];
            const double g = v / (k * k) - got[(y * w + x) * 4 + s];
            sum += g * g;
        }
        if (argc > 3)
            for (size_t at : { w * (h / 3) + w / 3, w * (h / 2) + w / 2 })
            {
                const uint8_t* a = r.bitmapData + (at / w * k) * r.bytesPerRow + (at % w * k) * n;
                printf("original %d %d %d, lu %d %d %d (%d canaux, %ld bits)\n", a[0], a[1], a[2], got[at * 4], got[at * 4 + 1], got[at * 4 + 2], n, long(r.bitsPerPixel));
            }
        const double db = 10 * log10(255 * 255 / (sum / (w * h * 3) + 1e-9));
        printf("%.1f dB\n", db);
        return db < 25;
    }
}
