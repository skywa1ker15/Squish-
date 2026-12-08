extends "res://scripts/world/obstacle.gd"
## Shared base for every concrete obstacle (owner: world agent).
## Rendering: all art lives under `vis` (a Part = Node2D that submits ONE cached MeshKit triangle array with the
## shared world shader material). Static art is drawn once and never redrawn; rigid motion (spinning arms,
## sliding jaws, breathing, jelly wobble, leaning away from the blob) is done with node transforms, so a typical
## obstacle costs 1-3 draw calls and zero per-frame CPU drawing. Per-frame dynamic overlays (telegraphs, beams,
## smash debris) go into `fxp`, which is only redrawn while it has something to show.
## Collision helpers convert local -> SCREEN coords using the obstacle node itself (never the animated `vis`).

const Art := preload("res://scripts/world/obstacle_art.gd")
const MK := preload("res://scripts/world/mesh_kit.gd")
const W := 720.0
const DEBRIS_TIME := 0.75


class Part extends Node2D:
	var mesh: RefCounted = null
	var painter: Callable = Callable()

	func _draw() -> void:
		if mesh != null:
			mesh.draw(self)
		if painter.is_valid():
			painter.call(self)


var vis: Node2D            ## visual root (Part); transform animated (wobble / breathing / lean)
var fxp: Node2D            ## dynamic overlay part (telegraphs, debris); redrawn only while active
var band_id := ""          ## pattern id that spawned this obstacle
var band_hint := ""        ## that pattern's hint ("squeeze" => narrow passages allowed)
var rseed := 0             ## per-obstacle deterministic seed (art variation)
var lf := 0.0              ## difficulty fraction 0..1
var dark := false          ## theme wants additive glows
var solid_bounce := 0.35   ## restitution for registered solids (modifier "bouncy" raises it)
var strength_mult := 1.0   ## generic hazard strength multiplier (e.g. magnet_storm)
var on_screen := true      ## set by the generator; off-screen obstacles skip visuals + rendering
var host: Node = null      ## spawning LevelGenerator (droplet bursts), may be null in tests
var breakable := false     ## true: dash / fever smash() breaks it (jelly_wall)
var smashed := false       ## true after smash(): no more collisions, breakup animation
var dyn := false           ## subclass: true while fxp must be repainted every tick
var pivot := Vector2(360, 0)         ## visual centre for breathing / wobble (local, in mesh space)
var vis_shift := Vector2.ZERO        ## rigid translation of the whole visual (moving platforms, orbits)
var squish_axes := Vector2(1, 1)     ## which axes may scale (0 for full-width walls on x)
var breathe := 0.010                 ## breathing amplitude (scale fraction)
var lean_amt := 3.0                  ## px the art shies away from (solids) / leans toward (hazards) a blob

var _wob := 0.0
var _wob_v := 0.0
var _wob_dir := Vector2.ZERO
var _lean := Vector2.ZERO
var _lean_target := Vector2.ZERO
var _breath_ph := 0.0
var _smash_t := -1.0
var _debris: Array = []    ## [pos, vel, rot, spin, size, Color]
var _dyn_buf: RefCounted
var _fade := 1.0


func _init() -> void:
	vis = Part.new()
	vis.name = "Vis"
	vis.material = Art.world_material()
	add_child(vis)
	fxp = Part.new()
	fxp.name = "Fx"
	fxp.material = Art.world_material()
	add_child(fxp)
	_dyn_buf = MK.new()
	(fxp as Part).painter = _paint_fx


## Called by the generator before setup() (also when re-used from the pool).
func prepare(p_kind: String, p_seed: int, p_band_id: String, p_hint: String) -> void:
	kind = p_kind
	rseed = p_seed
	band_id = p_band_id
	band_hint = p_hint
	t = 0.0
	scroll_speed = 0.0
	solid_bounce = 0.35
	strength_mult = 1.0
	on_screen = true
	visible = true
	smashed = false
	dyn = false
	_smash_t = -1.0
	_debris.clear()
	_wob = 0.0
	_wob_v = 0.0
	_lean = Vector2.ZERO
	_lean_target = Vector2.ZERO
	_fade = 1.0
	vis_shift = Vector2.ZERO
	vis.modulate = Color.WHITE
	vis.visible = true
	_breath_ph = float(posmod(p_seed, 997)) * 0.37


func _on_setup() -> void:
	lf = clampf(difficulty / float(Tuning.MAX_LEVEL), 0.0, 1.0)
	dark = Art.is_dark(style)
	(vis as Part).mesh = null
	_build()
	vis.queue_redraw()
	for c in vis.get_children():
		(c as CanvasItem).queue_redraw()
	fxp.queue_redraw()
	_apply_vis_transform()


## Subclasses build their geometry / meshes here (set (vis as Part).mesh, create parts with make_part()).
func _build() -> void:
	pass


