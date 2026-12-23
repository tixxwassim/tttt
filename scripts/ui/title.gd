extends Control
## Title screen: language selector, New Game / Continue / Quit. Animated rain + pulsing title.

var _title: Label
var _sub: Label
var _help: Label
var _btn_new: Button
var _btn_cont: Button
var _btn_quit: Button
var _btn_lang: Button


func _ready() -> void:
	get_tree().set_quit_on_go_back(true)
	get_tree().paused = false
	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.04, 0.06)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	add_child(_make_rain())

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 16)
	center.add_child(box)

	_title = Label.new()
	_title.text = "LAST STOP"
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.add_theme_font_size_override("font_size", 84)
	_title.add_theme_color_override("font_color", Color(0.95, 0.75, 0.35))
	box.add_child(_title)
	_sub = Label.new()
	_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sub.add_theme_font_size_override("font_size", 22)
	_sub.add_theme_color_override("font_color", Color(0.7, 0.75, 0.85))
	box.add_child(_sub)
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 14)
	box.add_child(spacer)

	_btn_new = _button(_on_new)
	box.add_child(_btn_new)
	_btn_cont = _button(_on_continue)
	box.add_child(_btn_cont)
	_btn_lang = _button(_on_lang)
	box.add_child(_btn_lang)
	if OS.get_name() != "Android" and OS.get_name() != "iOS":
		_btn_quit = _button(func() -> void: get_tree().quit())
		box.add_child(_btn_quit)
	_help = Label.new()
	_help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_help.custom_minimum_size = Vector2(760, 0)
	_help.add_theme_font_size_override("font_size", 17)
	_help.add_theme_color_override("font_color", Color(0.55, 0.6, 0.7))
	box.add_child(_help)
	_refresh()

	box.modulate.a = 0.0
	create_tween().tween_property(box, "modulate:a", 1.0, 1.4)
	var pulse := create_tween().set_loops()
	pulse.tween_property(_title, "modulate:a", 0.75, 1.8).set_trans(Tween.TRANS_SINE)
	pulse.tween_property(_title, "modulate:a", 1.0, 1.8).set_trans(Tween.TRANS_SINE)
	if Input.get_connected_joypads().size() > 0:
		_btn_new.grab_focus()


func _refresh() -> void:
	_sub.text = Loc.t("ui_sub")
	_help.text = Loc.t("ui_help")
	_btn_new.text = Loc.t("ui_new_game")
	_btn_cont.text = Loc.t("ui_continue")
	_btn_cont.disabled = not GameState.has_save()
	_btn_lang.text = Loc.t("ui_lang") % str(Loc.LANG_NAMES[Loc.lang])
	if _btn_quit != null:
		_btn_quit.text = Loc.t("ui_quit")


func _button(cb: Callable) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(400, 64)
	b.add_theme_font_size_override("font_size", 28)
	b.pressed.connect(cb)
	return b


func _make_rain() -> CPUParticles2D:
	var vs := get_viewport_rect().size
	var img := Image.create(2, 30, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.7, 0.8, 1.0, 0.3))
	var rain := CPUParticles2D.new()
	rain.position = Vector2(vs.x * 0.5, -40.0)
	rain.amount = 220
	rain.lifetime = 1.2
	rain.preprocess = 1.5
	rain.texture = ImageTexture.create_from_image(img)
	rain.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	rain.emission_rect_extents = Vector2(vs.x * 0.65, 4.0)
	rain.direction = Vector2(0.18, 1.0)
	rain.spread = 2.0
	rain.gravity = Vector2.ZERO
	rain.initial_velocity_min = 900.0
	rain.initial_velocity_max = 1100.0
	rain.particle_flag_align_y = true
	return rain


func _on_lang() -> void:
	var i := Loc.LANGS.find(Loc.lang)
	GameState.set_language(Loc.LANGS[(i + 1) % Loc.LANGS.size()])
	_refresh()


func _on_new() -> void:
	GameState.new_game()
	get_tree().change_scene_to_file("res://scenes/game.tscn")


func _on_continue() -> void:
	if GameState.load_game():
		get_tree().change_scene_to_file("res://scenes/game.tscn")
