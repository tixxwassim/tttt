extends Node3D
## Game scene root. It deliberately does NOT reference the other game classes by name, so that a
## script error in one file can never silently stop the whole scene: a pre-flight check loads every
## script first and, if one is broken, shows its file name on the loading screen.
## Then it builds the world, spawns the player + car, runs the story director and keeps ~60 FPS.

const TARGET_FPS := 60.0
const MIN_SCALE := 0.5

## dependency order: the FIRST broken file in this list is the root cause
const SCRIPTS: Array = [
	"res://scripts/core/mats.gd", "res://scripts/core/audio_bank.gd", "res://scripts/world/mesh_builder.gd",
	"res://scripts/interact/interactable.gd", "res://scripts/interact/pickup.gd", "res://scripts/interact/door.gd",
	"res://scripts/story/npc.gd", "res://scripts/story/story_prop.gd", "res://scripts/world/world_builder.gd",
	"res://scripts/world/atmosphere.gd", "res://scripts/world/post_fx.gd", "res://scripts/player/player.gd",
	"res://scripts/player/vehicle.gd", "res://scripts/story/story_director.gd",
]
const CRITICAL: Array = ["mats", "audio_bank", "mesh_builder", "interactable", "pickup", "door", "npc", "story_prop", "world_builder", "atmosphere", "player", "vehicle"]

@onready var atmosphere = $Atmosphere
@onready var hud = $HUD

var player
var vehicle
var world
var postfx
var director

var _scale_cap: float = 0.8
var _scale: float = 0.8
var _gov_t: float = 0.0
var _gov_warmup: float = 5.0
var _lag_secs: int = 0
var _running: bool = false


func _ready() -> void:
	Engine.max_fps = 60
	get_tree().set_quit_on_go_back(false)
	get_tree().paused = false
	GameState.prompt = ""
	hud.show_loading(true)
	GameState.loading_step.emit("checking scripts")
	await get_tree().process_frame
	await get_tree().process_frame

	var broken: Array = _broken_scripts()
	if not broken.is_empty():
		var names: Array = []
		for b in broken:
			names.append(str(b).get_file())
		var msg := "SCRIPT ERROR in: " + ", ".join(names)
		push_error(msg)
		GameState.loading_step.emit(msg)
		var fatal := false
		for n in names:
			if CRITICAL.has(str(n).get_basename()):
				fatal = true
		if fatal:
			return      # the first file in the list is the root cause; the others may just depend on it

	var WB: GDScript = load("res://scripts/world/world_builder.gd")
	world = WB.new()
	world.name = "World"
	add_child(world)
	await world.build()

	player = (load("res://scenes/player.tscn") as PackedScene).instantiate()
	add_child(player)
	vehicle = (load("res://scenes/vehicle.tscn") as PackedScene).instantiate()
	add_child(vehicle)
	_place_actors()

	atmosphere.setup()
	var FX = load("res://scripts/world/post_fx.gd")
	if FX != null and (FX as GDScript).can_instantiate():
		postfx = FX.new()
		postfx.name = "PostFX"
		add_child(postfx)
		postfx.set_level(GameState.fx_level)
		postfx.set_rain(1.0 if GameState.rain_enabled else 0.0)
	hud.setup()
	hud.quality_changed.connect(_apply_quality)
	hud.rain_toggled.connect(_on_rain_toggled)
	hud.fx_changed.connect(_on_fx_changed)
	GameState.mission_changed.connect(_autosave)
	_apply_quality()
	hud.show_loading(false)
	_running = true

	var DR = load("res://scripts/story/story_director.gd")
	if DR != null and (DR as GDScript).can_instantiate():
		director = DR.new()
		director.name = "Director"
		add_child(director)
		director.setup(world, player, vehicle, atmosphere, postfx)


func _broken_scripts() -> Array:
	var bad: Array = []
	for p in SCRIPTS:
		var s: Variant = load(p)
		if s == null or (s is GDScript and not (s as GDScript).can_instantiate()):
			bad.append(p)
	return bad


func _place_actors() -> void:
	var pl: Dictionary = GameState.pending_load
	var car_pos: Vector3 = world.CAR_POS
	var spawn: Vector3 = world.SPAWN_POS
	var dir := car_pos - spawn
	if pl.has("player"):
		player.load_save_data(pl["player"])
	else:
		player.global_position = spawn
		player.rotation.y = atan2(-dir.x, -dir.z)
	player.spawn_pos = spawn
	if pl.has("vehicle"):
		vehicle.load_save_data(pl["vehicle"])
	else:
		vehicle.global_transform = Transform3D(Basis(Vector3.UP, world.CAR_YAW), car_pos)
	if pl.has("player") and bool(pl["player"].get("in_car", false)):
		vehicle.fuel = maxf(vehicle.fuel, 0.05)
		vehicle.call_deferred("enter", player)
	GameState.pending_load = {}


func _on_rain_toggled(on: bool) -> void:
	atmosphere.set_rain(on)
	if postfx != null:
		postfx.set_rain(1.0 if on else 0.0)


func _on_fx_changed() -> void:
	if postfx != null:
		postfx.set_level(GameState.fx_level)


func _apply_quality() -> void:
	var q: int = GameState.quality
	match q:
		0:
			_scale_cap = 0.65
		1:
			_scale_cap = 0.8
		_:
			_scale_cap = 1.0
	_scale = minf(_scale, _scale_cap)
	get_viewport().scaling_3d_scale = _scale
	atmosphere.set_quality(q)
	world.apply_quality(q)


func _autosave() -> void:
	GameState.save_game()


func _process(delta: float) -> void:
	if not _running or get_tree().paused:
		return
	_gov_warmup -= delta
	if _gov_warmup > 0.0:
		return
	_gov_t += delta
	if _gov_t < 1.0:
		return
	_gov_t = 0.0
	var fps := Engine.get_frames_per_second()
	if fps < TARGET_FPS - 6.0:
		if _scale > MIN_SCALE:
			_scale = maxf(MIN_SCALE, _scale - 0.07)    # too slow: render fewer pixels
			_lag_secs = 0
		else:
			_lag_secs += 1
			if _lag_secs >= 4 and GameState.fx_level > 0 and postfx != null:
				GameState.fx_level -= 1
				postfx.set_level(GameState.fx_level)
				GameState.message.emit("m_lowfx")
				_lag_secs = 0
	elif fps >= TARGET_FPS - 2.0:
		_lag_secs = 0
		if _scale < _scale_cap:
			_scale = minf(_scale_cap, _scale + 0.03)   # headroom: sharpen again
	get_viewport().scaling_3d_scale = _scale
