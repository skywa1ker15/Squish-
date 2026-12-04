extends SceneTree
## Meta tests: save round-trip, corrupt-save recovery, migration, buy/equip, missions, achievements,
## daily challenge determinism/completion/streak, daily login reward streak.
## Run: godot --headless --path . -s res://tests/test_meta.gd

const TEST_PATH := "user://test_meta_save.json"

var _fails := 0
var Save: Node
var Progress: Node
var GameData: Node


func check(cond: bool, what: String) -> void:
	if cond:
		print("PASS ", what)
	else:
		_fails += 1
		print("FAIL ", what)


func _initialize() -> void:
	await process_frame
	Save = root.get_node("Save")
	Progress = root.get_node("Progress")
	GameData = root.get_node("GameData")
	_cleanup_files()
	Save.save_path = TEST_PATH
	Save.persist = true
	Save.reset_all()
	test_catalog()
	test_save_roundtrip()
	test_corrupt_recovery()
	test_migration()
	test_buy_equip()
	test_missions()
	test_achievements()
	test_daily_challenge()
	test_login_rewards()
	_cleanup_files()
	print("RESULT: %s (%d failures)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(1 if _fails > 0 else 0)


func _cleanup_files() -> void:
	for p in [TEST_PATH, TEST_PATH + ".tmp", TEST_PATH.get_basename() + ".bak.json"]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)


func _date(base_unix: int, day_offset: int) -> Dictionary:
	var d := Time.get_date_dict_from_unix_time(base_unix + day_offset * 86400)
	return {"year": d["year"], "month": d["month"], "day": d["day"]}


func test_catalog() -> void:
	check(GameData.items("skin").size() == 20, "20 skins")
	check(GameData.items("eyes").size() == 10, "10 eyes")
	check(GameData.items("trail").size() == 10, "10 trails")
	check(GameData.items("effect").size() == 6, "6 effects")
	check(GameData.items("theme").size() == 10, "10 themes")
	var pats := {}
	for s in GameData.items("skin"):
		pats[s["pattern"]] = true
	check(pats.size() == 13, "all 13 skin patterns used (%d)" % pats.size())
	check(GameData.get_item("skin", "classic")["unlock"] == "default", "classic is default")
	var ids_ok := true
	for i in GameData.EYE_IDS:
		ids_ok = ids_ok and GameData.has_item("eyes", i)
	for i in GameData.TRAIL_IDS:
		ids_ok = ids_ok and GameData.has_item("trail", i)
	for i in GameData.EFFECT_IDS:
		ids_ok = ids_ok and GameData.has_item("effect", i)
	for i in GameData.THEME_IDS:
		ids_ok = ids_ok and GameData.has_item("theme", i)
	check(ids_ok, "catalog covers every fixed id")
	var special_ok := true
	for k in GameData.KINDS:
		for it in GameData.items(k):
			var u: String = it["unlock"]
			if u.begins_with("achievement:"):
				special_ok = special_ok and not GameData.achievement_info(u.substr(12)).is_empty()
	check(special_ok, "achievement unlocks reference real achievements")
	check(GameData.MISSIONS.size() >= 28, "~30 mission templates (%d)" % GameData.MISSIONS.size())
	check(GameData.ACHIEVEMENTS.size() >= 24, "~24 achievements (%d)" % GameData.ACHIEVEMENTS.size())
	var mods_ok := true
	for m in GameData.MODIFIER_IDS:
		mods_ok = mods_ok and GameData.modifier_info(m)["desc"] != ""
	check(mods_ok, "modifier_info for all modifiers")
	var cheapest := 1 << 30
	for k in GameData.KINDS:
		for it in GameData.items(k):
			if it["unlock"] == "coins":
				cheapest = mini(cheapest, int(it["price"]))
	check(cheapest >= 80 and cheapest <= 160, "cheapest item affordable in 2-3 runs (%d)" % cheapest)


