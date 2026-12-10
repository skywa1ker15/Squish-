# SQUISH

A portrait arcade game for Android about an elastic jelly blob. Drag the blob to steer it, squeeze it through
gaps, split it in two and merge it back, collect energy droplets, chain combos and survive procedurally generated obstacle
courses, or play through 60 handcrafted adventure levels with bosses. It is built with Godot 4.3 and GDScript.

## Install (Android)

1. Download `release/Squish-1.2.0.apk` to the phone.
2. Allow installing from unknown sources for your browser or file manager, then open the APK.
3. **Upgrading:** from 1.1.0, install over it (same signing key, saves are migrated). From 1.0.0, uninstall first: it used a different key.

Requirements: Android 5.0+ (API 21), arm64-v8a or armeabi-v7a, OpenGL ES 3.0.

## Controls

| Action | Input |
|---|---|
| Move | Drag anywhere; the blob follows your finger with jelly lag |
| Squeeze (thin and fast, fits through narrow gaps) | Pinch in, or hold the SQUEEZE button |
| Squish dash | Hold squeeze to charge, then release to launch; it smashes jelly walls |
| Split / merge | Double-tap or the SPLIT button (uses energy); then drive each half with its own finger; touch the halves together to merge |
| Pause | Pause button, or the Android back button |

## Features

- **Soft-body blob:** a pressure-based perimeter simulation with squash and stretch, anticipation, landing squish, reactions (near-miss eye pop, nervous sweat near hazards, celebrations) and idle life (it looks around, bounces and yawns).
- **Gameplay systems:**
  - near misses ("CLOSE!") and perfect squeezes through gate centres;
  - combos with a multiplier;
  - squish dash;
  - Fever mode: a golden blob that smashes hazards and earns triple droplets;
  - zones that change theme every 9000 px, each with its own time of day and weather;
  - run events: Droplet Rain, Rush, Gauntlet with a reward chest, and the Goo Monster chaser;
  - power-ups: Magnet, Shield, Double, Giant (smashes hazards), Ghost (passes through) and Slow-time, each upgradable;
  - in-run micro goals that charge Fever.
- **World:**
  - 19 obstacle kinds plus safe bubbles and the chaser, including breakable jelly walls, chompers, ring gates, fans, goo puddles, telegraphed rain and lasers;
  - 55 hand-designed patterns assembled with fairness checks, rhythm and choice sections, and breathers after hard patterns;
  - obstacles wobble when bumped and shatter when smashed.
- **Modes:**
  - Endless;
  - Daily Challenge (seeded, with a modifier);
  - Adventure: 6 worlds (Candy Hills, Ocean Deep, Jungle Ruins, Neon City, Lava Core, Galaxy Rift) of 10 levels, each with 3 star objectives, checkpoints and a world map, and a 3-phase boss at the end of every world.
- **Progression:**
  - player level and XP with a reward at every level;
  - a high-score goal ladder;
  - missions, weekly challenges, achievements and profile titles;
  - Goo Pass: a free 40-tier season track (28-day seasons) with exclusive cosmetics;
  - chests (a free one every 4 hours, plus star and pass chests);
  - a shop for power-up upgrades and daily cosmetic deals;
  - a comeback gift and a weekly streak shield;
  - Goo Capsule: spend earned coins on a random locked cosmetic; duplicates refund coins.
  - Everything is earned by playing. There are no real-money purchases.
- **Cosmetics:** 43 skins, 20 hats, 10 themes (each with landmarks, 4 times of day and weather), 10 trails, and eye and effect styles.
- **Audio:**
  - layered, procedurally generated SFX with variants and pitch variation;
  - adaptive two-layer music per theme plus menu, map and boss tracks, with intensity, fever and ducking;
  - levels balanced for phone speakers;
  - combo notes in the track's scale;
  - haptics.
- **Performance:** frame-rate-independent simulation in `_process` (30–120 Hz), batched rendering (about 30–75 draw calls in play), a half-resolution background, no screen-texture reads, and auto quality scaling. Graphics can be set to Auto, Low, Medium or High in Settings.
- **Saves:** local only (`user://`); no network, accounts or ads.

## Project layout

```
scenes/main.tscn          entry scene (router)
scripts/autoload/         GameData, Save, Progress, Audio, Router, Notify
scripts/core/             geometry SDFs, collision world, tuning constants
scripts/blob/             soft-body blob, face, trail, batched renderer
scripts/world/            level generator, patterns, obstacles, droplets
scripts/game/             game loop, input, HUD, results, tutorial
scripts/adventure/        adventure levels data, director, adventure HUD
scripts/fx/               background, overlay, particles, atlas
scripts/ui/               menus, screens, widgets
assets/                   audio, shaders, icons, fonts
tests/                    headless tests, screenshot and profiling scripts
tools/                    icon renderer, audio generator (gen_audio.py)
docs/                     ARCHITECTURE.md, OVERHAUL.md, V12.md
```

## Run the tests

Godot 4.3-stable is required. Tests that depend on timing must run at a fixed frame rate:

```
godot --headless --path . -s res://tests/parse_all.gd
godot --headless --path . --fixed-fps 60 -s res://tests/test_blob.gd
godot --headless --path . --fixed-fps 60 -s res://tests/test_game_sim.gd
godot --headless --path . --fixed-fps 60 -s res://tests/test_game_pacing.gd   # also try 30 and 120
godot --headless --path . --fixed-fps 60 -s res://tests/test_fx.gd
godot --headless --path . --fixed-fps 60 -s res://tests/test_powerups.gd
godot --headless --path . --fixed-fps 60 -s res://tests/test_adventure.gd
godot --headless --path . -s res://tests/test_game_rules.gd   # likewise test_meta, test_ui, test_audio
bash tests/run_generator_parallel.sh 20 2
```

Rendered profile (needs a display; xvfb works):

```
xvfb-run -a -s "-screen 0 720x1280x24" godot --path . --rendering-driver opengl3 \
  --resolution 720x1280 --fixed-fps 60 -s res://tests/perf_profile.gd -- candy
```

## Build the APK

1. Install the Godot 4.3-stable export templates and an Android SDK. A minimal setup with build-tools `apksigner` and `zipalign` plus `platform-tools/adb` is enough, because the preset uses the non-Gradle export.
2. Set your release keystore through environment variables (never commit it):
   ```
   export GODOT_ANDROID_KEYSTORE_RELEASE_PATH=/path/to/release.keystore
   export GODOT_ANDROID_KEYSTORE_RELEASE_USER=<alias>
   export GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD=<password>
   ```
3. Export:
   ```
   godot --headless --path . --export-release "Android" release/Squish-1.2.0.apk
   apksigner verify --print-certs release/Squish-1.2.0.apk
   ```

## Known limitations

- Testing has only been done on desktop Linux with software rendering (llvmpipe) and in headless runs. The APK is signed and verified but has not been run on a physical device here, so real-device frame rate and haptics are not yet confirmed.
- All audio is synthesised procedurally (`tools/gen_audio.py`). It is original, but it is not studio-produced.
- Saves are local only, with no cloud sync.
