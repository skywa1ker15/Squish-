extends Control
## Adventure HUD overlay (owner: adventure agent): a child of the game HUD layer, drawn through the batching Pen
## (shapes first, then text: ~2-4 draw calls). Shows
##   - a slim vertical progress track on the left edge (finish flag / boss skull, checkpoint notch, blob marker)
##   - two objective chips under the fever bar (star 2 droplets, star 3 challenge) with live values
##   - the boss HP bar (3 phase segments, name, hit flash) while a boss is on screen.

const Pen := preload("res://scripts/game/hud_pen.gd")
const Art := preload("res://scripts/game/game_art.gd")
const AD := preload("res://scripts/adventure/adventure_data.gd")

const ICONS := {"droplets": "drop", "combo": "flame", "smash": "target", "perfect": "star", "near_miss": "bolt",
	"rare": "drop", "squeeze": "target", "no_hit": "heart", "no_hit_boss": "heart", "time": "clock", "finish": "star"}
const CHIP_W := 196.0
const CHIP_H := 40.0

var director: Node = null
var _pen: RefCounted = Pen.new()
var _alpha := 0.0
var _boss_flash := 0.0
var _boss_shown := 0.0          ## smoothed HP fraction (bar drains)
var _boss_in := 0.0
var _done_pop: Array[float] = [0.0, 0.0]
var _was_done: Array[bool] = [false, false]


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_boss_shown = 1.0


func flash_boss() -> void:
	_boss_flash = 1.0


func _process(delta: float) -> void:
	if director == null or director.game == null:
		return
	var g: Node = director.game
	var rd := delta / maxf(Engine.time_scale, 0.01)
	var st := str(g.state)
	var want := 1.0 if (st == "running" or st == "ready") else 0.0
	_alpha = move_toward(_alpha, want, rd * 4.0)
	_boss_flash = maxf(0.0, _boss_flash - rd * 3.0)
	var b: Node2D = director.get_boss()
	if b != null:
		_boss_in = move_toward(_boss_in, 1.0, rd * 2.0)
		_boss_shown = move_toward(_boss_shown, float(b.hp01()), rd * 0.8)
	else:
		_boss_in = move_toward(_boss_in, 0.0, rd * 2.0)
	for i in 2:
		_done_pop[i] = maxf(0.0, _done_pop[i] - rd * 2.0)
	if _alpha > 0.0 or _boss_in > 0.0:
		queue_redraw()
	elif visible:
		queue_redraw()


func _safe_top() -> float:
	var h: Object = director.game.hud
	return float(h.get("_safe_top")) if h != null and "_safe_top" in h else 0.0


