class_name Blob
extends Node2D
## Soft-body jelly blob: simulation + rendering + face.
## Node stays at the origin of its parent (screen space); `points` are absolute screen coords.
##
## Simulation: `point_count` perimeter particles + one heavier centre particle.
##   - radial "shape" springs: vector springs from the centre particle to each point's rest offset
##     (rotated by a clamped shape-matching angle) -> elastic recovery, upright tendency
##   - edge springs between neighbours, area pressure (volume preservation)
##   - drive: spring-damper toward `target` on the whole body with extra pull on the front-facing points
##     (stretch toward motion, squash on braking), back points lag (secondary wobble)
##   - substepped semi-implicit Euler, collisions are position projections with restitution/friction.
## Rendering: Blob draws shadow / aura; child "Body" draws the Catmull-Rom smoothed jelly mesh with
## jelly.gdshader; child "Face" (unshaded) draws the outline, face and shield.

const Art := preload("res://scripts/blob/blob_art.gd")
const FaceScript := preload("res://scripts/blob/blob_face.gd")
const JellyShader := preload("res://assets/shaders/jelly.gdshader")

signal impact(strength: float, pos: Vector2, normal: Vector2)  ## notable collision (speed px/s) for sfx/fx
signal death_finished                                         ## after play_death() animation

const PATTERNS := ["solid", "gradient", "stripes", "dots", "stars", "swirl", "galaxy", "rainbow", "marble",
	"checker", "hearts", "lava", "glitter"]
const EXPRESSIONS := ["idle", "happy", "excited", "squint", "surprised", "hurt", "dizzy", "sleepy", "determined"]

# --- simulation constants (per unit mass, px & seconds) ---
const K_SHAPE := 620.0          ## radial vector spring stiffness
const C_SHAPE := 6.5            ## radial spring damping
const K_EDGE := 520.0           ## perimeter edge springs
const C_EDGE := 4.0
const K_PRESSURE := 820.0       ## area pressure
const K_BEND := 260.0           ## bending (Laplacian) stiffness: smooth silhouette, no ragged ripples
const C_BEND := 9.0             ## Laplacian velocity damping: kills high-frequency modes, keeps the big wobble
const CENTER_MASS := 3.0        ## centre particle mass (perimeter points have mass 1)
const K_DRIVE := 250.0          ## driven: target spring
const C_DRIVE := 23.0           ## driven: damping on body velocity
const FRONT_PULL := 0.5         ## extra drive weight on the points facing the target
const BACK_PULL := 0.32         ## reduced drive weight on the trailing points
const MAX_DRIVE_ACC := 14000.0
const DRAG_RELEASED := 1.6      ## released body drag (1/s)
const REL_DAMP := 1.4           ## damping of internal relative motion (1/s)
const MAX_ROT := 0.34           ## max shape rotation (rad)
const POINT_RADIUS := 2.5
const FRICTION := 0.16
const WALL_BOUNCE := 0.6
const IMPACT_MIN := 220.0
const IMPACT_COOLDOWN := 0.08
const SUBDIV := 3               ## Catmull-Rom subdivisions per perimeter segment
const DEATH_TIME := 0.7

var radius := Tuning.BLOB_RADIUS          ## rest radius
var skin_id := "classic"
var eye_id := "classic"
var points := PackedVector2Array()        ## perimeter, screen coords
var center := Vector2.ZERO                ## centroid (screen)
var velocity := Vector2.ZERO              ## average velocity px/s
var target := Vector2.ZERO                ## control target (screen)
var driven := false                       ## true while a finger drives it
var squeeze_input := false                ## desired squeeze state
var squeeze := 0.0                        ## smoothed 0..1
var expression := "idle"                  ## idle|happy|excited|squint|surprised|hurt|dizzy|sleepy|determined
var blink_invuln := false                 ## renderer flickers while true
var look_dir := Vector2.ZERO              ## pupils direction override (ZERO = auto from velocity)
var in_safe_zone := false                 ## renderer adds a soft shield glow
var dead := false

# --- extra public configuration ---
var point_count := Tuning.BLOB_POINTS     ## set before init_blob() (previews use fewer points)
var substeps := 0                         ## 0 = automatic (3 at 60 fps); >0 = cheaper minimum (sub-dt kept <= 1/115 s)
var top_margin_frac := Tuning.TOP_MARGIN_FRAC
var draw_shadow := true
var skin_data: Dictionary = {}            ## explicit skin override (see set_skin_data)
var squeeze_pop := true                   ## small upward elastic pop when squeeze is released
var floor_y := INF                        ## optional cheap floor plane (screen y), used by previews
var subdiv := SUBDIV                      ## Catmull-Rom subdivisions per segment (set before init_blob)

