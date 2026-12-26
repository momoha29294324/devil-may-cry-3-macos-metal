// Reprise au même endroit et sauvegarde automatique. Le jeu ne retient que la mission ; ici, l'état complet de la mission est
// écrit à côté de sa sauvegarde, puis remis avant la création de la salle.
//
//   - CSceneGame G : tout ce qui survit à un changement de salle. R = G + 52 (session de jeu : orbes, objets, équipement en
//     R + 336), M = G + 528 (portes, énigmes, objets pris ; +16 fichier de la mission, +28 position dans son script, +264 salle,
//     +266 entrée), G + 2512 chargeur des salles (jamais recopié) ;
//   - session 0x827BA8E0 : la partie telle qu'une case l'enregistre ; sub_822A17F0 y recopie R ;
//   - sub_8229C400(M) : premier morceau de la mission ; sub_8233C7A0 : place Dante à l'entrée de la salle.
//
// Fichiers dans <sauvegardes>/../reprise : caseN.bin (sauvegarde faite dans le menu pause), caseN-auto.bin, et caseN-gardee.bin (la
// mission en cours, quand le joueur en rejoue une autre). Chacun porte l'empreinte
// de la case dont il part : une case réenregistrée ailleurs ou recopiée d'une autre partie ne reprend rien.
#include "kernel.h"
#include "gpu.h"
#include "input.h"
#include "renderer.h"

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <string>

namespace
{
    namespace fs = std::filesystem;
    constexpr uint32_t Session = 0x827BA8E0, SessionSize = 1810;
    constexpr uint32_t World = 0x827BC3AC, Record = 0x827BC3B0;
    constexpr uint32_t BlockA = 52, SizeA = 2512 - 52, BlockB = 3724, SizeB = 3976 - 3724;
    constexpr uint32_t Mission = 528;
    constexpr int32_t Auto = -1, Kept = -2;
    constexpr uint32_t DataSize = 0x708;   // sans la somme de contrôle, calculée après

    struct Snapshot
    {
        uint32_t magic = 0x32525052;
        int32_t kind = 0;          // 1 : dans une mission, à sa place ; 2 : à l’entrée de la salle ; 0 : entre deux missions
        int32_t slot = -1;
        uint64_t base = 0;         // empreinte de la case d'où part cette partie
        uint32_t scene = 0, file = 0;
        float place[4] = {};
        uint8_t session[SessionSize] = {};
        uint8_t a[SizeA] = {}, b[SizeB] = {};
    };

    Snapshot pending;              // à remettre au lancement de la mission
    bool fresh = false;            // case chargée ou écran de choix affiché : la prochaine mission peut reprendre (pas « Restart »)
    int32_t from = 0;              // enregistrement choisi pour la mission qui se lance
    bool chosen = false, whole = false, placing = false;
    int32_t source = 0;            // d'où vient la session en cours
    uint32_t finished = 0;         // mission terminée depuis le chargement : son enregistrement ne vaut plus rien
    int32_t slot = -1;             // case chargée ou enregistrée en dernier
    uint64_t base = 0;

    bool Enabled()
    {
        static const bool on = [] { const char* e = getenv("DMC3_RESUME"); return e && atoi(e) != 0; }();
        return on;
    }

    fs::path PathOf(int32_t which)
    {
        const char* env = getenv("DMC3_SAVE_DIR");
        fs::path dir = fs::path(env ? env : "saves").parent_path() / "reprise";
        std::error_code ignored;
        fs::create_directories(dir, ignored);
        const char* name = which == Auto ? "-auto.bin" : which == Kept ? "-gardee.bin" : ".bin";
        return dir / ("case" + std::to_string((which < 0 ? slot : which) + 1) + name);
    }

    bool Write(const Snapshot& s, int32_t which)
    {
        const fs::path path = PathOf(which), draft = path.string() + ".tmp";
        FILE* f = fopen(draft.c_str(), "wb");
        if (!f)
            return false;
        const bool ok = fwrite(&s, sizeof(s), 1, f) == 1;
        if (fclose(f) == 0 && ok && rename(draft.c_str(), path.c_str()) == 0)   // jamais de fichier à moitié écrit
            return true;
        fprintf(stderr, "[reprise] erreur d'écriture : %s\n", draft.c_str());
        return false;
    }

