extends "res://scripts/ui/screen_base.gd"
## Stats: hero best-score card, tidy 2-column grid of lifetime stats with icons, and deaths-by-cause bars.

const BarScript := preload("res://scripts/ui/candy_bar.gd")

const CAUSE_NAMES := {"spinner": "Spinners", "blade": "Saw blades", "laser": "Lasers", "magnet": "Magnets",
	"crusher": "Crushers", "crushed": "Squashed flat", "spike_row": "Spikes", "spikes": "Spikes", "fell": "Fell behind",
	"pushed": "Fell behind", "hazard": "Hazards"}


func _build() -> void:
	add_header("STATS")
	var box := add_scroll(18)
	var s: Dictionary = Progress.get_stats()
	# hero card
	var hero := UiKit.panel(Color(1, 1, 1, 0.96), 44, 28)
	var hh := HBoxContainer.new()
	hh.add_theme_constant_override("separation", 22)
	hero.add_child(hh)
	hh.add_child(_disc("trophy", Color("ffb31a"), 120))
	var hv := VBoxContainer.new()
	hv.add_theme_constant_override("separation", 0)
	hv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hh.add_child(hv)
	var cap := UiKit.label("BEST SCORE", 26, Color("e39a12"))
	cap.add_theme_font_override("font", UiKit.font(700))
	hv.add_child(cap)
	var big := UiKit.label(UiKit.fmt(int(s.get("best_score", 0))), 76, UiKit.C_TEXT)
	big.add_theme_font_override("font", UiKit.font(700))
	hv.add_child(big)
	var sub := UiKit.label("Best combo  %sx   ·   Longest run  %s" % [UiKit.fmt(int(s.get("best_combo", 0))), _time(float(s.get("longest_run", 0.0)))], 23, UiKit.C_MUTED)
	hv.add_child(sub)
	box.add_child(hero)
	UiKit.pop_in(hero, 0.05)

	var tiles := [
		["play", "Games played", UiKit.fmt(int(s.get("games_played", 0))), UiKit.C_PINK],
		["chart", "Total score", GameData.compact_int(int(s.get("total_score", 0))), UiKit.C_GRAPE],
		["drop", "Droplets", UiKit.fmt(int(s.get("total_droplets", 0))), UiKit.C_SKY],
		["coin", "Golden droplets", UiKit.fmt(int(s.get("total_rares", 0))), Color("ffb31a")],
		["split", "Splits", UiKit.fmt(int(s.get("total_splits", 0))), UiKit.C_MINT],
		["squeeze", "Squeezes", UiKit.fmt(int(s.get("total_squeezes", 0))), UiKit.C_CORAL],
		["clock", "Time played", _time(float(s.get("total_time", 0.0))), UiKit.C_SKY],
		["flag", "Distance", "%s m" % UiKit.fmt(int(float(s.get("total_distance", 0.0)) / 100.0)), UiKit.C_PINK],
		["heart", "Hits taken", UiKit.fmt(int(s.get("total_hits", 0))), Color("ff5a6a")],
		["target", "Missions done", UiKit.fmt(int(s.get("missions_completed", 0))), UiKit.C_MINT],
		["trophy", "Achievements", "%d / %d" % [int(s.get("achievements_unlocked", 0)), GameData.ACHIEVEMENTS.size()], Color("ffb31a")],
		["coin", "Goo earned", UiKit.fmt(int(s.get("coins_earned", 0))), Color("f0a417")],
		["calendar", "Dailies done", UiKit.fmt(int(s.get("daily_completed", 0))), UiKit.C_GRAPE],
		["bolt", "Daily streak", "%d days" % int(s.get("daily_streak", 0)), UiKit.C_CORAL],
		["star", "Best daily", UiKit.fmt(int(s.get("best_daily_score", 0))), UiKit.C_LEMON.darkened(0.1)],
		["shirt", "Cosmetics", "%d / %d" % [int(s.get("items_owned", 0)), _catalog_size()], UiKit.C_PINK],
		["crown", "Player level", "Lv %d" % int(s.get("player_level", 1)), GameData.level_color(int(s.get("player_level", 1)))],
		["star", "Total XP", UiKit.fmt(int(s.get("total_xp", 0))), UiKit.C_GRAPE],
		["bolt", "Near misses", UiKit.fmt(int(s.get("total_near_misses", 0))), UiKit.C_SKY],
		["target", "Perfect squeezes", UiKit.fmt(int(s.get("total_perfects", 0))), UiKit.C_MINT],
		["skull", "Smashes", UiKit.fmt(int(s.get("total_smashes", 0))), UiKit.C_CORAL],
		["flame", "Fevers", UiKit.fmt(int(s.get("total_fevers", 0))), Color("ff7a2f")],
		["flag", "Best zone", "Zone %d" % int(s.get("best_zone", 1)), UiKit.C_PINK],
		["capsule", "Capsules opened", UiKit.fmt(int(s.get("capsules_opened", 0))), UiKit.C_GRAPE],
	]
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 16)
	box.add_child(grid)
	var i := 0
	for t in tiles:
		var tile := _tile(t[0], t[1], t[2], t[3])
		grid.add_child(tile)
		UiKit.pop_in(tile, 0.08 + i * 0.025)
		i += 1

	# deaths by cause
	var dbc: Dictionary = s.get("deaths_by_cause", {})
	var dp := UiKit.panel(Color(1, 1, 1, 0.96), 40, 28)
	var dv := VBoxContainer.new()
	dv.add_theme_constant_override("separation", 14)
	dp.add_child(dv)
	var dh := HBoxContainer.new()
	dh.add_theme_constant_override("separation", 14)
	dv.add_child(dh)
	dh.add_child(UiIcon.make("skull", 46, UiKit.C_TEXT))
	var dt := UiKit.label("Squished by", 32, UiKit.C_TEXT)
	dt.add_theme_font_override("font", UiKit.font(700))
	dh.add_child(dt)
	if dbc.is_empty():
		var none := UiKit.label("Nothing has squished you yet. Go play!", 25, UiKit.C_MUTED)
		dv.add_child(none)
	else:
		var keys := dbc.keys()
		keys.sort_custom(func(a, b) -> bool: return int(dbc[a]) > int(dbc[b]))
		var top := float(dbc[keys[0]])
		var cols := [UiKit.C_PINK, UiKit.C_GRAPE, UiKit.C_SKY, UiKit.C_MINT, UiKit.C_CORAL, UiKit.C_LEMON.darkened(0.1)]
		for k in keys.slice(0, 6):
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 14)
			var nm := UiKit.label(_cause_name(str(k)), 25, UiKit.C_TEXT)
			nm.custom_minimum_size = Vector2(190, 0)
			nm.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			row.add_child(nm)
			var bar: Control = BarScript.new()
			bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			bar.custom_minimum_size = Vector2(0, 32)
			bar.max_value = top
			bar.value = float(dbc[k])
			bar.font_size = 18
			bar.text_override = UiKit.fmt(int(dbc[k]))
			bar.fill_color = cols[keys.find(k) % cols.size()]
			row.add_child(bar)
			dv.add_child(row)
			bar.animate_in(0.3 + keys.find(k) * 0.05)
	box.add_child(dp)
	UiKit.pop_in(dp, 0.25)