# --- simulation state ---
var _vel := PackedVector2Array()
var _acc := PackedVector2Array()
var _ext := PackedVector2Array()          ## per-point field acceleration (per step)
var _ghost := PackedFloat32Array()        ## >0: point ignores solids (snag release), seconds left
var _dirs := PackedVector2Array()         ## unit rest directions
var _unit := PackedVector2Array()         ## unit rest shape (slightly "mochi": wider, flatter bottom)
var _rest := PackedVector2Array()         ## current rest offsets
var _cpos := Vector2.ZERO
var _cvel := Vector2.ZERO
var _cext := Vector2.ZERO
var _rot := 0.0
var _target_area := 1.0
var _sim_time := 0.0
var _bounds := Rect2(0, 0, 720, 1280)
var _top_y := 0.0
var _near: Array = []
var _bouncer_key := ""
var _impact_cd := 0.0
var _hit_speed := 0.0
var _hit_pos := Vector2.ZERO
var _hit_nrm := Vector2.UP
var _solids_off := false
var _cp := Vector2.ZERO
var _cv := Vector2.ZERO
var _was_squeezing := false
var _spawn_t := -1.0
var _death_t := -1.0
var _death_emitted := false
var _last_good := Vector2.ZERO
var _last_step_ms := 0
var _idle_cw: CollisionWorld = null

# --- presentation state ---
var _base_expr := "idle"
var _expr_timer := 0.0
var _flash := 0.0
var _shield := 0.0
var _anim_time := 0.0
var _render_alpha := 1.0
var _time_offset := 0.0
var _base_col := Color("ff7eb6")
var _sec_col := Color("ffd1e6")
var _glow := 0.0
var _outline_col := Color("a8346a")
var _mat: ShaderMaterial
var _body: Node2D
var _face: FaceScript

# --- render mesh ---
var _outline := PackedVector2Array()      ## smoothed outline, local coords
var _mesh_pts := PackedVector2Array()
var _mesh_uvs := PackedVector2Array()
var _mesh_cols := PackedColorArray()
var _mesh_idx := PackedInt32Array()
var _outline_uv := PackedVector2Array()
var _cr_w := PackedFloat32Array()         ## Catmull-Rom weights, 4 per subdivision
var _soft_pts := PackedVector2Array()
var _soft_cols := PackedColorArray()
var _soft_idx := PackedInt32Array()
var _soft_n := -1


func _init() -> void:
	_time_offset = randf() * 100.0
	_mat = ShaderMaterial.new()
	_mat.shader = JellyShader
	_body = Node2D.new()
	_body.name = "Body"
	_body.material = _mat
	_body.draw.connect(_draw_body)
	add_child(_body)
	_face = FaceScript.new()
	_face.name = "Face"
	add_child(_face)
	_alloc()
	_apply_skin()
	teleport(Vector2.ZERO)


func _ready() -> void:
	_apply_skin()


func init_blob(pos: Vector2, p_radius: float, p_skin: String, p_eyes: String) -> void:
	radius = maxf(p_radius, 4.0)
	skin_id = p_skin
	eye_id = p_eyes
	skin_data = {}
	dead = false
	_death_t = -1.0
	_death_emitted = false
	_spawn_t = -1.0
	squeeze = 0.0
	squeeze_input = false
	_alloc()
	_apply_skin()
	teleport(pos)


func set_skin(p_skin: String, p_eyes: String) -> void:
	skin_id = p_skin
	eye_id = p_eyes
	skin_data = {}
	_apply_skin()


## Explicit skin dictionary (keys: base, secondary, pattern, gloss, translucency, glow) — overrides GameData.
func set_skin_data(d: Dictionary) -> void:
	skin_data = d.duplicate()
	_apply_skin()


func set_eyes(p_eyes: String) -> void:
	eye_id = p_eyes
	_face.eye_style = p_eyes


func get_base_color() -> Color:
	return _base_col


func get_secondary_color() -> Color:
	return _sec_col


func set_target(p: Vector2) -> void:
	target = p
	driven = true


func release() -> void:
	driven = false


# ---------------------------------------------------------------- simulation

func _alloc() -> void:
	var n := maxi(point_count, 6)
	point_count = n
	points.resize(n)
	_vel.resize(n)
	_acc.resize(n)
	_ext.resize(n)
	_ghost.resize(n)
	_ghost.fill(0.0)
	_dirs.resize(n)
	_unit.resize(n)
	_rest.resize(n)
	for i in n:
		var a := -PI * 0.5 + TAU * float(i) / float(n)
		var d := Vector2(cos(a), sin(a))
		_dirs[i] = d
		var low := maxf(d.y, 0.0)
		_unit[i] = Vector2(d.x * (1.04 + 0.05 * low), d.y * (0.97 - 0.08 * low))
		_ext[i] = Vector2.ZERO
	_build_mesh_topology()
	_update_rest(0.0)


