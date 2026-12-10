extends SceneTree
## Meta tests: save round-trip, corrupt-save recovery, migration, buy/equip, missions, achievements,
## daily challenge determinism/completion/streak, daily login reward streak,
## v1.1: player level / XP, goal ladder, Goo Capsule (no dupes, coins, tokens, pity), new missions & rerolls,
## Graphics quality setting.
## v1.2: hats catalog, v1.1 -> v1.2 save migration, Goo Pass tiers & season rollover, chests (odds, 4 h free timer,
## inventory), power-up upgrades, weekly challenges rotation, grant_reward keys, comeback gift, titles, shop deals,
## adventure end_run, adventure track() events.
## Run: godot --headless --path . -s res://tests/test_meta.gd

const TEST_PATH := "user://test_meta_save.json"

var _fails := 0
var Save: Node
var Progress: Node
var GameData: Node
var Notify: Node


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
	Notify = root.get_node("Notify")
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
	test_levels()
	test_goals()
	test_capsule()
	test_new_missions()
	test_reroll()
	test_quality()
	test_end_run_contract()
	test_v12_migration()
	test_pass()
	test_chests()
	test_powerups()
	test_weekly()
	test_grant_reward()
	test_comeback_titles_deals()
	test_adventure_meta()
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
	check(GameData.items("skin").size() == 43, "43 skins (26 + 17 v1.2)")
	check(GameData.items("hat").size() == 21 and GameData.KINDS.has("hat"), "21 hats incl. 'none'")
	check(GameData.get_item("hat", "none")["unlock"] == "default", "no hat is the default")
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
	check(GameData.MISSIONS.size() >= 42, "mission templates incl. v1.1 (%d)" % GameData.MISSIONS.size())
	check(GameData.ACHIEVEMENTS.size() >= 36, "achievements incl. v1.1 (%d)" % GameData.ACHIEVEMENTS.size())
	var evs := {}
	for m in GameData.MISSIONS:
		evs[m["event"]] = true
	var all_ev := true
	for e in ["near_miss", "dash", "smash", "perfect", "fever", "zone", "zone_reached", "event"]:
		all_ev = all_ev and evs.has(e)
	check(all_ev, "missions cover near_miss/dash/smash/perfect/fever/zone/event")
	var lvl_items := 0
	var cap_items := 0
	for it in GameData.items("skin"):
		if str(it["unlock"]).begins_with("level:"):
			lvl_items += 1
		if it["unlock"] == "capsule":
			cap_items += 1
	check(lvl_items >= 3 and cap_items >= 3, "level-milestone & capsule-exclusive skins (%d, %d)" % [lvl_items, cap_items])
	check(GameData.unlock_text(GameData.get_item("skin", "nebula")).find("Capsule") >= 0, "capsule unlock text")
	check(GameData.unlock_text(GameData.get_item("skin", "obsidian")).find("level 10") >= 0, "level unlock text")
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
	Progress._rng.seed = 424242   # refills are random: keep this test deterministic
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
		_set_missions([[t["id"], Progress.mission_target(t, 0), 10]])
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
	# v1.2 streak shield: one missed day per (Monday-based) week is forgiven
	check(Progress.streak_shield_ready("login"), "streak shield ready")
	Progress.date_override = _date(base, 3)
	check(Progress.daily_reward_day() == 3, "one missed day is forgiven by the streak shield (Feb 27 missed)")
	check(Progress.claim_daily_reward()["day"] == 3, "day 3 claimed after the shielded miss (crosses month end)")
	Progress.date_override = _date(base, 4)
	Progress.claim_daily_reward()   # Mon Mar 1: day 4, new week
	Progress.date_override = _date(base, 6)   # missed Tue: this week's shield
	check(Progress.claim_daily_reward()["day"] == 5, "new week: shield available again")
	check(not Progress.streak_shield_ready("login"), "shield used this week")
	Progress.date_override = _date(base, 8)   # missed Thu: second miss in the same week
	check(Progress.daily_reward_day() == 1 and Progress.daily_reward_claimed_count() == 0, "second missed day in a week resets to day 1")
	var coins_before: int = Save.coins
	var item := {}
	for i in 7:
		Progress.date_override = _date(base, 8 + i)
		var rr: Dictionary = Progress.claim_daily_reward()
		check(rr["day"] == i + 1, "streak day %d" % (i + 1))
		if rr["day"] == 7:
			item = rr["item"]
	check(Save.coins == coins_before + 30 + 40 + 50 + 60 + 80 + 100 + 150, "7-day coins")
	check(not item.is_empty() and Save.is_owned(item["kind"], item["id"]), "day 7 gives a cosmetic (%s)" % str(item))
	Progress.date_override = _date(base, 15)
	check(Progress.daily_reward_day() == 1, "cycle restarts after day 7")
	Progress.date_override = {}


