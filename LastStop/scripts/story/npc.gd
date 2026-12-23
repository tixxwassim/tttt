class_name Npc
extends Interactable
## Blocky humanoid used for townspeople, strange hotel guests, Adam, the shopkeeper and the
## fog creatures. Modes: idle, patrol, follow, hunter (repelled by light), watcher (moves only
## when you are not looking). Traits: red_eyes, one_leg, four_legs, mixed, long_arms, zombie, child.

var npc_id: String = ""
var skin_col: Color = Color(0.85, 0.68, 0.55)
var cloth_col: Color = Color(0.3, 0.35, 0.5)
var cloth2_col: Color = Color(0.2, 0.2, 0.25)
var hair_col: Color = Color(0.15, 0.1, 0.08)
var traits: Array = []
var talk: bool = false
var solid: bool = true
var mode: String = "idle"
var patrol_a: Vector3 = Vector3.ZERO
var patrol_b: Vector3 = Vector3.ZERO
var speed: float = 1.1
var look_at_player: bool = true

var _root: Node3D
var _legs: Array = []
var _arms: Array = []
var _t: float = 0.0
var _phase: float = 0.0
var _target_b: bool = true
var _pause: float = 0.0
var _caught_cd: float = 0.0
var _moving: bool = false
var _scale: float = 1.0

static var _mats: Dictionary = {}


static func make_mat(c: Color, emit: bool = false) -> StandardMaterial3D:
	var k := "%s_%s" % [str(c), str(emit)]
	if _mats.has(k):
		return _mats[k]
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.9
	if emit:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = 2.5
	_mats[k] = m
	return m


func setup(d: Dictionary) -> void:
	npc_id = str(d.get("id", ""))
	skin_col = d.get("skin", skin_col)
	cloth_col = d.get("cloth", cloth_col)
	cloth2_col = d.get("cloth2", cloth2_col)
	hair_col = d.get("hair", hair_col)
	traits = d.get("traits", [])
	talk = bool(d.get("talk", false))
	solid = bool(d.get("solid", true))
	mode = str(d.get("mode", "idle"))
	patrol_a = d.get("a", Vector3.ZERO)
	patrol_b = d.get("b", Vector3.ZERO)
	speed = float(d.get("speed", 1.1))
	look_at_player = bool(d.get("look", true))
	interact_range = 2.8


func _ready() -> void:
	_scale = 0.62 if traits.has("child") else 1.0
	_build()
	if not talk:
		remove_from_group("interactable")
	if solid:
		var body := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var cap := CapsuleShape3D.new()
		cap.radius = 0.3 * _scale
		cap.height = 1.7 * _scale
		cs.shape = cap
		cs.position = Vector3(0, 0.85 * _scale, 0)
		body.add_child(cs)
		add_child(body)
	_t = randf() * 6.0


