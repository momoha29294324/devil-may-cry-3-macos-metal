// Partie commune aux moteurs de rendu : choix du moteur, cadence du jeu, événements de la fenêtre.
//   metal  (renderer_metal.mm) : par défaut sur macOS
//   opengl (renderer_gl.cpp)   : secours, DMC3_RENDERER=opengl dans reglages.txt ; seul moteur hors macOS
#include "renderer.h"
#include "gpu.h"
#include "input.h"
#include "kernel.h"
#include "touch_controls.h"
#include "video_player.h"
#include "watcher.h"

#include <SDL3/SDL.h>

#include <algorithm>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <ctime>

namespace renderer
{
    SDL_Window* window = nullptr;
    bool skipFrame = false;
    bool dumpTexturesRequested = false;

    namespace
    {
#ifdef __APPLE__
        bool UseMetal()
        {
            static const bool metal = [] {
                const char* e = getenv("DMC3_RENDERER");
                return !e || strncasecmp(e, "opengl", 6) != 0;
            }();
            return metal;
        }
#define DISPATCH(call) (UseMetal() ? metal::call : gl::call)
#else
#define DISPATCH(call) gl::call
#endif
    }

    void EnsureWindow() { DISPATCH(EnsureWindow()); }
    void Draw(const DrawCall& call) { DISPATCH(Draw(call)); }
    void Clear(const Target& target, uint32_t flags, const float color[4], float z, uint32_t stencil)
    {
        DISPATCH(Clear(target, flags, color, z, stencil));
    }
    void Resolve(const Target& target, uint32_t destAddress, uint32_t destWidth, uint32_t destHeight, bool depth)
    {
        DISPATCH(Resolve(target, destAddress, destWidth, destHeight, depth));
    }
    void PresentImage(uint64_t frame, uint32_t frontBuffer) { DISPATCH(PresentImage(frame, frontBuffer)); }
    void BeforePresent() { DISPATCH(BeforePresent()); }
    void RequestScreenshot(const char* name) { DISPATCH(RequestScreenshot(name)); }
    bool DetailedFrame() { return DISPATCH(DetailedFrame()); }
    void Forget(VertexStream& stream) { DISPATCH(Forget(stream)); }
    void Forget(IndexStream& stream) { DISPATCH(Forget(stream)); }

    bool FastForward()
    {
        static const char* until = getenv("DMC3_FAST_UNTIL");
        return until && *until && !input::MarkedFrame(until);
    }

    std::string ListedShot(uint64_t frame)
    {
        static const std::string list = getenv("DMC3_SCREENSHOT") ? getenv("DMC3_SCREENSHOT") : "";
        for (size_t p = 0; p < list.size();)
        {
            const size_t end = std::min(list.find(',', p), list.size());
            const std::string item = list.substr(p, end - p);
            p = end + 1;
            const size_t plus = item.find('+');
            uint64_t base = 0;
            if (plus != std::string::npos && !(base = input::MarkedFrame(item.substr(0, plus).c_str())))
                continue;
            if (base + strtoull(item.c_str() + (plus == std::string::npos ? 0 : plus + 1), nullptr, 10) == frame)
                return "shot_" + item;
        }
        return "";
    }

    // ---- pular quadros ----
    // O jogo anda por quadro (as cutscenes em tempo real também), mas o áudio anda pelo relógio. Num aparelho que não
    // sustenta 60 quadros/s, cada quadro atrasado deixa a imagem para trás do som. Quando o jogo atrasa mais de um
    // quadro, o próximo é processado sem desenhar (Draw, Clear, Resolve e a apresentação não fazem nada): o jogo
    // recupera o tempo e a sincronia com o áudio se mantém. No máximo um quadro pulado a cada dois.
    bool SkippingFrame()
    {
        return skipFrame;
    }

    namespace
    {
        void HandleEvents(uint64_t frame);