func _run(score: int, extra: Dictionary = {}) -> Dictionary:
	Progress.begin_run("endless")
	var r := {"mode": "endless", "score": score, "time": 40.0, "droplets": 20, "best_combo": 5, "coins": 0}
	r.merge(extra, true)
	return Progress.end_run(r)


func test_levels() -> void:
	Save.reset_all()
	var li: Dictionary = Progress.get_level_info()
	check(li.has("level") and li.has("xp") and li.has("xp_next") and li["level"] == 1 and li["xp"] == 0, "get_level_info keys %s" % str(li))
	# curve: increasing, smooth, early levels cheap
	var mono := true
	for l in range(1, 60):
		mono = mono and GameData.xp_for_level(l + 1) > GameData.xp_for_level(l)
	check(mono, "xp curve strictly increasing")
	check(GameData.xp_for_level(1) <= 60 and GameData.xp_for_level(2) <= 200 and GameData.xp_for_level(30) > 3000, "xp curve shape")
	# a weak first run still reaches level 2
	var res := _run(150, {"droplets": 3, "time": 8.0})
	check(int(res["level"]) == 2 and res["level_ups"].size() == 1, "first run -> level 2 (%d)" % int(res["level"]))
	check(int(res["xp_gained"]) > 0 and res["xp_breakdown"].size() > 0, "xp_gained + breakdown")
	var lu: Dictionary = res["level_ups"][0]
	check(lu.has("level") and lu.has("reward_text") and str(lu["reward_text"]).find("Goo") >= 0, "level-up reward text '%s'" % lu.get("reward_text", ""))
	# typical early run: level every ~2-3 runs
	var runs := 0
	var start_lvl := int(Progress.get_level_info()["level"])
	while int(Progress.get_level_info()["level"]) < start_lvl + 3 and runs < 30:
		_run(1800, {"droplets": 45, "time": 60.0, "near_misses": 4})
		runs += 1
	check(runs >= 3 and runs <= 9, "early levels take ~1-3 runs each (%d runs for 3 levels)" % runs)
	# XP from new skill keys
	var base: Array = Progress.run_xp_breakdown({"score": 1000, "time": 30.0, "droplets": 10})
	var skill: Array = Progress.run_xp_breakdown({"score": 1000, "time": 30.0, "droplets": 10, "near_misses": 5, "perfects": 2,
		"smashes": 3, "fevers": 1, "zones": 3, "events": 2})
	var sum := func(a: Array) -> int:
		var t := 0
		for e in a:
			t += int(e[1])
		return t
	check(int(sum.call(skill)) == int(sum.call(base)) + 5 * 3 + 2 * 6 + 3 * 4 + 15 + 2 * 30 + 2 * 20, "skill/zone/event XP")
	# rewards on every level: coins + tokens (every 3rd) + milestone cosmetics
	Save.reset_all()
	var c0: int = Save.coins
	var total_need := 0
	for l in range(1, 10):
		total_need += GameData.xp_for_level(l)
	var ups: Array = Progress.add_xp(total_need)
	check(ups.size() == 9 and int(Progress.get_level_info()["level"]) == 10, "add_xp rolls over 9 levels")
	var coins_exp := 0
	for l in range(2, 11):
		coins_exp += int(GameData.level_rewards(l)["coins"])
	check(Save.coins - c0 == coins_exp, "level coins paid (%d)" % (Save.coins - c0))
	check(Progress.capsule_tokens() >= 3, "capsule tokens from levels (%d)" % Progress.capsule_tokens())
	check(Save.is_owned("skin", "obsidian"), "level 10 milestone skin granted")
	var titled := false
	for u in ups:
		if str(u["title"]) != "":
			titled = true
	check(titled and GameData.level_title(10) == "Goo Guru", "new titles on milestone levels")
	# the menu's tick-up bookkeeping
	var seen: Dictionary = Progress.consume_seen_level()
	check(int(seen["level"]) == 1, "seen level is the previous state")
	seen = Progress.consume_seen_level()
	check(int(seen["level"]) == 10, "seen level updated after consume")
	Notify.clear_all()


func test_goals() -> void:
	Save.reset_all()
	var g: Dictionary = Progress.get_next_goal()
	check(int(g["score"]) == 1000 and int(g["reward"]) > 0 and str(g["text"]).find("1,000") >= 0, "first goal 1k %s" % str(g))
	check(GameData.goal_above(1000) == 2500 and GameData.goal_above(7500) == 10000 and GameData.goal_above(100000) == 125000, "goal ladder")
	var c0: int = Save.coins
	var res := _run(5200)
	var beaten: Array = res["goals_beaten"]
	check(beaten.size() == 3 and int(res["goal_reward"]) == GameData.goal_reward(1000) + GameData.goal_reward(2500) + GameData.goal_reward(5000), "beating goals pays each rung once")
	check(Save.coins - c0 >= int(res["goal_reward"]), "goal coins added")
	check(int(res["next_goal"]["score"]) == 7500, "next goal after 5,200 is 7,500")
	res = _run(5300)
	check(res["goals_beaten"].is_empty(), "no double goal payout")
	# legacy save: goals below the best are not paid retroactively
	Save.reset_all()
	Save.set_best_score(12000)
	Save.data["goals"]["claimed"] = -1
	Progress._ensure_meta()
	check(int(Progress.get_next_goal()["score"]) == 15000, "legacy best -> next goal 15k")
	res = _run(3000)
	check(res["goals_beaten"].is_empty(), "legacy: no retroactive payout")


