// Moteur de rendu Metal, avec MetalFX (agrandissement temporel et génération d'images).
//
// Une image du jeu se déroule ainsi :
//   1. la scène 3D est dessinée dans la cible principale (1280x720 pour le jeu, x Scale() en vrai), avec ses effets ;
//   2. le jeu efface la profondeur seule, puis dessine l'interface (HUD) par-dessus, dans la même cible ;
//   3. Resolve vers le front buffer, puis Present.
// L'effacement de l'étape 2 est la frontière scène / interface. Avec MetalFX, c'est là que la scène passe à la définition
// de l'écran : l'interface est ensuite dessinée directement à cette définition. Avec la génération d'images, tout ce qui suit
// la frontière est enregistré (liste ops) et rejoué deux fois : sur l'image intermédiaire, puis sur la vraie. L'interface
// n'est donc jamais interpolée.
//
// Mouvement des pixels : chaque dessin de la scène est retrouvé dans l'image précédente (mêmes shaders, mêmes sommets) et
// son vertex shader est exécuté deux fois, avec les constantes (matrices, os) des deux images (voir AssembleMetal).
//
// Conventions : ligne 0 en haut partout, profondeur 0..1 (inversée par le jeu : 0 = loin), comme D3D.
#include "renderer.h"
#include "buttons.h"
#include "gpu.h"
#include "hdtextures.h"
#include "hits.h"
#include "input.h"
#include "kernel.h"
#include "remaster.h"
#include "scene_dmc3.h"
#include "style_names.h"
#include "style_switch.h"
#include "touch_controls.h"
#include "video_player.h"
#include "xenos_texture.h"

#import <AppKit/AppKit.h>
#import <Metal/Metal.h>
#import <MetalFX/MetalFX.h>
#import <QuartzCore/CAMetalLayer.h>
#include <SDL3/SDL.h>
#include <SDL3/SDL_metal.h>

#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <map>
#include <memory>
#include <mutex>
#include <string>
#include <sys/stat.h>
#include <unordered_map>
#include <vector>

namespace renderer::metal
{
    namespace
    {
        constexpr MTLPixelFormat ColorFormat = MTLPixelFormatRGBA8Unorm;
        constexpr MTLPixelFormat DepthFormat = MTLPixelFormatDepth32Float_Stencil8;
        constexpr MTLPixelFormat MotionFormat = MTLPixelFormatRG16Float;
        constexpr MTLPixelFormat MaterialFormat = MTLPixelFormatRGBA8Unorm;
        constexpr MTLPixelFormat LayerFormat = MTLPixelFormatBGRA8Unorm;
        constexpr int FramesInFlight = 2;
        // une image lit aussi les sommets de la précédente : ses tampons doivent survivre une image de plus
        constexpr int ArenaCount = FramesInFlight + 2;

        // fonctions GLSL employées par le code traduit (xenos_shader.cpp) et structures partagées avec le C++
        const char* Prelude = R"(#include <metal_stdlib>
using namespace metal;
constant int ALPHA_FUNC [[function_constant(0)]];
constant bool MOTION [[function_constant(1)]];
constant bool MATERIAL [[function_constant(2)]];   // remaster : normale et rugosité dans une cible de plus
constant bool ALPHA_SCALE [[function_constant(4)]];
constant bool RELIEF [[function_constant(3)]];     // cette texture a un relief
struct Uniforms { uint B[8]; float2 jitter; float wide; float alphaRef; float lod; float alphaScale; float skin; float pad; float4 clip; };
struct TexSizes { float2 size[16]; };
typedef float2 vec2;
typedef float4 vec4;
inline bool4 equal(float4 a, float4 b) { return a == b; }
inline bool4 notEqual(float4 a, float4 b) { return a != b; }
inline bool4 greaterThan(float4 a, float4 b) { return a > b; }
inline bool4 greaterThanEqual(float4 a, float4 b) { return a >= b; }
inline float4 mix(float4 a, float4 b, bool4 c) { return select(a, b, c); }
inline float inversesqrt(float x) { return rsqrt(x); }
#define TEX(t, uv) t.sample(S##t, uv, bias(u.lod))
#define textureSize(t, level) sizes.size[SLOT_##t]
#define TSM 0u
#define TS float2(1.0)
enum { SLOT_T0, SLOT_T1, SLOT_T2, SLOT_T3, SLOT_T4, SLOT_T5, SLOT_T6, SLOT_T7, SLOT_T8, SLOT_T9, SLOT_T10, SLOT_T11,
       SLOT_T12, SLOT_T13, SLOT_T14, SLOT_T15 };
struct VOut
{
    float4 position [[position, invariant]];
    float4 v0, v1, v2, v3, v4, v5, v6, v7;
    float3 now [[function_constant(MOTION)]];
    float3 old [[function_constant(MOTION)]];
};
struct VClip   // VOut, plus le plan de coupe du jeu
{
    float4 position [[position, invariant]];
    float clip [[clip_distance]];
    float4 v0, v1, v2, v3, v4, v5, v6, v7;
    float3 now [[function_constant(MOTION)]];
    float3 old [[function_constant(MOTION)]];
};
inline bool AlphaPass(float a, float ref)
{
    switch (ALPHA_FUNC)
    {
    case 0: return false;
    case 1: return a < ref;
    case 2: return a == ref;
    case 3: return a <= ref;
    case 4: return a > ref;
    case 5: return a != ref;
    case 6: return a >= ref;
    default: return true;
    }
}
struct RayVertex { packed_float2 uv; uint color; };
// remaster : ce que le relief ajoute à la normale, dans le monde, et la rugosité (ses trois derniers bits : 1 pour un personnage, puis la sorte d'aura fois 2, voir compose et smoke).
// K : écran -> monde, voir remaster::Frame
inline float4 Material(VOut in, constant float4* K, float3 relief, float skin)
{
    float3 dx = dfdx(in.now), dy = dfdy(in.now);
    float3 px = K[0].xyz * dx.x + K[1].xyz * dx.y + K[2].xyz * dx.z, py = K[0].xyz * dy.x + K[1].xyz * dy.y + K[2].xyz * dy.z;
    float3 position = K[0].xyz * in.now.x + K[1].xyz * in.now.y + K[2].xyz * in.now.z;   // depuis l'oeil
    float3 n = normalize(cross(px, py));
    if (dot(n, position) > 0.0) n = -n;
    float rough = 0.7;
    float3 plane = n;
    if (RELIEF)
    {
        float2 ux = dfdx(in.v0.xy), uy = dfdy(in.v0.xy);
        float3 a = cross(py, n), b = cross(n, px);
        float3 t = a * ux.x + b * uy.x, s = a * ux.y + b * uy.y;
        float size = rsqrt(max(max(dot(t, t), dot(s, s)), 1e-20));
        float side = dot(cross(px, py), n) < 0.0 ? -1.0 : 1.0;
        float2 d = relief.xy * 2.0 - 1.0;
        n = normalize((t * d.x + s * d.y) * size * side + n * sqrt(max(1.0 - dot(d, d), 0.05)));
        rough = relief.z;
    }
    return float4((n - plane) * 0.5 + 128.0 / 255.0, (floor(saturate(rough) * 31.0) * 8.0 + skin) / 255.0);
}
// position précédente moins position actuelle, en fraction de l'image (y vers le bas)
inline float2 Motion(VOut in)
{
    if (in.old.z <= 0.0 || in.now.z <= 0.0) return float2(0.0);
    return (in.old.xy / in.old.z - in.now.xy / in.now.z) * float2(0.5, -0.5);
}
)";

