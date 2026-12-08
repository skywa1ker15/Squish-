extends Node2D
## Owns the player's Blob nodes (1 normally, 2 while split) and their control targets.
## States: "single" -> "presplit" (body bulges sideways) -> "split" (two halves, mirror / independent control)
## -> "merging" (halves pulled together) -> "single" (+ cooldown).
## Node stays at the origin (screen space). The game drives it: apply_input() then step() every physics frame.

signal split_spawned(pos: Vector2)    ## the two halves just separated
signal merged(pos: Vector2)           ## halves re-joined into one blob

const PRESPLIT_TIME := 0.11
const MERGE_MAX_TIME := 0.42
const SPLIT_IMPULSE := 540.0
const MIRROR_BLEND := 11.0            ## 1/s convergence of the follower target to the mirrored master
const SURPRISE_DIST := 120.0          ## hazard surface within this distance of the body => surprised
const LOOK_DIST := 280.0

var view := Vector2(Tuning.VIEW_W, Tuning.VIEW_H)
var top_y := Tuning.VIEW_H * Tuning.TOP_MARGIN_FRAC
var base_radius := Tuning.BLOB_RADIUS
var skin_id := "classic"
var eye_id := "classic"

var a: Blob                           ## main blob (left half while split)
var b: Blob                           ## right half (hidden while single)
var state := "single"
var split_left := 0.0                 ## seconds of split remaining
var cooldown := 0.0                   ## seconds before the next split is allowed
var squeezing := false
var targets: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]

var _t := 0.0
var _driving := false
var _mirror_right := false
var _face_base: Array[String] = ["", ""]
var _face_temp: Array[float] = [0.0, 0.0]
var _surprise_hold: Array[float] = [0.0, 0.0]


func _init() -> void:
	a = Blob.new()
	a.name = "BlobA"
	add_child(a)
	b = Blob.new()
	b.name = "BlobB"
	add_child(b)
	_hide_b()


func setup(pos: Vector2, radius: float, p_skin: String, p_eyes: String, p_view: Vector2) -> void:
	base_radius = radius
	skin_id = p_skin
	eye_id = p_eyes
	set_view(p_view)
	a.init_blob(pos, radius, skin_id, eye_id)
	targets[0] = pos
	state = "single"
	_hide_b()


func set_view(p_view: Vector2) -> void:
	view = p_view
	top_y = view.y * Tuning.TOP_MARGIN_FRAC


func half_radius() -> float:
	return base_radius * Tuning.SPLIT_RADIUS_FACTOR


func is_split() -> bool:
	return state == "split" or state == "merging"


func get_blobs() -> Array:
	if b.visible:
		return [a, b]
	return [a]


## Average centre of the active blobs.
func center() -> Vector2:
	if b.visible:
		return (a.center + b.center) * 0.5
	return a.center


func can_split() -> bool:
	return state == "single" and cooldown <= 0.0 and not a.dead


## Starts the split animation (caller checks and spends energy).
func begin_split() -> void:
	if not can_split():
		return
	state = "presplit"
	_t = 0.0
	split_left = Tuning.SPLIT_DURATION
	# bulge sideways: squash top & bottom
	a.poke(a.center + Vector2(0, -base_radius), 1.25)
	a.poke(a.center + Vector2(0, base_radius), 1.25)
	a.set_expression("determined", 0.0)
	_face_base[0] = "determined"


## Ends the split early (SPLIT tapped again, hit, timeout).
func request_merge() -> void:
	if state == "split":
		state = "merging"
		_t = 0.0
		var mid := (a.center + b.center) * 0.5
		targets[0] = mid
		targets[1] = mid
		var d := (b.center - a.center).normalized()
		a.apply_impulse(d * 260.0)
		b.apply_impulse(-d * 260.0)
	elif state == "presplit":
		state = "single"


## Immediately collapse into one blob at pos (respawn / restart).
func respawn_at(pos: Vector2) -> void:
	state = "single"
	_hide_b()
	a.init_blob(pos, base_radius, skin_id, eye_id)
	a.squeeze_input = squeezing
	a.play_spawn()
	targets[0] = pos
	_face_base = ["", ""]


func kill() -> void:
	a.play_death()
	if b.visible:
		b.play_death()
	state = "dead"


func set_squeeze(on: bool) -> void:
	squeezing = on
	a.squeeze_input = on
	if b.visible:
		b.squeeze_input = on


