class_name TouchControls
extends Control
## On-screen controls: floating virtual joystick (left), look-drag (right),
## and action buttons. Feeds Godot's Input actions so keyboard and touch share
## the same game code. Everything is handled in _input() so multi-touch works.

const STICK_RADIUS := 90.0

var active: bool = true
var pad_mode: bool = false
var driving: bool = false

var _s: float = 1.0
var _stick_id: int = -1
var _stick_origin: Vector2 = Vector2.ZERO
var _stick_pos: Vector2 = Vector2.ZERO
var _look_id: int = -1
var _btn_touch: Dictionary = {}   # touch index -> button name
var _buttons: Dictionary = {}     # button name -> layout dict


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(_layout)
	_layout()


func _btn(action: String, label: String, c: Vector2, r: float, mode: String) -> Dictionary:
	return {"action": action, "label": label, "c": c, "r": r, "mode": mode, "down": false}


func _layout() -> void:
	var w := size.x
	var h := size.y
	_s = clampf(minf(w, h) / 720.0, 0.7, 1.6)
	var s := _s
	_buttons = {
		"jump": _btn("jump", "b_jump", Vector2(w - 110.0 * s, h - 120.0 * s), 56.0 * s, "walk"),
		"sprint": _btn("sprint", "b_run", Vector2(w - 255.0 * s, h - 85.0 * s), 44.0 * s, "walk"),
		"gas": _btn("accelerate", "b_gas", Vector2(w - 110.0 * s, h - 135.0 * s), 68.0 * s, "drive"),
		"brake": _btn("brake", "b_brake", Vector2(w - 265.0 * s, h - 100.0 * s), 54.0 * s, "drive"),
		"handbrake": _btn("handbrake", "b_hand", Vector2(w - 255.0 * s, h - 225.0 * s), 38.0 * s, "drive"),
		"interact": _btn("interact", "b_use", Vector2(w - 110.0 * s, h - 275.0 * s), 50.0 * s, "both"),
		"light": _btn("flashlight", "b_light", Vector2(w - 255.0 * s, h - 340.0 * s), 36.0 * s, "both"),
		"inv": _btn("inventory", "b_bag", Vector2(w - 160.0 * s, 52.0 * s), 34.0 * s, "both"),
		"pause": _btn("pause", "II", Vector2(w - 70.0 * s, 52.0 * s), 30.0 * s, "both"),
	}
	queue_redraw()


func set_active(v: bool) -> void:
	if active == v:
		return
	active = v
	if not v:
		release_all()
	queue_redraw()


func set_driving(v: bool) -> void:
	release_all()
	driving = v
	queue_redraw()


func _visible_btn(b: Dictionary) -> bool:
	var m: String = b["mode"]
	return m == "both" or (driving and m == "drive") or (not driving and m == "walk")


func release_all() -> void:
	for bname in _buttons.keys():
		var b: Dictionary = _buttons[bname]
		if b["down"]:
			b["down"] = false
			Input.action_release(b["action"])
	_btn_touch.clear()
	_stick_id = -1
	_look_id = -1
	for a in ["move_left", "move_right", "move_forward", "move_back"]:
		Input.action_release(a)
	queue_redraw()


func _input(event: InputEvent) -> void:
	if event is InputEventJoypadButton or (event is InputEventJoypadMotion and absf((event as InputEventJoypadMotion).axis_value) > 0.5):
		if not pad_mode:
			pad_mode = true
			queue_redraw()
	if not active:
		return
	if event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		if t.pressed and pad_mode:
			pad_mode = false
			queue_redraw()
		if t.pressed:
			_on_press(t.index, t.position)
		else:
			_on_release(t.index)
	elif event is InputEventScreenDrag:
		var dr := event as InputEventScreenDrag
		_on_drag(dr.index, dr.position, dr.relative)