    bool Read(Snapshot& s, int32_t which)
    {
        FILE* f = fopen(PathOf(which).c_str(), "rb");
        if (!f)
            return false;
        const bool ok = fread(&s, sizeof(s), 1, f) == 1 && s.magic == Snapshot().magic;
        fclose(f);
        return ok;
    }

    uint32_t MissionOf(const Snapshot& s)
    {
        uint32_t raw;
        memcpy(&raw, s.session, 4);
        return __builtin_bswap32(raw);
    }

    void Remove(int32_t which)
    {
        std::error_code ignored;
        fs::remove(PathOf(which), ignored);
    }

    // empreinte des données d'une case (l'en-tête, avec la date, change encore après l'enregistrement)
    uint64_t SlotPrint(const PPCContext& ctx, uint32_t which)
    {
        const uint32_t data = kernel::CallGuest(ctx, 0x8243AFE0, { 0, which });
        uint64_t h = 1469598103934665603ull;
        for (uint32_t i = 0; data && i < DataSize; i++)
            h = (h ^ *kernel::Guest<uint8_t>(data + i)) * 1099511628211ull;
        return data ? h : 0;
    }

    float LoadFloat(uint32_t a)
    {
        const uint32_t bits = kernel::Load32(a);
        float f;
        memcpy(&f, &bits, 4);
        return f;
    }

    uint32_t CurrentRoom() { return kernel::Load32(kernel::Load32(World) - 336 + 16); }

    // Dante, si la partie est en main : salle lancée, ni cinématique ni menu
    uint32_t PlayerInControl()
    {
        const uint32_t world = kernel::Load32(World), record = kernel::Load32(Record);
        if (!world || !record || kernel::Load32(world - 336 + 24) != 1)
            return 0;
        const uint8_t* w = kernel::Guest<uint8_t>(world);
        if (w[8] || w[9] || w[10] || *kernel::Guest<uint8_t>(record - 52 + Mission + 166))
            return 0;
        return kernel::Load32(world + 12);
    }

    // même test que le jeu pour choisir la musique de combat (sub_8229F388)
    bool Fighting()
    {
        const uint32_t o = kernel::Load32(kernel::Load32(World) + 32);
        if (!o)
            return false;
        const uint32_t p = kernel::Load32(o + 8);
        return (p && kernel::Load32(p)) || kernel::Load32(o + 28) != kernel::Load32(o + 32) || *kernel::Guest<uint8_t>(o + 26) == 1;
    }

    // sync : recopier l'état de Dante dans la session (déjà fait quand le jeu enregistre une case)
    bool Capture(const PPCContext& ctx, Snapshot& s, bool sync)
    {
        const uint32_t world = kernel::Load32(World), record = kernel::Load32(Record);
        const uint32_t player = world ? kernel::Load32(world + 12) : 0;
        if (!player || !record)
            return false;
        uint8_t* session = kernel::Guest<uint8_t>(Session);
        uint8_t before[SessionSize];
        memcpy(before, session, SessionSize);
        if (sync)
        {
            kernel::CallGuest(ctx, kernel::Load32(kernel::Load32(player) + 32), { player, record + 336 });
            kernel::CallGuest(ctx, 0x822A17F0, { record, Session });
        }
        s.kind = 1;
        s.scene = record - 52;
        s.file = kernel::Load32(s.scene + Mission + 16);
        for (int i = 0; i < 3; i++)
            s.place[i] = LoadFloat(player + 112 + 4 * i);
        s.place[3] = LoadFloat(player + 164);
        memcpy(s.session, session, SessionSize);
        memcpy(s.a, kernel::Guest<uint8_t>(s.scene + BlockA), SizeA);
        memcpy(s.b, kernel::Guest<uint8_t>(s.scene + BlockB), SizeB);
        // M + 264 peut déjà désigner la salle suivante : la salle en cours et son entrée sont dans CSceneGameMain
        const uint32_t here = __builtin_bswap32(CurrentRoom() << 16 | (kernel::Load32(world - 336 + 20) & 0xFFFF));
        memcpy(s.a + Mission + 264 - BlockA, &here, 4);
        if (sync)
            memcpy(session, before, SessionSize);
        return true;
    }

