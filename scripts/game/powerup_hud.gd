extends Control
## v1.2 power-up HUD (own node under the HUD CanvasLayer; hud.gd is untouched):
##  - active power-up chips in the right column under PAUSE: glossy icon disc + draining ring (blinks during the
##    last POWERUP_WARN seconds; shield shows its remaining hits as pips),
##  - pickup popup (name + what it does) rising from where the bubble was collected,
##  - the in-run micro goal card under the fever meter (text, progress, time bar; ticks green on success).
## Drawn through the batching Pen: shapes first, then text -> ~2-3 draw calls, and only redrawn while something
## animates.

const Pen := preload("res://scripts/game/hud_pen.gd")
const Art := preload("res://scripts/game/game_art.gd")
const Powerups := preload("res://scripts/game/powerups.gd")
const PowerupField := preload("res://scripts/game/powerup_field.gd")

const CHIP_R := 30.0
const CHIP_GAP := 86.0
const POPUP_LIFE := 1.5
const GOAL_W := 214.0
const GOAL_H := 60.0

var powerups: Node = null
var hud: CanvasLayer = null
var chips: Array = []                 ## {"id", "in" 0..1 (spring), "v", "out" (-1 = alive, else seconds), "y"}
var popups: Array = []                ## {"id", "pos", "t"}
var goal_card: Dictionary = {}        ## {"text", "t", "state": "on" | "done" | "fail", "end_t"}

var _pen: RefCounted = Pen.new()
var _t := 0.0
var _had := false
var _slow := 0.0          ## SLOWTIME strength 0..1 (edge glow)
var _view := Vector2(Tuning.VIEW_W, Tuning.VIEW_H)


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


func setup(p_powerups: Node, p_hud: CanvasLayer) -> void:
	powerups = p_powerups
	hud = p_hud
	powerups.started.connect(_on_started)
	powerups.refreshed.connect(_on_refreshed)
	powerups.ended.connect(_on_ended)
	powerups.goal_started.connect(_on_goal_started)
	powerups.goal_completed.connect(_on_goal_done.bind(true))
	powerups.goal_failed.connect(_on_goal_done.bind(false))


func _safe_top() -> float:
	if hud != null and "_safe_top" in hud:
		return float(hud.get("_safe_top"))
	return 0.0


func _on_started(id: String) -> void:
	for c in chips:
		if c.id == id:
			c.out = -1.0
			c.v += 6.0
			return
	chips.append({"id": id, "in": 0.0, "v": 0.0, "out": -1.0, "y": -1.0})


func _on_refreshed(id: String) -> void:
	for c in chips:
		if c.id == id:
			c.v = float(c.v) + 9.0


func _on_ended(id: String) -> void:
	for c in chips:
		if c.id == id and float(c.out) < 0.0:
			c.out = 0.0


func _on_goal_started(text: String) -> void:
	goal_card = {"text": text, "t": 0.0, "state": "on", "end_t": 0.0}


func _on_goal_done(_text: String, ok: bool) -> void:
	if goal_card.is_empty():
		return
	goal_card.state = "done" if ok else "fail"
	goal_card.end_t = 0.0


## Pickup popup at a screen position (name + description of the power-up).
func pickup_popup(id: String, pos: Vector2) -> void:
	for p in popups:
		if p.id == id:
			popups.erase(p)
			break
	popups.append({"id": id, "pos": pos, "t": 0.0})


func clear() -> void:
	chips.clear()
	popups.clear()
	goal_card = {}
	queue_redraw()


