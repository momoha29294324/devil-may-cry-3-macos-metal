// Boutons PlayStation à la place des boutons Xbox. Le jeu n'écrit jamais le nom d'un bouton : il les dessine depuis quelques
// planches (menus, messages) et dans les pages d'explication des styles. buttons_table.h donne, pour chaque image concernée,
// l'empreinte de ses pixels et l'emplacement des boutons (mac/boutons/table.py la fabrique à partir des fichiers du jeu).
// Les boutons sont redessinés ici, en formes calculées, dans une image agrandie : ils restent nets en 1440p.
// Correspondance par position, comme input.cpp : A = croix, B = rond, X = carré, Y = triangle, LB/RB = L1/R1, LT/RT = L2/R2,
// Back = Create, Start = Options.
#include "buttons.h"

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <unordered_map>

#include <SDL3/SDL.h>

namespace buttons
{
    enum Kind : uint8_t { Cross, Circle, Square, Triangle, L1, R1, L2, R2, Create, Options, Up, Down, Left, Right, Pad, Controls };

    struct Patch
    {
        uint16_t x, y, w, h;
        Kind kind;
        bool clear;   // planche transparente : effacer la case avant de dessiner ; sinon recouvrir l'ancien bouton
    };
    struct Entry
    {
        uint64_t hash;
        uint16_t first, count;
    };
#include "buttons_table.h"

    namespace
    {
        struct V { float x, y; };
        V operator-(V a, V b) { return { a.x - b.x, a.y - b.y }; }
        float Length(V a) { return std::sqrt(a.x * a.x + a.y * a.y); }

        // distances signées (négatif = dedans)
        float Segment(V p, V a, V b)
        {
            const V pa = p - a, ba = b - a;
            const float t = std::clamp((pa.x * ba.x + pa.y * ba.y) / std::max(ba.x * ba.x + ba.y * ba.y, 1e-6f), 0.0f, 1.0f);
            return Length({ pa.x - ba.x * t, pa.y - ba.y * t });
        }
        float Box(V p, V centre, V half, float radius)
        {
            const float dx = std::abs(p.x - centre.x) - half.x + radius, dy = std::abs(p.y - centre.y) - half.y + radius;
            return Length({ std::max(dx, 0.0f), std::max(dy, 0.0f) }) + std::min(std::max(dx, dy), 0.0f) - radius;
        }

        struct Color { float r, g, b, a; };

        // recouvre c par une couche de couverture k
        void Over(Color& c, Color top, float k)
        {
            const float a = top.a * k, out = a + c.a * (1 - a);
            if (out <= 0)
                return;
            c.r = (top.r * a + c.r * c.a * (1 - a)) / out;
            c.g = (top.g * a + c.g * c.a * (1 - a)) / out;
            c.b = (top.b * a + c.b * c.a * (1 - a)) / out;
            c.a = out;
        }

        // caractères en traits, dans une case de 0..0,6 sur 0..1
        float Glyph(char c, V p)
        {
            auto line = [&](std::initializer_list<V> points) {
                float d = 1e9f;
                const V* q = points.begin();
                for (size_t i = 0; i + 1 < points.size(); i++)
                    d = std::min(d, Segment(p, q[i], q[i + 1]));
                return d;
            };
            switch (c)
            {
            case 'L': return line({ { 0.08f, 0 }, { 0.08f, 1 }, { 0.55f, 1 } });
            case 'R': return std::min(line({ { 0.08f, 1 }, { 0.08f, 0 }, { 0.38f, 0 }, { 0.54f, 0.12f }, { 0.54f, 0.4f }, { 0.38f, 0.52f }, { 0.08f, 0.52f } }),
                                      line({ { 0.32f, 0.52f }, { 0.58f, 1 } }));
            case '1': return line({ { 0.12f, 0.2f }, { 0.34f, 0 }, { 0.34f, 1 } });
            default:  return line({ { 0.08f, 0.2f }, { 0.2f, 0.02f }, { 0.42f, 0.02f }, { 0.54f, 0.18f }, { 0.52f, 0.38f }, { 0.08f, 1 }, { 0.56f, 1 } });
            }
        }