func test_capsule() -> void:
	Save.reset_all()
	check(not Progress.can_open_capsule(false) and Progress.open_capsule(false).is_empty(), "capsule needs coins")
	check(not Progress.can_open_capsule(true), "capsule needs a token")
	var odds: Dictionary = Progress.capsule_odds()
	var tot := 0.0
	for r in odds:
		tot += float(odds[r])
	check(absf(tot - 100.0) < 0.01 and odds.has("legendary"), "odds sum to 100%% (%s)" % str(odds))
	var pool0: Array = Progress.capsule_pool()
	var has_excl := false
	var has_bad := false
	for e in pool0:
		var u := str(GameData.get_item(e["kind"], e["id"])["unlock"])
		has_excl = has_excl or u == "capsule"
		has_bad = has_bad or (u != "coins" and u != "capsule")
	check(has_excl and not has_bad, "pool = coin items + capsule exclusives only")
	Save.add_coins(Progress.capsule_price())
	var r: Dictionary = Progress.open_capsule(false)
	check(not r.is_empty() and Save.coins == 0 and Save.is_owned(r["kind"], r["id"]), "coin capsule: price deducted, item owned")
	check(r["paid"] == "coins" and int(Save.data["stats"]["capsules_opened"]) == 1, "capsule stats")
	Progress.add_capsule_tokens(2)
	r = Progress.open_capsule(true)
	check(not r.is_empty() and Progress.capsule_tokens() == 1 and Save.coins == 0, "token capsule: token used, coins untouched")
	# open everything: never a duplicate, pool shrinks by one each time
	Save.add_coins(Progress.capsule_price() * 200)
	var seen := {}
	var dup := false
	var n: int = Progress.capsule_pool().size()
	var opened := 0
	var pity_ok := true
	var since_epic := 0
	while Progress.can_open_capsule(false):
		var rr: Dictionary = Progress.open_capsule(false)
		var key := "%s:%s" % [rr["kind"], rr["id"]]
		if seen.has(key):
			dup = true
		seen[key] = true
		opened += 1
		var epic_plus: bool = rr["rarity"] == "epic" or rr["rarity"] == "legendary"
		since_epic = 0 if epic_plus else since_epic + 1
		if since_epic >= GameData.CAPSULE_PITY and Progress.capsule_odds().has("epic"):
			pity_ok = false
		if opened > 200:
			break
	check(not dup and opened == n, "no duplicates until everything is owned (%d / %d)" % [opened, n])
	check(pity_ok, "pity: epic+ at least every %d capsules" % GameData.CAPSULE_PITY)
	check(Progress.capsule_pool().is_empty() and Progress.open_capsule(true).is_empty(), "complete collection: capsule refuses")
	check(Save.data["achievements"].has("capsule_10"), "capsule achievement")
	Notify.clear_all()


func test_new_missions() -> void:
	Save.reset_all()
	_set_missions([["near_run", 5, 30], ["zone_run", 3, 40], ["fever_total", 2, 40]])
	Progress.begin_run("endless")
	for i in 5:
		Progress.track("near_miss")
	var ms: Array = Progress.get_active_missions()
	check(ms[0]["done"], "near-miss mission completes live")
	Progress.track("zone", 2)
	ms = Progress.get_active_missions()
	check(int(ms[1]["progress"]) == 2 and not ms[1]["done"], "zone mission tracks zone reached")
	Progress.track("zone", 3)
	Progress.track("fever")
	ms = Progress.get_active_missions()
	check(ms[1]["done"] and int(ms[2]["progress"]) == 1, "zone 3 reached; fever counted")
	var res: Dictionary = Progress.end_run({"mode": "endless", "score": 900, "time": 50, "near_misses": 5, "fevers": 1,
		"zones": 3, "smashes": 2, "perfects": 1, "dashes": 3, "events": 1})
	var st: Dictionary = Progress.get_stats()
	check(int(st["total_near_misses"]) == 5 and int(st["total_fevers"]) == 1 and int(st["best_zone"]) == 3, "new stats from run")
	check(int(st["total_zones"]) == 2 and int(st["total_smashes"]) == 2 and int(st["total_perfects"]) == 1 and int(st["total_events"]) == 1, "zone/smash/perfect/event stats")
	check(res["missions"].size() == 2, "end_run lists the 2 completed missions")
	# reconciliation from the run summary alone (game didn't call track)
	_set_missions([["smash_run", 3, 30], ["perfect_run", 2, 30], ["event_run", 1, 30]])
	Progress.begin_run("endless")
	res = Progress.end_run({"mode": "endless", "score": 100, "smashes": 3, "perfects": 2, "events": 1})
	check(res["missions"].size() == 3, "smash/perfect/event missions reconcile at end_run")
	# availability: new mechanics only once seen
	Save.reset_all()
	var t_zone: Dictionary = GameData.mission_template("zone_run")
	var t_near: Dictionary = GameData.mission_template("near_run")
	check(not Progress._template_available(t_zone) and not Progress._template_available(t_near), "new player: no zone / near-miss missions yet")
	Save.data["stats"]["total_zones"] = 1
	Save.data["stats"]["games_played"] = 5
	check(Progress._template_available(t_zone) and Progress._template_available(t_near), "offered once seen")
	# high-score challenge scales with the best
	Save.set_best_score(10000)
	var t_best: Dictionary = GameData.mission_template("best_challenge")
	check(Progress.mission_target(t_best, 2) == 9500 and Progress.mission_target(t_best, 3) == 11000, "best-score challenge targets")
	# achievements for the new stats
	Save.reset_all()
	Progress.begin_run("endless")
	for i in 100:
		Progress.track("near_miss")
	check(Save.data["achievements"].has("near_100"), "near-miss achievement unlocks live")
	Progress.end_run({"mode": "endless", "score": 10, "zones": 3})
	check(Save.data["achievements"].has("zone_3"), "zone achievement")
	Notify.clear_all()


