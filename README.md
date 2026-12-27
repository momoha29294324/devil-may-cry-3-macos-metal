# Devil May Cry 3 on Mac: native Apple Silicon port with Metal

*Devil May Cry 3: Special Edition* (DMC3) running natively on macOS: no emulator, no Rosetta, no Wine. The Xbox 360 version, from the
*Devil May Cry HD Collection*, is statically recompiled from PowerPC to C++ by [XenonRecomp](https://github.com/hedge-dev/XenonRecomp),
then compiled for ARM64.

**No game files here: you need your own copy.** The code generated from the game is not here either. It is produced on your Mac, from
your copy, when you build.

Built on [**nicolasspaiva/dmc3-android**](https://github.com/nicolasspaiva/dmc3-android) by
[**Nicolas Paiva**](https://github.com/nicolasspaiva). To play on an Android phone, go there. See [Credits](#credits).

## What the Mac version adds

- **Metal renderer**, with OpenGL kept as a fallback.
- **MetalFX** temporal upscaling and **frame generation**: the game runs at 60 fps, the screen shows 120. The HUD is never interpolated.
- **Remaster mode**, switchable while playing: ambient occlusion, bounced light, floor reflections, fog and colour grading; then
  HD textures with relief; then ray-traced reflections and bounced light.
- **PS5 button prompts** in menus and tutorials, and DualSense support including rumble.
- **Real pause** when the window is hidden, and a report folder (log, captures) for each session, useful after a crash.

## What you need

- An Apple Silicon Mac. macOS 14 is the minimum the app declares, and **frame generation needs macOS 26**.
  It has only been tested on a MacBook with an M5, on macOS 27.
- Xcode command line tools and [Homebrew](https://brew.sh): `brew install cmake ninja sdl3 ffmpeg`
- Your own copy of the Xbox 360 *Devil May Cry HD Collection*.

## Build

1. Put the files from your disc here:

   ```
   ~/Library/Application Support/DMC3/
   ├── DMC3.xex
   └── Media/
       ├── DMC3-0.zip
       ├── DMC3-1.zip
       ├── DMC3-2.zip
       └── wmv/          (cutscene videos)
   ```

   `python3 scripts/xdvdfs.py <disc.iso> list` shows what is inside your own disc image, and `extract` or `extractdir` takes files out.

2. From this folder:

   ```sh
   mac/setup.sh
   ```

   It downloads XenonRecomp, recompiles the game from your `DMC3.xex` and creates `build/DMC3.app`. After that, `mac/build.sh` is enough.

3. Copy `build/DMC3.app` to your Applications folder.

Only one version of `DMC3.xex` is supported. The app checks it and tells you if yours is different.

**Do not share the app you build**: it contains code generated from the game.

## Settings

Create `~/Library/Application Support/DMC3/reglages.txt`, one `NAME=value` per line. It is read at launch. Good settings for a MacBook M5:

```
DMC3_SCALE=1.5
DMC3_FRAMEGEN=1
```

| Setting | Effect | Default |
|---|---|---|
| `DMC3_SCALE` | Scene resolution before upscaling: 1 = 720p, 1.5 = 1080p, 2 = 1440p, 3 = 4K | 2 |
| `DMC3_METALFX` | Upscaling, 1 or 0 | 1 |
| `DMC3_FRAMEGEN` | Frame generation, 1 or 0 | 0 |
| `DMC3_OUTPUT_SCALE` | Force the output resolution (3 = 4K) | window size |
| `DMC3_REMASTER` | 0 = original look, 1 = lighting, 2 = HD textures and relief, 3 = ray tracing | 3 |
| `DMC3_BUTTONS` | `ps5` or `xbox` prompts | `ps5` |
| `DMC3_STATUE_RANK` | highest style rank the flaming statues may ask for: `1` = D, `3` = B, `7` = SSS | original game |
| `DMC3_RESUME` | 1 = autosave, and load back to the same place in the mission | 0 |
| `DMC3_COMMANDS` | 1 = accept orders while the game runs, through `mac/commande.sh`: `etat` (status), `sauver` (autosave now), `orbes 500` (red orbs), `etoile_l 1` / `etoile_s 1` / `etoile_dt 1` / `eau_benite 1` (items), `vie max`, `dt max`, `vie_max 12000`, `dt_max 5000`, `vie_infinie 1`, `dt_infini 1`; several at once with commas | 0 |
| `DMC3_RENDERER` | `opengl` for the fallback renderer | Metal |

| Shortcut | Effect |
|---|---|
| Cmd+5 | Next remaster level |
| Cmd+6 | Remaster on / off |
| Cmd+7 | Upscaling on / off |
| Cmd+8 | Frame generation on / off |
| Cmd+F | Full screen / window |
| F9, or a click on the DualSense touchpad | Capture this moment in the session report |

A controller is recommended. On the keyboard: WASD to move, IJKL for the camera, Z X C V for A B X Y, Q and E for the shoulder buttons,
1 and 3 for the triggers, Space for Start, Tab for Back.

Saves are ordinary files in `~/Library/Application Support/DMC3/saves/`.

The original game only remembers the mission. With `DMC3_RESUME=1`, "Save Data" in the pause menu also keeps your place, and the game saves
by itself in each new room, then about every 30 seconds outside fights. The game's own spinning sword icon shows when it does. To resume:
Load Game, your file, then the mission. Save once by hand first, and note that quitting during a boss fight has not been tested. These files are
in `~/Library/Application Support/DMC3/reprise/`.

## HD textures

No textures are provided, because they are made from the game's own images. Without them, level 2 keeps the original textures and the
rest of the remaster still works. The scripts used to make them from your copy are in `mac/textures/`. They call a paid Google Cloud
image model, so read `generer.py` before running anything.

Two optional extras, next to `<hash>.hd`: `<hash>_anim00.hd`, `_anim01.hd`... make an animated texture (20 images per second), and
`<hash>.aura` puts an aura around whatever uses that texture: 1 = black and red smoke, 2 = violet lightning, 3 = light. The aura grows with
the style rank.

## Switching styles

During a mission the D-pad changes style at once, without a statue: up Trickster, right Swordmaster, left Gunslinger, down Royalguard.
Tap up twice quickly for Quicksilver and down twice for Doppelganger, once the game has given them to you. The style button then turns the power
on and off by itself; the original game asks for lock-on + style. It still needs three Devil Trigger runes.

## Hit effects

From remaster level 2, hits that land with Rebellion, Agni & Rudra, Nevan and Beowulf get their own effect (dark burst, swirl of fire and
wind, lightning, shockwave of light).
They are not in the original game; level 1 or Cmd+6 turns them off.

## Known issues

- Mission 1 has been played from start to finish by an automated test. **The later missions have not been checked systematically.**
- Some cutscenes drop to 15-20 fps with the remaster on (Cmd+6 turns it off).
- Some sword trails are too opaque.
- Small stutters the very first time an effect appears, while its shader compiles.
- The date shown on the load screen is wrong.
- The app's own messages are in French, and some logs are in Portuguese. So are the code comments.

## Where to look in the code

| Path | Content |
|---|---|
| `runtime/renderer_metal.mm` | Metal renderer, MetalFX, presentation |
| `runtime/remaster.mm`, `remaster_shaders.h` | Remaster effects. They only need an image, its depth, its motion and the camera |
| `runtime/hits.cpp` | Which hits land, where, with which weapon, and the style rank |
| `runtime/scene_dmc3.h` | How the game's camera is found: the part to redo for another game |
| `runtime/xenos_shader.cpp` | Xbox 360 shaders translated to GLSL and Metal |
| `runtime/kernel_*.cpp` | Replacement for the Xbox 360 system (memory, threads, files, audio, saves) |
| `runtime/buttons.cpp` | PS5 prompts, drawn when textures load; no game file is modified |
| `runtime/watcher.cpp` | Session reports: crashes, freezes, stutters |
| `mac/patches/` | PowerPC instructions added to XenonRecomp |
| `x360/*.toml` | Recompiler configuration: function and jump table addresses |

Nicolas's research notes on the game are in
[RELATORIO_REA_DMC3.md](https://github.com/nicolasspaiva/dmc3-android/blob/main/RELATORIO_REA_DMC3.md) (Portuguese).

## Credits

- [**Nicolas Paiva**](https://github.com/nicolasspaiva) did the hard part: recompiling the game and writing the runtime that replaces the
  Xbox 360 system. Without his work this port would not exist. Published
  [with his permission](https://github.com/nicolasspaiva/dmc3-android/issues/6). Thank you, Nicolas!
  The first commit of this repository is his code, unmodified (only the files the Mac version uses), so the history shows what was added.
- [XenonRecomp](https://github.com/hedge-dev/XenonRecomp) for the recompilation, [SDL3](https://github.com/libsdl-org/SDL) for the
  window, input and audio, [FFmpeg](https://ffmpeg.org) for the videos.

## License

[Apache License 2.0](LICENSE), like the original project: you can use, modify and share this code, as long as you keep the author
notices. [NOTICE](NOTICE) says who wrote what, and what the license does not cover: the game, its files, the code generated from its
executable, Capcom's artwork and trademarks, and third-party components.

## Legal notice

Non-commercial fan project, not affiliated with Capcom, Microsoft, Sony or Apple. *Devil May Cry* is a trademark of Capcom. No game files
are distributed here.

---

**En français** : Devil May Cry 3 en natif sur les Mac Apple Silicon, sans émulateur, avec un rendu Metal. Aucun fichier du jeu n'est
fourni : il faut sa propre copie. Ce portage part du travail de Nicolas Paiva.
