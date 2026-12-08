# SQUISH

A portrait endless arcade game for Android about an elastic jelly blob. Drag the blob to steer it, squeeze it through
gaps, split it in two and merge it back, collect energy droplets, chain combos and survive procedurally generated obstacle
courses. It is built with Godot 4.3 and GDScript.

## Install (Android)

1. Download `release/Squish-1.1.0.apk` to the phone.
2. Allow installing from unknown sources for your browser or file manager, then open the APK.
3. **Upgrading from 1.0.0:** uninstall 1.0.0 first. 1.1.0 is signed with a new key, so Android refuses to update over the old install.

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
  - zones that change theme every 9000 px;
  - run events: Droplet Rain, Rush, Gauntlet with a reward chest, and the Goo Monster chaser.
- **World:**
  - 19 obstacle kinds plus safe bubbles and the chaser, including breakable jelly walls, chompers, ring gates, fans, goo puddles, telegraphed rain and lasers;
  - 55 hand-designed patterns assembled with fairness checks, rhythm and choice sections, and breathers after hard patterns;
  - obstacles wobble when bumped and shatter when smashed.
- **Modes:** Endless, Daily Challenge (seeded, with a modifier), and Missions.
- **Progression:**
  - player level and XP with a reward at every level;
  - a high-score goal ladder;
  - missions and achievements;
  - Goo Capsule: spend earned coins on a random locked cosmetic; duplicates refund coins. There are no real-money purchases.
- **Cosmetics:** 20 skins, 10 themes, 10 trails, and eye and effect styles.
- **Audio:**
  - layered, procedurally generated SFX with variants and pitch variation;
  - adaptive two-layer music per theme with intensity, fever and ducking;
  - combo notes in the track's scale;
  - haptics.
- **Performance:** frame-rate-independent simulation in `_process` (30–120 Hz), batched rendering (about 30–60 draw calls in play), a half-resolution background, no screen-texture reads, and auto quality scaling. Graphics can be set to Auto, Low, Medium or High in Settings.
- **Saves:** local only (`user://`); no network, accounts or ads.

## Project layout

```
scenes/main.tscn          entry scene (router)
scripts/autoload/         GameData, Save, Progress, Audio, Router, Notify
scripts/core/             geometry SDFs, collision world, tuning constants
scripts/blob/             soft-body blob, face, trail, batched renderer
scripts/world/            level generator, patterns, obstacles, droplets
scripts/game/             game loop, input, HUD, results, tutorial
scripts/fx/               background, overlay, particles, atlas
scripts/ui/               menus, screens, widgets
assets/                   audio, shaders, icons, fonts
tests/                    headless tests, screenshot and profiling scripts
tools/                    icon renderer, audio generator (gen_audio.py)
docs/                     ARCHITECTURE.md, OVERHAUL.md
```

## Run the tests

Godot 4.3-stable is required. Tests that depend on timing must run at a fixed frame rate:

```
godot --headless --path . -s res://tests/parse_all.gd
godot --headless --path . --fixed-fps 60 -s res://tests/test_blob.gd
godot --headless --path . --fixed-fps 60 -s res://tests/test_game_sim.gd
godot --headless --path . --fixed-fps 60 -s res://tests/test_game_pacing.gd   # also try 30 and 120
godot --headless --path . --fixed-fps 60 -s res://tests/test_fx.gd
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
   godot --headless --path . --export-release "Android" release/Squish-1.1.0.apk
   apksigner verify --print-certs release/Squish-1.1.0.apk
   ```

## Known limitations

- Testing has only been done on desktop Linux with software rendering (llvmpipe) and in headless runs. The APK is signed and verified but has not been run on a physical device here, so real-device frame rate and haptics are not yet confirmed.
- All audio is synthesised procedurally (`tools/gen_audio.py`). It is original, but it is not studio-produced.
- Saves are local only, with no cloud sync.
