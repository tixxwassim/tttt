# LAST STOP (Godot 4.3 project)

A story-driven 3D mystery for Android (also runs on desktop). You play **Layla**, a mother whose
6-year-old son **Adam** vanished four days ago in the quiet, lit, ordinary town of **Eldermist**.

> **Status:** written without access to the Godot editor, so it has NOT been run yet. Expect to fix a few
> small errors on first launch (they show in the editor's Output panel). Send them back and they are quick to fix.

## Story (17 objectives, 8 cinematics)
1. Opening cinematic over the foggy town. Search the **park** (Adam's toy car), the **school** (his drawing), talk to the **baker** and to **old Mrs. Hanna**.
2. Willow Lane: a sign says **DO NOT APPROACH**. Cinematic. You go anyway and find a **tiny shop**.
3. You ask the shopkeeper about a missing child. He gets nervous: *"No... but come, stay at our hotel. When we find the child, we'll tell you."* (close-up cinematic)
4. **The Last Welcome Hotel**: strange guests (red eyes, one leg, four legs, a mixed creature). Room 7.
5. You turn the light off: a **zombie-like thing at the window**. Light on: gone. Off: back. On: gone...
6. A lullaby behind the wall: the **secret nursery** (Leo, Sara, Omar, Adam), the guests start to **move when you look away**, you get the staff key from the reception desk.
7. The dark **generator room** (creatures that flee from your flashlight), the **cell key**, **Adam**.
8. The shopkeeper confesses. Start the **generator** (floodlights), escape the hotel with Adam, drive east out of town into **dawn**.

## Languages and voices
- **English / Français / العربية.** Change it on the title screen or in the pause menu. UI, objectives, notes and subtitles all follow the language.
- Every character (Layla, Adam, baker, old woman, shopkeeper, guests) **speaks with a voice and subtitles** in the chosen language, with a different pitch/speed per character.
- Voices use the **phone's built-in text-to-speech** (Godot `DisplayServer.tts_*`), so the quality depends on the phone. Arabic and French need that language's voice installed in the phone's *Settings -> Text-to-speech*. If no voice exists, you still get subtitles (and a notice). Tap USE to skip a line. Pause menu -> VOICES turns voices on/off.
- To use real recorded actors instead, replace the `Dialogue._speak()` call in `scripts/story/dialogue.gd` with an `AudioStreamPlayer` playing your own files.

## Open and run
1. Godot **4.3** (standard). Project Manager -> Import -> `project.godot`. First import takes a while (4K textures). F5.
2. Controls: touch (left = move, right = look, buttons), keyboard (WASD, Shift, Space, E, F, I, Esc) or gamepad (left stick move, right stick look, RT/LT gas/brake, A jump, X use, Y flashlight, LB run, Start pause, Back journal).

## Look and performance
- **OpenGL (GL Compatibility renderer)** for maximum phone compatibility. Thick **cold fog** with drifting ground mist, short render distance (~150 m), moonlit evening, lit windows and street lamps, wet-road shader, post-process FX (grading, vignette, grain, bloom, lens drops). Pause menu -> SHADER FX / GRAPHICS / RAIN.
- Textures: 4096x4096 albedo + normal maps; **clean, lightly worn** (peaceful town). `assets/textures/4k` and `2k` both ship; the GitHub workflow keeps one (default **2k**, choose 4k when you press *Run workflow*).
- Adaptive 3D resolution keeps ~60 FPS; frustum + distance culling; chunked terrain/props/trees. (Occlusion culling and FSR need the Vulkan renderer and are skipped on OpenGL.)
- Regenerate textures/sounds: `python3 tools/generate_assets.py all --wear 0.2` (needs numpy + Pillow; `--wear 1.0` = decayed look).

## Folder structure
```
project.godot  export_presets.cfg  icon.svg
scenes/   title, game, player, vehicle
scripts/  game.gd
  core/   game_state (autoload: missions, flags, save, settings, inputs)  loc (all texts EN/FR/AR)  mats  audio_bank
  story/  dialogue (autoload: voices, subtitles, fades, cinematic camera)  story_director  npc  story_prop
  world/  world_builder  mesh_builder  atmosphere (fog, mist, dawn)  post_fx
  player/ player  vehicle      interact/ pickup, door      ui/ hud, title, touch_controls
assets/   textures (4k, 2k, normal)  audio  fonts
tools/    generate_assets.py
.github/workflows/build-apk.yml
```

## Export an APK
Use the GitHub workflow (Actions -> *Build Android APK* -> Run workflow), or in Godot: install export templates, JDK 17 and the Android SDK
(Platform-Tools, Build-Tools 34.0.0, platform 34), set them in Editor Settings -> Export -> Android, then Project -> Export -> Android.

## Troubleshooting
- Car feels too fast/slow: `ENGINE_POWER` / `MAX_SPEED` in `scripts/player/vehicle.gd`.
- Invisible faces: `FORCE_DOUBLE_SIDED := true` in `scripts/core/mats.gd`. Too heavy: `USE_NORMAL_MAPS := false`, SHADER FX off, GRAPHICS low.
- Old saves from the previous (abandoned-town) version are not compatible: start a New Game.
