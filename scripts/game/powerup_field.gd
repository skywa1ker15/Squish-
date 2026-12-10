extends Node2D
## v1.2 power-up pickups (docs/V12.md §2): bobbing icon bubbles with a soft glow, a spinning dashed ring and a
## readable vector icon per power-up. They spawn every POWERUP_INTERVAL_MIN..MAX seconds in the free space
## between obstacle bands (never inside or next to an obstacle), above the view so they scroll in with the world,
## and are collected by touching them with any blob (they drift toward a blob that comes close).
## Choice is weighted by the situation (shield when hurt, magnet when droplets are plentiful, ...).
## Node: sibling of the World, drawn right above it; position.y = scroll, so pickup positions are World-local.
## Rendering: everything (bubbles + fallback power-up auras) is ONE triangle batch -> 1 draw call.

const Pen := preload("res://scripts/game/hud_pen.gd")
const Art := preload("res://scripts/game/game_art.gd")
const Powerups := preload("res://scripts/game/powerups.gd")

signal collected(id: String, pos: Vector2, blob: Object)   ## pos in SCREEN coords
signal spawned(id: String, local_pos: Vector2)

const RADIUS := 34.0                  ## bubble radius
const POP_TIME := 0.32
const SPAWN_ABOVE := 90.0             ## spawn at least this far above the view top (scrolls in, never pops in)
const SEARCH_SCREENS := 1.2           ## look this many screens above the view top for free space
const PULL_RANGE := 110.0             ## bubbles drift toward a blob closer than radius + this
const SIDE_MARGIN := 120.0

var enabled := true
var pickups: Array = []               ## {"id", "pos" (local), "t", "state" 0 live / 1 popping, "anim", "ph"}
var next_spawn := Tuning.POWERUP_FIRST
var last_id := ""
var spawn_count := 0
var auras: Array = []                 ## fallback power-up auras this frame: [kind, screen pos, radius, alpha]

var _rng := RandomNumberGenerator.new()
var _pen: RefCounted = Pen.new()
var _time := 0.0
var _had := false


func setup(p_seed: int) -> void:
	_rng.seed = p_seed * 101 + 9
	next_spawn = Tuning.POWERUP_FIRST + _rng.randf_range(0.0, 8.0)
	pickups.clear()
	spawn_count = 0
	last_id = ""


func live_count() -> int:
	var n := 0
	for p in pickups:
		if int(p.state) == 0:
			n += 1
	return n


## Per frame. scroll: world scroll (the node follows it); run_time: seconds of the run; blobs: live blobs;
## world: LevelGenerator (bands / obstacles for free-space search); spawning: false during grace / not running;
## ctx_fn: returns the situation Dictionary for the weighted choice (only called when a bubble spawns).
func update_field(dt: float, scroll: float, run_time: float, blobs: Array, view: Rect2, world: Node,
		spawning: bool, ctx_fn: Callable = Callable()) -> void:
	position = Vector2(0.0, scroll)
	_time += dt
	if spawning and enabled and run_time >= next_spawn and live_count() == 0:
		var ctx: Dictionary = ctx_fn.call() if ctx_fn.is_valid() else {}
		var ok := spawn_now(world, view, ctx) != ""
		next_spawn = run_time + (_rng.randf_range(Tuning.POWERUP_INTERVAL_MIN, Tuning.POWERUP_INTERVAL_MAX) if ok else 0.5)
	var i := pickups.size() - 1
	while i >= 0:
		var p: Dictionary = pickups[i]
		p.t = float(p.t) + dt
		if int(p.state) == 1:
			p.anim = float(p.anim) + dt
			if float(p.anim) >= POP_TIME:
				pickups.remove_at(i)
		else:
			var sp := screen_pos(p)
			if sp.y > view.end.y + RADIUS * 2.5:
				pickups.remove_at(i)
			else:
				_collect_check(p, sp, blobs, dt)
		i -= 1
	if not pickups.is_empty() or not auras.is_empty() or _had:
		_had = not pickups.is_empty() or not auras.is_empty()
		queue_redraw()


