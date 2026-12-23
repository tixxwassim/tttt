class_name Pickup
extends Interactable
## Collectible item / readable clue. Configure with setup() before add_child().

var pid: String = ""            # unique id (used by the save system)
var kind: String = "coin"       # coin, key, note, can, bag
var item_id: String = ""
var name_key: String = ""
var desc_key: String = ""
var is_clue: bool = false
var title_key: String = ""
var text_key: String = ""
var set_flags: Array = []
var glow: bool = false

var _base_y: float = 0.0
var _t: float = 0.0
var _visual: Node3D


func setup(d: Dictionary) -> void:
	pid = d.get("pid", "")
	kind = d.get("kind", "coin")
	item_id = d.get("item_id", "")
	name_key = d.get("name", "")
	desc_key = d.get("desc", "")
	is_clue = d.get("is_clue", false)
	title_key = d.get("title", "")
	text_key = d.get("text", "")
	set_flags = d.get("flags", [])
	glow = d.get("glow", false)
	interact_range = 2.4


func _ready() -> void:
	_t = randf() * 6.0
	_visual = Node3D.new()
	add_child(_visual)
	_build_visual()
	if glow:
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.85, 0.5)
		l.light_energy = 0.7
		l.omni_range = 2.6
		l.position = Vector3(0, 0.25, 0)
		add_child(l)
	set_process(true)


func _mesh(m: Mesh, mat: String, pos: Vector3 = Vector3.ZERO, rot_deg: Vector3 = Vector3.ZERO) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.material_override = Mats.get_mat(mat)
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_visual.add_child(mi)


func _build_visual() -> void:
	match kind:
		"coin":
			var c := CylinderMesh.new()
			c.top_radius = 0.11
			c.bottom_radius = 0.11
			c.height = 0.025
			c.radial_segments = 14
			_mesh(c, "gold", Vector3(0, 0.15, 0), Vector3(90, 0, 0))
		"key":
			var shaft := BoxMesh.new()
			shaft.size = Vector3(0.22, 0.035, 0.035)
			_mesh(shaft, "brass", Vector3(0.0, 0.12, 0.0))
			var ring := TorusMesh.new()
			ring.inner_radius = 0.035
			ring.outer_radius = 0.07
			ring.rings = 12
			ring.ring_segments = 6
			_mesh(ring, "brass", Vector3(-0.14, 0.12, 0.0), Vector3(90, 0, 0))
			var tooth := BoxMesh.new()
			tooth.size = Vector3(0.04, 0.07, 0.03)
			_mesh(tooth, "brass", Vector3(0.09, 0.09, 0.0))
		"toy":
			var tb := BoxMesh.new()
			tb.size = Vector3(0.2, 0.07, 0.1)
			_mesh(tb, "fuelcan", Vector3(0, 0.07, 0))
			var tc := BoxMesh.new()
			tc.size = Vector3(0.09, 0.05, 0.08)
			_mesh(tc, "paper", Vector3(0, 0.125, 0))
			for wx in [-0.07, 0.07]:
				var tw := CylinderMesh.new()
				tw.top_radius = 0.03
				tw.bottom_radius = 0.03
				tw.height = 0.11
				_mesh(tw, "rubber", Vector3(wx, 0.03, 0), Vector3(90, 0, 0))
		"note":
			var p := BoxMesh.new()
			p.size = Vector3(0.28, 0.012, 0.2)
			_mesh(p, "paper", Vector3(0, 0.08, 0), Vector3(0, 20, 0))
		"can":
			var body := BoxMesh.new()
			body.size = Vector3(0.32, 0.42, 0.16)
			_mesh(body, "fuelcan", Vector3(0, 0.21, 0))
			var spout := CylinderMesh.new()
			spout.top_radius = 0.035
			spout.bottom_radius = 0.045
			spout.height = 0.12
			_mesh(spout, "metal", Vector3(0.08, 0.48, 0))
		"bag":
			var bag := BoxMesh.new()
			bag.size = Vector3(0.4, 0.5, 0.22)
			_mesh(bag, "canvas", Vector3(0, 0.25, 0))
			var flap := BoxMesh.new()
			flap.size = Vector3(0.42, 0.06, 0.24)
			_mesh(flap, "wood", Vector3(0, 0.52, 0))
		_:
			var s := SphereMesh.new()
			s.radius = 0.08
			s.height = 0.16
			_mesh(s, "gold", Vector3(0, 0.15, 0))
	_base_y = _visual.position.y


func _process(delta: float) -> void:
	_t += delta
	if kind == "coin" or kind == "key":
		_visual.rotation.y += delta * 1.6
	_visual.position.y = _base_y + sin(_t * 2.0) * 0.025


func interact_point() -> Vector3:
	return global_position + Vector3(0, 0.2, 0)


func get_prompt() -> String:
	if is_clue:
		return "%s: %s" % [Loc.t("p_read"), Loc.t(title_key)]
	return "%s %s" % [Loc.t("p_take"), Loc.t(name_key)]


func interact(_player: Node) -> void:
	if is_clue:
		GameState.add_clue(item_id if item_id != "" else pid, title_key, text_key)
		AudioBank.play_2d(self, "page", -4.0)
		GameState.note_opened.emit(Loc.t(title_key), Loc.t(text_key))
	else:
		GameState.add_item(item_id, name_key, desc_key)
		AudioBank.play_2d(self, "pickup", -4.0)
		GameState.message.emit(Loc.t("m_picked") % Loc.t(name_key))
	GameState.flags["picked_" + pid] = true
	for f in set_flags:
		GameState.set_flag(f)
	remove_from_group("interactable")
	queue_free()
