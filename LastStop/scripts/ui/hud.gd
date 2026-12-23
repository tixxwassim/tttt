class_name HUD
extends CanvasLayer
## All in-game UI (localized): objective + marker, prompts, toasts, journal, note reader,
## pause menu (graphics, rain, shader FX, FPS, voices, language), ending screen, touch controls.

signal quality_changed
signal rain_toggled(on: bool)
signal fx_changed

var touch: TouchControls

var _root: Control
var _mission_label: Label
var _dist_label: Label
var _prompt: Label
var _toast: Label
var _drive_label: Label
var _fps_label: Label
var _marker_box: Control
var _marker_dist: Label
var _loading: ColorRect
var _loading_lbl: Label
var _inv_panel: Control
var _inv_items: Label
var _inv_clues: Label
var _note_panel: Control
var _note_title: Label
var _note_body: Label
var _pause_panel: Control
var _end_panel: Control
var _end_text: Label
var _btn_gfx: Button
var _btn_rain: Button
var _btn_fx: Button
var _btn_fps: Button
var _btn_voice: Button
var _btn_lang: Button

var _static: Dictionary = {}      # node -> Loc key (text refreshed on language change)
var _open_panel: Control = null
var _toast_tween: Tween
var _fps_t: float = 0.0
var _ready_done: bool = false
var _load_t: float = 0.0
var _load_step: String = ""


func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("hud")
	var theme := Theme.new()
	theme.default_font_size = 24
	_root = Control.new()
	_root.theme = theme
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	touch = TouchControls.new()
	_root.add_child(touch)
	GameState.loading_step.connect(_on_loading_step)
	_build_hud()
	_build_inventory()
	_build_note()
	_build_pause()
	_build_ending()
	_build_toast_and_loading()


# ================================================================ builders
func _label(text: String, size: int, col: Color = Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	l.add_theme_constant_override("outline_size", 6)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _reg(l: Label, key: String) -> Label:
	_static[l] = key
	l.text = Loc.t(key)
	return l


func _style(alpha: float = 0.6) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.03, 0.05, 0.08, alpha)
	sb.set_corner_radius_all(14)
	sb.set_content_margin_all(16)
	sb.border_color = Color(1, 1, 1, 0.12)
	sb.set_border_width_all(1)
	return sb


func _button(key: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = Loc.t(key) if key != "" else ""
	if key != "":
		_static[b] = key
	b.custom_minimum_size = Vector2(320, 58)
	b.add_theme_font_size_override("font_size", 24)
	b.pressed.connect(cb)
	return b


func _make_overlay() -> Array:
	var ov := Control.new()
	ov.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ov.visible = false
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.68)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ov.add_child(dim)
	var cc := CenterContainer.new()
	cc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ov.add_child(cc)
	var pc := PanelContainer.new()
	pc.add_theme_stylebox_override("panel", _style(0.92))
	cc.add_child(pc)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	pc.add_child(vb)
	_root.add_child(ov)
	return [ov, vb]


func _build_hud() -> void:
	var mp := PanelContainer.new()
	mp.add_theme_stylebox_override("panel", _style(0.5))
	mp.position = Vector2(16, 16)
	mp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(mp)
	var vb := VBoxContainer.new()
	mp.add_child(vb)
	vb.add_child(_reg(_label("", 16, Color(0.95, 0.75, 0.35)), "ui_objective"))
	_mission_label = _label("", 21)
	_mission_label.custom_minimum_size = Vector2(430, 0)
	_mission_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(_mission_label)
	_dist_label = _label("", 17, Color(0.75, 0.8, 0.9))
	vb.add_child(_dist_label)

	var dot := ColorRect.new()
	dot.color = Color(1, 1, 1, 0.6)
	dot.custom_minimum_size = Vector2(5, 5)
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(dot)
	dot.set_anchors_and_offsets_preset(Control.PRESET_CENTER)

	_fps_label = _label("", 16, Color(0.6, 1.0, 0.6))
	_fps_label.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_fps_label.offset_top = 6.0
	_fps_label.offset_bottom = 30.0
	_fps_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_root.add_child(_fps_label)

	_prompt = _label("", 28, Color(1, 0.95, 0.7))
	_prompt.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_prompt.offset_top = 90.0
	_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_root.add_child(_prompt)

	_drive_label = _label("", 30, Color(0.95, 0.95, 1.0))
	_drive_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_drive_label.offset_bottom = -20.0
	_drive_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_drive_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_root.add_child(_drive_label)

	_marker_box = Control.new()
	_marker_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_marker_box)
	var diamond := ColorRect.new()
	diamond.color = Color(1.0, 0.8, 0.3, 0.95)
	diamond.size = Vector2(16, 16)
	diamond.position = Vector2(-8, -8)
	diamond.pivot_offset = Vector2(8, 8)
	diamond.rotation = PI * 0.25
	diamond.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_marker_box.add_child(diamond)
	_marker_dist = _label("", 18, Color(1.0, 0.85, 0.4))
	_marker_dist.custom_minimum_size = Vector2(120, 0)
	_marker_dist.position = Vector2(-60, 12)
	_marker_dist.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_marker_box.add_child(_marker_dist)


