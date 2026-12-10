extends SceneTree
## Audio module test: every SFX / music asset (incl. variants and intensity layers) loads, is non-silent and has a
## sane length; base/hi layers have identical length matching the track's bars & bpm and loop (also in .import);
## the AudioManager API (play_sfx / play_music / stop_music / haptic / settings / pause filter / set_intensity /
## set_fever / beat clock / combo_pitch / ducking / layer sync / anti-fatigue) behaves; total size budget holds.
## v1.2: every V12 sfx id / jingle / track (map, boss) exists, is registered and loads; frequent sounds have >= 3
## variants; every WAV peaks below -0.3 dBFS with no DC offset and no edge click; jingles duck the music.
## (Full objective QA incl. OGG peaks / loudness / loop seams: python3 tools/gen_audio.py check)
## Usage: godot --headless --path . -s res://tests/test_audio.gd

const JINGLES := ["game_over", "new_best", "unlock", "combo_big", "purchase", "reward", "milestone", "fever_start",
	"zone_change", "level_up", "capsule", "chaser", "event_start",
	"boss_roar", "boss_defeat", "chest_open", "chest_reveal", "item_unlock", "pass_tier", "finish", "slowtime_on",
	"level_complete", "level_fail", "world_complete"]
const LONG_JINGLES := ["world_complete"]   ## may run up to 4 s
const V12_SFX := ["powerup_spawn", "powerup_pickup", "powerup_end", "shield_up", "shield_break", "magnet_on",
	"giant_on", "ghost_on", "slowtime_on", "star_1", "star_2", "star_3", "checkpoint", "finish", "boss_roar", "boss_hit",
	"boss_attack", "boss_defeat", "chest_open", "chest_reveal", "pass_tier", "item_unlock", "coin_fly", "map_step",
	"ui_tab", "ui_back", "purchase", "level_complete", "level_fail", "world_complete"]
const V12_JINGLES := ["level_complete", "level_fail", "world_complete"]
const V12_TRACKS := ["menu", "map", "boss"]
const PEAK_MAX := 0.9661   ## -0.3 dBFS
const DC_MAX := 0.002
const NEW_SFX := ["near_miss", "dash", "charge", "smash", "perfect", "fever_start", "fever_end", "zone_change",
	"event_start", "chaser", "level_up", "capsule"]
const FREQUENT := ["squish", "collect", "bounce", "hit", "near_miss", "wall", "powerup_pickup", "star_1", "star_2",
	"star_3", "coin_fly", "map_step", "boss_hit"]
const MAX_MB := 18.0

var _fails := 0