func test_save_roundtrip() -> void:
	Save.reset_all()
	Save.add_coins(1234)
	Save.own("skin", "lime")
	Save.equip("skin", "lime")
	Save.set_setting("music_volume", 0.3)
	Save.set_setting("left_handed", true)
	Save.set_flag("tutorial_seen", true)
	Save.set_best_score(4321)
	Save.flush()
	check(FileAccess.file_exists(TEST_PATH), "save file written")
	check(not FileAccess.file_exists(TEST_PATH + ".tmp"), "temp file renamed away")
	# scramble memory, then reload
	Save.coins = 0
	Save.data["equipped"]["skin"] = "classic"
	Save.load_game()
	check(Save.last_load_status == "ok", "load status ok")
	check(Save.coins == 1234 and typeof(Save.coins) == TYPE_INT, "coins round-trip as int")
	check(Save.best_score == 4321, "best score round-trip")
	check(Save.is_owned("skin", "lime") and Save.equipped("skin") == "lime", "owned/equipped round-trip")
	check(is_equal_approx(float(Save.get_setting("music_volume")), 0.3), "float setting round-trip")
	check(Save.get_setting("left_handed") == true, "bool setting round-trip")
	check(Save.get_flag("tutorial_seen"), "flag round-trip")
	check(typeof(Save.data["stats"]["games_played"]) == TYPE_INT, "stat ints stay ints")
	check(Save.get_setting("sfx_volume") != null, "defaults present")


func test_corrupt_recovery() -> void:
	Save.reset_all()
	Save.add_coins(500)
	Save.flush()          # main = 500
	Save.add_coins(100)
	Save.flush()          # main = 600, backup = 500
	check(FileAccess.file_exists(TEST_PATH.get_basename() + ".bak.json"), "backup file kept")
	var f := FileAccess.open(TEST_PATH, FileAccess.WRITE)
	f.store_string("{ this is : not json ]")
	f.close()
	Save.load_game()
	check(Save.last_load_status == "backup", "corrupt main falls back to backup")
	check(Save.coins == 500, "backup data restored (%d)" % Save.coins)
	# both broken -> fresh defaults, no crash
	for p in [TEST_PATH, TEST_PATH.get_basename() + ".bak.json"]:
		var g := FileAccess.open(p, FileAccess.WRITE)
		g.store_string("garbage")
		g.close()
	Save.load_game()
	check(Save.last_load_status == "reset" and Save.coins == 0, "unrecoverable save resets to defaults")
	check(Save.is_owned("skin", "classic") and Save.equipped("theme") == "candy", "defaults owned/equipped")
	# empty file
	var h := FileAccess.open(TEST_PATH, FileAccess.WRITE)
	h.store_string("")
	h.close()
	Save.load_game()
	check(Save.data.has("stats"), "empty file handled")


func test_migration() -> void:
	var old := {"version": 0, "coins": 77.0, "owned": {"skin": ["lime", "not_a_skin"]}, "equipped": {"skin": "not_a_skin"},
		"settings": {"music_volume": 0.5, "unknown_setting": 3}, "extra_future_key": {"a": 1.0}}
	var f := FileAccess.open(TEST_PATH, FileAccess.WRITE)
	f.store_string(JSON.stringify(old))
	f.close()
	Save.load_game()
	check(Save.coins == 77, "migrated coins")
	check(Save.is_owned("skin", "classic") and Save.is_owned("skin", "lime"), "default re-added, valid owned kept")
	check(not Save.is_owned("skin", "not_a_skin"), "unknown item dropped")
	check(Save.equipped("skin") == "classic", "invalid equip falls back to default")
	check(Save.equipped("eyes") == "classic" and Save.data["stats"].has("deaths_by_cause"), "missing sections defaulted")
	check(int(Save.data["version"]) == Save.SAVE_VERSION, "version bumped")
	check(Save.data.has("extra_future_key"), "unknown keys preserved")


