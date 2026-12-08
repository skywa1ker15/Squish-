# SQUISH v1.1 — Gameplay & Quality Overhaul: shared contracts

Read with `docs/ARCHITECTURE.md` (still valid). This file defines the cross-module APIs that the overhaul
agents implement in parallel. Keep every existing public signature; additions below are binding.

## 0. Measured problems (tests/perf_profile.gd, desktop CPU, llvmpipe)
| phase | wall ms | script process | physics script | draw calls |
|---|---|---|---|---|
| early | 30 | 58 (spawn hitch 433 ms worst) | 3.0 | 482 |
| late | 34 | 38 | 3.8 | 679 |
| split | 44 | 43 | 6.8 | 1308 |
| no background | 26 | 31 | | 981 |
| no overlay | 20 | 26 | | 601 |

A mid-range phone CPU is ~4x slower and its GPU is fill-rate bound. **Targets (same profiler, desktop):**
physics script ≤ 1.0 ms, process script ≤ 3 ms, worst frame ≤ 2× average (no spawn hitches),
draw calls ≤ 180 (≤ 250 during split + fever), no full-screen SCREEN_TEXTURE reads, full-screen shaders cheap.
Rules: batch draws (same canvas item + same texture/material batch together in gl_compatibility; every
texture/material/blend switch, child canvas item, or `draw_string` font switch breaks the batch), avoid
per-obstacle glow child nodes, prefer one canvas item per system, no allocations per frame in hot loops,
no `queue_redraw()` on things that didn't change, cull off-screen.
`Tuning.quality` (static var 0/1/2) scales particle counts, glows, background detail.

## 1. Frame pacing & input (game)
- Simulation moves from `_physics_process` to `_process(delta)` with `delta` clamped to 1/30 so motion is smooth
  on 60/90/120 Hz displays (blob substeps already adapt to dt). `Input.use_accumulated_input = false` in the game.
- Auto quality: game measures frame time over 2 s windows; if avg > 18.5 ms drop `Tuning.quality`, if < 12 ms for
  10 s raise it (only when Save setting `quality` == "auto"; otherwise fixed low/medium/high = 0/1/2).

## 2. New gameplay systems (game owns logic; others provide hooks)
- **Near miss**: `cw.hazard_nearest(points, NEAR_MISS_DIST)` while not hit → "CLOSE!" (+score, +fever, combo
  keeps alive, tiny slow-mo 0.12 s at high combo, whoosh sfx `near_miss`, FX `fx.near_miss(pos)`, blob
  `react("near_miss")`). Per-obstacle cooldown.
- **Squish dash**: holding squeeze ≥ `DASH_CHARGE_TIME` charges (blob visibly compresses + quivers, charge
  ring); releasing launches `blob.dash(dir)` (dir = recent drag direction, default up) — speed burst, stretch
  trail, smashes **breakable** obstacles (world kind `jelly_wall`), cooldown `DASH_COOLDOWN`. Sfx `dash`.
- **Perfect squeeze**: passing a squeeze gate within ±12 px of its slot centre → "PERFECT!" bonus.
  World: squeeze_gate/tunnel expose `get_slot_center_x() -> float` (screen x) and `slot_y_range() -> Vector2`.
- **Fever**: meter `FEVER_MAX` fed by combo steps, near misses, perfects, dash smashes. Full → `FEVER_TIME` s:
  golden blob (`blob.set_fever(true)`), hazards touched are smashed (`obstacle.smash(point)`) instead of hurting,
  droplets ×3, background `set_fever(true)`, overlay `set_fever(1.0)`, `Audio.set_fever(true)`, music intensity 1.
- **Zones**: every `ZONE_DISTANCE` px the run moves to the next theme (order: equipped theme first, then a
  seeded shuffle of the others). Game calls `background.set_theme(id)`, `world.set_theme(id)` (only newly
  spawned content changes), `overlay.set_theme(id)`, `Audio.play_music(id)` (crossfade), banner "ZONE 2 — Ocean
  Deep", +coins bonus, sfx `zone_change`. Daily mode stays on its theme.
