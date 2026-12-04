extends SceneTree
## Compiles every game-module script AFTER autoloads exist (tests/parse_all.gd runs in _init, before the
## autoload singletons are registered, so scripts using Save/Audio/Progress report false PARSE_FAILs there).
## Run: godot --headless --path . -s res://tests/test_game_parse.gd

func _initialize() -> void:
	await process_frame
	var bad := 0
	var n := 0
	for f in DirAccess.get_files_at("res://scripts/game"):
		if f.ends_with(".gd"):
			n += 1
			var s = ResourceLoader.load("res://scripts/game/" + f, "", ResourceLoader.CACHE_MODE_IGNORE)
			if s == null or not (s as GDScript).can_instantiate():
				print("FAIL compile ", f)
				bad += 1
	print("%s game scripts compiled: %d/%d" % ["PASS" if bad == 0 else "FAIL", n - bad, n])
	quit(1 if bad > 0 else 0)