## mv: InputController.consume() result.
func apply_input(mv: Dictionary, dt: float) -> void:
	if state == "dead":
		return
	var active: bool = mv.active
	if mv.began:
		targets[0] = a.center
		if b.visible:
			targets[1] = b.center
	if state == "merging":
		_drive_all(true)
		return
	if not active:
		if _driving:
			_driving = false
			a.release()
			if b.visible:
				b.release()
		return
	_driving = true
	if state == "split":
		if mv.dual:
			targets[0] += mv.left
			targets[1] += mv.right
			# a lone "main" delta (e.g. keyboard while dual) moves both mirrored
			targets[0] += mv.main
			targets[1] += Vector2(-mv.main.x, mv.main.y)
		else:
			var m: Vector2 = mv.main
			_mirror_right = mv.master_right
			var mi := 1 if _mirror_right else 0
			var fo := 1 - mi
			targets[mi] += m
			_clamp_targets()
			var mirrored := Vector2(view.x - targets[mi].x, targets[mi].y)
			targets[fo] = targets[fo].lerp(mirrored, 1.0 - exp(-dt * MIRROR_BLEND))
	else:
		targets[0] += mv.main
	_clamp_targets()
	_drive_all(true)


func _drive_all(on: bool) -> void:
	if not on:
		return
	a.set_target(targets[0])
	if b.visible:
		b.set_target(targets[1])


func _clamp_targets() -> void:
	if state == "split" or state == "presplit":
		var r := half_radius()
		targets[0].x = clampf(targets[0].x, r * 0.85, view.x * 0.5 - r * 1.25)
		targets[1].x = clampf(targets[1].x, view.x * 0.5 + r * 1.25, view.x - r * 0.85)
		targets[0].y = clampf(targets[0].y, top_y + r, view.y - r * 1.4)
		targets[1].y = clampf(targets[1].y, top_y + r, view.y - r * 1.4)
	else:
		var r := base_radius
		targets[0].x = clampf(targets[0].x, r * 0.85, view.x - r * 0.85)
		targets[0].y = clampf(targets[0].y, top_y + r, view.y - r * 1.3)


## Advance the state machine and simulate the blobs against cw.
func step(dt: float, cw: CollisionWorld) -> void:
	_t += dt
	cooldown = maxf(0.0, cooldown - dt)
	match state:
		"presplit":
			if _t >= PRESPLIT_TIME:
				_do_split(cw)
		"split":
			split_left -= dt
			if split_left <= 0.0:
				request_merge()
		"merging":
			var d := a.center.distance_to(b.center)
			if d < (a.radius + b.radius) * 0.62 or _t >= MERGE_MAX_TIME:
				_do_merge(cw)
	a.step(dt, cw)
	if b.visible:
		b.step(dt, cw)


func _do_split(cw: CollisionWorld) -> void:
	var c := a.center
	var v := a.velocity
	var rh := half_radius()
	var off := rh * 0.62
	var pa := c + Vector2(-off, 0)
	var pb := c + Vector2(off, 0)
	# keep the halves out of solids if the blob was hugging a wall
	if _clearance(pa, cw) < rh * 0.6:
		pa = c
	if _clearance(pb, cw) < rh * 0.6:
		pb = c
	a.init_blob(pa, rh, skin_id, eye_id)
	b.init_blob(pb, rh, skin_id, eye_id)
	b.visible = true
	b.process_mode = Node.PROCESS_MODE_INHERIT
	a.blink_invuln = false
	b.blink_invuln = false
	a.squeeze_input = squeezing
	b.squeeze_input = squeezing
	a.apply_impulse(v * 0.6 + Vector2(-SPLIT_IMPULSE, -70.0))
	b.apply_impulse(v * 0.6 + Vector2(SPLIT_IMPULSE, -70.0))
	a.gulp(0.8)
	b.gulp(0.8)
	var s := clampf(absf(c.x - view.x * 0.5) + 80.0, 105.0, view.x * 0.5 - rh - 12.0)
	targets[0] = Vector2(view.x * 0.5 - s, c.y)
	targets[1] = Vector2(view.x * 0.5 + s, c.y)
	state = "split"
	_t = 0.0
	_clamp_targets()
	a.set_target(targets[0])
	b.set_target(targets[1])
	_face_base = ["", ""]
	split_spawned.emit(c)