func _on_press(idx: int, pos: Vector2) -> void:
	for bname in _buttons.keys():
		var b: Dictionary = _buttons[bname]
		if not _visible_btn(b):
			continue
		var c: Vector2 = b["c"]
		if pos.distance_to(c) <= float(b["r"]) * 1.15:
			b["down"] = true
			_btn_touch[idx] = bname
			Input.action_press(b["action"])
			queue_redraw()
			return
	if pos.x < size.x * 0.42 and pos.y > size.y * 0.22 and _stick_id == -1:
		_stick_id = idx
		_stick_origin = pos
		_stick_pos = pos
		queue_redraw()
	elif _look_id == -1 and pos.x >= size.x * 0.3:
		_look_id = idx


func _on_release(idx: int) -> void:
	if _btn_touch.has(idx):
		var bname: String = _btn_touch[idx]
		var b: Dictionary = _buttons[bname]
		b["down"] = false
		Input.action_release(b["action"])
		_btn_touch.erase(idx)
	if idx == _stick_id:
		_stick_id = -1
		_apply_stick(Vector2.ZERO)
	if idx == _look_id:
		_look_id = -1
	queue_redraw()


func _on_drag(idx: int, pos: Vector2, rel: Vector2) -> void:
	if idx == _stick_id:
		var maxr := STICK_RADIUS * _s
		var v := pos - _stick_origin
		if v.length() > maxr:
			_stick_origin += v.normalized() * (v.length() - maxr)
			v = pos - _stick_origin
		_stick_pos = pos
		_apply_stick(v / maxr)
		queue_redraw()
	elif idx == _look_id:
		GameState.look_accum += rel


func _apply_stick(v: Vector2) -> void:
	_set_axis("move_left", "move_right", v.x)
	if driving:
		_set_axis("move_forward", "move_back", 0.0)
	else:
		_set_axis("move_forward", "move_back", v.y)


func _set_axis(neg: String, pos: String, value: float) -> void:
	if value > 0.08:
		Input.action_press(pos, minf(value, 1.0))
		Input.action_release(neg)
	elif value < -0.08:
		Input.action_press(neg, minf(-value, 1.0))
		Input.action_release(pos)
	else:
		Input.action_release(neg)
		Input.action_release(pos)


func _draw() -> void:
	if not active or pad_mode:
		return
	var font := get_theme_default_font()
	for bname in _buttons.keys():
		var b: Dictionary = _buttons[bname]
		if not _visible_btn(b):
			continue
		var c: Vector2 = b["c"]
		var r: float = b["r"]
		var down: bool = b["down"]
		draw_circle(c, r, Color(1, 1, 1, 0.28 if down else 0.12))
		draw_arc(c, r, 0.0, TAU, 40, Color(1, 1, 1, 0.55), 2.5)
		var label: String = Loc.t(str(b["label"]))
		if bname == "interact" and driving:
			label = Loc.t("b_exit")
		var fs := int(maxf(13.0, r * 0.36))
		draw_string(font, Vector2(c.x - r, c.y + fs * 0.35), label, HORIZONTAL_ALIGNMENT_CENTER, r * 2.0, fs, Color(1, 1, 1, 0.9))
	var maxr := STICK_RADIUS * _s
	if _stick_id != -1:
		draw_circle(_stick_origin, maxr, Color(1, 1, 1, 0.08))
		draw_arc(_stick_origin, maxr, 0.0, TAU, 48, Color(1, 1, 1, 0.5), 2.5)
		var knob := _stick_origin + (_stick_pos - _stick_origin).limit_length(maxr)
		draw_circle(knob, maxr * 0.42, Color(1, 1, 1, 0.3))
	else:
		var hint := Vector2(150.0 * _s, size.y - 150.0 * _s)
		draw_arc(hint, maxr, 0.0, TAU, 48, Color(1, 1, 1, 0.18), 2.0)
		draw_circle(hint, maxr * 0.38, Color(1, 1, 1, 0.08))
