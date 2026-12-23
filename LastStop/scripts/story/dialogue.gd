extends Node
## Autoload "Dialogue": voiced + subtitled lines, fades, letterbox bars, title cards and the
## cinematic camera. Voices use the phone's built-in text-to-speech (DisplayServer.tts_*) in the
## game language; subtitles are always shown.

signal line_finished(id: int)

const COLORS := {
	"mother": Color(1.0, 0.88, 0.92), "adam": Color(0.7, 0.9, 1.0), "baker": Color(1.0, 0.92, 0.7),
	"old": Color(0.92, 0.86, 1.0), "shop": Color(1.0, 0.76, 0.6), "guest": Color(1.0, 0.55, 0.55),
	"thing": Color(1.0, 0.4, 0.4),
}
## pitch: 0..2, rate: 1 = normal
const PROFILES := {
	"mother": {"pitch": 1.15, "rate": 1.0}, "adam": {"pitch": 1.9, "rate": 1.05},
	"baker": {"pitch": 0.85, "rate": 1.0}, "old": {"pitch": 1.4, "rate": 0.85},
	"shop": {"pitch": 0.7, "rate": 0.95}, "guest": {"pitch": 0.5, "rate": 0.8},
	"thing": {"pitch": 0.4, "rate": 0.7},
}

var cine_active: bool = false

var _layer: CanvasLayer
var _panel: PanelContainer
var _name_lbl: Label
var _text_lbl: Label
var _bar_top: ColorRect
var _bar_bot: ColorRect
var _fade: ColorRect
var _card: Label
var _cam: Camera3D
var _queue: Array = []
var _running: bool = false
var _next_id: int = 0
var _skip: bool = false
var _utt_id: int = 0
var _utt_done: bool = false
var _utt_started: bool = false
var _tts_failures: int = 0
var _blip_players: Array = []
var _blips: Array = []
var _tts_ok: bool = false
var _warned: bool = false
var _bar_h: float = 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_layer = CanvasLayer.new()
	_layer.layer = 20
	add_child(_layer)

	_bar_top = _bar()
	_bar_bot = _bar()
	_bar_bot.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_bar_bot.offset_top = 0.0
	_bar_bot.offset_bottom = 0.0
	_bar_top.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_bar_top.offset_bottom = 0.0

	_panel = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0.55)
	sb.set_corner_radius_all(12)
	sb.set_content_margin_all(12)
	_panel.add_theme_stylebox_override("panel", sb)
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.visible = false
	_layer.add_child(_panel)
	var vb := VBoxContainer.new()
	_panel.add_child(vb)
	_name_lbl = Label.new()
	_name_lbl.add_theme_font_size_override("font_size", 20)
	_name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_name_lbl)
	_text_lbl = Label.new()
	_text_lbl.add_theme_font_size_override("font_size", 26)
	_text_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 1))
	_text_lbl.add_theme_constant_override("outline_size", 5)
	_text_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_text_lbl)

	_fade = ColorRect.new()
	_fade.color = Color(0, 0, 0, 0)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_layer.add_child(_fade)

	_card = Label.new()
	_card.add_theme_font_size_override("font_size", 46)
	_card.add_theme_color_override("font_outline_color", Color(0, 0, 0, 1))
	_card.add_theme_constant_override("outline_size", 8)
	_card.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_card.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_card.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_card.modulate.a = 0.0
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(_card)

	_tts_ok = DisplayServer.has_feature(DisplayServer.FEATURE_TEXT_TO_SPEECH)
	if _tts_ok:
		DisplayServer.tts_set_utterance_callback(DisplayServer.TTS_UTTERANCE_ENDED, Callable(self, "_on_utt_end"))
		DisplayServer.tts_set_utterance_callback(DisplayServer.TTS_UTTERANCE_CANCELED, Callable(self, "_on_utt_end"))
		DisplayServer.tts_set_utterance_callback(DisplayServer.TTS_UTTERANCE_STARTED, Callable(self, "_on_utt_start"))
	for v in ["a", "e", "i", "o", "u"]:
		_blips.append(AudioBank.get_stream("blip_" + v))
	for i in range(4):
		var bp := AudioStreamPlayer.new()
		bp.volume_db = -4.0
		add_child(bp)
		_blip_players.append(bp)