func test_reroll() -> void:
	Save.reset_all()
	var base := Time.get_unix_time_from_datetime_dict({"year": 2027, "month": 3, "day": 10, "hour": 12})
	Progress.date_override = _date(base, 0)
	_set_missions([["droplets_run", 30, 30], ["combo_run", 10, 35], ["games_total", 2, 35]])
	check(Progress.can_reroll_mission(), "free reroll available")
	var before: Array = Progress.get_active_missions()
	var m: Dictionary = Progress.reroll_mission(1)
	var after: Array = Progress.get_active_missions()
	check(not m.is_empty() and after[1]["id"] != before[1]["id"] and after[0]["id"] == before[0]["id"], "reroll replaces only that mission")
	var ids := {}
	for x in after:
		ids[x["id"]] = true
	check(ids.size() == 3, "reroll keeps missions distinct")
	check(not Progress.can_reroll_mission() and Progress.reroll_mission(0).is_empty(), "only one free reroll per day")
	Progress.date_override = _date(base, 1)
	check(Progress.can_reroll_mission(), "reroll refreshes the next day")
	Save.data["missions"]["active"][2]["done"] = true
	check(Progress.reroll_mission(2).is_empty(), "completed missions can't be rerolled")
	Progress.begin_run("endless")
	check(not Progress.can_reroll_mission(), "no reroll during a run")
	Progress.end_run({"mode": "endless", "score": 1})
	Progress.date_override = {}


func test_quality() -> void:
	Save.reset_all()
	check(Save.get_setting("quality") == "auto" and Tuning.quality == 2, "default Graphics = auto -> quality 2")
	Save.set_setting("quality", "low")
	check(Tuning.quality == 0, "low -> 0")
	Save.set_setting("quality", "medium")
	check(Tuning.quality == 1, "medium -> 1")
	Save.set_setting("quality", "high")
	check(Tuning.quality == 2, "high -> 2")
	Save.set_setting("quality", "auto")
	check(Tuning.quality == 2 and Save.is_quality_auto(), "auto -> 2")
	Save.set_setting("quality", "low")
	Save.flush()
	Tuning.quality = 2
	Save.load_game()
	Save.apply_quality()
	check(Save.get_setting("quality") == "low" and Tuning.quality == 0, "quality persists across reload")
	Save.reset_all()
	check(Save.get_setting("quality") == "low", "reset keeps settings")
	Save.set_setting("quality", "auto")


func test_end_run_contract() -> void:
	Save.reset_all()
	var res := _run(2600, {"near_misses": 3})
	var keys := ["coins_total", "new_best", "best", "missions", "achievements", "unlocks", "daily_reward", "xp_gained", "level",
		"level_ups", "next_goal", "xp", "xp_next", "level_before", "xp_before", "xp_next_before", "xp_breakdown", "goals_beaten", "goal_reward"]
	var ok := true
	for k in keys:
		ok = ok and res.has(k)
	check(ok, "end_run result has all keys")
	check(res["next_goal"].has("score") and res["next_goal"].has("text"), "next_goal {score,text}")
	Notify.clear_all()


# ================================================================================================ v1.2