## A child visual part of `vis` (call once, e.g. `if arm == null: arm = make_part()`).
func make_part(behind: bool = false) -> Node2D:
	var p := Part.new()
	p.material = Art.world_material()
	p.show_behind_parent = behind
	vis.add_child(p)
	return p


func set_mesh(m: RefCounted) -> void:
	(vis as Part).mesh = m
	vis.queue_redraw()


func tick(dt: float) -> void:
	t += dt
	_on_tick(dt)
	if smashed:
		_smash_t += dt
		_update_debris(dt)
	if on_screen:
		_update_visual(dt)
		_animate(dt)
		if dyn or not _debris.is_empty():
			fxp.queue_redraw()


## Per on-screen tick: move parts with transforms here (no redraw needed).
func _animate(_dt: float) -> void:
	pass


## Dynamic overlay painter: write telegraphs etc. into `m` (local coords). Called only while dyn/debris.
func _paint_dyn(_m: RefCounted) -> void:
	pass


func _paint_fx(ci: CanvasItem) -> void:
	var m: RefCounted = _dyn_buf
	m.clear()
	if not smashed:
		_paint_dyn(m)
	_paint_debris(m)
	m.draw(ci)


func set_on_screen(v: bool) -> void:
	if v != on_screen:
		on_screen = v
		visible = v
		if v:
			_apply_vis_transform()
			fxp.queue_redraw()


## Per-frame list of live blobs (screen space), forwarded by the generator for reactive visuals.
func observe_blobs(blobs: Array) -> void:
	_lean_target = Vector2.ZERO
	if lean_amt <= 0.0 or smashed:
		return
	var c := to_global(pivot + vis_shift)
	for b in blobs:
		if b == null or not is_instance_valid(b) or b.dead:
			continue
		var d: Vector2 = c - (b.center as Vector2)
		var dist := d.length()
		var reach := 240.0
		if dist < reach and dist > 1.0:
			var k := 1.0 - dist / reach
			var dir := d / dist
			if hazard_kind:
				dir = -dir
			_lean_target += dir * lean_amt * k * k
	_lean_target = _lean_target.limit_length(lean_amt)


# --- reactions --------------------------------------------------------------------------------------------------

## Jelly wobble: the blob hit this obstacle at screen point p with strength s (~0..1.5).
func bump(p: Vector2, s: float) -> void:
	if smashed:
		return
	var k := clampf(s, 0.0, 1.6)
	_wob_v += k * 9.0
	var d := to_local(p) - pivot
	_wob_dir = d.normalized() if d.length_squared() > 1.0 else Vector2.UP


## Fever / dash smash at screen point p. Returns true if this obstacle broke (hazards and breakables).
func smash(p: Vector2) -> bool:
	if smashed or not (hazard_kind or breakable):
		return false
	smashed = true
	_smash_t = 0.0
	var lp := to_local(p)
	_spawn_debris(lp)
	_on_smash(lp)
	fxp.queue_redraw()
	return true


## Colour for smash FX (hazard colour for hazards, solid colour otherwise).
func get_smash_color() -> Color:
	return Art.hazard(style) if hazard_kind else Art.solid(style)


func _on_smash(_lp: Vector2) -> void:
	pass


## Collision after a smash (default: nothing).
func _register_smashed(_cw: CollisionWorld) -> void:
	pass


func register(cw: CollisionWorld) -> void:
	if smashed:
		_register_smashed(cw)
	else:
		_on_register(cw)


## Points (local) where debris originates; default: around the pivot.
func _debris_points() -> PackedVector2Array:
	var b := get_local_bounds()
	var pts := PackedVector2Array()
	var cen := pivot
	var ext := Vector2(minf(b.size.x, 300.0), minf(b.size.y, 160.0)) * 0.35
	for i in 6:
		var ang := TAU * float(i) / 6.0
		pts.append(cen + Vector2(cos(ang) * ext.x, sin(ang) * ext.y))
	return pts


func _spawn_debris(lp: Vector2) -> void:
	_debris.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = rseed ^ 0xdeb
	var cols := [get_smash_color(), get_smash_color().lightened(0.3), Art.solid(style), Art.warning(style)]
	var src := _debris_points()
	var n := 18 if Tuning.quality >= 1 else 10
	for i in n:
		var o: Vector2 = src[i % src.size()] if src.size() > 0 else lp
		var from := o.lerp(lp, 0.35) + Vector2(rng.randf_range(-14, 14), rng.randf_range(-14, 14))
		var dir := (from - lp).normalized() if from.distance_squared_to(lp) > 4.0 else Vector2.from_angle(rng.randf() * TAU)
		var sp := rng.randf_range(160.0, 520.0)
		_debris.append([from, dir * sp + Vector2(0, -rng.randf_range(40.0, 160.0)), rng.randf() * TAU,
			rng.randf_range(-12.0, 12.0), rng.randf_range(6.0, 15.0), cols[i % cols.size()]])


