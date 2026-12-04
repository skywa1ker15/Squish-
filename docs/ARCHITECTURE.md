# SQUISH — Architecture & Design Spec

Godot **4.3-stable**, GDScript, renderer **gl_compatibility** (Android-friendly), portrait 720×1280 design
resolution with `canvas_items` stretch + `expand` aspect (taller phones get extra height — always read
`get_viewport().get_visible_rect().size`). Everything is procedural: **no bitmap art** except the generated
icon/splash; visuals come from `_draw()` + canvas_item shaders. Audio is generated offline by `tools/gen_audio.py`.

## Golden rules for every module
- **Never change the public signatures in the stub files** (you may add methods/properties). Other agents code against them.
- Do **not** add new `class_name`s. Internal helper scripts are loaded with `const X := preload("res://...")`.
- Static typing where practical; no warnings-as-errors tricks. Tabs for indentation.
- 60 FPS on mid-range phones: no per-frame allocations of big arrays, pooled particles, ≤ ~300 live particles,
  no `GPUParticles2D` (use custom draw pools or `CPUParticles2D`), shaders cheap (no loops > 8 iterations).
- Polygon fills are aliased in 2D: outline important filled shapes with `draw_polyline(..., antialiased=true)`.
- Game input uses **InputEventScreenTouch/ScreenDrag only** (+ keyboard for desktop testing). Mouse is emulated
  to touch (`emulate_touch_from_mouse=true`), and touch is emulated to mouse for UI — so never handle
  `InputEventMouse*` in gameplay code or you'll double-handle.
- Pause: `get_tree().paused = true`. Anything that must run while paused (pause menu, Notify, Router transitions)
  sets `process_mode = PROCESS_MODE_ALWAYS`. Slow-mo uses `Engine.time_scale`; always restore it to 1.0 on exit/pause.
- All text English. Font: `res://assets/fonts/Fredoka.ttf` (variable, OFL) via `UiKit.font(weight)`.
- Headless tests: SceneTree scripts in `tests/`, run `godot --headless --path . -s res://tests/<file>.gd`.
  In `_initialize()` do `await process_frame` before touching autoloads. Print `PASS`/`FAIL` lines and
  `quit(0|1)`. `tests/parse_all.gd` compiles every script.

## Directory / ownership
| Area | Files |
|---|---|
| core (done) | `scripts/core/geo.gd`, `collision_world.gd`, `tuning.gd`, `scripts/world/obstacle.gd` |
| blob | `scripts/blob/blob.gd`, `blob_preview.gd`, `blob_trail.gd`, `assets/shaders/jelly.gdshader`, helpers in `scripts/blob/` |
| world | `scripts/world/level_generator.gd`, `droplet_field.gd`, `patterns.gd`, `obstacle_art.gd`, `scripts/world/obstacles/*.gd` |
| game | `scripts/game/*.gd` (game, input_controller, player_controller, hud, pause_menu, results_panel, camera_rig, run_state) |
| meta/UI | `scripts/autoload/{game_data,save_manager,progression,scene_router,notify}.gd`, `scripts/main.gd`, `scripts/ui/*.gd` |
| visuals | `scripts/fx/*.gd`, `assets/shaders/{background,transition,vignette}.gdshader` |
| audio | `tools/gen_audio.py`, `assets/audio/**`, `scripts/autoload/audio_manager.gd` |

## Game design

### Core loop
Endless vertical survival. The World scrolls **downward** (content comes from the top). The blob lives in screen
space and is dragged with **relative drag** (finger delta × sensitivity moves the blob's target — the finger never
covers the blob). Survive, dodge hazards, collect droplets, chain combos, beat your best.

### The blob (soft body)
- 20 perimeter points + centre, spring/pressure soft body (edge springs, radial springs, area pressure), integrated
  with semi-implicit Euler or Verlet at 2–3 substeps per physics frame. Damped, never explodes, recovers its rest
  shape (elastic recovery) when released.
- Driven: target-seeking spring on the centre plus extra pull on the "front" points → the blob **stretches** toward
  the drag direction, lags & wobbles (secondary motion), **squashes** on impact.