func _build_inventory() -> void:
	var parts := _make_overlay()
	_inv_panel = parts[0]
	var vb: VBoxContainer = parts[1]
	vb.add_child(_reg(_label("", 30, Color(0.95, 0.75, 0.35)), "ui_journal"))
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 30)
	vb.add_child(hb)
	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(280, 0)
	left.add_child(_reg(_label("", 18, Color(0.7, 0.75, 0.85)), "ui_items"))
	_inv_items = _label("", 22)
	_inv_items.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(_inv_items)
	hb.add_child(left)
	var right := VBoxContainer.new()
	right.add_child(_reg(_label("", 18, Color(0.7, 0.75, 0.85)), "ui_clues"))
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(520, 280)
	right.add_child(sc)
	_inv_clues = _label("", 20)
	_inv_clues.custom_minimum_size = Vector2(500, 0)
	_inv_clues.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sc.add_child(_inv_clues)
	hb.add_child(right)
	vb.add_child(_button("ui_close", _close_panel))


func _build_note() -> void:
	var parts := _make_overlay()
	_note_panel = parts[0]
	var vb: VBoxContainer = parts[1]
	_note_title = _label("", 30, Color(0.95, 0.75, 0.35))
	vb.add_child(_note_title)
	_note_body = _label("", 23)
	_note_body.custom_minimum_size = Vector2(640, 0)
	_note_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(_note_body)
	vb.add_child(_button("ui_close", _close_panel))


func _build_pause() -> void:
	var parts := _make_overlay()
	_pause_panel = parts[0]
	var vb: VBoxContainer = parts[1]
	vb.add_child(_reg(_label("", 34, Color(0.95, 0.75, 0.35)), "ui_paused"))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 10)
	vb.add_child(grid)
	grid.add_child(_button("ui_resume", _close_panel))
	grid.add_child(_button("ui_menu", _on_main_menu))
	grid.add_child(_button("ui_save", _on_save))
	grid.add_child(_button("ui_load", _on_load))
	_btn_gfx = _button("", _on_quality)
	_btn_rain = _button("", _on_rain)
	_btn_fx = _button("", _on_fx)
	_btn_fps = _button("", _on_fps)
	_btn_voice = _button("", _on_voice)
	_btn_lang = _button("", _on_lang)
	for b in [_btn_gfx, _btn_rain, _btn_fx, _btn_fps, _btn_voice, _btn_lang]:
		grid.add_child(b)


func _build_ending() -> void:
	var parts := _make_overlay()
	_end_panel = parts[0]
	var vb: VBoxContainer = parts[1]
	vb.add_child(_label("LAST STOP", 44, Color(0.95, 0.75, 0.35)))
	_end_text = _label("", 23)
	_end_text.custom_minimum_size = Vector2(660, 0)
	_end_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(_end_text)
	vb.add_child(_button("ui_keep", _close_panel))
	vb.add_child(_button("ui_menu", _on_main_menu))


func _build_toast_and_loading() -> void:
	_toast = _label("", 26, Color(1, 1, 1))
	_toast.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_toast.offset_top = 80.0
	_toast.offset_bottom = 120.0
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.modulate.a = 0.0
	_root.add_child(_toast)
	_loading = ColorRect.new()
	_loading.color = Color(0.02, 0.03, 0.05, 1)
	_loading.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_loading_lbl = _label("LAST STOP\n" + Loc.t("ui_loading"), 40, Color(0.95, 0.75, 0.35))
	_loading_lbl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_loading_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_loading_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_loading.add_child(_loading_lbl)
	_root.add_child(_loading)