## Bubble centre on screen (with the bob).
func screen_pos(p: Dictionary) -> Vector2:
	return position + p.pos + _bob(p)


func _bob(p: Dictionary) -> Vector2:
	var t := float(p.t) + float(p.ph)
	return Vector2(sin(t * 1.3) * 6.0, sin(t * 2.6) * 7.0)


func _collect_check(p: Dictionary, sp: Vector2, blobs: Array, dt: float) -> void:
	var best: Object = null
	var best_d := INF
	for bl in blobs:
		if bl == null or not is_instance_valid(bl) or bool(bl.dead):
			continue
		var d: float = sp.distance_to(bl.center) - float(bl.radius)
		if d < best_d:
			best_d = d
			best = bl
	if best == null:
		return
	if best_d < RADIUS * 0.85:
		p.state = 1
		p.anim = 0.0
		collected.emit(str(p.id), sp, best)
		return
	if best_d < PULL_RANGE:
		var dir: Vector2 = (best.center - sp).normalized()
		var k := 1.0 - best_d / PULL_RANGE
		p.pos += dir * minf(best_d, (120.0 + 380.0 * k * k) * dt)


## Spawns a bubble in free space above the view. id "" = weighted choice from ctx. Returns the id ("" = no room).
func spawn_now(world: Node, view: Rect2, ctx: Dictionary = {}, id: String = "") -> String:
	var y := find_spawn_y(world, view)
	if is_nan(y):
		return ""
	if id == "":
		id = choose_id(ctx)
	var x := _rng.randf_range(SIDE_MARGIN, view.size.x - SIDE_MARGIN)
	spawn_at(id, Vector2(x, y))
	return id


func spawn_at(id: String, local_pos: Vector2) -> void:
	pickups.append({"id": id, "pos": local_pos, "t": 0.0, "state": 0, "anim": 0.0, "ph": _rng.randf() * TAU})
	last_id = id
	spawn_count += 1
	spawned.emit(id, local_pos)
	queue_redraw()


## World-local y for a new bubble: the centre of a free vertical gap (no band / obstacle within
## RADIUS + POWERUP_CLEARANCE) above the view, closest to the view. NAN when there is no such gap.
func find_spawn_y(world: Node, view: Rect2) -> float:
	if world == null:
		return NAN
	var top_local := view.position.y - position.y
	var hi := top_local - SPAWN_ABOVE - RADIUS
	var lo := top_local - view.size.y * SEARCH_SCREENS
	var pad := RADIUS + Tuning.POWERUP_CLEARANCE
	var blocked: Array = []
	var known_top := INF
	if world.has_method("get_bands"):
		for b in world.get_bands():
			var bd := b as Dictionary
			blocked.append(Vector2(float(bd.top) - pad, float(bd.bottom) + pad))
			known_top = minf(known_top, float(bd.top))
	if world.has_method("get_obstacles"):
		for o in world.get_obstacles():
			var n := o as Node2D
			if n == null or ("kind" in n and str(n.get("kind")) == "chaser"):
				continue
			var hh := float(n.get("height")) * 0.5 if "height" in n else 100.0
			blocked.append(Vector2(n.position.y - hh - pad, n.position.y + hh + pad))
			known_top = minf(known_top, n.position.y - hh)
	if known_top == INF:
		return NAN
	# nothing is known above the highest spawned content (the next band may land there)
	lo = maxf(lo, known_top)
	if hi <= lo:
		return NAN
	blocked.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.y > b.y)
	# sweep from the view upward (descending y): find the first free gap
	var cur := hi
	for iv in blocked:
		var v := iv as Vector2
		if v.x >= cur:
			continue                  # entirely below the cursor
		if v.y < cur:
			# free space between v.y and cur
			var top := maxf(v.y, lo)
			if cur - top >= 2.0:
				return _pick_in(top, cur)
		cur = minf(cur, v.x)
		if cur <= lo:
			return NAN
	if cur - lo >= 2.0:
		return _pick_in(lo, cur)
	return NAN


