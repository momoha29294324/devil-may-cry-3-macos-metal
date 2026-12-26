// Effets du remaster : préparation des textures de travail et enchaînement des passes (shaders dans remaster_shaders.h).
#include "remaster.h"
#include "remaster_shaders.h"

#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <algorithm>
#include <map>
#include <simd/simd.h>
#include <string>
#include <vector>

namespace remaster
{
    namespace
    {
        struct Frame
        {
            simd_float4 kx, ky, kw, k0;
            simd_float4x4 clip;
            simd_float2 size, texel, jitter;
            float a, b;
            uint32_t frame, reset, debug, material, samples, parts, aura, hits;
            float power, white, pad[2];
        };

        id<MTLDevice> device;
        id<MTLComputePipelineState> prepare, occlusion, reflection, accumulate, steady, gather, smoke, aura, impact, compose, grade;
        struct Work
        {
            uint32_t width = 0, height = 0;
            id<MTLTexture> distance[2], normal, color, sparse[3], full[2], towards[2], light[2], mirror[2], smoke[2];
        } work;
        uint64_t lastFrame = 0;

        // Structures d'accélération. Construire coûte bien plus que lancer les rayons (1,25 ms contre 0,25 pour toute la salle) : le
        // décor n'est construit que quand il change, seuls les personnages et objets mobiles le sont à chaque image.
        struct Structure
        {
            id<MTLAccelerationStructure> structure;
            id<MTLBuffer> scratch;
            size_t size = 0;
        } fixedPart, movingPart;
        uint64_t fixedVersion = 0;
        id<MTLComputePipelineState> trace;

        bool Build(id<MTLCommandBuffer> commands, const RayPart& r, Structure& to, bool often)
        {
            MTLAccelerationStructureTriangleGeometryDescriptor* g = [MTLAccelerationStructureTriangleGeometryDescriptor descriptor];
            g.vertexBuffer = r.points;
            g.vertexBufferOffset = r.pointsOffset;
            g.vertexFormat = MTLAttributeFormatFloat3;
            g.vertexStride = 12;
            g.indexBuffer = r.indices;
            g.indexBufferOffset = r.indicesOffset;
            g.indexType = MTLIndexTypeUInt32;
            g.triangleCount = r.triangleCount;
            g.opaque = YES;
            MTLPrimitiveAccelerationStructureDescriptor* d = [MTLPrimitiveAccelerationStructureDescriptor descriptor];
            d.geometryDescriptors = @[ g ];
            d.usage = often ? MTLAccelerationStructureUsagePreferFastBuild : MTLAccelerationStructureUsageNone;
            const MTLAccelerationStructureSizes s = [device accelerationStructureSizesWithDescriptor:d];
            if (!to.structure || to.size < s.accelerationStructureSize || to.scratch.length < s.buildScratchBufferSize)
            {
                to.size = s.accelerationStructureSize * 3 / 2;
                to.structure = [device newAccelerationStructureWithSize:to.size];
                to.scratch = [device newBufferWithLength:s.buildScratchBufferSize * 3 / 2 options:MTLResourceStorageModePrivate];
            }
            if (!to.structure || !to.scratch)
            {
                to = {};
                return false;
            }
            id<MTLAccelerationStructureCommandEncoder> e = [commands accelerationStructureCommandEncoder];
            [e buildAccelerationStructure:to.structure descriptor:d scratchBuffer:to.scratch scratchBufferOffset:0];
            [e endEncoding];
            return true;
        }

        // vrai si au moins une partie est utilisable ; parts : 1 décor, 2 mobile
        bool BuildRays(id<MTLCommandBuffer> commands, const Rays& r, uint32_t& parts)
        {
            parts = 0;
            if (r.fixed.Valid())
            {
                if (fixedVersion != r.fixedVersion || !fixedPart.structure)
                    fixedVersion = Build(commands, r.fixed, fixedPart, false) ? r.fixedVersion : 0;
                parts |= fixedVersion ? 1 : 0;
            }
            if (r.moving.Valid() && Build(commands, r.moving, movingPart, true))
                parts |= 2;
            return parts != 0;
        }

        int index = 0;

