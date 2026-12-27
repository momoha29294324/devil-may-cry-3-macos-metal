// Ce que le remaster doit savoir du combat : les coups d'arme blanche de Dante qui touchent, son rang de style, l'arme du coup.
#pragma once

#include <cstdint>
#include <vector>

namespace hits
{
    enum Kind : uint32_t { None = 0, Dark = 1, Violet = 2, White = 3, Blaze = 4 };   // Rebellion, Nevan, Beowulf (aura et impacts), Agni & Rudra (impacts)

    struct Hit
    {
        float x, y, z;      // point touché, dans le monde
        float power;        // 1 = coup ordinaire
        Kind kind;
        uint64_t frame;     // image du jeu (gpu::Stats().frame)
        uint32_t seed;
    };
    constexpr uint64_t Lasts = 42;   // images

    std::vector<Hit> Recent();       // encore visibles, les plus récents d'abord, 8 au plus
    void SetDante(uint32_t player);  // à chaque image de la mission
    Kind KindOf(uint32_t weapon);    // 0 Rebellion, 1 Cerberus, 2 Agni & Rudra, 3 Nevan, 4 Beowulf
    uint32_t Weapon(uint32_t player);
    uint32_t Rank();                 // 0 aucun, 1 Dope, 2 Crazy, 3 Blast, 4 Alright, 5 Sweet, 6 SShowtime, 7 SSStylish
    Kind InHand();                   // l'aura de l'arme en main
    bool Devil();                    // Devil Trigger en cours
}