func test_v12_migration() -> void:
	# a v1.1 save: no hat kind, no "ext" sections, no v1.2 stats
	var old: Dictionary = Save.default_data()
	old["version"] = 1
	old["coins"] = 321
	(old["owned"] as Dictionary).erase("hat")
	(old["equipped"] as Dictionary).erase("hat")
	old.erase("ext")
	for k in ["total_powerups", "total_level_clears", "total_stars", "chests_opened", "best_pass_tier", "weekly_completed"]:
		(old["stats"] as Dictionary).erase(k)
	old["owned"]["skin"] = ["classic", "lime"]
	old["stats"]["games_played"] = 12
	old["saved_at"] = int(Time.get_unix_time_from_system()) - 86400 * 6
	var f := FileAccess.open(TEST_PATH, FileAccess.WRITE)
	f.store_string(JSON.stringify(old))
	f.close()
	Save.load_game()
	check(Save.coins == 321 and Save.is_owned("skin", "lime"), "v1.1 save: coins & items kept")
	check(Save.equipped("hat") == "none" and Save.is_owned("hat", "none"), "v1.1 save: hat defaults to none")
	check(int(Save.data["version"]) == Save.SAVE_VERSION and Save.SAVE_VERSION >= 2, "v1.1 save migrated to v%d" % Save.SAVE_VERSION)
	check(Save.data["stats"].has("chests_opened") and Save.data["stats"].has("total_stars"), "v1.2 stats defaulted")
	check(Save.section("pass") is Dictionary and Save.data.has("ext"), "ext sections available")
	check(not Progress.pass_info().is_empty() and Progress.powerup_level("magnet") == 0 and Progress.get_weekly().size() == 3, "pass / powerups / weekly work on a migrated save")
	Progress.check_comeback()
	check(int(Progress.comeback_pending().get("days", 0)) >= 5, "v1.1 player away for days gets a comeback gift")
	Save.flush()
	Save.load_game()
	check(Save.equipped("hat") == "none" and Save.section("profile").has("last_seen_day"), "v1.2 data survives a reload")


func test_pass() -> void:
	Save.reset_all()
	var base := Time.get_unix_time_from_datetime_dict({"year": 2027, "month": 3, "day": 10, "hour": 12})
	Progress.date_override = _date(base, 0)
	var info: Dictionary = Progress.pass_info()
	check(info["tier"] == 0 and info["max"] == 40 and int(info["days_left"]) >= 1 and int(info["days_left"]) <= 28, "pass starts at tier 0 (%d days left)" % int(info["days_left"]))
	check(Progress.pass_tier_of(149) == 0 and Progress.pass_tier_of(150) == 1 and Progress.pass_tier_of(999999) == 40, "tier thresholds & cap")
	var tiers: Array = Progress.add_pass_xp(150 * 3 + 10)
	check(tiers == [1, 2, 3] and int(Progress.pass_info()["claimable"]) == 3, "XP -> tiers 1..3 reached")
	check(not Progress.can_claim_pass_tier(4) and Progress.claim_pass_tier(4).is_empty(), "unreached tier not claimable")
	var t0: int = Progress.capsule_tokens()
	var r2: Dictionary = Progress.claim_pass_tier(2)
	check(int(r2["tier"]) == 2 and Progress.capsule_tokens() == t0 + 1, "tier 2 gives a token")
	check(Progress.claim_pass_tier(2).is_empty(), "no double claim")
	var c0: int = Save.coins
	var all: Array = Progress.claim_all_pass()
	check(all.size() == 2 and Save.coins == c0 + (50 + 5) + (50 + 15), "claim all (tiers 1 & 3)")
	var season: int = Progress.current_season()
	var r20: Dictionary = GameData.pass_reward(season, 20)
	var r40: Dictionary = GameData.pass_reward(season, 40)
	check(r20["item"]["kind"] == "skin" and r40["item"]["kind"] == "hat", "season exclusives at 20 (skin) and 40 (hat)")
	check(GameData.get_item("hat", r40["item"]["id"])["unlock"] == "pass", "season hat is pass-only")
	check(GameData.pass_reward(season, 10).get("chest", "") == "epic" and GameData.pass_reward(season, 5).get("chest", "") == "rare", "chest tiers")
	# rollover: reach tier 5, claim nothing, jump to the next season
	Progress.add_pass_xp(150 * 2)
	var inv0: Dictionary = Progress.chest_inventory()
	var days: int = int(Progress.pass_info()["days_left"])
	Progress.date_override = _date(base, days)
	var ni: Dictionary = Progress.pass_info()
	check(int(ni["season"]) == season + 1 and int(ni["tier"]) == 0 and int(ni["days_left"]) == 28, "season rolls over after its last day")
	var inv1: Dictionary = Progress.chest_inventory()
	check(int(inv1["rare"]) == int(inv0["rare"]) + 1, "unclaimed tier 5 rare chest auto-delivered")
	var ro: Dictionary = Progress.consume_pass_rollover()
	check(int(ro.get("tiers", 0)) == 2 and Progress.consume_pass_rollover().is_empty(), "rollover notice once (2 tiers)")
	check(GameData.season_info(season + 1)["name"] != GameData.season_info(season)["name"], "new season theme")
	# end_run grants pass XP
	var px: int = int(Progress.pass_info()["xp"])
	var res := _run(2500)
	check(int(res["pass_xp"]) >= 20 + 10 and int(Progress.pass_info()["xp"]) == px + int(res["pass_xp"]), "run grants pass XP (20 + score bonus + missions: %d)" % int(res["pass_xp"]))
	Progress.date_override = {}