        // Fenêtre cachée (Cmd+Tab depuis le plein écran, réduite, autre bureau) : le jeu s'arrête vraiment, son et vidéo
        // compris, au lieu d'occuper le GPU et de laisser Dante se faire taper. Les tests automatiques tournent derrière
        // d'autres fenêtres : pas de pause pour eux, sauf DMC3_PAUSE_HIDDEN=1 (et =0 la coupe pour tout le monde).
        void PauseWhileHidden(uint64_t frame)
        {
#ifdef __APPLE__
            static const bool enabled = [] {
                const char* e = getenv("DMC3_PAUSE_HIDDEN");
                return e && *e ? atoi(e) != 0 : !getenv("DMC3_INPUT_SCRIPT");
            }();
            static uint64_t hiddenSince = 0;
            auto hidden = [] { return (SDL_GetWindowFlags(window) & (SDL_WINDOW_OCCLUDED | SDL_WINDOW_HIDDEN | SDL_WINDOW_MINIMIZED)) != 0; };
            if (!enabled || FastForward() || !hidden())
            {
                hiddenSince = 0;
                return;
            }
            const uint64_t start = SDL_GetTicksNS();
            if (!hiddenSince)
                hiddenSince = start;
            if (start - hiddenSince < 500000000ull)   // le passage en plein écran cache la fenêtre un court instant
                return;
            fprintf(stderr, "[pause] fenêtre cachée, image %llu\n", (unsigned long long)frame);
            watcher::Pause(true);
            input::Rumble(0, 0);
            kernel::PauseAudio(true);
            videoplayer::Pause(true);
            while (hidden())
            {
                SDL_WaitEventTimeout(nullptr, 100);
                HandleEvents(frame);
                if (getenv("DMC3_TEST_HIDE") && SDL_GetTicksNS() - start > 2000000000ull)
                    SDL_ShowWindow(window);
            }
            videoplayer::Pause(false);
            kernel::PauseAudio(false);
            watcher::Pause(false);
            hiddenSince = 0;
            gpu::RestartClock();
            fprintf(stderr, "[pause] reprise après %.1f s\n", double(SDL_GetTicksNS() - start) / 1e9);
#endif
        }
    }

    void Present(uint64_t frame, uint32_t frontBuffer)
    {
        watcher::Beat(frame);
        BeforePresent();
        bool skipped = skipFrame;
        // DMC3_SLOW_TEST=<ms>: atraso artificial em cada quadro desenhado, para simular um aparelho com GPU ou driver
        // mais lento (os quadros pulados não têm esse custo, como num aparelho de verdade)
        static const int slowTest = getenv("DMC3_SLOW_TEST") ? atoi(getenv("DMC3_SLOW_TEST")) : 0;
        if (skipped)
        {
            gpu::profile.skipped++;
        }
        else
        {
            PresentImage(frame, frontBuffer);
            if (slowTest > 0)
                SDL_Delay(Uint32(slowTest));
        }
        // o jogo conta o tempo em quadros de 60 Hz: o relógio ideal avança 1/60 s por quadro. Adiantado, espera;
        // atrasado, guarda o atraso (até 100 ms; mais que isso é carregamento ou pausa, e o relógio recomeça)
        static uint64_t ideal = 0;
        const uint64_t FrameNs = 1000000000ull / (FastForward() ? 300 : 60);
        uint64_t now = SDL_GetTicksNS();
        ideal = ideal && now < ideal + FrameNs + 100000000ull ? ideal + FrameNs : now;
        if (now < ideal)
            SDL_DelayPrecise(ideal - now);
        bool behind = now > ideal + FrameNs;
        skipFrame = FastForward() ? frame % 8 != 0 : touch::FrameSkip() && behind && !skipped;
        if (skipFrame && !ListedShot(frame + 1).empty())
            skipFrame = false;   // une image à capturer est toujours dessinée
        HandleEvents(frame);
        PauseWhileHidden(frame);
        input::Update(frame);
    }