## Simulate dt seconds (internally substepped) against cw.solids / cw.bouncers / cw.fields / cw.bounds.
func step(dt: float, cw: CollisionWorld) -> void:
	if dt <= 0.0:
		return
	dt = minf(dt, 1.0 / 20.0)
	_last_step_ms = Time.get_ticks_msec()
	_sim_time += dt
	if _spawn_t >= 0.0:
		_spawn_t += dt
		if _spawn_t > 1.5:
			_spawn_t = -1.0
	if _death_t >= 0.0:
		_death_t += dt
	_impact_cd = maxf(0.0, _impact_cd - dt)
	_update_rest(dt)

	if cw != null:
		_bounds = cw.bounds
	_top_y = _bounds.position.y + _bounds.size.y * top_margin_frac
	_gather(cw, dt)

	# substep size is kept <= ~1/115 s whatever the frame rate (stability), `substeps` is a minimum
	var n := clampi(ceili(dt * 180.0 - 0.01), 2, 6)
	if substeps > 0:
		n = clampi(ceili(dt * 115.0 - 0.01), substeps, 6)
	var h := dt / float(n)
	_hit_speed = 0.0
	for s in n:
		_substep(h)

	_post_step(cw)


func _update_rest(dt: float) -> void:
	var tgt := 1.0 if (squeeze_input and not dead) else 0.0
	var prev := squeeze
	if dt > 0.0:
		squeeze += (tgt - squeeze) * (1.0 - exp(-dt * 12.0))
		if absf(squeeze - tgt) < 0.003:
			squeeze = tgt
	if dt > 0.0 and _was_squeezing and not squeeze_input and prev > 0.45 and squeeze_pop and not dead:
		apply_impulse(Vector2(0, -150.0 * prev))
		_radial_kick(60.0 * prev)
	_was_squeezing = squeeze_input
	var s := squeeze * squeeze * (3.0 - 2.0 * squeeze)
	var sx := lerpf(1.0, Tuning.SQUEEZE_X, s)
	var sy := lerpf(1.0, Tuning.SQUEEZE_Y, s)
	var br := 0.0 if dead else sin(_sim_time * 2.3) * 0.022 * (1.0 - s)
	var an := _anim_factors()
	sx *= (1.0 + br) * an.x * an.y
	sy *= (1.0 - br * 0.8) * an.x * an.z
	var n := point_count
	var area := 0.0
	for i in n:
		var d := _dirs[i].lerp(_unit[i], 1.0 - s)
		_rest[i] = Vector2(d.x * radius * sx, d.y * radius * sy)
	for i in n:
		var p := _rest[i]
		var q := _rest[(i + 1) % n]
		area += p.x * q.y - q.x * p.y
	_target_area = maxf(area * 0.5, 1.0)


## (scale, x-stretch, y-stretch) from the spawn / death animations.
func _anim_factors() -> Vector3:
	var sc := 1.0
	var ax := 1.0
	var ay := 1.0
	if _spawn_t >= 0.0:
		var t := _spawn_t
		sc = 1.0 - 0.8 * exp(-7.0 * t) * cos(12.5 * t)
		var w := 0.2 * exp(-5.0 * t) * sin(15.0 * t)
		ax = 1.0 + w
		ay = 1.0 - w
	if _death_t >= 0.0:
		var t2 := _death_t
		if t2 < 0.4:
			var k := t2 / 0.4
			sc *= 1.0 + 0.34 * (1.0 - pow(1.0 - k, 3.0))
			var w2 := 0.07 * sin(t2 * 38.0) * k
			ax *= 1.0 + w2
			ay *= 1.0 - w2
		else:
			var k2 := clampf((t2 - 0.4) / (DEATH_TIME - 0.4), 0.0, 1.0)
			sc *= 1.34 * maxf(1.0 - k2 * k2 * 1.05, 0.02)
			ax *= 1.0 + 0.25 * k2
			ay *= 1.0 - 0.3 * k2
	return Vector3(sc, ax, ay)


func _gather(cw: CollisionWorld, dt: float) -> void:
	_near.clear()
	var n := point_count
	for i in n:
		_ext[i] = Vector2.ZERO
	_cext = Vector2.ZERO
	if cw == null:
		return
	var mn := points[0]
	var mx := points[0]
	for i in n:
		mn = mn.min(points[i])
		mx = mx.max(points[i])
	var box := Rect2(mn, mx - mn).grow(velocity.length() * dt + radius * 0.6 + 12.0)
	for s in cw.solids:
		var r: Rect2 = s.rect
		if r.intersects(box):
			_near.append(s)
	if not cw.fields.is_empty():
		for i in n:
			_ext[i] = cw.field_force(points[i])
		_cext = cw.field_force(_cpos)