func test_chests() -> void:
	Save.reset_all()
	var t0 := 2000000000
	Progress.time_override = t0
	check(Progress.free_chests_ready() == 1, "first free chest is ready right away")
	var res: Dictionary = Progress.open_free_chest()
	check(not res.is_empty() and int(res["coins"]) > 0 and Progress.free_chests_ready() == 0, "free chest opens")
	check(Progress.open_free_chest().is_empty(), "no second free chest")
	check(Progress.free_chest_seconds_left() == 14400, "next free chest in 4 h")
	Progress.time_override = t0 + 14399
	check(Progress.free_chests_ready() == 0 and Progress.free_chest_seconds_left() == 1, "not before 4 h")
	Progress.time_override = t0 + 14400
	check(Progress.free_chests_ready() == 1, "ready after 4 h")
	Progress.time_override = t0 + 14400 * 5
	check(Progress.free_chests_ready() == 2 and Progress.free_chest_seconds_left() == 0, "stores up to 2")
	Progress.open_free_chest()
	check(Progress.free_chests_ready() == 1 and Progress.free_chest_seconds_left() == 14400, "timer restarts from a full store")
	Progress.time_override = -1
	check(int(Save.data["stats"]["chests_opened"]) == 2, "chests_opened stat")
	# odds (pure rolls)
	var rng := RandomNumberGenerator.new()
	rng.seed = 12345
	var n := 4000
	var items := 0
	var rar := {}
	for i in n:
		var r: Dictionary = Progress.roll_chest("common", rng)
		if not (r["item"] as Dictionary).is_empty():
			items += 1
			rar[r["rarity"]] = int(rar.get(r["rarity"], 0)) + 1
			var it: Dictionary = GameData.get_item(r["item"]["kind"], r["item"]["id"])
			if it["rarity"] != r["rarity"] or not (it["unlock"] in ["coins", "capsule"]):
				items = -99999
		check(int(r["coins"]) >= 40 and int(r["coins"]) <= 80, "common coins in range") if i == 0 else null
	var rate := float(items) / n
	check(absf(rate - 0.3) < 0.03, "common chest item rate ~30%% (%.3f)" % rate)
	var common_share := float(rar.get("common", 0)) / maxf(items, 1)
	check(absf(common_share - 0.75) < 0.04 and not rar.has("legendary"), "common chest rarity odds (common %.2f)" % common_share)
	var epic_items := 0
	var leg := 0
	for i in 2000:
		var r: Dictionary = Progress.roll_chest("epic", rng)
		if not (r["item"] as Dictionary).is_empty():
			epic_items += 1
			if r["rarity"] == "legendary":
				leg += 1
			check(r["rarity"] != "common", "epic chest never common") if r["rarity"] == "common" else null
		check(int(r["tokens"]) >= 1, "epic chest always has a token") if int(r["tokens"]) < 1 else null
	check(epic_items == 2000 and absf(leg / 2000.0 - 0.08) < 0.025, "epic chest: always an item, ~8%% legendary (%.3f)" % (leg / 2000.0))
	# buying & inventory
	Save.coins = 1000
	check(Progress.buy_chest("rare").size() > 0 and Save.coins <= 1000 - 400 + 420 + 450, "buy rare chest")
	Save.coins = 10
	check(Progress.buy_chest("epic").is_empty() and Save.coins == 10, "can't buy without Goo")
	Progress.grant_reward({"chests": ["epic", "common"], "notify": false})
	check(Progress.chest_inventory_count() == 2, "chest inventory")
	var o: Dictionary = Progress.open_chest("epic")
	check(not o.is_empty() and o["type"] == "epic" and not (o["item"] as Dictionary).is_empty(), "inventory epic chest has an item")
	check(Progress.open_chest("epic").is_empty() and Progress.chest_inventory_count() == 1, "inventory decremented")


func test_powerups() -> void:
	Save.reset_all()
	check(Progress.powerup_level("magnet") == 0 and Progress.powerup_upgrade_cost("magnet") == 150, "level 0, first upgrade 150")
	check(Progress.powerup_upgrade_cost("nope") == -1 and not Progress.upgrade_powerup("nope"), "unknown power-up")
	Save.coins = 100
	check(not Progress.upgrade_powerup("magnet") and Save.coins == 100, "needs Goo")
	Save.coins = 150 + 300 + 550 + 900 + 1400 + 7
	for i in 5:
		check(Progress.upgrade_powerup("shield"), "shield -> level %d" % (i + 1))
	check(Progress.powerup_level("shield") == 5 and Save.coins == 7 + int(GameData.achievement_info("upgrade_5")["reward"]), "total upgrade cost 3300")
	check(Progress.powerup_upgrade_cost("shield") == -1 and not Progress.upgrade_powerup("shield"), "max level 5")
	check(int(Save.data["stats"]["best_powerup_level"]) == 5 and Save.data["achievements"].has("upgrade_5"), "upgrade achievement")
	check(GameData.powerup_effect_text("shield", 15.0, 5).begins_with("3 hits") and is_equal_approx(GameData.powerup_seconds(10.0, 2), 13.0), "effect text / duration")
	Save.flush()
	Save.load_game()
	check(Progress.powerup_level("shield") == 5 and Progress.powerup_level("ghost") == 0, "levels persist")
	Progress.begin_run("endless")
	Progress.track("powerup", 2)
	var res: Dictionary = Progress.end_run({"mode": "endless", "score": 10})
	check(int(Save.data["stats"]["total_powerups"]) == 2, "power-ups collected stat")
	res = Progress.end_run({}) if false else res
	Progress.begin_run("endless")
	Progress.end_run({"mode": "endless", "score": 10, "powerups": 3})
	check(int(Save.data["stats"]["total_powerups"]) == 5, "end_run 'powerups' key counted")


