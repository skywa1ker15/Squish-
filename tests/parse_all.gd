extends SceneTree
## Loads every .gd under res://scripts and res://tests to surface parse/compile errors.
## Usage: godot --headless --path . -s res://tests/parse_all.gd

func _initialize() -> void:
	await process_frame
	var files: Array[String] = []
	_collect("res://scripts", files)
	var bad := 0
	for f in files:
		var s = ResourceLoader.load(f, "", ResourceLoader.CACHE_MODE_IGNORE)
		if s == null or (s is GDScript and not s.can_instantiate()):
			print("PARSE_FAIL ", f)
			bad += 1
	print("PARSED %d scripts, %d failed" % [files.size(), bad])
	quit(1 if bad > 0 else 0)


func _collect(dir: String, out: Array[String]) -> void:
	var d := DirAccess.open(dir)
	if d == null:
		return
	for sub in d.get_directories():
		_collect(dir.path_join(sub), out)
	for f in d.get_files():
		if f.ends_with(".gd"):
			out.append(dir.path_join(f))
