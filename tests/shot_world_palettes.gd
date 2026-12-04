extends RefCounted
## Preview palettes for world screenshots (used only when ThemeStyles is not yet themed for an id).

static func get_style(id: String) -> Dictionary:
	var real: Dictionary = ThemeStyles.get_style(id)
	if String(real.get("obstacle_style", "")) == id:
		return real
	var P := {
		"candy": ["ff9ec7", "ffd9a8", "8fd3ff", "d6f1ff", "4a8fc9", "ff4d6d", "ffb3c1", "ffd23f", ["5ef2d0", "ffe066", "c792ff"]],
		"bubble": ["9fe6ff", "e8f6ff", "a8c8ff", "e6f0ff", "6f8fd8", "ff5c8a", "ffb0c8", "ffcf4a", ["7ef0e0", "ff9de2", "b8a4ff"]],
		"neon": ["120a2e", "2a0b3d", "29d8ff", "a6f4ff", "1b4f8a", "ff2e88", "ff7ab8", "ffe94a", ["39ff88", "29d8ff", "ff4fd8"]],
		"ocean": ["0b6fa4", "0a3d62", "6fc6b8", "c4f1e4", "2c7a7b", "ff6b5a", "ffb199", "ffd166", ["7df9ff", "ffe08a", "b0ff9e"]],
		"galaxy": ["120c2c", "2d1450", "7b5cc9", "c3b0ff", "3d2a73", "ff4fa3", "ff9ad1", "ffd75e", ["8ee8ff", "ff9bf2", "fff38a"]],
		"jungle": ["9be38a", "3d8f5a", "b07a48", "e8c08a", "6b4426", "ff5a3c", "ffae8a", "ffe14d", ["c6ff6b", "6bf0ff", "ffd36b"]],
		"crystal": ["e9e4ff", "c9f1ff", "9ec5ff", "eaf4ff", "5a6fd6", "ff3d7f", "ff9cc0", "ffd84d", ["9ff7ff", "ffb3f5", "c8b6ff"]],
		"sunset": ["ff9a6b", "6a3a7a", "d96a6a", "ffc59a", "7a2e4a", "ff2e5c", "ff9aa8", "ffe066", ["ffe08a", "ff9ee0", "8ef0ff"]],
		"aurora": ["0d1b3e", "1d4a6b", "8fd8ff", "e6faff", "3a6fa8", "ff4f7b", "ff9ab4", "fff07a", ["7dffc4", "9ae7ff", "d6a6ff"]],
		"lava": ["2a0a0a", "5a1a0a", "6a4a5a", "a88a9a", "3a2030", "ff4a1a", "ffa040", "ffd23f", ["ffb347", "ff6b9d", "ffe066"]],
	}
	var p: Array = P.get(id, P["candy"])
	var dc: Array = []
	for c in p[8]:
		dc.append(Color(c))
	var st := real.duplicate()
	st.merge({"id": id, "bg_top": Color(p[0]), "bg_bottom": Color(p[1]), "solid": Color(p[2]), "solid_light": Color(p[3]),
		"solid_dark": Color(p[4]), "hazard": Color(p[5]), "hazard_glow": Color(p[6]), "warning": Color(p[7]),
		"droplet_colors": dc, "rare_color": Color("ffd700"), "obstacle_style": id}, true)
	return st


## Simple vertical-gradient background node.
static func make_bg(st: Dictionary, size: Vector2) -> Node2D:
	var n := Node2D.new()
	n.draw.connect(func() -> void:
		var pts := PackedVector2Array([Vector2.ZERO, Vector2(size.x, 0), size, Vector2(0, size.y)])
		var c0: Color = st.get("bg_top", Color.WHITE)
		var c1: Color = st.get("bg_bottom", Color.WHITE)
		n.draw_polygon(pts, PackedColorArray([c0, c0, c1, c1])))
	return n
