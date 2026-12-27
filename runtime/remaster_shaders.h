// Shaders du remaster (voir remaster.h). Les couleurs du jeu sont en gamma ; les calculs de lumière se font en linéaire.
#pragma once

inline const char* RemasterSource = R"(#include <metal_stdlib>
#include <metal_raytracing>
using namespace metal;

struct Frame
{
    float4 kx, ky, kw, k0;            // monde = kx * X + ky * Y + kw * W + k0, avec X = x écran * W, Y = y écran * W
    float4x4 clip;                    // monde -> écran, sans le décalage de MetalFX
    float2 size, texel;               // scène
    float2 jitter;                    // en coordonnées écran (-1..1)
    float a, b;                       // profondeur du jeu : W = b / (profondeur - a)
    uint frame, reset, debug, material, samples, parts, aura, hits;
    float power, white, pad1, pad2;   // power : force de l'aura, 0 (calme) à 1 ; white : celle de l'aura de lumière, faible quand l'arme n'est pas en main
};
struct Impact { float4 at, how; };    // point du monde et force ; sorte d'aura, âge en images, tirage
constant float Relief = 0.95;         // force du relief : au-delà, le crépi devient du gravier
constant float Far = 20000.0;         // au-delà : ciel, décor lointain

inline float3 ToLinear(float3 c) { return c * c; }
inline float3 ToGamma(float3 c) { return sqrt(max(c, 0.0)); }
inline float Luma(float3 c) { return dot(c, float3(0.2126, 0.7152, 0.0722)); }
inline float Noise(float2 p, uint frame)   // bruit réparti (interleaved gradient noise), décalé à chaque image
{
    p += 5.588238 * float(frame % 64);
    return fract(52.9829189 * fract(dot(p, float2(0.06711056, 0.00583715))));
}
// deux tirages indépendants par pixel : chacun avance à son propre pas (suite R2). Au même pas, ils restaient liés et l'image immobile
// se couvrait de rayures diagonales
inline float2 Noise2(float2 p, uint frame, uint k)
{
    float2 still = float2(Noise(p, 0), Noise(p.yx + 47.0, 0));
    // un pixel n'est calculé qu'une image sur quatre (Sparse) : la suite compte ses passages, pas les images. Quatre pas de R2 font
    // presque un tour complet (3,02) : compté en images, le tirage ne bougeait plus et laissait un damier
    uint n = (frame >> 2) % 1024 + (frame & 3) * 101 + k * 1531;
    return fract(still + float2(0.7548776662, 0.5698402910) * float(n));
}
inline float Distance(constant Frame& f, float depth) { return depth <= max(f.a, 0.0) + 1e-7 ? 1e6 : f.b / (depth - f.a); }
inline float3 World(constant Frame& f, float2 uv, float w)
{
    float2 p = (float2(uv.x, 1.0 - uv.y) * 2.0 - 1.0 - f.jitter) * w;
    return f.kx.xyz * p.x + f.ky.xyz * p.y + f.kw.xyz * w + f.k0.xyz;
}
// position à l'écran (0..1) et distance d'un point du monde
inline float3 Screen(constant Frame& f, float3 world)
{
    float4 c = f.clip * float4(world, 1.0);
    float2 p = c.xy / c.w + f.jitter;
    return float3(p.x * 0.5 + 0.5, 0.5 - p.y * 0.5, c.w);
}

constexpr sampler Nearest(filter::nearest, address::clamp_to_edge);
constexpr sampler Linear(filter::linear, mip_filter::linear, address::clamp_to_edge);

// 1. moitié de la définition : distance, normale, couleur linéaire
kernel void prepare(uint2 id [[thread_position_in_grid]], constant Frame& f [[buffer(0)]],
    texture2d<float> color [[texture(0)]], depth2d<float> depth [[texture(1)]],
    texture2d<float, access::write> outDistance [[texture(2)]], texture2d<float, access::write> outNormal [[texture(3)]],
    texture2d<float, access::write> outColor [[texture(4)]])
{
    int2 p = int2(id) * 2, last = int2(f.size) - 1;
#define dist(o) Distance(f, depth.read(uint2(clamp(p + (o), int2(0), last))))
#define at(o, w) World(f, (float2(p + (o)) + 0.5) * f.texel, w)
    float w = dist(int2(0));
    // le voisin le plus proche en profondeur de chaque côté : pas de fausse normale au bord des objets
    float l = dist(int2(-1, 0)), r = dist(int2(1, 0)), u = dist(int2(0, -1)), d = dist(int2(0, 1));
    float l2 = dist(int2(-2, 0)), r2 = dist(int2(2, 0)), u2 = dist(int2(0, -2)), d2 = dist(int2(0, 2));
    float3 c = at(int2(0), w);
    // extrapolation en 1/w (exacte sur un plan)
    float iw = 1.0 / w;
    bool left = abs(2.0 / l - 1.0 / l2 - iw) < abs(2.0 / r - 1.0 / r2 - iw), up = abs(2.0 / u - 1.0 / u2 - iw) < abs(2.0 / d - 1.0 / d2 - iw);
    float3 h = left ? c - at(int2(-1, 0), l) : at(int2(1, 0), r) - c;
    float3 v = up ? c - at(int2(0, -1), u) : at(int2(0, 1), d) - c;
    float3 n = normalize(cross(v, h));
    if (dot(n, f.k0.xyz - c) < 0.0) n = -n;
    outDistance.write(float4(min(w, 60000.0)), id);
    outNormal.write(float4(w > Far ? float3(0.0) : n, 0.0), id);
    float3 sum = 0.0;
    for (int y = 0; y < 2; y++) for (int x = 0; x < 2; x++)
        sum += ToLinear(color.read(uint2(min(p + int2(x, y), last))).rgb);
    outColor.write(float4(sum * 0.25, 1.0), id);
}

// les calculs lourds se font sur un pixel sur quatre, jamais le même : ici, celui que représente la case q cette fois-ci
inline int2 Sparse(int2 q, uint frame) { return q * 2 + int2(frame & 1, ((frame >> 1) ^ frame) & 1); }

// ombre de contact : un court trajet vers le haut (les lampes), dans l'image, toujours dans la même direction : sinon, des points, pour poser pieds et objets sur le sol (1 : dans l'ombre)
inline float Contact(constant Frame& f, texture2d<float> distances, float3 P, float3 N, float w, float random)
{
    float3 to = normalize(float3(0.15, 0.80, 0.10) + N * 0.35), start = P + N * (0.8 + w * 0.0012);
    float3 s0 = Screen(f, start), s1 = Screen(f, start + to * 42.0);
    for (int i = 0; i < 8; i++)
    {
        float t = (float(i) + random) / 8.0;
        float3 q = mix(s0, s1, t);
        float gap = q.z - distances.sample(Nearest, q.xy).x;
        if (gap > 1.0 + w * 0.0015 && gap < 30.0) return 1.0 - t * t;
    }
    return 0.0;
}