func _substep(h: float) -> void:
	var n := point_count
	var pts := points
	var vel := _vel
	var acc := _acc
	var rest := _rest
	var fn := float(n)

	# one pre-pass: centroid, mean velocity, shape-matching rotation sums, polygon area
	var c := Vector2.ZERO
	var va := Vector2.ZERO
	var num := 0.0
	var den := 0.0
	var area := 0.0
	var prev := pts[n - 1]
	for i in n:
		var p := pts[i]
		c += p
		va += vel[i]
		var d := p - _cpos
		var r := rest[i]
		num += r.x * d.y - r.y * d.x
		den += r.x * d.x + r.y * d.y
		area += prev.x * p.y - p.x * prev.y
		prev = p
	c /= fn
	va /= fn
	area *= 0.5
	# clamped rotation with a gentle upright pull
	_rot = clampf(atan2(num, den), -MAX_ROT, MAX_ROT) * 0.82
	var cs := cos(_rot)
	var sn := sin(_rot)
	var tense := squeeze * squeeze
	var k_shape := K_SHAPE * (1.0 + 1.2 * tense)
	var c_shape := C_SHAPE * (1.0 + 0.8 * tense)
	var deform := 1.0 - 0.65 * tense
	var press := K_PRESSURE * clampf((_target_area - area) / _target_area, -0.5, 1.2)

	var cacc := Vector2.ZERO
	for i in n:
		acc[i] = _ext[i]
	for i in n:
		var p := pts[i]
		var v := vel[i]
		var r := rest[i]
		var goal := _cpos + Vector2(r.x * cs - r.y * sn, r.x * sn + r.y * cs)
		var f := (goal - p) * k_shape + (_cvel - v) * c_shape
		cacc -= f
		var j := (i + 1) % n
		var im := (i - 1 + n) % n
		f += (pts[im] + pts[j] - p * 2.0 - (rest[im] + rest[j] - r * 2.0)) * K_BEND + (vel[im] + vel[j] - v * 2.0) * C_BEND
		acc[i] += f
		var e := pts[j] - p
		var el := e.length()
		if el > 0.0001:
			var ed := e / el
			var rl := (rest[j] - r).length()
			var fs := (el - rl) * K_EDGE + (vel[j] - v).dot(ed) * C_EDGE
			acc[i] += ed * fs
			acc[j] -= ed * fs
		var pf := Vector2(e.y, -e.x) * (press * 0.5)
		acc[i] += pf
		acc[j] += pf
	cacc = cacc / CENTER_MASS + _cext

	if driven and not dead:
		var to_t := target - c
		var dist := to_t.length()
		var ba := to_t * K_DRIVE - va * C_DRIVE
		var bl := ba.length()
		if bl > MAX_DRIVE_ACC:
			ba *= MAX_DRIVE_ACC / bl
		cacc += ba
		var dir_t := to_t / dist if dist > 0.5 else Vector2.ZERO
		var amt := clampf(dist / (radius * 1.1), 0.0, 1.0) * deform
		# braking: front-facing w.r.t. the velocity also gets extra (squash on stops)
		var dir_b := Vector2.ZERO
		var vl := va.length()
		if vl > 30.0 and ba.dot(va) < 0.0:
			dir_b = va / vl
		var bamt := clampf(vl / 1100.0, 0.0, 1.0) * (1.0 - amt) * deform
		for i in n:
			var dp := pts[i] - c
			var dl := dp.length()
			var w := 1.0
			if dl > 0.001:
				dp /= dl
				var k := dp.dot(dir_t)
				w += (FRONT_PULL * maxf(k, 0.0) - BACK_PULL * maxf(-k, 0.0)) * amt
				var kb := dp.dot(dir_b)
				w += 0.28 * maxf(kb, 0.0) * bamt
			acc[i] += ba * w

	var drag := exp(-DRAG_RELEASED * h) if (not driven or dead) else 1.0
	var rel := exp(-REL_DAMP * h)
	var vmax := Tuning.MAX_BLOB_SPEED
	for i in n:
		var v2 := vel[i] + acc[i] * h
		v2 = va + (v2 - va) * rel
		v2 *= drag
		var sp := v2.length()
		if sp > vmax:
			v2 *= vmax / sp
		var p2 := pts[i] + v2 * h
		# snag release: a point caught on the far side of a thin solid tears free and snaps back
		var rl2 := rest[i].length_squared()
		if p2.distance_squared_to(_cpos) > rl2 * 2.9:
			_ghost[i] = 0.12
		if _ghost[i] > 0.0:
			_ghost[i] -= h
			_solids_off = true
		_collide(p2, v2, POINT_RADIUS)
		_solids_off = false
		pts[i] = _cp
		vel[i] = _cv
	_cvel = (_cvel + cacc * h) * drag
	var csp := _cvel.length()
	if csp > vmax:
		_cvel *= vmax / csp
	_collide(_cpos + _cvel * h, _cvel, 0.0)
	_cpos = _cp
	_cvel = _cv
	points = pts
	_vel = vel
	_acc = acc