        // couleur d'un point (en texels de la planche) d'un bouton de w x h ; aa = largeur du lissage
        Color Shade(Kind kind, V p, float w, float h, float aa, bool opaque)
        {
            Color c{ 0, 0, 0, 0 };
            auto cover = [&](float d) { return std::clamp(0.5f - d / aa, 0.0f, 1.0f); };
            const V m{ w / 2, h / 2 };
            const float light = 1.0f - 0.35f * p.y / h;   // éclairage du haut
            if (kind <= Triangle)
            {
                const float r = std::min(w, h) / 2 - 0.4f, d = Length(p - m);
                Over(c, { 0, 0, 0, 1 }, cover(d - r));
                Over(c, { 0.52f * light, 0.54f * light, 0.60f * light, 1 }, cover(d - r * 0.95f));
                Over(c, { 0.17f * light, 0.18f * light, 0.22f * light, 1 }, cover(d - r * 0.84f));
                static const Color Ink[] = { { 0.49f, 0.72f, 1.0f, 1 }, { 1.0f, 0.36f, 0.38f, 1 }, { 1.0f, 0.55f, 0.82f, 1 }, { 0.25f, 0.90f, 0.66f, 1 } };
                const float k = r * 0.42f, stroke = r * 0.105f;
                float s;
                if (kind == Cross)
                    s = std::min(Segment(p, { m.x - k, m.y - k }, { m.x + k, m.y + k }), Segment(p, { m.x - k, m.y + k }, { m.x + k, m.y - k }));
                else if (kind == Circle)
                    s = std::abs(d - r * 0.47f);
                else if (kind == Square)
                    s = std::abs(Box(p, m, { k, k }, 0.02f * r));
                else
                {
                    const V a{ m.x, m.y - r * 0.56f }, b{ m.x + r * 0.52f, m.y + r * 0.33f }, e{ m.x - r * 0.52f, m.y + r * 0.33f };
                    s = std::min({ Segment(p, a, b), Segment(p, b, e), Segment(p, e, a) });
                }
                Over(c, Ink[kind], cover(s - stroke));
                return c;
            }
            if (kind <= R2)
            {
                const bool trigger = kind == L2 || kind == R2, left = kind == L1 || kind == L2;
                // gâchettes plus hautes, au coin extérieur bien arrondi ; boutons L1/R1 en barre
                const float radius = opaque ? h * 0.12f : trigger ? h * 0.30f : h * 0.24f;   // opaque : recouvrir les coins de l'ancien
                float d = Box(p, m, { w / 2 - 0.4f, h / 2 - 0.4f }, radius);
                if (trigger && !opaque)
                {
                    const float big = h * 0.62f;
                    const V corner{ left ? big : w - big, big };
                    if (p.y < corner.y && (left ? p.x < corner.x : p.x > corner.x))
                        d = std::max(d, Length(p - corner) - big + 0.4f);
                }
                Over(c, { 0.10f, 0.10f, 0.12f, 1 }, cover(d));
                const float edge = std::max(h * 0.06f, 0.5f);
                Over(c, { 0.93f * light, 0.94f * light, 0.97f * light, 1 }, cover(d + edge));
                const float size = h * (trigger ? 0.46f : 0.56f), width = size * 1.42f;
                const V at{ m.x - width / 2, m.y - size / 2 };
                const V q{ (p.x - at.x) / size, (p.y - at.y) / size };
                const float s = std::min(Glyph(left ? 'L' : 'R', q), Glyph(trigger ? '2' : '1', { q.x - 0.82f, q.y })) * size;
                Over(c, { 0.10f, 0.11f, 0.15f, 1 }, cover(s - size * 0.10f));
                return c;
            }
            if (kind <= Options)
            {
                const V half{ std::min(w, h * 0.72f) * 0.36f, h * 0.44f };
                const float d = Box(p, { m.x, m.y }, half, half.x);
                Over(c, { 0.10f, 0.10f, 0.12f, 1 }, cover(d));
                Over(c, { 0.90f * light, 0.91f * light, 0.94f * light, 1 }, cover(d + std::max(h * 0.05f, 0.5f)));
                float s = 1e9f;
                for (int i = -1; i <= 1; i++)
                    s = std::min(s, kind == Options
                        ? Segment(p, { m.x - half.x * 0.5f, m.y + float(i) * h * 0.13f }, { m.x + half.x * 0.5f, m.y + float(i) * h * 0.13f })
                        : Segment(p, { m.x + float(i) * half.x * 0.22f, m.y + h * 0.10f }, { m.x + float(i) * half.x * 0.62f, m.y - h * (i ? 0.11f : 0.17f) }));
                Over(c, { 0.12f, 0.13f, 0.17f, 1 }, cover(s - h * 0.035f));
                return c;
            }
            // croix directionnelle : quatre touches, celle qui compte est allumée
            for (int i = 0; i < 4; i++)
            {
                const Kind side = Kind(Up + i);
                const float r = std::min(w, h) / 2 - 0.4f;
                const V axis = side == Up ? V{ 0, -1 } : side == Down ? V{ 0, 1 } : side == Left ? V{ -1, 0 } : V{ 1, 0 };
                const V rel = p - m;
                const float along = rel.x * axis.x + rel.y * axis.y, across = std::abs(rel.x * axis.y - rel.y * axis.x);
                // touche : bande de largeur constante, pointe vers le centre
                const float d = std::max({ across - r * 0.30f, along - r, (across - along) * 0.7071f + r * 0.12f });
                Over(c, { 0.05f, 0.05f, 0.07f, 1 }, cover(d));
                const Color face = side == kind ? Color{ 0.45f, 1.0f, 0.86f, 1 } : Color{ 0.50f * light, 0.53f * light, 0.58f * light, 1 };
                Over(c, face, cover(d + r * 0.075f));
            }
            return c;
        }