// 2. occultation (alpha) et lumière rebondie (couleur), par horizons dans l'image
kernel void occlusion(uint2 cell [[thread_position_in_grid]], constant Frame& f [[buffer(0)]],
    texture2d<float> distances [[texture(0)]], texture2d<float> normals [[texture(1)]], texture2d<float> color [[texture(2)]],
    texture2d<float, access::write> out [[texture(3)]], texture2d<float, access::write> outTowards [[texture(4)]])
{
    uint2 id = min(uint2(Sparse(int2(cell), f.frame)), uint2(distances.get_width(), distances.get_height()) - 1);
    float2 texel = 1.0 / float2(distances.get_width(), distances.get_height());
    float2 uv = (float2(id) + 0.5) * texel;
    float w = distances.read(id).x;
    if (w > Far) { out.write(float4(0, 0, 0, 1), cell); outTowards.write(float4(0.0), cell); return; }
    float3 N = normals.read(id).xyz, P = World(f, uv, w), V = normalize(f.k0.xyz - P);
    float3 right = normalize(f.kx.xyz), top = normalize(f.ky.xyz);
    constexpr float Radius = 110.0, Reach = 420.0;   // unités du jeu : un personnage mesure environ 170
    constexpr int Slices = 1, Steps = 7;
    // rayon à l'écran, en fraction de la hauteur
    float pixels = Reach / (w * length(f.ky.xyz)) * 0.5;
    float2 random = Noise2(float2(cell), f.frame, 0);
    float n1 = random.x, n2 = random.y;
    float visibility = 0.0;
    float3 light = 0.0, towards = 0.0;   // towards : d'où vient la lumière, pondéré par sa force
    for (int s = 0; s < Slices; s++)
    {
        float phi = (float(s) + n1) * M_PI_F / float(Slices), cs = cos(phi), sn = sin(phi);
        float3 dir = right * cs + top * sn;
        float3 axis = normalize(cross(dir, V)), ortho = dir - V * dot(dir, V);
        float3 flat = N - axis * dot(N, axis);
        float size = max(length(flat), 1e-4);
        float cosN = clamp(dot(flat, V) / size, -1.0, 1.0);
        float n = sign(dot(ortho, flat)) * acos(cosN);
        for (int side = 0; side < 2; side++)
        {
            float way = side ? 1.0 : -1.0;
            float low = cos(n + way * M_PI_2_F), horizon = low, glow = low;
            for (int i = 0; i < Steps; i++)
            {
                float t = (float(i) + n2) / float(Steps);
                t = max(t * t, 0.004 * float(i + 1));
                float2 offset = float2(cs * f.size.y / f.size.x, -sn) * way * t * pixels;
                float2 suv = uv + offset;
                if (any(suv < 0.0) || any(suv > 1.0)) break;
                float sw = distances.sample(Nearest, suv).x;
                float3 delta = World(f, suv, sw) - P;
                float len = length(delta);
                float c = dot(delta, V) / max(len, 1e-3);
                float keep = saturate(2.0 - 2.0 * len / Radius);
                horizon = max(horizon, mix(low, c, keep));
                float reach = saturate(1.5 - 1.5 * len / Reach);
                float raised = mix(low, c, reach);
                if (raised > glow)
                {
                    // lumière reçue de ce que l'horizon vient de découvrir
                    float facing = saturate(dot(delta, N) / max(len, 1e-3));
                    float3 received = color.sample(Linear, suv, level(1.0 + 3.0 * t)).rgb * facing * (raised - glow);
                    light += received;
                    towards += delta / max(len, 1e-3) * Luma(received);
                    glow = raised;
                }
            }
            float h = way * acos(clamp(horizon, -1.0, 1.0));
            h = n + clamp(h - n, -M_PI_2_F, M_PI_2_F);
            visibility += size * 0.25 * (-cos(2.0 * h - n) + cosN + 2.0 * h * sin(n));
        }
    }
    outTowards.write(float4(towards / float(Slices), 0.0), cell);
    float open = saturate(visibility / float(Slices)) * (1.0 - 0.7 * Contact(f, distances, P, N, w, n2));
    out.write(float4(light / float(Slices), open), cell);
}

// 3. reflets au sol, cherchés dans l'image (alpha : confiance)
kernel void reflection(uint2 cell [[thread_position_in_grid]], constant Frame& f [[buffer(0)]],
    texture2d<float> distances [[texture(0)]], texture2d<float> normals [[texture(1)]], texture2d<float> color [[texture(2)]],
    texture2d<float, access::write> out [[texture(3)]])
{
    uint2 id = min(uint2(Sparse(int2(cell), f.frame)), uint2(distances.get_width(), distances.get_height()) - 1);
    float2 texel = 1.0 / float2(distances.get_width(), distances.get_height());
    float2 uv = (float2(id) + 0.5) * texel;
    float w = distances.read(id).x;
    float3 N = normals.read(id).xyz;
    if (w > Far || N.y < 0.85) { out.write(float4(0.0), cell); return; }
    float3 P = World(f, uv, w), V = normalize(P - f.k0.xyz);
    // bois verni : le reflet s'étale un peu, surtout de haut en bas
    float2 random = Noise2(float2(cell) + 11.0, f.frame, 0);
    float a = random.x * 2.0 * M_PI_F, r = random.y;
    float3 n = normalize(float3(0, 1, 0) + float3(cos(a), 0.0, sin(a)) * r * r * 0.05);
    float3 R = reflect(V, n);
    float3 start = P + N * (0.5 + w * 0.0015);
    float reach = 1600.0;
    // le rayon ne doit pas passer derrière la caméra
    float wd = (f.clip * float4(R, 0.0)).w;
    if (wd < 0.0) reach = min(reach, (w - 5.0) / -wd * 0.95);
    float3 s0 = Screen(f, start), s1 = Screen(f, start + R * reach);
    // en 1/w, la droite reste droite à l'écran
    float3 q0 = float3(s0.xy, 1.0 / s0.z), dq = float3(s1.xy, 1.0 / s1.z) - q0;
    // s'arrête au bord de l'image
    float2 border = select((0.0 - q0.xy) / dq.xy, (1.0 - q0.xy) / dq.xy, dq.xy > 0.0);
    float end = min(1.0, min(border.x, border.y));
    constexpr int Steps = 28;
    float jitter = Noise(float2(cell) + 23.0, f.frame), before = 0.0;
    float4 found = 0.0;
    for (int i = 0; i < Steps; i++)
    {
        float k = (float(i) + jitter) / float(Steps), t = end * k * k;
        float3 q = q0 + dq * t;
        float rayW = 1.0 / q.z, sceneW = distances.sample(Nearest, q.xy).x;
        float step = abs(rayW - 1.0 / (q0.z + dq.z * before));
        if (sceneW < rayW && rayW - sceneW < 25.0 + step * 1.5)
        {
            float lo = before, hi = t;
            for (int j = 0; j < 5; j++)
            {
                float m = (lo + hi) * 0.5;
                float3 qm = q0 + dq * m;
                if (distances.sample(Nearest, qm.xy).x < 1.0 / qm.z) hi = m; else lo = m;
            }
            float3 qh = q0 + dq * hi;
            float hitW = distances.sample(Nearest, qh.xy).x;
            if (abs(1.0 / qh.z - hitW) > 40.0) { before = t; continue; }
            float far = length(World(f, qh.xy, hitW) - P);
            float2 edge = smoothstep(0.0, 0.08, qh.xy) * smoothstep(0.0, 0.08, 1.0 - qh.xy);
            found = float4(color.sample(Linear, qh.xy, level(clamp(log2(1.0 + far * 0.012), 0.0, 4.0))).rgb, edge.x * edge.y);
            break;
        }
        before = t;
    }
    out.write(found, cell);
}