func _catalog_size() -> int:
	var n := 0
	for k in GameData.KINDS:
		n += GameData.items(k).size()
	return n


func _cause_name(k: String) -> String:
	return CAUSE_NAMES.get(k, k.replace("_", " ").capitalize())


func _time(sec: float) -> String:
	return GameData.format_time(sec)


func _disc(icon_name: String, col: Color, sz: float) -> Control:
	var pc := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(int(sz * 0.5))
	sb.border_color = col.darkened(0.18)
	sb.border_width_bottom = 7
	sb.set_content_margin_all(sz * 0.2)
	sb.content_margin_bottom = sz * 0.2 + 7
	sb.anti_aliasing_size = 1.2
	pc.add_theme_stylebox_override("panel", sb)
	pc.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var ic := UiIcon.make(icon_name, sz * 0.6, Color.WHITE)
	ic.shadow = true
	ic.shadow_color = Color(col.darkened(0.45), 0.45)
	pc.add_child(ic)
	return pc


func _tile(icon_name: String, cap: String, value: String, col: Color) -> Control:
	var p := UiKit.panel(Color(1, 1, 1, 0.96), 34, 20)
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 14)
	p.add_child(hb)
	hb.add_child(_disc(icon_name, col, 74))
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", -4)
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(vb)
	var v := UiKit.label(value, 34, UiKit.C_TEXT)
	v.add_theme_font_override("font", UiKit.font(700))
	v.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	vb.add_child(v)
	var c := UiKit.label(cap, 21, UiKit.C_MUTED)
	c.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	vb.add_child(c)
	return p
