extends Node
## Autoload "Save" — local persistence in user://squish_save.json.
## Versioned schema, defaults merged into whatever is loaded (migration-safe), atomic writes (tmp + rename,
## previous file kept as .bak), corrupt-file fallback to the backup, debounced flush on change and immediate
## flush when the app is closed / paused / backgrounded.

signal coins_changed(coins: int)
signal equipped_changed(kind: String, id: String)
signal settings_changed(key: String, value: Variant)
## Emitted after reset_all() / load_game() replaced the whole data set.
signal data_reset

const SAVE_VERSION := 2
const FLUSH_DELAY := 0.75

var data: Dictionary = {}
var coins: int = 0
var best_score: int = 0
## Settings keys: music_volume (0..1, 0.8), sfx_volume (0..1, 0.9), vibration (true), screen_shake (true),
## sensitivity (0.6..1.6, 1.0), left_handed (false), show_fps (false),
## quality ("auto" | "low" | "medium" | "high", "auto") -> Tuning.quality 0/1/2 (auto starts at 2; the game adapts it)

var save_path := "user://squish_save.json"
## Set false in tests to keep everything in memory.
var persist := true
var last_load_status := ""   ## "ok" | "new" | "backup" | "reset"

var _dirty := false
var _flush_timer := 0.0


static func default_settings() -> Dictionary:
	return {"music_volume": 0.8, "sfx_volume": 0.9, "vibration": true, "screen_shake": true,
		"sensitivity": 1.0, "left_handed": false, "show_fps": false, "quality": "auto"}


static func default_stats() -> Dictionary:
	return {
		"games_played": 0, "total_score": 0, "best_score": 0, "best_combo": 0, "total_droplets": 0,
		"total_rares": 0, "total_splits": 0, "total_time": 0.0, "longest_run": 0.0, "total_distance": 0.0,
		"total_hits": 0, "deaths_by_cause": {}, "missions_completed": 0, "achievements_unlocked": 0,
		"coins_earned": 0, "daily_completed": 0, "daily_streak": 0, "best_daily_score": 0,
		"total_multis": 0, "total_hearts": 0, "total_squeezes": 0, "total_bounces": 0, "total_safe_zones": 0,
		"total_merges": 0, "best_no_hit": 0, "coins_spent": 0, "items_owned": 0, "login_streak": 0,
		# v1.1
		"total_near_misses": 0, "total_dashes": 0, "total_smashes": 0, "total_perfects": 0, "total_fevers": 0,
		"total_zones": 0, "best_zone": 1, "total_events": 0, "capsules_opened": 0, "total_xp": 0, "goals_beaten": 0,
		# v1.2
		"total_powerups": 0, "total_level_clears": 0, "total_stars": 0, "total_bosses": 0, "chests_opened": 0,
		"pass_tiers": 0, "best_pass_tier": 0, "weekly_completed": 0, "best_powerup_level": 0, "comebacks": 0,
		"games_adventure": 0,
	}


static func default_data() -> Dictionary:
	var owned := {}
	var equipped := {}
	for k in GameData.KINDS:
		owned[k] = [GameData.DEFAULTS[k]]
		equipped[k] = GameData.DEFAULTS[k]
	return {
		"version": SAVE_VERSION,
		"coins": 0,
		"best_score": 0,
		"owned": owned,
		"equipped": equipped,
		"settings": default_settings(),
		"flags": {},
		"stats": default_stats(),
		"missions": {"active": [], "serial": 0},
		"achievements": {},
		"daily": {"completed_key": "", "last_completed_day": -100, "streak": 0, "best_key": "", "best_today": 0},
		"login": {"last_day": -100, "day": 0, "claims": 0},
		# player level: xp is progress inside the current level; seen_* = what the menu last animated to
		"player": {"level": 1, "xp": 0, "total_xp": 0, "seen_level": 1, "seen_xp": 0},
		# capsule machine: tokens (earned from levels), pity counter (capsules since the last epic+)
		"capsule": {"tokens": 0, "opened": 0, "pity": 0},
		# goal ladder: highest rung already rewarded (-1 = not initialised yet -> set from best score)
		"goals": {"claimed": -1},
		"created": int(Time.get_unix_time_from_system()),
	}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	load_game()
	data_reset.connect(apply_quality)
	apply_quality()


