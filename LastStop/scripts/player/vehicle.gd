class_name Vehicle
extends VehicleBody3D
## Drivable, rusty old car. Godot's VehicleBody3D drives toward its local +Z, so
## the car's FRONT is +Z (steering wheels, headlights and grille are at +Z).
## Includes fuel, headlights, brake lights, exhaust smoke, engine shake and a chase camera.
## Implements the Interactable methods by duck typing.

const MAX_STEER := 0.55
const ENGINE_POWER := 2200.0       # force per traction wheel
const MAX_SPEED := 30.0            # m/s (~108 km/h)
const BRAKE_POWER := 22.0
const CAR_DEFAULT := Vector3(38.0, 0.9, 7.0)

var fuel: float = 1.0              # 0..1 (full tank for the story)
var driver: Node = null
var speed_kmh: float = 0.0
var interact_range: float = 4.2

@onready var camera: Camera3D = $Camera3D
@onready var headlights: SpotLight3D = $Headlights
@onready var engine_audio: AudioStreamPlayer3D = $EngineAudio
@onready var wheel_rl: VehicleWheel3D = $WheelRL
@onready var wheel_rr: VehicleWheel3D = $WheelRR

var _visual: MeshInstance3D
var _head_mat: StandardMaterial3D
var _tail_mat: StandardMaterial3D
var _smoke: CPUParticles3D
var _cam_yaw: float = 0.0
var _orbit_yaw: float = 0.0
var _orbit_pitch: float = 0.0
var _enter_cooldown: float = 0.0
var _flip_timer: float = 0.0
var _was_empty: bool = false


func _enter_tree() -> void:
	add_to_group("interactable")


func _ready() -> void:
	GameState.vehicle = self
	camera.top_level = true
	headlights.shadow_enabled = false
	headlights.visible = true
	headlights.rotation_degrees = Vector3(-3.0, 180.0, 0.0)
	engine_audio.stream = AudioBank.get_stream("engine", true)
	engine_audio.volume_db = -6.0
	_build_visuals()
	_make_smoke()
	brake = 3.0


