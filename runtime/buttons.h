// Boutons PlayStation à l'écran (voir buttons.cpp). DMC3_BUTTONS=xbox remet ceux d'origine.
#pragma once

#include <cstdint>
#include <vector>

namespace buttons
{
    // Si l'image (RGBA, déjà décodée) contient des boutons Xbox, l'agrandit de scale fois et les remplace ; width et height
    // sont mis à jour. Renvoie l'agrandissement appliqué (1 = image non concernée)
    uint32_t Replace(uint32_t& width, uint32_t& height, std::vector<uint32_t>& rgba, uint32_t scale);
}