func test_buy_equip() -> void:
	Save.reset_all()
	Save.add_coins(50)
	check(not Save.purchase("skin", "lime"), "insufficient coins: purchase refused")
	check(Save.coins == 50 and not Save.is_owned("skin", "lime"), "insufficient coins: nothing changed")
	Save.add_coins(450)
	check(Save.purchase("skin", "lime"), "purchase succeeds")
	check(Save.coins == 400 and Save.is_owned("skin", "lime"), "coins spent and item owned")
	check(not Save.purchase("skin", "lime"), "cannot buy twice")
	check(not Save.purchase("skin", "starlight"), "achievement item not buyable")
	Save.equip("skin", "blueberry")
	check(Save.equipped("skin") == "classic", "cannot equip unowned")
	var got := []
	var cb := func(k: String, id: String) -> void: got.append([k, id])
	Save.equipped_changed.connect(cb)
	Save.equip("skin", "lime")
	Save.equipped_changed.disconnect(cb)
	check(Save.equipped("skin") == "lime" and got.size() == 1, "equip owned item + signal")
	check(not Save.spend_coins(10000) and Save.spend_coins(100) and Save.coins == 300, "spend_coins")


func _set_missions(specs: Array) -> void:
	var act: Array = []
	var serial := 100
	for s in specs:
		serial += 1
		act.append({"tid": s[0], "target": s[1], "reward": s[2], "progress": 0, "done": false, "tier": 0, "serial": serial})
	Save.data["missions"]["active"] = act


func test_missions() -> void:
	Save.reset_all()
	check(Progress.get_active_missions().size() == 3, "3 active missions after reset")
	_set_missions([["droplets_run", 30, 40], ["combo_run", 10, 35], ["games_total", 2, 35]])
	var completed_sig := []
	var cb := func(m: Dictionary) -> void: completed_sig.append(m)
	Progress.mission_completed.connect(cb)
	Progress.begin_run("endless")
	for i in 29:
		Progress.track("droplet")
	var ms: Array = Progress.get_active_missions()
	check(int(ms[0]["progress"]) == 29 and not ms[0]["done"], "per-run mission progress live")
	var c0: int = Save.coins
	Progress.track("droplet")
	ms = Progress.get_active_missions()
	check(ms[0]["done"] and Save.coins == c0 + 40, "mission completes mid-run and pays")
	check(completed_sig.size() == 1, "mission_completed emitted")
	Progress.track("combo", 7)
	ms = Progress.get_active_missions()
	check(int(ms[1]["progress"]) == 7, "max-type mission tracks best value")
	var res: Dictionary = Progress.end_run({"mode": "endless", "score": 500, "time": 40, "droplets": 30, "best_combo": 7, "coins": 12})
	check(res["missions"].size() == 1 and res["missions"][0]["id"] == "droplets_run", "end_run reports completed missions")
	ms = Progress.get_active_missions()
	check(ms.size() == 3, "still 3 missions after refill")
	check(ms[0]["id"] != "droplets_run", "completed mission replaced")
	check(int(ms[2]["progress"]) == 1, "cumulative mission counted 1 game")
	check(int(ms[1]["progress"]) == 7 and not ms[1]["done"], "unfinished per-run mission keeps best")
	# second run: cumulative completes at end_run; per-run reconciles from run summary (no live tracking)
	Progress.begin_run("endless")
	res = Progress.end_run({"mode": "endless", "score": 300, "time": 20, "droplets": 3, "best_combo": 12, "coins": 5})
	var ids := []
	for m in res["missions"]:
		ids.append(m["id"])
	check(ids.has("games_total") and ids.has("combo_run"), "end-of-run reconciliation completes missions %s" % str(ids))
	Progress.mission_completed.disconnect(cb)
	check(int(Save.data["stats"]["missions_completed"]) == 3, "missions_completed stat")
	# templates generate valid descriptions
	var ok := true
	for t in GameData.MISSIONS:
		_set_missions([[t["id"], t["targets"][0], 10]])
		var pm: Dictionary = Progress.get_active_missions()[0]
		ok = ok and str(pm["desc"]).find("%") == -1 and str(pm["desc"]).length() > 5
	check(ok, "all mission templates format")
	Save.data["missions"]["active"] = []
	check(Progress.get_active_missions().size() == 3, "refill from empty")