        id<MTLTexture> Make(MTLPixelFormat format, uint32_t w, uint32_t h, bool mips = false)
        {
            MTLTextureDescriptor* d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:format width:w height:h mipmapped:mips];
            d.usage = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite;
            d.storageMode = MTLStorageModePrivate;
            return [device newTextureWithDescriptor:d];
        }

        void Resize(uint32_t w, uint32_t h)
        {
            if (work.width == w && work.height == h)
                return;
            work = {};
            work.width = w;
            work.height = h;
            for (int i = 0; i < 2; i++)
            {
                work.distance[i] = Make(MTLPixelFormatR32Float, w, h);
                work.light[i] = Make(MTLPixelFormatRGBA16Float, w, h);
                work.mirror[i] = Make(MTLPixelFormatRGBA16Float, w, h);
                work.smoke[i] = Make(MTLPixelFormatRGBA16Float, w, h);
            }
            work.normal = Make(MTLPixelFormatRGBA8Snorm, w, h);
            work.color = Make(MTLPixelFormatRGBA16Float, w, h, true);
            work.sparse[2] = Make(MTLPixelFormatRGBA16Float, (w + 1) / 2, (h + 1) / 2);
            for (int i = 0; i < 2; i++)
            {
                work.towards[i] = Make(MTLPixelFormatRGBA16Float, (w + 1) / 2, (h + 1) / 2);
                work.sparse[i] = Make(MTLPixelFormatRGBA16Float, (w + 1) / 2, (h + 1) / 2);
                work.full[i] = Make(MTLPixelFormatRGBA16Float, w, h);
            }
            lastFrame = 0;
        }

        // monde = kx X + ky Y + kw W + k0, depuis les lignes x, y, w de la matrice
        bool Invert(const Camera& c, Frame& f)
        {
            const float(*m)[4] = c.m;
            simd_double3x3 forward;   // colonnes : effet de x, y, z du monde sur (X, Y, W)
            for (int i = 0; i < 3; i++)
                forward.columns[i] = simd_make_double3(m[i][0], m[i][1], m[i][3]);
            if (std::abs(simd_determinant(forward)) < 1e-9)
                return false;
            const simd_double3x3 k = simd_inverse(forward);
            const simd_double3 origin = -simd_mul(k, simd_make_double3(m[3][0], m[3][1], m[3][3]));
            auto four = [](simd_double3 v) { return simd_make_float4(float(v.x), float(v.y), float(v.z), 0); };
            f.kx = four(k.columns[0]);
            f.ky = four(k.columns[1]);
            f.kw = four(k.columns[2]);
            f.k0 = four(origin);
            for (int i = 0; i < 4; i++)
                f.clip.columns[i] = simd_make_float4(m[i][0], m[i][1], m[i][2], m[i][3]);
            // z = a W + b
            const double ww = double(m[0][3]) * m[0][3] + double(m[1][3]) * m[1][3] + double(m[2][3]) * m[2][3];
            f.a = float((double(m[0][2]) * m[0][3] + double(m[1][2]) * m[1][3] + double(m[2][2]) * m[2][3]) / ww);
            f.b = m[3][2] - f.a * m[3][3];
            return f.b > 0;
        }

        std::map<std::string, std::vector<double>> times;

        // les passes d'une image : un seul encodeur, ou un envoi par passe pour les mesurer
        struct Passes
        {
            id<MTLCommandBuffer> commands;
            const void* constants;
            size_t size;
            id<MTLComputeCommandEncoder> e = nil;
            const void* more = nullptr;   // second bloc de données, à l'emplacement 2
            size_t moreSize = 0;

            id<MTLComputeCommandEncoder> Encoder()
            {
                if (!e)
                {
                    e = [commands computeCommandEncoder];
                    [e setBytes:constants length:size atIndex:0];
                    if (more)
                        [e setBytes:more length:moreSize atIndex:2];
                }
                return e;
            }
            void End()
            {
                if (e)
                    [e endEncoding];
                e = nil;
            }
            void Measured(id<MTLComputePipelineState> p, id<MTLCommandBuffer> c)
            {
                [c commit];
                [c waitUntilCompleted];
                times[p.label.UTF8String].push_back((c.GPUEndTime - c.GPUStartTime) * 1000);
            }
        };