func test_weekly() -> void:
	Save.reset_all()
	var base := Time.get_unix_time_from_datetime_dict({"year": 2027, "month": 4, "day": 5, "hour": 12})   # a Monday
	Progress.date_override = _date(base, 0)
	var w1: Array = Progress.get_weekly()
	check(w1.size() == 3 and w1[2]["hard"], "3 weekly challenges, the last one hard")
	Progress.date_override = _date(base, 6)
	var w1b: Array = Progress.get_weekly()
	var same := true
	for i in 3:
		same = same and w1[i]["id"] == w1b[i]["id"] and w1[i]["target"] == w1b[i]["target"]
	check(same and Progress.weekly_seconds_left() <= 86400, "same challenges all week (Sunday: < 1 day left)")
	var sets := {}
	for k in 6:
		Progress.date_override = _date(base, 7 * k)
		var ids: Array = []
		for w in Progress.get_weekly():
			ids.append(w["id"])
		sets[",".join(ids)] = true
	check(sets.size() >= 4, "challenges rotate weekly (%d distinct sets in 6 weeks)" % sets.size())
	Progress.date_override = _date(base, 0)
	check(Progress.claim_weekly(0).is_empty(), "unfinished challenge can't be claimed")
	var lst: Array = Save.section("weekly")["list"]
	lst[0]["progress"] = int(lst[0]["target"])
	var c0: int = Save.coins
	var px: int = int(Progress.pass_info()["xp"])
	var r: Dictionary = Progress.claim_weekly(0)
	check(not r.is_empty() and Save.coins == c0 + 200 and int(Progress.pass_info()["xp"]) == px + 150, "weekly reward: 200 Goo + 150 Pass XP")
	check(Progress.claim_weekly(0).is_empty() and int(Save.data["stats"]["weekly_completed"]) == 1, "claimed once")
	# a run feeds the "games"-type challenge
	var gi := -1
	for w in Progress.get_weekly():
		if w["id"] == "w_games":
			gi = int(w["index"])
	if gi >= 0:
		var before := int(Progress.get_weekly()[gi]["progress"])
		_run(100)
		check(int(Progress.get_weekly()[gi]["progress"]) == before + 1, "a run counts for 'play N runs'")
	Progress.date_override = _date(base, 7)
	check(not Progress.get_weekly()[0]["claimed"], "new week, fresh challenges")
	Progress.date_override = {}


func test_grant_reward() -> void:
	Save.reset_all()
	Notify.clear_all()
	var t0: int = Progress.capsule_tokens()
	var lv0: int = int(Progress.get_level_info()["total_xp"]) if Progress.get_level_info().has("total_xp") else 0
	var r: Dictionary = Progress.grant_reward({"coins": 120, "tokens": 2, "xp": 30, "pass_xp": 160, "item": {"kind": "hat", "id": "party"},
		"chest": "rare", "chests": ["common"], "notify": false})
	check(Save.coins == 120 and int(r["coins"]) == 120, "coins")
	check(Progress.capsule_tokens() == t0 + 2 and int(r["tokens"]) == 2, "tokens")
	check(int(r["xp"]) == 30 and int(Save.data["player"]["total_xp"]) >= lv0 + 30, "xp")
	check(int(r["pass_xp"]) == 160 and r["pass_tiers"] == [1] and int(Progress.pass_info()["xp"]) == 160, "pass_xp -> tier 1")
	check(r["item_new"] and Save.is_owned("hat", "party") and Save.is_new("hat", "party"), "new item granted (marked NEW)")
	check(r["chests"] == ["rare", "common"] and Progress.chest_inventory_count() == 2, "chest + chests")
	var c1: int = Save.coins
	var d: Dictionary = Progress.grant_reward({"item": {"kind": "hat", "id": "party"}, "notify": false})
	check(not d["item_new"] and int(d["dupe_coins"]) == 40 and Save.coins == c1 + 40, "duplicate item -> Goo")
	check(Progress.grant_reward({"item": {"kind": "hat", "id": "nope"}}).get("item", {}).is_empty(), "unknown item ignored")
	check(Progress.grant_reward({"coins": -50})["coins"] == 0 and Save.coins == c1 + 40, "negative amounts ignored")
	Save.mark_seen("hat")
	check(not Save.is_new("hat", "party") and Save.new_count("hat") == 0, "mark_seen clears NEW")
	check(GameData.reward_label({"coins": 50, "chest": "epic"}).find("Epic Chest") >= 0, "reward label")
	Notify.clear_all()


