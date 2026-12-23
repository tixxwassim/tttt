extends Node
## Autoload "GameState": missions, inventory, clues, flags, save/load, settings, input map.

signal inventory_changed
signal mission_changed
signal message(text: String)
signal note_opened(title: String, body: String)
signal ending_reached
signal flag_changed(flag: String)
signal prop_used(event: String)
signal npc_talked(id: String)
signal creature_caught
signal language_changed
signal loading_step(text: String)

const SAVE_PATH := "user://last_stop_save.json"
const SETTINGS_PATH := "user://settings.cfg"

## Ordered story chain. A step completes when its flag is set. "text" is a Loc key.
const MISSIONS: Array = [
	{"text": "obj_toy", "flag": "got_toy", "marker": "toy"},
	{"text": "obj_drawing", "flag": "got_drawing", "marker": "school"},
	{"text": "obj_baker", "flag": "talked_baker", "marker": "baker"},
	{"text": "obj_old", "flag": "talked_old", "marker": "old"},
	{"text": "obj_sign", "flag": "found_sign", "marker": "sign"},
	{"text": "obj_shop", "flag": "talked_shopkeeper", "marker": "shop"},
	{"text": "obj_room", "flag": "in_room7", "marker": "room7"},
	{"text": "obj_light", "flag": "light_sequence_done", "marker": "switch"},
	{"text": "obj_sing", "flag": "wardrobe_open", "marker": "wardrobe"},
	{"text": "obj_key", "flag": "got_staff_key", "marker": "desk"},
	{"text": "obj_gen", "flag": "gen_room_open", "marker": "gen_door"},
	{"text": "obj_cellkey", "flag": "got_cell_key", "marker": "cell_key"},
	{"text": "obj_adam", "flag": "found_adam", "marker": "cell"},
	{"text": "obj_generator", "flag": "generator_on", "marker": "generator"},
	{"text": "obj_escape", "flag": "left_hotel", "marker": "hotel_door"},
	{"text": "obj_car", "flag": "in_car_with_adam", "marker": "car"},
	{"text": "obj_exit", "flag": "escaped", "marker": "exit"},
]

var items: Dictionary = {}
var clues: Array = []
var flags: Dictionary = {}
var mission_index: int = 0
var play_time: float = 0.0

var rain_enabled: bool = false
var show_fps: bool = true
var fx_level: int = 2          # 0 off, 1 light, 2 full post-process shader
var quality: int = 1           # 0 low, 1 medium, 2 high
var voices_on: bool = true
var input_locked: bool = false

var markers: Dictionary = {}       # marker id -> Vector3
var pending_load: Dictionary = {}
var prompt: String = ""
var look_accum: Vector2 = Vector2.ZERO
var vehicle_gate: Callable = Callable()   # story hook: may the player get in the car?

var player: Node = null
var vehicle: Node = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_register_inputs()
	_load_settings()


# ---------------------------------------------------------------- settings
func _load_settings() -> void:
	var cf := ConfigFile.new()
	if cf.load(SETTINGS_PATH) == OK:
		Loc.lang = str(cf.get_value("game", "lang", _default_lang()))
		voices_on = bool(cf.get_value("game", "voices", true))
		quality = int(cf.get_value("game", "quality", 1))
		fx_level = int(cf.get_value("game", "fx", 2))
	else:
		Loc.lang = _default_lang()


func _default_lang() -> String:
	var l := OS.get_locale_language()
	return l if Loc.LANGS.has(l) else "en"


func save_settings() -> void:
	var cf := ConfigFile.new()
	cf.set_value("game", "lang", Loc.lang)
	cf.set_value("game", "voices", voices_on)
	cf.set_value("game", "quality", quality)
	cf.set_value("game", "fx", fx_level)
	cf.save(SETTINGS_PATH)


func set_language(l: String) -> void:
	Loc.lang = l
	save_settings()
	language_changed.emit()


# ------------------------------------------------------------------ input
const PAD_LOOK_SPEED := 520.0   # "pixels per second" at full right-stick deflection


func _process(delta: float) -> void:
	if get_tree().paused:
		return
	play_time += delta
	var v := Input.get_vector("look_left", "look_right", "look_up", "look_down")
	if v != Vector2.ZERO:
		look_accum += v * v.length() * PAD_LOOK_SPEED * delta


