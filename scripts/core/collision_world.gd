class_name CollisionWorld
extends RefCounted
## Per-frame collision snapshot rebuilt by the game every physics frame.
## Every entry stores its shape (SCREEN coords, see Geo) and precomputed bounds "rect" for broadphase.

var bounds := Rect2(0, 0, 720, 1280)   ## playfield in screen coords; blobs are kept inside x-range and below top
var solids: Array = []      ## {"shape", "rect", "bounce": float, "vel": Vector2, "obstacle"}
var hazards: Array = []     ## {"shape", "rect", "obstacle"}
var bouncers: Array = []    ## {"shape", "rect", "impulse": Vector2, "obstacle"}
var safe_zones: Array = []  ## {"shape", "rect", "obstacle"}
var fields: Array = []      ## Obstacle instances implementing field_force(p: Vector2) -> Vector2


func clear() -> void:
	solids.clear()
	hazards.clear()
	bouncers.clear()
	safe_zones.clear()
	fields.clear()


## bounce: restitution 0..1.2; vel: velocity of the solid surface in screen space (px/s), including scroll.
func add_solid(shape: Dictionary, obstacle: Object = null, bounce: float = 0.35, vel: Vector2 = Vector2.ZERO) -> void:
	solids.append({"shape": shape, "rect": Geo.bounds(shape), "bounce": bounce, "vel": vel, "obstacle": obstacle})


func add_hazard(shape: Dictionary, obstacle: Object = null) -> void:
	hazards.append({"shape": shape, "rect": Geo.bounds(shape), "obstacle": obstacle})


func add_bouncer(shape: Dictionary, impulse: Vector2, obstacle: Object = null) -> void:
	bouncers.append({"shape": shape, "rect": Geo.bounds(shape), "impulse": impulse, "obstacle": obstacle})


func add_safe_zone(shape: Dictionary, obstacle: Object = null) -> void:
	safe_zones.append({"shape": shape, "rect": Geo.bounds(shape), "obstacle": obstacle})


func add_field(obstacle: Object) -> void:
	fields.append(obstacle)


## Sum of force-field accelerations (px/s^2) at p (e.g. magnets).
func field_force(p: Vector2) -> Vector2:
	var f := Vector2.ZERO
	for o in fields:
		if is_instance_valid(o):
			f += o.field_force(p)
	return f


func in_safe_zone(p: Vector2) -> bool:
	for z in safe_zones:
		if z.rect.has_point(p) and Geo.sdf(p, z.shape) < 0.0:
			return true
	return false


## Returns {} when no point is inside a hazard (shrunk by `margin` for fairness),
## otherwise {"obstacle": Object, "point": Vector2, "normal": Vector2}.
func hazard_query(pts: PackedVector2Array, margin: float = 4.0) -> Dictionary:
	for h in hazards:
		var r: Rect2 = h.rect
		for p in pts:
			if r.has_point(p) and Geo.sdf(p, h.shape) < -margin:
				return {"obstacle": h.obstacle, "point": p, "normal": Geo.normal(p, h.shape)}
	return {}


## Returns the first bouncer touched by circle (p, radius): {} or the entry dictionary.
func bouncer_query(p: Vector2, radius: float) -> Dictionary:
	for b in bouncers:
		if b.rect.grow(radius).has_point(p) and Geo.sdf(p, b.shape) < radius:
			return b
	return {}


## Nearest hazard to any of pts (for near-miss detection). Returns {} if none within max_dist,
## else {"dist": float (surface distance, >= 0), "obstacle": Object, "point": Vector2}.
func hazard_nearest(pts: PackedVector2Array, max_dist: float) -> Dictionary:
	var best := max_dist
	var out := {}
	for h in hazards:
		var r: Rect2 = h.rect.grow(max_dist)
		for p in pts:
			if not r.has_point(p):
				continue
			var d := Geo.sdf(p, h.shape)
			if d < best:
				best = d
				out = {"dist": maxf(d, 0.0), "obstacle": h.obstacle, "point": p}
	return out


## Obstacle owning the solid touched at p (within radius), or null. Used for environmental reactions (bump).
func solid_at(p: Vector2, radius: float) -> Object:
	for s in solids:
		if s.rect.grow(radius).has_point(p) and Geo.sdf(p, s.shape) < radius:
			return s.obstacle
	return null
