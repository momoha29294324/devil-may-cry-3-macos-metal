// Surveillance de la partie (macOS) : voir watcher.cpp.
#pragma once
#include <cstdint>
#include <string>

namespace watcher
{
#ifdef __APPLE__
    int Main(int argc, char** argv);                   // processus de surveillance (DMC3 --surveiller ...)
    std::string Start(const std::string& root);        // crée le dossier de la partie et lance la surveillance
    void Beat(uint64_t frame);                         // appelé à chaque image
    void Pause(bool on);                               // boîte de dialogue : l'image est arrêtée, c'est normal
    void Crashed();                                    // depuis le gestionnaire de signal : attend l'analyse
    void CleanExit();
    const std::string& Directory();
#else
    inline void Beat(uint64_t) {}
    inline void Pause(bool) {}
    inline void CleanExit() {}
#endif
}