func _register_inputs() -> void:
	_add_action("move_forward", [KEY_W, KEY_UP])
	_add_action("move_back", [KEY_S, KEY_DOWN])
	_add_action("move_left", [KEY_A, KEY_LEFT])
	_add_action("move_right", [KEY_D, KEY_RIGHT])
	_add_action("jump", [KEY_SPACE])
	_add_action("sprint", [KEY_SHIFT])
	_add_action("interact", [KEY_E])
	_add_action("flashlight", [KEY_F])
	_add_action("inventory", [KEY_I, KEY_TAB])
	_add_action("pause", [KEY_ESCAPE])
	_add_action("accelerate", [KEY_W, KEY_UP])
	_add_action("brake", [KEY_S, KEY_DOWN])
	_add_action("handbrake", [KEY_SPACE])
	_add_action("look_left", [])
	_add_action("look_right", [])
	_add_action("look_up", [])
	_add_action("look_down", [])
	_add_axis("move_left", JOY_AXIS_LEFT_X, -1.0)
	_add_axis("move_right", JOY_AXIS_LEFT_X, 1.0)
	_add_axis("move_forward", JOY_AXIS_LEFT_Y, -1.0)
	_add_axis("move_back", JOY_AXIS_LEFT_Y, 1.0)
	_add_axis("look_left", JOY_AXIS_RIGHT_X, -1.0)
	_add_axis("look_right", JOY_AXIS_RIGHT_X, 1.0)
	_add_axis("look_up", JOY_AXIS_RIGHT_Y, -1.0)
	_add_axis("look_down", JOY_AXIS_RIGHT_Y, 1.0)
	_add_axis("accelerate", JOY_AXIS_TRIGGER_RIGHT, 1.0)
	_add_axis("brake", JOY_AXIS_TRIGGER_LEFT, 1.0)
	_add_button("jump", JOY_BUTTON_A)
	_add_button("handbrake", JOY_BUTTON_A)
	_add_button("handbrake", JOY_BUTTON_RIGHT_SHOULDER)
	_add_button("sprint", JOY_BUTTON_LEFT_SHOULDER)
	_add_button("sprint", JOY_BUTTON_LEFT_STICK)
	_add_button("interact", JOY_BUTTON_X)
	_add_button("flashlight", JOY_BUTTON_Y)
	_add_button("inventory", JOY_BUTTON_BACK)
	_add_button("pause", JOY_BUTTON_START)


func _add_action(action: String, keys: Array) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, 0.2)
	for k in keys:
		var ev := InputEventKey.new()
		ev.physical_keycode = k
		InputMap.action_add_event(action, ev)


func _add_axis(action: String, axis: int, value: float) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, 0.2)
	var ev := InputEventJoypadMotion.new()
	ev.axis = axis
	ev.axis_value = value
	InputMap.action_add_event(action, ev)


func _add_button(action: String, button: int) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, 0.5)
	var ev := InputEventJoypadButton.new()
	ev.button_index = button
	InputMap.action_add_event(action, ev)


func consume_look() -> Vector2:
	var v := look_accum
	look_accum = Vector2.ZERO
	return v


# ------------------------------------------------------------- new / flags
func new_game() -> void:
	items = {}
	clues = []
	flags = {}
	mission_index = 0
	play_time = 0.0
	markers = {}
	pending_load = {}
	prompt = ""
	look_accum = Vector2.ZERO
	input_locked = false
	vehicle_gate = Callable()


func current_mission() -> Dictionary:
	if mission_index >= MISSIONS.size():
		return {}
	return MISSIONS[mission_index]


func has_flag(flag: String) -> bool:
	return bool(flags.get(flag, false))


func set_flag(flag: String) -> void:
	if has_flag(flag):
		return
	flags[flag] = true
	flag_changed.emit(flag)
	_check_missions()


func _check_missions() -> void:
	var changed := false
	while mission_index < MISSIONS.size() and has_flag(MISSIONS[mission_index]["flag"]):
		mission_index += 1
		changed = true
	if changed:
		mission_changed.emit()
		if mission_index >= MISSIONS.size():
			ending_reached.emit()
		else:
			message.emit("ui_objdone")


# ---------------------------------------------------------------- inventory
func add_item(id: String, name_key: String, desc_key: String, count: int = 1) -> void:
	if items.has(id):
		items[id]["count"] = int(items[id]["count"]) + count
	else:
		items[id] = {"name": name_key, "desc": desc_key, "count": count}
	inventory_changed.emit()


func has_item(id: String) -> bool:
	return items.has(id) and int(items[id]["count"]) > 0


func item_count(id: String) -> int:
	return int(items[id]["count"]) if items.has(id) else 0


func remove_item(id: String, count: int = 1) -> void:
	if not items.has(id):
		return
	items[id]["count"] = int(items[id]["count"]) - count
	if int(items[id]["count"]) <= 0:
		items.erase(id)
	inventory_changed.emit()


func add_clue(id: String, title_key: String, text_key: String) -> void:
	for c in clues:
		if c["id"] == id:
			return
	clues.append({"id": id, "title": title_key, "text": text_key})
	inventory_changed.emit()


# ---------------------------------------------------------------- save/load
func has_save() -> bool:
	return FileAccess.file_exists(SAVE_PATH)


func save_game() -> bool:
	var data := {
		"version": 3,
		"items": items,
		"clues": clues,
		"flags": flags,
		"mission_index": mission_index,
		"play_time": play_time,
		"rain": rain_enabled,
	}
	if player != null and is_instance_valid(player) and player.has_method("get_save_data"):
		data["player"] = player.call("get_save_data")
	if vehicle != null and is_instance_valid(vehicle) and vehicle.has_method("get_save_data"):
		data["vehicle"] = vehicle.call("get_save_data")
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(data))
	f.close()
	return true


func load_game() -> bool:
	if not has_save():
		return false
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		return false
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		return false
	var d: Dictionary = parsed
	if int(d.get("version", 1)) < 3:
		return false      # saves from the older (abandoned-town) version are not compatible
	new_game()
	items = d.get("items", {})
	for k in items.keys():
		items[k]["count"] = int(items[k]["count"])
	clues = d.get("clues", [])
	flags = d.get("flags", {})
	mission_index = int(d.get("mission_index", 0))
	play_time = float(d.get("play_time", 0.0))
	rain_enabled = bool(d.get("rain", false))
	pending_load = d
	return true