## Resolves one particle against nearby solids and the playfield bounds. Result in _cp / _cv.
func _collide(p: Vector2, v: Vector2, pr: float) -> void:
	if not _solids_off:
		for s in _near:
			var rect: Rect2 = s.rect
			if p.x < rect.position.x - pr or p.y < rect.position.y - pr or p.x > rect.end.x + pr or p.y > rect.end.y + pr:
				continue
			var shape: Dictionary = s.shape
			var d := Geo.sdf(p, shape)
			if d < pr:
				var nrm := Geo.normal(p, shape)
				p += nrm * (pr - d)
				var sv: Vector2 = s.vel
				var rv := v - sv
				var vn := rv.dot(nrm)
				if vn < 0.0:
					if -vn > _hit_speed:
						_hit_speed = -vn
						_hit_pos = p
						_hit_nrm = nrm
					var vt := rv - nrm * vn
					var b: float = s.bounce
					rv = vt * (1.0 - FRICTION) - nrm * (vn * b * 0.85)
					v = sv + rv
	var left := _bounds.position.x + pr
	var right := _bounds.end.x - pr
	if p.x < left:
		p.x = left
		if v.x < 0.0:
			_wall_hit(-v.x, p, Vector2.RIGHT)
			v.x = -v.x * WALL_BOUNCE
			v.y *= 1.0 - FRICTION * 0.5
	elif p.x > right:
		p.x = right
		if v.x > 0.0:
			_wall_hit(v.x, p, Vector2.LEFT)
			v.x = -v.x * WALL_BOUNCE
			v.y *= 1.0 - FRICTION * 0.5
	if p.y > floor_y - pr:
		p.y = floor_y - pr
		if v.y > 0.0:
			_wall_hit(v.y, p, Vector2.UP)
			v.y = -v.y * 0.3
			v.x *= 1.0 - FRICTION
	var top := _top_y + pr
	if p.y < top:
		p.y = top
		if v.y < 0.0:
			_wall_hit(-v.y, p, Vector2.DOWN)
			v.y = -v.y * 0.3
	_cp = p
	_cv = v


func _wall_hit(speed: float, p: Vector2, nrm: Vector2) -> void:
	if speed > _hit_speed:
		_hit_speed = speed
		_hit_pos = p
		_hit_nrm = nrm


func _post_step(cw: CollisionWorld) -> void:
	var n := point_count
	var c := Vector2.ZERO
	var va := Vector2.ZERO
	var far := 0.0
	for i in n:
		c += points[i]
		va += _vel[i]
	c /= float(n)
	va /= float(n)
	for i in n:
		far = maxf(far, points[i].distance_squared_to(c))
	# safety: NaN / exploded / inverted shape -> rebuild around the last good centre
	if not c.is_finite() or not va.is_finite() or not _cpos.is_finite():
		_reform(_last_good, Vector2.ZERO)
		return
	if far > pow(radius * 3.6, 2.0) or get_area() < _target_area * 0.05:
		_reform(c, va)
		return
	center = c
	velocity = va
	_last_good = c

	# bouncers: one impulse per contact
	if cw != null and not cw.bouncers.is_empty() and not dead:
		var hit := cw.bouncer_query(center, radius * 0.9)
		if hit.is_empty():
			_bouncer_key = ""
		else:
			var key := str(hit.obstacle.get_instance_id()) if hit.obstacle != null else str(hit.rect)
			if key != _bouncer_key:
				_bouncer_key = key
				var imp: Vector2 = hit.impulse
				var il := imp.length()
				if il > 0.001:
					var dir := imp / il
					for i in n:
						var v := _vel[i]
						v -= dir * minf(0.0, v.dot(dir))
						var lead := clampf(-(points[i] - center).normalized().dot(dir), 0.0, 1.0)
						_vel[i] = v + imp * (1.0 + 0.22 * lead)
					_cvel -= dir * minf(0.0, _cvel.dot(dir))
					_cvel += imp
					velocity = imp
					impact.emit(il, center - dir * radius, dir)
					_impact_cd = IMPACT_COOLDOWN
					if _expr_timer <= 0.0:
						set_expression("excited", 0.5)
	else:
		_bouncer_key = ""

	if _hit_speed > IMPACT_MIN and _impact_cd <= 0.0:
		impact.emit(_hit_speed, _hit_pos, _hit_nrm)
		_impact_cd = IMPACT_COOLDOWN
		if _hit_speed > 750.0 and _expr_timer <= 0.0 and not dead:
			set_expression("squint", 0.22)

	if dead and _death_t >= DEATH_TIME and not _death_emitted:
		_death_emitted = true
		death_finished.emit()


