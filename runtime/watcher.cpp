// Surveillance de la partie sur macOS.
// Le jeu lance une copie de lui-même (« DMC3 --surveiller <pid> <dossier> ») qui vit exactement le temps de la partie.
// Les deux partagent un petit fichier projeté en mémoire (numéro d'image, heure, état). La copie :
//   - détecte un gel (aucune image depuis 10 s) et enregistre où en est chaque thread, sans toucher au jeu ;
//   - fait la même chose lors d'un plantage, pendant que le jeu l'attend quelques secondes ;
//   - écrit un résumé lisible à la fin (resume.txt), et prévient par une notification s'il y a eu un problème.
#ifdef __APPLE__
#include "watcher.h"

#include <algorithm>
#include <atomic>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <ctime>
#include <fcntl.h>
#include <filesystem>
#include <fstream>
#include <map>
#include <signal.h>
#include <spawn.h>
#include <sys/mman.h>
#include <sys/wait.h>
#include <unistd.h>
#include <vector>
#include <mach-o/dyld.h>

extern char** environ;
namespace fs = std::filesystem;

namespace
{
    struct Shared
    {
        std::atomic<uint64_t> frame, ns;
        std::atomic<uint32_t> paused, crashed, sampled, clean;
    };
    static_assert(std::atomic<uint64_t>::is_always_lock_free);

    Shared* shared = nullptr;
    std::string directory;

    // horloge arrêtée pendant la mise en veille du Mac
    uint64_t Now() { return clock_gettime_nsec_np(CLOCK_UPTIME_RAW); }

    Shared* Map(const std::string& path, bool create)
    {
        int fd = open(path.c_str(), O_RDWR | (create ? O_CREAT | O_TRUNC : 0), 0600);
        if (fd < 0 || (create && ftruncate(fd, sizeof(Shared)) != 0))
            return nullptr;
        void* p = mmap(nullptr, sizeof(Shared), PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
        close(fd);
        return p == MAP_FAILED ? nullptr : static_cast<Shared*>(p);
    }

    void Run(std::vector<std::string> args)
    {
        std::vector<char*> argv;
        for (auto& a : args)
            argv.push_back(a.data());
        argv.push_back(nullptr);
        posix_spawn_file_actions_t quiet;
        posix_spawn_file_actions_init(&quiet);
        for (int fd : { 1, 2 })
            posix_spawn_file_actions_addopen(&quiet, fd, "/dev/null", O_WRONLY, 0);
        pid_t child;
        int status;
        if (posix_spawn(&child, argv[0], &quiet, nullptr, argv.data(), environ) == 0)
            waitpid(child, &status, 0);
        posix_spawn_file_actions_destroy(&quiet);
    }

    std::string Clock(const char* format)
    {
        char text[64];
        time_t t = time(nullptr);
        strftime(text, sizeof(text), format, localtime(&t));
        return text;
    }

    // relit le journal et résume ce qui compte
    void Summary(const std::string& dir, double seconds, bool crashed, bool vanished, int freezes, const std::string& events)
    {
        std::ifstream log(dir + "/journal.txt");
        std::vector<std::string> crash, marks;
        std::map<std::string, int> problems;
        std::string line, pad;
        double sum = 0, low = 1e9;
        int reports = 0, slow = 0, hitches = 0, worst = 0;
        bool inCrash = false;
        while (std::getline(log, line))
        {
            if (line.find("[crash]") != std::string::npos || inCrash)
            {
                inCrash = true;
                if (crash.size() < 60)
                    crash.push_back(line);
                continue;
            }
            size_t at = line.find(" quadros/s;");
            if (line.rfind("[gpu] quadro ", 0) == 0 && at != std::string::npos)
            {
                double fps = atof(line.c_str() + line.rfind(' ', at - 1) + 1);
                if (++reports > 5)   // les premières mesures sont le chargement
                {
                    sum += fps;
                    low = std::min(low, fps);
                    slow += fps < 57;
                }
            }
            int ms;
            if (sscanf(line.c_str(), "[gpu] %d ms entre quadros", &ms) == 1 && ms < 5000)
                hitches++, worst = std::max(worst, ms);
            if (line.find("controle conectado: ") != std::string::npos)
                pad = line.substr(line.find(": ") + 2);
            if (line.find("[marque]") != std::string::npos)
                marks.push_back(line);
            for (const char* word : { "ERRO", "falhou", "falha ao", "incompleto", "não suportad", "não reconhecid", "sem programa",
                     "sem espaço", "desconhecido", "erreur", "refus", "saturé", "non pris" })
                if (line.find(word) != std::string::npos)
                {
                    problems[line.substr(0, 160)]++;
                    break;
                }
        }
        std::ofstream out(dir + "/resume.txt");
        out << "Partie terminée le " << Clock("%d/%m/%Y à %H:%M") << ", durée " << int(seconds) / 60 << " min " << int(seconds) % 60 << " s\n";
        out << "Résultat : " << (crashed ? "PLANTAGE" : vanished ? "ARRÊT BRUTAL (forcé ou tué, sans erreur interne)" : "fermeture normale") << "\n";
        out << "Gels de plus de 10 s : " << freezes << "\n";
        out << "Manette : " << (pad.empty() ? "aucune" : pad) << "\n";
        if (reports > 5)
        {
            char text[200];
            snprintf(text, sizeof(text), "Fluidité : %.1f images/s en moyenne, %.1f au plus bas, %d relevé(s) sous 57 sur %d\n"
                "À-coups de plus de 50 ms : %d (le pire : %d ms)\n", sum / (reports - 5), low, slow, reports - 5, hitches, worst);
            out << text;
        }
        if (!events.empty())
            out << "\nÉvénements :\n" << events;
        if (!marks.empty())
        {
            out << "\nMoments marqués par le joueur :\n";
            for (auto& m : marks)
                out << "  " << m << "\n";
        }
        if (!problems.empty())
        {
            out << "\nAvertissements du moteur :\n";
            for (auto& [text, count] : problems)
                out << "  x" << count << "  " << text << "\n";
        }
        if (!crash.empty())
        {
            out << "\nDétail du plantage :\n";
            for (auto& c : crash)
                out << "  " << c << "\n";
        }
    }
}

namespace watcher
{
    const std::string& Directory() { return directory; }