# =================================================================== setup
func show_loading(on: bool) -> void:
	if _loading != null:
		_loading.visible = on
	if touch != null:
		touch.set_active(not on)


## Cinematics hide / show the HUD.
func hide_ui() -> void:
	_root.visible = false


func show_ui() -> void:
	_root.visible = true


func setup() -> void:
	GameState.message.connect(_on_message)
	GameState.mission_changed.connect(_refresh_mission)
	GameState.note_opened.connect(_on_note)
	GameState.ending_reached.connect(_on_ending)
	GameState.language_changed.connect(_refresh_texts)
	_refresh_texts()
	_ready_done = true


func _refresh_texts() -> void:
	for n in _static.keys():
		n.text = Loc.t(_static[n])
	_refresh_mission()
	_update_settings_labels()
	touch.queue_redraw()


func _refresh_mission() -> void:
	var m := GameState.current_mission()
	_mission_label.text = Loc.t("ui_done") if m.is_empty() else Loc.t(str(m["text"]))


func _update_settings_labels() -> void:
	var gq: Array = ["ui_low", "ui_med", "ui_high"]
	var fxn: Array = ["ui_fx_off", "ui_fx_light", "ui_fx_full"]
	_btn_gfx.text = Loc.t("ui_gfx") % Loc.t(gq[GameState.quality])
	_btn_rain.text = Loc.t("ui_rain") % Loc.t("ui_on" if GameState.rain_enabled else "ui_off")
	_btn_fx.text = Loc.t("ui_fx") % Loc.t(fxn[GameState.fx_level])
	_btn_fps.text = Loc.t("ui_fps") % Loc.t("ui_on" if GameState.show_fps else "ui_off")
	_btn_voice.text = Loc.t("ui_voice") % Loc.t("ui_on" if GameState.voices_on else "ui_off")
	_btn_lang.text = Loc.t("ui_lang") % str(Loc.LANG_NAMES[Loc.lang])
	_fps_label.visible = GameState.show_fps


# ============================================================== per frame
func _on_loading_step(t: String) -> void:
	_load_step = t
	if _loading_lbl != null:
		_loading_lbl.text = "LAST STOP\n%s\n%s" % [Loc.t("ui_loading"), t]


func _process(delta: float) -> void:
	if _loading != null and _loading.visible:
		_load_t += delta
		if _load_t > 45.0 and _loading_lbl != null:
			_loading_lbl.text = "LAST STOP\n%s\n[%s]\nSend me a screenshot of this screen." % [Loc.t("ui_loading"), _load_step]
	if not _ready_done or _loading.visible:
		return
	var veh: Node = GameState.vehicle
	var driving := veh != null and is_instance_valid(veh) and veh.get("driver") != null
	if driving != touch.driving:
		touch.set_driving(driving)
	var menu := _open_panel != null
	_prompt.text = "" if (menu or GameState.input_locked) else GameState.prompt
	if driving:
		_drive_label.text = "%d km/h" % int(veh.get("speed_kmh"))
	else:
		_drive_label.text = ""
	_update_marker(menu)
	_fps_t -= delta
	if _fps_t <= 0.0 and GameState.show_fps:
		_fps_t = 0.5
		_fps_label.text = "%d FPS   (3D %d%%)" % [Engine.get_frames_per_second(), int(get_viewport().scaling_3d_scale * 100.0)]
	if GameState.input_locked and _open_panel == null:
		return
	if Input.is_action_just_pressed("pause"):
		_toggle_pause()
	elif _open_panel != null and Input.is_action_just_pressed("ui_cancel"):
		_close_panel()
	elif Input.is_action_just_pressed("inventory"):
		if _open_panel == _inv_panel:
			_close_panel()
		elif _open_panel == null:
			_refresh_inventory()
			_open(_inv_panel)


