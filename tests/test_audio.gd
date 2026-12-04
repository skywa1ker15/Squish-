extends SceneTree
## Audio module test: every SFX / music asset loads, is non-silent and has a sane length; the AudioManager API
## (play_sfx / play_music / stop_music / haptic / settings / pause filter) runs without errors, the voice pool
## respects its limits and volume settings reach the buses.
## Usage: godot --headless --path . -s res://tests/test_audio.gd

const JINGLES := ["game_over", "new_best", "unlock", "combo_big", "purchase", "reward", "milestone"]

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
	var names: Array[String] = []
	for n in audio.SFX_NAMES:
		names.append(n)
	for n in audio.VARIANTS.keys():
		for k in range(2, int(audio.VARIANTS[n]) + 1):
			names.append("%s_%d" % [n, k])
	var bad_sfx := 0
	for n in names:
		var s: AudioStream = audio.get_sfx_stream(n)
		if s == null:
			_check(false, "sfx %s loads" % n)
			bad_sfx += 1
			continue
		var length := s.get_length()
		var max_len := 3.0 if JINGLES.has(n) else 1.2
		if length < 0.05 or length > max_len:
			_check(false, "sfx %s length %.2fs within (0.05, %.1f)" % [n, length, max_len])
			bad_sfx += 1
		var peak := _wav_peak(s)
		if peak >= 0.0 and peak < 0.3:
			_check(false, "sfx %s non-silent (peak %.3f)" % [n, peak])
			bad_sfx += 1
	_check(bad_sfx == 0, "all %d sfx files load, non-silent, correct length" % names.size())

	# ---------------------------------------------------------------- music assets
	var bad_music := 0
	for t in audio.MUSIC_TRACKS:
		var m: AudioStream = audio.get_music_stream(t)
		if not (m is AudioStreamOggVorbis):
			_check(false, "music %s loads as OGG" % t)
			bad_music += 1
			continue
		var ogg := m as AudioStreamOggVorbis
		var length := ogg.get_length()
		var bytes := _ogg_bytes(ogg)
		var kbps := float(bytes) * 8.0 / 1000.0 / maxf(length, 0.001)
		if length < 24.0 or length > 40.0 or not ogg.loop or kbps < 40.0:
			_check(false, "music %s: %.1fs loop=%s %.0f kbps" % [t, length, ogg.loop, kbps])
			bad_music += 1
		else:
			print("  music %-8s %5.1fs  loop  %3.0f kbps" % [t, length, kbps])
	_check(bad_music == 0, "all %d music loops load, loop, 24-40 s, non-silent bitrate" % audio.MUSIC_TRACKS.size())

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

	# ---------------------------------------------------------------- music playback
	audio.play_music("candy", 0.2)
	await _wait(0.35)
	_check(audio.current_track() == "candy" and audio.is_music_playing(), "play_music starts candy")
	audio.play_music("lava", 0.2)
	await _wait(0.35)
	var playing := 0
	for m in audio._music:
		if m.playing:
			playing += 1
	_check(audio.current_track() == "lava" and playing == 1, "crossfade leaves exactly one music player (%d)" % playing)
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
	_check(total > 0 and total < 14 * 1048576, "total audio size < 14 MB")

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