func _reform(c: Vector2, v: Vector2) -> void:
	if not c.is_finite():
		c = target if target.is_finite() else Vector2.ZERO
	if not v.is_finite():
		v = Vector2.ZERO
	_update_rest(0.0)
	for i in point_count:
		points[i] = c + _rest[i]
		_vel[i] = v
	_cpos = c
	_cvel = v
	_rot = 0.0
	center = c
	velocity = v
	_last_good = c


func teleport(p: Vector2) -> void:
	_update_rest(0.0)
	for i in point_count:
		points[i] = p + _rest[i]
		_vel[i] = Vector2.ZERO
		_ghost[i] = 0.0
	_cpos = p
	_cvel = Vector2.ZERO
	_rot = 0.0
	center = p
	target = p
	velocity = Vector2.ZERO
	_last_good = p
	_bouncer_key = ""


func apply_impulse(v: Vector2) -> void:
	if not v.is_finite():
		return
	for i in point_count:
		_vel[i] += v
	_cvel += v
	velocity += v


## Radial bulge (gulp when absorbing a droplet). strength ~1.
func gulp(strength: float = 1.0) -> void:
	_radial_kick(150.0 * clampf(strength, 0.0, 3.0) * radius / Tuning.BLOB_RADIUS)


func _radial_kick(speed: float) -> void:
	for i in point_count:
		_vel[i] += (points[i] - center).normalized() * speed


## Poke the body at a point (screen coords): nearby points are pushed inward, the rest bulges.
func poke(at: Vector2, strength: float = 1.0) -> void:
	for i in point_count:
		var d := points[i] - at
		var k := clampf(1.0 - d.length() / (radius * 1.6), 0.0, 1.0)
		var out := (points[i] - center).normalized()
		_vel[i] += out * (-420.0 * k + 60.0 * (1.0 - k)) * strength


func get_area() -> float:
	var n := point_count
	var a := 0.0
	for i in n:
		var p := points[i]
		var q := points[(i + 1) % n]
		a += p.x * q.y - q.x * p.y
	return absf(a) * 0.5


func get_rest_area() -> float:
	return PI * radius * radius


## Current area / current target area (1 = relaxed, < CRUSH_RATIO = crushed).
func compression() -> float:
	return get_area() / _target_area


func get_width() -> float:
	var mn := INF
	var mx := -INF
	for p in points:
		mn = minf(mn, p.x)
		mx = maxf(mx, p.x)
	return mx - mn


func get_height() -> float:
	var mn := INF
	var mx := -INF
	for p in points:
		mn = minf(mn, p.y)
		mx = maxf(mx, p.y)
	return mx - mn


## duration > 0: temporary expression, then back to the base one. duration <= 0: becomes the base expression.
func set_expression(expr: String, duration: float = 0.6) -> void:
	if dead and expr != "dizzy":
		return
	if duration > 0.0:
		_expr_timer = duration
	else:
		_base_expr = expr
		_expr_timer = 0.0
	expression = expr
	if expr == "hurt":
		_flash = 1.0
		_radial_kick(-90.0)


func play_spawn() -> void:
	dead = false
	_death_t = -1.0
	_death_emitted = false
	_render_alpha = 1.0
	_spawn_t = 0.0
	var c := center
	_update_rest(0.0)
	for i in point_count:
		points[i] = c + _rest[i]
		_vel[i] = Vector2.ZERO
	_cpos = c
	_cvel = Vector2.ZERO
	set_expression("happy", 0.8)
	_face.blink_now()


func play_merge_wobble() -> void:
	for i in point_count:
		var d := _dirs[i]
		_vel[i] += Vector2(d.x * 260.0, -d.y * 200.0) * radius / Tuning.BLOB_RADIUS
	set_expression("happy", 0.7)


func play_death() -> void:
	if dead and _death_t >= 0.0:
		return
	dead = true
	driven = false
	squeeze_input = false
	_death_t = 0.0
	_death_emitted = false
	_flash = 0.6
	expression = "dizzy"
	_expr_timer = 0.0


# ---------------------------------------------------------------- presentation

