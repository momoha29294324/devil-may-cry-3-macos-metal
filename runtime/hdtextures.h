// Textures HD du remaster (niveau 2). Le dossier de données peut contenir textures-hd/<empreinte>.hd (couleur et transparence) et
// <empreinte>_relief.hd (rouge et vert : normale, bleu : rugosité). Les fichiers du jeu ne changent pas : c'est l'empreinte de
// l'image décodée qui fait le lien. Chargement en arrière-plan ; l'originale sert en attendant.
#pragma once

#import <Metal/Metal.h>
#include <atomic>
#include <cstdint>
#include <vector>

namespace hdtextures
{
    struct Entry
    {
        id<MTLTexture> color, relief;       // relief : absent si le fichier n'existe pas
        std::vector<id<MTLTexture>> frames; // texture animée : <empreinte>_anim00.hd, 01, 02..., en boucle, à la place de la couleur
        int aura = 0;                       // <empreinte>.aura : 1 noire et rouge (ou fichier vide), 2 éclairs violets, 3 lumière blanche (remaster : smoke)
        std::atomic<bool> ready{ false };   // les images ne se lisent qu'une fois prêtes
        id<MTLTexture> Color() const;       // l'image du moment
    };
    void Init(id<MTLDevice> device);
    uint64_t Hash(const uint32_t* rgba, size_t count);
    // nul si cette texture n'a pas de version HD ; lance le chargement à la première demande
    const Entry* Find(uint64_t hash);
}