    std::string Start(const std::string& root)
    {
        const fs::path reports = fs::path(root) / "rapports";
        std::error_code error;
        fs::create_directories(reports, error);
        // garde les 30 dernières parties (noms datés, donc triés dans l'ordre)
        std::vector<fs::path> old;
        for (auto& e : fs::directory_iterator(reports, error))
            if (e.is_directory() && e.path().filename().string().rfind("20", 0) == 0)
                old.push_back(e.path());
        std::sort(old.begin(), old.end());
        for (size_t i = 0; i + 29 < old.size(); i++)
            fs::remove_all(old[i], error);

        directory = (reports / Clock("%Y-%m-%d_%Hh%Mm%S")).string();
        fs::create_directories(directory, error);
        shared = Map(directory + "/.etat", true);
        if (!shared)
            return directory;
        shared->ns = Now();
        char self[2048];
        uint32_t size = sizeof(self);
        if (_NSGetExecutablePath(self, &size) != 0)
            return directory;
        std::string pid = std::to_string(getpid());
        char* argv[] = { self, const_cast<char*>("--surveiller"), pid.data(), directory.data(), nullptr };
        pid_t child;
        posix_spawnattr_t attributes;
        posix_spawnattr_init(&attributes);
        posix_spawnattr_setflags(&attributes, POSIX_SPAWN_SETSID);
        posix_spawn(&child, self, nullptr, &attributes, argv, environ);
        posix_spawnattr_destroy(&attributes);
        return directory;
    }

    void Beat(uint64_t frame)
    {
        if (shared)
        {
            shared->frame.store(frame, std::memory_order_relaxed);
            shared->ns.store(Now(), std::memory_order_relaxed);
        }
    }

    void Pause(bool on)
    {
        if (shared)
        {
            shared->ns = Now();
            shared->paused = on;
        }
    }

    void Crashed()
    {
        if (!shared)
            return;
        shared->crashed = 1;
        for (int i = 0; i < 80 && !shared->sampled; i++)
            usleep(100000);
    }

    void CleanExit()
    {
        if (shared)
            shared->clean = 1;
    }

    int Main(int argc, char** argv)
    {
        if (argc < 4)
            return 1;
        const pid_t pid = atoi(argv[2]);
        const std::string dir = argv[3];
        shared = Map(dir + "/.etat", false);
        if (!shared || pid <= 1)
            return 1;
        signal(SIGHUP, SIG_IGN);
        const uint64_t start = Now();
        int freezes = 0;
        bool frozen = false;
        std::string events;
        auto sample = [&](const std::string& file) {
            Run({ "/usr/bin/sample", std::to_string(pid), "2", "-file", dir + "/" + file });
        };
        while (kill(pid, 0) == 0)
        {
            usleep(250000);
            if (shared->crashed && !shared->sampled)
            {
                sample("plantage_threads.txt");
                shared->sampled = 1;
            }
            const uint64_t last = shared->ns, now = Now();
            const bool stuck = !shared->paused && !shared->crashed && !shared->clean && shared->frame > 0 && now > last && now - last > 10000000000ull;
            if (stuck && !frozen && freezes < 5)
            {
                freezes++;
                events += "  " + Clock("%H:%M:%S") + " : gel à l'image " + std::to_string(shared->frame) + " (voir gel_" + std::to_string(freezes) + ".txt)\n";
                sample("gel_" + std::to_string(freezes) + ".txt");
            }
            else if (!stuck && frozen)
                events += "  " + Clock("%H:%M:%S") + " : le jeu est reparti\n";
            frozen = stuck;
        }
        const bool crashed = shared->crashed, vanished = !crashed && !shared->clean;
        Summary(dir, double(Now() - start) / 1e9, crashed, vanished, freezes, events);
        unlink((dir + "/.etat").c_str());
        if ((crashed || freezes) && !getenv("DMC3_LOG_STDERR"))
            Run({ "/usr/bin/osascript", "-e", std::string("display notification \"Un rapport a été enregistré dans le dossier rapports.\" with title \"DMC3 : ") +
                (crashed ? "plantage" : "gel") + " détecté\"" });
        return 0;
    }
}
#endif