        void Draw(std::vector<uint32_t>& image, uint32_t width, uint32_t height, uint32_t scale, const Patch& p)
        {
            const uint32_t x0 = p.x * scale, y0 = p.y * scale;
            const uint32_t x1 = std::min(uint32_t(p.x + p.w) * scale, width), y1 = std::min(uint32_t(p.y + p.h) * scale, height);
            for (uint32_t y = y0; y < y1; y++)
                for (uint32_t x = x0; x < x1; x++)
                {
                    uint32_t& pixel = image[size_t(y) * width + x];
                    const Color top = Shade(p.kind, { (x - x0 + 0.5f) / scale, (y - y0 + 0.5f) / scale }, p.w, p.h, 1.2f / float(scale), !p.clear);
                    Color c{ (pixel & 0xFF) / 255.0f, (pixel >> 8 & 0xFF) / 255.0f, (pixel >> 16 & 0xFF) / 255.0f, (pixel >> 24) / 255.0f };
                    if (p.clear)
                        c.a = 0;
                    Over(c, top, 1);
                    auto byte = [](float v) { return uint32_t(std::clamp(v, 0.0f, 1.0f) * 255 + 0.5f); };
                    pixel = byte(c.r) | byte(c.g) << 8 | byte(c.b) << 16 | byte(c.a) << 24;
                }
        }

        // ---- dessin de la manette (écran de configuration, page « Controls » du tutoriel) ----
        // manette.png : une DualSense de face, 948x611, fond transparent
        struct Picture { std::vector<uint32_t> pixels; uint32_t width = 0, height = 0; };
        const Picture& Controller()
        {
            static const Picture picture = [] {
                Picture p;
                const char* base = SDL_GetBasePath();   // Contents/Resources dans l'app
                SDL_Surface* file = SDL_LoadPNG((std::string(base ? base : "") + "manette.png").c_str());
                SDL_Surface* s = file ? SDL_ConvertSurface(file, SDL_PIXELFORMAT_RGBA32) : nullptr;
                if (s)
                {
                    p.width = uint32_t(s->w), p.height = uint32_t(s->h);
                    p.pixels.resize(size_t(p.width) * p.height);
                    for (uint32_t y = 0; y < p.height; y++)
                        memcpy(&p.pixels[size_t(y) * p.width], static_cast<uint8_t*>(s->pixels) + size_t(y) * s->pitch, size_t(p.width) * 4);
                }
                else
                    fprintf(stderr, "[boutons] manette.png illisible : %s\n", SDL_GetError());
                SDL_DestroySurface(s);
                SDL_DestroySurface(file);
                return p;
            }();
            return picture;
        }