// 3 bis. ray tracing : une lumière rebondie et un reflet par pixel calculé, dans toute la scène, même hors de l'image
struct RayVertex { packed_float2 uv; uint color; };
struct TextureSlot { texture2d<float> image; };
constexpr sampler Repeat(filter::linear, mip_filter::linear, address::repeat);

struct Hit { float3 light; float distance; };   // distance négative : rien touché

struct Part
{
    device const RayVertex* vertices; device const uint* indices; device const ushort* owners; device const packed_float3* points;
};
struct Scene
{
    raytracing::primitive_acceleration_structure fixed, moving;
    Part parts[2];
    constant TextureSlot* textures;
};

inline Hit Shoot(thread const Scene& scene, float3 origin, float3 direction, float reach, float spread, constant Frame& f,
    texture2d<float> distances, texture2d<float> color)
{
    raytracing::intersector<raytracing::triangle_data> rays;
    rays.assume_geometry_type(raytracing::geometry_type::triangle);
    rays.force_opacity(raytracing::forced_opacity::opaque);
    raytracing::ray r(origin, direction, 0.0, reach);
    Hit result{ float3(0.0), -1.0 };
    raytracing::intersection_result<raytracing::triangle_data> hit;
    int part = -1;
    if (f.parts & 1)
    {
        hit = rays.intersect(r, scene.fixed);
        if (hit.type != raytracing::intersection_type::none) { part = 0; r.max_distance = hit.distance; }
    }
    if (f.parts & 2)
    {
        auto other = rays.intersect(r, scene.moving);
        if (other.type != raytracing::intersection_type::none) { part = 1; hit = other; }
    }
    if (part < 0) return result;
    device const RayVertex* vertices = scene.parts[part].vertices;
    device const uint* indices = scene.parts[part].indices;
    device const packed_float3* points = scene.parts[part].points;
    result.distance = hit.distance;
    float3 where = origin + direction * hit.distance;
    // visible à l'écran : sa couleur exacte y est déjà
    float3 s = Screen(f, where);
    if (s.z > 0.0 && all(s.xy > 0.0) && all(s.xy < 1.0))
    {
        float seen = distances.sample(Nearest, s.xy).x;
        if (abs(seen - s.z) < 3.0 + s.z * 0.006)
        {
            result.light = color.sample(Linear, s.xy, level(clamp(log2(1.0 + hit.distance * spread), 0.0, 5.0))).rgb;
            return result;
        }
    }
    uint t = hit.primitive_id;
    uint3 i = uint3(indices[t * 3], indices[t * 3 + 1], indices[t * 3 + 2]);
    float2 b = hit.triangle_barycentric_coord;
    float3 k = float3(1.0 - b.x - b.y, b.x, b.y);
    float2 uv = float2(vertices[i.x].uv) * k.x + float2(vertices[i.y].uv) * k.y + float2(vertices[i.z].uv) * k.z;
    float3 lit = unpack_unorm4x8_to_float(vertices[i.x].color).rgb * k.x + unpack_unorm4x8_to_float(vertices[i.y].color).rgb * k.y +
        unpack_unorm4x8_to_float(vertices[i.z].color).rgb * k.z;
    texture2d<float> image = scene.textures[scene.parts[part].owners[t]].image;
    // niveau de détail : la surface vue par le cône du rayon, rapportée à celle de la texture
    float3 e1 = float3(points[i.y]) - float3(points[i.x]), e2 = float3(points[i.z]) - float3(points[i.x]);
    float2 u1 = (float2(vertices[i.y].uv) - float2(vertices[i.x].uv)) * image.get_width(), u2 = (float2(vertices[i.z].uv) - float2(vertices[i.x].uv)) * image.get_width();
    float texels = abs(u1.x * u2.y - u1.y * u2.x) / max(length(cross(e1, e2)), 1e-3);
    float lod = 0.5 * log2(max(texels, 1e-6)) + log2(1.0 + hit.distance * spread * 0.6);
    result.light = ToLinear(saturate(image.sample(Repeat, uv, level(max(lod, 0.0))).rgb * lit * 2.0));   // le jeu double ses textures
    return result;
}

kernel void trace(uint2 cell [[thread_position_in_grid]], constant Frame& f [[buffer(0)]],
    raytracing::primitive_acceleration_structure fixed [[buffer(2)]], raytracing::primitive_acceleration_structure moving [[buffer(3)]],
    device const RayVertex* v0 [[buffer(4)]], device const uint* i0 [[buffer(5)]], device const ushort* o0 [[buffer(6)]], device const packed_float3* p0 [[buffer(7)]],
    device const RayVertex* v1 [[buffer(8)]], device const uint* i1 [[buffer(9)]], device const ushort* o1 [[buffer(10)]], device const packed_float3* p1 [[buffer(11)]],
    constant TextureSlot* textures [[buffer(12)]],
    texture2d<float> distances [[texture(0)]], texture2d<float> normals [[texture(1)]], texture2d<float> color [[texture(2)]],
    texture2d<float, access::write> outLight [[texture(3)]], texture2d<float, access::write> outMirror [[texture(4)]],
    texture2d<float, access::write> outTowards [[texture(5)]])
{
    uint2 id = min(uint2(Sparse(int2(cell), f.frame)), uint2(distances.get_width(), distances.get_height()) - 1);
    float2 uv = (float2(id) + 0.5) / float2(distances.get_width(), distances.get_height());
    float w = distances.read(id).x;
    if (w > Far) { outLight.write(float4(0, 0, 0, 1), cell); outMirror.write(float4(0.0), cell); outTowards.write(float4(0.0), cell); return; }
    float3 N = normals.read(id).xyz, P = World(f, uv, w), V = normalize(P - f.k0.xyz);
    float3 origin = P + N * (0.6 + w * 0.002) - V * (w * 0.001);
    // direction au hasard, plus souvent face à la surface (cosinus)
    Scene scene{ fixed, moving, { { v0, i0, o0, p0 }, { v1, i1, o1, p1 } }, textures };
    float3 light = 0.0, towards = 0.0;
    float open = 0.0;
    int Samples = int(f.samples);
    for (int i = 0; i < Samples; i++)
    {
        float2 random = Noise2(float2(cell), f.frame, uint(i));
        float a = random.x * 2.0 * M_PI_F, z = random.y * 2.0 - 1.0;
        float3 d = normalize(N * 1.001 + float3(sqrt(1.0 - z * z) * float2(cos(a), sin(a)), z));
        Hit h = Shoot(scene, origin, d, 1400.0, 0.12, f, distances, color);
        float near = h.distance < 0.0 ? 1.0 : saturate(h.distance / 130.0);
        open += near * (2.0 - near);
        float3 received = min(h.light, 1.0);
        light += received;
        towards += d * Luma(received);
    }
    open *= 1.0 - 0.7 * Contact(f, distances, P, N, w, Noise2(float2(cell) + 5.0, f.frame, 0).x);
    outLight.write(float4(light, open) / float(Samples), cell);
    outTowards.write(float4(towards / float(Samples), 0.0), cell);

    // reflet : partout où la vue est assez rasante ou la surface horizontale
    float facing = saturate(-dot(V, N));
    float4 mirror = 0.0;
    if (N.y > 0.85 || facing < 0.55)
    {
        float2 random = Noise2(float2(cell) + 11.0, f.frame, 0);
        float a = random.x * 2.0 * M_PI_F, r = random.y;
        float3 n = normalize(N + (normalize(f.kx.xyz) * cos(a) + normalize(f.ky.xyz) * sin(a)) * r * r * 0.05);
        Hit h = Shoot(scene, origin, reflect(V, n), 4000.0, 0.012, f, distances, color);
        if (h.distance >= 0.0) mirror = float4(h.light, 1.0);
    }
    outMirror.write(mirror, cell);
}

