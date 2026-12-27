// CDamageCalc (un par personnage) applique un coup : +12 celui qui le reçoit, +8 ses jauges (+8 la vie). vf3 = sub_821690B8, vf4 =
// sub_82168DA0 : r3 le calcul, r4 l'attaque, r5 son auteur. Personnages et tirs : +20 genre (0 à 2 côté joueur : 0 Dante lui-même,
// 2 ses balles ; 3 et 4 ennemis), +32 position. Cette partie d'un personnage commence 80 octets après l'objet CPlDante, celui de
// SetDante, Weapon, Rank et Devil. CPlDante : +17012 jauge de style (rang, puis points), tenue par sub_8237FC70.
#include "hits.h"
#include "gpu.h"
#include "kernel.h"
#include "renderer.h"

#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <mutex>

namespace
{
    constexpr uint32_t DanteTable = 0x8200CBC4, BatTable = 0x8200C5C4, Actor = 80, Style = 17012;   // armes : voir Weapon
    std::mutex mutex;
    std::vector<hits::Hit> recent;
    std::atomic<uint32_t> dante{ 0 };

    float LoadFloat(uint32_t a)
    {
        const uint32_t bits = kernel::Load32(a);
        float f;
        memcpy(&f, &bits, 4);
        return f;
    }

    float Life(uint32_t calc) { return LoadFloat(kernel::Load32(calc + 8) + 8); }

    void Landed(uint32_t calc, uint32_t attack, uint32_t from, float before)
    {
        const uint32_t to = kernel::Load32(calc + 12);
        if (!to || kernel::Load32(to + 20) < 3)
            return;
        // les chauves-souris de Nevan font l'essentiel de ses dégâts : des tirs à part, plus faibles et nombreux
        const bool sword = kernel::Load32(from) == DanteTable && kernel::Load32(from + 20) == 0;
        const uint32_t player = sword ? from - Actor : dante.load();
        if (!player || (!sword && (kernel::Load32(from) != BatTable || hits::Weapon(player) != 3)))
            return;
        dante = player;
        const float after = Life(calc), damage = before - after;
        static const bool log = getenv("DMC3_LOG_HITS") != nullptr;
        if (log)
            fprintf(stderr, "[coup] arme %u, dégâts %g, vie %g, rang %u\n", hits::Weapon(player), damage, after, hits::Rank());
        static const char* forced = getenv("DMC3_HIT_KIND");   // essais : la même aura pour toutes les armes
        const hits::Kind kind = forced ? hits::Kind(atoi(forced)) : hits::KindOf(hits::Weapon(player));
        if (kind == hits::None || !(damage > 0))
            return;
        // au bord de l'ennemi du côté de Dante ; un très grand ennemi est touché à portée de lame, pas en son centre
        const float x = LoadFloat(from + 32), y = LoadFloat(from + 36), z = LoadFloat(from + 40);
        const float dx = LoadFloat(to + 32) - x, dy = LoadFloat(to + 36) - y, dz = LoadFloat(to + 40) - z, d = std::sqrt(dx * dx + dz * dz);
        const float reach = std::clamp(d - 25.0f, std::min(d, 30.0f), 150.0f), k = d > 1 ? reach / d : 0;
        static uint32_t count = 0;
        const uint32_t seed = ++count;
        const float side = float(seed * 7 % 11) / 10 - 0.5f;
        hits::Hit h{ x + dx * k, y + std::clamp(dy, -80.0f, 80.0f) + 105 + side * 40, z + dz * k };
        h.power = std::clamp(0.55f + damage / 200, 0.6f, 1.25f) + (after <= 0 ? 0.3f : 0);
        if (!sword)
            h.power *= 0.7f;
        h.kind = kind;
        h.frame = gpu::Stats().frame;
        h.seed = seed;
        std::lock_guard lock(mutex);
        // coups en rafale (Million Stab) : les suivants sont plus petits, sinon tout devient noir
        for (const hits::Hit& o : recent)
            if (o.frame + 10 > h.frame)
            {
                h.power *= 0.7f;
                break;
            }
        recent.insert(recent.begin(), h);
        if (recent.size() > 8)
            recent.resize(8);
    }
}

namespace hits
{
    std::vector<Hit> Recent()
    {
        const uint64_t now = gpu::Stats().frame;
        std::lock_guard lock(mutex);
        std::erase_if(recent, [&](const Hit& h) { return h.frame + Lasts < now; });
        return recent;
    }

    void SetDante(uint32_t player)
    {
        dante = player;
        // DMC3_HIT_SHOTS=2,8,20 : essais, une capture à chacun de ces âges de chaque coup
        static const std::vector<uint64_t> shots = [] {
            std::vector<uint64_t> v;
            if (const char* e = getenv("DMC3_HIT_SHOTS"))
                for (const char* c = e; c; c = strchr(c, ',') ? strchr(c, ',') + 1 : nullptr)
                    v.push_back(uint64_t(atoi(c)));
            return v;
        }();
        if (shots.empty())
            return;
        const uint64_t now = gpu::Stats().frame;
        std::lock_guard lock(mutex);
        for (const Hit& h : recent)
            for (uint64_t age : shots)
                if (now == h.frame + age && h.seed <= 12)
                {
                    char name[48];
                    snprintf(name, sizeof(name), "coup%02u_%02u", h.seed, unsigned(age));
                    renderer::RequestScreenshot(name);
                    return;
                }
    }

    uint32_t Rank()
    {
        static const char* forced = getenv("DMC3_HIT_RANK");   // essais
        if (forced)
            return uint32_t(atoi(forced));
        const uint32_t d = dante.load();
        return d ? std::min(kernel::Load32(d + Style), 7u) : 0;
    }

    Kind InHand()
    {
        const uint32_t d = dante.load();
        return d ? KindOf(Weapon(d)) : None;
    }

    bool Devil()
    {
        const uint32_t d = dante.load();
        return d && kernel::Load32(d + 11440) == 1;
    }

    // les deux armes portées, un octet chacune, et celle qui est en main
    uint32_t Weapon(uint32_t player) { return *kernel::Guest<uint8_t>(player + 16912 + (kernel::Load32(player + 16904) & 1)); }

    Kind KindOf(uint32_t weapon) { return weapon == 0 ? Dark : weapon == 3 ? Violet : weapon == 4 ? White : weapon == 2 ? Blaze : None; }
}

GUEST_DECLARE_ORIGINAL(821690B8);
GUEST_OVERRIDE(821690B8)
{
    const uint32_t calc = ctx.r3.u32, attack = ctx.r4.u32, from = ctx.r5.u32;
    const bool valid = calc && attack && from && ctx.r6.u32;
    const float before = valid ? Life(calc) : 0;
    GUEST_ORIGINAL(821690B8)(ctx, base);
    if (valid)
        Landed(calc, attack, from, before);
}

GUEST_DECLARE_ORIGINAL(82168DA0);
GUEST_OVERRIDE(82168DA0)
{
    const uint32_t calc = ctx.r3.u32, attack = ctx.r4.u32, from = ctx.r5.u32;
    const bool valid = calc && attack && from && ctx.r6.u32;
    const float before = valid ? Life(calc) : 0;
    GUEST_ORIGINAL(82168DA0)(ctx, base);
    if (valid)
        Landed(calc, attack, from, before);
}