    // Les pointeurs vers la mission et son fichier suivent leur nouvelle adresse ; ceux vers des objets du jeu gardent leur
    // valeur actuelle.
    void Restore(uint32_t scene, const uint8_t* from, uint32_t offset, uint32_t size)
    {
        static const bool log = getenv("DMC3_LOG_RESUME") != nullptr;
        const uint32_t file = kernel::Load32(scene + Mission + 16);
        for (uint32_t i = 0; i < size; i += 4)
        {
            uint32_t raw;
            memcpy(&raw, from + i, 4);
            const uint32_t saved = __builtin_bswap32(raw), at = scene + offset + i, now = kernel::Load32(at);
            uint32_t value = saved;
            const char* why = nullptr;
            if (offset + i >= Mission + 1948 && offset + i < Mission + 1968)
                continue;   // objets de la salle en cours (le jeu remet ces cinq pointeurs à zéro en la quittant)
            auto code = [](uint32_t v) { return v >= 0x82000000 && v < 0x83000000; };
            auto heap = [](uint32_t v) { return !(v & 3) && ((v >= 0x40000000 && v < 0x4C000000) || (v >= 0xA0000000 && v < 0xE0000000)); };
            if (saved >= pending.scene && saved < pending.scene + 0x2000)
                value = saved - pending.scene + scene, why = "scène";
            else if (saved >= pending.file && saved < pending.file + 0x40000)
                value = saved - pending.file + file, why = "fichier";
            else if (code(saved) || code(now))
                value = now, why = "code";
            else if (heap(saved) || heap(now))
                why = "à voir";
            if (log && (why || saved != now))
                fprintf(stderr, "[reprise] G+%u : enregistré %08X, actuel %08X -> %08X %s\n", offset + i, saved, now, value, why ? why : "");
            kernel::Store32(at, value);
        }
    }
}

// enregistrement d'une case : r3 = tâche (+632 : 5 depuis le menu pause d'une mission), r4 = case
GUEST_DECLARE_ORIGINAL(824293E8);
GUEST_OVERRIDE(824293E8)
{
    const PPCContext before = ctx;
    const uint32_t which = ctx.r4.u32;
    const bool inMission = kernel::Load32(ctx.r3.u32 + 632) == 5;
    GUEST_ORIGINAL(824293E8)(ctx, base);
    if (!Enabled() || which >= 10)
        return;
    // hors mission : une mission quittée en cours reste reprenable, avec la partie telle qu'elle est maintenant
    Snapshot left;
    bool keep = false;
    for (int32_t c : { Auto, Kept, slot })
        if (slot >= 0 && !keep && Read(left, c) && left.kind && left.slot == slot && left.base == ::base && MissionOf(left) != finished)
            keep = true;
    if (slot >= 0)
        Remove(Auto);
    slot = int32_t(which);
    ::base = SlotPrint(before, which);
    Snapshot s;
    if (inMission && Capture(before, s, false))
    {
        s.slot = slot;
        s.base = ::base;
        Write(s, slot);
        Remove(Kept);
    }
    else
    {
        Remove(slot);
        Remove(Kept);
        if (keep)
        {
            left.slot = slot;
            left.base = ::base;
            Write(left, Kept);
        }
    }
    Remove(Auto);
    source = slot;
    fprintf(stderr, "[reprise] case %u enregistrée, %s\n", which + 1, inMission ? "avec l'endroit" : "entre deux missions");
}

// chargement d'une case (r4) dans la session
GUEST_DECLARE_ORIGINAL(82429A20);
GUEST_OVERRIDE(82429A20)
{
    const PPCContext before = ctx;
    const uint32_t which = ctx.r4.u32;
    GUEST_ORIGINAL(82429A20)(ctx, base);
    input::Mark("charge");
    if (!Enabled() || which >= 10)
        return;
    slot = int32_t(which);
    ::base = SlotPrint(before, which);
    fresh = true;
    finished = 0;
    source = slot;
    for (int32_t c : { Auto, slot })
        if (Read(pending, c) && pending.slot == slot && pending.base == ::base)
        {
            memcpy(kernel::Guest<uint8_t>(Session), pending.session, SessionSize);
            source = c;
            fprintf(stderr, "[reprise] case %u : %s, mission %u\n", which + 1, c == Auto ? "sauvegarde automatique" : "sauvegarde du menu pause",
                kernel::Load32(Session));
            return;
        }
}

// CSceneMisSelect::vf3 : écran de choix de la mission
GUEST_DECLARE_ORIGINAL(82340C70);
GUEST_OVERRIDE(82340C70)
{
    fresh = Enabled();
    GUEST_ORIGINAL(82340C70)(ctx, base);
}