func _apply_skin() -> void:
	var d: Dictionary = skin_data
	if d.is_empty():
		d = _fetch_skin(skin_id)
	_base_col = _to_color(d.get("base", Color("ff7eb6")), Color("ff7eb6"))
	_sec_col = _to_color(d.get("secondary", Color("ffd1e6")), Color("ffd1e6"))
	var pat := str(d.get("pattern", "solid"))
	var pat_i := PATTERNS.find(pat)
	_glow = clampf(float(d.get("glow", 0.0)), 0.0, 1.0)
	_mat.set_shader_parameter("base_color", _base_col)
	_mat.set_shader_parameter("secondary_color", _sec_col)
	_mat.set_shader_parameter("pattern", maxi(pat_i, 0))
	_mat.set_shader_parameter("gloss", clampf(float(d.get("gloss", 0.8)), 0.0, 1.0))
	_mat.set_shader_parameter("translucency", clampf(float(d.get("translucency", 0.25)), 0.0, 1.0))
	_mat.set_shader_parameter("time_offset", _time_offset)
	# outline: a deep, saturated version of the body colour (dark skins get a lifted rim instead)
	var lum := _base_col.get_luminance()
	if lum < 0.22:
		_outline_col = _base_col.lerp(_sec_col, 0.45).darkened(0.35)
	elif _base_col.s < 0.18:
		var tint := _sec_col if _sec_col.s > 0.18 else Color("9b7fe0")
		_outline_col = Color.from_hsv(tint.h, clampf(tint.s * 0.8 + 0.2, 0.35, 0.7), 0.55)
	else:
		_outline_col = Art.shade(_base_col, -0.42)
	_outline_col.a = 0.95
	_face.eye_style = eye_id
	_face.outline_color = _outline_col
	_face.body_color = _base_col


func _fetch_skin(id: String) -> Dictionary:
	var ml := Engine.get_main_loop()
	if ml is SceneTree:
		var gd := (ml as SceneTree).root.get_node_or_null("GameData")
		if gd != null and gd.has_method("get_item"):
			var it = gd.get_item("skin", id)
			if it is Dictionary:
				return it
	return {}


static func _to_color(v, fallback: Color) -> Color:
	if v is Color:
		return v
	if v is String and Color.html_is_valid(v):
		return Color(v)
	return fallback


func _process(delta: float) -> void:
	_anim_time += delta
	if dead and Time.get_ticks_msec() - _last_step_ms > 60:
		if _idle_cw == null:
			_idle_cw = CollisionWorld.new()
		_idle_cw.bounds = _bounds
		step(minf(delta, 1.0 / 30.0), _idle_cw)
	if _expr_timer > 0.0:
		_expr_timer -= delta
		if _expr_timer <= 0.0:
			_expr_timer = 0.0
			expression = _base_expr
	_flash = maxf(0.0, _flash - delta * 5.0)
	_shield = move_toward(_shield, 1.0 if (in_safe_zone and not dead) else 0.0, delta * 4.0)

	var a := 1.0
	if dead and _death_t >= 0.0:
		a = 1.0 if _death_t < DEATH_TIME - 0.05 else 0.0
	_render_alpha = a
	var flick := 1.0
	if blink_invuln and not dead:
		flick = 0.3 if fmod(_anim_time, 0.16) < 0.07 else 1.0
	_mat.set_shader_parameter("flash", _flash * 0.85)
	_mat.set_shader_parameter("shield", _shield)
	_mat.set_shader_parameter("alpha_mul", a)
	_body.modulate.a = flick
	_face.modulate.a = flick * a
	self_modulate.a = flick * a

	_face.tick(delta, self)
	queue_redraw()
	_body.queue_redraw()
	_face.queue_redraw()


func get_display_expression() -> String:
	if dead:
		return "dizzy"
	if expression == "idle" and squeeze > 0.45:
		return "squint"
	return expression


func _build_mesh_topology() -> void:
	var n := point_count
	var m := n * subdiv
	_outline.resize(m)
	_outline_uv.resize(m)
	_mesh_pts.resize(2 * m + 1)
	_mesh_uvs.resize(2 * m + 1)
	_mesh_cols.resize(2 * m + 1)
	_mesh_cols.fill(Color.WHITE)
	_cr_w.resize(subdiv * 4)
	for k in subdiv:
		var t := float(k) / float(subdiv)
		var t2 := t * t
		var t3 := t2 * t
		_cr_w[k * 4 + 0] = 0.5 * (-t + 2.0 * t2 - t3)
		_cr_w[k * 4 + 1] = 0.5 * (2.0 - 5.0 * t2 + 3.0 * t3)
		_cr_w[k * 4 + 2] = 0.5 * (t + 4.0 * t2 - 3.0 * t3)
		_cr_w[k * 4 + 3] = 0.5 * (-t2 + t3)
	for i in m:
		var a := -PI * 0.5 + TAU * float(i) / float(m)
		var uv := Vector2(0.5, 0.5) + Vector2(cos(a), sin(a)) * 0.5
		_outline_uv[i] = uv
		_mesh_uvs[1 + i] = Vector2(0.5, 0.5) + (uv - Vector2(0.5, 0.5)) * 0.55
		_mesh_uvs[1 + m + i] = uv
	_mesh_uvs[0] = Vector2(0.5, 0.5)
	_mesh_idx.resize(m * 9)
	var w := 0
	for i in m:
		var j := (i + 1) % m
		# inner fan
		_mesh_idx[w] = 0
		_mesh_idx[w + 1] = 1 + i
		_mesh_idx[w + 2] = 1 + j
		# ring quad
		_mesh_idx[w + 3] = 1 + i
		_mesh_idx[w + 4] = 1 + m + i
		_mesh_idx[w + 5] = 1 + m + j
		_mesh_idx[w + 6] = 1 + i
		_mesh_idx[w + 7] = 1 + m + j
		_mesh_idx[w + 8] = 1 + j
		w += 9