// direction de la lumière : varie lentement, une moyenne dans le temps suffit
kernel void steady(uint2 id [[thread_position_in_grid]], constant Frame& f [[buffer(0)]], texture2d<float> now [[texture(0)]],
    texture2d<float> history [[texture(1)]], texture2d<float> motion [[texture(2)]], texture2d<float, access::write> out [[texture(3)]])
{
    float2 uv = (float2(id) + 0.5) / float2(now.get_width(), now.get_height()), puv = uv + motion.sample(Nearest, uv).xy;
    float4 c = now.sample(Linear, uv) * 0.2;
    float2 around = 2.5 / float2(now.get_width(), now.get_height());
    for (int i = 0; i < 4; i++) c += now.sample(Linear, uv + around * float2(i & 1 ? 1.0 : -1.0, i & 2 ? 1.0 : -1.0)) * 0.2;
    float4 old = history.sample(Linear, puv) * 0.4;
    for (int i = 0; i < 4; i++) old += history.sample(Linear, puv + around * 0.5 * float2(i & 1 ? 1.0 : -1.0, i & 2 ? 1.0 : -1.0)) * 0.15;
    out.write(f.reset || any(puv < 0.0) || any(puv > 1.0) ? c : mix(old, c, 0.05), id);
}

// 4. accumulation dans le temps : suit le mouvement de chaque pixel
kernel void accumulate(uint2 id [[thread_position_in_grid]], constant Frame& f [[buffer(0)]],
    texture2d<half> light [[texture(0)]], texture2d<half> mirror [[texture(1)]],
    texture2d<half> oldLight [[texture(2)]], texture2d<half> oldMirror [[texture(3)]],
    texture2d<float> distances [[texture(4)]], texture2d<float> before [[texture(5)]], texture2d<float> motion [[texture(6)]],
    texture2d<half, access::write> outLight [[texture(7)]], texture2d<half, access::write> outMirror [[texture(8)]])
{
    half4 a = light.read(id), b = mirror.read(id);
    int2 last = int2(light.get_width(), light.get_height()) - 1;
    float2 uv = (float2(id) + 0.5) / float2(last + 1), puv = uv + motion.sample(Nearest, uv).xy;
    float w = distances.read(id).x, old = before.sample(Nearest, puv).x;
    if (f.reset || any(puv < 0.0) || any(puv > 1.0) || abs(old - w) > 8.0 + w * 0.06)
    {
        outLight.write(a, id);
        outMirror.write(b, id);
        return;
    }
    half4 a1 = a, a2 = a * a, b1 = b, b2 = b * b;
    for (int i = 0; i < 4; i++)
    {
        uint2 q = uint2(clamp(int2(id) + (i < 2 ? int2(i * 6 - 3, 0) : int2(0, i * 6 - 15)), int2(0), last));
        half4 s = light.read(q), t = mirror.read(q);
        a1 += s; a2 += s * s; b1 += t; b2 += t * t;
    }
    a1 *= 0.2h; b1 *= 0.2h;
    half4 sa = sqrt(max(a2 * 0.2h - a1 * a1, 0.0h)) * 1.6h + half4(0.006h, 0.006h, 0.006h, 0.05h);
    // un pixel calculé sur quatre à chaque image : une trame reste si le voisinage est trop serré
    sa *= 1.5h;
    half4 sb = sqrt(max(b2 * 0.2h - b1 * b1, 0.0h)) * 1.6h + 0.008h;
    // Le rappel vers le voisinage est progressif : une petite lumière (juke-box) n'est touchée que par peu de rayons, et un rappel franc
    // effaçait la mémoire dès qu'une image la manquait (motif de points sur les murs). Un vrai changement passe en 6 images.
    half4 h = oldLight.sample(Linear, puv), m = oldMirror.sample(Linear, puv);
    // la couleur de la lumière varie doucement : la mémoire s'étale un peu à chaque image, sans sortir de la surface. L'occultation
    // (alpha), elle, s'étale moins pour garder ses détails
    float2 spread = 2.2 / float2(last + 1);
    float turn = float(f.frame & 7) * 0.785398 * 0.5;
    half4 sum = h;
    half total = 1.0h;
    for (int i = 0; i < 4; i++)
    {
        float2 o = float2(cos(turn + float(i) * M_PI_2_F), sin(turn + float(i) * M_PI_2_F)) * spread;
        half g = half(exp(-abs(distances.sample(Nearest, uv + o).x - w) / (2.0 + w * 0.01)));
        sum += oldLight.sample(Linear, puv + o) * g;
        total += g;
    }
    sum /= total;
    h = half4(sum.rgb, mix(h.a, sum.a, 0.4h));
    h = mix(h, clamp(h, a1 - sa, a1 + sa), 0.12h);
    m = mix(m, clamp(m, b1 - sb, b1 + sb), 0.35h);
    outLight.write(mix(h, a, 0.05h), id);
    outMirror.write(mix(m, b, 0.10h), id);
}

// 5. des pixels calculés (un sur quatre) à tous les pixels de la demi-définition, sans déborder d'un objet sur l'autre
kernel void gather(uint2 id [[thread_position_in_grid]], constant Frame& f [[buffer(0)]],
    texture2d<half> light [[texture(0)]], texture2d<half> mirror [[texture(1)]], texture2d<float> distances [[texture(2)]],
    texture2d<half> normals [[texture(3)]], texture2d<half, access::write> outLight [[texture(4)]], texture2d<half, access::write> outMirror [[texture(5)]])
{
    int2 last = int2(light.get_width(), light.get_height()) - 1, cell = int2(id) / 2, edge = int2(distances.get_width(), distances.get_height()) - 1;
    // voisinage de 3 x 3 cases, élargi une image sur deux : le reste vient du temps
    int spread = 1 + int(f.frame & 1);
    float w = distances.read(id).x, sharp = 1.0 / (2.0 + w * 0.012);
    half3 n = normals.read(id).xyz;
    half4 a = 0.0h, b = 0.0h;
    half total = 0.0h, floorTotal = 0.0h;
    for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++)
    {
        int2 c = clamp(cell + int2(x, y) * spread, int2(0), last);
        uint2 q = uint2(min(Sparse(c, f.frame), edge));
        float2 gap = float2(int2(q) - int2(id));
        half g = half(exp(-dot(gap, gap) * 0.08 - abs(distances.read(q).x - w) * sharp)) * (0.02h + saturate(dot(normals.read(q).xyz, n)));
        half m = g * half(exp(-dot(gap, gap) * 0.12));   // reflets : plus nets
        a += light.read(uint2(c)) * g;
        b += mirror.read(uint2(c)) * m;
        total += g;
        floorTotal += m;
    }
    outLight.write(a / max(total, 1e-4h), id);
    outMirror.write(b / max(floorTotal, 1e-4h), id);
}