        Color Unpack(uint32_t v) { return { (v & 255) / 255.0f, (v >> 8 & 255) / 255.0f, (v >> 16 & 255) / 255.0f, (v >> 24) / 255.0f }; }
        uint32_t Pack(Color c)
        {
            auto byte = [](float v) { return uint32_t(std::clamp(v, 0.0f, 1.0f) * 255 + 0.5f); };
            return byte(c.r) | byte(c.g) << 8 | byte(c.b) << 16 | byte(c.a) << 24;
        }

        // point (u, v) de 0 à 1 dans la manette, bilinéaire en alpha prémultiplié ; transparent dehors
        Color Sample(const Picture& p, float u, float v)
        {
            const float x = u * p.width - 0.5f, y = v * p.height - 0.5f;
            const int x0 = int(std::floor(x)), y0 = int(std::floor(y));
            Color sum{ 0, 0, 0, 0 };
            for (int k = 0; k < 4; k++)
            {
                const int xi = x0 + (k & 1), yi = y0 + (k >> 1);
                if (xi < 0 || yi < 0 || xi >= int(p.width) || yi >= int(p.height))
                    continue;
                const float w = (k & 1 ? x - x0 : 1 - (x - x0)) * (k >> 1 ? y - y0 : 1 - (y - y0));
                const Color c = Unpack(p.pixels[size_t(yi) * p.width + xi]);
                sum.r += c.r * c.a * w, sum.g += c.g * c.a * w, sum.b += c.b * c.a * w, sum.a += c.a * w;
            }
            if (sum.a > 0)
                sum.r /= sum.a, sum.g /= sum.a, sum.b /= sum.a;
            return sum;
        }

        void DrawController(std::vector<uint32_t>& image, uint32_t width, uint32_t height, uint32_t scale, V at, V size)
        {
            const Picture& pad = Controller();
            for (uint32_t y = uint32_t(at.y * scale); y < std::min(height, uint32_t((at.y + size.y) * scale) + 1); y++)
                for (uint32_t x = uint32_t(at.x * scale); x < std::min(width, uint32_t((at.x + size.x) * scale) + 1); x++)
                {
                    uint32_t& pixel = image[size_t(y) * width + x];
                    Color c = Unpack(pixel);
                    Over(c, Sample(pad, ((x + 0.5f) / scale - at.x) / size.x, ((y + 0.5f) / scale - at.y) / size.y), 1);
                    pixel = Pack(c);
                }
        }

        // page « Controls » : les traits rouges partent des légendes, écrites par le jeu autour ; ils gardent ce bout-là et
        // rejoignent le bouton correspondant sur la nouvelle manette
        struct Callout { V label, before; float u, v; V elbow{ 0, 0 }; };   // elbow : coude, pour contourner un autre bouton
        const Callout Callouts[] = {
            { { 105.5f, 171.5f }, { 234, 230 }, 0.253f, 0.317f },     // Create
            { { 246.7f, 109.5f }, { 283.5f, 229 }, 0.746f, 0.317f },  // Options
            { { 392.5f, 136 }, { 330, 188.5f }, 0.845f, 0.170f },     // R1
            { { 397, 174 }, { 334, 213 }, 0.828f, 0.370f },           // triangle
            { { 386.5f, 214 }, { 317, 228.5f }, 0.748f, 0.490f, { 343, 221 } },   // carré, entre triangle et rond
            { { 380.5f, 269 }, { 347, 236 }, 0.904f, 0.490f },        // rond
            { { 383, 318 }, { 329, 251 }, 0.823f, 0.600f },           // croix
            { { 127, 276.5f }, { 192, 243 }, 0.340f, 0.720f },        // stick gauche
            { { 291.7f, 349 }, { 291.7f, 275 }, 0.663f, 0.720f } };   // stick droit