func _update_debris(dt: float) -> void:
	if _debris.is_empty():
		return
	if _smash_t > DEBRIS_TIME:
		_debris.clear()
		fxp.queue_redraw()
		return
	for d in _debris:
		var v: Vector2 = d[1]
		v.y += 900.0 * dt
		v *= 1.0 - 1.5 * dt
		d[1] = v
		d[0] = (d[0] as Vector2) + v * dt
		d[2] = float(d[2]) + float(d[3]) * dt
	# art pops: quick scale-up then fade
	_fade = clampf(1.0 - _smash_t / 0.18, 0.0, 1.0)
	vis.modulate.a = _fade
	vis.visible = _fade > 0.0


func _paint_debris(m: RefCounted) -> void:
	if _debris.is_empty():
		return
	var k := clampf(1.0 - _smash_t / DEBRIS_TIME, 0.0, 1.0)
	for d in _debris:
		var c: Color = d[5]
		Art.shard(m, d[0], float(d[4]) * (0.6 + 0.4 * k), d[2], Color(c, k))
	if _smash_t < 0.25:
		var f := _smash_t / 0.25
		var c2 := get_smash_color().lightened(0.5)
		var r := 30.0 + 120.0 * f
		var cen := pivot + vis_shift
		m.ring(cen, r * 0.8, r, Color(c2, 0.0), Color(c2, 0.6 * (1.0 - f)), 24)
		m.ring(cen, r, r * 1.1, Color(c2, 0.6 * (1.0 - f)), Color(c2, 0.0), 24)


# --- visual transform -------------------------------------------------------------------------------------------

func _update_visual(dt: float) -> void:
	# damped spring for the jelly wobble
	var acc := -260.0 * _wob - 9.0 * _wob_v
	_wob_v += acc * dt
	_wob += _wob_v * dt
	if absf(_wob) < 0.0005 and absf(_wob_v) < 0.005:
		_wob = 0.0
		_wob_v = 0.0
	_lean = _lean.lerp(_lean_target, 1.0 - exp(-dt * 6.0))
	_apply_vis_transform()


func _apply_vis_transform() -> void:
	var br := sin(t * 2.1 + _breath_ph) * breathe
	var w := clampf(_wob, -0.6, 0.6)
	var sx := 1.0 + (br * 0.6 + w * 0.08) * squish_axes.x
	var sy := 1.0 + (br - w * 0.08) * squish_axes.y
	if smashed:
		var pop := 1.0 + 0.25 * clampf(_smash_t / 0.18, 0.0, 1.0)
		sx *= pop
		sy *= pop
	var off := _lean + _wob_dir * w * 5.0
	off.x *= squish_axes.x
	vis.transform = Transform2D(Vector2(sx, 0.0), Vector2(0.0, sy), pivot + vis_shift + off - Vector2(sx * pivot.x, sy * pivot.y))


# --- collision helpers (local -> screen) -----------------------------------------------------------------------

func g(p: Vector2) -> Vector2:
	return to_global(p)


func vel(own: Vector2 = Vector2.ZERO) -> Vector2:
	return Vector2(own.x, own.y + scroll_speed)


## Chamfered (octagon) convex box in screen coords approximating a rounded rect.
func box_shape(r: Rect2, chamfer: float = 0.0) -> Dictionary:
	var pts := PackedVector2Array()
	var c := clampf(chamfer, 0.0, minf(r.size.x, r.size.y) * 0.45)
	if c < 0.5:
		pts = PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])
	else:
		pts = PackedVector2Array([
			Vector2(r.position.x + c, r.position.y), Vector2(r.end.x - c, r.position.y),
			Vector2(r.end.x, r.position.y + c), Vector2(r.end.x, r.end.y - c),
			Vector2(r.end.x - c, r.end.y), Vector2(r.position.x + c, r.end.y),
			Vector2(r.position.x, r.end.y - c), Vector2(r.position.x, r.position.y + c)])
	var xf := get_global_transform()
	return Geo.poly(xf * pts)


func poly_shape(local_pts: PackedVector2Array) -> Dictionary:
	return Geo.poly(get_global_transform() * local_pts)


func add_box_solid(cw: CollisionWorld, r: Rect2, chamfer: float = 0.0, own_vel: Vector2 = Vector2.ZERO) -> void:
	cw.add_solid(box_shape(r, chamfer), self, solid_bounce, vel(own_vel))


## Hazard strip covering the outer `depth` of a spike row (fair: tips are forgiving).
func spike_hazard_poly(pa: Vector2, pb: Vector2, nrm: Vector2, depth: float) -> Dictionary:
	return poly_shape(PackedVector2Array([pa, pb, pb + nrm * depth, pa + nrm * depth]))