func _update_marker(menu: bool) -> void:
	var m := GameState.current_mission()
	var cam := get_viewport().get_camera_3d()
	if m.is_empty() or menu or GameState.input_locked or cam == null or not GameState.markers.has(m["marker"]):
		_marker_box.visible = false
		_dist_label.text = ""
		return
	var target: Vector3 = GameState.markers[m["marker"]]
	var dist := cam.global_position.distance_to(target)
	var sp := cam.unproject_position(target + Vector3(0, 0.5, 0))
	var sz := _root.size
	if cam.is_position_behind(target):
		sp = sz - sp
	sp = sp.clamp(Vector2(50, 110), sz - Vector2(50, 90))
	_marker_box.position = sp
	_marker_box.visible = true
	_marker_dist.text = "%d m" % int(dist)
	_dist_label.text = Loc.t("ui_away") % int(dist)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and _ready_done:
		_toggle_pause()


# ================================================================== panels
func _open(panel: Control) -> void:
	if _open_panel != null:
		_open_panel.visible = false
	_open_panel = panel
	panel.visible = true
	if panel == _pause_panel:
		_update_settings_labels()
	get_tree().paused = true
	touch.set_active(false)
	panel.modulate.a = 0.0
	create_tween().tween_property(panel, "modulate:a", 1.0, 0.18)
	if Input.get_connected_joypads().size() > 0:
		var b := _find_button(panel)
		if b != null:
			b.grab_focus()


func _find_button(n: Node) -> Button:
	if n is Button and not (n as Button).disabled:
		return n as Button
	for c in n.get_children():
		var b := _find_button(c)
		if b != null:
			return b
	return null


func _close_panel() -> void:
	if _open_panel != null:
		_open_panel.visible = false
	_open_panel = null
	get_tree().paused = false
	touch.set_active(true)


func _toggle_pause() -> void:
	if _open_panel == null:
		_open(_pause_panel)
	else:
		_close_panel()


func _refresh_inventory() -> void:
	var s := ""
	for id in GameState.items.keys():
		var it: Dictionary = GameState.items[id]
		s += "%s\n   %s\n" % [Loc.t(str(it["name"])), Loc.t(str(it["desc"]))]
	_inv_items.text = s if s != "" else Loc.t("ui_empty")
	var c := ""
	for clue in GameState.clues:
		c += "%s\n%s\n\n" % [Loc.t(str(clue["title"])).to_upper(), Loc.t(str(clue["text"]))]
	_inv_clues.text = c if c != "" else Loc.t("ui_noclues")


func _on_note(title: String, body: String) -> void:
	_note_title.text = title
	_note_body.text = body
	_open(_note_panel)


func _on_ending() -> void:
	await get_tree().create_timer(1.0).timeout
	_end_text.text = Loc.t("ending_text")
	_open(_end_panel)


func _on_message(t: String) -> void:
	_toast.text = Loc.t(t) if Loc.S.has(t) else t
	_toast.modulate.a = 1.0
	if _toast_tween != null and _toast_tween.is_valid():
		_toast_tween.kill()
	_toast_tween = create_tween()
	_toast_tween.tween_interval(3.0)
	_toast_tween.tween_property(_toast, "modulate:a", 0.0, 0.8)


# ===================================================== pause menu actions
func _on_save() -> void:
	_on_message("ui_saved" if GameState.save_game() else "ui_cantsave")


func _on_load() -> void:
	if GameState.load_game():
		_close_panel()
		Dialogue.stop_all()
		get_tree().reload_current_scene()
	else:
		_on_message("ui_nosave")


func _on_quality() -> void:
	GameState.quality = (GameState.quality + 1) % 3
	GameState.save_settings()
	quality_changed.emit()
	_update_settings_labels()


func _on_rain() -> void:
	rain_toggled.emit(not GameState.rain_enabled)
	_update_settings_labels()


func _on_fx() -> void:
	GameState.fx_level = (GameState.fx_level + 1) % 3
	GameState.save_settings()
	fx_changed.emit()
	_update_settings_labels()


func _on_fps() -> void:
	GameState.show_fps = not GameState.show_fps
	_update_settings_labels()


func _on_voice() -> void:
	GameState.voices_on = not GameState.voices_on
	GameState.save_settings()
	_update_settings_labels()


func _on_lang() -> void:
	var i := Loc.LANGS.find(Loc.lang)
	GameState.set_language(Loc.LANGS[(i + 1) % Loc.LANGS.size()])


func _on_main_menu() -> void:
	touch.release_all()
	Dialogue.stop_all()
	get_tree().paused = false
	get_tree().change_scene_to_file("res://scenes/title.tscn")