func test_comeback_titles_deals() -> void:
	Save.reset_all()
	var base := Time.get_unix_time_from_datetime_dict({"year": 2027, "month": 5, "day": 3, "hour": 12})
	Progress.date_override = _date(base, 0)
	Save.section("profile").erase("last_seen_day")
	Save.section("profile")["comeback"] = {}
	Progress.check_comeback()
	check(Progress.comeback_pending().is_empty(), "no comeback gift on a fresh visit")
	Progress.date_override = _date(base, 2)
	Progress.check_comeback()
	check(Progress.comeback_pending().is_empty(), "2 days away: no gift")
	Progress.date_override = _date(base, 7)
	Progress.check_comeback()
	var cb: Dictionary = Progress.comeback_pending()
	check(int(cb.get("days", 0)) == 5, "5 days away -> comeback gift")
	var c0: int = Save.coins
	var res: Dictionary = Progress.claim_comeback()
	check(Save.coins == c0 + 225 and res["chests"] == ["rare"] and int(res["pass_xp"]) == 100, "comeback: 225 Goo + rare chest + 100 Pass XP")
	check(Progress.claim_comeback().is_empty() and Progress.comeback_pending().is_empty(), "comeback claimed once")
	check(Progress.comeback_reward(20)["chest"] == "epic", "long absence -> epic chest")
	# titles
	check(Progress.current_title()["id"] == "rookie" and Progress.unlocked_title_count() >= 1, "default title")
	var locked := ""
	for t in Progress.titles():
		if not t["unlocked"]:
			locked = t["id"]
			break
	check(locked != "" and not Progress.set_title(locked), "locked title can't be worn")
	var ach := str(GameData.title_info(locked)["ach"])
	Save.data["achievements"][ach] = 1
	check(Progress.set_title(locked) and Progress.current_title()["id"] == locked, "title unlocked by its achievement")
	# deals
	var d1: Array = Progress.get_deals()
	var has_hat := false
	for d in d1:
		has_hat = has_hat or d["kind"] == "hat"
		check(int(d["price"]) < int(d["was"]), "deal is discounted") if int(d["price"]) >= int(d["was"]) else null
	check(d1.size() == 3 and has_hat, "3 daily deals incl. a hat")
	check(str(Progress.get_deals()) == str(d1), "deals stable within the day")
	Save.coins = 0
	check(not Progress.buy_deal(0), "deal needs Goo")
	Save.coins = 99999
	check(Progress.buy_deal(0) and Save.is_owned(d1[0]["kind"], d1[0]["id"]) and Save.coins == 99999 - int(d1[0]["price"]), "buy deal")
	check(not Progress.buy_deal(0) and Progress.get_deals()[0]["owned"], "bought deal shows owned")
	Progress.date_override = _date(base, 8)
	check(str(Progress.get_deals()) != str(d1), "new deals the next day")
	var cl: Dictionary = Progress.claimables()
	for k in ["pass", "weekly", "chests", "free_chests", "daily", "comeback", "new_items", "upgrades"]:
		check(cl.has(k), "claimables has '%s'" % k) if not cl.has(k) else null
	check(cl.size() >= 8, "claimables keys")
	Progress.date_override = {}


func test_adventure_meta() -> void:
	Save.reset_all()
	Save.set_best_score(100)
	var goals0 = Save.data["goals"].duplicate(true)
	Progress.begin_run("adventure")
	var res: Dictionary = Progress.end_run({"mode": "adventure", "score": 50000, "time": 60.0, "droplets": 30})
	check(not res["new_best"] and Save.best_score == 100, "adventure run doesn't touch the endless best")
	check((res["goals_beaten"] as Array).is_empty() and str(Save.data["goals"]) == str(goals0), "adventure run skips the goal ladder")
	check(int(res["xp_gained"]) > 0 and int(res["pass_xp"]) > 0 and res["mode"] == "adventure", "adventure run grants XP & pass XP")
	check(int(Save.data["stats"]["games_adventure"]) == 1, "adventure games stat")
	var px: int = int(Progress.pass_info()["xp"])
	Progress.track("level_clear")
	Progress.track("stars", 3)
	Progress.track("boss")
	check(int(Save.data["stats"]["total_level_clears"]) == 1 and int(Save.data["stats"]["total_bosses"]) == 1, "track level_clear / boss outside a run")
	check(int(Progress.pass_info()["xp"]) == px + 20 + 36 + 80, "adventure events grant pass XP")
	Notify.clear_all()