func _process(delta: float) -> void:
	var rdt := delta / maxf(Engine.time_scale, 0.01)
	_t += rdt
	_view = get_viewport_rect().size
	if hud != null and "root" in hud:
		var r: Control = hud.get("root")
		if r != null:
			modulate.a = r.modulate.a
			visible = r.visible
	# chips: spring in, slide to their slot, pop out
	var slot := 0
	var i := chips.size() - 1
	while i >= 0:
		var c: Dictionary = chips[i]
		if float(c.out) >= 0.0:
			c.out = float(c.out) + rdt
			if float(c.out) > 0.3:
				chips.remove_at(i)
		i -= 1
	for c in chips:
		var target := 1.0 if float(c.out) < 0.0 else 0.0
		c.v = float(c.v) + ((target - float(c.in)) * 260.0 - float(c.v) * 16.0) * rdt
		c.in = float(c.in) + float(c.v) * rdt
		var ty := _chip_y(slot)
		c.y = ty if float(c.y) < 0.0 else lerpf(float(c.y), ty, 1.0 - exp(-rdt * 12.0))
		if float(c.out) < 0.0:
			slot += 1
	i = popups.size() - 1
	while i >= 0:
		popups[i].t = float(popups[i].t) + rdt
		if float(popups[i].t) >= POPUP_LIFE:
			popups.remove_at(i)
		i -= 1
	if not goal_card.is_empty():
		goal_card.t = float(goal_card.t) + rdt
		if goal_card.state != "on":
			goal_card.end_t = float(goal_card.end_t) + rdt
			if float(goal_card.end_t) > (1.1 if goal_card.state == "done" else 0.6):
				goal_card = {}
	_slow = 0.0
	if powerups != null and "world_scale" in powerups:
		_slow = clampf((1.0 - float(powerups.get("world_scale"))) / 0.4, 0.0, 1.0)
	var busy := not chips.is_empty() or not popups.is_empty() or not goal_card.is_empty() or _slow > 0.001
	if busy or _had:
		_had = busy
		queue_redraw()


func _chip_y(slot: int) -> float:
	return _safe_top() + 16.0 + 150.0 + CHIP_GAP * float(slot)


# ====================================================================== drawing

func _draw() -> void:
	if chips.is_empty() and popups.is_empty() and goal_card.is_empty() and _slow <= 0.001:
		return
	var p := _pen
	p.begin(self)
	if _slow > 0.001:
		_slow_edges(p)
	var x := _view.x - 72.0
	# --- shapes
	for c in chips:
		_chip_shapes(p, c, Vector2(x, float(c.y)))
	if not goal_card.is_empty():
		_goal_shapes(p)
	# --- text
	if not goal_card.is_empty():
		_goal_text(p)
	for pp in popups:
		_popup(p, pp)
	p.end()


func _chip_alpha_scale(c: Dictionary) -> Vector2:
	var s := clampf(float(c.in), 0.0, 1.4)
	var a := 1.0
	if float(c.out) >= 0.0:
		var k := clampf(float(c.out) / 0.3, 0.0, 1.0)
		s = 1.0 + 0.4 * k
		a = 1.0 - k
	return Vector2(a, s)


func _chip_shapes(p: Object, c: Dictionary, pos: Vector2) -> void:
	var id := str(c.id)
	var as2 := _chip_alpha_scale(c)
	var a := as2.x
	var s := as2.y
	if s <= 0.01 or a <= 0.0:
		return
	var col := Powerups.color_of(id)
	var frac := 1.0
	var ending := false
	if powerups != null and powerups.is_active(id):
		frac = powerups.fraction_left(id)
		ending = powerups.is_ending(id)
	elif float(c.out) >= 0.0:
		frac = 0.0
	if ending:
		var blink := 0.5 + 0.5 * cos(_t * TAU * 4.0)
		a *= 0.45 + 0.55 * blink
		pos.x += sin(_t * 50.0) * 1.5
	var r := CHIP_R * s
	PowerupField.soft_disc(p, pos, r * 1.05, r * 1.75, Color(col.lightened(0.2), 0.32 * a))
	# ring track + draining ring
	var rr := r + 7.0 * s
	p.draw_arc(pos, rr, 0.0, TAU, 40, Color(0.17, 0.04, 0.15, 0.4 * a), 8.0 * s, true)
	if frac > 0.002:
		var rc := col.lightened(0.45) if not ending else Color(1.0, 0.95, 0.9)
		p.draw_arc(pos, rr, -PI * 0.5, -PI * 0.5 + TAU * frac, maxi(3, int(40.0 * frac) + 2), Color(rc, a), 6.0 * s, true)
	# disc + icon
	p.draw_circle(pos + Vector2(0, r * 0.12), r, Color(0.2, 0.05, 0.18, 0.25 * a))
	var body := Art.circle_pts(pos, r, 36)
	var cols := PackedColorArray()
	cols.resize(body.size())
	var top := Color(col.lightened(0.3), a)
	var bot := Color(col.darkened(0.15), a)
	for i in body.size():
		cols[i] = top.lerp(bot, (body[i].y - (pos.y - r)) / (2.0 * r))
	p.draw_polygon(body, cols)
	p.draw_polyline(Art.closed(body), Color(col.darkened(0.45), a), 3.0, true)
	PowerupField.draw_icon(p, id, pos, r * 1.5, a)
	p.draw_colored_polygon(Art.ellipse_pts(pos + Vector2(-r * 0.3, -r * 0.55), r * 0.36, r * 0.14, -0.5, 16), Color(1, 1, 1, 0.45 * a))
	# shield hits left
	if id == "shield" and powerups != null and powerups.is_active("shield"):
		var n: int = powerups.shield_hits_left
		if n > 1:
			for k in n:
				var px := pos + Vector2((float(k) - float(n - 1) * 0.5) * 14.0, rr + 12.0)
				p.draw_circle(px, 5.0, Color(1, 1, 1, a))
				p.draw_arc(px, 5.0, 0.0, TAU, 12, Color(col.darkened(0.4), a), 2.0, true)


