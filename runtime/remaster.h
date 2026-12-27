// Remaster : effets de lumière ajoutés par-dessus la scène du jeu (Metal). Rien ici n'est propre à un jeu : il faut une image, sa
// profondeur inversée, son mouvement et la matrice de la caméra (voir scene_dmc3.h pour DMC3).
//   niveau 1 : occultation, lumière rebondie, reflets au sol, brume, étalonnage
//   niveau 2 : textures HD et relief (hdtextures.h)
//   niveau 3 : ray tracing
#pragma once

#import <Metal/Metal.h>
#include <cstdint>
#include <vector>

namespace remaster
{
    // monde -> écran : clip = x * m[0] + y * m[1] + z * m[2] + m[3] (y vers le haut, z = a * w + b)
    struct Camera
    {
        bool valid = false;
        float m[4][4] = {};
    };

    // géométrie de la scène pour le ray tracing (niveau 3) : tous les triangles de l'image, personnages animés compris
    struct RayVertex { float uv[2]; uint32_t color; };           // couleur : éclairage du jeu, posé sur les sommets
    struct RayPart
    {
        uint32_t vertexCount = 0, triangleCount = 0;
        id<MTLBuffer> points, vertices, indices, owners;          // position ; RayVertex ; 3 index par triangle ; n° de texture par triangle
        size_t pointsOffset = 0, verticesOffset = 0, indicesOffset = 0, ownersOffset = 0;
        bool Valid() const { return triangleCount > 0; }
    };
    struct Rays
    {
        RayPart fixed, moving;         // le décor, construit une fois ; ce qui bouge, reconstruit à chaque image
        uint64_t fixedVersion = 0;     // change quand le décor change
        NSArray<id<MTLTexture>>* textures = nil;
        bool Valid() const { return fixed.Valid() || moving.Valid(); }
    };

    // un coup qui touche : point du monde, force (1 = ordinaire), sorte (1 à 3 comme hdtextures::Entry::aura, 4 feu et vent), âge en images, tirage
    struct Impact { float x, y, z, power, kind, age, seed, unused; };

    struct Inputs
    {
        Rays rays;
        id<MTLTexture> color, depth, motion;   // la couleur est modifiée sur place
        id<MTLTexture> material;               // écart du relief à la surface plane et rugosité de chaque pixel, ou rien
        Camera camera, previous;
        float jitterX = 0, jitterY = 0;        // en pixels de la scène, y vers le bas
        uint64_t frame = 0;
        bool light = false;                    // la puce faiblit : un rayon au lieu de deux
        uint32_t debug = 0;                    // vue de contrôle : 1 occultation, 2 lumière rebondie, 3 reflets, 4 normales
        float power = 0;                       // Aura : 0 calme, 1 déchaînée
        float white = 1;                       // Aura : force de la lumière blanche (3)
        std::vector<Impact> impacts;           // Aura : 8 au plus
        bool reset = false;                    // coupure de plan : rien à reprendre de l'image précédente
    };

    // banc hors jeu (mac/tests/banc.sh) : enregistre les entrées d'une image, et mesure chaque passe
    void Dump(id<MTLCommandQueue> queue, const Inputs& in, const char* path);
    bool Load(const char* path, Inputs& in);
    extern bool profile;   // chaque passe dans son propre envoi, avec son temps

    bool Init(id<MTLDevice> device);
    // monde = k[0] X + k[1] Y + k[2] W + k[3], X et Y étant la position à l'écran (-1..1) multipliée par la distance W
    bool ScreenToWorld(const Camera& camera, float k[4][4]);
    bool SupportsRays();
    // sur la scène opaque, avant les transparents et les lueurs du jeu
    void Light(id<MTLCommandBuffer> commands, const Inputs& in);
    // fumée des objets à aura (hdtextures::Entry::aura) et coups qui touchent, sur la scène finie, juste avant Grade ; à appeler à chaque image tant qu'il en reste
    void Aura(id<MTLCommandBuffer> commands, const Inputs& in);
    // sur la scène finie, avant l'agrandissement
    void Grade(id<MTLCommandBuffer> commands, id<MTLTexture> color, uint64_t frame);
}