func _pick_in(top: float, bottom: float) -> float:
	# the centre of the free span, but never further than ~one bubble above its lower edge (appears sooner)
	return maxf((top + bottom) * 0.5, bottom - RADIUS * 3.0)


## Situation-weighted choice. ctx keys (all optional): hp, max_hp, level, combo, droplets (on screen), event,
## active (Array of active ids), fever (bool), scroll01 (0..1 of max scroll speed).
func choose_id(ctx: Dictionary) -> String:
	var hp := int(ctx.get("hp", 3))
	var max_hp := int(ctx.get("max_hp", 3))
	var lvl := float(ctx.get("level", 0.0))
	var combo := int(ctx.get("combo", 0))
	var drops := int(ctx.get("droplets", 0))
	var ev := str(ctx.get("event", ""))
	var active: Array = ctx.get("active", [])
	var w := {
		"magnet": 1.0 + 0.6 * clampf(float(drops) / 30.0, 0.0, 1.0) + (0.9 if ev == "droplet_rain" or ev == "rush" else 0.0),
		"shield": 0.7 + 1.1 * float(maxi(max_hp - hp, 0)) + (1.6 if hp <= 1 else 0.0),
		"double": 1.0 + (0.6 if combo >= 10 else 0.0) + (0.5 if ev == "rush" else 0.0),
		"giant": 0.55 + 0.06 * minf(lvl, 10.0) + (0.6 if ev == "chaser" or ev == "gauntlet" else 0.0),
		"ghost": 0.45 + 0.07 * minf(lvl, 10.0) + (0.6 if ev == "gauntlet" else 0.0),
		"slowtime": 0.5 + 0.06 * minf(lvl, 10.0) + 0.5 * float(ctx.get("scroll01", 0.0)),
	}
	if bool(ctx.get("fever", false)):
		w.giant *= 0.4
	var total := 0.0
	for id in Powerups.IDS:
		var v := float(w[id])
		if active.has(id):
			v *= 0.25
		if id == last_id:
			v *= 0.4
		w[id] = v
		total += v
	var r := _rng.randf() * total
	for id in Powerups.IDS:
		r -= float(w[id])
		if r <= 0.0:
			return id
	return Powerups.IDS[0]


func clear() -> void:
	pickups.clear()
	auras.clear()
	queue_redraw()


# ====================================================================== drawing (one batch)

func _draw() -> void:
	if pickups.is_empty() and auras.is_empty():
		return
	var p := _pen
	p.begin(self)
	var off := -position
	for a in auras:
		_draw_aura(p, str(a[0]), (a[1] as Vector2) + off, float(a[2]), float(a[3]))
	for pk in pickups:
		var c: Vector2 = pk.pos + _bob(pk)
		var t := float(pk.t)
		var s := 1.0
		var alpha := 1.0
		if t < 0.35:
			var k := t / 0.35
			s = 1.0 + sin(k * PI * 1.5) * (1.0 - k) * 0.35 if k > 0.15 else k / 0.15
		s *= 1.0 + 0.04 * sin((t + float(pk.ph)) * 5.0)
		if int(pk.state) == 1:
			var k2 := clampf(float(pk.anim) / POP_TIME, 0.0, 1.0)
			s *= 1.0 + 0.6 * k2
			alpha = 1.0 - k2 * k2
		draw_bubble(p, c, RADIUS * s, str(pk.id), t + float(pk.ph), alpha)
	p.end()