# ------------------------------------------------------------------ visuals
func _glow_box(size: Vector3, pos: Vector3, mat: StandardMaterial3D) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _build_visuals() -> void:
	var mb := MeshBuilder.new()
	mb.tile = 1.6
	var up := Basis.IDENTITY
	# body shell
	mb.add_box("car_paint", Vector3(0, 0.74, 0), Vector3(1.9, 0.55, 4.2))
	mb.add_box("mud", Vector3(0, 0.5, 0), Vector3(1.95, 0.16, 4.24))                         # dirty lower band
	mb.add_box("car_paint", Vector3(0, 1.05, 1.4), Vector3(1.86, 0.09, 1.3), Basis(Vector3.RIGHT, 0.1))     # hood
	mb.add_box("car_paint", Vector3(0, 1.04, -1.55), Vector3(1.86, 0.09, 1.0), Basis(Vector3.RIGHT, -0.06)) # trunk
	# cabin
	mb.add_box("car_glass", Vector3(0, 1.34, -0.25), Vector3(1.72, 0.58, 1.75))
	mb.add_box("car_glass", Vector3(0, 1.32, 0.78), Vector3(1.7, 0.62, 0.05), Basis(Vector3.RIGHT, -0.5))   # windshield
	mb.add_box("car_glass", Vector3(0, 1.32, -1.1), Vector3(1.7, 0.55, 0.05), Basis(Vector3.RIGHT, 0.4))    # rear glass
	mb.add_box("car_paint", Vector3(0, 1.64, -0.2), Vector3(1.78, 0.07, 1.9))                # roof
	for sx in [-0.86, 0.86]:
		mb.add_box("car_paint", Vector3(sx, 1.32, 0.78), Vector3(0.07, 0.66, 0.07), Basis(Vector3.RIGHT, -0.5))
		mb.add_box("car_paint", Vector3(sx, 1.3, -1.1), Vector3(0.07, 0.6, 0.07), Basis(Vector3.RIGHT, 0.4))
		mb.add_box("car_paint", Vector3(sx, 1.34, -0.25), Vector3(0.08, 0.58, 0.08))
		mb.add_box("metal", Vector3(sx * 1.12, 1.0, 0.1), Vector3(0.05, 0.04, 0.16))        # door handles
		mb.add_box("metal", Vector3(sx * 1.12, 1.0, -0.8), Vector3(0.05, 0.04, 0.16))
		mb.add_box("car_paint", Vector3(sx * 1.19, 1.22, 0.7), Vector3(0.1, 0.1, 0.2))      # mirrors
		mb.add_box("rubber", Vector3(sx * 1.005, 0.62, 1.35), Vector3(0.06, 0.62, 0.9))     # wheel arches
		mb.add_box("rubber", Vector3(sx * 1.005, 0.62, -1.35), Vector3(0.06, 0.62, 0.9))
	# bumpers, grille, plate, exhaust
	mb.add_box("rust", Vector3(0, 0.5, 2.12), Vector3(1.96, 0.2, 0.22))
	mb.add_box("rust", Vector3(0, 0.5, -2.12), Vector3(1.96, 0.2, 0.22))
	mb.add_box("car_glass", Vector3(0, 0.82, 2.11), Vector3(1.0, 0.22, 0.05))
	mb.add_box("paper", Vector3(0, 0.72, -2.24), Vector3(0.5, 0.12, 0.02))
	mb.add_box("rust", Vector3(-0.55, 0.32, -2.25), Vector3(0.09, 0.09, 0.35))
	_visual = MeshInstance3D.new()
	_visual.name = "Visual"
	_visual.mesh = mb.build()
	add_child(_visual)

	_head_mat = StandardMaterial3D.new()
	_head_mat.albedo_color = Color(1, 1, 0.85)
	_head_mat.emission_enabled = true
	_head_mat.emission = Color(1, 0.95, 0.75)
	_head_mat.emission_energy_multiplier = 2.0
	_tail_mat = StandardMaterial3D.new()
	_tail_mat.albedo_color = Color(0.7, 0.05, 0.03)
	_tail_mat.emission_enabled = true
	_tail_mat.emission = Color(1, 0.05, 0.02)
	_tail_mat.emission_energy_multiplier = 0.4
	for sx in [-0.62, 0.62]:
		_glow_box(Vector3(0.42, 0.2, 0.06), Vector3(sx, 0.88, 2.13), _head_mat)
		_glow_box(Vector3(0.42, 0.2, 0.06), Vector3(sx * 1.12, 0.9, -2.13), _tail_mat)

	for wname in ["WheelFL", "WheelFR", "WheelRL", "WheelRR"]:
		var wheel: Node3D = get_node(wname)
		var tire := CylinderMesh.new()
		tire.top_radius = 0.38
		tire.bottom_radius = 0.38
		tire.height = 0.28
		tire.radial_segments = 16
		var tm := MeshInstance3D.new()
		tm.mesh = tire
		tm.material_override = Mats.get_mat("rubber")
		tm.rotation_degrees = Vector3(0, 0, 90)
		wheel.add_child(tm)
		var rim := CylinderMesh.new()
		rim.top_radius = 0.23
		rim.bottom_radius = 0.23
		rim.height = 0.3
		rim.radial_segments = 10
		var rm := MeshInstance3D.new()
		rm.mesh = rim
		rm.material_override = Mats.get_mat("rust")
		rm.rotation_degrees = Vector3(0, 0, 90)
		wheel.add_child(rm)


func _make_smoke() -> void:
	_smoke = CPUParticles3D.new()
	_smoke.position = Vector3(-0.55, 0.35, -2.4)
	_smoke.amount = 18
	_smoke.lifetime = 1.4
	_smoke.local_coords = false
	_smoke.direction = Vector3(0, 0.3, -1)
	_smoke.spread = 14.0
	_smoke.initial_velocity_min = 0.8
	_smoke.initial_velocity_max = 1.6
	_smoke.gravity = Vector3(0, 0.5, 0)
	_smoke.scale_amount_min = 0.7
	_smoke.scale_amount_max = 1.6
	var g := Gradient.new()
	g.set_color(0, Color(0.55, 0.55, 0.55, 0.45))
	g.set_color(1, Color(0.5, 0.5, 0.5, 0.0))
	_smoke.color_ramp = g
	var m := SphereMesh.new()
	m.radius = 0.1
	m.height = 0.2
	m.radial_segments = 6
	m.rings = 3
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	m.material = mat
	_smoke.mesh = m
	_smoke.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_smoke.emitting = false
	add_child(_smoke)