func _draw() -> void:
	if director == null or director.game == null or _alpha <= 0.0:
		return
	var g: Node = director.game
	var view: Vector2 = g.view
	var y0 := _safe_top() + 16.0
	var a := _alpha
	var p := _pen
	p.begin(self)
	var texts: Array = []     # [pos(center), text, size, color, outline]
	# ---------------------------------------------------------------- progress track (left edge)
	var tx := 15.0
	var ty0 := y0 + 300.0
	var ty1 := view.y - 230.0
	var prog: float = director.progress()
	var track := Rect2(tx - 5.0, ty0, 10.0, ty1 - ty0)
	p.draw_colored_polygon(Art.rrect_pts(track.grow(3.0), 8.0, 4), Color(0.18, 0.05, 0.16, 0.35 * a))
	p.draw_colored_polygon(Art.rrect_pts(track, 5.0, 4), Color(1, 1, 1, 0.55 * a))
	var fy := lerpf(ty1, ty0, prog)
	var col: Color = director.lv.get("color", Art.C_PINK)
	if fy < ty1 - 2.0:
		p.draw_colored_polygon(Art.rrect_pts(Rect2(tx - 5.0, fy, 10.0, ty1 - fy), 5.0, 4), Color(col, a))
	var cpf: float = director.checkpoint_frac()
	if cpf >= 0.0:
		var cy := lerpf(ty1, ty0, cpf)
		var cc := Art.C_MINT if bool(director.cp_passed) else Color(1, 1, 1)
		p.draw_colored_polygon(PackedVector2Array([Vector2(tx - 9, cy - 7), Vector2(tx + 9, cy - 7), Vector2(tx + 9, cy + 7), Vector2(tx - 9, cy + 7)]),
			Color(cc.darkened(0.3), a))
		p.draw_colored_polygon(PackedVector2Array([Vector2(tx - 6, cy - 4), Vector2(tx + 6, cy - 4), Vector2(tx + 6, cy + 4), Vector2(tx - 6, cy + 4)]),
			Color(cc, a))
	# goal marker at the top
	if director.is_boss_level():
		Art.glossy_disc(p, Vector2(tx + 4.0, ty0 - 22.0), 16.0, Color(col, a), 0.6)
		Art.icon(p, "skull", Vector2(tx + 4.0, ty0 - 22.0), 20.0, Color(1, 1, 1, a))
	else:
		_flag(p, Vector2(tx - 3.0, ty0 - 8.0), a)
	# blob marker
	var bc: Color = g.player.a.get_base_color()
	Art.glossy_disc(p, Vector2(tx, fy), 11.0, Color(bc, a), 0.6)
	p.draw_circle(Vector2(tx - 3.0, fy - 2.0), 2.2, Color(0.15, 0.05, 0.12, a))
	p.draw_circle(Vector2(tx + 3.0, fy - 2.0), 2.2, Color(0.15, 0.05, 0.12, a))
	# ---------------------------------------------------------------- objective chips
	var objs: Array = director.lv.get("objectives", [])
	var stats: Dictionary = director.live_stats(false)
	var cy0 := y0 + 162.0
	var pw: Object = g.get("pw_hud")
	if pw != null and "goal_card" in pw and not (pw.get("goal_card") as Dictionary).is_empty():
		cy0 += 70.0
	for k in 2:
		var o: Dictionary = objs[k + 1] if objs.size() > k + 1 else {}
		if o.is_empty():
			continue
		var r := Rect2(24.0, cy0 + float(k) * (CHIP_H + 8.0), CHIP_W, CHIP_H)
		var info := _chip_info(o, stats)
		var done: bool = info.done
		var failed: bool = info.failed
		if done and not _was_done[k]:
			_done_pop[k] = 1.0
			Audio.play_sfx("star_%d" % (k + 2) if Audio.has_sfx("star_%d" % (k + 2)) else "reward", 1.0, -6.0)
		_was_done[k] = done
		var s := 1.0 + 0.12 * sin(_done_pop[k] * PI)
		var rr := Rect2(r.get_center() - r.size * 0.5 * s, r.size * s)
		var bg := Art.C_MINT if done else (Color(0.55, 0.5, 0.56) if failed else Color(1, 1, 1))
		p.draw_colored_polygon(Art.rrect_pts(Rect2(rr.position + Vector2(0, 3), rr.size), rr.size.y * 0.5, 5), Color(0.2, 0.05, 0.18, 0.22 * a))
		p.draw_colored_polygon(Art.rrect_pts(rr, rr.size.y * 0.5, 5), Color(bg, 0.86 * a))
		var ic := rr.position + Vector2(rr.size.y * 0.5 + 2.0, rr.size.y * 0.5)
		var icol: Color = Art.C_SKY if str(o.type) == "droplets" else (Art.C_GRAPE if str(o.type) == "rare" else Art.C_CORAL)
		if done:
			icol = Color(1, 1, 1)
		Art.glossy_disc(p, ic, 15.0, Color(icol if not done else Art.C_MINT.darkened(0.2), a), 0.0)
		Art.icon(p, "check" if done else str(ICONS.get(str(o.type), "star")), ic, 18.0, Color(1, 1, 1, a))
		# small star badge on the right (which star this chip earns)
		var sp := Vector2(rr.end.x - 18.0, rr.get_center().y)
		p.draw_colored_polygon(Art.star_pts(sp, 11.0, 5.0), Color(Art.C_GOLD if done else Color(0.75, 0.7, 0.74), a))
		var tc := Color(1, 1, 1) if done else Art.C_TEXT
		texts.append([Vector2(rr.position.x + 44.0, rr.get_center().y), str(info.text), 20, Color(tc, a), false])
	# ---------------------------------------------------------------- boss HP bar
	var b: Node2D = director.get_boss()
	if _boss_in > 0.0 and (b != null or _boss_in > 0.0):
		var ba := a * _boss_in
		# sits right of the objective chips and left of the power-up chip column
		var bx := 24.0 + CHIP_W + 44.0
		var bw := clampf(view.x - bx - 122.0, 220.0, 420.0)
		var by := y0 + 250.0 - 14.0 * (1.0 - _boss_in)
		var frame := Rect2(bx - 6.0, by - 6.0, bw + 12.0, 34.0)
		p.draw_colored_polygon(Art.rrect_pts(Rect2(frame.position + Vector2(0, 4), frame.size), 17.0, 5), Color(0.15, 0.03, 0.12, 0.3 * ba))
		p.draw_colored_polygon(Art.rrect_pts(frame, 17.0, 5), Color(0.2, 0.06, 0.18, 0.9 * ba))
		var inner := Rect2(bx, by, bw, 22.0)
		p.draw_colored_polygon(Art.rrect_pts(inner, 11.0, 5), Color(0.35, 0.15, 0.3, ba))
		var hp := _boss_shown
		var real := float(b.hp01()) if b != null else 0.0
		if hp > real + 0.005:
			p.draw_colored_polygon(Art.rrect_pts(Rect2(inner.position, Vector2(maxf(22.0, bw * hp), 22.0)), 11.0, 5), Color(1, 1, 1, 0.85 * ba))
		if real > 0.0:
			var fill := Rect2(inner.position, Vector2(maxf(22.0, bw * real), 22.0))
			var hc := col.lerp(Color.WHITE, _boss_flash * 0.7)
			Art.vgrad_poly(p, Art.rrect_pts(fill, 11.0, 5), Color(hc.lightened(0.25), ba), Color(hc.darkened(0.15), ba))
			p.draw_colored_polygon(Art.rrect_pts(Rect2(fill.position + Vector2(8, 3), Vector2(fill.size.x - 16.0, 6)), 3.0, 3), Color(1, 1, 1, 0.35 * ba))
		for k in [1, 2]:
			var x := bx + bw * float(k) / 3.0
			p.draw_line(Vector2(x, by + 2.0), Vector2(x, by + 20.0), Color(0.2, 0.06, 0.18, 0.8 * ba), 3.0)
		Art.glossy_disc(p, Vector2(bx - 4.0, by + 11.0), 21.0, Color(col, ba), 0.5)
		Art.icon(p, "skull", Vector2(bx - 4.0, by + 11.0), 24.0, Color(1, 1, 1, ba))
		var ph: int = int(b.phase) if b != null else 3
		texts.append([Vector2(bx + bw * 0.5, by - 18.0), "%s  ·  PHASE %d" % [str(director.lv.get("boss_name", "BOSS")).to_upper(), ph], 22, Color(1, 1, 1, ba), true])
	p.end()
	# ---------------------------------------------------------------- text pass
	p.begin(self)
	for tt in texts:
		var pos: Vector2 = tt[0]
		var s: String = tt[1]
		var size: int = tt[2]
		if bool(tt[4]):
			Art.text(p, pos, s, size, tt[3], 6, Color(0.2, 0.05, 0.18), 700)
		else:
			var w := Art.text_width(s, size)
			Art.text(p, Vector2(pos.x + w * 0.5, pos.y), s, size, tt[3], 0, Color(0, 0, 0, 0), 700)
	p.end()