## A complete pickup bubble at c (radius r): glow, spinning dashed ring, glossy body, icon.
static func draw_bubble(p: Object, c: Vector2, r: float, id: String, t: float, alpha: float = 1.0) -> void:
	var col := Powerups.color_of(id)
	var pulse := 0.85 + 0.15 * sin(t * 4.0)
	soft_disc(p, c, r * 0.95, r * (1.85 + 0.15 * pulse), Color(col.lightened(0.25), 0.42 * alpha * pulse))
	# spinning dashed ring
	var rr := r + 9.0
	var dash := 10
	for i in dash:
		var a0 := t * 1.4 + TAU * float(i) / float(dash)
		p.draw_arc(c, rr, a0, a0 + TAU / float(dash) * 0.55, 5, Color(col.lightened(0.55), 0.9 * alpha), 4.0, true)
	# body: dark rim, gradient fill, inner light, white rim
	p.draw_circle(c + Vector2(0, r * 0.08), r * 1.02, Color(col.darkened(0.5), 0.35 * alpha))
	var body := Art.circle_pts(c, r, 40)
	var cols := PackedColorArray()
	cols.resize(body.size())
	var top := Color(col.lightened(0.38), alpha)
	var bot := Color(col.darkened(0.12), alpha)
	for i in body.size():
		cols[i] = top.lerp(bot, (body[i].y - (c.y - r)) / (2.0 * r))
	p.draw_polygon(body, cols)
	p.draw_colored_polygon(Art.ellipse_pts(c + Vector2(0, r * 0.48), r * 0.6, r * 0.3, 0.0, 20), Color(col.lightened(0.55), 0.45 * alpha))
	p.draw_polyline(Art.closed(body), Color(col.darkened(0.45), alpha), 3.0, true)
	p.draw_arc(c, r - 2.5, 0.0, TAU, 41, Color(1, 1, 1, 0.55 * alpha), 2.0, true)
	draw_icon(p, id, c, r * 1.58, alpha)
	# gloss
	p.draw_colored_polygon(Art.ellipse_pts(c + Vector2(-r * 0.3, -r * 0.55), r * 0.38, r * 0.16, -0.5, 18), Color(1, 1, 1, 0.5 * alpha))
	p.draw_circle(c + Vector2(r * 0.5, -r * 0.42), r * 0.08, Color(1, 1, 1, 0.8 * alpha))


## Radial glow: solid inner disc (radius r0, colour col) fading to transparent at r1.
static func soft_disc(p: Object, c: Vector2, r0: float, r1: float, col: Color, seg: int = 24) -> void:
	if col.a <= 0.0:
		return
	p.draw_circle(c, r0, col)
	var clear := Color(col, 0.0)
	var cq := PackedColorArray([col, clear, clear, col])
	for i in seg:
		var a0 := TAU * float(i) / float(seg)
		var a1 := TAU * float(i + 1) / float(seg)
		var d0 := Vector2(cos(a0), sin(a0))
		var d1 := Vector2(cos(a1), sin(a1))
		p.draw_polygon(PackedVector2Array([c + d0 * r0, c + d0 * r1, c + d1 * r1, c + d1 * r0]), cq)


## Vector icon of a power-up, white with a soft coloured drop shadow. s = icon box size.
static func draw_icon(p: Object, id: String, c: Vector2, s: float, alpha: float = 1.0) -> void:
	var col := Powerups.color_of(id)
	var sh := Color(col.darkened(0.55), 0.55 * alpha)
	_icon_shape(p, id, c + Vector2(0, s * 0.05), s, sh, sh)
	_icon_shape(p, id, c, s, Color(1, 1, 1, alpha), Color(col.darkened(0.25), alpha))


