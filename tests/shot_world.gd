extends SceneTree
## Renders obstacle/droplet showcase pages for a style. Usage:
## xvfb-run ... godot --path . --rendering-driver opengl3 --resolution 720x1280 -s res://tests/shot_world.gd -- <style> <page>
const Pal := preload("res://tests/shot_world_palettes.gd")
const K := {
	"block": preload("res://scripts/world/obstacles/block.gd"),
	"wall_gap": preload("res://scripts/world/obstacles/wall_gap.gd"),
	"squeeze_gate": preload("res://scripts/world/obstacles/squeeze_gate.gd"),
	"tunnel": preload("res://scripts/world/obstacles/tunnel.gd"),
	"spinner": preload("res://scripts/world/obstacles/spinner.gd"),
	"blade": preload("res://scripts/world/obstacles/blade.gd"),
	"mover": preload("res://scripts/world/obstacles/mover.gd"),
	"crusher": preload("res://scripts/world/obstacles/crusher.gd"),
	"pulse_gap": preload("res://scripts/world/obstacles/pulse_gap.gd"),
	"bouncer": preload("res://scripts/world/obstacles/bouncer.gd"),
	"magnet": preload("res://scripts/world/obstacles/magnet.gd"),
	"laser": preload("res://scripts/world/obstacles/laser.gd"),
	"safe_bubble": preload("res://scripts/world/obstacles/safe_bubble.gd"),
	"spike_row": preload("res://scripts/world/obstacles/spike_row.gd"),
	"jelly_wall": preload("res://scripts/world/obstacles/jelly_wall.gd"),
	"chomper": preload("res://scripts/world/obstacles/chomper.gd"),
	"ring_gate": preload("res://scripts/world/obstacles/ring_gate.gd"),
	"fan": preload("res://scripts/world/obstacles/fan.gd"),
	"goo_puddle": preload("res://scripts/world/obstacles/goo_puddle.gd"),
	"rain": preload("res://scripts/world/obstacles/rain.gd"),
	"chaser": preload("res://scripts/world/obstacles/chaser.gd"),
}
const OUT := "/tmp/claude-0/s/876931534889/scratchpad/"

var obs: Array = []
var st: Dictionary


func _add(world: Node2D, kind: String, y: float, params: Dictionary, t0: float = 0.0) -> Node2D:
	var o: Node2D = (K[kind] as GDScript).new()
	o.position = Vector2(0, y)
	o.prepare(kind, obs.size() * 7 + 3, "shot", "")
	o.setup(params, st, 6.0)
	o.t = t0
	world.add_child(o)
	obs.append(o)
	return o