func test_achievements() -> void:
	Save.reset_all()
	var unlocked := []
	var cb := func(k: String, id: String) -> void: unlocked.append(k + ":" + id)
	Progress.item_unlocked.connect(cb)
	Progress.begin_run("endless")
	Progress.track("combo", 25)
	check(Save.data["achievements"].has("combo_25") and Save.data["achievements"].has("combo_10"), "combo achievements unlock live")
	check(Save.is_owned("skin", "starlight") and unlocked.has("skin:starlight"), "achievement cosmetic unlock")
	var res: Dictionary = Progress.end_run({"mode": "endless", "score": 10500, "time": 65, "droplets": 40, "rares": 2,
		"best_combo": 25, "splits": 1, "hits": 2, "distance": 30000.0, "coins": 40, "death_cause": "spinner"})
	var aids := []
	for a in res["achievements"]:
		aids.append(a["id"])
	check(aids.has("first_squish") and aids.has("score_10k") and aids.has("survive_60"), "end_run achievements %s" % str(aids))
	check(Save.is_owned("skin", "magma"), "best_score unlock (magma)")
	var has_unlock := false
	for u in res["unlocks"]:
		if u["id"] == "magma":
			has_unlock = true
	check(has_unlock, "unlocks listed in end_run result")
	check(res["new_best"] and res["best"] == 10500 and Save.best_score == 10500, "new best recorded")
	var st: Dictionary = Progress.get_stats()
	check(st["games_played"] == 1 and st["total_droplets"] == 40 and st["deaths_by_cause"].get("spinner", 0) == 1, "stats updated")
	check(int(st["achievements_unlocked"]) == Save.data["achievements"].size(), "achievement count stat")
	var list: Array = Progress.get_achievements()
	check(list.size() == GameData.ACHIEVEMENTS.size(), "get_achievements lists all")
	var prog_ok := true
	for a in list:
		if a["id"] == "drops_500":
			prog_ok = a["progress"] == 40 and not a["unlocked"]
	check(prog_ok, "achievement progress reported")
	Progress.item_unlocked.disconnect(cb)
	# not new best
	Progress.begin_run("endless")
	res = Progress.end_run({"mode": "endless", "score": 100, "time": 5})
	check(not res["new_best"] and res["best"] == 10500, "no new best on lower score")