        // efface l'ancienne manette et ses traits, à la définition d'origine : l'encadré est uni, les traits sont recouverts
        // par la couleur juste à côté d'eux
        void EraseControls(std::vector<uint32_t>& image, uint32_t width, uint32_t height)
        {
            const std::vector<uint32_t> old = image;
            auto at = [&](int x, int y) { return old[size_t(std::clamp(y, 0, int(height) - 1)) * width + std::clamp(x, 0, int(width) - 1)]; };
            for (const Callout& c : Callouts)
            {
                const V d = c.before - c.label;
                const float n = Length(d);
                const V side{ -d.y / n, d.x / n };
                for (int y = 100; y < 356; y++)
                    for (int x = 95; x < 405; x++)
                    {
                        const V p{ x + 0.5f, y + 0.5f };
                        if (Segment(p, c.label, c.before) > 3.2f)
                            continue;
                        const float s = (p.x - c.label.x) * side.x + (p.y - c.label.y) * side.y, away = s < 0 ? -5.5f : 5.5f;
                        image[size_t(y) * width + x] = at(int(p.x + side.x * (away - s)), int(p.y + side.y * (away - s)));
                    }
            }
            const uint32_t panel = at(165, 150);
            for (int y = 157; y < 306; y++)
                for (int x = 148; x < 378; x++)
                {
                    // hors de l'encadré, le halo de l'ancienne manette dépasse un peu : couleur prise plus loin sur la ligne
                    const bool inside = x >= 153 && x < 370;
                    image[size_t(y) * width + x] = inside ? panel : image[size_t(y) * width + (x < 200 ? 144 : 384)];
                }
        }

        void DrawControls(std::vector<uint32_t>& image, uint32_t width, uint32_t height, uint32_t scale)
        {
            const V at{ 158, 165 }, size{ 209, 134.7f };
            // halo rouge, comme l'original : calculé tous les demi-texels, puis lissé
            const Picture& pad = Controller();
            constexpr int X0 = 142, Y0 = 150, GW = 482, GH = 328;
            std::vector<float> glow(GW * GH);
            for (int j = 0; j < GH; j++)
                for (int i = 0; i < GW; i++)
                    for (int k = 0; k < 12; k++)
                        for (float r : { 2.0f, 4.5f, 7.0f })
                            glow[size_t(j) * GW + i] += Sample(pad, (X0 + i * 0.5f + r * std::cos(k * 0.5236f) - at.x) / size.x,
                                (Y0 + j * 0.5f + r * std::sin(k * 0.5236f) - at.y) / size.y).a / 36.0f;
            for (uint32_t y = Y0 * scale; y < (Y0 + GH / 2 - 1) * scale && y < height; y++)
                for (uint32_t x = X0 * scale; x < (X0 + GW / 2 - 1) * scale && x < width; x++)
                {
                    const float gx = ((x + 0.5f) / scale - X0) * 2, gy = ((y + 0.5f) / scale - Y0) * 2;
                    const int i = int(gx), j = int(gy);
                    const float fx = gx - i, fy = gy - j, *g = &glow[size_t(j) * GW + i];
                    const float k = (g[0] * (1 - fx) + g[1] * fx) * (1 - fy) + (g[GW] * (1 - fx) + g[GW + 1] * fx) * fy;
                    if (k <= 0)
                        continue;
                    uint32_t& pixel = image[size_t(y) * width + x];
                    Color c = Unpack(pixel);
                    Over(c, { 0.85f, 0.02f, 0.06f, 1 }, std::min(k * 1.5f, 0.9f));
                    pixel = Pack(c);
                }
            DrawController(image, width, height, scale, at, size);
            for (const Callout& c : Callouts)
            {
                const V end{ at.x + c.u * size.x, at.y + c.v * size.y };
                const int x0 = int((std::min(c.label.x, end.x) - 3) * scale), x1 = int((std::max(c.label.x, end.x) + 3) * scale);
                const int y0 = int((std::min({ c.label.y, end.y, c.elbow.y > 0 ? c.elbow.y : end.y }) - 3) * scale), y1 = int((std::max(c.label.y, end.y) + 3) * scale);
                for (int y = std::max(y0, 0); y < std::min(y1, int(height)); y++)
                    for (int x = std::max(x0, 0); x < std::min(x1, int(width)); x++)
                    {
                        const V p{ (x + 0.5f) / scale, (y + 0.5f) / scale };
                        const float line = c.elbow.x > 0 ? std::min(Segment(p, c.label, c.elbow), Segment(p, c.elbow, end)) : Segment(p, c.label, end);
                        const float d = std::min(line - 0.65f, Length(p - end) - 1.7f);
                        if (d > 1)
                            continue;
                        uint32_t& pixel = image[size_t(y) * width + x];
                        Color v = Unpack(pixel);
                        Over(v, { 0.86f, 0.0f, 0.09f, 1 }, std::clamp(0.5f - d * scale / 1.2f, 0.0f, 1.0f));
                        pixel = Pack(v);
                    }
            }
        }