static func _icon_shape(p: Object, id: String, c: Vector2, s: float, w: Color, accent: Color) -> void:
	var h := s * 0.5
	match id:
		"magnet":
			var pts := PackedVector2Array([c + Vector2(-0.44 * h, -0.62 * h), c + Vector2(-0.44 * h, 0.0)])
			for i in 13:
				var a := PI - PI * float(i) / 12.0
				pts.append(c + Vector2(cos(a), sin(a)) * 0.44 * h)
			pts.append(c + Vector2(0.44 * h, -0.62 * h))
			p.draw_polyline(pts, w, 0.36 * h, true)
			for sx in [-1.0, 1.0]:
				var r := Rect2(c + Vector2(sx * 0.44 * h - 0.2 * h, -0.7 * h), Vector2(0.4 * h, 0.3 * h))
				p.draw_colored_polygon(Art.rrect_pts(r, 0.06 * h, 2), accent)
		"shield":
			var sp := _shield_pts(c, h)
			p.draw_colored_polygon(sp, w)
			p.draw_polyline(Art.closed(sp), w, 0.06 * h, true)
			if accent != w:
				p.draw_colored_polygon(_shield_pts(c + Vector2(0, 0.02 * h), h * 0.56), accent)
				p.draw_colored_polygon(Art.star_pts(c + Vector2(0, -0.04 * h), 0.24 * h, 0.1 * h), w)
		"double":
			var xc := c + Vector2(-0.46 * h, 0.2 * h)
			var xs := 0.22 * h
			p.draw_line(xc + Vector2(-xs, -xs), xc + Vector2(xs, xs), w, 0.17 * h, true)
			p.draw_line(xc + Vector2(-xs, xs), xc + Vector2(xs, -xs), w, 0.17 * h, true)
			var tc := c + Vector2(0.26 * h, -0.22 * h)
			var two := PackedVector2Array()
			for i in 11:
				var a := lerpf(-PI * 0.95, PI * 0.18, float(i) / 10.0)
				two.append(tc + Vector2(cos(a), sin(a)) * 0.32 * h)
			two.append(c + Vector2(-0.08 * h, 0.66 * h))
			two.append(c + Vector2(0.66 * h, 0.66 * h))
			p.draw_polyline(two, w, 0.22 * h, true)
		"giant":
			# a blob with a face inside "expand" corner brackets
			var bc := c + Vector2(0, 0.06 * h)
			p.draw_colored_polygon(Art.ellipse_pts(bc, 0.42 * h, 0.38 * h, 0.0, 26), w)
			if accent != w:
				p.draw_colored_polygon(Art.ellipse_pts(bc + Vector2(-0.14 * h, -0.06 * h), 0.06 * h, 0.1 * h, 0.0, 10), accent)
				p.draw_colored_polygon(Art.ellipse_pts(bc + Vector2(0.14 * h, -0.06 * h), 0.06 * h, 0.1 * h, 0.0, 10), accent)
				p.draw_arc(bc + Vector2(0, 0.08 * h), 0.12 * h, 0.3, PI - 0.3, 8, accent, 0.06 * h, true)
			for k in 4:
				var sx := -1.0 if k % 2 == 0 else 1.0
				var sy := -1.0 if k < 2 else 1.0
				var corner := c + Vector2(sx, sy) * 0.84 * h
				p.draw_polyline(PackedVector2Array([corner - Vector2(0, sy * 0.36 * h), corner, corner - Vector2(sx * 0.36 * h, 0)]), w, 0.15 * h, true)
		"ghost":
			var gp := PackedVector2Array()
			var top := c + Vector2(0, -0.12 * h)
			for i in 15:
				var a := PI + PI * float(i) / 14.0
				gp.append(top + Vector2(cos(a), sin(a)) * 0.56 * h)
			gp.append(c + Vector2(0.56 * h, 0.62 * h))
			for i in 13:
				var u := float(i) / 12.0
				var x := lerpf(0.56, -0.56, u) * h
				gp.append(c + Vector2(x, (0.62 - 0.16 * absf(sin(u * PI * 3.0))) * h))
			p.draw_colored_polygon(gp, w)
			if accent != w:
				p.draw_colored_polygon(Art.ellipse_pts(c + Vector2(-0.2 * h, -0.12 * h), 0.1 * h, 0.15 * h, 0.0, 10), accent)
				p.draw_colored_polygon(Art.ellipse_pts(c + Vector2(0.2 * h, -0.12 * h), 0.1 * h, 0.15 * h, 0.0, 10), accent)
				p.draw_colored_polygon(Art.ellipse_pts(c + Vector2(0.0, 0.18 * h), 0.08 * h, 0.07 * h, 0.0, 10), accent)
		"slowtime":
			for sy in [-1.0, 1.0]:
				var r := Rect2(c + Vector2(-0.52 * h, sy * 0.73 * h - 0.09 * h), Vector2(1.04 * h, 0.18 * h))
				p.draw_colored_polygon(Art.rrect_pts(r, 0.08 * h, 3), w)
			var glass := PackedVector2Array([c + Vector2(-0.4 * h, -0.64 * h), c + Vector2(0.4 * h, -0.64 * h), c + Vector2(0.07 * h, 0.0),
				c + Vector2(0.4 * h, 0.64 * h), c + Vector2(-0.4 * h, 0.64 * h), c + Vector2(-0.07 * h, 0.0)])
			p.draw_colored_polygon(glass, w)
			if accent != w:
				p.draw_colored_polygon(PackedVector2Array([c + Vector2(-0.24 * h, -0.48 * h), c + Vector2(0.24 * h, -0.48 * h), c + Vector2(0, -0.1 * h)]), accent)
				p.draw_colored_polygon(PackedVector2Array([c + Vector2(-0.3 * h, 0.56 * h), c + Vector2(0.3 * h, 0.56 * h), c + Vector2(0, 0.26 * h)]), accent)
				p.draw_line(c + Vector2(0, -0.08 * h), c + Vector2(0, 0.3 * h), accent, 0.06 * h, true)
		_:
			p.draw_circle(c, 0.4 * h, w)