        // image finale, vidéos, bandeau de style, commandes à l'écran
        const char* OverlaySource = R"(#include <metal_stdlib>
using namespace metal;
struct Quad { float4 rect; float4 uv; float4 tint; int mode; };
struct QOut { float4 position [[position]]; float2 uv; };
vertex QOut quad_vs(uint id [[vertex_id]], constant Quad& q [[buffer(0)]])
{
    float2 c = float2(float(id & 1), float(id >> 1));
    QOut o;
    o.position = float4(mix(q.rect.xy, q.rect.zw, c), 0.0, 1.0);
    o.uv = mix(q.uv.xy, q.uv.zw, c);
    return o;
}
// mode 0 : texte (alpha dans le rouge), 1 : halo radial, 2 : image opaque, 3 : image transparente (alpha prémultiplié)
fragment float4 quad_ps(QOut in [[stage_in]], constant Quad& q [[buffer(0)]], texture2d<float> t [[texture(0)]])
{
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    if (q.mode == 2) return float4(t.sample(s, in.uv).rgb, 1.0);
    if (q.mode == 3)
    {
        float4 c = t.sample(s, in.uv);
        return float4(c.rgb / max(c.a, 0.001), c.a * q.tint.a);
    }
    float a = q.mode == 0 ? t.sample(s, in.uv).r : pow(max(0.0, 1.0 - length(in.uv * 2.0 - 1.0)), 2.0);
    return float4(q.tint.rgb, q.tint.a * a);
}
struct TOut { float4 position [[position]]; float4 color; };
vertex TOut touch_vs(uint id [[vertex_id]], device const packed_float2* v [[buffer(0)]], constant float2& size [[buffer(1)]])
{
    float2 p = v[id * 3];
    TOut o;
    o.position = float4(p.x / size.x * 2.0 - 1.0, 1.0 - p.y / size.y * 2.0, 0.0, 1.0);
    o.color = float4(v[id * 3 + 1], v[id * 3 + 2]);
    return o;
}
fragment float4 touch_ps(TOut in [[stage_in]]) { return in.color; }
)";

        struct Uniforms { uint32_t bools[8]; float jitter[2]; float wide; float alphaRef; float lod; float alphaScale; float skin; float pad; float clip[4]; };
        struct Quad { float rect[4], uv[4], tint[4]; int mode; int pad[3]; };

        id<MTLDevice> device;
        id<MTLCommandQueue> queue;
        id<MTLCommandBuffer> commands, uploads;   // uploads part avant commands (textures et mipmaps)
        id<MTLBlitCommandEncoder> uploadBlit;
        id<MTLRenderCommandEncoder> encoder;
        CAMetalLayer* layer;
        SDL_MetalView view = nullptr;
        dispatch_semaphore_t inFlight;
        id<MTLTexture> whiteTexture;

        int WindowWidth = 1280, WindowHeight = 720;
        int OutX = 0, OutY = 0, OutW = 1280, OutH = 720;
        int ActiveMode = -1;

        uint64_t currentFrame = 0;   // image du jeu
        uint64_t renderFrame = 1;    // images réellement dessinées (les images sautées ne comptent pas)
        uint64_t forcedDebugFrame = 0;
        std::string requestedShot;

        // ---- réglages ----
        bool Flag(const char* name, bool fallback)
        {
            const char* e = getenv(name);
            return e && *e ? atoi(e) != 0 : fallback;
        }
        // définition de la scène par rapport au 720p du jeu ; les fractions sont permises (1.5 = 1080p)
        float sceneScale = 1, forcedOutput = 0;   // forcedOutput : 0 = celle de la fenêtre
        float Scale() { return sceneScale; }
        bool upscaling = false, generating = false;   // MetalFX disponible et demandé (voir EnsureWindow)
        bool remastering = false;                     // un niveau du remaster est actif (rm.level)
        // la scène est traitée à part de l'interface : mouvement des pixels, frontière (FinishScene)
        bool WantMotion() { return upscaling || generating || remastering; }
        uint32_t Scaled(uint32_t size, float scale) { return std::max(1u, uint32_t(std::lround(float(size) * scale))); }

        bool DebugFrame()
        {
            static const uint64_t frame = [] { const char* e = getenv("DMC3_DEBUG_FRAME"); return e ? strtoull(e, nullptr, 10) : 0ull; }();
            return (frame && currentFrame + 1 == frame) || (forcedDebugFrame && currentFrame + 1 == forcedDebugFrame);
        }

        // ---- mémoire par image ----
        // Sommets, index et constantes d'une image vont dans des tampons partagés, repris quand le GPU a fini cette image.
        struct Arena
        {
            std::vector<id<MTLBuffer>> pages;
            size_t page = 0, used = 0;
            std::vector<void*> garbage;   // tampons remplacés pendant cette image, libérés à la reprise
        };
        Arena arenas[ArenaCount];
        int arenaIndex = 0;
        constexpr size_t PageSize = 8 << 20;

        struct Slice { __unsafe_unretained id<MTLBuffer> buffer; uint32_t offset; uint8_t* data; };

        Slice Allocate(size_t bytes)
        {
            Arena& a = arenas[arenaIndex];
            a.used = (a.used + 255) & ~size_t(255);
            while (a.page < a.pages.size() && a.used + bytes > a.pages[a.page].length)
            {
                a.page++;
                a.used = 0;
            }
            if (a.page == a.pages.size())
            {
                a.pages.push_back([device newBufferWithLength:std::max(PageSize, bytes) options:MTLResourceStorageModeShared]);
                a.used = 0;
            }
            id<MTLBuffer> buffer = a.pages[a.page];
            Slice s{ buffer, uint32_t(a.used), static_cast<uint8_t*>(buffer.contents) + a.used };
            a.used += bytes;
            return s;
        }

        void Discard(void* buffer)
        {
            if (buffer)
                arenas[arenaIndex].garbage.push_back(buffer);
        }

        id<MTLCommandBuffer> Commands()
        {
            if (!commands)
                commands = [queue commandBuffer];
            return commands;
        }

        // ---- mesures ----
        enum Stage { SceneStage, LightStage, UpscaleStage, GenerateStage, InterfaceStage, StageCount };
        struct Timing
        {
            std::mutex mutex;
            double gpu[StageCount] = {}, gpuEnd = 0, last = 0, longest = 0;
            uint32_t frames = 0, shown = 0;
            double shownSince = 0;
        } timing;

        // envoie au GPU ce qui est prêt : il commence pendant que la suite se prépare
        id<MTLCommandBuffer> Flush(Stage stage)
        {
            if (encoder)
                [encoder endEncoding];
            encoder = nil;
            if (uploads)
            {
                [uploadBlit endEncoding];
                [uploads commit];
                uploads = nil;
                uploadBlit = nil;
            }
            id<MTLCommandBuffer> c = Commands();
            [c addCompletedHandler:^(id<MTLCommandBuffer> b) {
                if (b.status == MTLCommandBufferStatusError)
                    fprintf(stderr, "[metal] erreur du GPU : %s\n", b.error.localizedDescription.UTF8String);
                std::lock_guard lock(timing.mutex);
                // les étapes se chevauchent (l'attente de la précédente compte dans la durée) : seul le temps ajouté est retenu
                timing.gpu[stage] += std::max(0.0, b.GPUEndTime - std::max(b.GPUStartTime, timing.gpuEnd)) * 1000;
                timing.gpuEnd = std::max(timing.gpuEnd, b.GPUEndTime);
                timing.frames += stage == InterfaceStage;
            }];
            [c commit];
            commands = nil;
            return c;
        }

        // ---- textures et surfaces ----
        id<MTLTexture> NewTexture(MTLPixelFormat format, uint32_t width, uint32_t height, MTLTextureUsage usage, bool mips = false,
            MTLStorageMode storage = MTLStorageModePrivate)
        {
            MTLTextureDescriptor* d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:format width:width height:height mipmapped:mips];
            d.usage = usage;
            d.storageMode = storage;
            id<MTLTexture> t = [device newTextureWithDescriptor:d];
            if (!t)
                fprintf(stderr, "[metal] texture %ux%u (format %lu) refusée\n", width, height, (unsigned long)format);
            return t;
        }
        constexpr MTLTextureUsage TargetUsage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;

        struct Surface
        {
            id<MTLTexture> texture;
            uint32_t width = 0, height = 0;   // pour le jeu
            float scale = 1;
            bool clear = false;               // effacement demandé, fait à l'ouverture du prochain encodeur
            float color[4] = {};
        };
        struct DepthSurface
        {
            id<MTLTexture> texture;
            uint32_t width = 0, height = 0;
            float scale = 1;
            bool clearDepth = false, clearStencil = false;
            float z = 0;
            uint32_t stencil = 0;
        };
        struct Resolved
        {
            id<MTLTexture> texture;
            uint32_t width = 0, height = 0;
            float scale = 1;
            bool depth = false;
            uint32_t source = 0;   // surface copiée
            id<MTLTexture> other;  // la même à l'autre définition (scène / interface) : pas de nouvelle texture à chaque image
            uint64_t habit = 0;    // quelle copie de l'image c'est (voir CopyHabits)
            bool read = false;     // relue depuis
            uint64_t frame = 0;    // image de la dernière copie
            bool missing = false;  // copie sautée : à faire si elle est finalement relue
            Target from;
            bool stale = false;    // mémoire rendue par le jeu : l'adresse peut désormais porter une texture ordinaire
        };
        std::unordered_map<uint32_t, Surface> colorSurfaces;
        std::map<std::tuple<uint32_t, uint32_t, uint32_t, bool>, DepthSurface> depthSurfaces;   // le bool : après la frontière
        std::unordered_map<uint32_t, Resolved> resolved;

        // Le jeu recopie tout l'écran une dizaine de fois par image, souvent pour rien. Une copie jamais relue plusieurs images de
        // suite est sautée ; si le jeu la relit un jour, elle est faite à ce moment-là.
        struct
        {
            std::unordered_map<uint64_t, int32_t> unread;      // copie -> images de suite sans relecture
            std::unordered_map<uint32_t, uint32_t> count;      // adresse -> copies déjà faites dans cette phase
            uint32_t phase = 0;                                // 0 scène, 1 interface de l'image générée, 2 de la vraie
            uint32_t skipped = 0;
            bool enabled = true;
        } copies;
        void StartPhase(uint32_t phase)
        {
            copies.phase = phase;
            if (copies.unread.size() > 4096)
                copies.unread.clear();
            copies.count.clear();
        }

        // ---- MetalFX : état de l'image en cours ----
        struct Effects
        {
            uint32_t mainColor = 0;       // surface où la scène est dessinée (vue pour la dernière fois)
            bool afterScene = false;      // la frontière scène / interface est passée
            bool recording = false;       // les opérations sont gardées pour être jouées deux fois
            float outScale = 1;           // définition de sortie / 720p
            uint32_t perspectiveDraws = 0, matched = 0, unmatched = 0;
            float jitterX = 0, jitterY = 0;   // en pixels de la scène, y vers le bas
            id<MTLTexture> motion;
            id<MTLTexture> history[3];    // scènes agrandies ; index = image modulo 3
            id<MTLTexture> generated;
            id<MTLTexture> scene;         // texture de la scène, remise en place après l'interface
            id<MTLTexture> work;          // cible de l'interface après la frontière
            id<MTLFXTemporalScaler> scaler;
            id interpolator;              // id<MTLFXFrameInterpolator>, macOS 26
            uint64_t lastGenerated = 0;   // renderFrame de la dernière image générée
            uint64_t lastScene = 0;       // renderFrame de la dernière scène traitée
            bool reset = true;
            uint32_t inW = 0, inH = 0, outW = 0, outH = 0;
        } fx;

        // ---- remaster (remaster.h) ----
        // 0 = image d'origine, 1 = lumière, 2 = textures HD et relief en plus, 3 = ray tracing en plus
        constexpr int RemasterLevels = 3;
        struct Remaster
        {
            bool ready = false;
            int level = 0, chosen = RemasterLevels;   // chosen : niveau remis par la touche avant/après
            remaster::Camera camera, previous;
            remaster::Camera world3d;                 // la même, dans le vrai monde : lue sur un personnage. Le décor mêle à la sienne la place de l'objet
            bool lit = false;                         // la lumière de cette image est déjà posée
            bool graded = false;                      // son étalonnage aussi
            uint64_t lastLit = 0;
            bool light = false;                       // allégé tant que la puce faiblit (voir Report)
            bool noRays = false;                      // scène trop lourde pour les rayons : niveau 2 en attendant
            uint32_t color = 0, depth = 0;            // surfaces de la scène
            float world[4][4] = {};                   // écran -> monde de cette image
            id<MTLTexture> material;                  // niveau 2 : normale et rugosité de chaque pixel
            uint64_t aura = 0;                        // dernière image où un objet à aura a été dessiné ou un coup a touché
            float power = 0, white = 0;               // l'aura suit le rang de style, et l'arme en main, en douceur
        } rm;

        // cible principale : 16:9 plein cadre avec profondeur
        bool IsMain(const Target& t) { return t.color && t.depth && t.width == 1280 && t.height == 720; }
        bool IsWide(const Target& t) { return std::abs(float(t.width) * 9 - float(t.height) * 16) < float(t.height) * 0.4f; }

        void EndEncoder()
        {
            if (encoder)
                [encoder endEncoding];
            encoder = nil;
        }

        float TargetScale(const Target& t) { return fx.afterScene && t.color == fx.mainColor ? fx.outScale : Scale(); }

        Surface& ColorSurface(const Target& t)
        {
            Surface& s = colorSurfaces[t.color];
            const float scale = TargetScale(t);
            const uint32_t w = Scaled(t.width, scale), h = Scaled(t.height, scale);
            if (!s.texture || s.texture.width != w || s.texture.height != h)
            {
                s.texture = NewTexture(ColorFormat, w, h, TargetUsage | MTLTextureUsageShaderWrite);
                s.clear = true;   // contenu indéfini
                memset(s.color, 0, sizeof(s.color));
            }
            s.width = t.width;
            s.height = t.height;
            s.scale = scale;
            return s;
        }

        DepthSurface& DepthFor(const Target& t)
        {
            const uint32_t width = t.depthWidth ? t.depthWidth : t.width, height = t.depthHeight ? t.depthHeight : t.height;
            const float scale = TargetScale(t);
            DepthSurface& s = depthSurfaces[{ t.depth, width, height, scale != Scale() }];
            const uint32_t w = Scaled(width, scale), h = Scaled(height, scale);
            if (!s.texture || s.texture.width != w || s.texture.height != h)
            {
                s.texture = NewTexture(DepthFormat, w, h, TargetUsage);
                s.clearDepth = s.clearStencil = true;
                s.z = 0;
                s.stencil = 0;
            }
            s.width = width;
            s.height = height;
            s.scale = scale;
            return s;
        }

        __unsafe_unretained id<MTLTexture> openColor, openDepth;
        bool openMotion = false, openMaterial = false;

        // ouvre (ou garde) l'encodeur de cette cible ; les effacements en attente deviennent l'action de chargement
        // marked : objet à aura dessiné après la lumière, sa marque va quand même dans rm.material
        void BeginEncoder(const Target& t, bool marked = false)
        {
            Surface* color = t.color ? &ColorSurface(t) : nullptr;
            DepthSurface* depth = t.depth ? &DepthFor(t) : nullptr;
            const bool motion = WantMotion() && IsMain(t) && !fx.afterScene;
            id<MTLTexture> c = color ? color->texture : nil, d = depth ? depth->texture : nil;
            // la normale de chaque pixel, tant que la lumière n'est pas posée
            const bool material = motion && rm.level >= 2 && (!rm.lit || marked);
            const bool pending = (color && color->clear) || (depth && (depth->clearDepth || depth->clearStencil));
            if (encoder && c == openColor && d == openDepth && motion == openMotion && material == openMaterial && !pending)
                return;
            EndEncoder();
            MTLRenderPassDescriptor* pass = [MTLRenderPassDescriptor renderPassDescriptor];
            if (color)
            {
                pass.colorAttachments[0].texture = c;
                pass.colorAttachments[0].loadAction = color->clear ? MTLLoadActionClear : MTLLoadActionLoad;
                pass.colorAttachments[0].storeAction = MTLStoreActionStore;
                pass.colorAttachments[0].clearColor = MTLClearColorMake(color->color[0], color->color[1], color->color[2], color->color[3]);
            }
            if (motion)
            {
                if (!fx.motion || fx.motion.width != c.width || fx.motion.height != c.height)
                    fx.motion = NewTexture(MotionFormat, uint32_t(c.width), uint32_t(c.height), TargetUsage | MTLTextureUsageShaderWrite);
                pass.colorAttachments[1].texture = fx.motion;
                pass.colorAttachments[1].loadAction = color->clear ? MTLLoadActionClear : MTLLoadActionLoad;
                pass.colorAttachments[1].storeAction = MTLStoreActionStore;
                pass.colorAttachments[1].clearColor = MTLClearColorMake(0, 0, 0, 0);
            }
            if (material)
            {
                if (!rm.material || rm.material.width != c.width || rm.material.height != c.height)
                    rm.material = NewTexture(MaterialFormat, uint32_t(c.width), uint32_t(c.height), TargetUsage);
                pass.colorAttachments[2].texture = rm.material;
                pass.colorAttachments[2].loadAction = color->clear ? MTLLoadActionClear : MTLLoadActionLoad;
                pass.colorAttachments[2].storeAction = MTLStoreActionStore;
                pass.colorAttachments[2].clearColor = MTLClearColorMake(0.5, 0.5, 0.5, 176.0 / 255.0);
            }
            if (depth)
            {
                pass.depthAttachment.texture = d;
                pass.depthAttachment.loadAction = depth->clearDepth ? MTLLoadActionClear : MTLLoadActionLoad;
                pass.depthAttachment.storeAction = MTLStoreActionStore;
                pass.depthAttachment.clearDepth = std::clamp(depth->z, 0.0f, 1.0f);
                pass.stencilAttachment.texture = d;
                pass.stencilAttachment.loadAction = depth->clearStencil ? MTLLoadActionClear : MTLLoadActionLoad;
                pass.stencilAttachment.storeAction = MTLStoreActionStore;
                pass.stencilAttachment.clearStencil = depth->stencil & 0xFF;
                depth->clearDepth = depth->clearStencil = false;
            }
            if (color)
                color->clear = false;
            encoder = [Commands() renderCommandEncoderWithDescriptor:pass];
            openColor = c;
            openDepth = d;
            openMotion = motion;
            openMaterial = material;
        }

        struct CachedTexture
        {
            id<MTLTexture> texture;
            uint32_t address = 0;
            uint64_t sample = 0, sparse = 0, checkedFrame = 0;
            const hdtextures::Entry* hd = nullptr;
        };
        std::unordered_map<uint64_t, CachedTexture> textures;
        std::vector<uint32_t> scratch;

        // mêmes contrôles de changement que le moteur OpenGL : empreinte complète, et 64 points à chaque usage
        uint64_t Sample(const uint8_t* p, size_t bytes)
        {
            uint64_t h = 1469598103934665603ull ^ bytes;
            for (size_t i = 0; i + 8 <= bytes; i += 8)
            {
                uint64_t w;
                memcpy(&w, p + i, 8);
                h = (h ^ w) * 0x9E3779B97F4A7C15ull;
            }
            return h ^ (h >> 29);
        }
        uint64_t SparseSample(const uint8_t* p, size_t bytes)
        {
            uint64_t h = 1469598103934665603ull ^ bytes;
            const size_t words = bytes / 8;
            for (size_t k = 0; words && k < 64; k++)
            {
                uint64_t w;
                memcpy(&w, p + (words * k / 64) * 8, 8);
                h = (h ^ w) * 0x9E3779B97F4A7C15ull;
            }
            return h ^ (h >> 29);
        }

        // toujours une texture neuve : l'ancienne peut encore servir à une image en cours
        id<MTLTexture> CreateImage(MTLPixelFormat format, uint32_t width, uint32_t height, const void* pixels, size_t rowBytes, bool mips)
        {
            id<MTLTexture> t = NewTexture(format, width, height, MTLTextureUsageShaderRead, mips, MTLStorageModeShared);
            [t replaceRegion:MTLRegionMake2D(0, 0, width, height) mipmapLevel:0 withBytes:pixels bytesPerRow:rowBytes];
            if (mips && t.mipmapLevelCount > 1)
            {
                if (!uploads)
                {
                    uploads = [queue commandBuffer];
                    uploads.label = @"textures";
                    uploadBlit = [uploads blitCommandEncoder];
                }
                [uploadBlit generateMipmapsForTexture:t];
            }
            return t;
        }

        // Le jeu a rendu de la mémoire : ce qui était gardé à ces adresses ne vaut plus rien. Les copies d'écran sont seulement
        // marquées, des dessins déjà enregistrés peuvent encore les lire ; elles partent à la fin de l'image.
        void ForgetFreed()
        {
            static std::vector<kernel::FreedRange> ranges;
            if (!kernel::TakeFreedRanges(ranges))
                return;
            auto in = [&](uint32_t address) {
                for (const auto& r : ranges)
                    if (address - r.address < r.size)
                        return true;
                return false;
            };
            for (auto it = textures.begin(); it != textures.end();)
                it = in(it->second.address) ? textures.erase(it) : std::next(it);
            for (auto& [address, r] : resolved)
                if (in(address))
                    r.stale = true;
        }

        void DropStale()
        {
            for (auto it = resolved.begin(); it != resolved.end();)
                it = it->second.stale ? resolved.erase(it) : std::next(it);
        }

        id<MTLTexture> Upload(const Texture& t, const hdtextures::Entry** hd = nullptr)
        {
            if (!xenos::TextureSupported(t.format) || t.width == 0 || t.height == 0)
            {
                static int warned = 0;
                if (warned++ < 16)
                    fprintf(stderr, "[metal] texture non prise en charge : format %u, %s, %ux%u en %08X\n", t.format,
                        t.tiled ? "tiled" : "linear", t.width, t.height, t.address);
                return whiteTexture;
            }
            const uint64_t key = (uint64_t(t.address) << 32) ^ (uint64_t(t.width) << 16) ^ t.height ^ (uint64_t(t.format) << 58) ^
                (uint64_t(t.tiled) << 63) ^ (uint64_t(t.swizzle) << 40);
            const uint8_t* src = kernel::Guest<uint8_t>(t.address);
            const size_t bytes = xenos::TextureBytes(t);
            CachedTexture& c = textures[key];
            c.address = t.address;
            struct Out { const hdtextures::Entry** to; CachedTexture& from; ~Out() { if (to) *to = from.hd; } } out{ hd, c };
            const uint64_t sparse = SparseSample(src, bytes);
            if (c.texture && c.sparse == sparse && currentFrame < c.checkedFrame + 30)
                return c.texture;
            const uint64_t sample = Sample(src, bytes);
            const bool same = c.texture && c.sample == sample;
            c.sparse = sparse;
            c.sample = sample;
            c.checkedFrame = currentFrame;
            if (same)
                return c.texture;
            xenos::DecodeTexture(t, src, scratch);
            uint32_t width = t.width, height = t.height;
            c.hd = hdtextures::Find(hdtextures::Hash(scratch.data(), size_t(width) * height));
            buttons::Replace(width, height, scratch, 4);   // boutons PlayStation, dans une image agrandie
            c.texture = CreateImage(ColorFormat, width, height, scratch.data(), size_t(width) * 4, true);
            return c.texture;
        }

        std::unordered_map<uint32_t, id<MTLSamplerState>> samplers;

        MTLSamplerAddressMode WrapMode(uint8_t clamp)
        {
            return clamp == 0 ? MTLSamplerAddressModeRepeat : clamp == 1 ? MTLSamplerAddressModeMirrorRepeat : MTLSamplerAddressModeClampToEdge;
        }

        id<MTLSamplerState> Sampler(const Texture& t, bool hasMips, bool depth, bool hd = false)
        {
            const uint32_t key = t.clampX | (t.clampY << 3) | (t.magFilter << 6) | (t.minFilter << 8) | (t.mipFilter << 10) |
                (uint32_t(hasMips) << 12) | (uint32_t(depth) << 13) | (uint32_t(hd) << 14);
            __strong id<MTLSamplerState>& s = samplers[key];
            if (s)
                return s;
            MTLSamplerDescriptor* d = [MTLSamplerDescriptor new];
            const bool linear = t.minFilter != 0 && !depth;
            d.sAddressMode = WrapMode(t.clampX);
            d.tAddressMode = WrapMode(t.clampY);
            d.magFilter = t.magFilter == 0 || depth ? MTLSamplerMinMagFilterNearest : MTLSamplerMinMagFilterLinear;
            d.minFilter = linear ? MTLSamplerMinMagFilterLinear : MTLSamplerMinMagFilterNearest;
            d.mipFilter = !hasMips || depth || t.mipFilter > 1 ? MTLSamplerMipFilterNotMipmapped
                : t.mipFilter == 0 ? MTLSamplerMipFilterNearest : MTLSamplerMipFilterLinear;
            if (hasMips && linear && !getenv("DMC3_NO_ANISO"))
                d.maxAnisotropy = hd ? 8 : 16;   // au-delà, rien de visible sur les textures HD, et plus de mémoire lue
            s = [device newSamplerStateWithDescriptor:d];
            return s;
        }

        // ---- pipelines ----
        struct PipelineKey
        {
            uint64_t vs = 0, ps = 0;   // empreintes du code MSL
            uint32_t blend = 0x00010001;
            uint8_t colorMask = 0xF, alphaFunc = 7, hasColor = 1, hasDepth = 1, motion = 0, motionWrite = 0, material = 0, relief = 0, alphaScale = 0;
            uint8_t pad[3] = {};   // comparée et enregistrée octet par octet : aucun trou non initialisé
            bool operator<(const PipelineKey& o) const { return memcmp(this, &o, sizeof(*this)) < 0; }
        };
        static_assert(sizeof(PipelineKey) == 32);

        std::mutex pipelineMutex;   // le préchauffage compile sur d'autres threads
        std::map<PipelineKey, id<MTLRenderPipelineState>> pipelines;
        std::unordered_map<uint64_t, std::string> sources;
        std::unordered_map<uint64_t, id<MTLLibrary>> libraries;
        std::unordered_map<const xenos::Shader*, uint64_t> shaderHashes;
        std::string cacheDir;

        uint64_t HashText(const std::string& s)
        {
            uint64_t h = 1469598103934665603ull;
            for (const char* p = Prelude; *p; p++)
                h = (h ^ uint8_t(*p)) * 1099511628211ull;
            for (char c : s)
                h = (h ^ uint8_t(c)) * 1099511628211ull;
            return h;
        }

        std::string SourcePath(uint64_t hash)
        {
            char name[32];
            snprintf(name, sizeof(name), "/%016llX.metal", (unsigned long long)hash);
            return cacheDir + name;
        }

        uint64_t ShaderHash(const xenos::Shader* s)
        {
            if (s->msl.empty())
                return 0;   // pas de pixel shader (profondeur et stencil seuls)
            uint64_t& h = shaderHashes[s];
            if (!h)
            {
                h = HashText(s->msl);
                std::lock_guard lock(pipelineMutex);
                if (sources.emplace(h, s->msl).second && !cacheDir.empty())
                    if (FILE* f = fopen(SourcePath(h).c_str(), "wb"))
                    {
                        fwrite(s->msl.data(), 1, s->msl.size(), f);
                        fclose(f);
                    }
            }
            return h;
        }

        id<MTLLibrary> Compile(const std::string& source, uint64_t hash)
        {
            MTLCompileOptions* options = [MTLCompileOptions new];
            options.languageVersion = MTLLanguageVersion3_1;
            options.mathMode = MTLMathModeRelaxed;   // garde les infinis et les NaN, que certains shaders du jeu testent
            options.preserveInvariance = YES;        // passes successives sur la même géométrie : mêmes profondeurs
            NSError* error = nil;
            id<MTLLibrary> library = [device newLibraryWithSource:@(source.c_str()) options:options error:&error];
            if (!library)
                fprintf(stderr, "[metal] erreur dans le shader %016llX : %s\n%s\n", (unsigned long long)hash,
                    error.localizedDescription.UTF8String, source.c_str());
            return library;
        }

        id<MTLFunction> Function(uint64_t hash, NSString* name, const PipelineKey& key)
        {
            id<MTLLibrary> library;
            std::string source;
            {
                std::lock_guard lock(pipelineMutex);
                library = libraries[hash];
                if (!library)
                    source = sources[hash];
            }
            if (!library)
            {
                if (source.empty())
                    return nil;
                library = Compile(Prelude + source, hash);
                if (!library)
                    return nil;
                std::lock_guard lock(pipelineMutex);
                libraries[hash] = library;
            }
            MTLFunctionConstantValues* values = [MTLFunctionConstantValues new];
            const int alpha = key.alphaFunc;
            const bool motion = key.motion;
            [values setConstantValue:&alpha type:MTLDataTypeInt atIndex:0];
            [values setConstantValue:&motion type:MTLDataTypeBool atIndex:1];
            const bool material = key.material, relief = key.relief;
            [values setConstantValue:&material type:MTLDataTypeBool atIndex:2];
            [values setConstantValue:&relief type:MTLDataTypeBool atIndex:3];
            const bool alphaScale = key.alphaScale;
            [values setConstantValue:&alphaScale type:MTLDataTypeBool atIndex:4];
            NSError* error = nil;
            id<MTLFunction> f = [library newFunctionWithName:name constantValues:values error:&error];
            if (!f)
                fprintf(stderr, "[metal] fonction %s de %016llX : %s\n", name.UTF8String, (unsigned long long)hash, error.localizedDescription.UTF8String);
            return f;
        }

        MTLBlendFactor BlendFactor(uint32_t f, bool alpha)
        {
            switch (f)
            {
            case 0: return MTLBlendFactorZero;
            case 1: return MTLBlendFactorOne;
            case 4: return MTLBlendFactorSourceColor;
            case 5: return MTLBlendFactorOneMinusSourceColor;
            case 6: return MTLBlendFactorSourceAlpha;
            case 7: return MTLBlendFactorOneMinusSourceAlpha;
            case 8: return MTLBlendFactorDestinationColor;
            case 9: return MTLBlendFactorOneMinusDestinationColor;
            case 10: return MTLBlendFactorDestinationAlpha;
            case 11: return MTLBlendFactorOneMinusDestinationAlpha;
            case 12: return alpha ? MTLBlendFactorBlendAlpha : MTLBlendFactorBlendColor;
            case 13: return alpha ? MTLBlendFactorOneMinusBlendAlpha : MTLBlendFactorOneMinusBlendColor;
            case 14: return MTLBlendFactorBlendAlpha;
            case 15: return MTLBlendFactorOneMinusBlendAlpha;
            case 16: return MTLBlendFactorSourceAlphaSaturated;
            default: return MTLBlendFactorOne;
            }
        }

        MTLBlendOperation BlendOp(uint32_t op)
        {
            static const MTLBlendOperation Ops[] = { MTLBlendOperationAdd, MTLBlendOperationSubtract, MTLBlendOperationMin,
                MTLBlendOperationMax, MTLBlendOperationReverseSubtract };
            return op < 5 ? Ops[op] : MTLBlendOperationAdd;
        }

        id<MTLRenderPipelineState> Build(const PipelineKey& key)
        {
            MTLRenderPipelineDescriptor* d = [MTLRenderPipelineDescriptor new];
            d.vertexFunction = Function(key.vs, @"vs_main", key);
            if (key.ps)
                d.fragmentFunction = Function(key.ps, @"ps_main", key);
            if (!d.vertexFunction || (key.ps && !d.fragmentFunction))
                return nil;
            if (key.hasColor)
            {
                MTLRenderPipelineColorAttachmentDescriptor* c = d.colorAttachments[0];
                c.pixelFormat = ColorFormat;
                c.writeMask = (key.colorMask & 1 ? MTLColorWriteMaskRed : 0) | (key.colorMask & 2 ? MTLColorWriteMaskGreen : 0) |
                    (key.colorMask & 4 ? MTLColorWriteMaskBlue : 0) | (key.colorMask & 8 ? MTLColorWriteMaskAlpha : 0);
                if (key.blend != 0x00010001)
                {
                    const uint32_t b = key.blend, a = key.blend >> 16;
                    c.blendingEnabled = YES;
                    c.sourceRGBBlendFactor = BlendFactor(b & 0x1F, false);
                    c.destinationRGBBlendFactor = BlendFactor((b >> 8) & 0x1F, false);
                    c.rgbBlendOperation = BlendOp((b >> 5) & 7);
                    c.sourceAlphaBlendFactor = BlendFactor(a & 0x1F, true);
                    c.destinationAlphaBlendFactor = BlendFactor((a >> 8) & 0x1F, true);
                    c.alphaBlendOperation = BlendOp((a >> 5) & 7);
                }
            }
            if (key.motion)
            {
                d.colorAttachments[1].pixelFormat = MotionFormat;
                d.colorAttachments[1].writeMask = key.motionWrite ? MTLColorWriteMaskAll : MTLColorWriteMaskNone;
            }
            if (key.material)
            {
                d.colorAttachments[2].pixelFormat = MaterialFormat;
                d.colorAttachments[2].writeMask = key.material == 2 ? MTLColorWriteMaskAll : MTLColorWriteMaskNone;
            }
            if (key.hasDepth)
                d.depthAttachmentPixelFormat = d.stencilAttachmentPixelFormat = DepthFormat;
            NSError* error = nil;
            id<MTLRenderPipelineState> p = [device newRenderPipelineStateWithDescriptor:d error:&error];
            if (!p)
                fprintf(stderr, "[metal] pipeline %016llX + %016llX : %s\n", (unsigned long long)key.vs, (unsigned long long)key.ps,
                    error.localizedDescription.UTF8String);
            return p;
        }

        id<MTLRenderPipelineState> Pipeline(const PipelineKey& key)
        {
            {
                std::lock_guard lock(pipelineMutex);
                auto it = pipelines.find(key);
                if (it != pipelines.end())
                    return it->second;
            }
            const uint64_t start = SDL_GetTicksNS();
            id<MTLRenderPipelineState> p = Build(key);
            {
                std::lock_guard lock(pipelineMutex);
                pipelines[key] = p;
            }
            fprintf(stderr, "[metal] pipeline compilé pendant le jeu : %.1f ms\n", double(SDL_GetTicksNS() - start) / 1e6);
            if (p && !cacheDir.empty())
                if (FILE* f = fopen((cacheDir + "/pipelines.bin").c_str(), "ab"))
                {
                    fwrite(&key, sizeof(key), 1, f);
                    fclose(f);
                }
            return p;
        }

        std::unordered_map<uint64_t, id<MTLComputePipelineState>> warmRays;   // sommets pour le ray tracing (voir RayPipeline)

        // Au lancement, tous les pipelines déjà rencontrés sont compilés en arrière-plan : plus d'à-coup à la première
        // apparition d'un effet. Le dossier peut être effacé sans risque.
        void WarmPipelines()
        {
            const char* home = getenv("DMC3_DISC");
            if (!home || getenv("DMC3_NO_PIPELINE_CACHE"))
                return;
            cacheDir = getenv("DMC3_PIPELINE_CACHE") ? getenv("DMC3_PIPELINE_CACHE") : std::string(home) + "/cache-metal";
            mkdir(cacheDir.c_str(), 0755);
            auto keys = std::make_shared<std::vector<PipelineKey>>();
            if (FILE* f = fopen((cacheDir + "/pipelines.bin").c_str(), "rb"))
            {
                PipelineKey key;
                while (fread(&key, sizeof(key), 1, f) == 1)
                    keys->push_back(key);
                fclose(f);
            }
            std::sort(keys->begin(), keys->end());
            keys->erase(std::unique(keys->begin(), keys->end(), [](auto& a, auto& b) { return memcmp(&a, &b, sizeof(a)) == 0; }), keys->end());
            for (const PipelineKey& key : *keys)
                for (uint64_t hash : { key.vs, key.ps })
                    if (hash && !sources.count(hash))
                        if (FILE* f = fopen(SourcePath(hash).c_str(), "rb"))
                        {
                            std::string text;
                            char block[4096];
                            for (size_t n; (n = fread(block, 1, sizeof(block), f)) > 0;)
                                text.append(block, n);
                            fclose(f);
                            if (HashText(text) == hash)   // un prélude ou un traducteur modifié périme l'entrée
                                sources[hash] = text;
                        }
            if (keys->empty())
                return;
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
                const uint64_t start = SDL_GetTicksNS();
                std::atomic<uint32_t>* done = new std::atomic<uint32_t>(0);
                dispatch_apply(keys->size(), dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^(size_t i) {
                    @autoreleasepool
                    {
                        const PipelineKey key = (*keys)[i];
                        {
                            std::lock_guard lock(pipelineMutex);
                            if (pipelines.count(key) || !sources.count(key.vs) || (key.ps && !sources.count(key.ps)))
                                return;
                        }
                        id<MTLRenderPipelineState> p = Build(key);
                        std::lock_guard lock(pipelineMutex);
                        if (p && pipelines.emplace(key, p).second)
                            (*done)++;
                    }
                });
                if (remaster::SupportsRays())
                {
                    std::vector<uint64_t> shaders;   // ceux qui dessinent avec profondeur : le décor et les personnages
                    for (const PipelineKey& key : *keys)
                        if (key.material == 2 && std::find(shaders.begin(), shaders.end(), key.vs) == shaders.end())
                            shaders.push_back(key.vs);
                    for (uint64_t vs : shaders)
                        @autoreleasepool
                        {
                            id<MTLFunction> f = Function(vs, @"cs_main", PipelineKey{});
                            id<MTLComputePipelineState> p = f ? [device newComputePipelineStateWithFunction:f error:nil] : nil;
                            std::lock_guard lock(pipelineMutex);
                            if (p)
                                warmRays[vs] = p;
                        }
                }
                fprintf(stderr, "[metal] %u pipelines préparés en %.0f ms\n", done->load(), double(SDL_GetTicksNS() - start) / 1e6);
                delete done;
            });
        }

        // ---- profondeur et stencil ----
        MTLCompareFunction CompareFunc(uint32_t f) { return MTLCompareFunction(f & 7); }   // même ordre que la Xenos
        MTLStencilOperation StencilOp(uint32_t op)
        {
            static const MTLStencilOperation Ops[] = { MTLStencilOperationKeep, MTLStencilOperationZero, MTLStencilOperationReplace,
                MTLStencilOperationIncrementClamp, MTLStencilOperationDecrementClamp, MTLStencilOperationInvert,
                MTLStencilOperationIncrementWrap, MTLStencilOperationDecrementWrap };
            return Ops[op & 7];
        }

        id<MTLDepthStencilState> DepthState(const RenderState& s, bool hasDepth)
        {
            struct Key { uint8_t test, write, func, stencil, side[2][6]; };
            Key key{};
            if (hasDepth)
            {
                key.test = s.depthTest;
                key.write = s.depthWrite && s.depthTest;   // comme en OpenGL : sans test, pas d'écriture
                key.func = s.depthTest ? uint8_t(s.depthFunc) : 7;
                key.stencil = s.stencil.enable;
                for (int i = 0; i < 2 && key.stencil; i++)
                {
                    const StencilState& st = s.stencil;
                    const uint8_t side[6] = { st.func[i], st.fail[i], st.depthFail[i], st.pass[i], st.mask[i], st.writeMask[i] };
                    memcpy(key.side[i], side, 6);
                }
            }
            else
                key.func = 7;
            static std::map<std::string, id<MTLDepthStencilState>> states;
            __strong id<MTLDepthStencilState>& state = states[std::string(reinterpret_cast<const char*>(&key), sizeof(key))];
            if (state)
                return state;
            MTLDepthStencilDescriptor* d = [MTLDepthStencilDescriptor new];
            d.depthCompareFunction = CompareFunc(key.func);
            d.depthWriteEnabled = key.write;
            for (int i = 0; i < 2 && key.stencil; i++)
            {
                MTLStencilDescriptor* st = [MTLStencilDescriptor new];
                st.stencilCompareFunction = CompareFunc(key.side[i][0]);
                st.stencilFailureOperation = StencilOp(key.side[i][1]);
                st.depthFailureOperation = StencilOp(key.side[i][2]);
                st.depthStencilPassOperation = StencilOp(key.side[i][3]);
                st.readMask = key.side[i][4];
                st.writeMask = key.side[i][5];
                if (i)
                    d.backFaceStencil = st;
                else
                    d.frontFaceStencil = st;
            }
            state = [device newDepthStencilStateWithDescriptor:d];
            return state;
        }

        // ---- sommets et index ----
        void BindStream(VertexStream& s)
        {
            const bool fresh = s.gpu.buffer && s.gpu.version == s.version && (s.gpu.owned || s.gpu.frame == renderFrame);
            if (!fresh)
            {
                const size_t bytes = s.data.size() * sizeof(float);
                if (s.gpu.owned)
                    Discard(s.gpu.buffer);
                if (s.transient)
                {
                    Slice slice = Allocate(bytes);
                    memcpy(slice.data, s.data.data(), bytes);
                    s.gpu.buffer = (__bridge void*)slice.buffer;
                    s.gpu.offset = slice.offset;
                    s.gpu.owned = false;
                }
                else
                {
                    id<MTLBuffer> b = [device newBufferWithBytes:s.data.data() length:std::max<size_t>(bytes, 16) options:MTLResourceStorageModeShared];
                    s.gpu.buffer = (__bridge_retained void*)b;
                    s.gpu.offset = 0;
                    s.gpu.owned = true;
                }
                s.gpu.version = s.version;
                gpu::profile.uploads++;
                gpu::profile.uploadBytes += bytes;
            }
            s.gpu.frame = renderFrame;
        }

        // Metal n'a ni éventails ni quads, et ne redémarre pas les listes : tout devient liste ou tira (6), 2, 3 ou 1
        void ConvertIndices(uint32_t primitive, const std::vector<uint32_t>& in, std::vector<uint32_t>& out)
        {
            out.clear();
            if (primitive == 13)
            {
                for (size_t i = 0; i + 3 < in.size(); i += 4)
                    out.insert(out.end(), { in[i], in[i + 1], in[i + 2], in[i], in[i + 2], in[i + 3] });
            }
            else if (primitive == 5)
            {
                size_t start = 0;
                for (size_t i = 0; i < in.size(); i++)
                {
                    if (in[i] == ~0u)
                        start = i + 1;
                    else if (i >= start + 2)
                        out.insert(out.end(), { in[start], in[i - 1], in[i] });
                }
            }
            else
            {
                const uint32_t n = primitive == 2 ? 2 : primitive == 4 ? 3 : 1;
                uint32_t held[3], count = 0;
                for (uint32_t v : in)
                {
                    if (v == ~0u)
                    {
                        count = 0;
                        continue;
                    }
                    held[count++] = v;
                    if (count == n)
                    {
                        out.insert(out.end(), held, held + n);
                        count = 0;
                    }
                }
            }
        }

        void BindIndices(IndexStream& s, uint32_t primitive)
        {
            if (s.gpu.buffer && s.gpu.version == s.version && s.glPrimitive == primitive)
                return;
            static std::vector<uint32_t> converted;
            const std::vector<uint32_t>* data = &s.data;
            const bool strip = primitive == 6 || primitive == 3;
            if (primitive == 13 || primitive == 5 || (!strip && std::find(s.data.begin(), s.data.end(), ~0u) != s.data.end()))
            {
                ConvertIndices(primitive, s.data, converted);
                data = &converted;
            }
            Discard(s.gpu.buffer);
            s.glCount = uint32_t(data->size());
            id<MTLBuffer> b = [device newBufferWithLength:std::max<size_t>(data->size() * 4, 4) options:MTLResourceStorageModeShared];
            memcpy(b.contents, data->data(), data->size() * 4);
            s.gpu.buffer = (__bridge_retained void*)b;
            s.gpu.owned = true;
            s.gpu.version = s.version;
            s.glPrimitive = primitive;
        }

        // index des quads (13) et éventails (5) sans index : une suite fixe qui ne fait que grandir
        id<MTLBuffer> SequenceIndices(uint32_t primitive, uint32_t vertices)
        {
            static id<MTLBuffer> buffers[2];
            static uint32_t capacity[2] = {};
            const int k = primitive == 13 ? 0 : 1;
            if (vertices > capacity[k])
            {
                capacity[k] = (std::max<uint32_t>(vertices, 4096) + 3) & ~3u;
                std::vector<uint32_t> out;
                if (k == 0)
                    for (uint32_t i = 0; i < capacity[k]; i += 4)
                        out.insert(out.end(), { i, i + 1, i + 2, i, i + 2, i + 3 });
                else
                    for (uint32_t i = 2; i < capacity[k]; i++)
                        out.insert(out.end(), { 0, i - 1, i });
                buffers[k] = [device newBufferWithBytes:out.data() length:out.size() * 4 options:MTLResourceStorageModeShared];
            }
            return buffers[k];
        }

        // ---- opérations : exécutées tout de suite, ou gardées après la frontière pour être jouées deux fois ----
        struct Op
        {
            enum Kind { DrawOp, ClearOp, ResolveOp } kind = DrawOp;
            Target target;
            // Draw
            PipelineKey pipeline;
            RenderState state;
            uint32_t textureMask = 0;
            Texture textures[16];
            id<MTLTexture> images[16];        // nil : cible du jeu, cherchée dans resolved au moment du dessin
            struct Bind { id<MTLBuffer> buffer; uint32_t offset; };
            std::vector<Bind> vertexBuffers;  // à partir de l'emplacement 3
            Bind vsConstants{}, psConstants{}, vsPrevious{};
            Uniforms uniforms{};
            bool needsSizes = false;
            const hdtextures::Entry* hd = nullptr;   // version HD de la première texture
            MTLPrimitiveType primitive = MTLPrimitiveTypeTriangle;
            id<MTLBuffer> indices;
            uint32_t count = 0;
            uint32_t vertices = 0;                                   // ray tracing : sommets, et triangles un par un
            std::shared_ptr<const std::vector<uint32_t>> triangles;
            uint32_t constantBytes = 0;
            uint64_t rayKey = 0;                                     // identité hors caméra (0 : sommets provisoires, jamais fixe)
            // Clear
            uint32_t flags = 0, stencil = 0;
            float color[4] = {}, z = 0;
            // Resolve
            uint32_t destAddress = 0, destWidth = 0, destHeight = 0;
            bool depth = false;
        };
        std::vector<Op> ops;

        void Execute(const Op& op);
        // DMC3_SCREENSHOT_LEVELS=1 : les images à capturer sont gardées en entier, pour être redessinées à chaque niveau
        std::vector<Op> frozen;
        Target frozenEnd;
        bool freezing = false;

        void Submit(Op&& op)
        {
            if (freezing && !fx.afterScene)
                frozen.push_back(op);
            if (fx.recording)
                ops.push_back(std::move(op));
            else
                Execute(op);
        }

        uint64_t Mix(uint64_t h, uint64_t v);
        // ---- ray tracing : la géométrie de l'image, relevée pendant qu'elle se dessine ----
        struct RayDraw
        {
            uint64_t vs;
            Op::Bind constants;
            std::vector<Op::Bind> streams;
            Uniforms uniforms;
            uint32_t vertices;
            std::shared_ptr<const std::vector<uint32_t>> triangles;
            id<MTLTexture> texture;
            uint64_t key;
            uint32_t constantBytes;
        };
        std::vector<RayDraw> rayDraws;
        std::unordered_map<uint64_t, id<MTLComputePipelineState>> rayPipelines;
        struct TriangleList { uint32_t version, primitive; std::shared_ptr<const std::vector<uint32_t>> list; uint64_t hash; };
        // empreinte des sommets, refaite quand ils changent : le jeu alterne plusieurs copies du même décor en mémoire, l'adresse ne dit rien
        struct StreamHash { uint32_t version = ~0u; uint64_t hash = 0; };
        std::unordered_map<const VertexStream*, StreamHash> streamHashes;
        uint64_t ContentHash(const VertexStream& s)
        {
            StreamHash& h = streamHashes[&s];
            if (h.version != s.version)
                h = { s.version, Sample(reinterpret_cast<const uint8_t*>(s.data.data()), s.data.size() * 4) };
            return h.hash;
        }
        std::unordered_map<const IndexStream*, TriangleList> triangleLists;

        // bandes, éventails et quads en triangles séparés ; gardé tant que les index ne changent pas
        std::shared_ptr<const std::vector<uint32_t>> Triangles(const IndexStream& s, uint32_t primitive)
        {
            TriangleList& t = triangleLists[&s];
            if (t.list && t.version == s.version && t.primitive == primitive)
                return t.list;
            auto list = std::make_shared<std::vector<uint32_t>>();
            if (primitive == 6)
            {
                const std::vector<uint32_t>& in = s.data;
                for (size_t i = 2; i < in.size(); i++)
                {
                    const uint32_t a = in[i - 2], b = in[i - 1], c = in[i];
                    if (a != ~0u && b != ~0u && c != ~0u && a != b && b != c && a != c)
                        list->insert(list->end(), { a, b, c });
                }
            }
            else
                ConvertIndices(primitive, s.data, *list);
            t = { s.version, primitive, list, Sample(reinterpret_cast<const uint8_t*>(list->data()), list->size() * 4) };
            return list;
        }

        id<MTLComputePipelineState> RayPipeline(uint64_t vs)
        {
            __strong id<MTLComputePipelineState>& p = rayPipelines[vs];
            if (!p)
            {
                std::lock_guard lock(pipelineMutex);   // préparé au lancement (WarmPipelines) ?
                if (auto it = warmRays.find(vs); it != warmRays.end())
                    p = it->second;
            }
            if (!p)
            {
                NSError* error = nil;
                p = [device newComputePipelineStateWithFunction:Function(vs, @"cs_main", PipelineKey{}) error:&error];
                if (!p)
                    fprintf(stderr, "[metal] sommets pour le ray tracing, %016llX : %s\n", (unsigned long long)vs, error.localizedDescription.UTF8String);
            }
            return p;
        }

        // Décor : un dessin identique (mêmes sommets, mêmes constantes hors caméra) vu plusieurs images de suite. Il est gardé même hors
        // champ, pour les reflets, jusqu'à ce qu'il disparaisse alors qu'il devrait se voir (détruit, déplacé) ou reste longtemps absent.
        struct FixedObject
        {
            RayDraw draw;
            std::vector<uint8_t> constants;   // celles de l'image où il a été relevé, avec la caméra de cette image
            float world[4][4];
            uint32_t seen = 0, first = 0;     // images où il a été vu ; premier sommet dans le décor construit
            uint64_t last = 0;
            bool built = false;
        };
        struct
        {
            std::unordered_map<uint64_t, FixedObject> objects;
            remaster::RayPart part;
            std::vector<id<MTLTexture>> textures;
            uint64_t version = 0, builtFrame = 0;
            bool dirty = false;
        } fixedScene;

        // calcule les sommets animés d'une liste d'objets et rassemble leurs triangles
        struct RayWriter
        {
            id<MTLComputeCommandEncoder> e;
            id<MTLBuffer> points, vertices;
            size_t pointsOffset, verticesOffset;
            uint32_t* index;
            uint16_t* owner;
            uint32_t base = 0, triangles = 0;

            bool Add(const RayDraw& d, uint16_t texture)
            {
                id<MTLComputePipelineState> p = RayPipeline(d.vs);
                if (!p)
                    return false;
                [e setComputePipelineState:p];
                [e setBytes:&d.uniforms length:sizeof(Uniforms) atIndex:1];
                for (size_t i = 0; i < d.streams.size(); i++)
                    [e setBuffer:d.streams[i].buffer offset:d.streams[i].offset atIndex:3 + i];
                [e setBuffer:points offset:pointsOffset + base * 12 atIndex:28];
                [e setBuffer:vertices offset:verticesOffset + base * sizeof(remaster::RayVertex) atIndex:29];
                [e dispatchThreads:MTLSizeMake(d.vertices, 1, 1) threadsPerThreadgroup:MTLSizeMake(64, 1, 1)];
                for (uint32_t v : *d.triangles)
                    *index++ = base + std::min(v, d.vertices - 1);
                const uint32_t n = uint32_t(d.triangles->size() / 3);
                owner = std::fill_n(owner, n, texture);
                base += d.vertices;
                triangles += n;
                return true;
            }
        };

        // cet objet fixe, absent de l'image, devrait-il s'y voir ? (centre de sa boîte bien dans le champ)
        bool ShouldShow(const FixedObject& o)
        {
            if (!o.built || !fixedScene.part.points)
                return true;
            const float* p = static_cast<const float*>(fixedScene.part.points.contents) + size_t(o.first) * 3;
            float lo[3] = { 1e9f, 1e9f, 1e9f }, hi[3] = { -1e9f, -1e9f, -1e9f }, c[4] = {};
            for (uint32_t v = 0; v < o.draw.vertices; v++, p += 3)
                for (int k = 0; k < 3; k++)
                    lo[k] = std::min(lo[k], p[k]), hi[k] = std::max(hi[k], p[k]);
            for (int k = 0; k < 4; k++)
                c[k] = (lo[0] + hi[0]) / 2 * rm.camera.m[0][k] + (lo[1] + hi[1]) / 2 * rm.camera.m[1][k] + (lo[2] + hi[2]) / 2 * rm.camera.m[2][k] + rm.camera.m[3][k];
            return c[3] > 20 && std::abs(c[0]) < c[3] * 0.8f && std::abs(c[1]) < c[3] * 0.8f;
        }

        void RebuildFixed()
        {
            size_t vertices = 0, triangles = 0;
            for (auto& [key, o] : fixedScene.objects)
                if (o.seen >= 4)
                    vertices += o.draw.vertices, triangles += o.draw.triangles->size() / 3;
            fixedScene.part = {};
            fixedScene.textures.clear();
            fixedScene.version++;
            fixedScene.builtFrame = renderFrame;
            fixedScene.dirty = false;
            for (auto& [key, o] : fixedScene.objects)
                o.built = false;
            if (!triangles || triangles > 400000 || vertices > 400000)
                return;
            remaster::RayPart part;
            auto buffer = [&](size_t bytes) { return [device newBufferWithLength:bytes options:MTLResourceStorageModeShared]; };
            part.points = buffer(vertices * 12);
            part.vertices = buffer(vertices * sizeof(remaster::RayVertex));
            part.indices = buffer(triangles * 12);
            part.owners = buffer(triangles * 2);
            if (!part.points || !part.vertices || !part.indices || !part.owners)
                return;
            RayWriter w{ [Commands() computeCommandEncoderWithDispatchType:MTLDispatchTypeConcurrent], part.points, part.vertices, 0, 0,
                static_cast<uint32_t*>(part.indices.contents), static_cast<uint16_t*>(part.owners.contents) };
            std::unordered_map<void*, uint16_t> known;
            for (auto& [key, o] : fixedScene.objects)
            {
                if (o.seen < 4)
                    continue;
                auto [it, fresh] = known.emplace((__bridge void*)o.draw.texture, uint16_t(fixedScene.textures.size()));
                if (fresh)
                    fixedScene.textures.push_back(o.draw.texture);
                const Slice constants = Allocate(o.constants.size());
                memcpy(constants.data, o.constants.data(), o.constants.size());
                [w.e setBuffer:constants.buffer offset:constants.offset atIndex:0];
                [w.e setBytes:o.world length:sizeof(o.world) atIndex:2];
                o.first = w.base;
                o.built = w.Add(o.draw, it->second);
            }
            [w.e endEncoding];
            part.vertexCount = w.base;
            part.triangleCount = w.triangles;
            fixedScene.part = part;
            if (DebugFrame() || Flag("DMC3_LOG_RAYS", false))
                fprintf(stderr, "[rayons] décor : %zu objets, %u triangles, %zu textures\n", fixedScene.objects.size(), w.triangles, fixedScene.textures.size());
        }

        remaster::Rays GatherRays()
        {
            remaster::Rays r;
            // ce qui ne bouge pas rejoint le décor
            std::vector<const RayDraw*> moving;
            for (const RayDraw& d : rayDraws)
            {
                if (!d.key)
                {
                    moving.push_back(&d);
                    continue;
                }
                const uint64_t key = Mix(d.key, uint64_t((__bridge void*)d.texture));
                FixedObject& o = fixedScene.objects[key];
                if (o.last != renderFrame)
                    o.seen++;
                o.last = renderFrame;
                if (o.seen == 1)
                {
                    o.draw = d;
                    o.constants.assign(static_cast<const uint8_t*>(d.constants.buffer.contents) + d.constants.offset,
                        static_cast<const uint8_t*>(d.constants.buffer.contents) + d.constants.offset + d.constantBytes);
                    o.draw.constants = {};
                    memcpy(o.world, rm.world, sizeof(o.world));
                }
                if (o.seen == 4)
                    fixedScene.dirty = true;
                if (!o.built)
                    moving.push_back(&d);
            }
            for (auto it = fixedScene.objects.begin(); it != fixedScene.objects.end();)
            {
                FixedObject& o = it->second;
                const uint64_t absent = renderFrame - o.last;
                if (absent > 900 || (!o.built && absent > 30) || (o.built && absent >= 4 && absent % 4 == 0 && ShouldShow(o)))
                {
                    fixedScene.dirty |= o.built;
                    it = fixedScene.objects.erase(it);
                }
                else
                    ++it;
            }
            // reconstruire coûte une milliseconde : au plus une fois toutes les 12 images
            if (fixedScene.dirty && renderFrame >= fixedScene.builtFrame + 12)
                RebuildFixed();

            r.fixed = fixedScene.part;
            r.fixedVersion = fixedScene.version;
            NSMutableArray<id<MTLTexture>>* textures = [NSMutableArray array];
            for (id<MTLTexture> t : fixedScene.textures)
                [textures addObject:t];
            r.textures = textures;
            size_t vertices = 0, triangles = 0;
            for (const RayDraw* d : moving)
                vertices += d->vertices, triangles += d->triangles->size() / 3;
            if (!triangles || triangles > 400000 || vertices > 400000)
                return r;
            const Slice points = Allocate(vertices * 12), attributes = Allocate(vertices * sizeof(remaster::RayVertex));
            const Slice indices = Allocate(triangles * 12), owners = Allocate(triangles * 2);
            RayWriter w{ [Commands() computeCommandEncoderWithDispatchType:MTLDispatchTypeConcurrent], points.buffer, attributes.buffer, points.offset,
                attributes.offset, reinterpret_cast<uint32_t*>(indices.data), reinterpret_cast<uint16_t*>(owners.data) };
            [w.e setBytes:rm.world length:sizeof(rm.world) atIndex:2];
            std::unordered_map<void*, uint16_t> known;
            for (const RayDraw* d : moving)
            {
                auto [it, fresh] = known.emplace((__bridge void*)d->texture, uint16_t(textures.count));
                if (fresh)
                    [textures addObject:d->texture];
                [w.e setBuffer:d->constants.buffer offset:d->constants.offset atIndex:0];
                w.Add(*d, it->second);
            }
            [w.e endEncoding];
            r.moving.vertexCount = w.base;
            r.moving.triangleCount = w.triangles;
            r.moving.points = points.buffer, r.moving.pointsOffset = points.offset;
            r.moving.vertices = attributes.buffer, r.moving.verticesOffset = attributes.offset;
            r.moving.indices = indices.buffer, r.moving.indicesOffset = indices.offset;
            r.moving.owners = owners.buffer, r.moving.ownersOffset = owners.offset;
            static const bool log = Flag("DMC3_LOG_RAYS", false);
            if (log && renderFrame % 60 == 0)
                fprintf(stderr, "[rayons] mobile : %zu objets, %u triangles ; décor : %u triangles\n", moving.size(), w.triangles, r.fixed.triangleCount);
            return r;
        }

        uint32_t relit = 0;   // copie que LightBeforeRead vient de refaire
        void LightBeforeRead(const Op& op);
        void GradeBeforeFeedback(const Op& op);
        void CopySurface(const Target& t, uint32_t address, uint32_t width, uint32_t height, bool depth);

        // une copie va être lue : la faire si elle avait été sautée
        void MarkRead(uint32_t address)
        {
            auto it = resolved.find(address);
            if (it == resolved.end())
                return;
            Resolved& r = it->second;
            r.read = true;
            if (r.missing)
            {
                // la source a pu changer depuis : cette image est approchée, et la copie n'est plus sautée pendant dix secondes
                copies.unread[r.habit] = -600;
                CopySurface(Target(r.from), address, r.width, r.height, r.depth);
            }
        }

        void ExecuteDraw(const Op& op)
        {
            relit = 0;
            if (rm.level && rm.camera.valid && !rm.lit && !fx.afterScene && !IsMain(op.target))
                LightBeforeRead(op);
            if (rm.level && rm.camera.valid && !rm.graded && !fx.afterScene && IsMain(op.target))
                GradeBeforeFeedback(op);
            for (uint32_t i = 0; i < 16; i++)
                if ((op.textureMask >> i & 1) && !op.images[i] && op.textures[i].address != relit)
                    MarkRead(op.textures[i].address);
            const bool marked = rm.level >= 2 && op.hd && op.images[0] && op.state.depthWrite && op.hd->ready.load(std::memory_order_acquire) && op.hd->aura;
            BeginEncoder(op.target, marked);
            PipelineKey key = op.pipeline;
            if (!openMotion)
                key.motion = key.motionWrite = 0;
            const hdtextures::Entry* hd = rm.level >= 2 && op.hd && op.images[0] && op.hd->ready.load(std::memory_order_acquire) ? op.hd : nullptr;
            if (openMaterial)
            {
                key.material = op.state.depthWrite && key.ps && rm.camera.valid ? 2 : 1;
                key.relief = key.material == 2 && hd && hd->relief;
                if (rm.level >= 3 && !rm.lit && !rm.noRays && key.material == 2 && op.triangles && op.vertexBuffers.size() / 2 <= 13)
                    rayDraws.push_back({ key.vs, op.vsConstants, { op.vertexBuffers.begin(), op.vertexBuffers.begin() + op.vertexBuffers.size() / 2 },
                        op.uniforms, op.vertices, op.triangles, hd ? hd->Color() : op.images[0] ? op.images[0] : whiteTexture, op.rayKey, op.constantBytes });
            }
            id<MTLRenderPipelineState> pipeline = Pipeline(key);
            if (!pipeline)
                return;
            const RenderState& s = op.state;
            [encoder setRenderPipelineState:pipeline];
            [encoder setDepthStencilState:DepthState(s, op.target.depth != 0)];
            [encoder setStencilFrontReferenceValue:s.stencil.ref[0] backReferenceValue:s.stencil.ref[1]];
            [encoder setBlendColorRed:s.blend.constant[0] green:s.blend.constant[1] blue:s.blend.constant[2] alpha:s.blend.constant[3]];
            [encoder setFrontFacingWinding:s.frontIsCW ? MTLWindingClockwise : MTLWindingCounterClockwise];
            [encoder setCullMode:s.cullFront ? MTLCullModeFront : s.cullBack ? MTLCullModeBack : MTLCullModeNone];
            const float scale = TargetScale(op.target);
            MTLViewport viewport{ 0, 0, double(op.target.width * scale), double(op.target.height * scale), 0, 1 };
            if (s.viewport && s.viewportW > 0 && s.viewportH > 0)
                viewport = { double(s.viewportX * scale), double(s.viewportY * scale), double(s.viewportW * scale), double(s.viewportH * scale),
                    std::clamp(double(s.depthMin), 0.0, 1.0), std::clamp(double(s.depthMax), 0.0, 1.0) };
            [encoder setViewport:viewport];

            [encoder setVertexBuffer:op.vsConstants.buffer offset:op.vsConstants.offset atIndex:0];
            [encoder setVertexBytes:&op.uniforms length:sizeof(Uniforms) atIndex:1];
            if (key.motion)
                [encoder setVertexBuffer:op.vsPrevious.buffer offset:op.vsPrevious.offset atIndex:2];
            // au-delà de 13 attributs, le shader ne lit plus ceux de l'image précédente (31 emplacements au plus)
            const size_t streams = key.motion && op.vertexBuffers.size() / 2 <= 13 ? op.vertexBuffers.size() : op.vertexBuffers.size() / 2;
            for (size_t i = 0; i < streams; i++)
                [encoder setVertexBuffer:op.vertexBuffers[i].buffer offset:op.vertexBuffers[i].offset atIndex:3 + i];
            if (key.ps)
            {
                [encoder setFragmentBuffer:op.psConstants.buffer offset:op.psConstants.offset atIndex:0];
                Uniforms uniforms = op.uniforms;
                if (hd && hd->aura && key.material == 2)
                {
                    uniforms.skin += 2 * hd->aura;
                    rm.aura = renderFrame;
                }
                [encoder setFragmentBytes:&uniforms length:sizeof(Uniforms) atIndex:1];
                float sizes[16][2] = {};
                for (uint32_t i = 0; i < 16; i++)
                    if (op.textureMask >> i & 1)
                    {
                        id<MTLTexture> image = i == 0 && hd ? hd->Color() : op.images[i];
                        bool depth = false;
                        const bool mips = image && image != whiteTexture;
                        if (!image)
                        {
                            const Resolved& r = resolved[op.textures[i].address];
                            image = r.texture;
                            depth = r.depth;
                            sizes[i][0] = float(r.width);
                            sizes[i][1] = float(r.height);
                        }
                        else
                        {
                            // taille connue du jeu, pas celle de l'image : elle a pu être agrandie (buttons.cpp)
                            sizes[i][0] = float(op.textures[i].width);
                            sizes[i][1] = float(op.textures[i].height);
                        }
                        [encoder setFragmentTexture:image atIndex:i];
                        [encoder setFragmentSamplerState:Sampler(op.textures[i], mips, depth, i == 0 && hd) atIndex:i];
                    }
                if (key.material)
                    [encoder setFragmentBytes:rm.world length:sizeof(rm.world) atIndex:3];
                if (key.relief)
                    [encoder setFragmentTexture:hd->relief atIndex:16];
                if (op.needsSizes)
                    [encoder setFragmentBytes:sizes length:sizeof(sizes) atIndex:2];
            }
            if (op.indices)
                [encoder drawIndexedPrimitives:op.primitive indexCount:op.count indexType:MTLIndexTypeUInt32 indexBuffer:op.indices indexBufferOffset:0];
            else
                [encoder drawPrimitives:op.primitive vertexStart:0 vertexCount:op.count];
        }

        void ExecuteClear(const Op& op)
        {
            if ((op.flags & 0xF) && op.target.color)
            {
                Surface& s = ColorSurface(op.target);
                s.clear = true;
                memcpy(s.color, op.color, sizeof(s.color));
            }
            if ((op.flags & 0x30) && op.target.depth)
            {
                DepthSurface& d = DepthFor(op.target);
                if (op.flags & 0x10)
                {
                    d.clearDepth = true;
                    d.z = op.z;
                }
                if (op.flags & 0x20)
                {
                    d.clearStencil = true;
                    d.stencil = op.stencil;
                }
            }
        }

        void ExecuteResolve(const Op& op)
        {
            const Target& t = op.target;
            if (op.depth ? !t.depth : !t.color)
                return;
            {
                Resolved& r = resolved[op.destAddress];
                if (r.habit)
                {
                    int32_t& unread = copies.unread[r.habit];
                    unread = r.read ? std::min(unread, 0) : unread + 1;
                }
                r.habit = uint64_t(op.destAddress) << 32 | uint64_t(copies.phase) << 24 | uint64_t(op.depth) << 20 | ++copies.count[op.destAddress];
                r.read = false;
                r.frame = renderFrame;
                r.missing = copies.enabled && r.texture && copies.unread[r.habit] >= 4;
                if (r.missing)
                {
                    r.from = t;
                    r.width = op.destWidth;
                    r.height = op.destHeight;
                    r.depth = op.depth;
                    r.source = op.depth ? t.depth : t.color;
                    copies.skipped++;
                    return;
                }
            }
            CopySurface(t, op.destAddress, op.destWidth, op.destHeight, op.depth);
        }

        void CopySurface(const Target& t, uint32_t address, uint32_t width, uint32_t height, bool depth)
        {
            BeginEncoder(t);   // applique un effacement en attente
            EndEncoder();
            id<MTLTexture> source = depth ? DepthFor(t).texture : ColorSurface(t).texture;
            const float scale = TargetScale(t);
            const uint32_t w = Scaled(width, scale), h = Scaled(height, scale);
            Resolved& r = resolved[address];
            const MTLPixelFormat format = depth ? DepthFormat : ColorFormat;
            auto fits = [&](id<MTLTexture> x) { return x && x.width == w && x.height == h && x.pixelFormat == format; };
            if (!fits(r.texture))
            {
                std::swap(r.texture, r.other);
                if (!fits(r.texture))
                    r.texture = NewTexture(format, w, h, TargetUsage);
            }
            r.width = width;
            r.height = height;
            r.scale = scale;
            r.depth = depth;
            r.source = depth ? t.depth : t.color;
            r.missing = false;
            id<MTLBlitCommandEncoder> blit = [Commands() blitCommandEncoder];
            [blit copyFromTexture:source sourceSlice:0 sourceLevel:0 sourceOrigin:MTLOriginMake(0, 0, 0)
                       sourceSize:MTLSizeMake(std::min<NSUInteger>(w, source.width), std::min<NSUInteger>(h, source.height), 1)
                        toTexture:r.texture destinationSlice:0 destinationLevel:0 destinationOrigin:MTLOriginMake(0, 0, 0)];
            [blit endEncoding];
        }

        void Execute(const Op& op)
        {
            switch (op.kind)
            {
            case Op::DrawOp: ExecuteDraw(op); break;
            case Op::ClearOp: ExecuteClear(op); break;
            case Op::ResolveOp: ExecuteResolve(op); break;
            }
        }

        // ---- mouvement : retrouver chaque dessin de la scène dans l'image précédente ----
        // Le jeu réécrit une partie de ses sommets à chaque image, souvent en alternant deux zones de mémoire : l'adresse ne
        // suffit pas. Un dessin garde donc ses constantes et ses tampons, et se reconnaît à ses shaders, sa taille et sa texture.
        struct DrawRecord
        {
            std::vector<float> constants;
            std::vector<Op::Bind> streams;
            uint64_t memory;   // empreinte des adresses : départage les exemplaires d'un même modèle
        };
        std::unordered_map<uint64_t, std::vector<DrawRecord>> drawsNow, drawsBefore;
        uint64_t drawsBeforeFrame = 0;

        uint64_t Mix(uint64_t h, uint64_t v)
        {
            h = (h ^ v) * 0x9E3779B97F4A7C15ull;
            return h ^ (h >> 31);
        }

        uint64_t DrawIdentity(const DrawCall& call)
        {
            uint64_t h = Mix(Mix(call.vsKey, call.psKey), call.primitive | uint64_t(call.vertexCount) << 8);
            h = Mix(h, call.indices ? call.indices->data.size() : 0);
            for (uint32_t i = 0; i < 16; i++)
                if (call.ps->textureMask >> i & 1)
                    h = Mix(h, call.textures[i].address);
            return h;
        }

        uint64_t DrawMemory(const DrawCall& call)
        {
            uint64_t h = Mix(1, uint64_t(call.indices));
            for (size_t i = 0; i < call.vs->fetches.size() && i < 16; i++)
                h = Mix(h, uint64_t(call.streams[i]));
            return h;
        }

        // le même objet à l'image précédente : d'abord mêmes adresses, puis constantes les plus proches, puis même rang
        const DrawRecord* PreviousDraw(uint64_t identity, uint64_t memory, const std::vector<float>& now, size_t rank)
        {
            if (drawsBeforeFrame + 1 != renderFrame)
                return nullptr;
            auto it = drawsBefore.find(identity);
            if (it == drawsBefore.end())
                return nullptr;
            const auto& candidates = it->second;
            bool sameMemory = false;
            for (const DrawRecord& r : candidates)
                sameMemory |= r.memory == memory;
            const DrawRecord* best = nullptr;
            double bestDistance = 0;
            size_t bestGap = 0;
            for (size_t k = 0; k < candidates.size(); k++)
            {
                const DrawRecord& r = candidates[k];
                if (r.constants.size() != now.size() || (sameMemory && r.memory != memory))
                    continue;
                double distance = 0;
                for (size_t i = 0; i < now.size(); i++)
                {
                    const double d = double(now[i]) - double(r.constants[i]);
                    distance += d * d;
                }
                const size_t gap = k > rank ? k - rank : rank - k;
                if (!best || distance < bestDistance || (distance == bestDistance && gap < bestGap))
                {
                    best = &r;
                    bestDistance = distance;
                    bestGap = gap;
                }
            }
            return best;
        }

        // ---- MetalFX ----
        float Halton(uint32_t index, uint32_t base)
        {
            float f = 1, r = 0;
            for (; index; index /= base)
            {
                f /= float(base);
                r += f * float(index % base);
            }
            return r;
        }

        void StartFrameEffects()
        {
            remastering = rm.level > 0;
            StartPhase(0);
            fx.afterScene = fx.recording = false;
            fx.perspectiveDraws = fx.matched = fx.unmatched = 0;
            ops.clear();
            fx.jitterX = fx.jitterY = 0;
            rm.previous = rm.camera;
            rm.camera.valid = false;
            rm.world3d.valid = false;
            rm.lit = rm.graded = false;
            rayDraws.clear();
            if (upscaling)
            {
                // plus la scène est agrandie, plus il faut de positions différentes pour reconstruire les détails
                const float ratio = std::max(1.0f, fx.outScale / Scale());
                const uint32_t phases = std::clamp(uint32_t(std::ceil(8 * ratio * ratio)), 8u, 64u);
                const uint32_t i = uint32_t(renderFrame % phases) + 1;
                fx.jitterX = Halton(i, 2) - 0.5f;
                fx.jitterY = Halton(i, 3) - 0.5f;
            }
        }

        // définition de sortie : la zone 16:9 de la fenêtre, jamais moins que la scène, au plus 3 fois plus
        void UpdateOutputScale()
        {
            const float window = forcedOutput > 0 ? forcedOutput : std::min(float(WindowWidth) / 1280.0f, float(WindowHeight) / 720.0f);
            // la génération coûte cher (8,6 ms en 1701p sur un M5, 5,5 en 1440p) : sans réglage explicite, 1440p au plus
            const float limit = generating && forcedOutput <= 0 ? std::min(window, 2.0f) : window;
            fx.outScale = upscaling ? std::clamp(limit, Scale(), Scale() * 3.0f) : Scale();
        }

        bool PrepareEffects(const Surface& scene, const DepthSurface& depth)
        {
            const uint32_t inW = uint32_t(scene.texture.width), inH = uint32_t(scene.texture.height);
            const uint32_t outW = Scaled(scene.width, fx.outScale), outH = Scaled(scene.height, fx.outScale);
            if (fx.inW == inW && fx.inH == inH && fx.outW == outW && fx.outH == outH && upscaling == (fx.scaler != nil) &&
                generating == (fx.interpolator != nil))
                return fx.history[0] != nil;
            fx.inW = inW, fx.inH = inH, fx.outW = outW, fx.outH = outH;
            fx.reset = true;
            fx.scaler = nil;
            fx.interpolator = nil;
            MTLTextureUsage colorUsage = TargetUsage | MTLTextureUsageShaderWrite;
            if (upscaling)
            {
                MTLFXTemporalScalerDescriptor* d = [MTLFXTemporalScalerDescriptor new];
                d.colorTextureFormat = d.outputTextureFormat = ColorFormat;
                d.depthTextureFormat = depth.texture.pixelFormat;
                d.motionTextureFormat = MotionFormat;
                d.inputWidth = inW;
                d.inputHeight = inH;
                d.outputWidth = outW;
                d.outputHeight = outH;
                fx.scaler = [d newTemporalScalerWithDevice:device];
                if (!fx.scaler)
                {
                    fprintf(stderr, "[metalfx] agrandissement %ux%u -> %ux%u refusé, désactivé\n", inW, inH, outW, outH);
                    upscaling = false;
                    UpdateOutputScale();
                    fx.inW = 0;
                    return false;
                }
                fx.scaler.depthReversed = YES;
                fx.scaler.motionVectorScaleX = float(inW);
                fx.scaler.motionVectorScaleY = float(inH);
                colorUsage |= fx.scaler.outputTextureUsage;
            }
            if (generating)
                if (@available(macOS 26.0, *))
                {
                    MTLFXFrameInterpolatorDescriptor* d = [MTLFXFrameInterpolatorDescriptor new];
                    d.colorTextureFormat = d.outputTextureFormat = ColorFormat;
                    d.depthTextureFormat = depth.texture.pixelFormat;
                    d.motionTextureFormat = MotionFormat;
                    d.inputWidth = inW;
                    d.inputHeight = inH;
                    d.outputWidth = outW;
                    d.outputHeight = outH;
                    if (fx.scaler)
                        d.scaler = fx.scaler;
                    id<MTLFXFrameInterpolator> f = [d newFrameInterpolatorWithDevice:device];
                    if (!f)
                    {
                        fprintf(stderr, "[metalfx] génération d'images refusée en %ux%u, désactivée\n", outW, outH);
                        generating = false;
                    }
                    else
                    {
                        f.depthReversed = YES;
                        f.motionVectorScaleX = float(inW);
                        f.motionVectorScaleY = float(inH);
                        f.aspectRatio = 16.0f / 9.0f;
                        colorUsage |= f.colorTextureUsage | f.outputTextureUsage;
                        fx.interpolator = f;
                    }
                }
            for (__strong id<MTLTexture>& t : fx.history)
                t = NewTexture(ColorFormat, outW, outH, colorUsage);
            fx.generated = generating ? NewTexture(ColorFormat, outW, outH, colorUsage) : nil;
            fprintf(stderr, "[metalfx] scène %ux%u -> %ux%u%s%s\n", inW, inH, outW, outH, upscaling ? ", agrandissement temporel" : "",
                generating ? ", génération d'images" : "");
            return true;
        }

        void CopyTexture(id<MTLTexture> from, id<MTLTexture> to)
        {
            id<MTLBlitCommandEncoder> blit = [Commands() blitCommandEncoder];
            [blit copyFromTexture:from toTexture:to];
            [blit endEncoding];
        }

        bool generatedThisFrame = false;

        // DMC3_REMASTER_DEBUG=<n> : vue de contrôle ; =tour : change toutes les 30 images après « missao » (0, 1, 2...)
        uint32_t RemasterView()
        {
            static const char* e = getenv("DMC3_REMASTER_DEBUG");
            if (!e || !*e)
                return 0;
            if (strcmp(e, "tour"))
                return uint32_t(atoi(e));
            const uint64_t start = input::MarkedFrame("missao");
            return start ? uint32_t((currentFrame - start) / 30 % 8) : 0;
        }

        // la lumière du remaster, sur la scène opaque : juste avant que le jeu en tire ses lueurs, sinon à la fin de la scène
        void LightScene(uint32_t color, uint32_t depth)
        {
            Target t;
            t.color = color;
            t.depth = depth;
            BeginEncoder(t);
            rm.lit = true;
            EndEncoder();
            Flush(SceneStage);
            remaster::Inputs in;
            if (!rayDraws.empty())
                in.rays = GatherRays();
            rayDraws.clear();
            in.color = ColorSurface(t).texture;
            in.depth = DepthFor(t).texture;
            in.motion = fx.motion;
            in.material = rm.level >= 2 ? rm.material : nil;
            in.camera = rm.camera;
            in.previous = rm.previous;
            in.jitterX = fx.jitterX;
            in.jitterY = fx.jitterY;
            in.frame = renderFrame;
            in.reset = rm.lastLit + 1 != renderFrame || fx.reset || fx.matched * 4 < fx.perspectiveDraws;
            rm.lastLit = renderFrame;
            in.debug = RemasterView();
            in.light = rm.light;
            static const char* dump = getenv("DMC3_REMASTER_DUMP");   // entrées des images capturées, pour mac/tests/banc.sh
            static std::string dumped;
            if (const std::string shot = dump ? ListedShot(currentFrame + 1) : ""; !shot.empty() && shot != dumped)
            {
                dumped = shot;
                [Commands() commit];
                commands = nil;
                remaster::Dump(queue, in, (std::string(dump) + "/" + shot + ".scene").c_str());
            }
            remaster::Light(Commands(), in);
            Flush(LightStage);
        }

        // le jeu relit la scène opaque pour en tirer ses lueurs : la lumière doit y être déjà
        void LightBeforeRead(const Op& op)
        {
            for (uint32_t i = 0; i < 16; i++)
            {
                if (!(op.textureMask >> i & 1) || op.images[i])
                    continue;
                Resolved& r = resolved[op.textures[i].address];
                if (r.depth || r.source != rm.color || r.frame != renderFrame || r.width != 1280 || r.height != 720)
                    continue;
                Target t;
                t.color = rm.color;
                t.depth = rm.depth;
                LightScene(rm.color, rm.depth);
                CopySurface(t, op.textures[i].address, r.width, r.height, false);
                // la copie faite avant la lumière n'a servi à rien : elle compte comme non relue
                resolved[op.textures[i].address].read = false;
                relit = op.textures[i].address;
                return;
            }
        }

        void GradeScene(const Target& t)
        {
            BeginEncoder(t);
            rm.graded = true;
            EndEncoder();
            Flush(SceneStage);
            std::vector<hits::Hit> landed;
            if (rm.level >= 2)
                landed = hits::Recent();
            if (!landed.empty())
                rm.aura = renderFrame;
            rm.power += (std::max(float(hits::Rank()) / 7, hits::Devil() ? 0.6f : 0.0f) - rm.power) * 0.04f;
            if (rm.level >= 2 && rm.aura && renderFrame - rm.aura < 90)   // le temps que la fumée se dissipe
            {
                remaster::Inputs in;
                in.power = rm.power;
                in.white = rm.white += ((hits::InHand() == hits::White ? 1.0f : 0.12f) - rm.white) * 0.15f;
                for (const hits::Hit& h : landed)
                    in.impacts.push_back({ h.x, h.y, h.z, h.power, float(h.kind), float(std::max<int64_t>(int64_t(gpu::Stats().frame - h.frame), 0)), float(h.seed % 97), 0 });
                in.color = ColorSurface(t).texture;
                in.depth = DepthFor(t).texture;
                in.motion = fx.motion;
                in.material = rm.material;
                in.camera = rm.world3d.valid ? rm.world3d : rm.camera;
                if (!rm.world3d.valid)
                    in.impacts.clear();
                in.frame = renderFrame;
                in.reset = fx.reset;
                remaster::Aura(Commands(), in);
            }
            remaster::Grade(Commands(), ColorSurface(t).texture, renderFrame);
            Flush(LightStage);
        }

        // Flou de mouvement du jeu : il mélange son image précédente, déjà passée par le remaster, à la scène (74 % dans l'intestin
        // du Léviathan). La nouvelle image doit être finie avant : étalonner le mélange recolorait l'ancienne à chaque image, et
        // tout finissait en rouge, bleu et rose purs.
        void GradeBeforeFeedback(const Op& op)
        {
            if (op.vertices > 4 || op.state.depthWrite)
                return;   // seulement une passe plein écran
            for (uint32_t i = 0; i < 16; i++)
            {
                if (!(op.textureMask >> i & 1) || op.images[i])
                    continue;
                const auto it = resolved.find(op.textures[i].address);
                if (it == resolved.end())
                    continue;
                const Resolved& r = it->second;
                if (r.depth || r.source != rm.color || r.frame == renderFrame || r.width != 1280 || r.height != 720)
                    continue;
                Target t;
                t.color = rm.color;
                t.depth = rm.depth;
                if (!rm.lit)
                    LightScene(t.color, t.depth);
                GradeScene(t);
                return;
            }
        }

        // la scène est finie : agrandissement, puis image intermédiaire
        void FinishScene(const Target& t)
        {
            frozenEnd = t;
            BeginEncoder(t);
            EndEncoder();
            const Surface scene = ColorSurface(t);
            const DepthSurface depth = DepthFor(t);
            if (!PrepareEffects(scene, depth))
                return;
            if (rm.level && rm.camera.valid)
            {
                if (!rm.lit)
                    LightScene(t.color, t.depth);
                if (!rm.graded)
                    GradeScene(t);
            }
            Flush(SceneStage);
            // coupure de plan : presque aucun objet retrouvé, ou images manquantes
            const bool cut = fx.lastScene + 1 != renderFrame || fx.matched * 4 < fx.perspectiveDraws;
            if (cut)
                fx.reset = true;
            id<MTLTexture> out = fx.history[renderFrame % 3], previous = fx.history[(renderFrame + 2) % 3];
            if (fx.scaler)
            {
                fx.scaler.colorTexture = scene.texture;
                fx.scaler.depthTexture = depth.texture;
                fx.scaler.motionTexture = fx.motion;
                fx.scaler.outputTexture = out;
                fx.scaler.inputContentWidth = fx.inW;
                fx.scaler.inputContentHeight = fx.inH;
                fx.scaler.jitterOffsetX = fx.jitterX;
                fx.scaler.jitterOffsetY = fx.jitterY;
                fx.scaler.reset = fx.reset;
                [fx.scaler encodeToCommandBuffer:Commands()];
            }
            else
                CopyTexture(scene.texture, out);
            Flush(UpscaleStage);
            generatedThisFrame = false;
            if (fx.interpolator && !fx.reset)
                if (@available(macOS 26.0, *))
                {
                    id<MTLFXFrameInterpolator> f = fx.interpolator;
                    f.colorTexture = out;
                    f.prevColorTexture = previous;
                    f.depthTexture = depth.texture;
                    f.motionTexture = fx.motion;
                    f.outputTexture = fx.generated;
                    f.jitterOffsetX = fx.jitterX;
                    f.jitterOffsetY = fx.jitterY;
                    f.deltaTime = 1.0f / 60.0f;
                    f.nearPlane = 10.0f;
                    f.farPlane = 100000.0f;
                    f.fieldOfView = 50.0f;
                    f.shouldResetHistory = fx.lastGenerated + 1 != renderFrame;   // reprise après une coupure
                    fx.lastGenerated = renderFrame;
                    [f encodeToCommandBuffer:Commands()];
                    Flush(GenerateStage);
                    generatedThisFrame = true;
                }
            fx.lastScene = renderFrame;
            fx.reset = false;
            // la suite se dessine à la définition de sortie, dans une copie de la scène agrandie
            fx.mainColor = t.color;
            fx.scene = scene.texture;
            fx.afterScene = true;
            fx.recording = true;
            static const bool logMotion = Flag("DMC3_LOG_MOTION", false);
            if (DebugFrame() || logMotion)
                fprintf(stderr, "[metalfx] image %llu : %u dessins 3D, %u retrouvés, %u nouveaux%s\n", (unsigned long long)currentFrame + 1,
                    fx.perspectiveDraws, fx.matched, fx.unmatched, cut ? ", coupure" : "");
        }

        // Une copie (Resolve) ne sert que si un dessin la lit avant la copie suivante au même endroit. La dernière est gardée
        // pour l'image suivante, sauf sur l'image générée (la vraie refait tout derrière), où seul compte ce qui est affiché.
        void RemoveDeadResolves(uint32_t frontBuffer, std::vector<char>& real, std::vector<char>& generated)
        {
            real.assign(ops.size(), 1);
            generated.assign(ops.size(), 1);
            std::unordered_map<uint32_t, bool> needed;   // adresse -> lue plus loin avant d'être réécrite
            std::unordered_map<uint32_t, bool> later;    // adresse -> réécrite plus loin
            for (size_t i = ops.size(); i-- > 0;)
            {
                const Op& op = ops[i];
                if (op.kind == Op::DrawOp)
                {
                    for (uint32_t t = 0; t < 16; t++)
                        if ((op.textureMask >> t & 1) && !op.images[t])
                            needed[op.textures[t].address] = true;
                }
                else if (op.kind == Op::ResolveOp)
                {
                    const bool read = needed[op.destAddress], last = !later[op.destAddress];
                    real[i] = read || last;
                    generated[i] = read || (last && op.destAddress == frontBuffer);
                    needed[op.destAddress] = false;
                    later[op.destAddress] = true;
                }
            }
        }

        // joue l'interface sur une image de base
        // (disposable : elle peut être modifiée sur place)
        void Replay(id<MTLTexture> base, const std::vector<char>& kept, bool disposable)
        {
            EndEncoder();
            StartPhase(disposable ? 1 : 2);
            Surface& s = colorSurfaces[fx.mainColor];
            s.scale = fx.outScale;
            s.clear = false;
            if (disposable)
                s.texture = base;
            else if (!fx.work || fx.work.width != base.width || fx.work.height != base.height)
                fx.work = NewTexture(ColorFormat, uint32_t(base.width), uint32_t(base.height), TargetUsage | MTLTextureUsageShaderWrite);
            if (!disposable)
            {
                CopyTexture(base, fx.work);
                s.texture = fx.work;
            }
            for (size_t i = 0; i < ops.size(); i++)
                if (kept[i])
                    Execute(ops[i]);
            EndEncoder();
        }

        // ---- image finale : jeu, vidéo, bandeau de style, commandes à l'écran ----
        id<MTLRenderPipelineState> overlayOpaque, overlayAlpha, overlayAdd, overlayTouch;

        void CreateOverlay()
        {
            NSError* error = nil;
            id<MTLLibrary> library = [device newLibraryWithSource:@(OverlaySource) options:nil error:&error];
            if (!library)
            {
                fprintf(stderr, "[metal] habillage : %s\n", error.localizedDescription.UTF8String);
                std::abort();
            }
            auto make = [&](NSString* vs, NSString* ps, int blend) {
                MTLRenderPipelineDescriptor* d = [MTLRenderPipelineDescriptor new];
                d.vertexFunction = [library newFunctionWithName:vs];
                d.fragmentFunction = [library newFunctionWithName:ps];
                MTLRenderPipelineColorAttachmentDescriptor* c = d.colorAttachments[0];
                c.pixelFormat = LayerFormat;
                c.blendingEnabled = blend != 0;
                c.sourceRGBBlendFactor = MTLBlendFactorSourceAlpha;
                c.destinationRGBBlendFactor = blend == 2 ? MTLBlendFactorOne : MTLBlendFactorOneMinusSourceAlpha;
                c.sourceAlphaBlendFactor = MTLBlendFactorZero;
                c.destinationAlphaBlendFactor = MTLBlendFactorOne;
                return [device newRenderPipelineStateWithDescriptor:d error:nil];
            };
            overlayOpaque = make(@"quad_vs", @"quad_ps", 0);
            overlayAlpha = make(@"quad_vs", @"quad_ps", 1);
            overlayAdd = make(@"quad_vs", @"quad_ps", 2);
            overlayTouch = make(@"touch_vs", @"touch_ps", 1);
        }

        // rectangle en pixels de la fenêtre, y vers le bas
        void DrawQuad(id<MTLRenderCommandEncoder> e, float x0, float y0, float x1, float y1, id<MTLTexture> image, int mode, const float tint[4])
        {
            Quad q{ { x0 / WindowWidth * 2 - 1, 1 - y0 / WindowHeight * 2, x1 / WindowWidth * 2 - 1, 1 - y1 / WindowHeight * 2 },
                { 0, 0, 1, 1 }, { 1, 1, 1, 1 }, mode };
            if (tint)
                memcpy(q.tint, tint, sizeof(q.tint));
            [e setVertexBytes:&q length:sizeof(q) atIndex:0];
            [e setFragmentBytes:&q length:sizeof(q) atIndex:0];
            [e setFragmentTexture:image ? image : whiteTexture atIndex:0];
            [e drawPrimitives:MTLPrimitiveTypeTriangleStrip vertexStart:0 vertexCount:4];
        }

        // changement de style : nom du style et halo sur l'emblème (mêmes positions que renderer_gl.cpp, DrawStyleBanner)
        void DrawStyleBanner(id<MTLRenderCommandEncoder> e)
        {
            uint32_t index;
            uint64_t when;
            if (!style::LastChange(index, when) || !style::DanteActive())
                return;
            const float t = float(double(SDL_GetTicksNS() - when) / 1e9);
            constexpr float FadeIn = 0.12f, Hold = 1.4f, FadeOut = 0.5f;
            if (t < 0 || t > Hold + FadeOut)
                return;
            const float alpha = t < FadeIn ? t / FadeIn : t < Hold ? 1.0f : 1.0f - (t - Hold) / FadeOut;
            static const float Colors[6][3] = { { 0.90f, 0.12f, 0.10f }, { 0.25f, 0.50f, 1.00f }, { 1.00f, 0.80f, 0.15f },
                { 0.25f, 0.85f, 0.25f }, { 0.70f, 0.30f, 1.00f }, { 1.00f, 0.40f, 0.15f } };
            const float* color = Colors[index];
            static id<MTLTexture> names[6];
            const stylenames::Image& image = stylenames::Images[index];
            if (!names[index])
                names[index] = CreateImage(MTLPixelFormatR8Unorm, image.width, image.height, image.alpha, image.width, false);
            const float aspect = float(OutW) / float(OutH);
            auto quad = [&](float x0, float y0, float x1, float y1, id<MTLTexture> texture, int mode, float r, float g, float b, float a) {
                const float tint[4] = { r, g, b, a };
                DrawQuad(e, OutX + x0 * OutW, OutY + y0 * OutH, OutX + x1 * OutW, OutY + y1 * OutH, texture, mode, tint);
            };
            [e setRenderPipelineState:overlayAdd];
            auto glow = [&](float radius, float a) {
                quad(0.116f - radius / aspect, 0.105f - radius, 0.116f + radius / aspect, 0.105f + radius, nil, 1, color[0], color[1], color[2], a);
            };
            const float burst = std::min(t / 0.35f, 1.0f);
            glow(0.05f + 0.07f * burst, (1.0f - burst) * 0.9f);
            glow(0.075f, 0.55f * alpha);
            [e setRenderPipelineState:overlayAlpha];
            const float height = 0.066f, width = height * float(image.width) / float(image.height) / aspect;
            const float x = 0.168f - (1.0f - std::min(t / 0.2f, 1.0f)) * 0.02f, y = 0.018f;
            quad(x + 0.002f, y + 0.004f, x + 0.002f + width, y + 0.004f + height, names[index], 0, 0, 0, 0, 0.85f * alpha);
            quad(x, y, x + width, y + height, names[index], 0, color[0], color[1], color[2], alpha);
        }

        // ---- message bref en haut de l'écran (réglage changé au clavier) ----
        struct Notice { id<MTLTexture> image; uint64_t start = 0; } notice;

        void ShowNotice(NSString* name, bool on, NSString* detail)
        {
            constexpr int H = 96;   // dessiné en grand, réduit à l'affichage
            NSColor* color = on ? [NSColor colorWithSRGBRed:0.30 green:0.90 blue:0.45 alpha:1] : [NSColor colorWithSRGBRed:1 green:0.33 blue:0.30 alpha:1];
            NSMutableAttributedString* text = [[NSMutableAttributedString alloc] initWithString:[name stringByAppendingString:@"  "]
                attributes:@{ NSFontAttributeName : [NSFont systemFontOfSize:42 weight:NSFontWeightMedium], NSForegroundColorAttributeName : NSColor.whiteColor }];
            [text appendAttributedString:[[NSAttributedString alloc] initWithString:on ? @"ON" : @"OFF"
                attributes:@{ NSFontAttributeName : [NSFont systemFontOfSize:42 weight:NSFontWeightHeavy], NSForegroundColorAttributeName : color }]];
            [text appendAttributedString:[[NSAttributedString alloc] initWithString:[@"  " stringByAppendingString:detail]
                attributes:@{ NSFontAttributeName : [NSFont systemFontOfSize:34], NSForegroundColorAttributeName : [NSColor colorWithWhite:0.75 alpha:1] }]];
            const NSSize size = text.size;
            const int w = int(std::ceil(size.width)) + 140;
            NSBitmapImageRep* bitmap = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:nullptr pixelsWide:w pixelsHigh:H bitsPerSample:8
                samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:w * 4 bitsPerPixel:32];
            memset(bitmap.bitmapData, 0, size_t(w) * H * 4);
            [NSGraphicsContext saveGraphicsState];
            NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:bitmap];
            [[NSColor colorWithWhite:0.04 alpha:0.80] setFill];
            [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(1, 1, w - 2, H - 2) xRadius:H / 2 - 1 yRadius:H / 2 - 1] fill];
            [color setFill];
            [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(42, H / 2 - 12, 24, 24)] fill];
            [text drawAtPoint:NSMakePoint(90, (H - size.height) / 2)];
            [NSGraphicsContext restoreGraphicsState];
            notice.image = CreateImage(ColorFormat, w, H, bitmap.bitmapData, size_t(w) * 4, false);
            notice.start = SDL_GetTicksNS();
        }

        void DrawNotice(id<MTLRenderCommandEncoder> e)
        {
            if (!notice.image)
                return;
            const float t = float(double(SDL_GetTicksNS() - notice.start) / 1e9);
            if (t > 2.4f)
            {
                notice.image = nil;
                return;
            }
            const float tint[4] = { 1, 1, 1, std::min(std::min(t / 0.12f, 1.0f), (2.4f - t) / 0.4f) };
            const float h = WindowHeight * 0.05f, w = h * float(notice.image.width) / float(notice.image.height);
            const float x = (WindowWidth - w) / 2, y = OutY + WindowHeight * 0.03f;
            [e setRenderPipelineState:overlayAlpha];
            DrawQuad(e, x, y, x + w, y + h, notice.image, 3, tint);
        }

        id<MTLTexture> videoTexture;
        bool videoActive = false;
        double videoAspect = 16.0 / 9;

        void UpdateVideo()
        {
            static std::vector<uint8_t> pixels;
            uint32_t w = 0, h = 0;
            bool fresh = false;
            videoActive = videoplayer::Frame(pixels, w, h, videoAspect, fresh);
            if (videoActive && fresh)
                videoTexture = CreateImage(ColorFormat, w, h, pixels.data(), size_t(w) * 4, false);
        }

        void Compose(id<MTLTexture> target, uint32_t frontBuffer)
        {
            // la dernière copie du jeu ne sert qu'ici : si elle a été sautée, sa source se lit directement
            id<MTLTexture> front;
            if (auto it = resolved.find(frontBuffer); it != resolved.end())
                front = it->second.missing && it->second.from.color ? ColorSurface(Target(it->second.from)).texture : it->second.texture;
            EndEncoder();
            MTLRenderPassDescriptor* pass = [MTLRenderPassDescriptor renderPassDescriptor];
            pass.colorAttachments[0].texture = target;
            pass.colorAttachments[0].loadAction = MTLLoadActionClear;
            pass.colorAttachments[0].storeAction = MTLStoreActionStore;
            pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 1);
            id<MTLRenderCommandEncoder> e = [Commands() renderCommandEncoderWithDescriptor:pass];
            [e setRenderPipelineState:overlayOpaque];
            auto r = resolved.find(frontBuffer);
            if (videoActive && videoTexture)
            {
                int dw = OutW, dh = int(OutW / videoAspect);
                if (dh > OutH)
                {
                    dh = OutH;
                    dw = int(OutH * videoAspect);
                }
                const int x = OutX + (OutW - dw) / 2, y = OutY + (OutH - dh) / 2;
                DrawQuad(e, x, y, x + dw, y + dh, videoTexture, 2, nullptr);
            }
            else if (!videoActive && r != resolved.end() && !r->second.depth)
                DrawQuad(e, OutX, OutY, OutX + OutW, OutY + OutH, front, 2, nullptr);
            DrawStyleBanner(e);
            DrawNotice(e);
            static std::vector<float> vertices;
            touch::BuildOverlay(WindowWidth, WindowHeight, vertices);
            if (!vertices.empty())
            {
                const float size[2] = { float(WindowWidth), float(WindowHeight) };
                Slice s = Allocate(vertices.size() * 4);
                memcpy(s.data, vertices.data(), vertices.size() * 4);
                [e setRenderPipelineState:overlayTouch];
                [e setVertexBuffer:s.buffer offset:s.offset atIndex:0];
                [e setVertexBytes:size length:sizeof(size) atIndex:1];
                [e drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:vertices.size() / 6];
            }
            [e endEncoding];
        }

        // ---- captures ----
        struct Shot { std::string path; id<MTLBuffer> pixels; uint32_t width, height; bool bgra; };
        std::vector<Shot> shots;

        void QueueShot(const std::string& path, id<MTLTexture> texture)
        {
            const uint32_t w = uint32_t(texture.width), h = uint32_t(texture.height);
            Shot s{ path, [device newBufferWithLength:size_t(w) * h * 4 options:MTLResourceStorageModeShared], w, h,
                texture.pixelFormat == MTLPixelFormatBGRA8Unorm };
            id<MTLBlitCommandEncoder> blit = [Commands() blitCommandEncoder];
            [blit copyFromTexture:texture sourceSlice:0 sourceLevel:0 sourceOrigin:MTLOriginMake(0, 0, 0) sourceSize:MTLSizeMake(w, h, 1)
                         toBuffer:s.pixels destinationOffset:0 destinationBytesPerRow:size_t(w) * 4 destinationBytesPerImage:size_t(w) * h * 4];
            [blit endEncoding];
            shots.push_back(s);
        }

        void WriteShots()
        {
            for (Shot& s : shots)
            {
                uint8_t* p = static_cast<uint8_t*>(s.pixels.contents);
                for (size_t i = 0; i < size_t(s.width) * s.height; i++, p += 4)
                {
                    if (s.bgra)
                        std::swap(p[0], p[2]);
                    p[3] = 255;
                }
                SDL_Surface* image = SDL_CreateSurfaceFrom(int(s.width), int(s.height), SDL_PIXELFORMAT_RGBA32, s.pixels.contents, int(s.width) * 4);
                SDL_SavePNG(image, (s.path + ".png").c_str());
                SDL_DestroySurface(image);
                fprintf(stderr, "[metal] capture dans %s.png\n", s.path.c_str());
            }
            shots.clear();
        }

        std::string ShotPath(const std::string& name)
        {
            return std::string(getenv("DMC3_SCREENSHOT_DIR") ? getenv("DMC3_SCREENSHOT_DIR") : ".") + "/" + name;
        }

        void DumpTexture(const Op& op, uint64_t psKey)
        {
            static std::unordered_map<uint32_t, uint64_t> dumped;
            for (uint32_t i = 0; i < 16; i++)
            {
                const Texture& t = op.textures[i];
                if (!(op.textureMask >> i & 1))
                    continue;
                fprintf(stderr, "[tex] PS %016llX T%u : %08X format %u %ux%u%s\n", (unsigned long long)psKey, i, t.address, t.format,
                    t.width, t.height, op.images[i] ? "" : " (cible du jeu)");
                std::vector<uint32_t> rgba;
                if (!op.images[i] || dumped[t.address] == currentFrame || !xenos::TextureSupported(t.format) ||
                    !xenos::DecodeTexture(t, kernel::Guest<uint8_t>(t.address), rgba))
                    continue;
                dumped[t.address] = currentFrame;
                char name[96];
                uint64_t hash = 1469598103934665603ull;
                for (uint32_t c : rgba)
                    hash = (hash ^ c) * 1099511628211ull;
                snprintf(name, sizeof(name), "tex_%016llX_%s_f%u_%ux%u.png", (unsigned long long)hash, op.target.width == 1280 && op.state.depthWrite ? "3d" : "2d",
                    t.format, t.width, t.height);
                SDL_Surface* image = SDL_CreateSurfaceFrom(int(t.width), int(t.height), SDL_PIXELFORMAT_RGBA32, rgba.data(), int(t.width) * 4);
                SDL_SavePNG(image, ShotPath(name).c_str());
                SDL_DestroySurface(image);
            }
        }

        void TrackPresent(id<MTLDrawable> drawable)
        {
            [drawable addPresentedHandler:^(id<MTLDrawable> d) {
                std::lock_guard lock(timing.mutex);
                const double t = d.presentedTime;
                if (t <= 0)
                    return;   // jamais affichée
                if (timing.last > 0)
                    timing.longest = std::max(timing.longest, t - timing.last);
                if (timing.shown++ == 0)
                    timing.shownSince = t;
                timing.last = t;
            }];
        }

        // DMC3_BENCH=scène:sortie:agrandir:générer[:niveau du remaster],... : change de réglage toutes les 200 images à partir du combat
        void Bench()
        {
            static const char* list = getenv("DMC3_BENCH");
            static uint32_t frames = 0;
            if (!list || !*list || !style::DanteActive() || frames++ % 200)
                return;
            float scene, out;
            int up, gen, used = 0;
            if (sscanf(list, "%f:%f:%d:%d%n", &scene, &out, &up, &gen, &used) < 4)
                return;
            int level = rm.level, more = 0;
            if (sscanf(list + used, ":%d%n", &level, &more) == 1)
                used += more, rm.level = std::clamp(level, 0, RemasterLevels);
            list += list[used] ? used + 1 : used;
            sceneScale = scene, forcedOutput = out, upscaling = up, generating = gen;
            fprintf(stderr, "[banc] scène x%.2f (%.0fp), sortie x%.2f (%.0fp), agrandir %d, générer %d, remaster %d\n", scene, scene * 720, out, out * 720, up, gen, level);
        }

        // Redessine l'image figée à chaque niveau du remaster (captures « avant / après » du même instant) : la scène ne bouge pas,
        // seul le décalage de MetalFX change, le temps que les accumulations se remplissent
        void ShootLevels(const std::string& path, uint32_t frontBuffer)
        {
            const int level = rm.level;
            const bool generate = generating, camera = rm.camera.valid;
            generating = false;
            copies.enabled = false;
            for (Op& op : frozen)
            {
                op.vsPrevious = op.vsConstants;
                const size_t n = op.vertexBuffers.size() / 2;
                std::copy(op.vertexBuffers.begin(), op.vertexBuffers.begin() + n, op.vertexBuffers.begin() + n);
            }
            std::vector<char> kept, unused;
            RemoveDeadResolves(frontBuffer, kept, unused);
            for (int k = 0; k <= RemasterLevels + 1; k++)
            {
                rm.level = k > RemasterLevels ? level : k;   // le dernier tour remet l'image du jeu en place
                for (int i = 0; i < 40; i++)
                {
                    renderFrame++;
                    fx.lastScene = renderFrame - 1;
                    fx.afterScene = fx.recording = rm.lit = rm.graded = false;
                    fx.reset = i == 0;
                    rayDraws.clear();
                    fx.jitterX = Halton(i % 32 + 1, 2) - 0.5f;
                    fx.jitterY = Halton(i % 32 + 1, 3) - 0.5f;
                    colorSurfaces[fx.mainColor].texture = fx.scene;
                    colorSurfaces[fx.mainColor].scale = Scale();
                    for (Op op : frozen)
                    {
                        if (op.uniforms.jitter[0] != 0 || op.uniforms.jitter[1] != 0)
                        {
                            op.uniforms.jitter[0] = 2 * fx.jitterX / (1280 * Scale());
                            op.uniforms.jitter[1] = -2 * fx.jitterY / (720 * Scale());
                        }
                        Execute(op);
                    }
                    FinishScene(frozenEnd);
                    fx.recording = false;
                    if (i % 8 == 7)   // le jeu relit aussi son image précédente, interface comprise
                    {
                        Replay(fx.history[renderFrame % 3], kept, false);
                        colorSurfaces[fx.mainColor].texture = fx.scene;
                        colorSurfaces[fx.mainColor].scale = Scale();
                    }
                    [Flush(InterfaceStage) waitUntilCompleted];
                }
                if (k > RemasterLevels)
                    break;
                Replay(fx.history[renderFrame % 3], kept, false);
                id<MTLTexture> copy = NewTexture(LayerFormat, WindowWidth, WindowHeight, TargetUsage);
                Compose(copy, frontBuffer);
                QueueShot(path + "_niveau" + std::to_string(k), copy);
                [Flush(InterfaceStage) waitUntilCompleted];
            }
            WriteShots();
            rm.level = level;
            rm.camera.valid = camera;
            generating = generate;
            copies.enabled = true;
            fx.interpolator = nil;   // refait à l'image suivante
            fx.inW = 0;
            frozen.clear();
        }

        // ---- affichage ----
        // L'image finie est montrée par un thread à part, une fois calculée : réserver une image d'écran plus tôt la bloquerait
        // pendant tout le calcul (il n'y en a que trois), et la partie attendrait l'écran.
        constexpr int FinalCount = 4;
        struct Final { id<MTLTexture> generated, real; } finals[FinalCount];
        int finalIndex = 0;
        dispatch_semaphore_t finalsFree;
        dispatch_queue_t presentation;

        id<MTLTexture> FinalTexture(bool generated)
        {
            Final& f = finals[finalIndex];
            __strong id<MTLTexture>& t = generated ? f.generated : f.real;
            if (!t || t.width != WindowWidth || t.height != WindowHeight)
                t = NewTexture(LayerFormat, WindowWidth, WindowHeight, TargetUsage);
            return t;
        }

        void Show(id<MTLTexture> image, bool paced, dispatch_semaphore_t release)
        {
            @autoreleasepool
            {
                id<CAMetalDrawable> drawable = [layer nextDrawable];
                // fenêtre redimensionnée entre-temps : cette image n'a plus la bonne taille
                if (!drawable || drawable.texture.width != image.width || drawable.texture.height != image.height)
                {
                    if (release)
                        dispatch_semaphore_signal(release);
                    return;
                }
                id<MTLCommandBuffer> c = [queue commandBuffer];
                c.label = @"affichage";
                id<MTLBlitCommandEncoder> blit = [c blitCommandEncoder];
                [blit copyFromTexture:image toTexture:drawable.texture];
                [blit endEncoding];
                TrackPresent(drawable);
                if (paced)
                    [c presentDrawable:drawable afterMinimumDuration:1.0 / 120.0];
                else
                    [c presentDrawable:drawable];
                if (release)
                    [c addCompletedHandler:^(id<MTLCommandBuffer>) { dispatch_semaphore_signal(release); }];
                [c commit];
            }
        }

        // DMC3_TEST_HIDE=1 : cache et remontre la fenêtre toutes les 2 secondes, comme un Cmd+Tab
        void TestHide()
        {
            static const bool on = Flag("DMC3_TEST_HIDE", false);
            static uint32_t frames = 0;
            if (!on || !style::DanteActive() || ++frames % 120)
                return;
            const bool hide = !(SDL_GetWindowFlags(window) & SDL_WINDOW_HIDDEN);
            hide ? SDL_HideWindow(window) : SDL_ShowWindow(window);
            fprintf(stderr, "[test] fenêtre %s\n", hide ? "cachée" : "visible");
        }

        void Report()
        {
            static uint64_t next = 0;
            const uint64_t now = SDL_GetTicksNS();
            if (now < next)
                return;
            next = now + 1000000000ull;
            std::lock_guard lock(timing.mutex);
            const double span = timing.last - timing.shownSince;
            if (timing.frames)
            {
                const double n = timing.frames, *g = timing.gpu;
                fprintf(stderr, "[metal] GPU %.2f ms (scène %.2f, remaster %.2f, agrandir %.2f, générer %.2f, interface %.2f) ; écran%s : %.1f images/s, plus "
                    "long écart %.1f ms ; mouvement : %u/%u dessins ; %.1f copies évitées\n", (g[0] + g[1] + g[2] + g[3] + g[4]) / n, g[0] / n, g[1] / n, g[2] / n, g[3] / n, g[4] / n,
                    SDL_GetWindowFlags(window) & SDL_WINDOW_OCCLUDED ? " (fenêtre cachée)" : "",
                    span > 0 && timing.shown > 1 ? (timing.shown - 1) / span : 0.0, timing.longest * 1000, fx.matched, fx.perspectiveDraws, copies.skipped / n);
            }
            copies.skipped = 0;
            // Avec la génération, deux images par 60e de seconde : au-delà, le jeu ralentirait. Quand la puce faiblit (chaleur, autre
            // app), le remaster s'allège tout de suite ; si cela ne suffit pas, la scène perd un cran. Tout revient quand la puce a de
            // nouveau de la marge. Rien de cela pendant un banc d'essai, ni pour une seconde presque vide (chargement, capture).
            static int overloaded = 0, relaxed = 0, patience = 10;   // patience : secondes de marge avant de remonter, triplée à chaque rechute
            static float asked = 0;   // définition demandée, à retrouver
            const double total = timing.frames ? (timing.gpu[0] + timing.gpu[1] + timing.gpu[2] + timing.gpu[3] + timing.gpu[4]) / timing.frames : 0;
            // moins de 50 images : soit la seconde est presque vide, soit le GPU n'arrive plus à suivre, et c'est là qu'il faut agir
            const bool counts = generating && !FastForward() && (timing.frames >= 50 || total * timing.frames > 800) && !getenv("DMC3_BENCH");
            overloaded = counts && total > 15.3 ? overloaded + 1 : 0;   // mesuré : le 120 décroche à partir de là
            relaxed = counts && total < (rm.light ? 13.9 : 13.4) ? relaxed + 1 : 0;
            if (rm.level >= 3 && !rm.noRays && counts && total > 22 && timing.gpu[LightStage] / timing.frames > 10)
            {
                rm.noRays = true;
                patience = std::min(patience * 3, 300);
                fprintf(stderr, "[remaster] scène trop lourde (%.1f ms) : sans ray tracing\n", total);
            }
            else if (rm.level >= 3 && !rm.light && counts && total > 15.0)
            {
                rm.light = true;
                fprintf(stderr, "[remaster] GPU chargé (%.1f ms) : un rayon par pixel\n", total);
            }
            else if (overloaded >= 2 && sceneScale > 1)
            {
                overloaded = 0;
                asked = std::max(asked, sceneScale);
                patience = std::min(patience * 3, 300);
                sceneScale = std::max(1.0f, sceneScale - 0.125f);
                fprintf(stderr, "[metalfx] GPU saturé (%.1f ms) : scène réduite à %.0fp\n", total, sceneScale * 720);
            }
            else if (relaxed >= patience && sceneScale < asked)
            {
                relaxed = 0;
                sceneScale = std::min(asked, sceneScale + 0.125f);
                fprintf(stderr, "[metalfx] de la marge (%.1f ms) : scène remontée à %.0fp\n", total, sceneScale * 720);
            }
            else if (relaxed >= patience && rm.noRays)
            {
                relaxed = 0;
                rm.noRays = false;
                fprintf(stderr, "[remaster] de la marge (%.1f ms) : ray tracing remis\n", total);
            }
            else if (relaxed >= patience && rm.light)
            {
                relaxed = 0;
                rm.light = false;
                fprintf(stderr, "[remaster] de la marge (%.1f ms) : deux rayons par pixel\n", total);
            }
            std::fill(timing.gpu, timing.gpu + StageCount, 0.0);
            timing.longest = 0;
            timing.frames = timing.shown = 0;
        }
    }

    void EnsureWindow()
    {
        if (window)
            return;
        if (getenv("DMC3_TOUCH"))
            SDL_SetHint(SDL_HINT_MOUSE_TOUCH_EVENTS, "1");
        if (!SDL_Init(SDL_INIT_VIDEO | SDL_INIT_GAMEPAD))
        {
            fprintf(stderr, "[metal] SDL_Init : %s\n", SDL_GetError());
            std::abort();
        }
        if (const char* size = getenv("DMC3_WINDOW"))
            sscanf(size, "%dx%d", &WindowWidth, &WindowHeight);
        // plein écran Retina par défaut ; fenêtre pour les tests ou avec DMC3_WINDOW. F11 ou Cmd+F bascule.
        const bool windowed = !getenv("DMC3_FULLSCREEN") && (getenv("DMC3_WINDOW") || getenv("DMC3_INPUT_SCRIPT") || getenv("DMC3_WINDOWED"));
        window = SDL_CreateWindow("DMC3", WindowWidth, WindowHeight, SDL_WINDOW_METAL | SDL_WINDOW_RESIZABLE |
            SDL_WINDOW_HIGH_PIXEL_DENSITY | (getenv("DMC3_BENCH") ? SDL_WINDOW_ALWAYS_ON_TOP : 0) | (windowed ? 0 : SDL_WINDOW_FULLSCREEN));
        if (!windowed)
            SDL_HideCursor();
        if (getenv("DMC3_FULLSCREEN"))   // essai lancé depuis un terminal : passer vraiment devant
            [NSApp activateIgnoringOtherApps:YES];
        view = window ? SDL_Metal_CreateView(window) : nullptr;
        device = MTLCreateSystemDefaultDevice();
        if (!view || !device)
        {
            fprintf(stderr, "[metal] fenêtre ou GPU indisponible : %s\n", SDL_GetError());
            std::abort();
        }
        layer = (__bridge CAMetalLayer*)SDL_Metal_GetLayer(view);
        layer.device = device;
        layer.pixelFormat = LayerFormat;
        layer.framebufferOnly = NO;   // copie directe de l'image finale
        layer.maximumDrawableCount = 3;
        layer.displaySyncEnabled = !getenv("DMC3_NO_VSYNC");
        queue = [device newCommandQueue];
        inFlight = dispatch_semaphore_create(FramesInFlight);
        finalsFree = dispatch_semaphore_create(FinalCount);
        presentation = dispatch_queue_create("affichage", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INTERACTIVE, 0));
        const uint32_t white = 0xFFFFFFFF;
        whiteTexture = CreateImage(ColorFormat, 1, 1, &white, 4, false);
        CreateOverlay();
        rm.ready = remaster::Init(device);
        hdtextures::Init(device);
        if (const char* e = getenv("DMC3_REMASTER"); rm.ready)
        {
            rm.level = std::clamp(e && *e ? atoi(e) : RemasterLevels, 0, remaster::SupportsRays() ? RemasterLevels : 2);
            rm.chosen = rm.level ? rm.level : RemasterLevels;
        }
        if (const char* e = getenv("DMC3_SCALE"))
            sceneScale = std::clamp(float(atof(e)), 0.5f, 4.0f);
        if (const char* e = getenv("DMC3_OUTPUT_SCALE"))
            forcedOutput = std::clamp(float(atof(e)), 0.0f, 4.0f);
        upscaling = Flag("DMC3_METALFX", true) && [MTLFXTemporalScalerDescriptor supportsDevice:device];
        generating = false;
        if (@available(macOS 26.0, *))
            generating = Flag("DMC3_FRAMEGEN", false) && [MTLFXFrameInterpolatorDescriptor supportsDevice:device];
        SDL_GetWindowSizeInPixels(window, &WindowWidth, &WindowHeight);
        UpdateOutputScale();
        const SDL_DisplayMode* mode = SDL_GetCurrentDisplayMode(SDL_GetDisplayForWindow(window));
        fprintf(stderr, "[metal] %s, fenêtre %dx%d, écran %.0f Hz, scène x%.2f, MetalFX %s, génération d'images %s\n", device.name.UTF8String,
            WindowWidth, WindowHeight, mode ? mode->refresh_rate : 0.0f, Scale(), upscaling ? "oui" : "non", generating ? "oui" : "non");
        WarmPipelines();
        // Cmd + touche de musique (F8 = lecture/pause, F7 = précédent) sans appuyer sur fn
        [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskSystemDefined handler:^NSEvent*(NSEvent* event) {
            if (event.subtype != 8 || !(event.modifierFlags & NSEventModifierFlagCommand))
                return event;
            const int key = int((event.data1 & 0xFFFF0000) >> 16);
            const bool down = ((event.data1 & 0xFF00) >> 8) == 0xA, repeat = event.data1 & 1;
            if (key != 16 && key != 18 && key != 20)   // lecture, précédent, retour rapide
                return event;
            if (down && !repeat)
                Toggle(key == 16);
            return nil;
        }];
        StartFrameEffects();
    }

    void Clear(const Target& target, uint32_t flags, const float color[4], float z, uint32_t stencil)
    {
        EnsureWindow();
        if (skipFrame)
            return;
        @autoreleasepool
        {
            // profondeur seule sur la cible de la scène : l'interface commence
            if (WantMotion() && (flags & 0x3F) == 0x10 && IsMain(target) && !fx.afterScene && fx.perspectiveDraws > 0)
                FinishScene(target);
            Op op;
            op.kind = Op::ClearOp;
            op.target = target;
            op.flags = flags;
            op.stencil = stencil;
            op.z = z;
            memcpy(op.color, color, sizeof(op.color));
            Submit(std::move(op));
        }
    }

    void Draw(const DrawCall& call)
    {
        EnsureWindow();
        if (skipFrame || !call.vs || !call.ps || call.vertexCount == 0)
            return;
        const RenderState& state = call.state;
        const bool triangles = call.primitive == 4 || call.primitive == 5 || call.primitive == 6 || call.primitive == 13;
        if (triangles && state.cullFront && state.cullBack)
            return;
        if (!triangles && (call.primitive == 0 || call.primitive > 3))
        {
            static int warned = 0;
            if (warned++ < 8)
                fprintf(stderr, "[metal] type de primitive %u non pris en charge\n", call.primitive);
            return;
        }
        @autoreleasepool
        {
        gpu::profile.draws++;
        Op op;
        op.target = call.target;
        op.state = state;
        op.pipeline.vs = ShaderHash(call.vs);
        op.pipeline.ps = ShaderHash(call.ps);
        op.pipeline.blend = state.blend.enable ? state.blend.control & 0x1FFF1FFF : 0x00010001;
        // couleur opaque, transparence multipliée par une constante (tout le décor) : fait dans le shader, sans mélange. Le GPU peut alors
        // ne calculer que les pixels visibles
        if (op.pipeline.blend == 0x000E0001)
        {
            op.pipeline.blend = 0x00010001;
            op.pipeline.alphaScale = 1;
            op.uniforms.alphaScale = state.blend.constant[3];
        }
        op.pipeline.colorMask = uint8_t(state.colorMask);
        op.pipeline.alphaFunc = state.blend.alphaTest ? uint8_t(state.blend.alphaFunc) : 7;
        op.pipeline.hasColor = call.target.color != 0;
        op.pipeline.hasDepth = call.target.depth != 0;

        memcpy(op.uniforms.bools, call.bools, sizeof(op.uniforms.bools));
        op.uniforms.alphaRef = state.blend.alphaRef;
        memcpy(op.uniforms.clip, state.clipPlane, sizeof(op.uniforms.clip));
        op.uniforms.wide = 1;
        if (ActiveMode < 0)
            ActiveMode = touch::DisplayMode();
        const bool wideTarget = IsWide(call.target);
        if (ActiveMode == 3 && WindowWidth * 9 > WindowHeight * 16 && wideTarget)
            op.uniforms.wide = 16.0f * WindowHeight / (9.0f * WindowWidth);
        // même décalage pour toutes les cibles qui suivent la caméra (les ombres sont calculées en demi-définition)
        if (upscaling && !fx.afterScene && wideTarget)
        {
            op.uniforms.jitter[0] = 2 * fx.jitterX / (1280 * Scale());
            op.uniforms.jitter[1] = -2 * fx.jitterY / (720 * Scale());
            // textures à la finesse de l'image de sortie : l'accumulation temporelle reconstruit le détail sans scintillement
            if (state.depthTest)
                op.uniforms.lod = std::log2(Scale() / fx.outScale) - 0.5f;
        }

        if (rm.level && WantMotion() && !fx.afterScene && !rm.camera.valid && state.depthTest && IsMain(call.target))
        {
            dmc3::ReadCamera(call, op.uniforms.wide, rm.camera);
            rm.color = call.target.color;
            rm.depth = call.target.depth;
            rm.camera.valid = rm.camera.valid && remaster::ScreenToWorld(rm.camera, rm.world);
        }

        if (rm.level && !fx.afterScene && !rm.world3d.valid && call.vs->relativeConstants && state.depthTest && IsMain(call.target))
            dmc3::ReadCamera(call, op.uniforms.wide, rm.world3d);

        // constantes tassées (voir PackConstants)
        static std::vector<float> packed;
        auto pack = [&](const xenos::Shader& s, const float* constants) {
            packed.resize(std::max<size_t>(s.constantList.size(), 1) * 4);
            for (size_t i = 0; i < s.constantList.size(); i++)
                memcpy(&packed[i * 4], constants + s.constantList[i] * 4, 16);
        };
        auto upload = [&](const std::vector<float>& data) {
            Slice s = Allocate(data.size() * 4);
            memcpy(s.data, data.data(), data.size() * 4);
            return Op::Bind{ s.buffer, s.offset };
        };
        pack(*call.ps, call.psConstants);
        op.psConstants = upload(packed);
        pack(*call.vs, call.vsConstants);
        op.vsConstants = upload(packed);

        const uint64_t textureStart = SDL_GetTicksNS();
        ForgetFreed();
        op.textureMask = call.ps->textureMask & 0xFFFF;
        op.needsSizes = call.ps->msl.find("textureSize(") != std::string::npos;
        for (uint32_t i = 0; i < 16; i++)
            if (op.textureMask >> i & 1)
            {
                op.textures[i] = call.textures[i];
                if (auto r = resolved.find(call.textures[i].address); r == resolved.end() || r->second.stale)
                    op.images[i] = Upload(call.textures[i], i == 0 ? &op.hd : nullptr);
            }
        gpu::profile.textures += SDL_GetTicksNS() - textureStart;
        if (dumpTexturesRequested)
            DumpTexture(op, call.psKey);

        const uint64_t submitStart = SDL_GetTicksNS();
        const size_t count = std::min<size_t>(call.vs->fetches.size(), 16);
        op.vertexBuffers.resize(count * 2);
        for (size_t i = 0; i < count; i++)
        {
            VertexStream& s = const_cast<VertexStream&>(*call.streams[i]);
            BindStream(s);
            op.vertexBuffers[i] = { (__bridge id<MTLBuffer>)s.gpu.buffer, s.gpu.offset + call.streamOffsets[i] };
            op.vertexBuffers[count + i] = op.vertexBuffers[i];
        }
        if (WantMotion() && IsMain(call.target) && !fx.afterScene)
        {
            op.pipeline.motion = 1;
            op.vsPrevious = op.vsConstants;
            if (state.depthTest)
            {
                const uint64_t identity = DrawIdentity(call), memory = DrawMemory(call);
                std::vector<DrawRecord>& twins = drawsNow[identity];
                fx.perspectiveDraws++;
                const DrawRecord* before = PreviousDraw(identity, memory, packed, twins.size());
                if (before && before->streams.size() == count)
                {
                    op.vsPrevious = upload(before->constants);
                    std::copy(before->streams.begin(), before->streams.end(), op.vertexBuffers.begin() + count);
                    op.pipeline.motionWrite = state.depthWrite;
                    fx.matched++;
                }
                else
                {
                    fx.unmatched++;
                    if (DebugFrame())
                        fprintf(stderr, "[metalfx] nouveau : VS %016llX PS %016llX prim %u, %u sommets, z %d/%d\n", (unsigned long long)call.vsKey,
                            (unsigned long long)call.psKey, call.primitive, call.vertexCount, state.depthTest, state.depthWrite);
                }
                twins.push_back({ packed, { op.vertexBuffers.begin(), op.vertexBuffers.begin() + count }, memory });
            }
        }

        op.vertices = call.vertexCount;
        op.uniforms.skin = call.vs->relativeConstants ? 1.0f : 0.0f;   // squelette : un personnage
        if (rm.level >= 3 && call.indices && state.depthWrite && dmc3::InScene(*call.vs) && triangles && IsMain(call.target) && !fx.afterScene)
        {
            op.triangles = Triangles(*call.indices, call.primitive);
            op.constantBytes = uint32_t(packed.size() * 4);
            // sans squelette (un personnage figé un instant n'est pas du décor), et sommets dans leur propre tampon
            bool lasting = !call.vs->relativeConstants;
            uint64_t key = Mix(Mix(op.pipeline.vs, call.vertexCount), triangleLists[call.indices].hash);
            for (size_t i = 0; i < count; i++)
            {
                lasting &= call.streams[i]->gpu.owned;
                if (lasting)
                    key = Mix(Mix(key, ContentHash(*call.streams[i])), call.streamOffsets[i]);
            }
            for (size_t i = 0; i < call.vs->constantList.size(); i++)
            {
                const uint32_t c = call.vs->constantList[i];
                if (dmc3::FollowsCamera(c))
                    continue;
                uint64_t w[2];
                memcpy(w, &packed[i * 4], 16);
                key = Mix(Mix(key, w[0]), w[1]);
            }
            op.rayKey = lasting ? key | 1 : 0;
        }
        if (call.indices)
        {
            IndexStream& s = const_cast<IndexStream&>(*call.indices);
            BindIndices(s, call.primitive);
            op.indices = (__bridge id<MTLBuffer>)s.gpu.buffer;
            op.count = s.glCount;
        }
        else if (call.primitive == 13 || call.primitive == 5)
        {
            op.indices = SequenceIndices(call.primitive, call.vertexCount);
            op.count = call.primitive == 13 ? call.vertexCount / 4 * 6 : call.vertexCount >= 3 ? (call.vertexCount - 2) * 3 : 0;
        }
        else
            op.count = call.vertexCount;
        op.primitive = call.primitive == 1 ? MTLPrimitiveTypePoint : call.primitive == 2 ? MTLPrimitiveTypeLine
            : call.primitive == 3 ? MTLPrimitiveTypeLineStrip : call.primitive == 6 ? MTLPrimitiveTypeTriangleStrip : MTLPrimitiveTypeTriangle;
        if (DebugFrame())
            fprintf(stderr, "[debug] dessin : prim %u, %u sommets, cible %08X %ux%u prof. %08X, blend %d %08X, z %d/%d f%u, masque %X, "
                "stencil %d, PS %016llX\n", call.primitive, op.count, call.target.color, call.target.width, call.target.height, call.target.depth,
                state.blend.enable, state.blend.control, state.depthTest, state.depthWrite, state.depthFunc, state.colorMask, state.stencil.enable,
                (unsigned long long)call.psKey);
        if (op.count)
            Submit(std::move(op));
        gpu::profile.submit += SDL_GetTicksNS() - submitStart;
        }
    }

    void Resolve(const Target& target, uint32_t destAddress, uint32_t destWidth, uint32_t destHeight, bool depth)
    {
        EnsureWindow();
        if (skipFrame || !destWidth || !destHeight)
            return;
        @autoreleasepool
        {
            if (DebugFrame())
                fprintf(stderr, "[debug] resolve %08X -> %08X %ux%u%s\n", depth ? target.depth : target.color, destAddress, destWidth, destHeight,
                    depth ? " profondeur" : "");
            // pendant l'enregistrement, la destination doit déjà être connue comme cible du jeu pour les dessins suivants
            ForgetFreed();
            resolved[destAddress].stale = false;
            Op op;
            op.kind = Op::ResolveOp;
            op.target = target;
            op.destAddress = destAddress;
            op.destWidth = destWidth;
            op.destHeight = destHeight;
            op.depth = depth;
            Submit(std::move(op));
        }
    }

    void Forget(VertexStream& s)
    {
        streamHashes.erase(&s);
        if (s.gpu.owned)
            Discard(s.gpu.buffer);
        s.gpu = {};
    }

    void Forget(IndexStream& s)
    {
        triangleLists.erase(&s);
        Discard(s.gpu.buffer);
        s.gpu = {};
    }

    void RequestScreenshot(const char* name)
    {
        requestedShot = name;
        forcedDebugFrame = currentFrame + 1;
        if (getenv("DMC3_DUMP_TEXTURES"))
            dumpTexturesRequested = true;
    }

    bool DetailedFrame() { return DebugFrame(); }

    // 2 : avant / après, 3 : niveau suivant
    static void ToggleRemaster(int what)
    {
        if (!rm.ready)
            return;
        if (what == 3)
            rm.chosen = rm.level = rm.level % RemasterLevels + 1;
        else
            rm.level = rm.level ? 0 : rm.chosen;
        rm.lastLit = 0;
        fx.reset = true;   // l'ancienne image n'a plus les mêmes couleurs
        static NSString* const Names[] = { @"image d'origine", @"lumière", @"lumière, textures HD et relief", @"lumière, textures HD, relief et ray tracing" };
        @autoreleasepool
        {
            ShowNotice(@"Remaster", rm.level != 0, Names[rm.level]);
        }
        fprintf(stderr, "[remaster] niveau %d\n", rm.level);
    }

    void Toggle(int what)
    {
        if (what >= 2)
            return ToggleRemaster(what);
        const bool canGenerate = [] {
            if (@available(macOS 26.0, *))
                return bool([MTLFXFrameInterpolatorDescriptor supportsDevice:device]);
            return false;
        }();
        if (what == 0)
            upscaling = !upscaling && [MTLFXTemporalScalerDescriptor supportsDevice:device];
        else
            generating = !generating && canGenerate;
        fx.reset = true;
        // l'image suivante est déjà préparée avec l'ancien réglage : la définition de sortie et le décalage doivent suivre
        UpdateOutputScale();
        StartFrameEffects();
        @autoreleasepool
        {
            if (what == 1)
                ShowNotice(@"Génération d'images", generating, generating ? @"120 images/s" : @"60 images/s");
            else
                ShowNotice(@"Upscaling MetalFX", upscaling, @"");
        }
        fprintf(stderr, "[metalfx] agrandissement %s, génération d'images %s\n", upscaling ? "activé" : "coupé", generating ? "activée" : "coupée");
    }

    void BeforePresent()
    {
        EnsureWindow();
        static const bool dump = Flag("DMC3_DUMP_TEXTURES", false);
        dumpTexturesRequested = dump && !ListedShot(currentFrame + 2).empty();
    }

    void PresentImage(uint64_t frame, uint32_t frontBuffer)
    {
        @autoreleasepool
        {
        const bool withInterface = fx.recording;   // une scène a été traitée : l'interface reste à jouer
        std::vector<std::string> wanted;
        if (!requestedShot.empty())
            wanted.push_back(ShotPath(requestedShot));
        if (const std::string shot = ListedShot(frame); !shot.empty())
            wanted.push_back(ShotPath(shot));
        requestedShot.clear();
        if (freezing && withInterface && !wanted.empty())
        {
            ShootLevels(wanted[0], frontBuffer);
            generatedThisFrame = false;
            wanted.clear();
        }

        // Rien à l'écran pendant l'avance rapide des tests, ni quand l'affichage est en retard : fenêtre cachée, macOS fait
        // attendre une image d'écran jusqu'à une seconde, et le jeu ne doit jamais attendre avec lui
        const bool hidden = FastForward() || dispatch_semaphore_wait(finalsFree, DISPATCH_TIME_NOW) != 0;
        const CGSize size = CGSizeMake(WindowWidth, WindowHeight);
        if (!CGSizeEqualToSize(layer.drawableSize, size))
            layer.drawableSize = size;
        UpdateVideo();

        auto show = [&](bool generated) {
            for (const std::string& path : wanted)
            {
                id<MTLTexture> copy = NewTexture(LayerFormat, WindowWidth, WindowHeight, TargetUsage);
                Compose(copy, frontBuffer);
                QueueShot(generated ? path + "_generee" : path, copy);
            }
            if (!hidden)
                Compose(FinalTexture(generated), frontBuffer);
        };
        bool showGenerated = false;
        fx.recording = false;
        if (withInterface)
        {
            std::vector<char> keepReal, keepGenerated;
            RemoveDeadResolves(frontBuffer, keepReal, keepGenerated);
            if (!wanted.empty() && Flag("DMC3_LOG_INTERFACE", false))
                for (size_t i = 0; i < ops.size(); i++)
                {
                    const Op& op = ops[i];
                    fprintf(stderr, "[interface] %s cible %08X %ux%u, %u sommets, vers %08X, image %d, générée %d, mélange %08X, lit", op.kind == Op::DrawOp ? "dessin"
                        : op.kind == Op::ClearOp ? "effacement" : op.depth ? "copie profondeur" : "copie", op.target.color, op.target.width, op.target.height,
                        op.count, op.destAddress, keepReal[i], keepGenerated[i], op.pipeline.blend);
                    for (uint32_t t = 0; t < 16; t++)
                        if (op.textureMask >> t & 1)
                            fprintf(stderr, " %s%08X", op.images[t] ? "" : "écran:", op.textures[t].address);
                    fprintf(stderr, "\n");
                }
            if (generatedThisFrame && !videoActive)
            {
                Replay(fx.generated, keepGenerated, true);
                show(true);
                showGenerated = true;
            }
            Replay(fx.history[renderFrame % 3], keepReal, !generating)   /* la génération relit la scène à l'image suivante */;
        }
        show(false);
        if (withInterface)
        {
            colorSurfaces[fx.mainColor].texture = fx.scene;
            colorSurfaces[fx.mainColor].scale = Scale();
        }
        if (withInterface && !wanted.empty() && getenv("DMC3_DUMP_MOTION"))
            QueueShot(wanted[0] + "_scene", fx.history[renderFrame % 3]);
        generatedThisFrame = false;

        id<MTLCommandBuffer> done = Commands();
        dispatch_semaphore_t semaphore = inFlight, release = finalsFree;
        id<MTLTexture> real = hidden ? nil : finals[finalIndex].real;
        id<MTLTexture> generated = !hidden && showGenerated ? finals[finalIndex].generated : nil;
        [done addCompletedHandler:^(id<MTLCommandBuffer> b) {
            if (real)
                dispatch_async(presentation, ^{
                    if (generated)
                        Show(generated, true, nil);
                    Show(real, generated != nil, release);
                });
            dispatch_semaphore_signal(semaphore);
        }];
        Flush(InterfaceStage);
        if (!shots.empty())
        {
            [done waitUntilCompleted];
            WriteShots();
        }
        Report();
        if (auto it = resolved.find(frontBuffer); it != resolved.end())
            it->second.stale = false;   // affichée en ce moment
        DropStale();

        if (!hidden)
            finalIndex = (finalIndex + 1) % FinalCount;

        // image suivante
        Bench();
        TestHide();
        std::swap(drawsBefore, drawsNow);
        drawsNow.clear();
        drawsBeforeFrame = renderFrame;
        currentFrame = frame;
        renderFrame++;
        dispatch_semaphore_wait(inFlight, DISPATCH_TIME_FOREVER);
        arenaIndex = (arenaIndex + 1) % ArenaCount;
        Arena& a = arenas[arenaIndex];
        a.page = a.used = 0;
        for (void* p : a.garbage)
            CFRelease(p);
        a.garbage.clear();

        SDL_GetWindowSizeInPixels(window, &WindowWidth, &WindowHeight);
        const int mode = touch::DisplayMode();
        ActiveMode = mode;
        OutW = WindowWidth;
        OutH = WindowWidth * 9 / 16;
        if (mode == 0 || mode == 3)
            OutH = WindowHeight;
        else if (mode == 1 && OutH > WindowHeight)
        {
            OutH = WindowHeight;
            OutW = WindowHeight * 16 / 9;
        }
        OutX = (WindowWidth - OutW) / 2;
        OutY = (WindowHeight - OutH) / 2;
        UpdateOutputScale();
        StartFrameEffects();
        static const bool levels = Flag("DMC3_SCREENSHOT_LEVELS", false);
        if (levels && rm.level)
            rm.level = RemasterLevels;   // relever aussi les triangles
        freezing = levels && !ListedShot(currentFrame + 1).empty();
        frozen.clear();
        }
    }
}