        // agrandissement bilinéaire, comme l'échantillonneur du jeu : le reste de l'image garde son aspect
        std::vector<uint32_t> Enlarge(const std::vector<uint32_t>& in, uint32_t w, uint32_t h, uint32_t scale)
        {
            std::vector<uint32_t> out(size_t(w) * scale * h * scale);
            for (uint32_t y = 0; y < h * scale; y++)
            {
                const float fy = std::clamp((y + 0.5f) / scale - 0.5f, 0.0f, float(h - 1));
                const uint32_t y0 = uint32_t(fy), y1 = std::min(y0 + 1, h - 1), ty = uint32_t((fy - y0) * 256);
                for (uint32_t x = 0; x < w * scale; x++)
                {
                    const float fx = std::clamp((x + 0.5f) / scale - 0.5f, 0.0f, float(w - 1));
                    const uint32_t xa = uint32_t(fx), xb = std::min(xa + 1, w - 1), tx = uint32_t((fx - xa) * 256);
                    const uint32_t a = in[size_t(y0) * w + xa], b = in[size_t(y0) * w + xb], c = in[size_t(y1) * w + xa], d = in[size_t(y1) * w + xb];
                    uint32_t v = 0;
                    for (int s = 0; s < 32; s += 8)
                        v |= ((((a >> s & 255) * (256 - tx) + (b >> s & 255) * tx) * (256 - ty) +
                               ((c >> s & 255) * (256 - tx) + (d >> s & 255) * tx) * ty) >> 16) << s;
                    out[size_t(y) * w * scale + x] = v;
                }
            }
            return out;
        }
    }

    uint64_t Hash(const uint32_t* rgba, size_t count)
    {
        // couleurs seules des pixels visibles : l'alpha peut être remis à l'échelle au chargement
        uint64_t h = 1469598103934665603ull;
        for (size_t i = 0; i < count; i++)
            h = (h ^ (rgba[i] >> 24 ? rgba[i] & 0xFFFFFF : 0)) * 1099511628211ull;
        return h;
    }

    bool Enabled()
    {
        static const bool on = [] { const char* e = getenv("DMC3_BUTTONS"); return !e || strcasecmp(e, "xbox") != 0; }();
        return on;
    }

    uint32_t Replace(uint32_t& width, uint32_t& height, std::vector<uint32_t>& rgba, uint32_t scale)
    {
        if (!Enabled() || width < 128 || height < 128 || width > 512 || height > 512)
            return 1;
        static const std::unordered_map<uint64_t, const Entry*> known = [] {
            std::unordered_map<uint64_t, const Entry*> m;
            for (const Entry& e : Entries)
                m[e.hash] = &e;
            return m;
        }();
        const uint64_t hash = Hash(rgba.data(), rgba.size());
        static const bool log = getenv("DMC3_LOG_BUTTONS") != nullptr;
        auto it = known.find(hash);
        if (log)
            fprintf(stderr, "[boutons] image %016llX %ux%u%s\n", (unsigned long long)hash, width, height, it != known.end() ? " : remplacée" : "");
        if (it == known.end())
            return 1;
        const Patch* patches = Patches + it->second->first;
        const bool controls = patches[0].kind == Controls, controller = patches[0].kind == Pad;
        if ((controls || controller) && !Controller().width)
            return 1;
        if (controls)
            EraseControls(rgba, width, height);
        if (controller)   // l'image ne contient que la manette
            std::fill(rgba.begin(), rgba.end(), 0u);
        if (scale > 1)
            rgba = Enlarge(rgba, width, height, scale);
        width *= scale;
        height *= scale;
        if (controls)
            DrawControls(rgba, width, height, scale);
        else if (controller)
            DrawController(rgba, width, height, scale, { float(patches[0].x), float(patches[0].y) }, { float(patches[0].w), float(patches[0].h) });
        else
            for (uint32_t i = 0; i < it->second->count; i++)
                Draw(rgba, width, height, scale, patches[i]);
        return scale;
    }
}