// 6. application sur la scène
inline float Hash(float3 p) { p = fract(p * float3(0.1031, 0.1030, 0.0973)); p += dot(p, p.yzx + 33.33); return fract((p.x + p.y) * p.z); }
inline float Cloud(float3 p)   // bruit lisse, 0..1
{
    float3 i = floor(p), k = fract(p);
    k = k * k * (3.0 - 2.0 * k);
    float v = 0.0;
    for (int n = 0; n < 8; n++)
    {
        float3 o = float3(n & 1, n >> 1 & 1, n >> 2);
        float3 g = mix(1.0 - k, k, o);
        v += Hash(i + o) * g.x * g.y * g.z;
    }
    return v;
}

// une unité du monde à cette distance, en fraction de l'écran
inline float2 Unit(constant Frame& f, float w) { return float2(f.texel.x / f.texel.y, 1.0) / (max(w, 50.0) * length(f.ky.xyz)); }

// aura : fumée qui naît sur les objets marqués (Material) et sur les coups qui touchent, monte en tournant et se dissipe.
// Rouge : densité ; vert : densité x distance ; bleu et alpha : la part de cette densité qui est violette ou blanche
kernel void smoke(uint2 id [[thread_position_in_grid]], constant Frame& f [[buffer(0)]], constant Impact* hits [[buffer(2)]],
    texture2d<float> materials [[texture(0)]], depth2d<float> depth [[texture(1)]], texture2d<float> history [[texture(2)]],
    texture2d<float> motion [[texture(3)]], texture2d<float, access::write> out [[texture(4)]])
{
    float2 size = float2(out.get_width(), out.get_height()), uv = (float2(id) + 0.5) / size;
    float4 born = 0.0;
    float body = 0.0;
    uint2 last = uint2(materials.get_width(), materials.get_height()) - 1;
    for (int i = 0; i < 4; i++)
    {
        uint2 p = min(id * 2 + uint2(i & 1, i >> 1), last);
        uint m = uint(materials.read(p).w * 255.0 + 0.5), kind = m >> 1 & 3;
        if (kind) { born += (kind == 3 ? 0.11 * f.white : 0.25) * float4(1.0, Distance(f, depth.read(p)), kind == 2, kind == 3); body += 0.25 * (m & 1); }
    }
    // au repos, une aura mince ; en mouvement, la lame en laisse beaucoup plus derrière elle ; le style la nourrit
    float speed = length(motion.sample(Nearest, uv).xy * f.size) * 1080.0 / f.size.y;
    float4 result = born * mix(mix(0.30, 0.80, f.power) * (1.0 - 0.3 * body), 1.0 - 0.35 * body, smoothstep(2.5, 14.0, speed));
    for (uint i = 0; i < f.hits; i++)
    {
        float age = hits[i].how.y, power = hits[i].at.w;
        float3 s = Screen(f, hits[i].at.xyz);
        if (age > 7.0 || s.z < 20.0 || hits[i].how.x > 3.0) continue;   // 4 : le feu et le vent ne fument pas
        float r = length((uv - s.xy) / Unit(f, s.z)), reach = min((22.0 + age * 9.0) * power, 0.10 / Unit(f, s.z).y);
        float v = smoothstep(reach, reach * 0.3, r) * (0.35 + 0.65 * Cloud(float3((uv - s.xy) / Unit(f, s.z) / 13.0, hits[i].how.z * 3.7))) * (1.0 - age / 9.0);
        if (v > result.x) result = v * float4(1.0, s.z, hits[i].how.x == 2.0, hits[i].how.x == 3.0);
    }
    if (f.aura == 2)
    {
        float2 from = uv + motion.sample(Nearest, uv).xy;
        // distance de la fumée ici ou juste en dessous : elle donne l'échelle du mouvement
        float2 near = 0.0;
        for (int i = 0; i < 9; i++) near += history.sample(Linear, from + float2(float(i % 3 - 1) * 0.008, float(i / 3) * 0.011 - 0.004)).xy;
        if (near.x > 1e-4)
        {
            float2 unit = Unit(f, near.y / near.x);
            float3 p = float3(uv / unit / 16.0, float(f.frame) * 0.035);
            p.y += float(f.frame) * 0.05;
            float2 swirl = float2(Cloud(p), Cloud(p + 19.7)) - 0.5;
            from += (float2(0.0, 1.15 + 1.15 * f.power) + swirl * float2(5.0, 2.6) * (1.0 + 0.4 * f.power)) * unit;
            float2 around = unit * 1.3;
            float4 h = history.sample(Linear, from) * 0.6;
            for (int i = 0; i < 4; i++) h += history.sample(Linear, from + around * float2(i & 1 ? 1.0 : -1.0, i & 2 ? 1.0 : -1.0)) * 0.1;
            float left = max(h.x * mix(0.95, 0.972, f.power) - mix(0.009, 0.006, f.power), 0.0);
            h *= h.x > 1e-5 ? left / h.x : 0.0;
            if (any(from < 0.0) || any(from > 1.0)) h = 0.0;
            if (h.x > result.x) result = h;
        }
    }
    out.write(result, id);
}