// CSceneGame, premier état : construit la partie à partir de la session. C'est ici que se choisit la reprise, car les armes et
// les coups chargés juste après doivent être ceux de l'enregistrement.
GUEST_DECLARE_ORIGINAL(8233A1F0);
GUEST_OVERRIDE(8233A1F0)
{
    if (fresh && !*kernel::Guest<uint8_t>(ctx.r3.u32 + 13))
    {
        fresh = chosen = false;
        uint8_t* now = kernel::Guest<uint8_t>(Session);
        for (int32_t c : { Auto, Kept, slot })
        {
            // même mission, même difficulté, même personnage que dans l'enregistrement
            if (slot < 0 || !Read(pending, c) || pending.kind == 0 || pending.slot != slot || pending.base != ::base ||
                MissionOf(pending) == finished || memcmp(now, pending.session, 4) || memcmp(now + 12, pending.session + 12, 5) ||
                now[20] != pending.session[20])
                continue;
            chosen = true;
            from = c;
            // la partie a pu avancer depuis (ancienne mission rejouée) : dans ce cas, seule la mission est reprise
            whole = c == Auto || (c == slot && source == slot);
            if (whole)
                memcpy(now, pending.session, SessionSize);
            break;
        }
    }
    GUEST_ORIGINAL(8233A1F0)(ctx, base);
}

// premier morceau de la mission (r3 = M) : à la place, la salle enregistrée
GUEST_DECLARE_ORIGINAL(8229C400);
GUEST_OVERRIDE(8229C400)
{
    const uint32_t mission = ctx.r3.u32, scene = mission - Mission;
    placing = false;
    if (chosen)
    {
        chosen = false;
        const uint32_t skip = whole ? 0 : Mission - BlockA;
        Restore(scene, pending.a + skip, BlockA + skip, SizeA - skip);
        Restore(scene, pending.b, BlockB, SizeB);
        kernel::Store32(mission + 260, 0);
        placing = pending.kind == 1;
        const uint32_t room = uint32_t(int32_t(int16_t(kernel::Load32(mission + 264) >> 16)));
        fprintf(stderr, "[reprise] mission %u, salle %d, position %.0f %.0f %.0f (%s, %s)\n", kernel::Load32(Session), int32_t(room), pending.place[0],
            pending.place[1], pending.place[2], from == Auto ? "automatique" : from == Kept ? "gardée" : "case", whole ? "tout" : "mission seule");
        kernel::CallGuest(ctx, 0x822A1150, { kernel::Load32(mission + 32), room });
        return;
    }
    GUEST_ORIGINAL(8229C400)(ctx, base);
    if (Enabled() && slot >= 0)
    {
        // début d'une mission : elle remplace la sauvegarde automatique, sauf si une autre mission était en cours
        Snapshot s;
        if (Read(s, Auto) && s.kind && s.slot == slot && s.base == ::base && MissionOf(s) != kernel::Load32(Session) && MissionOf(s) != finished)
            rename(PathOf(Auto).c_str(), PathOf(Kept).c_str());
        s = Snapshot();
        s.slot = slot;
        s.base = ::base;
        memcpy(s.session, kernel::Guest<uint8_t>(Session), SessionSize);
        Write(s, Auto);
        source = Auto;
        fprintf(stderr, "[reprise] automatique : début de la mission %u\n", kernel::Load32(Session));
    }
}

// place le joueur à l'entrée de la salle (r3 = CSceneGameMain, +8272 le joueur)
GUEST_DECLARE_ORIGINAL(8233C7A0);
GUEST_DECLARE_ORIGINAL(822D2948);
GUEST_OVERRIDE(8233C7A0)
{
    const uint32_t main = ctx.r3.u32;
    GUEST_ORIGINAL(8233C7A0)(ctx, base);
    if (!placing)
        return;
    placing = false;
    ctx.r3.u64 = kernel::Load32(main + 8272);
    ctx.r8.u64 = *kernel::Guest<uint8_t>(kernel::Load32(main + 8272) + 11360);
    ctx.f1.f64 = pending.place[0];
    ctx.f2.f64 = pending.place[1];
    ctx.f3.f64 = pending.place[2];
    ctx.f4.f64 = pending.place[3];
    GUEST_ORIGINAL(822D2948)(ctx, base);
}