func _process(delta: float) -> void:
	if not _dirty:
		return
	_flush_timer -= delta
	if _flush_timer <= 0.0:
		flush()


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_WM_CLOSE_REQUEST, NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT, \
		NOTIFICATION_WM_GO_BACK_REQUEST, NOTIFICATION_PREDELETE:
			if _dirty:
				flush()


func _exit_tree() -> void:
	if _dirty:
		flush()


# ------------------------------------------------------------------------------------------------ load / save

func load_game() -> void:
	var loaded: Variant = null
	last_load_status = "new"
	if persist:
		loaded = _read_json(save_path)
		if loaded is Dictionary:
			last_load_status = "ok"
		else:
			var had_main := FileAccess.file_exists(save_path)
			loaded = _read_json(_backup_path())
			if loaded is Dictionary:
				last_load_status = "backup"
				push_warning("Save: main save unreadable, restored from backup")
			elif had_main:
				last_load_status = "reset"
				push_warning("Save: save file corrupt and no usable backup, starting fresh")
	var d := default_data()
	if loaded is Dictionary:
		d = _migrate(loaded)
	data = d
	_sync_cache()
	_dirty = false
	if last_load_status == "backup":
		mark_dirty(true)
	data_reset.emit()


func _read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null
	var txt := f.get_as_text()
	f.close()
	if txt.strip_edges() == "":
		return null
	var j := JSON.new()
	if j.parse(txt) != OK:
		return null
	var v: Variant = j.data
	if not (v is Dictionary) or not (v as Dictionary).has("version"):
		return null
	return v


func _migrate(loaded: Dictionary) -> Dictionary:
	var ver := int(loaded.get("version", 0))
	# Future schema upgrades go here, stepwise: if ver < 3: ...; ver = 3
	if ver < 1:
		ver = 1
	if ver < 2:
		# v1.2: "hat" kind (owned/equipped defaults come from default_data()), free-form "ext" sections and new stats
		# are added by the merge below; nothing to transform.
		ver = 2
	var merged: Dictionary = _merge(default_data(), loaded)
	merged["version"] = SAVE_VERSION
	# sanity: defaults always owned, equipped items must be owned & known
	for k in GameData.KINDS:
		var owned: Array = merged["owned"][k]
		var def: String = GameData.DEFAULTS[k]
		if not owned.has(def):
			owned.insert(0, def)
		var clean: Array = []
		for id in owned:
			var sid := str(id)
			if GameData.has_item(k, sid) and not clean.has(sid):
				clean.append(sid)
		merged["owned"][k] = clean
		var eq := str(merged["equipped"].get(k, def))
		if not clean.has(eq):
			merged["equipped"][k] = def
	merged["coins"] = maxi(int(merged["coins"]), 0)
	return merged


## Recursively merges `src` into a copy of `def`, coercing scalar types to the default's type.
func _merge(def: Dictionary, src: Dictionary) -> Dictionary:
	var out := def.duplicate(true)
	for key in src:
		var sv: Variant = src[key]
		if not out.has(key):
			out[key] = _clean_numbers(sv)
			continue
		var dv: Variant = out[key]
		match typeof(dv):
			TYPE_DICTIONARY:
				if sv is Dictionary:
					out[key] = _merge(dv, sv)
			TYPE_ARRAY:
				if sv is Array:
					out[key] = _clean_numbers(sv)
			TYPE_INT:
				if sv is float or sv is int:
					out[key] = int(sv)
			TYPE_FLOAT:
				if sv is float or sv is int:
					out[key] = float(sv)
			TYPE_BOOL:
				if sv is bool:
					out[key] = sv
				elif sv is float or sv is int:
					out[key] = sv != 0
			TYPE_STRING:
				if sv is String:
					out[key] = sv
			_:
				out[key] = sv
	return out


## JSON turns every number into float; turn whole numbers back into ints for untyped (free-form) data.
func _clean_numbers(v: Variant) -> Variant:
	if v is float:
		var fv: float = v
		if is_equal_approx(fv, roundf(fv)) and absf(fv) < 9.0e15:
			return int(fv)
		return fv
	if v is Dictionary:
		var d := {}
		for k in v:
			d[k] = _clean_numbers(v[k])
		return d
	if v is Array:
		var a: Array = []
		for x in v:
			a.append(_clean_numbers(x))
		return a
	return v


