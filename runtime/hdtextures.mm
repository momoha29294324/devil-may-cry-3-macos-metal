#include "hdtextures.h"
#include "gpu.h"

#include <algorithm>
#include <cstdio>
#include <cstdlib>
#include <memory>
#include <string>
#include <unordered_map>
#include <vector>

namespace hdtextures
{
    namespace
    {
        id<MTLDevice> device;
        dispatch_queue_t loader;
        std::unordered_map<uint64_t, std::unique_ptr<Entry>> entries;
        std::string folder;

        // fichier .hd (mac/textures/compresser.mm) : ASTC 4x4, tous les niveaux à la suite
        id<MTLTexture> Load(NSString* path)
        {
            NSData* file = [NSData dataWithContentsOfFile:path options:NSDataReadingMappedIfSafe error:nil];
            const uint32_t* header = static_cast<const uint32_t*>(file.bytes);
            if (file.length < 16 || header[0] != 0x31444844)
                return nil;
            uint32_t w = header[1], h = header[2];
            const uint32_t levels = header[3];
            MTLTextureDescriptor* d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatASTC_4x4_LDR width:w height:h mipmapped:YES];
            d.mipmapLevelCount = levels;
            d.usage = MTLTextureUsageShaderRead;
            id<MTLTexture> t = [device newTextureWithDescriptor:d];
            size_t at = 16;
            for (uint32_t i = 0; t && i < levels; i++)
            {
                const size_t row = size_t((w + 3) / 4) * 16, bytes = row * ((h + 3) / 4);
                if (at + bytes > file.length)
                    return nil;
                [t replaceRegion:MTLRegionMake2D(0, 0, w, h) mipmapLevel:i withBytes:static_cast<const uint8_t*>(file.bytes) + at bytesPerRow:row];
                at += bytes;
                w = std::max(1u, w / 2);
                h = std::max(1u, h / 2);
            }
            return t;
        }
    }

    void Init(id<MTLDevice> d)
    {
        device = d;
        loader = dispatch_queue_create("textures HD", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_CONCURRENT, QOS_CLASS_UTILITY, 0));
        const char* own = getenv("DMC3_HD_TEXTURES");
        const char* home = getenv("DMC3_DISC");
        folder = own ? own : home ? std::string(home) + "/textures-hd" : "";
        NSArray<NSString*>* files = [NSFileManager.defaultManager contentsOfDirectoryAtPath:@(folder.c_str()) error:nil];
        for (NSString* name in files)
            if (name.length == 19 && [name.pathExtension isEqualToString:@"hd"])
                entries[strtoull(name.UTF8String, nullptr, 16)] = nullptr;
        if (!entries.empty())
            fprintf(stderr, "[textures] %zu textures HD dans %s\n", entries.size(), folder.c_str());
    }

    uint64_t Hash(const uint32_t* rgba, size_t count)
    {
        if (entries.empty())
            return 0;
        uint64_t hash = 1469598103934665603ull;
        for (size_t i = 0; i < count; i++)
            hash = (hash ^ rgba[i]) * 1099511628211ull;
        return hash;
    }

    id<MTLTexture> Entry::Color() const
    {
        constexpr uint64_t Step = 3;   // le jeu tourne à 60 images/s : 20 images animées par seconde, arrêtées avec lui en pause
        return frames.empty() ? color : frames[size_t(gpu::Stats().frame / Step % frames.size())];
    }

    const Entry* Find(uint64_t hash)
    {
        auto it = entries.find(hash);
        if (it == entries.end())
            return nullptr;
        if (!it->second)
        {
            it->second = std::make_unique<Entry>();
            Entry* e = it->second.get();
            dispatch_async(loader, ^{
                @autoreleasepool
                {
                    char name[40];
                    snprintf(name, sizeof(name), "/%016llX", (unsigned long long)hash);
                    const std::string base = folder + name;
                    e->color = Load(@((base + ".hd").c_str()));
                    e->relief = Load(@((base + "_relief.hd").c_str()));
                    for (int i = 0; e->color && i < 100; i++)
                    {
                        char part[16];
                        snprintf(part, sizeof(part), "_anim%02d.hd", i);
                        id<MTLTexture> frame = Load(@((base + part).c_str()));
                        if (!frame)
                            break;
                        e->frames.push_back(frame);
                    }
                    if (NSString* kind = [NSString stringWithContentsOfFile:@((base + ".aura").c_str()) encoding:NSUTF8StringEncoding error:nil])
                        e->aura = kind.intValue >= 1 && kind.intValue <= 3 ? kind.intValue : 1;
                    if (e->color)
                        e->ready.store(true, std::memory_order_release);
                    fprintf(stderr, "[textures] %s : %lux%lu%s, %zu images animées\n", name + 1, (unsigned long)e->color.width,
                        (unsigned long)e->color.height, e->relief ? ", relief" : "", e->frames.size());
                }
            });
        }
        return it->second.get();
    }
}