static func _shield_pts(c: Vector2, h: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	# top edge (slight arch), right flank, point, left flank
	for i in 9:
		var u := float(i) / 8.0
		var x := lerpf(-0.62, 0.62, u)
		out.append(c + Vector2(x * h, (-0.64 - 0.14 * sin(u * PI)) * h))
	for i in range(1, 10):
		var u := float(i) / 9.0
		var x := 0.62 * (1.0 - u * u)
		out.append(c + Vector2(x * h, lerpf(-0.64, 0.86, u) * h + sin(u * PI) * 0.05 * h))
	for i in range(1, 9):
		var u := 1.0 - float(i) / 9.0
		var x := -0.62 * (1.0 - u * u)
		out.append(c + Vector2(x * h, lerpf(-0.64, 0.86, u) * h + sin(u * PI) * 0.05 * h))
	return out


## Fallback auras (drawn only when FxLayer lacks magnet_field / shield_bubble).
func _draw_aura(p: Object, kind: String, c: Vector2, r: float, a: float) -> void:
	match kind:
		"magnet":
			var col := Powerups.color_of("magnet").lightened(0.3)
			for k in 3:
				var ph := fmod(_time * 0.9 + float(k) / 3.0, 1.0)
				var rr := lerpf(r, r * 0.3, ph)
				var al := sin(ph * PI) * 0.4 * a
				p.draw_arc(c, rr, 0.0, TAU, 40, Color(col, al), 3.0, true)
			for i in 12:
				var a0 := -_time * 1.1 + TAU * float(i) / 12.0
				p.draw_arc(c, r, a0, a0 + 0.22, 4, Color(col, 0.55 * a), 3.0, true)
		"shield":
			var col2 := Powerups.color_of("shield").lightened(0.35)
			p.draw_circle(c, r, Color(col2, 0.1 * a))
			p.draw_arc(c, r, 0.0, TAU, 48, Color(col2, 0.75 * a), 3.5, true)
			p.draw_arc(c, r * 0.86, PI * 1.1, PI * 1.45, 10, Color(1, 1, 1, 0.65 * a), 4.0, true)
