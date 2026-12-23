// Ce que le remaster doit savoir de DMC3 : où le jeu range sa caméra.
// Les vertex shaders de la scène calculent la position dans le monde (os en c64+), puis l'écran du jeu PS2 (c4-c7), puis l'écran
// de la 360 (c32 échelle, c33 décalage) ; y est inversé.
#pragma once

#include "remaster.h"
#include "renderer.h"

#include <cmath>

namespace dmc3
{
    // ce dessin passe-t-il par la caméra du jeu (décor, objets, personnages) ? Non : interface, effets plein écran
    inline bool InScene(const xenos::Shader& vs)
    {
        auto uses = [&](int c) { return (vs.constantMask[c / 32] >> (c % 32) & 1) != 0; };
        return uses(4) && uses(5) && uses(6) && uses(7) && uses(32) && uses(33);
    }

    // constantes qui changent avec la caméra ou l'éclairage des personnages sans que l'objet bouge : c4-c7 et c32-c33 (caméra),
    // c8-c15 et c21 (lumières, brume)
    inline bool FollowsCamera(uint32_t c) { return (c >= 4 && c <= 15) || c == 21 || c == 32 || c == 33; }

    inline bool ReadCamera(const renderer::DrawCall& call, float wide, remaster::Camera& out)
    {
        if (!InScene(*call.vs))
            return false;
        const float* c = call.vsConstants;
        auto at = [&](int i, int k) { return c[i * 4 + k]; };
        // la colonne w de la caméra est la direction du regard : longueur 1
        const float length = at(4, 3) * at(4, 3) + at(5, 3) * at(5, 3) + at(6, 3) * at(6, 3);
        if (std::abs(length - 1) > 0.01f || at(32, 2) != 1 || at(33, 2) != 0 || at(32, 0) == 0 || at(32, 1) == 0)
            return false;
        for (int i = 0; i < 4; i++)
        {
            const float x = at(4 + i, 0), y = at(4 + i, 1), z = at(4 + i, 2), w = at(4 + i, 3);
            out.m[i][0] = (x * at(32, 0) + w * at(33, 0)) * wide;
            out.m[i][1] = -(y * at(32, 1) + w * at(33, 1));
            out.m[i][2] = z;
            out.m[i][3] = w;
        }
        out.valid = true;
        return true;
    }
}
