class_name Player
extends CharacterBody3D
## First-person player: walk, run, jump, look (touch / mouse / game pad), interact,
## flashlight with an animated hand view-model, head bob, sprint FOV and landing dip.

const WALK_SPEED := 4.2
const RUN_SPEED := 7.0
const JUMP_VELOCITY := 5.2
const ACCEL := 16.0
const GRAVITY := 17.0
const LOOK_SENS := 0.0042
const VM_BASE := Vector3(0.26, -0.27, -0.48)

@onready var head: Node3D = $Head
@onready var camera: Camera3D = $Head/Camera3D
@onready var flashlight: SpotLight3D = $Head/Camera3D/Flashlight
@onready var shape: CollisionShape3D = $CollisionShape3D

var in_vehicle: Node = null
var spawn_pos: Vector3 = Vector3.ZERO

var _pitch: float = 0.0
var _step_timer: float = 0.0
var _bob: float = 0.0
var _bob_y: float = 0.0
var _hspeed: float = 0.0
var _land_dip: float = 0.0
var _was_on_floor: bool = true
var _last_vy: float = 0.0
var _target: Node = null
var _scan_tick: int = 0
var _step_player: AudioStreamPlayer
var _vm: Node3D
var _lens_mat: StandardMaterial3D
var _look_lag: Vector2 = Vector2.ZERO


func _ready() -> void:
	GameState.player = self
	floor_max_angle = deg_to_rad(50.0)
	floor_snap_length = 0.5
	spawn_pos = global_position
	camera.make_current()
	flashlight.shadow_enabled = false
	_step_player = AudioStreamPlayer.new()
	_step_player.stream = AudioBank.get_stream("step")
	_step_player.volume_db = -10.0
	add_child(_step_player)
	_build_viewmodel()


# ------------------------------------------------------------- view-model
func _vm_mat(col: Color, rough: float = 0.8) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.no_depth_test = true          # never clip into walls
	return m


func _vm_part(mesh: Mesh, mat: Material, pos: Vector3, rot_deg: Vector3 = Vector3.ZERO) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_vm.add_child(mi)


func _build_viewmodel() -> void:
	_vm = Node3D.new()
	_vm.position = VM_BASE
	camera.add_child(_vm)
	var body := CylinderMesh.new()
	body.top_radius = 0.032
	body.bottom_radius = 0.028
	body.height = 0.24
	body.radial_segments = 10
	_vm_part(body, _vm_mat(Color(0.12, 0.12, 0.13), 0.5), Vector3(0, 0, 0), Vector3(-90, 0, 0))
	var headm := CylinderMesh.new()
	headm.top_radius = 0.045
	headm.bottom_radius = 0.034
	headm.height = 0.07
	headm.radial_segments = 10
	_vm_part(headm, _vm_mat(Color(0.75, 0.6, 0.1), 0.4), Vector3(0, 0, -0.15), Vector3(-90, 0, 0))
	var lens := CylinderMesh.new()
	lens.top_radius = 0.04
	lens.bottom_radius = 0.04
	lens.height = 0.004
	lens.radial_segments = 12
	_lens_mat = _vm_mat(Color(1, 1, 0.9), 0.1)
	_lens_mat.emission_enabled = true
	_lens_mat.emission = Color(1, 0.97, 0.85)
	_lens_mat.emission_energy_multiplier = 3.0
	_vm_part(lens, _lens_mat, Vector3(0, 0, -0.186), Vector3(-90, 0, 0))
	var hand := BoxMesh.new()
	hand.size = Vector3(0.075, 0.07, 0.11)
	_vm_part(hand, _vm_mat(Color(0.72, 0.55, 0.45), 0.85), Vector3(0, -0.012, 0.03))
	var arm := BoxMesh.new()
	arm.size = Vector3(0.09, 0.085, 0.5)
	_vm_part(arm, _vm_mat(Color(0.14, 0.18, 0.15), 0.95), Vector3(0.02, -0.06, 0.34), Vector3(8, -4, 0))


# ------------------------------------------------------------------ frame
func _process(delta: float) -> void:
	var l := GameState.consume_look()
	if GameState.input_locked:
		l = Vector2.ZERO
	if l != Vector2.ZERO:
		rotate_y(-l.x * LOOK_SENS)
		_pitch = clampf(_pitch - l.y * LOOK_SENS, -1.45, 1.45)
		head.rotation.x = _pitch
	if Input.is_action_just_pressed("flashlight") and not GameState.input_locked:
		flashlight.visible = not flashlight.visible
		_lens_mat.emission_energy_multiplier = 3.0 if flashlight.visible else 0.0

	# camera: head bob + landing dip, sprint FOV kick
	_land_dip = lerpf(_land_dip, 0.0, clampf(delta * 7.0, 0.0, 1.0))
	camera.position.y = _bob_y - _land_dip
	var sprinting := Input.is_action_pressed("sprint") and _hspeed > 3.0
	camera.fov = lerpf(camera.fov, 82.0 if sprinting else 75.0, clampf(delta * 6.0, 0.0, 1.0))

	# hand / flashlight animation: walk sway, look inertia, sprint lowering
	var spd := clampf(_hspeed / RUN_SPEED, 0.0, 1.0)
	_look_lag = _look_lag.lerp(l, clampf(delta * 10.0, 0.0, 1.0))
	var target := VM_BASE
	target.x += sin(_bob * 0.5) * 0.018 * spd * 2.0
	target.y += absf(sin(_bob)) * 0.02 * spd * 2.0 - (0.04 if sprinting else 0.0)
	target.x -= clampf(_look_lag.x * 0.0012, -0.05, 0.05)
	target.y += clampf(_look_lag.y * 0.0012, -0.05, 0.05)
	_vm.position = _vm.position.lerp(target, clampf(delta * 12.0, 0.0, 1.0))
	var rot_y := clampf(_look_lag.x * 0.004, -0.2, 0.2)
	var rot_x := (0.3 if sprinting else 0.0) + clampf(-_look_lag.y * 0.003, -0.15, 0.15)
	_vm.rotation.y = lerpf(_vm.rotation.y, rot_y, clampf(delta * 10.0, 0.0, 1.0))
	_vm.rotation.x = lerpf(_vm.rotation.x, rot_x, clampf(delta * 8.0, 0.0, 1.0))