func _sync_cache() -> void:
	coins = int(data.get("coins", 0))
	best_score = int(data.get("best_score", 0))


func _backup_path() -> String:
	return save_path.get_basename() + ".bak.json"


## Marks data as changed; it will be written after a short debounce (or now if immediate).
func mark_dirty(immediate: bool = false) -> void:
	_dirty = true
	_flush_timer = FLUSH_DELAY
	if immediate:
		flush()


func flush() -> void:
	_dirty = false
	if not persist:
		return
	data["coins"] = coins
	data["best_score"] = best_score
	data["version"] = SAVE_VERSION
	data["saved_at"] = int(Time.get_unix_time_from_system())
	var txt := JSON.stringify(data, "\t")
	var tmp := save_path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		push_warning("Save: cannot open %s for writing (%d)" % [tmp, FileAccess.get_open_error()])
		return
	f.store_string(txt)
	f.flush()
	f.close()
	# verify the temp file before swapping it in
	if not (_read_json(tmp) is Dictionary):
		push_warning("Save: temp save failed verification")
		DirAccess.remove_absolute(tmp)
		return
	if FileAccess.file_exists(save_path):
		var bak := _backup_path()
		if FileAccess.file_exists(bak):
			DirAccess.remove_absolute(bak)
		DirAccess.rename_absolute(save_path, bak)
	var err := DirAccess.rename_absolute(tmp, save_path)
	if err != OK:
		push_warning("Save: rename failed (%d)" % err)


func reset_all() -> void:
	var keep_settings: Dictionary = (data.get("settings", default_settings()) as Dictionary).duplicate(true)
	data = default_data()
	data["settings"] = _merge(default_settings(), keep_settings)
	_sync_cache()
	if persist:
		var bak := _backup_path()
		if FileAccess.file_exists(bak):
			DirAccess.remove_absolute(bak)
	mark_dirty(true)
	data_reset.emit()
	coins_changed.emit(coins)
	for k in GameData.KINDS:
		equipped_changed.emit(k, equipped(k))


# ------------------------------------------------------------------------------------------------ settings

func get_setting(key: String, default_value: Variant = null) -> Variant:
	var s: Dictionary = data.get("settings", {})
	if s.has(key):
		return s[key]
	var d := default_settings()
	if d.has(key) and default_value == null:
		return d[key]
	return default_value


func set_setting(key: String, value: Variant) -> void:
	if not data.has("settings"):
		data["settings"] = default_settings()
	if data["settings"].get(key) == value:
		return
	data["settings"][key] = value
	mark_dirty()
	if key == "quality":
		apply_quality()
	settings_changed.emit(key, value)


const QUALITY_OPTIONS := ["auto", "low", "medium", "high"]


## "auto" | "low" | "medium" | "high" -> Tuning.quality tier (auto starts at high; the game adapts it at runtime).
static func quality_tier(setting: String) -> int:
	match setting:
		"low":
			return 0
		"medium":
			return 1
	return 2


func quality_setting() -> String:
	var q := str(get_setting("quality", "auto"))
	return q if QUALITY_OPTIONS.has(q) else "auto"


func is_quality_auto() -> bool:
	return quality_setting() == "auto"


## Applies the saved Graphics option to Tuning.quality immediately.
func apply_quality() -> void:
	Tuning.quality = quality_tier(quality_setting())


# ------------------------------------------------------------------------------------------------ coins

func add_coins(n: int) -> void:
	if n == 0:
		return
	coins = maxi(coins + n, 0)
	data["coins"] = coins
	if n > 0 and data.has("stats"):
		data["stats"]["coins_earned"] = int(data["stats"].get("coins_earned", 0)) + n
	mark_dirty()
	coins_changed.emit(coins)


func spend_coins(n: int) -> bool:
	if n < 0 or coins < n:
		return false
	coins -= n
	data["coins"] = coins
	if data.has("stats"):
		data["stats"]["coins_spent"] = int(data["stats"].get("coins_spent", 0)) + n
	mark_dirty()
	coins_changed.emit(coins)
	return true