// ---- icône du jeu pendant une sauvegarde automatique ----
// L'épée qui tourne (SAVEDATA/LOADERICON.PNG), que le jeu montre lui-même quand il enregistre une case : sub_82124A50 l'anime à
// chaque image, fondus compris ; sub_821249B8(x, y) la place (-1 à 1, y vers le bas) et sub_821249D0(1 ou 0) la montre ou la cache.
namespace
{
    constexpr uint32_t IconX = 0x827B0D30, IconAlpha = 0x827B0D34, IconShown = 0x827B0D38, IconY = 0x827102C0;
    constexpr uint32_t IconVertices = 0x82A0AAF0;   // 4 sommets de 24 octets, x et y en tête
    constexpr float AutoX = 0.86f, AutoY = 0.76f, AutoSize = 0.55f;
    constexpr int AutoFrames = 90;                  // durée avant la disparition, fondu d'entrée (50 images) compris
    int iconFrames = 0;
    bool iconOurs = false;                          // affichée par la sauvegarde automatique, pas par le jeu
    uint32_t iconPlace[2] = {};                     // place donnée par le jeu, remise ensuite

    void StoreFloat(uint32_t a, float f)
    {
        uint32_t bits;
        memcpy(&bits, &f, 4);
        kernel::Store32(a, bits);
    }

    void ShowIcon()
    {
        if (iconOurs || *kernel::Guest<uint8_t>(IconShown) || LoadFloat(IconAlpha) > 0)
            return;   // le jeu s'en sert déjà
        iconPlace[0] = kernel::Load32(IconX);
        iconPlace[1] = kernel::Load32(IconY);
        StoreFloat(IconX, AutoX);
        StoreFloat(IconY, AutoY);
        *kernel::Guest<uint8_t>(IconShown) = 1;
        iconFrames = AutoFrames;
        iconOurs = true;
    }

    void ReleaseIcon()
    {
        if (!iconOurs)
            return;
        iconOurs = false;
        kernel::Store32(IconX, iconPlace[0]);
        kernel::Store32(IconY, iconPlace[1]);
    }
}

// le jeu place ou montre son icône : elle redevient la sienne
GUEST_DECLARE_ORIGINAL(821249B8);
GUEST_OVERRIDE(821249B8)
{
    ReleaseIcon();
    GUEST_ORIGINAL(821249B8)(ctx, base);
}

GUEST_DECLARE_ORIGINAL(821249D0);
GUEST_OVERRIDE(821249D0)
{
    ReleaseIcon();
    GUEST_ORIGINAL(821249D0)(ctx, base);
}

GUEST_DECLARE_ORIGINAL(82124A50);
GUEST_OVERRIDE(82124A50)
{
    if (iconOurs && iconFrames > 0 && --iconFrames == 0)
        *kernel::Guest<uint8_t>(IconShown) = 0;
    GUEST_ORIGINAL(82124A50)(ctx, base);
    if (iconOurs && iconFrames == 0 && LoadFloat(IconAlpha) <= 0)
        ReleaseIcon();
}

// dessin de sommets donnés par le jeu (r7) : l'icône automatique est plus petite que celle des menus
GUEST_DECLARE_ORIGINAL(82449BD8);
GUEST_OVERRIDE(82449BD8)
{
    if (iconOurs && ctx.r7.u32 == IconVertices)
        for (uint32_t v = 0; v < 4; v++)
        {
            const uint32_t at = IconVertices + 24 * v;
            StoreFloat(at, AutoX + (LoadFloat(at) - AutoX) * AutoSize);
            StoreFloat(at + 4, AutoY + (LoadFloat(at + 4) - AutoY) * AutoSize);
        }
    GUEST_ORIGINAL(82449BD8)(ctx, base);
}

namespace resume
{
    // écran de fin : la mission est gagnée, son enregistrement en cours de route n'a plus de sens
    void MissionDone()
    {
        if (!Enabled())
            return;
        finished = kernel::Load32(Session);
        Snapshot s;
        for (int32_t c : { Auto, Kept })
            if (Read(s, c) && s.kind && MissionOf(s) == finished)
                Remove(c);
        fprintf(stderr, "[reprise] mission %u terminée\n", finished);
    }

    uint32_t wait = 0;   // images avant la prochaine sauvegarde automatique