func _physics_process(delta: float) -> void:
	if global_position.y < -30.0:
		global_position = spawn_pos + Vector3(0, 1.0, 0)
		velocity = Vector3.ZERO

	var locked := GameState.input_locked
	var input_dir := Vector2.ZERO if locked else Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var move := global_transform.basis * Vector3(input_dir.x, 0.0, input_dir.y)
	move.y = 0.0
	var speed := RUN_SPEED if (Input.is_action_pressed("sprint") and not locked) else WALK_SPEED
	var target_v := move * speed
	velocity.x = move_toward(velocity.x, target_v.x, ACCEL * delta)
	velocity.z = move_toward(velocity.z, target_v.z, ACCEL * delta)

	if is_on_floor():
		if Input.is_action_just_pressed("jump") and not locked:
			velocity.y = JUMP_VELOCITY
	else:
		velocity.y -= GRAVITY * delta
	_last_vy = velocity.y
	move_and_slide()
	if is_on_floor() and not _was_on_floor and _last_vy < -4.0:
		_land_dip = clampf(-_last_vy * 0.012, 0.03, 0.14)
	_was_on_floor = is_on_floor()

	# footsteps + head bob
	_hspeed = Vector2(velocity.x, velocity.z).length()
	if is_on_floor() and _hspeed > 1.0:
		_bob += delta * _hspeed * 1.9
		_bob_y = sin(_bob) * 0.03
		_step_timer -= delta * (_hspeed / WALK_SPEED)
		if _step_timer <= 0.0:
			_step_timer = 0.55
			_step_player.pitch_scale = randf_range(0.85, 1.1)
			_step_player.play()
	else:
		_bob_y = lerpf(_bob_y, 0.0, clampf(delta * 8.0, 0.0, 1.0))

	_scan_tick += 1
	if _scan_tick % 2 == 0:
		_update_target()
	if _target != null and is_instance_valid(_target) and Input.is_action_just_pressed("interact") and not locked:
		_target.call("interact", self)


func _update_target() -> void:
	var best: Node = null
	var best_score := 999.0
	var eye := camera.global_position
	var fwd := -camera.global_transform.basis.z
	for n in get_tree().get_nodes_in_group("interactable"):
		if not is_instance_valid(n) or not n.is_inside_tree() or not n.has_method("interact"):
			continue
		var p: Vector3 = n.call("interact_point")
		var to := p - eye
		var d := to.length()
		if d > float(n.call("get_range")):
			continue
		var facing := fwd.dot(to / maxf(d, 0.001))
		if facing < 0.4 and d > 1.2:
			continue
		var score := d - facing * 1.2
		if score < best_score:
			best_score = score
			best = n
	if best != null:
		var q := PhysicsRayQueryParameters3D.create(eye, best.call("interact_point"))
		q.exclude = [get_rid()]
		var hit := get_world_3d().direct_space_state.intersect_ray(q)
		if not hit.is_empty():
			var col: Object = hit["collider"]
			if col != best and not best.is_ancestor_of(col as Node):
				best = null
	_target = best
	GameState.prompt = "" if best == null else str(best.call("get_prompt"))


## Smoothly turn toward a world point (used in conversations).
func face_point(p: Vector3, dur: float = 0.5) -> void:
	var d := p - global_position
	d.y = 0.0
	if d.length() < 0.05:
		return
	var yaw := atan2(-d.x, -d.z)
	var tw := create_tween()
	tw.tween_property(self, "rotation:y", rotation.y + wrapf(yaw - rotation.y, -PI, PI), dur)
	var tw2 := create_tween()
	tw2.tween_property(head, "rotation:x", 0.0, dur)
	_pitch = 0.0


func set_driving(on: bool, veh: Node) -> void:
	in_vehicle = veh if on else null
	visible = not on
	set_physics_process(not on)
	set_process(not on)
	shape.set_deferred("disabled", on)
	velocity = Vector3.ZERO
	_target = null
	if on:
		GameState.prompt = ""
	else:
		camera.make_current()


func get_save_data() -> Dictionary:
	var p := global_position
	var in_car := in_vehicle != null
	if in_car and GameState.vehicle != null:
		p = (GameState.vehicle as Node3D).global_position + Vector3(2.4, 0.5, 0.0)
	return {"pos": [p.x, p.y, p.z], "yaw": rotation.y, "pitch": _pitch, "in_car": in_car}


func load_save_data(d: Dictionary) -> void:
	var p: Array = d.get("pos", [global_position.x, global_position.y, global_position.z])
	global_position = Vector3(p[0], p[1], p[2])
	rotation.y = float(d.get("yaw", 0.0))
	_pitch = float(d.get("pitch", 0.0))
	head.rotation.x = _pitch