# --------------------------------------------------------- interaction API
func interact_point() -> Vector3:
	return global_position + Vector3(0, 0.8, 0)


func get_range() -> float:
	return interact_range


func get_prompt() -> String:
	if driver != null:
		return ""
	return Loc.t("p_drive")


func interact(p: Node) -> void:
	if driver != null:
		return
	if GameState.vehicle_gate.is_valid() and not GameState.vehicle_gate.call():
		return
	enter(p)


func enter(p: Node) -> void:
	driver = p
	_enter_cooldown = 0.5
	p.call("set_driving", true, self)
	camera.make_current()
	_cam_yaw = _heading()
	_orbit_yaw = 0.0
	_orbit_pitch = 0.0
	AudioBank.play_3d(self, "door_close", global_position, -3.0, 1.3)
	engine_audio.play()
	_smoke.emitting = true
	_update_camera(1.0, true)


func exit_vehicle() -> void:
	var p := driver
	driver = null
	engine_audio.stop()
	brake = 3.0
	engine_force = 0.0
	_smoke.emitting = false
	_visual.position = Vector3.ZERO
	_tail_mat.emission_energy_multiplier = 0.4
	AudioBank.play_3d(self, "door_close", global_position, -3.0, 1.3)
	var out := global_transform * Vector3(2.4, 0.5, 0.0)    # driver's side (left of the car)
	p.call("set_driving", false, self)
	(p as Node3D).global_position = out
	(p as Node3D).rotation.y = _heading() + PI
	GameState.prompt = ""


# ----------------------------------------------------------------- physics
func _heading() -> float:
	var fwd := global_transform.basis.z
	fwd.y = 0.0
	if fwd.length() < 0.1:
		return rotation.y
	fwd = fwd.normalized()
	return atan2(fwd.x, fwd.z)


func _physics_process(delta: float) -> void:
	var fwd_speed := linear_velocity.dot(global_transform.basis.z)
	speed_kmh = absf(fwd_speed) * 3.6
	GameState.markers["car"] = global_position
	_enter_cooldown = maxf(0.0, _enter_cooldown - delta)

	if driver == null:
		engine_force = 0.0
		brake = 3.0
		steering = move_toward(steering, 0.0, delta * 2.0)
		return

	var throttle := Input.get_action_strength("accelerate")
	var brk := Input.get_action_strength("brake")
	var hb := Input.get_action_strength("handbrake")
	var steer_in := Input.get_axis("move_left", "move_right")
	if GameState.input_locked:
		throttle = 0.0
		brk = 0.6
		steer_in = 0.0
		hb = 0.0

	if fuel <= 0.0:
		throttle = 0.0
		if not _was_empty:
			_was_empty = true
			GameState.message.emit(Loc.t("m_nofuel"))
	else:
		_was_empty = false
		fuel = maxf(0.0, fuel - (0.00005 + 0.0006 * throttle) * delta)

	var force := 0.0
	var brake_val := 0.0
	if brk > 0.05 and fwd_speed < 1.0:
		force = -brk * ENGINE_POWER * 0.5          # reverse
	elif brk > 0.05:
		brake_val = brk * BRAKE_POWER
	if throttle > 0.05:
		force = throttle * ENGINE_POWER * clampf(1.0 - fwd_speed / MAX_SPEED, 0.0, 1.0)
	engine_force = force
	brake = brake_val

	# steer_in > 0 means "right"; on a +Z-facing car a positive steering angle turns left
	var max_s := lerpf(MAX_STEER, 0.18, clampf(speed_kmh / 90.0, 0.0, 1.0))
	steering = move_toward(steering, -steer_in * max_s, delta * 2.8)

	for w in [wheel_rl, wheel_rr]:
		w.brake = hb * 18.0
		w.wheel_friction_slip = lerpf(3.4, 1.5, hb)

	engine_audio.pitch_scale = 0.7 + clampf(speed_kmh, 0.0, 120.0) / 120.0 * 1.5 + throttle * 0.2
	engine_audio.volume_db = -7.0 + throttle * 3.0

	# animation: engine shake, brake lights, exhaust smoke
	_visual.position = Vector3(randf() - 0.5, randf() - 0.5, 0.0) * 0.006 * (1.0 + throttle * 2.0)
	_tail_mat.emission_energy_multiplier = 3.5 if (brk > 0.05 or hb > 0.5) else 0.8
	_smoke.initial_velocity_max = 1.6 + throttle * 3.0
	_smoke.emitting = fuel > 0.0

	if Input.is_action_just_pressed("flashlight"):
		headlights.visible = not headlights.visible
		_head_mat.emission_energy_multiplier = 2.0 if headlights.visible else 0.0

	if _enter_cooldown <= 0.0 and Input.is_action_just_pressed("interact") and not GameState.input_locked:
		if speed_kmh < 20.0:
			exit_vehicle()
			return
		GameState.message.emit(Loc.t("m_slow"))

	# flipped recovery
	if global_transform.basis.y.dot(Vector3.UP) < 0.25:
		_flip_timer += delta
		if _flip_timer > 2.5:
			_flip_timer = 0.0
			global_transform = Transform3D(Basis(Vector3.UP, _heading()), global_position + Vector3(0, 1.5, 0))
			linear_velocity = Vector3.ZERO
			angular_velocity = Vector3.ZERO
			GameState.message.emit(Loc.t("m_flip"))
	else:
		_flip_timer = 0.0

	GameState.prompt = Loc.t("p_exit")
	_update_camera(delta, false)