    // DMC3_COMMANDS=1 : ordres donnés au jeu pendant qu'il tourne, une ligne par ordre dans <sauvegardes>/../commande.txt (écrit
    // ailleurs puis renommé) ; la réponse arrive dans reponse.txt. Lu seulement quand le joueur a la main : un ordre donné pendant un
    // menu ou une cinématique attend la suite.
    //   etat, sauver
    //   orbes N, etoile_l N, etoile_s N, etoile_dt N, eau_benite N : ajoute N (négatif : retire), dans les limites du jeu
    //   vie N|max, vie_max N, dt N|max, dt_max N : fixe la valeur (1000 = une barre de vie ou une rune)
    //   vie_infinie 0|1, dt_infini 0|1 : jusqu'à la fermeture du jeu
    //   lire B D [N], ecrire B D HEXA : mots de 32 bits à la distance D de B (partie, joueur ou session)
    struct Item { const char* name; uint32_t offset; int32_t most; };
    constexpr Item Items[] = { { "etoile_l", 48, 30 }, { "etoile_s", 49, 30 }, { "etoile_dt", 50, 10 }, { "eau_benite", 51, 30 } };   // limites : sub_822A83F8
    constexpr uint32_t Life = 12072, LifeMax = 12024, Devil = 11512, DevilMax = 11516;   // dans CPlayer, d'après CPlDante::vf8
    bool endlessLife = false, endlessDevil = false;

    void SetFloat(uint32_t a, float f)
    {
        uint32_t bits;
        memcpy(&bits, &f, 4);
        kernel::Store32(a, bits);
    }

    std::string Order(const char* line, uint32_t player)
    {
        const uint32_t record = kernel::Load32(Record), orbs = record + 28;   // orbes : recopiés dans la session (+44) par sub_822A17F0
        char name[32] = {}, value[32] = {};
        if (sscanf(line, "%31s %31s", name, value) < 1)
            return "";
        const std::string order = name;
        const int number = atoi(value);
        auto text = [](float f) { return std::to_string(int(f)); };
        if (order == "etat")
        {
            std::string reply = "mission " + std::to_string(kernel::Load32(Session)) + ", salle " + std::to_string(CurrentRoom()) + ", orbes " +
                std::to_string(kernel::Load32(orbs)) + ", vie " + text(LoadFloat(player + Life)) + "/" + text(LoadFloat(player + LifeMax)) + ", dt " +
                text(LoadFloat(player + Devil)) + "/" + text(LoadFloat(player + DevilMax));
            for (const Item& item : Items)
                reply += std::string(", ") + item.name + " " + std::to_string(*kernel::Guest<uint8_t>(record + item.offset));
            return reply + (endlessLife ? ", vie infinie" : "") + (endlessDevil ? ", dt infini" : "");
        }
        if (order == "sauver")
        {
            wait = 0;
            return "sauvegarde au prochain moment calme";
        }
        if (order == "lire" || order == "ecrire")
        {
            int at = -1, count = 1;
            unsigned bits = 0;
            const uint32_t from = !strcmp(value, "partie") ? record : !strcmp(value, "joueur") ? player : !strcmp(value, "session") ? Session : 0;
            const int size = from == record ? int(SizeA) : from == player ? 0xC000 : int(SessionSize);
            const bool write = order == "ecrire";
            const int got = write ? sscanf(line, "%*s %*s %d %x", &at, &bits) : sscanf(line, "%*s %*s %d %d", &at, &count);
            if (!from || got < (write ? 2 : 1) || at < 0 || at % 4 || count < 1 || count > 64 || at + 4 * count > size)
                return "refusé : " + order + " partie|joueur|session distance " + (write ? "valeur" : "[nombre]");
            if (write)
                kernel::Store32(from + at, bits);
            std::string reply;
            for (int i = 0; i < count; i++)
            {
                char word[64];
                snprintf(word, sizeof(word), "%s+%d %08X %g", i ? "\n" : "", at + 4 * i, kernel::Load32(from + at + 4 * i), LoadFloat(from + at + 4 * i));
                reply += word;
            }
            return reply;
        }
        if (!value[0] || (!number && strcmp(value, "0") && strcmp(value, "max")))
            return "ordre inconnu ou sans valeur : " + order;
        if (order == "orbes")
        {
            const int64_t before = kernel::Load32(orbs), after = std::clamp<int64_t>(before + number, 0, 9999999);
            kernel::Store32(orbs, uint32_t(after));
            wait = 0;
            return "orbes " + std::to_string(before) + " -> " + std::to_string(after);
        }
        for (const Item& item : Items)
            if (order == item.name)
            {
                uint8_t& have = *kernel::Guest<uint8_t>(record + item.offset);
                const int before = have;
                have = uint8_t(std::clamp<int64_t>(int64_t(before) + number, 0, item.most));
                wait = 0;
                return order + " " + std::to_string(before) + " -> " + std::to_string(have);
            }
        if (order == "vie_infinie" || order == "dt_infini")
        {
            (order[0] == 'v' ? endlessLife : endlessDevil) = number != 0;
            return order + (number ? " oui" : " non");
        }
        if (order == "vie" || order == "vie_max" || order == "dt" || order == "dt_max")
        {
            const bool life = order[0] == 'v', limit = order.find("_max") != std::string::npos;
            const uint32_t now = player + (life ? Life : Devil), top = player + (life ? LifeMax : DevilMax);
            const float before = LoadFloat(limit ? top : now), highest = limit ? (life ? 20000.0f : 10000.0f) : LoadFloat(top);
            const float after = strcmp(value, "max") ? std::clamp(float(number), life ? 1.0f : 0.0f, highest) : highest;
            SetFloat(limit ? top : now, after);
            if (limit)
                SetFloat(now, std::min(LoadFloat(now), after));
            wait = 0;
            return order + " " + text(before) + " -> " + text(after);
        }
        return "ordre inconnu : " + order;
    }