- **Run events** (every ~`EVENT_INTERVAL` s after the first zone, announced 2 s ahead with a banner + `event_start`):
  `droplet_rain` (dense droplet rivers, 8 s), `rush` (scroll ×1.35 but only easy patterns + ×2 score, 8 s),
  `gauntlet` (one themed hard sequence, then a reward chest of rare droplets), `chaser` (a goo monster rises from
  the screen bottom for 10 s; touching it = hit; it retreats when you collect 3 golden droplets placed above).
  Game: `world.start_event(id) -> float duration` / `world.end_event()`; world changes spawning accordingly
  and owns the chaser entity (as an obstacle kind `chaser` registered as hazard, screen-anchored).
- **Environmental reactions**: on blob impact, `cw.solid_at(pos, 8)` → `obstacle.bump(pos, strength)` (jelly
  wobble). Droplets ripple when the blob passes near. Background reacts to beat (`background.pulse(s)`).

## 3. API additions by module
**Blob** (`scripts/blob/blob.gd`): `react(kind: String)` kinds: near_miss, nervous, relief, celebrate, bored,
  charge; `set_charge(v: float)` 0..1 dash charge visuals; `dash(dir: Vector2) -> void`; `is_dashing() -> bool`;
  `set_fever(on: bool)`; idle personality when not driven for > 2 s (looks around, bounces, yawns, tracks
  droplets); anticipation/squash on sharp direction changes; landing squash; eyes widen + sweat drop when a hazard
  is within 90 px (`set_danger(d01: float)` called by game each frame, 0 = safe, 1 = touching).
**World**: `set_theme(id)`, `start_event(id) -> float`, `end_event()`, `current_event`, obstacle `bump(p, s)`,
  `smash(p) -> bool` (true if smashable; fever smashes any hazard, breakables pop with debris + droplets),
  new kinds: `jelly_wall` (breakable by dash/fever, rewards droplets), `chomper` (telegraphed snapping jaws),
  `ring_gate` (rotating ring with a gap — timing), `fan` (wind field pushing sideways, visible streams),
  `goo_puddle` (sticky solid: high friction/slow), `rain` (telegraphed falling hazards with ground markers),
  `chaser` (event entity). Patterns use them; difficulty grows via **variety & combos**, not just speed.
**Visuals**: `GameBackground.pulse(strength)`, `set_fever(on)`, foreground parallax depth layer (cheap);
  `FxLayer.near_miss(pos)`, `dash_burst(pos, dir, color)`, `smash(pos, color)`, `zone_transition(color)`,
  `fever_aura(pos, radius)` per-frame cheap; `ScreenOverlay.set_fever(a)`, `zone_wipe(color)`; all FX ≤ 1-2
  draw calls per system; quality scaling.
**Audio**: layered adaptive music — each track = base layer + intensity layer (`<id>_hi.ogg`, same length,
  started in sync); `set_intensity(v)` crossfades the hi layer (0 → silent, 1 → full); `set_fever(on)` adds a
  filter sweep/boost; `bpm() -> float`, `beat_phase() -> float` (0..1 within current beat, from playback
  position) for visual beat pulses. New SFX: near_miss, dash, charge, smash, perfect, fever_start, fever_end,
  zone_change, event_start, chaser, level_up, capsule. Remake existing SFX as modern layered sounds with ≥ 3
  variants for frequent ones (collect, squish, bounce, hit, near_miss); combo note pitches follow the
  current track's scale (`combo_pitch(step: int) -> float`). Anti-fatigue: per-sound cooldowns, voice limits,
  random variant/pitch, ducking of music under big events.
**Meta**: player **level / XP** (XP from score, droplets, near misses; level rewards every level: coins,
  cosmetics, capsule tokens); `Progress.get_level_info() -> {"level","xp","xp_next"}`; `end_run` result adds
  `"xp_gained": int, "level": int, "level_ups": Array[{"level","reward_text"}], "next_goal": {"score": int,
  "text": String}` (a short-term high-score goal ladder: next round-number target above the player's best
  with a reward); **Goo Capsule** machine on the menu (spend earned coins for a random locked cosmetic, never
  real money, duplicates refund coins); new mission/achievement types for near_miss, dash, perfect, fever,
  zone, event; Settings: "Graphics" (Auto/Low/Medium/High → Save setting `quality`). New track() events:
  near_miss, dash, smash, perfect, fever, zone, event.
**Game**: everything in §1–2, HUD: fever meter, dash charge ring on the squeeze button, near-miss/perfect popups,
  zone banner, event banners/countdown, results: XP bar + level-ups + next goal + "only N to beat your best!".