- **Squeeze** (pinch-in with two fingers, hold the SQUEEZE button, or Shift on desktop): rest shape morphs to an
  ellipse with semi-axes (R·0.5, R·1.35) → width ≈ R, can slip through `SQUEEZE_GAP` (74 px) tunnels.
  Releasing squeeze gives a small elastic "pop" upward.
- **Split** (SPLIT button, double-tap, or Space): costs `SPLIT_COST` energy. The blob pinches into two blobs of
  radius R·0.72 that fly apart. One finger = **mirror mode** (left blob follows the drag; right blob is mirrored
  across the screen centre line). Two fingers = each finger drives the blob on its side. Each half collects
  droplets independently. Split ends when SPLIT is tapped again, after `SPLIT_DURATION`, or when a half is hit:
  halves are pulled together and **merge** with a gooey slurp + wobble. Cooldown `SPLIT_COOLDOWN`.
  Split is never *required* by a pattern — it's rewarded (twin droplet lanes, +1 combo per pickup while split).
- Collisions: perimeter points vs **solids** (soft pastel blocks/walls: push out, restitution, friction; moving solids
  carry their velocity), screen side walls (bouncy), top limit (`TOP_MARGIN_FRAC`). **Hazards** (spiky, glowing,
  clearly coloured with the theme's hazard colour + pulsing warning) hurt when any point (or the centre) is
  `HAZARD_MARGIN` deep inside. **Bouncers** add an impulse (boing). **Fields** (magnets) pull points.
  **Safe zones** (glowing bubbles) make the blob immune and regenerate energy.
- Damage: lose 1 of 3 HP, `INVULN_TIME` blink, knockback, splash, screen shake, hurt face, combo reset, hit-stop.
  Being pushed below the screen bottom or crushed (`compression() < CRUSH_RATIO` for `CRUSH_TIME`) = hit +
  **respawn** pop-in at a safe spot. 0 HP → death burst (slow-mo), results screen. The player can never be stuck.

### Face & personality
Eyes sit on the upper part of the body and follow its deformation (spacing scales with width, squash with height).
Pupils look along velocity / toward the nearest droplet; random blinks; expressions: idle, happy (pickup), excited
(combo ≥ 10), squint (squeezing), surprised (hazard close), hurt (> < when hit), dizzy (death), sleepy (menu idle),
determined (split). Mouth: smile / "o" when stretching fast / grin on combos. Eye cosmetics: classic, sleepy,
sparkle (anime shine), cyclops, angry (brows), star, heart, shades (sunglasses), dot, googly (physics pupils).

### Energy & droplets
- common (theme colours, +10, +4 energy), rare (gold, sparkly, +50, +12 energy, coins), multi (star-shaped,
  2× gains for 8 s), heart (only spawns when HP < max; heals 1).
- Droplets bob, glint, and drift toward a nearby blob (`MAGNET_RADIUS`); absorbed with a stretch-into-blob
  animation + blob `gulp()` + collect effect + rising-pitch combo note.
- Combo: pickups within `COMBO_WINDOW` chain; multiplier +0.5× every 5 (max 5×). Milestones 10/25/50/100 → banner,
  celebration burst, layered sound; ≥25 triggers a brief slow-motion moment. Combo breaks on timeout or hit.
- Score = distance × `DISTANCE_SCORE_PER_PX` + droplet points × combo multiplier (× 2 during multi).
  Every `SCORE_MILESTONE` → milestone banner + sound. Coins earned = Σ `DROPLET_COINS` + score/250.

### Obstacles (world agent) — at least these 12 kinds
`block` (static solid), `wall_gap` (full-width wall with a gap, solid), `squeeze_gate` (wall with a narrow slot
→ squeeze), `tunnel` (long narrow solid corridor, squeeze or careful steering), `spinner` (rotating bar hazard with
solid hub), `blade` (spinning saw hazard, may travel on a rail), `mover` (horizontally moving solid platforms),
`crusher` (two solid walls closing/opening from the sides with telegraph flash before closing), `pulse_gap`
(gap that expands/contracts), `bouncer` (bounce pad, safe, launches blob), `magnet` (spiky orb hazard with a pull
field, visible field rings), `laser` (telegraphed beam hazard: dotted warning line 0.9 s then beam), `safe_bubble`
(safe zone), `spike_row` (hazards along a wall edge). Multi-part combinations live in the pattern library.
Every hazard telegraphs (warning colour/flash) before becoming dangerous where its timing is not obvious.

### Procedural generation (fair by construction)
Pattern library (`patterns.gd`): each pattern = `{id, min_level, max_level, weight, height, hint, build(gen, y0, lvl)}`
that spawns obstacles/droplets in a band. Rules: normal passages ≥ `MIN_GAP`; squeeze-only ≥ `SQUEEZE_GAP` and
only at level ≥ 2; hazard speeds scale with level but are capped; spacing between bands guarantees
`MIN_REACTION_TIME`; never two "hard" patterns back-to-back; avoid repeating any of the last 3 patterns;
theme `obstacle_weights` bias selection; new pattern families unlock at level milestones (generator emits
`pattern_started(id, first_time, hint)` so the HUD can show "NEW!" banners and tutorial hints).
`tests/test_generator.gd` samples hundreds of seeds × all levels and asserts a passable corridor exists.
The first `GRACE_SECONDS` spawn droplets + harmless content only.

### Difficulty
`level = min(time / LEVEL_SECONDS, MAX_LEVEL)`; scroll = `SCROLL_BASE + SCROLL_PER_LEVEL·level` capped at `SCROLL_MAX`.
Daily modifiers adjust these (speed, tiny, glass, rich, split_frenzy, magnet_storm, bouncy).

### Modes & meta
- **Endless** (main), **Daily Challenge** (date-seeded: fixed seed, theme, modifier, objective, coin reward once/day).
- **Missions**: 3 active from a pool (~30 templates, scaling targets), coin rewards, auto-refill.
- **Achievements** (~24), some unlock cosmetics. **Daily login reward** 7-day calendar.
- **Stats**: games, total/best score, best combo, droplets, rares, splits, time played, longest run, distance,
  hits, deaths by cause, missions/achievements completed, coins earned.
- **Unlockables** (coins "Goo", earned only by playing, no real money): 20 skins, 10 themes, 10 trails,
  10 eye styles, 6 collect effects. Saved locally (`user://squish_save.json`).

### Screens
Main menu (animated logo, live idle blob of the equipped skin, PLAY, DAILY, COLLECTION, THEMES, MISSIONS, STATS,
SETTINGS, coin pill, daily-reward badge) • Daily • Collection (tabs skins/eyes/trails/effects, live previews, buy/equip)
• Themes (live theme previews, buy/equip) • Missions (+achievements tab) • Stats • Settings (music, sfx, vibration,
screen shake, sensitivity, left-handed buttons, show FPS, reset progress w/ confirm, credits) • In-game HUD
(score, best, energy bar, combo multiplier, HP hearts, split button w/ energy+cooldown ring, squeeze button,
pause) • Pause (resume, restart, quick audio toggles, home) • Results (animated tallies, new best, coins, missions,
unlocks, play again, home). Unlock notifications via Notify. Large touch targets (≥ 96 px).

### Audio & haptics
Original synthesized SFX + 11 looping tracks (menu + one per theme). Music & SFX volume sliders, vibration toggle.
Haptics: hit=heavy, split/merge=medium, pickup=tick (rare=light), UI=light, game over=fail, unlock=success.

## Runtime structure of the game screen (game agent)
```
Game (Node2D, scripts/game/game.gd)
├─ GameBackground (CanvasLayer -10)        visuals
├─ Camera2D (shake via offset; anchor top-left, position = (0,0))
├─ LevelGenerator "World" (position.y = scroll)  world
│   ├─ obstacles…
│   └─ DropletField
├─ BlobTrail                               blob
├─ Blob(s)  (managed by PlayerController)  blob/game
├─ FxLayer                                 visuals
├─ ScreenOverlay (CanvasLayer 5)           visuals
├─ HUD (CanvasLayer 10)                    game (uses UiKit/UiIcon)
├─ PauseMenu / ResultsPanel (CanvasLayer 20, PROCESS_MODE_ALWAYS)
```
Per physics frame: input → difficulty/scroll → `world.update_world()` → `cw.clear(); world.register_collisions(cw)`
→ blobs `step(dt, cw)` → hazard/crush/out-of-bounds checks → `droplets.update_field()` → scoring/combos → HUD/FX.