## Smooth outline (local coords) + mesh vertices. Returns the local centroid.
func _build_outline() -> Vector2:
	var n := point_count
	var xf := transform.affine_inverse()
	var m := n * subdiv
	var c := Vector2.ZERO
	for i in n:
		var p0 := points[(i - 1 + n) % n]
		var p1 := points[i]
		var p2 := points[(i + 1) % n]
		var p3 := points[(i + 2) % n]
		for k in subdiv:
			var b := k * 4
			var q := p0 * _cr_w[b] + p1 * _cr_w[b + 1] + p2 * _cr_w[b + 2] + p3 * _cr_w[b + 3]
			q = xf * q
			_outline[i * subdiv + k] = q
			c += q
	c /= float(m)
	_mesh_pts[0] = c
	for i in m:
		var q2 := _outline[i]
		_mesh_pts[1 + i] = c + (q2 - c) * 0.55
		_mesh_pts[1 + m + i] = q2
	return c


func _draw() -> void:
	if points.size() < 3:
		return
	var c := _build_outline()
	var mn := _outline[0]
	var mx := _outline[0]
	for q in _outline:
		mn = mn.min(q)
		mx = mx.max(q)
	_face.set_shape(_outline, c, (mx - mn) * 0.5, (mn + mx) * 0.5)
	if _render_alpha <= 0.0:
		return
	var ci := get_canvas_item()
	var r := radius
	if draw_shadow:
		_soft_shape(ci, c, Vector2(r * 0.1, r * 0.32), -r * 0.08, r * 0.42, Color(0.24, 0.07, 0.25, 0.2))
	if _glow > 0.0:
		var pulse := 0.85 + 0.15 * sin(_anim_time * 3.0)
		var gc := _base_col.lerp(_sec_col, 0.4).lightened(0.25)
		gc.a = 0.55 * _glow * pulse
		_soft_shape(ci, c, Vector2.ZERO, r * 0.02, r * (0.35 + 0.45 * _glow) * pulse, gc)
	if _shield > 0.0:
		var sp := 0.9 + 0.1 * sin(_anim_time * 5.0)
		_soft_shape(ci, c, Vector2.ZERO, r * 0.1, r * 0.75 * sp, Color(0.6, 1.0, 0.92, 0.45 * _shield))


## Soft feathered silhouette from the outline: solid colour inside (outline grown by `grow`), fading to 0 over `feather`.
func _soft_shape(ci: RID, c: Vector2, off: Vector2, grow: float, feather: float, col: Color) -> void:
	var stride := subdiv
	var k := _outline.size() / stride
	if _soft_n != k:
		_soft_n = k
		_soft_pts.resize(2 * k + 1)
		_soft_cols.resize(2 * k + 1)
		_soft_idx.resize(k * 9)
		var w := 0
		for i in k:
			var j := (i + 1) % k
			_soft_idx[w] = 0
			_soft_idx[w + 1] = 1 + i
			_soft_idx[w + 2] = 1 + j
			_soft_idx[w + 3] = 1 + i
			_soft_idx[w + 4] = 1 + k + i
			_soft_idx[w + 5] = 1 + k + j
			_soft_idx[w + 6] = 1 + i
			_soft_idx[w + 7] = 1 + k + j
			_soft_idx[w + 8] = 1 + j
			w += 9
	var clear := Color(col.r, col.g, col.b, 0.0)
	_soft_pts[0] = c + off
	_soft_cols[0] = col
	for i in k:
		var q := _outline[i * stride]
		var d := q - c
		var dl := d.length()
		var dn := d / dl if dl > 0.001 else Vector2.UP
		var a := q + dn * grow + off
		_soft_pts[1 + i] = a
		_soft_pts[1 + k + i] = a + dn * feather
		_soft_cols[1 + i] = col
		_soft_cols[1 + k + i] = clear
	RenderingServer.canvas_item_add_triangle_array(ci, _soft_idx, _soft_pts, _soft_cols)


func _draw_body() -> void:
	if _render_alpha <= 0.0 or _outline.size() < 3:
		return
	RenderingServer.canvas_item_add_triangle_array(_body.get_canvas_item(), _mesh_idx, _mesh_pts, _mesh_cols, _mesh_uvs)