func _do_merge(cw: CollisionWorld) -> void:
	var mid := (a.center + b.center) * 0.5
	var v := (a.velocity + b.velocity) * 0.5
	var pos := mid
	if _clearance(mid, cw) < base_radius * 0.75:
		# something sits between the halves: merge into the half with more room
		pos = a.center if _clearance(a.center, cw) >= _clearance(b.center, cw) else b.center
	var inv := a.blink_invuln or b.blink_invuln
	_hide_b()
	a.init_blob(pos, base_radius, skin_id, eye_id)
	a.apply_impulse(v * 0.4)
	a.squeeze_input = squeezing
	a.play_merge_wobble()
	a.blink_invuln = inv
	targets[0] = pos
	if _driving:
		a.set_target(pos)
	state = "single"
	cooldown = Tuning.SPLIT_COOLDOWN
	_face_base = ["", ""]
	merged.emit(pos)


func _hide_b() -> void:
	b.visible = false
	b.release()
	b.squeeze_input = false
	b.blink_invuln = false
	b.in_safe_zone = false
	b.process_mode = Node.PROCESS_MODE_DISABLED


## Distance from p to the nearest solid / hazard surface (large if none nearby).
func _clearance(p: Vector2, cw: CollisionWorld) -> float:
	var best := 9999.0
	if cw == null:
		return best
	for s in cw.solids:
		var r: Rect2 = s.rect
		if r.grow(200.0).has_point(p):
			best = minf(best, Geo.sdf(p, s.shape))
	for h in cw.hazards:
		var r2: Rect2 = h.rect
		if r2.grow(200.0).has_point(p):
			best = minf(best, Geo.sdf(p, h.shape))
	return best


# ------------------------------------------------------------------ faces

## Temporary expression on one blob (or all with blob = null) that base updates won't clobber.
func flash_expression(expr: String, duration: float, blob: Blob = null) -> void:
	var list := get_blobs()
	for i in list.size():
		var bl: Blob = list[i]
		if blob != null and bl != blob:
			continue
		bl.set_expression(expr, duration)
		_face_temp[i] = duration


## Base expressions + gaze. droplet_pts: idle droplet positions in SCREEN space.
## hz_dist / hz_pos (optional, per blob index): nearest hazard surface distance (minus radius) and its position,
## precomputed by the game's danger pass so the hazards aren't scanned twice per frame.
func update_faces(dt: float, cw: CollisionWorld, droplet_pts: PackedVector2Array, combo: int,
		hz_dist: Array[float] = [], hz_pos: Array[Vector2] = []) -> void:
	if state == "dead":
		return
	var list := get_blobs()
	for i in list.size():
		var bl: Blob = list[i]
		_face_temp[i] = maxf(0.0, _face_temp[i] - dt)
		# nearest hazard surface
		var hz_d := INF
		var hz_p := Vector2.ZERO
		if hz_dist.size() > i:
			hz_d = hz_dist[i]
			hz_p = hz_pos[i] if hz_pos.size() > i else bl.center
		elif cw != null:
			for h in cw.hazards:
				var r: Rect2 = h.rect
				if r.grow(SURPRISE_DIST + bl.radius).has_point(bl.center):
					var d := Geo.sdf(bl.center, h.shape) - bl.radius
					if d < hz_d:
						hz_d = d
						hz_p = Geo.bounds(h.shape).get_center()
		if hz_d < SURPRISE_DIST:
			_surprise_hold[i] = 0.35
		else:
			_surprise_hold[i] = maxf(0.0, _surprise_hold[i] - dt)
		var base := "idle"
		if squeezing:
			base = "squint"
		elif _surprise_hold[i] > 0.0:
			base = "surprised"
		elif is_split() or state == "presplit":
			base = "determined"
		elif combo >= 10:
			base = "excited"
		if base != _face_base[i] and _face_temp[i] <= 0.0:
			_face_base[i] = base
			bl.set_expression(base, 0.0)
		# gaze: hazard if scary, else nearest droplet, else auto (velocity)
		var look := Vector2.ZERO
		if hz_d < SURPRISE_DIST:
			look = (hz_p - bl.center).normalized()
		else:
			var best := LOOK_DIST * LOOK_DIST
			var bp := Vector2.ZERO
			for p in droplet_pts:
				var dd := p.distance_squared_to(bl.center)
				if dd < best and p.y < bl.center.y + bl.radius:
					best = dd
					bp = p
			if bp != Vector2.ZERO:
				look = (bp - bl.center).normalized()
		bl.look_dir = bl.look_dir.lerp(look, 1.0 - exp(-dt * 10.0)) if look != Vector2.ZERO else Vector2.ZERO


## Dash: carry the control target along the dash so the drive spring doesn't yank the blob back.
func dash_target(dir: Vector2, dist: float) -> void:
	if state != "single":
		return
	targets[0] = a.center + dir.normalized() * dist
	_clamp_targets()
	if _driving:
		a.set_target(targets[0])