# ------------------------------------------------------------------------------------------------ items

func is_owned(kind: String, id: String) -> bool:
	var o: Dictionary = data.get("owned", {})
	return (o.get(kind, []) as Array).has(id)


func own(kind: String, id: String) -> void:
	if is_owned(kind, id) or not GameData.has_item(kind, id):
		return
	if not data["owned"].has(kind):
		data["owned"][kind] = []
	data["owned"][kind].append(id)
	data["stats"]["items_owned"] = owned_count()
	if GameData.DEFAULTS.get(kind, "") != id:
		var newl: Array = _new_list()
		var key := "%s:%s" % [kind, id]
		if not newl.has(key):
			newl.append(key)
	mark_dirty()


## v1.2 "NEW" markers for items acquired but not yet looked at in the Collection.
func _new_list() -> Array:
	var pr := section("profile")
	if not (pr.get("new") is Array):
		pr["new"] = []
	return pr["new"]


func is_new(kind: String, id: String) -> bool:
	return _new_list().has("%s:%s" % [kind, id])


func new_count(kind: String = "") -> int:
	var n := 0
	for k in _new_list():
		if kind == "" or str(k).begins_with(kind + ":"):
			n += 1
	return n


## Clears the NEW markers of one kind ("" = all).
func mark_seen(kind: String = "") -> void:
	var l := _new_list()
	var before := l.size()
	for i in range(l.size() - 1, -1, -1):
		if kind == "" or str(l[i]).begins_with(kind + ":"):
			l.remove_at(i)
	if l.size() != before:
		mark_dirty()


func owned_count() -> int:
	var n := 0
	for k in GameData.KINDS:
		n += (data.get("owned", {}).get(k, []) as Array).size()
	return n


## Can the item be bought with coins right now? (locked, coin-unlockable)
func can_buy(kind: String, id: String) -> bool:
	if is_owned(kind, id):
		return false
	var it: Dictionary = GameData.get_item(kind, id)
	return it.get("unlock", "") == "coins" and coins >= int(it.get("price", 0))


## Buys a coin item. Returns true on success (coins spent, item owned). Does not equip.
func purchase(kind: String, id: String) -> bool:
	if is_owned(kind, id) or not GameData.has_item(kind, id):
		return false
	var it: Dictionary = GameData.get_item(kind, id)
	if it.get("unlock", "") != "coins":
		return false
	if not spend_coins(int(it.get("price", 0))):
		return false
	own(kind, id)
	mark_dirty(true)
	return true


func equipped(kind: String) -> String:
	var e: Dictionary = data.get("equipped", {})
	return str(e.get(kind, GameData.DEFAULTS.get(kind, "")))


func equip(kind: String, id: String) -> void:
	if not is_owned(kind, id):
		return
	if equipped(kind) == id:
		return
	data["equipped"][kind] = id
	mark_dirty()
	equipped_changed.emit(kind, id)


# ------------------------------------------------------------------------------------------------ flags

## Generic flags (tutorial seen etc.)
## v1.2: free-form persistent sections owned by feature modules ("adventure", "powerups", "pass", ...).
## Returns the live dictionary (created on first use and kept by load/migration); call mark_dirty() after
## changing it. reset_all() clears every section. Values round-trip through JSON: ints come back as ints
## (see _clean_numbers), nested Dictionaries/Arrays are fine, Vector2/Color are not.
func section(p_name: String) -> Dictionary:
	if not (data.get("ext") is Dictionary):
		data["ext"] = {}
	var ext: Dictionary = data["ext"]
	if not (ext.get(p_name) is Dictionary):
		ext[p_name] = {}
	return ext[p_name]


func get_flag(p_name: String) -> bool:
	return bool(data.get("flags", {}).get(p_name, false))


func set_flag(p_name: String, value: bool = true) -> void:
	if not data.has("flags"):
		data["flags"] = {}
	if bool(data["flags"].get(p_name, false)) == value:
		return
	data["flags"][p_name] = value
	mark_dirty()


func set_best_score(v: int) -> void:
	best_score = v
	data["best_score"] = v
	mark_dirty()