func _update_camera(delta: float, snap: bool) -> void:
	var look := GameState.consume_look()
	_orbit_yaw -= look.x * 0.006
	_orbit_pitch = clampf(_orbit_pitch + look.y * 0.004, -0.15, 0.7)
	if look == Vector2.ZERO:
		_orbit_yaw = lerpf(_orbit_yaw, 0.0, delta * 0.7)
		_orbit_pitch = lerpf(_orbit_pitch, 0.0, delta * 0.7)

	var target_heading := _heading()
	if snap:
		_cam_yaw = target_heading
	else:
		_cam_yaw = lerp_angle(_cam_yaw, target_heading, clampf(delta * (2.5 + speed_kmh * 0.03), 0.0, 1.0))
	var yaw := _cam_yaw + _orbit_yaw
	var dist := 6.0 + clampf(speed_kmh / 60.0, 0.0, 1.0) * 1.5
	var height := 2.3 + _orbit_pitch * 4.0
	var focus := global_position + Vector3(0, 1.3, 0)
	var cam_pos := global_position - Vector3(sin(yaw), 0.0, cos(yaw)) * dist + Vector3(0, height, 0)
	var q := PhysicsRayQueryParameters3D.create(focus, cam_pos)
	q.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		cam_pos = (hit["position"] as Vector3) + (hit["normal"] as Vector3) * 0.35
	camera.global_position = cam_pos
	camera.look_at(focus, Vector3.UP)
	camera.fov = lerpf(camera.fov, 68.0 + clampf(speed_kmh, 0.0, 120.0) * 0.18, clampf(delta * 3.0, 0.0, 1.0))


func get_save_data() -> Dictionary:
	var p := global_position
	return {"v": 2, "pos": [p.x, p.y, p.z], "yaw": _heading(), "fuel": fuel}


func load_save_data(d: Dictionary) -> void:
	var p: Array = d.get("pos", [CAR_DEFAULT.x, CAR_DEFAULT.y, CAR_DEFAULT.z])
	var yaw := float(d.get("yaw", 0.0))
	if int(d.get("v", 1)) < 2:
		yaw += PI    # older saves used the opposite front direction
	global_transform = Transform3D(Basis(Vector3.UP, yaw), Vector3(p[0], p[1] + 0.3, p[2]))
	fuel = float(d.get("fuel", 0.0))
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