kernel void compose(uint2 id [[thread_position_in_grid]], constant Frame& f [[buffer(0)]],
    texture2d<float, access::read_write> color [[texture(0)]], depth2d<float> depth [[texture(1)]],
    texture2d<float> occlusion [[texture(2)]], texture2d<float> mirror [[texture(3)]], texture2d<float> distances [[texture(4)]],
    texture2d<float> normals [[texture(5)]], texture2d<float> glow [[texture(6)]],
    texture2d<float> materials [[texture(7)]], texture2d<float> towards [[texture(8)]])
{
    float4 source = color.read(id);
    float w = Distance(f, depth.read(id));
    if (w >= Far && !f.debug) return;   // ciel : rien à ajouter
    float2 uv = (float2(id) + 0.5) * f.texel;
    // agrandissement guidé par la profondeur
    int2 half2 = int2(distances.get_width(), distances.get_height()) - 1;
    float2 hp = (float2(id) - 0.5) * 0.5;
    int2 base = int2(floor(hp));
    float2 k = hp - float2(base);
    float4 ao = 0.0, mi = 0.0;
    float3 n = 0.0;
    float total = 0.0;
    for (int i = 0; i < 4; i++)
    {
        int2 o = int2(i & 1, i >> 1);
        uint2 q = uint2(clamp(base + o, int2(0), half2));
        float g = (o.x ? k.x : 1.0 - k.x) * (o.y ? k.y : 1.0 - k.y) + 0.02;
        g *= exp(-abs(distances.read(q).x - min(w, 60000.0)) / (1.0 + w * 0.01)) + 1e-4;
        ao += occlusion.read(q) * g;
        mi += mirror.read(q) * g;
        n += normals.read(q).xyz * g;
        total += g;
    }
    ao /= total; mi /= total; n = normalize(n + 1e-5);
    float3 c = ToLinear(source.rgb);
    float3 haze = glow.sample(Linear, uv, level(5.0)).rgb;
    if (w < Far)
    {
        float light = Luma(c);
        float3 V = normalize(f.k0.xyz - World(f, uv, w));
        float gloss = smoothstep(0.002, 0.03, light) * 0.75 + 0.25, shine = 0.0;
        // personnage : sa normale, tirée de la profondeur, est plate par triangle. Reflets, brillance et forte lumière rebondie y
        // dessinaient chaque triangle : ni reflet ni brillance du triangle lui-même, et la lumière rebondie du niveau 1
        bool body = f.material && (uint(materials.read(id).w * 255.0 + 0.5) & 1);
        if (f.material)
        {
            // relief : la lumière d'origine est cuite dans l'image ; la pente du détail la module selon la direction d'où elle vient
            float4 m = materials.read(id);
            float3 slope = m.xyz * 2.0 - 256.0 / 255.0, d = normalize(n + slope);   // écart entre le relief et la surface plane
            float3 L = normalize(towards.sample(Linear, uv).xyz * 14.0 + float3(0.14, 0.10, 0.10));
            // éclairé d'aplomb, un relief ne se voit pas : la lumière est ramenée vers le ras de la surface
            float3 grazing = normalize(L - n * dot(L, n) * 0.65);
            c *= clamp(1.0 + Relief * dot(slope, grazing), 0.45, 1.7);
            float polish = 1.0 - m.w;
            gloss = saturate(polish * 1.8);
            float3 between = normalize(L + V);
            float tight = mix(8.0, 70.0, polish * polish);
            shine = pow(saturate(dot(d, between)), tight);
            if (body) shine = max(shine - pow(saturate(dot(n, between)), tight), 0.0);   // seulement ce que le relief ajoute au triangle
            shine *= polish * polish * 3.0;
            // le reflet ondule avec le bois
            float2 bend = float2(dot(slope, normalize(f.kx.xyz)), -dot(slope, normalize(f.ky.xyz)));
            float4 bent = mirror.sample(Linear, uv + bend * 0.035);
            mi = mix(mi, bent, step(0.01, bent.a));
            light = Luma(c);
        }
        // l'occultation épargne ce qui brille (juke-box, fenêtres)
        // personnage : yeux, nez et bouche sont peints avec leurs ombres ; l'occultation entière les noircissait une deuxième fois
        float shade = mix(pow(saturate(ao.a * 1.12), body ? 0.6 : 1.5), 1.0, smoothstep(0.12, 0.6, light));
        // la matière n'est pas connue : la teinte du pixel en tient lieu
        float3 matter = c / (light + 0.06) * 0.45;
        float room = 1.0 - smoothstep(0.15, 0.7, light);   // ce qui est déjà clair reçoit moins : les blancs gardent leurs détails
        c = c * shade + ao.rgb * min(matter, 1.2) * (f.material == 2 && !body ? 2.6 : 1.5) * mix(0.35, 1.0, ao.a) * mix(0.25, 1.0, room);
        // contour froid : le bord d'un personnage ou d'un objet, quand le fond est loin derrière
        {
            float2 across = float2(f.texel.x / f.texel.y, 1.0) / (w * length(f.ky.xyz));   // une unité du monde, en écran
            // un seul essai par image, vers le haut, à gauche ou à droite : MetalFX fait la moyenne
            float2 random = Noise2(float2(id), f.frame, 0), way = float2(random.x * 2.0 - 1.0, -0.8);
            float edge = smoothstep(45.0, 160.0, distances.sample(Nearest, uv + way * across * (0.6 + 2.4 * random.y)).x - w);
            c += float3(0.55, 0.75, 1.0) * edge * (0.010 + 0.35 * light) * (1.0 - smoothstep(0.2, 0.6, light)) * 0.8;
        }
        // reflet : plus fort en vue rasante (Fresnel), atténué dans les creux sombres du bois
        c += shine * (ao.rgb * 2.5 + light * 0.6) * ao.a;
        float level = smoothstep(0.85, 0.97, n.y);
        float fresnel = 0.05 + 0.95 * pow(1.0 - saturate(dot(V, n)), 4.0);
        float floorMask = body ? 0.0 : (f.material == 2 ? mix(0.45, 1.0, level) : level) * mi.a;
        c = mix(c, mi.rgb, saturate(fresnel * gloss * 1.35) * floorMask);
        // ce qui brille déjà baisse un peu ici : le jeu ajoute ses lueurs par-dessus, et le juke-box devenait une tache blanche
        c *= 1.0 - 0.42 * smoothstep(0.30, 0.95, max(c.r, max(c.g, c.b)));
        // air chargé : la brume prend la couleur de la lumière alentour
        float air = 0.08 * (1.0 - exp(-max(w - 400.0, 0.0) * 0.0007));   // plafonnée : la grille des fenêtres n'est pas dans la profondeur
        c = c * (1.0 - air) + haze * 1.3 * air;
    }
    if (f.debug == 1) c = ao.aaa * ao.aaa;
    if (f.debug == 2) c = ao.rgb;
    if (f.debug == 3) c = mi.rgb * mi.a;
    if (f.debug == 4) c = ToLinear(f.material ? materials.read(id).xyz : n * 0.5 + 0.5);
    if (f.debug == 5) c = f.material ? materials.read(id).www : float3(0.0);
    float dither = (Noise(float2(id), f.frame) - 0.5) / 255.0;
    color.write(float4(ToGamma(c) + dither, source.a), id);
}

// éclairs : lignes de niveau d'un bruit qui change d'un coup toutes les 3 images
inline float Arc(float2 p, uint frame, float sharp)
{
    float3 q = float3(p, float(frame / 3) * 7.31);
    float n = Cloud(q) * 0.7 + Cloud(q * 2.7 + 3.0) * 0.3;
    return pow(saturate(1.0 - abs(n * 2.0 - 1.0)), sharp) * step(0.45, Hash(float3(float(frame / 3), 3.0, 8.0) + floor(p.x * 0.35)));
}

