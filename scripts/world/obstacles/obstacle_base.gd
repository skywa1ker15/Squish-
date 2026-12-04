extends "res://scripts/world/obstacle.gd"
## Shared base for every concrete obstacle (owner: world agent). Adds two glow layers (behind / in front),
## theme-aware additive blending, pooling reset and collision helpers that convert local -> SCREEN coords.

const Art := preload("res://scripts/world/obstacle_art.gd")
const W := 720.0

var glow_back: Node2D
var glow_front: Node2D
var band_id := ""          ## pattern id that spawned this obstacle
var band_hint := ""        ## that pattern's hint ("squeeze" => narrow passages allowed)
var rseed := 0             ## per-obstacle deterministic seed (art variation)
var lf := 0.0              ## difficulty fraction 0..1
var dark := false          ## theme wants additive glows
var solid_bounce := 0.35   ## restitution for registered solids (modifier "bouncy" raises it)
var strength_mult := 1.0   ## generic hazard strength multiplier (e.g. magnet_storm)
var on_screen := true      ## set by the generator; off-screen obstacles skip redraw + rendering


func _init() -> void:
	glow_back = Node2D.new()
	glow_back.show_behind_parent = true
	add_child(glow_back)
	glow_back.draw.connect(_draw_glow_back)
	glow_front = Node2D.new()
	add_child(glow_front)
	glow_front.draw.connect(_draw_glow_front)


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


func _on_setup() -> void:
	lf = clampf(difficulty / float(Tuning.MAX_LEVEL), 0.0, 1.0)
	dark = Art.is_dark(style)
	var m := Art.glow_material(dark)
	glow_back.material = m
	glow_front.material = m
	_build()


## Subclasses build their geometry / skins here.
func _build() -> void:
	pass


func tick(dt: float) -> void:
	t += dt
	_on_tick(dt)
	if on_screen:
		queue_redraw()
		glow_back.queue_redraw()
		glow_front.queue_redraw()


func set_on_screen(v: bool) -> void:
	if v != on_screen:
		on_screen = v
		visible = v
		if v:
			queue_redraw()
			glow_back.queue_redraw()
			glow_front.queue_redraw()


## Per-frame list of live blobs (screen space), forwarded by the generator for reactive visuals.
func observe_blobs(_blobs: Array) -> void:
	pass


func _draw_glow_back() -> void:
	pass


func _draw_glow_front() -> void:
	pass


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
	for i in pts.size():
		pts[i] = to_global(pts[i])
	return Geo.poly(pts)


func poly_shape(local_pts: PackedVector2Array) -> Dictionary:
	var pts := local_pts.duplicate()
	for i in pts.size():
		pts[i] = to_global(pts[i])
	return Geo.poly(pts)


func add_box_solid(cw: CollisionWorld, r: Rect2, chamfer: float = 0.0, own_vel: Vector2 = Vector2.ZERO) -> void:
	cw.add_solid(box_shape(r, chamfer), self, solid_bounce, vel(own_vel))


## Hazard strip covering the outer `depth` of a spike row (fair: tips are forgiving).
func spike_hazard_poly(pa: Vector2, pb: Vector2, nrm: Vector2, depth: float) -> Dictionary:
	return poly_shape(PackedVector2Array([pa, pb, pb + nrm * depth, pa + nrm * depth]))