    void Commands(uint32_t player)
    {
        static const bool on = [] { const char* e = getenv("DMC3_COMMANDS"); return e && atoi(e) != 0; }();
        static uint32_t frames = 0;
        if (!on)
            return;
        if (endlessLife && LoadFloat(player + Life) > 0)
            kernel::Store32(player + Life, kernel::Load32(player + LifeMax));
        if (endlessDevil)
            kernel::Store32(player + Devil, kernel::Load32(player + DevilMax));
        if (++frames % 15)
            return;
        const char* env = getenv("DMC3_SAVE_DIR");
        const fs::path dir = fs::path(env ? env : "saves").parent_path();
        const std::string orders = (dir / "commande.txt").string(), answer = (dir / "reponse.txt").string();
        FILE* f = fopen(orders.c_str(), "r");
        if (!f)
            return;
        std::string reply;
        char line[128];
        while (fgets(line, sizeof(line), f))
            if (const std::string one = Order(line, player); !one.empty())
                reply += one + "\n";
        fclose(f);
        std::error_code ignored;
        fs::remove(orders, ignored);
        fprintf(stderr, "[commande] %s", reply.c_str());
        const std::string draft = answer + ".tmp";
        if (FILE* out = fopen(draft.c_str(), "w"))
        {
            fputs(reply.c_str(), out);
            fclose(out);
            rename(draft.c_str(), answer.c_str());
        }
    }

    // à chaque image de la mission : une sauvegarde automatique à l'arrivée dans une salle, puis toutes les 30 secondes au calme
    void Tick(const PPCContext& ctx, uint32_t player)
    {
        if (PlayerInControl() != player)
            return;
        Commands(player);
        if (!Enabled() || slot < 0)
            return;
        static uint32_t lastWorld = 0, lastRoom = 0, still = 0;
        static float height = 0;
        const uint32_t room = CurrentRoom();
        if (room != lastRoom || kernel::Load32(World) != lastWorld)
        {
            lastRoom = room;
            lastWorld = kernel::Load32(World);
            wait = 60;
            still = 0;
        }
        const float y = LoadFloat(player + 116);
        still = std::fabs(y - height) < 0.5f ? still + 1 : 0;   // les pieds au sol
        height = y;
        if (wait)
            wait--;
        if (wait || still < 20 || Fighting())
            return;
        wait = 30 * 60;
        Snapshot s;
        if (Capture(ctx, s, true))
        {
            s.slot = slot;
            s.base = base;
            if (Write(s, Auto))
                ShowIcon();   // seulement quand le fichier est vraiment écrit
            source = Auto;
            fprintf(stderr, "[reprise] automatique : mission %u, salle %u\n", kernel::Load32(Session), room);
        }
    }
}