func _initialize() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var sid := args[0] if args.size() > 0 else "candy"
	var page := args[1] if args.size() > 1 else "1"
	st = Pal.get_style(sid)
	var root := get_root()
	root.add_child(Pal.make_bg(st, Vector2(720, 1280)))
	var world := Node2D.new()
	root.add_child(world)
	match page:
		"1":
			_add(world, "block", 110, {"x": 170, "w": 220, "h": 84})
			_add(world, "block", 110, {"x": 520, "w": 120, "h": 120})
			_add(world, "wall_gap", 300, {"gx": 430, "gw": 220, "th": 64})
			_add(world, "squeeze_gate", 480, {"gx": 260, "gw": 90, "th": 78})
			_add(world, "spike_row", 670, {"rect": Rect2(-80, -26, 330, 52), "sh": 22.0, "edges": [{"dir": "right"}, {"dir": "up", "from": 0.0, "to": 240.0}, {"dir": "down", "from": 0.0, "to": 240.0}]})
			_add(world, "mover", 670, {"x0": 520, "x1": 560, "w": 200, "h": 44, "freq": 0.3, "phase": 0.3})
			_add(world, "tunnel", 1000, {"len": 360, "w": 190, "centers": [300, 330, 380, 420, 430]})
		"2":
			_add(world, "spinner", 200, {"cx": 230, "L": 150, "speed": 1.6, "phase": 0.5})
			_add(world, "blade", 200, {"a": Vector2(560, -60), "b": Vector2(560, 80), "r": 44, "freq": 0.0, "phase": 0.3})
			_add(world, "crusher", 470, {"cx": 360, "gap_closed": 200, "gap_open": 520, "th": 120, "period": 2.8}, 0.75)
			_add(world, "magnet", 760, {"x": 200, "field_r": 200, "strength": 1200})
			_add(world, "safe_bubble", 760, {"x": 540, "r": 88})
			_add(world, "laser", 1080, {"a": Vector2(120, 120), "b": Vector2(120, -120), "period": 3.0, "on": 1.1}, 1.5)
			_add(world, "laser", 1080, {"a": Vector2(260, 120), "b": Vector2(260, -120), "period": 3.0, "on": 1.1}, 2.4)
			_add(world, "pulse_gap", 1080, {"gx": 500, "w_min": 120, "w_max": 300, "th": 60, "period": 3.0}, 0.9)
			_add(world, "bouncer", 1180, {"side": "right", "len": 120})
		"3":
			_add(world, "laser", 150, {"a": Vector2(18, 0), "b": Vector2(500, 0), "emit_b": false, "period": 3.0, "on": 1.1}, 2.6)
			_add(world, "blade", 330, {"a": Vector2(110, 0), "b": Vector2(610, 0), "r": 42, "freq": 0.3, "phase": 0.2})
			_add(world, "spike_row", 640, {"rect": Rect2(334, -170, 52, 340), "sh": 22.0, "edges": [{"dir": "left"}, {"dir": "right"}, {"dir": "down"}, {"dir": "up"}]})
			_add(world, "bouncer", 640, {"side": "left", "len": 130})
			_add(world, "crusher", 960, {"cx": 360, "gap_closed": 200, "gap_open": 520, "th": 120, "period": 2.8}, 1.6)
			var df := DropletField.new()
			world.add_child(df)
			df.setup("candy", 1)
			var x := 520.0
			for k in ["common", "common", "common", "rare", "multi", "heart"]:
				df.spawn(k, Vector2(x, 0))
				x += 0.0
			df.spawn("common", Vector2(470, 1140))
			df.spawn("common", Vector2(530, 1140))
			df.spawn("common", Vector2(590, 1140))
			df.spawn("rare", Vector2(140, 1160))
			df.spawn("multi", Vector2(260, 1160))
			df.spawn("heart", Vector2(370, 1160))
			obs.append(df)
		"4":
			_add(world, "crusher", 170, {"cx": 360, "gap_closed": 200, "gap_open": 520, "th": 120, "period": 2.8}, 0.833)
			_add(world, "laser", 560, {"a": Vector2(240, 200), "b": Vector2(240, -200), "period": 3.0, "on": 1.1}, 0.933)
			_add(world, "laser", 560, {"a": Vector2(480, 200), "b": Vector2(480, -200), "period": 3.0, "on": 1.1}, 0.4)
			_add(world, "laser", 860, {"a": Vector2(18, 0), "b": Vector2(500, 0), "emit_b": false, "period": 3.0, "on": 1.1}, 0.733)
			_add(world, "pulse_gap", 1100, {"gx": 360, "w_min": 180, "w_max": 400, "th": 62, "period": 3.0}, 0.233)
		"5":
			_add(world, "jelly_wall", 110, {"x0": -60, "x1": 470, "th": 70, "drops": 6, "rare": true})
			_add(world, "chomper", 290, {"side": "left", "reach": 240, "period": 2.6}, 0.35)
			_add(world, "chomper", 420, {"side": "right", "reach": 240, "period": 2.6}, 2.15)
			_add(world, "ring_gate", 680, {"cx": 230, "R": 140, "speed": 0.8})
			_add(world, "goo_puddle", 640, {"x": 560, "w": 240, "h": 130})
			_add(world, "fan", 900, {"side": "right", "span": 220})
			_add(world, "rain", 1060, {"lanes": [120.0, 380.0], "span": 360, "period": 2.6, "fall": 420.0}, 1.25)
		"6":
			var jw := _add(world, "jelly_wall", 160, {"x0": 120, "x1": 600, "th": 80, "drops": 6, "rare": true})
			jw.set_meta("smash_at", 0.45)
			var sp := _add(world, "spinner", 420, {"cx": 360, "L": 150, "speed": 1.6, "phase": 0.5})
			sp.set_meta("smash_at", 0.5)
			var ch := _add(world, "chaser", 1280, {})
			ch.anchor(1280.0)
			ch.set_meta("t_add", 2.4)
			var df2 := DropletField.new()
			world.add_child(df2)
			df2.setup(sid, 3)
			for i in 9:
				df2.spawn(["common", "common", "rare", "multi", "heart", "common", "common", "common", "common"][i], Vector2(90 + i * 68, 640 + 30 * sin(i)))
			obs.append(df2)
	var fake := Blob.new()
	fake.radius = 46.0
	fake.center = Vector2(330, 820)
	var pts := PackedVector2Array()
	for i in 16:
		pts.append(fake.center + Vector2.from_angle(TAU * i / 16.0) * 46.0)
	fake.points = pts
	for o in obs:
		if o.has_meta("t_add"):
			for k in int(float(o.get_meta("t_add")) * 60.0):
				o.tick(1.0 / 60.0)
	for f in 40:
		for o in obs:
			if o.has_meta("smash_at") and absf(f / 60.0 - float(o.get_meta("smash_at"))) < 0.009:
				o.smash(o.to_global(Vector2(360, 0)))
		if page == "6":
			for o in obs:
				if not (o is DropletField):
					o.observe_blobs([fake])

		for o in obs:
			if o is DropletField:
				(o as DropletField).update_field(1.0 / 60.0, [fake] if page == "6" else [], Rect2(0, 0, 720, 1280))
			else:
				o.tick(1.0 / 60.0)
		await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(OUT + "world_%s_%s.png" % [sid, page])
	print("SAVED ", OUT + "world_%s_%s.png" % [sid, page])
	quit(0)