func _bar() -> ColorRect:
	var b := ColorRect.new()
	b.color = Color.BLACK
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(b)
	return b


func _on_utt_start(id: int) -> void:
	if id == _utt_id:
		_utt_started = true


func _on_utt_end(id: int) -> void:
	if id == _utt_id:
		_utt_done = true


func _process(_delta: float) -> void:
	if _panel.visible:
		var vp := get_viewport().get_visible_rect().size
		_text_lbl.custom_minimum_size.x = minf(vp.x * 0.8, 1000.0)
		_panel.reset_size()
		_panel.position = Vector2((vp.x - _panel.size.x) * 0.5, vp.y - _panel.size.y - 28.0 - _bar_h)


# ------------------------------------------------------------------ lines
func say(speaker: String, key: String) -> void:
	var id := _enqueue(speaker, key)
	while true:
		var done: int = await line_finished
		if done == id:
			break


func say_async(speaker: String, key: String) -> void:
	_enqueue(speaker, key)


func run(lines: Array) -> void:
	for l in lines:
		await say(l[0], l[1])


func wait_idle() -> void:
	while _running or not _queue.is_empty():
		await get_tree().process_frame


func _enqueue(speaker: String, key: String) -> int:
	_next_id += 1
	_queue.append({"id": _next_id, "speaker": speaker, "key": key})
	if not _running:
		_run_queue()
	return _next_id


func _run_queue() -> void:
	_running = true
	while not _queue.is_empty():
		var e: Dictionary = _queue.pop_front()
		await _play_line(e)
		line_finished.emit(e["id"])
	_running = false
	_panel.visible = false


func _play_line(e: Dictionary) -> void:
	var text := Loc.t(str(e["key"]))
	var sp := str(e["speaker"])
	_name_lbl.text = Loc.t("n_" + sp)
	_name_lbl.add_theme_color_override("font_color", COLORS.get(sp, Color.WHITE))
	_text_lbl.text = text
	_text_lbl.add_theme_color_override("font_color", COLORS.get(sp, Color.WHITE).lerp(Color.WHITE, 0.6))
	_panel.visible = true
	var spoke := _speak(text, sp)
	var babble := GameState.voices_on and not spoke
	var limit := 1.6 + text.length() * 0.065
	if babble:
		limit = 1.0 + text.length() * 0.06
	var t := 0.0
	var bi := 0
	var bnext := 0.0
	_skip = false
	while not _skip:
		await get_tree().process_frame
		t += get_process_delta_time()
		if babble:
			while t >= bnext and bi < text.length():
				_blip(text.substr(bi, 1), sp, bi)
				bi += 1
				bnext += 0.055
		if spoke:
			if not _utt_started and t > 2.0 and not DisplayServer.tts_is_speaking():
				# the phone's voice engine did not start: fall back to speech sounds
				_tts_failures += 1
				spoke = false
				babble = true
				limit = 1.0 + text.length() * 0.06
				bi = 0
				bnext = t
				DisplayServer.tts_stop()
				continue
			if _utt_done and t > 0.8:
				break
			if _utt_started and not DisplayServer.tts_is_speaking() and t > limit * 0.7:
				break
			if t > limit * 2.5 + 3.0:
				break
		elif t > limit:
			break
		if t > 0.4 and Input.is_action_just_pressed("interact"):
			_skip = true
	if spoke and _skip:
		DisplayServer.tts_stop()
	await get_tree().create_timer(0.25).timeout


func _find_voice(speaker: String) -> String:
	var voices := DisplayServer.tts_get_voices_for_language(Loc.lang)
	if voices.is_empty():
		# some engines report languages as "en_US" / "ar-SA": match by prefix ourselves
		for v in DisplayServer.tts_get_voices():
			var lang := str(v.get("language", "")).replace("_", "-").to_lower()
			if lang.begins_with(Loc.lang):
				voices.append(str(v.get("id", "")))
	return "" if voices.is_empty() else str(voices[absi(speaker.hash()) % voices.size()])