        void Run(Passes& passes, id<MTLComputePipelineState> p, std::initializer_list<id<MTLTexture>> textures, uint32_t w, uint32_t h, int parameter = 0)
        {
            Passes own{ profile ? [passes.commands.commandQueue commandBuffer] : passes.commands, passes.constants, passes.size, nil, passes.more, passes.moreSize };
            id<MTLComputeCommandEncoder> e = profile ? own.Encoder() : passes.Encoder();
            [e setBytes:&parameter length:4 atIndex:1];
            [e setComputePipelineState:p];
            NSUInteger i = 0;
            for (id<MTLTexture> t : textures)
                [e setTexture:t atIndex:i++];
            [e dispatchThreads:MTLSizeMake(w, h, 1) threadsPerThreadgroup:MTLSizeMake(8, 8, 1)];
            if (profile)
            {
                own.End();
                own.Measured(p, own.commands);
            }
        }

        struct Header { uint32_t width, height, material; Camera camera, previous; float jitterX, jitterY; uint64_t frame; };
    }

    bool profile = false;

    void PrintTimes()
    {
        double total = 0;
        for (auto& [name, t] : times)
        {
            std::sort(t.begin(), t.end());
            total += t[t.size() / 2];
            printf("  %-12s %.2f ms\n", name.c_str(), t[t.size() / 2]);
        }
        printf("  total        %.2f ms\n", total);
        times.clear();
    }

    void Dump(id<MTLCommandQueue> queue, const Inputs& in, const char* path)
    {
        const uint32_t w = uint32_t(in.color.width), h = uint32_t(in.color.height);
        id<MTLBuffer> b = [device newBufferWithLength:size_t(w) * h * (in.material ? 16 : 12) options:MTLResourceStorageModeShared];
        id<MTLCommandBuffer> c = [queue commandBuffer];
        id<MTLBlitCommandEncoder> e = [c blitCommandEncoder];
        int k = 0;
        for (id<MTLTexture> t : { in.color, in.depth, in.motion, in.material })
            if (t)
            [e copyFromTexture:t sourceSlice:0 sourceLevel:0 sourceOrigin:MTLOriginMake(0, 0, 0) sourceSize:MTLSizeMake(w, h, 1) toBuffer:b
                destinationOffset:size_t(w) * h * 4 * k++ destinationBytesPerRow:w * 4 destinationBytesPerImage:size_t(w) * h * 4
                options:t == in.depth ? MTLBlitOptionDepthFromDepthStencil : MTLBlitOptionNone];
        [e endEncoding];
        [c commit];
        [c waitUntilCompleted];
        const Header header{ w, h, in.material != nil, in.camera, in.previous, in.jitterX, in.jitterY, in.frame };
        if (FILE* f = fopen(path, "wb"))
        {
            fwrite(&header, sizeof(header), 1, f);
            fwrite(b.contents, 1, b.length, f);
            fclose(f);
            fprintf(stderr, "[remaster] image enregistrée dans %s\n", path);
        }
    }

    bool Load(const char* path, Inputs& in)
    {
        FILE* f = fopen(path, "rb");
        Header header;
        if (!f || fread(&header, sizeof(header), 1, f) != 1)
            return false;
        const uint32_t w = header.width, h = header.height;
        std::vector<uint8_t> data(size_t(w) * h * (header.material ? 16 : 12));
        fread(data.data(), 1, data.size(), f);
        fclose(f);
        int k = 0;
        auto texture = [&](MTLPixelFormat format) {
            MTLTextureDescriptor* d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:format width:w height:h mipmapped:NO];
            d.usage = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite;
            d.storageMode = MTLStorageModeShared;
            if (format == MTLPixelFormatDepth32Float)
                d.usage = MTLTextureUsageShaderRead;
            id<MTLTexture> t = [device newTextureWithDescriptor:d];
            [t replaceRegion:MTLRegionMake2D(0, 0, w, h) mipmapLevel:0 withBytes:data.data() + size_t(w) * h * 4 * k++ bytesPerRow:w * 4];
            return t;
        };
        in.color = texture(MTLPixelFormatRGBA8Unorm);
        in.depth = texture(MTLPixelFormatDepth32Float);
        in.motion = texture(MTLPixelFormatRG16Float);
        in.material = header.material ? texture(MTLPixelFormatRGBA8Unorm) : nil;
        in.camera = header.camera;
        in.previous = header.previous;
        in.jitterX = header.jitterX;
        in.jitterY = header.jitterY;
        in.frame = header.frame;
        return true;
    }

    bool SupportsRays() { return trace != nil; }

    bool ScreenToWorld(const Camera& camera, float k[4][4])
    {
        Frame f{};
        if (!Invert(camera, f))
            return false;
        const simd_float4 rows[4] = { f.kx, f.ky, f.kw, f.k0 };
        memcpy(k, rows, sizeof(rows));
        return true;
    }

    bool Init(id<MTLDevice> d)
    {
        device = d;
        NSError* error = nil;
        MTLCompileOptions* options = [MTLCompileOptions new];
        options.languageVersion = MTLLanguageVersion3_1;
        id<MTLLibrary> library = [device newLibraryWithSource:@(RemasterSource) options:options error:&error];
        if (!library)
        {
            fprintf(stderr, "[remaster] erreur dans les shaders : %s\n", error.localizedDescription.UTF8String);
            return false;
        }
        bool ok = true;
        auto make = [&](NSString* name) {
            NSError* e = nil;
            MTLComputePipelineDescriptor* d = [MTLComputePipelineDescriptor new];
            d.computeFunction = [library newFunctionWithName:name];
            d.label = name;
            id<MTLComputePipelineState> p = [device newComputePipelineStateWithDescriptor:d options:0 reflection:nil error:&e];
            if (!p)
            {
                fprintf(stderr, "[remaster] erreur %s : %s\n", name.UTF8String, e.localizedDescription.UTF8String);
                ok = false;
            }
            return p;
        };
        if (device.supportsRaytracing)
            trace = make(@"trace");
        prepare = make(@"prepare");
        occlusion = make(@"occlusion");
        reflection = make(@"reflection");
        accumulate = make(@"accumulate");
        steady = make(@"steady");
        gather = make(@"gather");
        smoke = make(@"smoke");
        aura = make(@"aura");
        impact = make(@"impact");
        compose = make(@"compose");
        grade = make(@"grade");
        return ok;
    }

    void Light(id<MTLCommandBuffer> commands, const Inputs& in)
    {
        const uint32_t w = uint32_t(in.color.width), h = uint32_t(in.color.height), hw = (w + 1) / 2, hh = (h + 1) / 2;
        Frame f{};
        if (!in.camera.valid || !Invert(in.camera, f))
            return;
        Resize(hw, hh);
        f.size = simd_make_float2(w, h);
        f.texel = 1.0f / f.size;
        f.jitter = simd_make_float2(2 * in.jitterX / w, -2 * in.jitterY / h);
        f.frame = uint32_t(in.frame);
        f.reset = in.reset || lastFrame + 1 != in.frame;
        f.debug = in.debug;
        f.samples = in.light ? 1 : 2;
        bool rays3 = in.rays.Valid() && trace;
        f.material = in.material ? rays3 ? 2 : 1 : 0;
        lastFrame = in.frame;
        const int now = index = 1 - index, old = 1 - now;

        Passes e{ commands, &f, sizeof(f) };
        Run(e, prepare, { in.color, in.depth, work.distance[now], work.normal, work.color }, hw, hh);
        e.End();
        id<MTLCommandBuffer> mips = profile ? [commands.commandQueue commandBuffer] : commands;
        id<MTLBlitCommandEncoder> blit = [mips blitCommandEncoder];
        [blit generateMipmapsForTexture:work.color];
        [blit endEncoding];
        if (profile)
        {
            [mips commit];
            [mips waitUntilCompleted];
            times["mips"].push_back((mips.GPUEndTime - mips.GPUStartTime) * 1000);
        }
        const uint32_t qw = (hw + 1) / 2, qh = (hh + 1) / 2;
        id<MTLBuffer> table = nil;
        if (rays3)
        {
            const Rays& r = in.rays;
            e.End();
            // table des textures : un identifiant GPU par texture. Une table par image en cours
            const size_t bytes = std::max<size_t>(r.textures.count, 1) * sizeof(MTLResourceID);
            table = [device newBufferWithLength:bytes options:MTLResourceStorageModeShared];
            rays3 = table && BuildRays(commands, r, f.parts);   // mémoire refusée : retour aux effets calculés dans l'image
            for (NSUInteger i = 0; table && i < r.textures.count; i++)
                static_cast<MTLResourceID*>(table.contents)[i] = r.textures[i].gpuResourceID;
        }
        if (rays3)
        {
            const Rays& r = in.rays;
            id<MTLComputeCommandEncoder> c = e.Encoder();
            // une partie absente est remplacée par l'autre : le shader ne la parcourt pas (f.parts), mais tout doit être lié
            const RayPart &a = f.parts & 1 ? r.fixed : r.moving, &b = f.parts & 2 ? r.moving : r.fixed;
            [c setAccelerationStructure:f.parts & 1 ? fixedPart.structure : movingPart.structure atBufferIndex:2];
            [c setAccelerationStructure:f.parts & 2 ? movingPart.structure : fixedPart.structure atBufferIndex:3];
            NSUInteger slot = 4;
            for (const RayPart* p : { &a, &b })
            {
                [c setBuffer:p->vertices offset:p->verticesOffset atIndex:slot++];
                [c setBuffer:p->indices offset:p->indicesOffset atIndex:slot++];
                [c setBuffer:p->owners offset:p->ownersOffset atIndex:slot++];
                [c setBuffer:p->points offset:p->pointsOffset atIndex:slot++];
            }
            [c setBuffer:table offset:0 atIndex:12];
            for (id<MTLTexture> t in r.textures)
                [c useResource:t usage:MTLResourceUsageRead];
            Run(e, trace, { work.distance[now], work.normal, work.color, work.sparse[0], work.sparse[1], work.sparse[2] }, qw, qh);
        }
        else
        {
        Run(e, occlusion, { work.distance[now], work.normal, work.color, work.sparse[0], work.sparse[2] }, qw, qh);
        Run(e, reflection, { work.distance[now], work.normal, work.color, work.sparse[1] }, qw, qh);
        }
        Run(e, steady, { work.sparse[2], work.towards[old], in.motion, work.towards[now] }, qw, qh);
        Run(e, gather, { work.sparse[0], work.sparse[1], work.distance[now], work.normal, work.full[0], work.full[1] }, hw, hh);
        Run(e, accumulate, { work.full[0], work.full[1], work.light[old], work.mirror[old], work.distance[now], work.distance[old], in.motion,
            work.light[now], work.mirror[now] }, hw, hh);
        Run(e, compose, { in.color, in.depth, work.light[now], work.mirror[now], work.distance[now], work.normal, work.color, in.material ? in.material : work.normal, work.towards[now] }, w, h);
        e.End();
    }

    void Aura(id<MTLCommandBuffer> commands, const Inputs& in)
    {
        const uint32_t w = uint32_t(in.color.width), h = uint32_t(in.color.height), hw = (w + 1) / 2, hh = (h + 1) / 2;
        Frame f{};
        if (!in.camera.valid || !in.material || !in.motion || work.width != hw || work.height != hh || !Invert(in.camera, f))
            return;
        static uint64_t before = 0;
        static int side = 0;
        f.size = simd_make_float2(w, h);
        f.texel = 1.0f / f.size;
        f.frame = uint32_t(in.frame);
        f.aura = before + 1 == in.frame && !in.reset ? 2 : 1;   // 1 : la fumée commence, rien à reprendre
        before = in.frame;
        side = 1 - side;
        const Impact none{};
        const size_t count = std::min<size_t>(in.impacts.size(), 8);
        const Impact* first = count ? in.impacts.data() : &none;
        f.hits = uint32_t(count);
        f.power = in.power;
        f.white = in.white;
        Passes e{ commands, &f, sizeof(f), nil, first, std::max<size_t>(count, 1) * sizeof(Impact) };
        Run(e, smoke, { in.material, in.depth, work.smoke[1 - side], in.motion, work.smoke[side] }, hw, hh);
        Run(e, aura, { in.color, in.depth, in.material, work.smoke[side] }, w, h);
        if (count)
            Run(e, impact, { in.color, in.depth }, w, h);
        e.End();
    }

    void Grade(id<MTLCommandBuffer> commands, id<MTLTexture> color, uint64_t frame)
    {
        const uint32_t n = uint32_t(frame);
        Passes e{ commands, &n, 4 };
        Run(e, grade, { color }, uint32_t(color.width), uint32_t(color.height));
        e.End();
    }
}