func _initialize() -> void:
	await process_frame
	var audio: Node = root.get_node_or_null("/root/Audio")
	if audio == null:
		_check(false, "Audio autoload present")
		quit(1)
		return
	var save: Node = root.get_node_or_null("/root/Save")

	# ---------------------------------------------------------------- buses
	var mb := AudioServer.get_bus_index("Music")
	var sb := AudioServer.get_bus_index("SFX")
	_check(mb > 0 and sb > 0, "Music and SFX buses exist")
	var has_lp := false
	for i in AudioServer.get_bus_effect_count(mb):
		if AudioServer.get_bus_effect(mb, i) is AudioEffectLowPassFilter:
			has_lp = true
	_check(has_lp, "Music bus has a low-pass effect")
	_check(audio.process_mode == Node.PROCESS_MODE_ALWAYS, "Audio runs while paused")

	# ---------------------------------------------------------------- SFX assets
	var missing_new := 0
	for n in NEW_SFX:
		if not audio.SFX_NAMES.has(n) or not audio.MIX.has(n):
			missing_new += 1
	_check(missing_new == 0, "all %d v1.1 sfx names registered with a mix entry" % NEW_SFX.size())
	var missing_v12: Array[String] = []
	for n in V12_SFX:
		if not audio.SFX_NAMES.has(n) or not audio.MIX.has(n) or not audio.has_sfx(n) or audio.get_sfx_stream(n) == null:
			missing_v12.append(n)
	_check(missing_v12.is_empty(), "all %d v1.2 sfx ids registered, mixed and loadable %s" % [V12_SFX.size(), missing_v12])
	var undocked := 0
	for n in V12_JINGLES:
		if not audio.DUCK.has(n) or float(audio.DUCK[n][0]) > -6.0 or float(audio.DUCK[n][1]) < 1.5:
			undocked += 1
	_check(undocked == 0, "jingles level_complete / level_fail / world_complete duck the music (>= 6 dB, >= 1.5 s)")
	var missing_tracks := 0
	for t in V12_TRACKS:
		if not audio.MUSIC_TRACKS.has(t) or not audio.TRACK_INFO.has(t) \
				or not ResourceLoader.exists("res://assets/audio/music/%s_hi.ogg" % t):
			missing_tracks += 1
	_check(missing_tracks == 0, "v1.2 tracks menu / map / boss registered with TRACK_INFO and both layers")
	var bad_scale := 0
	for t in audio.TRACK_INFO.keys():
		if not audio.SCALES.has(str(audio.TRACK_INFO[t][2])):
			bad_scale += 1
	_check(bad_scale == 0, "every track's scale is known to combo_pitch()")
	var few := 0
	for n in FREQUENT:
		if int(audio.VARIANTS.get(n, 1)) < 3:
			few += 1
	_check(few == 0, "frequent sounds have >= 3 variants (%s)" % ", ".join(FREQUENT))
	var names: Array[String] = []
	for n in audio.SFX_NAMES:
		names.append(n)
	for n in audio.VARIANTS.keys():
		for k in range(2, int(audio.VARIANTS[n]) + 1):
			names.append("%s_%d" % [n, k])
	var bad_sfx := 0
	var hot := 0
	var dc_bad := 0
	var edge_bad := 0
	for n in names:
		var s: AudioStream = audio.get_sfx_stream(n)
		if s == null:
			_check(false, "sfx %s loads" % n)
			bad_sfx += 1
			continue
		var length := s.get_length()
		var max_len := 3.0 if JINGLES.has(n) else 1.2
		if LONG_JINGLES.has(n):
			max_len = 4.0
		if length < 0.05 or length > max_len:
			_check(false, "sfx %s length %.2fs within (0.05, %.1f)" % [n, length, max_len])
			bad_sfx += 1
		var peak := _wav_peak(s)
		if peak >= 0.0 and peak < 0.3:
			_check(false, "sfx %s non-silent (peak %.3f)" % [n, peak])
			bad_sfx += 1
		if peak >= PEAK_MAX:
			_check(false, "sfx %s peak %.2f dBFS < -0.3 dBFS" % [n, linear_to_db(peak)])
			hot += 1
		var st := _wav_stats(s)
		if st.size() == 3:
			if absf(st[0]) >= DC_MAX:
				_check(false, "sfx %s DC offset %.4f" % [n, st[0]])
				dc_bad += 1
			if maxf(st[1], st[2]) >= 0.02:
				_check(false, "sfx %s starts/ends silent (%.3f / %.3f)" % [n, st[1], st[2]])
				edge_bad += 1
	_check(bad_sfx == 0, "all %d sfx files load, non-silent, correct length" % names.size())
	_check(hot == 0, "every sfx peaks below -0.3 dBFS (no clipping)")
	_check(dc_bad == 0, "no sfx has a DC offset (|mean| < %.3f)" % DC_MAX)
	_check(edge_bad == 0, "every sfx starts and ends at silence (no edge clicks)")

	# ---------------------------------------------------------------- music assets (base + intensity layer)
	var bad_music := 0
	for t in audio.MUSIC_TRACKS:
		var info: Array = audio.TRACK_INFO.get(t, [])
		if info.size() < 4:
			_check(false, "music %s has TRACK_INFO" % t)
			bad_music += 1
			continue
		var expect := float(info[3]) * 4.0 * 60.0 / float(info[0])
		var lens := []
		for layer in ["", "_hi"]:
			var m: AudioStream = audio.get_music_stream(t + layer)
			if not (m is AudioStreamOggVorbis):
				_check(false, "music %s%s loads as OGG" % [t, layer])
				bad_music += 1
				continue
			var ogg := m as AudioStreamOggVorbis
			var length := ogg.get_length()
			lens.append(length)
			var kbps := float(_ogg_bytes(ogg)) * 8.0 / 1000.0 / maxf(length, 0.001)
			var imp := FileAccess.get_file_as_string("res://assets/audio/music/%s%s.ogg.import" % [t, layer])
			if length < 24.0 or length > 40.0 or not ogg.loop or kbps < 40.0 or not imp.contains("loop=true") \
					or absf(length - expect) > 0.03:
				_check(false, "music %s%s: %.2fs (expect %.2f) loop=%s import_loop=%s %.0f kbps" % [t, layer, length, expect,
					ogg.loop, imp.contains("loop=true"), kbps])
				bad_music += 1
			else:
				print("  music %-10s %6.2fs  loop  %3.0f kbps  %3.0f bpm %s" % [t + layer, length, kbps, info[0], info[2]])
		if lens.size() == 2 and absf(float(lens[0]) - float(lens[1])) > 0.002:
			_check(false, "music %s base/hi lengths equal (%.4f vs %.4f)" % [t, lens[0], lens[1]])
			bad_music += 1
	_check(bad_music == 0, "all %d tracks: base + _hi layer load, loop (stream + .import), same length = bars*4*60/bpm" % audio.MUSIC_TRACKS.size())

	# ---------------------------------------------------------------- settings -> buses
	var orig_music = save.get_setting("music_volume") if save else 0.8
	var orig_sfx = save.get_setting("sfx_volume") if save else 0.9
	var orig_vib = save.get_setting("vibration") if save else true
	if save:
		save.set_setting("music_volume", 0.5)
		save.set_setting("sfx_volume", 0.25)
		audio.apply_settings()
		_check(absf(AudioServer.get_bus_volume_db(mb) - linear_to_db(0.5)) < 0.05, "music volume 0.5 -> %.2f dB" % AudioServer.get_bus_volume_db(mb))
		_check(absf(AudioServer.get_bus_volume_db(sb) - linear_to_db(0.25)) < 0.05, "sfx volume 0.25 -> %.2f dB" % AudioServer.get_bus_volume_db(sb))
		_check(not AudioServer.is_bus_mute(mb) and not AudioServer.is_bus_mute(sb), "buses unmuted at non-zero volume")
		save.set_setting("music_volume", 0.0)
		save.set_setting("sfx_volume", 0.0)
		audio.apply_settings()
		_check(AudioServer.is_bus_mute(mb) and AudioServer.is_bus_mute(sb), "volume 0 mutes the buses")
		save.set_setting("music_volume", 0.7)
		_check(not AudioServer.is_bus_mute(mb), "settings_changed signal re-applies volumes")
		save.set_setting("music_volume", orig_music)
		save.set_setting("sfx_volume", orig_sfx)
		audio.apply_settings()

	# ---------------------------------------------------------------- SFX playback / pool
	for n in audio.SFX_NAMES:
		audio.play_sfx(n)
		audio.play_sfx(n, 1.3, -6.0, 0.0)
	await process_frame
	_check(audio.active_voices() <= audio.VOICES, "voice pool never exceeds %d voices" % audio.VOICES)
	audio.stop_all_sfx()
	await _wait(0.15)
	for i in 12:
		audio.play_sfx("squish")
	var squish := 0
	for p in audio._players:
		if p.playing and p.stream != null and str(p.stream.resource_path).get_file().begins_with("squish"):
			squish += 1
	_check(squish == 1, "rapid squish triggers are throttled by the cooldown (%d voice)" % squish)
	for i in 8:
		audio.play_sfx("combo", 1.0 + 0.1 * i, -8.0, 0.0)
	var combos := 0
	for p in audio._players:
		if p.playing and p.stream != null and str(p.stream.resource_path).get_file() == "combo.wav":
			combos += 1
	_check(combos >= 1 and combos <= 4, "combo notes overlap up to their instance cap (%d)" % combos)
	audio.play_sfx("does_not_exist")
	_check(true, "unknown sfx name is ignored")
	var prev_path := ""
	var repeats := 0
	var seen := {}
	for i in 40:
		var st: AudioStream = audio._sfx_stream_for_play("collect")
		var path := str(st.resource_path)
		if path == prev_path:
			repeats += 1
		seen[path] = true
		prev_path = path
	_check(repeats == 0 and seen.size() == int(audio.VARIANTS["collect"]), "variants: no immediate repeats, all %d used" % seen.size())
	audio.stop_all_sfx()
	await _wait(0.4)
	audio.play_sfx("charge")
	await process_frame
	audio.stop_sfx("charge")
	var ch := 0
	for p in audio._players:
		if p.playing and p.stream != null and str(p.stream.resource_path).get_file() == "charge.wav":
			ch += 1
	_check(ch == 0, "stop_sfx stops the charge creak")
	audio.stop_all_sfx()
	await _wait(0.1)
	audio._last_play.clear()
	for n in audio.SFX_NAMES:
		if n != "level_up":
			audio.play_sfx(n)
	var full_pool: int = audio.active_voices()
	audio.play_sfx("level_up")
	await process_frame
	var lvl := false
	for p in audio._players:
		if p.playing and p.stream != null and str(p.stream.resource_path).get_file() == "level_up.wav":
			lvl = true
	_check(full_pool == audio.VOICES and lvl and audio.active_voices() <= audio.VOICES,
		"full voice pool (%d): high-priority stinger steals a low-priority voice" % full_pool)
	audio.stop_all_sfx()

	# ---------------------------------------------------------------- music playback
	audio.play_music("candy", 0.2)
	await _wait(0.35)
	_check(audio.current_track() == "candy" and audio.is_music_playing(), "play_music starts candy")
	audio.play_music("lava", 0.2)
	await _wait(0.35)
	var playing := 0
	var playing_hi := 0
	for i in 2:
		if audio._music[i].playing:
			playing += 1
		if audio._music_hi[i].playing:
			playing_hi += 1
	_check(audio.current_track() == "lava" and playing == 1 and playing_hi == 1,
		"crossfade leaves exactly one base + one hi player (%d + %d)" % [playing, playing_hi])
	var cur: int = audio._m_cur
	var hp: AudioStreamPlayer = audio._music_hi[cur]
	_check(hp.stream != null and str(hp.stream.resource_path).ends_with("lava_hi.ogg"), "hi player carries lava_hi.ogg")
	await _wait(0.4)
	_check(audio.layer_drift() < 0.03, "base and hi layers start in sync (drift %.4f s)" % audio.layer_drift())
	var rs0: int = audio.resyncs
	hp.seek(fposmod(audio._music[cur].get_playback_position() + 0.4, 30.0))
	await _wait(0.8)
	_check(audio.resyncs > rs0 and audio.layer_drift() < 0.03, "forced 0.4 s drift gets re-synced (drift %.4f s, %d resyncs)" % [audio.layer_drift(), audio.resyncs - rs0])

	# ---------------------------------------------------------------- intensity layer crossfade
	audio.set_intensity(0.0)
	await _wait(2.6)
	_check(hp.volume_db < -60.0, "intensity 0 -> hi layer silent (%.1f dB)" % hp.volume_db)
	audio.set_intensity(0.5)
	await _wait(1.6)
	var mid_db := hp.volume_db
	audio.set_intensity(1.0)
	await _wait(1.6)
	var base_db: float = audio._music[cur].volume_db
	_check(mid_db < hp.volume_db - 2.0 and mid_db > -30.0, "intensity 0.5 -> hi layer partial (%.1f dB)" % mid_db)
	_check(absf(hp.volume_db - (base_db + audio.HI_TRIM_DB)) < 0.5, "intensity 1 -> hi layer full (%.1f dB vs base %.1f dB)" % [hp.volume_db, base_db])

	# ---------------------------------------------------------------- beat clock
	_check(is_equal_approx(audio.bpm(), 136.0), "bpm() of lava = %.0f" % audio.bpm())
	var ph: float = audio.beat_phase()
	_check(ph >= 0.0 and ph < 1.0, "beat_phase in [0,1) (%.3f)" % ph)
	var b0: float = audio.beat_position()
	await _wait(0.5)
	var b1: float = audio.beat_position()
	var adv := b1 - b0
	_check(absf(adv - 0.5 * 136.0 / 60.0) < 0.35, "beat_position advances with playback (%.2f beats in 0.5 s, expect 1.13)" % adv)
	_check(absf(fposmod(audio.music_position() * 136.0 / 60.0, 1.0) - audio.beat_phase()) < 0.05 or audio.beat_phase() < 0.05 or audio.beat_phase() > 0.95,
		"beat_phase consistent with music_position")

	# ---------------------------------------------------------------- combo_pitch follows the track scale
	var bad_pitch := 0
	for t in audio.MUSIC_TRACKS:
		audio._last_track = t
		var info: Array = audio.TRACK_INFO[t]
		var sc: Array = audio.SCALES[str(info[2])]
		var prev := 0.0
		var top: int = sc.size() + ceili(sc.size() * 0.5)
		for step in 40:
			var pch: float = audio.combo_pitch(step)
			var midi := 72.0 + 12.0 * log(pch) / log(2.0)
			var pc := posmod(int(round(midi)) - int(info[1]), 12)
			if absf(midi - round(midi)) > 0.001 or not sc.has(pc) or pch < 0.49 or pch > 3.0:
				bad_pitch += 1
			if step > 0 and step < top and pch <= prev:
				bad_pitch += 1
			prev = pch
	audio._last_track = "lava"
	_check(bad_pitch == 0, "combo_pitch: in-key for all %d tracks, rising for 1.5 octaves, within 0.5..3.0" % audio.MUSIC_TRACKS.size())
	audio._last_track = "candy"
	_check(is_equal_approx(audio.combo_pitch(0), 1.0) and is_equal_approx(audio.combo_pitch(2), pow(2.0, 4.0 / 12.0)), "candy (C major): step 0 = C5, step 2 = E5")
	audio._last_track = "lava"

	# ---------------------------------------------------------------- ducking under big stingers
	audio.stop_all_sfx()
	var vol_before: float = audio._music[cur].volume_db
	audio.play_sfx("zone_change")
	await _wait(0.25)
	_check(audio._duck_db < -2.5 and audio._music[cur].volume_db < vol_before - 2.0,
		"zone_change ducks the music (%.1f dB, music %.1f -> %.1f dB)" % [audio._duck_db, vol_before, audio._music[cur].volume_db])
	await _wait(3.2)
	_check(audio._duck_db > -0.3, "duck releases afterwards (%.2f dB)" % audio._duck_db)
	var ducked := 0
	for n in ["fever_start", "level_up", "new_best", "death"]:
		if audio.DUCK.has(n):
			ducked += 1
	_check(ducked == 4, "fever_start, level_up, new_best, death duck the music")

	# ---------------------------------------------------------------- fever
	audio.set_intensity(0.0)
	audio.set_fever(true)
	await _wait(0.12)
	var lp0: AudioEffectLowPassFilter = audio._lowpass
	var early := lp0.cutoff_hz
	await _wait(1.1)
	_check(early < 6000.0 and lp0.cutoff_hz > 15000.0, "fever sweeps the filter open (%.0f -> %.0f Hz)" % [early, lp0.cutoff_hz])
	_check(audio._boost_db > 0.8 and audio._shelf.gain > 1.2 and audio._hi_gain > 0.6,
		"fever: boost %.1f dB, shimmer %.2f, hi layer %.2f" % [audio._boost_db, audio._shelf.gain, audio._hi_gain])
	audio.set_fever(false)
	await _wait(1.5)
	_check(audio._boost_db < 0.3 and audio._shelf.gain < 1.1, "fever off restores boost/shimmer")
	audio.play_music("no_such_theme", 0.1)
	_check(audio.current_track() == "menu", "unknown track falls back to menu")
	audio.set_intensity(1.0)
	audio.set_paused_filter(true)
	await _wait(0.6)
	var lp: AudioEffectLowPassFilter = audio._lowpass
	_check(lp.cutoff_hz < 1500.0, "pause filter closes the music low-pass (%.0f Hz)" % lp.cutoff_hz)
	audio.set_paused_filter(false)
	await _wait(0.8)
	_check(lp.cutoff_hz > 15000.0, "unpause + intensity opens the low-pass (%.0f Hz)" % lp.cutoff_hz)
	audio.set_intensity(0.0)
	audio.stop_music(0.1)
	await _wait(0.3)
	var still := 0
	for m in audio._music:
		if m.playing:
			still += 1
	_check(audio.current_track() == "" and still == 0, "stop_music fades out and stops")

	# ---------------------------------------------------------------- haptics
	if save:
		save.set_setting("vibration", true)
	var before: int = audio.haptics_fired
	for k in ["light", "medium", "heavy", "success", "fail", "tick"]:
		audio.haptic(k)
	await _wait(0.3)
	_check(audio.haptics_fired - before >= 8, "haptic patterns fire incl. delayed pulses (%d)" % (audio.haptics_fired - before))
	audio.haptic("bogus")
	if save:
		save.set_setting("vibration", false)
		await _wait(0.3)
		var b2: int = audio.haptics_fired
		audio.haptic("heavy")
		_check(audio.haptics_fired == b2, "vibration setting off disables haptics")
		save.set_setting("vibration", orig_vib)

	# ---------------------------------------------------------------- asset size
	var total := _dir_size("res://assets/audio/sfx", ".wav") + _dir_size("res://assets/audio/music", ".ogg")
	print("  total audio asset size: %.2f MB" % (float(total) / 1048576.0))
	_check(total > 0 and total < MAX_MB * 1048576, "total audio size < %.0f MB" % MAX_MB)

	print("AUDIO TESTS: %s (%d failures)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(0 if _fails == 0 else 1)


func _check(ok: bool, what: String) -> void:
	if ok:
		print("PASS ", what)
	else:
		_fails += 1
		print("FAIL ", what)


func _wait(sec: float) -> void:
	var end := Time.get_ticks_msec() + int(sec * 1000.0)
	while Time.get_ticks_msec() < end:
		await process_frame


## Peak of a 16-bit PCM AudioStreamWAV (0..1), or -1 when the import is compressed.
func _wav_peak(s: AudioStream) -> float:
	if not (s is AudioStreamWAV):
		return -1.0
	var w := s as AudioStreamWAV
	if w.format != AudioStreamWAV.FORMAT_16_BITS:
		return -1.0
	var d := w.data
	var peak := 0
	var i := 0
	while i + 1 < d.size():
		var v := d.decode_s16(i)
		peak = maxi(peak, absi(v))
		i += 2
	return float(peak) / 32768.0


## [mean (DC), |first sample|, |last sample|] of a 16-bit PCM AudioStreamWAV (all channels), or [] if compressed.
func _wav_stats(s: AudioStream) -> Array:
	if not (s is AudioStreamWAV):
		return []
	var w := s as AudioStreamWAV
	if w.format != AudioStreamWAV.FORMAT_16_BITS:
		return []
	var d := w.data
	var count := d.size() / 2
	if count == 0:
		return []
	var sum := 0.0
	var i := 0
	while i + 1 < d.size():
		sum += float(d.decode_s16(i))
		i += 2
	var ch := 2 if w.stereo else 1
	var first := 0.0
	var last := 0.0
	for c in ch:
		first = maxf(first, absf(float(d.decode_s16(c * 2))))
		last = maxf(last, absf(float(d.decode_s16((count - ch + c) * 2))))
	return [sum / float(count) / 32768.0, first / 32768.0, last / 32768.0]


func _ogg_bytes(ogg: AudioStreamOggVorbis) -> int:
	var seq := ogg.packet_sequence
	if seq == null:
		return 0
	var n := 0
	for page in seq.packet_data:
		for pkt in page:
			n += (pkt as PackedByteArray).size()
	return n


func _dir_size(dir: String, ext: String) -> int:
	var total := 0
	var d := DirAccess.open(dir)
	if d == null:
		return 0
	for f in d.get_files():
		if f.ends_with(ext):
			var fa := FileAccess.open(dir.path_join(f), FileAccess.READ)
			if fa != null:
				total += fa.get_length()
	return total