func _part(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _box(sz: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = sz
	return b


func _pivot(pos: Vector3) -> Node3D:
	var n := Node3D.new()
	n.position = pos
	_root.add_child(n)
	return n


func _make_leg(pos: Vector3, mat: Material, len_: float = 0.85) -> void:
	var p := _pivot(pos)
	_part(p, _box(Vector3(0.16, len_, 0.18)), mat, Vector3(0, -len_ * 0.5, 0))
	_part(p, _box(Vector3(0.17, 0.08, 0.26)), make_mat(Color(0.08, 0.08, 0.09)), Vector3(0, -len_ + 0.04, -0.04))
	_legs.append(p)


func _make_arm(pos: Vector3, mat: Material, skin: Material, len_: float = 0.6) -> Node3D:
	var p := _pivot(pos)
	_part(p, _box(Vector3(0.12, len_, 0.14)), mat, Vector3(0, -len_ * 0.5, 0))
	_part(p, _box(Vector3(0.11, 0.12, 0.13)), skin, Vector3(0, -len_ - 0.04, 0))
	_arms.append(p)
	return p


func _build() -> void:
	_root = Node3D.new()
	_root.scale = Vector3.ONE * _scale
	add_child(_root)
	var zombie := traits.has("zombie")
	var skin := make_mat(Color(0.55, 0.62, 0.55) if zombie else skin_col)
	var cloth := make_mat(Color(0.14, 0.13, 0.12) if zombie else cloth_col)
	var cloth2 := make_mat(Color(0.1, 0.1, 0.1) if zombie else cloth2_col)
	var hair := make_mat(hair_col)

	# legs
	var legm := cloth2
	if traits.has("one_leg"):
		_make_leg(Vector3(-0.11, 0.85, 0), legm)
		_part(_root, _box(Vector3(0.04, 1.05, 0.04)), make_mat(Color(0.35, 0.25, 0.15)), Vector3(0.32, 0.52, -0.05), Vector3(0, 0, -6))
		_root.rotation.z = 0.06
	elif traits.has("four_legs"):
		_make_leg(Vector3(-0.12, 0.85, -0.1), legm)
		_make_leg(Vector3(0.12, 0.85, -0.1), legm)
		_make_leg(Vector3(-0.12, 0.85, 0.28), legm)
		_make_leg(Vector3(0.12, 0.85, 0.28), legm)
		_part(_root, _box(Vector3(0.38, 0.28, 0.6)), cloth2, Vector3(0, 0.95, 0.1))
	else:
		_make_leg(Vector3(-0.11, 0.85, 0), legm)
		_make_leg(Vector3(0.11, 0.85, 0), legm)

	# torso + arms
	_part(_root, _box(Vector3(0.44, 0.58, 0.24)), cloth, Vector3(0, 1.14, 0))
	_part(_root, _box(Vector3(0.46, 0.14, 0.26)), cloth2, Vector3(0, 0.88, 0))
	var arm_len := 1.05 if traits.has("long_arms") or zombie else 0.6
	var a1 := _make_arm(Vector3(-0.3, 1.4, 0), cloth, skin, arm_len)
	var a2 := _make_arm(Vector3(0.3, 1.4, 0), cloth, skin, arm_len)
	if zombie:
		a1.rotation.x = -1.15
		a2.rotation.x = -1.3
	if traits.has("mixed"):
		var a3 := _make_arm(Vector3(0.0, 1.3, -0.14), cloth, skin, 0.9)
		a3.rotation.x = -0.6
		a3.rotation_degrees.z = 20.0

	# head
	var head := _pivot(Vector3(0, 1.64, 0))
	var hs := SphereMesh.new()
	hs.radius = 0.13
	hs.height = 0.26
	hs.radial_segments = 10
	hs.rings = 6
	var head_scale := 1.25 if traits.has("child") else 1.0
	head.scale = Vector3.ONE * head_scale
	if zombie:
		head.rotation.z = 0.35
	_part(head, hs, skin, Vector3.ZERO)
	var hc := SphereMesh.new()
	hc.radius = 0.14
	hc.height = 0.2
	hc.radial_segments = 10
	hc.rings = 4
	_part(head, hc, hair, Vector3(0, 0.05, 0.015))
	var red := traits.has("red_eyes") or zombie or traits.has("mixed")
	var eye := SphereMesh.new()
	eye.radius = 0.032 if red else 0.016
	eye.height = eye.radius * 2.0
	eye.radial_segments = 6
	eye.rings = 3
	var em := make_mat(Color(1.0, 0.08, 0.05), true) if red else make_mat(Color(0.05, 0.05, 0.06))
	_part(head, eye, em, Vector3(-0.05, 0.02, -0.115))
	_part(head, eye, em, Vector3(0.05, 0.02, -0.115))
	if traits.has("mixed"):
		var beak := CylinderMesh.new()
		beak.top_radius = 0.0
		beak.bottom_radius = 0.06
		beak.height = 0.26
		beak.radial_segments = 6
		_part(head, beak, make_mat(Color(0.8, 0.6, 0.1)), Vector3(0, -0.03, -0.2), Vector3(-90, 0, 0))
		var horn := CylinderMesh.new()
		horn.top_radius = 0.0
		horn.bottom_radius = 0.035
		horn.height = 0.22
		horn.radial_segments = 5
		_part(head, horn, make_mat(Color(0.85, 0.82, 0.7)), Vector3(0.08, 0.17, 0.0), Vector3(0, 0, -20))
	if _scale < 1.0:
		pass


# ---------------------------------------------------------------- behaviour
func interact_point() -> Vector3:
	return global_position + Vector3(0, 1.2 * _scale, 0)


func get_prompt() -> String:
	return Loc.t("p_talk") if talk else ""


func interact(_p: Node) -> void:
	if talk:
		GameState.npc_talked.emit(npc_id)


func face_point(p: Vector3, instant: bool = false) -> void:
	var d := p - global_position
	d.y = 0.0
	if d.length() < 0.05:
		return
	var yaw := atan2(-d.x, -d.z)
	rotation.y = yaw if instant else lerp_angle(rotation.y, yaw, 0.12)


func deactivate() -> void:
	set_physics_process(false)
	set_process(false)
	visible = false
	remove_from_group("interactable")


func _target_pos() -> Vector3:
	var veh: Node = GameState.vehicle
	if veh != null and is_instance_valid(veh) and veh.get("driver") != null:
		return (veh as Node3D).global_position
	return (GameState.player as Node3D).global_position


func _lit_and_seen() -> Array:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return [false, false]
	var to := global_position + Vector3(0, 1.0, 0) - cam.global_position
	var d := to.length()
	if d < 0.1:
		return [true, true]
	var facing := (-cam.global_transform.basis.z).dot(to / d)
	var seen := facing > 0.45 and d < 32.0
	var veh: Node = GameState.vehicle
	var driving := veh != null and is_instance_valid(veh) and veh.get("driver") != null
	var lit := false
	if driving:
		lit = (facing > 0.5 and d < 24.0) or d < 9.0
	else:
		var fl: Variant = (GameState.player as Node).get("flashlight")
		lit = fl != null and (fl as Node3D).visible and facing > 0.88 and d < 22.0
	return [lit, seen]


func _physics_process(delta: float) -> void:
	_t += delta
	_moving = false
	_caught_cd = maxf(0.0, _caught_cd - delta)
	if GameState.player == null:
		return
	var ppos := (GameState.player as Node3D).global_position
	match mode:
		"patrol":
			_do_patrol(delta)
		"follow":
			var tp := ppos
			var d := tp - global_position
			d.y = 0.0
			if d.length() > 2.0:
				var step := minf(d.length() - 1.8, (4.4 if d.length() > 6.0 else 3.0) * delta)
				global_position += d.normalized() * step
				face_point(tp)
				_moving = true
		"hunter", "watcher":
			var tp2 := _target_pos()
			var d2 := tp2 - global_position
			d2.y = 0.0
			var dist := d2.length()
			var info := _lit_and_seen()
			var lit: bool = info[0]
			var seen: bool = info[1]
			if lit:
				if mode == "hunter" and dist < 14.0:
					global_position -= d2.normalized() * 2.2 * delta     # flee from the light
					face_point(tp2)
			elif mode == "watcher" and seen:
				pass                                                         # frozen while watched
			elif dist < 38.0:
				global_position += d2.normalized() * speed * delta
				_moving = true
				if dist < 1.25 and _caught_cd <= 0.0:
					_caught_cd = 3.0
					GameState.creature_caught.emit()
			if not lit:
				face_point(tp2)
		_:
			if look_at_player and ppos.distance_to(global_position) < 7.0:
				face_point(ppos)
	_animate(delta)


func _do_patrol(delta: float) -> void:
	if _pause > 0.0:
		_pause -= delta
		return
	var goal := patrol_b if _target_b else patrol_a
	var d := goal - global_position
	d.y = 0.0
	if d.length() < 0.4:
		_target_b = not _target_b
		_pause = randf_range(1.5, 4.0)
		return
	global_position += d.normalized() * speed * delta
	face_point(goal)
	_moving = true


func _animate(delta: float) -> void:
	if _moving:
		_phase += delta * speed * 5.0
		var sw := sin(_phase) * 0.55
		for i in range(_legs.size()):
			(_legs[i] as Node3D).rotation.x = sw if i % 2 == 0 else -sw
		for i in range(_arms.size()):
			if not traits.has("zombie"):
				(_arms[i] as Node3D).rotation.x = -sw * 0.7 if i % 2 == 0 else sw * 0.7
		_root.position.y = absf(sin(_phase)) * 0.03
	else:
		for l in _legs:
			(l as Node3D).rotation.x = lerpf((l as Node3D).rotation.x, 0.0, 0.2)
		if not traits.has("zombie"):
			for a in _arms:
				(a as Node3D).rotation.x = lerpf((a as Node3D).rotation.x, 0.0, 0.2)
		_root.position.y = sin(_t * 1.6) * 0.008