func _flag(p: Object, base: Vector2, a: float) -> void:
	p.draw_line(base + Vector2(0, 8), base + Vector2(0, -34), Color(0.3, 0.12, 0.26, a), 4.0)
	var cells := 3
	for i in cells:
		for j in 2:
			var c := Color(1, 1, 1, a) if (i + j) % 2 == 0 else Color(0.18, 0.06, 0.16, a)
			var r := Rect2(base + Vector2(2.0 + float(i) * 8.0, -34.0 + float(j) * 8.0), Vector2(8, 8))
			p.draw_colored_polygon(PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]), c)


## {text, done, failed}
func _chip_info(o: Dictionary, stats: Dictionary) -> Dictionary:
	var ty := str(o.type)
	var target := int(o.get("target", 1))
	var v := AD.objective_value(o, stats)
	match ty:
		"no_hit", "no_hit_boss":
			return {"text": "No hits" if v == 0 else "Hit!", "done": false, "failed": v > 0}
		"time":
			var tm := float(stats.get("time", 0.0))
			return {"text": "%s / %s" % [Art.time_text(tm), Art.time_text(float(target))], "done": false,
				"failed": tm > float(target)}
	var short := {"droplets": "", "combo": "Combo ", "smash": "Smash ", "perfect": "Perfect ", "near_miss": "Close ",
		"rare": "Rare ", "squeeze": "Squeeze "}
	return {"text": "%s%d/%d" % [str(short.get(ty, "")), mini(v, target), target], "done": v >= target, "failed": false}
