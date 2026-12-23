class_name Door
extends Interactable
## Hinged door. The node origin is the hinge; the panel extends along +X when closed.

var door_id: String = ""
var required_item: String = ""     # empty = never locked
var locked_hint: String = "m_locked"      # Loc key shown when locked and no key
var unlock_flag: String = ""       # mission flag set when the door is unlocked
var width: float = 1.1
var height: float = 2.1
var open_angle_deg: float = -100.0

var is_open: bool = false
var unlocked: bool = false
var _pivot: Node3D
var _tween: Tween


func _ready() -> void:
	interact_range = 2.4
	_pivot = Node3D.new()
	add_child(_pivot)
	var body := StaticBody3D.new()
	_pivot.add_child(body)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(width, height, 0.07)
	cs.shape = bs
	cs.position = Vector3(width * 0.5, height * 0.5, 0.0)
	body.add_child(cs)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(width, height, 0.07)
	mi.mesh = bm
	mi.material_override = Mats.get_mat("door")
	mi.position = Vector3(width * 0.5, height * 0.5, 0.0)
	_pivot.add_child(mi)
	var handle := MeshInstance3D.new()
	var hm := BoxMesh.new()
	hm.size = Vector3(0.12, 0.04, 0.12)
	handle.mesh = hm
	handle.material_override = Mats.get_mat("brass")
	handle.position = Vector3(width - 0.14, 1.0, 0.0)
	_pivot.add_child(handle)

	unlocked = required_item == "" or GameState.has_flag("door_%s_unlocked" % door_id)
	if unlocked and GameState.has_flag("door_%s_open" % door_id):
		is_open = true
		_pivot.rotation_degrees.y = open_angle_deg


func interact_point() -> Vector3:
	return _pivot.global_transform * Vector3(width * 0.5, 1.1, 0.0)


func get_prompt() -> String:
	if not unlocked:
		if GameState.has_item(required_item):
			return Loc.t("p_unlock")
		return Loc.t("p_locked")
	return Loc.t("p_close") if is_open else Loc.t("p_open")


func interact(_player: Node) -> void:
	if not unlocked:
		if GameState.has_item(required_item):
			unlocked = true
			GameState.flags["door_%s_unlocked" % door_id] = true
			AudioBank.play_3d(self, "unlock", global_position, 0.0)
			GameState.message.emit(Loc.t("m_unlocked"))
			if unlock_flag != "":
				GameState.set_flag(unlock_flag)
		else:
			AudioBank.play_3d(self, "locked", global_position, 2.0)
			GameState.message.emit(Loc.t(locked_hint))
			return
	_set_open(not is_open)


func _set_open(open: bool) -> void:
	is_open = open
	GameState.flags["door_%s_open" % door_id] = open
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = create_tween()
	if open:
		# latch clicks, hinge creaks, door eases out and settles with a tiny rebound
		AudioBank.play_3d(self, "door_open", global_position, 0.0, randf_range(0.95, 1.05))
		_tween.tween_property(_pivot, "rotation_degrees:y", open_angle_deg, 0.95).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_tween.tween_property(_pivot, "rotation_degrees:y", open_angle_deg * 0.97, 0.12).set_trans(Tween.TRANS_SINE)
	else:
		# swings shut, slams at ~0.55 s (matches the sound), bounces slightly off the frame
		AudioBank.play_3d(self, "door_close", global_position, 0.0, randf_range(0.95, 1.05))
		_tween.tween_property(_pivot, "rotation_degrees:y", 0.0, 0.55).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		_tween.tween_property(_pivot, "rotation_degrees:y", open_angle_deg * 0.04, 0.07).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		_tween.tween_property(_pivot, "rotation_degrees:y", 0.0, 0.1).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