    namespace
    {
    void HandleEvents(uint64_t frame)
    {
        SDL_Event e;
#ifdef __APPLE__
        // DMC3_TEST_KEYS=1 : simule Cmd+F8, F8 seul (sans effet), Cmd+8, Cmd+F7, à partir du combat
        static const bool testKeys = getenv("DMC3_TEST_KEYS") != nullptr;
        if (testKeys && input::MarkedFrame("missao"))
        {
            static uint32_t frames = 0;
            static const struct { SDL_Scancode code; SDL_Keymod mod; } keys[] = { { SDL_SCANCODE_F8, SDL_KMOD_LGUI }, { SDL_SCANCODE_F8, SDL_KMOD_NONE },
                { SDL_SCANCODE_8, SDL_KMOD_LGUI }, { SDL_SCANCODE_F7, SDL_KMOD_LGUI }, { SDL_SCANCODE_F8, SDL_KMOD_LGUI },
                { SDL_SCANCODE_7, SDL_KMOD_LGUI }, { SDL_SCANCODE_F8, SDL_KMOD_LGUI }, { SDL_SCANCODE_F7, SDL_KMOD_LGUI }, { SDL_SCANCODE_F7, SDL_KMOD_LGUI } };
            if (++frames % 90 == 0 && frames / 90 <= SDL_arraysize(keys))
            {
                SDL_zero(e);
                e.type = SDL_EVENT_KEY_DOWN;
                e.key.scancode = keys[frames / 90 - 1].code;
                e.key.mod = keys[frames / 90 - 1].mod;
                e.key.down = true;
                fprintf(stderr, "[test] touche %u\n", frames / 90);
                SDL_PushEvent(&e);
            }
        }
#endif
        while (SDL_PollEvent(&e))
        {
            if (e.type == SDL_EVENT_QUIT)
            {
                fprintf(stderr, "[gl] janela fechada\n");
                fflush(nullptr);
#ifdef __APPLE__
                input::Rumble(0, 0);
                watcher::CleanExit();
                std::_Exit(0);   // les autres threads du jeu tournent encore : pas de destructeurs globaux
#else
                std::exit(0);
#endif
            }
#ifdef __APPLE__
            if (e.type == SDL_EVENT_KEY_DOWN && !e.key.repeat && (e.key.scancode == SDL_SCANCODE_F11 ||
                (e.key.scancode == SDL_SCANCODE_F && (e.key.mod & SDL_KMOD_GUI))))
            {
                const bool full = SDL_GetWindowFlags(window) & SDL_WINDOW_FULLSCREEN;
                SDL_SetWindowFullscreen(window, !full);
                full ? SDL_ShowCursor() : SDL_HideCursor();
            }
            // Cmd+6 : remaster avant / après ; Cmd+5 : niveau suivant du remaster.
            // Cmd+F8 (ou Cmd+8) : génération d'images ; Cmd+F7 (ou Cmd+7) : agrandissement. Sans fn, macOS transforme F7 et F8
            // en touches de musique : renderer_metal.mm les intercepte aussi, et les chiffres marchent dans tous les cas
            if (UseMetal() && e.type == SDL_EVENT_KEY_DOWN && !e.key.repeat && (e.key.mod & SDL_KMOD_GUI))
            {
                if (e.key.scancode == SDL_SCANCODE_F8 || e.key.scancode == SDL_SCANCODE_8)
                    metal::Toggle(1);
                else if (e.key.scancode == SDL_SCANCODE_F7 || e.key.scancode == SDL_SCANCODE_7)
                    metal::Toggle(0);
                else if (e.key.scancode == SDL_SCANCODE_F6 || e.key.scancode == SDL_SCANCODE_6)
                    metal::Toggle(2);
                else if (e.key.scancode == SDL_SCANCODE_F5 || e.key.scancode == SDL_SCANCODE_5)
                    metal::Toggle(3);
            }
#endif
            if (e.type == SDL_EVENT_KEY_DOWN && !e.key.repeat && (e.key.scancode == SDL_SCANCODE_F12 || e.key.scancode == SDL_SCANCODE_P || e.key.scancode == SDL_SCANCODE_PRINTSCREEN))
            {
                char name[64];
                snprintf(name, sizeof(name), "f12_%llu", (unsigned long long)frame + 1);
                fprintf(stderr, "[gl] F12: capturando o quadro %llu\n", (unsigned long long)frame + 1);
                RequestScreenshot(name);
                dumpTexturesRequested = true;
            }
#ifdef __APPLE__
            // clic du pavé tactile (PS5) ou F9 : marque ce moment dans le rapport, avec une capture
            if ((e.type == SDL_EVENT_GAMEPAD_BUTTON_DOWN && e.gbutton.button == SDL_GAMEPAD_BUTTON_TOUCHPAD) ||
                (e.type == SDL_EVENT_KEY_DOWN && !e.key.repeat && e.key.scancode == SDL_SCANCODE_F9))
            {
                static int marks = 0;
                char name[64];
                snprintf(name, sizeof(name), "marque_%d", ++marks);
                time_t t = time(nullptr);
                char clock[16];
                strftime(clock, sizeof(clock), "%H:%M:%S", localtime(&t));
                fprintf(stderr, "[marque] n° %d à %s, image %llu (%s.png)\n", marks, clock, (unsigned long long)frame, name);
                RequestScreenshot(name);
            }
#endif
            input::HandleEvent(e);
        }
    }
    }
}