// la fumée de l'aura sur la scène finie, juste avant l'étalonnage. 1 : noire au coeur, rouge au bord ; 2 : violette, avec des éclairs ;
// 3 : de la lumière, rien de noir
kernel void aura(uint2 id [[thread_position_in_grid]], constant Frame& f [[buffer(0)]], texture2d<float, access::read_write> color [[texture(0)]],
    depth2d<float> depth [[texture(1)]], texture2d<float> materials [[texture(2)]], texture2d<float> smoke [[texture(3)]])
{
    float2 uv = (float2(id) + 0.5) * f.texel;
    float4 s = smoke.sample(Linear, uv);
    if (s.x < 0.004) return;
    float at = s.y / s.x;
    if (Distance(f, depth.read(id)) < at - 5.0) return;   // un objet passe devant
    float violet = saturate(s.z / s.x), white = saturate(s.w / s.x), dark = saturate(1.0 - violet - white);
    float4 source = color.read(id);
    float3 c = ToLinear(source.rgb);
    bool self = (uint(materials.read(id).w * 255.0 + 0.5) & 6) != 0;
    float2 unit = Unit(f, at);
    float3 p = float3(uv / unit / 7.0, float(f.frame) * 0.05);
    p.y += float(f.frame) * 0.14;
    float n = Cloud(p) * 0.65 + Cloud(p * 2.3 + 7.0) * 0.35;
    float d = s.x + (n - 0.55) * 0.42 * smoothstep(0.0, 0.22, s.x);
    float thick = 0.0;   // la plus forte densité alentour : une fumée qui s'éteint ne devient pas une tache rouge
    for (int i = 0; i < 4; i++) thick = max(thick, smoke.sample(Linear, uv + unit * 5.0 * float2(i == 0 ? 1.0 : i == 1 ? -1.0 : 0.0, i == 2 ? 1.0 : i == 3 ? -1.0 : 0.0)).x);
    float core = smoothstep(0.045, 0.20, d) * (self ? 0.12 : 1.0) * (dark * 0.96 + violet * 0.62);
    float rim = smoothstep(0.004, 0.035, d) * (1.0 - smoothstep(0.045, 0.13, d));
    float vein = pow(1.0 - abs(n * 2.0 - 1.0), 14.0) * smoothstep(0.22, 0.5, s.x) * (self ? 0.0 : 1.0);
    c = mix(c, float3(0.0025, 0.0, 0.0015) * dark + float3(0.010, 0.002, 0.030) * violet, core);
    c += (float3(0.60, 0.010, 0.028) * dark + float3(0.20, 0.045, 0.75) * violet) * rim * (0.25 + 0.9 * n) * smoothstep(0.03, 0.16, thick);
    c += (float3(0.70, 0.015, 0.035) * dark + float3(0.30, 0.08, 0.95) * violet) * vein * (0.30 + 0.5 * f.power);
    // éclairs : toujours sur Nevan, seulement à partir de « Sweet! » pour l'aura noire
    float arc = Arc(uv / unit / 9.0, f.frame, 26.0) * smoothstep(0.05, 0.25, s.x) * (violet + dark * smoothstep(0.62, 1.0, f.power));
    c += (float3(1.10, 0.030, 0.060) * dark + float3(0.65, 0.38, 1.60) * violet) * arc * 1.3;
    // lumière : un halo doux et doré sans grain de fumée, et quelques filaments vifs
    float glow = s.x * s.x / (s.x * s.x + 0.07), wisp = pow(1.0 - abs(n * 2.0 - 1.0), 9.0) * smoothstep(0.08, 0.40, s.x);
    c += (float3(1.00, 0.86, 0.58) * glow * 0.34 + float3(1.00, 0.95, 0.80) * wisp * 0.30) * white * (self ? 0.25 : 0.75 + 0.6 * f.power);
    color.write(float4(ToGamma(c), source.a), id);
}