func _speak(text: String, speaker: String) -> bool:
	if not GameState.voices_on or not _tts_ok or _tts_failures >= 2:
		if not _warned and GameState.voices_on:
			_warned = true
			GameState.message.emit("ui_novoice")
		return false
	var voice := _find_voice(speaker)
	if voice == "":
		if not _warned:
			_warned = true
			GameState.message.emit("ui_novoice")
		return false
	var prof: Dictionary = PROFILES.get(speaker, PROFILES["mother"])
	_utt_id += 1
	_utt_done = false
	_utt_started = false
	DisplayServer.tts_stop()
	DisplayServer.tts_speak(text, voice, 85, float(prof["pitch"]), float(prof["rate"]), _utt_id, true)
	return true


## One speech "syllable" per letter pair: pitch per character, vowel from the letter.
func _blip(ch: String, speaker: String, idx: int) -> void:
	if ch == " " or _blips.is_empty() or idx % 2 == 1:
		return
	var vowel := 0
	var lc := ch.to_lower()
	var pos := "aeiou".find(lc)
	if pos >= 0:
		vowel = pos
	else:
		vowel = absi(ch.unicode_at(0)) % 5
	var prof: Dictionary = PROFILES.get(speaker, PROFILES["mother"])
	for p in _blip_players:
		var pl := p as AudioStreamPlayer
		if not pl.playing:
			pl.stream = _blips[vowel]
			pl.pitch_scale = float(prof["pitch"]) * randf_range(0.9, 1.12)
			pl.play()
			return


func stop_all() -> void:
	_queue.clear()
	_skip = true
	if _tts_ok:
		DisplayServer.tts_stop()


# ------------------------------------------------------ fades / bars / cards
func fade(to_alpha: float, dur: float = 0.6) -> void:
	var tw := create_tween()
	tw.tween_property(_fade, "color:a", to_alpha, dur)
	await tw.finished


func bars(on: bool, dur: float = 0.6) -> void:
	var vp := get_viewport().get_visible_rect().size
	_bar_h = vp.y * 0.11 if on else 0.0
	var tw := create_tween().set_parallel(true)
	tw.tween_property(_bar_top, "offset_bottom", _bar_h, dur)
	tw.tween_property(_bar_bot, "offset_top", -_bar_h, dur)


func title_card(text: String, dur: float = 3.2) -> void:
	_card.text = text
	var tw := create_tween()
	tw.tween_property(_card, "modulate:a", 1.0, 0.8)
	tw.tween_interval(maxf(dur - 1.6, 0.2))
	tw.tween_property(_card, "modulate:a", 0.0, 0.8)
	await tw.finished


# --------------------------------------------------------------- cinematics
func cine_begin() -> void:
	cine_active = true
	GameState.input_locked = true
	bars(true)
	get_tree().call_group("hud", "hide_ui")
	_cam = Camera3D.new()
	_cam.top_level = true
	_cam.far = 200.0
	_cam.near = 0.15
	get_tree().current_scene.add_child(_cam)
	_cam.make_current()


## One camera move: position and look-target both interpolate over `dur` seconds.
func shot(from_pos: Vector3, to_pos: Vector3, look_from: Vector3, look_to: Vector3, dur: float, fov: float = 60.0) -> void:
	if _cam == null:
		return
	_cam.fov = fov
	_apply_shot(0.0, from_pos, to_pos, look_from, look_to)
	var tw := create_tween()
	tw.set_trans(Tween.TRANS_SINE)
	tw.set_ease(Tween.EASE_IN_OUT)
	tw.tween_method(_apply_shot.bind(from_pos, to_pos, look_from, look_to), 0.0, 1.0, dur)
	await tw.finished


func _apply_shot(t: float, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	_cam.global_position = a.lerp(b, t)
	var target := c.lerp(d, t)
	if target.distance_to(_cam.global_position) > 0.05:
		_cam.look_at(target, Vector3.UP)


func cine_end() -> void:
	var veh: Node = GameState.vehicle
	var ply: Node = GameState.player
	if veh != null and is_instance_valid(veh) and veh.get("driver") != null:
		(veh.get("camera") as Camera3D).make_current()
	elif ply != null and is_instance_valid(ply):
		(ply.get("camera") as Camera3D).make_current()
	if _cam != null:
		_cam.queue_free()
		_cam = null
	bars(false)
	get_tree().call_group("hud", "show_ui")
	GameState.input_locked = false
	cine_active = false
