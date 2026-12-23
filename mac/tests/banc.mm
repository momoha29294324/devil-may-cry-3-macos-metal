#import <AppKit/AppKit.h>
#include "remaster.h"
#include <algorithm>
#include <cstdio>
#include <cstdlib>
namespace remaster { void PrintTimes(); }
int main(int argc, char** argv)
{
    @autoreleasepool
    {
        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        id<MTLCommandQueue> queue = [device newCommandQueue];
        remaster::Inputs in;
        if (argc < 3 || !remaster::Init(device) || !remaster::Load(argv[1], in)) return 1;
        in.debug = argc > 3 ? atoi(argv[3]) : 0;
        id<MTLTexture> source = in.color;
        const int w = int(source.width), h = int(source.height);
        MTLTextureDescriptor* d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm width:w height:h mipmapped:NO];
        d.usage = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite;
        in.color = [device newTextureWithDescriptor:d];
        // la scène est figée : aucun mouvement
        in.motion = [device newTextureWithDescriptor:[MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRG16Float width:w height:h mipmapped:NO]];
        double whole = 1e9;
        for (int i = 0; i < 90; i++)   // 60 images d'accumulation d'un bloc, puis 30 mesurées passe par passe
        {
            remaster::profile = i >= 60;
            id<MTLCommandBuffer> copy = [queue commandBuffer];
            id<MTLBlitCommandEncoder> b = [copy blitCommandEncoder];
            [b copyFromTexture:source toTexture:in.color];
            [b endEncoding];
            [copy commit];
            id<MTLCommandBuffer> c = [queue commandBuffer];
            remaster::Light(c, in);
            if (!in.debug) remaster::Grade(c, in.color, in.frame);
            [c commit];
            [c waitUntilCompleted];
            if (i > 30 && i < 60) whole = std::min(whole, (c.GPUEndTime - c.GPUStartTime) * 1000);
            in.frame++;
        }
        remaster::PrintTimes();
        printf("  d'un bloc    %.2f ms\n", whole);
        NSBitmapImageRep* rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:nullptr pixelsWide:w pixelsHigh:h bitsPerSample:8 samplesPerPixel:4
            hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:w * 4 bitsPerPixel:32];
        [in.color getBytes:rep.bitmapData bytesPerRow:w * 4 fromRegion:MTLRegionMake2D(0, 0, w, h) mipmapLevel:0];
        for (int i = 0; i < w * h; i++) rep.bitmapData[i * 4 + 3] = 255;
        [[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:@(argv[2]) atomically:YES];
    }
}