func _goal_rect() -> Rect2:
	return Rect2(Vector2(22.0, _safe_top() + 16.0 + 160.0), Vector2(GOAL_W, GOAL_H))


func _goal_anim() -> Vector2:
	## (alpha, scale)
	var t := float(goal_card.t)
	var s := 1.0
	if t < 0.35:
		var k := t / 0.35
		s = 1.0 + sin(k * PI * 1.5) * (1.0 - k) * 0.25 if k > 0.12 else k / 0.12
	var a := 1.0
	if goal_card.state == "done":
		var e := float(goal_card.end_t)
		s *= 1.0 + 0.12 * sin(clampf(e / 0.3, 0.0, 1.0) * PI)
		a = clampf((1.1 - e) / 0.3, 0.0, 1.0)
	elif goal_card.state == "fail":
		a = clampf((0.6 - float(goal_card.end_t)) / 0.6, 0.0, 1.0)
	return Vector2(a, s)


func _goal_shapes(p: Object) -> void:
	var as2 := _goal_anim()
	var a := as2.x
	var r := _goal_rect()
	var piv := r.position + Vector2(0, r.size.y * 0.5)
	p.draw_set_transform(piv, 0.0, Vector2(as2.y, as2.y))
	var lr := Rect2(r.position - piv, r.size)
	var ok: bool = goal_card.state == "done"
	var fail: bool = goal_card.state == "fail"
	var col := Color("ff9f1c") if not ok else Art.C_MINT
	if fail:
		col = Color(0.62, 0.55, 0.62)
	Art.glossy_rrect(p, lr, 20.0, Color(Color("fff7fb"), 0.94 * a), Color(col.darkened(0.25), a), a, 0.6 * a)
	# tag disc with target / check icon
	var ic := lr.position + Vector2(28, lr.size.y * 0.5)
	p.draw_circle(ic, 19.0, Color(col, a))
	p.draw_arc(ic, 19.0, 0.0, TAU, 28, Color(col.darkened(0.35), a), 2.5, true)
	if ok:
		Art.icon(p, "check", ic, 26.0, Color(1, 1, 1, a))
	else:
		Art.icon(p, "target", ic, 26.0, Color(1, 1, 1, a))
	# time bar
	if powerups != null and goal_card.state == "on":
		var f: float = powerups.goal_time01()
		var bar := Rect2(lr.position + Vector2(54, lr.size.y - 11), Vector2(lr.size.x - 68, 5))
		p.draw_colored_polygon(Art.rrect_pts(bar, 2.5, 2), Color(0.29, 0.13, 0.25, 0.15 * a))
		if f > 0.01:
			p.draw_colored_polygon(Art.rrect_pts(Rect2(bar.position, Vector2(bar.size.x * f, bar.size.y)), 2.5, 2), Color(col, a))
	p.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _goal_text(p: Object) -> void:
	var as2 := _goal_anim()
	var a := as2.x
	var r := _goal_rect()
	var piv := r.position + Vector2(0, r.size.y * 0.5)
	p.draw_set_transform(piv, 0.0, Vector2(as2.y, as2.y))
	var lr := Rect2(r.position - piv, r.size)
	var x0 := lr.position.x + 54.0
	var tw := lr.size.x - 64.0
	var head := "GOAL"
	var prog := ""
	if powerups != null and not powerups.goal.is_empty():
		prog = "%d/%d" % [int(powerups.goal.progress), int(powerups.goal.target)]
	if goal_card.state == "done":
		head = "DONE!"
		prog = "+FEVER"
	elif goal_card.state == "fail":
		head = "MISSED"
	var f := Art.font(700)
	var col := Color("e07a00") if goal_card.state != "done" else Color("16a383")
	p.draw_string(f, Vector2(x0, lr.position.y + 22), head, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color(col, a))
	if prog != "":
		p.draw_string(f, Vector2(x0, lr.position.y + 22), prog, HORIZONTAL_ALIGNMENT_RIGHT, tw, 17, Color(Art.C_TEXT, a))
	var txt := str(goal_card.text)
	var size := 17
	while size > 12 and Art.text_width(txt, size, 600) > tw:
		size -= 1
	p.draw_string(Art.font(600), Vector2(x0, lr.position.y + 42), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(Art.C_TEXT, a))
	p.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _popup(p: Object, pp: Dictionary) -> void:
	var id := str(pp.id)
	var t := float(pp.t)
	var col := Powerups.color_of(id)
	var a := clampf((POPUP_LIFE - t) / 0.35, 0.0, 1.0)
	var k := clampf(t / 0.4, 0.0, 1.0)
	var s := 1.0 + sin(k * PI * 2.0) * (1.0 - k) * 0.35
	if t < 0.08:
		s = t / 0.08 * 1.15
	var pos: Vector2 = pp.pos + Vector2(0, -150.0 - 40.0 * t)
	pos.x = clampf(pos.x, 170.0, _view.x - 170.0)
	pos.y = clampf(pos.y, _safe_top() + 330.0, _view.y - 260.0)
	p.draw_set_transform(pos, sin(t * 2.0) * 0.03, Vector2(s, s))
	var d: Dictionary = Powerups.DEFS.get(id, {})
	Art.title(p, Vector2.ZERO, str(d.get("name", id.to_upper())) + "!", 54, col, a)
	Art.text(p, Vector2(0, 46), str(d.get("desc", "")), 26, Color(1, 1, 1, a), 7, Color(col.darkened(0.6), a), 700)
	p.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## SLOWTIME: soft teal glow creeping in from the screen edges with a slow "tick" pulse (same Pen batch).
func _slow_edges(p: Object) -> void:
	var col := Color(Powerups.color_of("slowtime"), 1.0)
	var pulse := 0.5 + 0.5 * cos(_t * TAU * 0.9)
	var a := _slow * (0.2 + 0.08 * pulse)
	var w := 70.0 + 26.0 * pulse * _slow
	var on := Color(col, a)
	var off := Color(col, 0.0)
	var vx := _view.x
	var vy := _view.y
	var cq := PackedColorArray([on, on, off, off])
	p.draw_polygon(PackedVector2Array([Vector2(0, 0), Vector2(0, vy), Vector2(w, vy - w), Vector2(w, w)]), cq)
	p.draw_polygon(PackedVector2Array([Vector2(vx, vy), Vector2(vx, 0), Vector2(vx - w, w), Vector2(vx - w, vy - w)]), cq)
	p.draw_polygon(PackedVector2Array([Vector2(vx, 0), Vector2(0, 0), Vector2(w, w), Vector2(vx - w, w)]), cq)
	p.draw_polygon(PackedVector2Array([Vector2(0, vy), Vector2(vx, vy), Vector2(vx - w, vy - w), Vector2(w, vy - w)]), cq)