// un coup d'arme qui touche : éclat de matière noire à pointes, fissures rouges, entaille et braises (1) ; foudre violette (2) ;
// onde et rayons de lumière (3) ; tourbillon de feu et de vent (4). Dessiné face à la caméra autour du point touché, en unités du monde (Dante en fait environ 185)
kernel void impact(uint2 id [[thread_position_in_grid]], constant Frame& f [[buffer(0)]], constant Impact* hits [[buffer(2)]],
    texture2d<float, access::read_write> color [[texture(0)]], depth2d<float> depth [[texture(1)]])
{
    float2 uv = (float2(id) + 0.5) * f.texel;
    float w = Distance(f, depth.read(id));
    float4 source = color.read(id);
    float3 c = ToLinear(source.rgb);
    bool touched = false;
    for (int i = int(f.hits) - 1; i >= 0; i--)
    {
        float3 s = Screen(f, hits[i].at.xyz);
        float shown = smoothstep(s.z - 260.0, s.z - 110.0, w);   // caché par un objet bien devant, sans bord net sur le sol
        if (s.z < 20.0 || shown <= 0.0) continue;
        float2 p = (uv - s.xy) / Unit(f, s.z);
        p.y = -p.y;
        float r = length(p), R = min(82.0 * hits[i].at.w, 0.23 / Unit(f, s.z).y);   // caméra tout près : jamais plus d'un quart de l'écran
        if (r > R * 2.0) continue;
        touched = true;
        shown *= 1.0 - smoothstep(R * 1.55, R * 2.0, r);
        float3 before = c;
        int kind = int(hits[i].how.x);
        float age = hits[i].how.y / 60.0, seed = hits[i].how.z, grow = 1.0 - exp(-(age + 0.012) * 17.0);
        float2 way = p / max(r, 1e-3);
        float n = Cloud(float3(way * 2.4 + seed * 3.1, seed)), spike = Cloud(float3(way * 7.5 + seed, seed * 1.7 + 2.0));
        // entaille : une ligne très fine, ouverte et refermée en 0,2 s
        float tilt = fract(seed * 0.618) * 3.1416;
        float2 along = float2(cos(tilt), sin(tilt));
        float open = (1.0 - saturate(abs(dot(p, along)) / (R * 1.75 * min(1.0, age * 25.0 + 0.4)))) * R * 0.060 * (1.0 - smoothstep(0.04, 0.20, age));
        float cut = open > 0.02 ? smoothstep(open, open * 0.25, abs(dot(p, float2(-along.y, along.x)))) : 0.0;
        // fissures : 9 lignes brisées qui partent du point ; la foudre change de tracé toutes les 3 images
        float move = kind == 2 ? floor(hits[i].how.y / 3.0) * 5.3 : 0.0;
        float k = atan2(p.y, p.x) / 6.28318 * 9.0 + 9.0, cell = fmod(floor(k), 9.0), pick = Hash(float3(cell, seed, 5.0 + move));
        float bend = (Cloud(float3(r * 0.075, cell * 7.0, seed + move)) - 0.5) * 0.9 + (Cloud(float3(r * 0.22, cell * 5.0, seed + move + 9.0)) - 0.5) * 0.35;
        float reach = R * grow * (0.65 + 0.95 * pick), off = abs(fract(k) - 0.5 + (pick - 0.5) * 0.35 + bend * smoothstep(0.0, 25.0, r)) * r * 0.698;
        float wide = 2.6 * saturate(1.0 - r / reach) + 0.35, crack = r < reach ? smoothstep(wide, wide * 0.2, off) * smoothstep(1.0, 0.6, r / reach) : 0.0;
        float halo = r < reach ? exp(-off * 0.16) * (1.0 - r / reach) : 0.0;
        // braises
        float ember = 0.0, cold = 0.0;   // cold : une braise sur deux
        for (int j = 0; j < 12; j++)
        {
            float a = Hash(float3(j, seed, 1.0)) * 6.28318, v = Hash(float3(j, seed, 2.0)), size = (1.4 + 2.2 * Hash(float3(j, seed, 3.0))) * saturate(1.0 - age / (0.30 + 0.35 * v));
            float2 q = float2(cos(a), sin(a)) * R * (0.4 + 1.4 * v) * (1.0 - exp(-age * 6.5)) - float2(0.0, 190.0 * age * age);
            float lit = size > 0.05 ? smoothstep(size, size * 0.3, length(p - q)) : 0.0;
            ember += lit;
            if (j & 1) cold += lit;
        }
        float flash = exp(-r / (R * 0.22)) * (1.0 - smoothstep(0.0, 0.075, age)), late = 1.0 - smoothstep(0.22, 0.62, age);
        if (kind == 1)
        {
            float fade = 1.0 - smoothstep(0.16, 0.48, age), edge = R * grow * (0.30 + 0.45 * n + 1.35 * spike * spike * spike);
            float rim = smoothstep(edge * 0.90, edge * 0.985, r) * (1.0 - smoothstep(edge * 0.985, edge * 1.05 + 1.5, r));
            c = mix(c, float3(0.0025, 0.0, 0.0015), (1.0 - smoothstep(edge * 0.90, edge, r)) * 0.985 * fade);
            c += float3(0.85, 0.012, 0.030) * rim * fade;
            c += (float3(1.25, 0.045, 0.050) * crack * 0.95 + float3(0.30, 0.004, 0.010) * halo * 0.12) * late;
            c += float3(1.40, 0.16, 0.07) * ember + float3(1.50, 0.62, 0.62) * cut + float3(1.10, 0.10, 0.12) * flash;
        }
        else if (kind == 2)
        {
            c = mix(c, float3(0.010, 0.002, 0.030), exp(-r / (R * 0.5)) * 0.55 * late);
            c += (float3(0.75, 0.48, 1.80) * crack * 1.5 + float3(0.22, 0.05, 0.75) * halo * 0.8) * late * (0.55 + 0.45 * Hash(float3(floor(hits[i].how.y / 2.0), seed, 4.0)));
            c += float3(0.60, 0.40, 1.60) * ember + float3(0.90, 0.65, 1.60) * cut + float3(0.75, 0.50, 1.50) * flash;
        }
        else if (kind == 4)
        {
            // deux bras en spirale qui tournent et s'ouvrent : un de feu, un de vent ; un coup sur deux tourne dans l'autre sens
            float far = log(r / R + 0.12), around = atan2(p.y, p.x) * (fmod(seed, 2.0) < 1.0 ? 1.0 : -1.0) + far * 2.4 - age * 10.0;
            float2 arm = float2(cos(around), sin(around));
            float hot = smoothstep(-0.30, 0.30, arm.y), out = R * (0.30 + 1.05 * grow), body = 1.0 - smoothstep(out * 0.30, out, r), gone = 1.0 - smoothstep(0.10, 0.40, age);
            body *= mix(1.0, 0.25 + 0.75 * smoothstep(0.0, out * 0.55, r), smoothstep(0.02, 0.12, age));   // le coeur se vide : on revoit l'ennemi
            float2 q = p - float2(0.0, 55.0 * age);
            float lick = Cloud(float3(q / (R * 0.21), seed + age * 5.0)) * 0.6 + Cloud(float3(q / (R * 0.085) - float2(0.0, age * 20.0), seed * 1.3 + age * 8.0)) * 0.4;
            float heat = saturate((lick * 1.5 + body * 0.62 - 0.98) * 1.7) * hot * gone;
            float streak = pow(saturate(1.0 - abs(Cloud(float3(arm * 5.0, far * 1.5 + seed)) * 2.0 - 1.0)), 6.0);
            float gust = (streak + 0.14 * body) * (1.0 - hot) * smoothstep(out * 1.15, out * 0.45, r) * smoothstep(0.0, R * 0.10, r) * gone;
            // la deuxième lame croise la première
            float2 other = float2(cos(tilt + 1.25), sin(tilt + 1.25));
            float gap = (1.0 - saturate(abs(dot(p, other)) / (R * 1.75 * min(1.0, age * 25.0 + 0.4)))) * R * 0.050 * (1.0 - smoothstep(0.05, 0.22, age));
            float cross2 = gap > 0.02 ? smoothstep(gap, gap * 0.25, abs(dot(p, float2(-other.y, other.x)))) : 0.0;
            c *= 1.0 - 0.30 * body * gone;
            c += float3(1.55 * heat, 0.60 * heat * heat, 0.14 * heat * heat * heat * heat) + float3(0.07, 0.74, 0.66) * gust * 0.95;
            c += float3(1.50, 0.42, 0.06) * (ember - cold) + float3(0.15, 1.15, 1.00) * cold + float3(1.50, 0.85, 0.40) * cut + float3(0.45, 1.35, 1.25) * cross2 + float3(1.40, 0.90, 0.50) * flash;
        }
        else
        {
            float front = R * 1.35 * grow, ring = exp(-abs(r - front) / (1.5 + 22.0 * age)) * (1.0 - smoothstep(0.05, 0.28, age));
            float ray = pow(spike, 4.0) * 2.6 * smoothstep(R * 1.8 * grow, 0.0, r) * (1.0 - smoothstep(0.05, 0.30, age));
            c += float3(0.95, 0.92, 0.80) * ring * 0.55 + float3(1.00, 0.96, 0.84) * ray * 0.8 + float3(0.80, 0.86, 1.00) * exp(-r / (R * 0.45)) * 0.35 * (1.0 - smoothstep(0.0, 0.35, age));
            c += float3(1.20, 1.10, 0.85) * ember + float3(1.20, 1.15, 1.00) * cut + float3(1.30, 1.25, 1.10) * flash;
        }
        c = mix(before, c, shown);
    }
    if (touched) color.write(float4(ToGamma(c), source.a), id);
}

// étalonnage : contraste doux, ombres froides et lumières chaudes, coins un peu plus sombres
kernel void grade(uint2 id [[thread_position_in_grid]], constant uint& frame [[buffer(0)]],
    texture2d<float, access::read_write> color [[texture(0)]])
{
    float4 source = color.read(id);
    float2 size = float2(color.get_width(), color.get_height());
    float3 c = source.rgb;
    float l = Luma(c);
    c = mix(float3(l), c, 1.03);
    c = mix(c, c * c * (3.0 - 2.0 * c), 0.34) * 1.22;
    c = max(c - 0.010, 0.0) * 1.010;   // vrais noirs
    // les blancs se tassent au lieu de brûler ; la teinte est gardée
    float top = max(c.r, max(c.g, c.b));
    if (top > 0.72) c *= (0.72 + 0.28 * (1.0 - exp(-(top - 0.72) / 0.28))) / top;
    c += mix(float3(-0.004, 0.0, 0.008), float3(0.012, 0.004, -0.010), smoothstep(0.05, 0.6, l)) * smoothstep(0.0, 0.05, l);
    float2 q = (float2(id) + 0.5) / size - 0.5;
    c *= 1.0 - 0.34 * smoothstep(0.12, 0.62, dot(q, q) * 1.35);
    c += (Noise(float2(id) + 5.0, frame) - 0.5) / 255.0;
    color.write(float4(saturate(c), source.a), id);
}
)";