func test_daily_challenge() -> void:
	Save.reset_all()
	var d1 := {"year": 2026, "month": 12, "day": 4}
	var a: Dictionary = Progress.daily_challenge_for(d1)
	var b: Dictionary = Progress.daily_challenge_for(d1)
	check(a == b, "daily challenge deterministic for a date")
	check(a["date_key"] == "2026-12-04", "date key")
	check(GameData.THEME_IDS.has(a["theme"]) and GameData.MODIFIER_IDS.has(a["modifier"]) and a["modifier"] != "none", "valid theme/modifier")
	check(int(a["target"]) > 0 and int(a["reward"]) >= 150 and str(a["desc"]) != "", "objective/reward")
	var differs := 0
	var seeds := {}
	for i in 14:
		var c: Dictionary = Progress.daily_challenge_for(_date(Time.get_unix_time_from_datetime_dict({"year": 2026, "month": 12, "day": 4, "hour": 12}), i))
		seeds[c["seed"]] = true
		if c["theme"] != a["theme"] or c["modifier"] != a["modifier"] or c["objective"] != a["objective"]:
			differs += 1
	check(seeds.size() == 14 and differs >= 12, "daily rotates over days (%d differ)" % differs)
	# completion & reward once per day
	Progress.date_override = d1
	var dc: Dictionary = Progress.get_daily_challenge()
	var run := {"mode": "daily", "score": 0, "time": 0, "droplets": 0, "best_combo": 0, "splits": 0}
	var key: String = {"score": "score", "droplets": "droplets", "time": "time", "combo": "best_combo", "splits": "splits"}[dc["objective"]]
	check(not Progress.daily_objective_met(run), "objective not met by empty run")
	run[key] = int(dc["target"])
	check(Progress.daily_objective_met(run), "objective met at target")
	var c0: int = Save.coins
	Progress.begin_run("daily")
	var res: Dictionary = Progress.end_run(run)
	check(res["daily_reward"] == dc["reward"] and Save.coins >= c0 + int(dc["reward"]), "daily reward paid")
	check(Progress.get_daily_challenge()["completed"], "daily marked completed")
	Progress.begin_run("daily")
	res = Progress.end_run(run)
	check(res["daily_reward"] == 0, "daily reward only once per day")
	# streak: consecutive days, then a gap
	var base := Time.get_unix_time_from_datetime_dict({"year": 2026, "month": 12, "day": 4, "hour": 12})
	for i in range(1, 5):
		Progress.date_override = _date(base, i)
		var dci: Dictionary = Progress.get_daily_challenge()
		var r2 := {"mode": "daily", "daily_objective_met": true, "score": 1}
		Progress.begin_run("daily")
		var rr: Dictionary = Progress.end_run(r2)
		check(rr["daily_reward"] == dci["reward"], "day %d reward" % (i + 1))
	check(int(Save.data["daily"]["streak"]) == 5, "daily streak 5")
	check(Save.is_owned("skin", "aurora"), "daily_streak:5 unlock")
	Progress.date_override = _date(base, 7)
	check(Progress.daily_streak() == 0, "streak lapses after a missed day")
	Progress.begin_run("daily")
	Progress.end_run({"mode": "daily", "daily_objective_met": true})
	check(int(Save.data["daily"]["streak"]) == 1, "streak restarts at 1")
	check(int(Save.data["stats"]["daily_completed"]) == 6, "daily_completed stat")
	Progress.date_override = {}


func test_login_rewards() -> void:
	Save.reset_all()
	var base := Time.get_unix_time_from_datetime_dict({"year": 2027, "month": 2, "day": 25, "hour": 12})
	Progress.date_override = _date(base, 0)
	check(Progress.can_claim_daily_reward() and Progress.daily_reward_day() == 1, "first login: day 1 claimable")
	var r: Dictionary = Progress.claim_daily_reward()
	check(r["day"] == 1 and r["coins"] == 30 and Save.coins == 30, "day 1 reward")
	check(not Progress.can_claim_daily_reward() and Progress.claim_daily_reward().is_empty(), "no double claim")
	check(Progress.daily_reward_day() == 1 and Progress.daily_reward_claimed_count() == 1, "calendar shows day 1 claimed")
	Progress.date_override = _date(base, 1)
	check(Progress.daily_reward_day() == 2, "next day -> day 2")
	Progress.claim_daily_reward()
	Progress.date_override = _date(base, 3)
	check(Progress.daily_reward_day() == 1 and Progress.daily_reward_claimed_count() == 0, "missed day resets to day 1")
	var coins_before: int = Save.coins
	var item := {}
	for i in 7:
		Progress.date_override = _date(base, 3 + i)
		var rr: Dictionary = Progress.claim_daily_reward()
		check(rr["day"] == i + 1, "streak day %d (crosses month end)" % (i + 1))
		if rr["day"] == 7:
			item = rr["item"]
	check(Save.coins == coins_before + 30 + 40 + 50 + 60 + 80 + 100 + 150, "7-day coins")
	check(not item.is_empty() and Save.is_owned(item["kind"], item["id"]), "day 7 gives a cosmetic (%s)" % str(item))
	Progress.date_override = _date(base, 10)
	check(Progress.daily_reward_day() == 1, "cycle restarts after day 7")
	Progress.date_override = {}
