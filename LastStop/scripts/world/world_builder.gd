class_name WorldBuilder
extends Node3D
## Builds the whole game world procedurally at load time (terrain, roads,
## town, gas station, chapel, props, forest, pickups, doors).
## Conventions: +Z is south, a building's FRONT faces local -Z.

const WORLD_CELLS := 128
const CELL := 8.0
const FLAT_RADIUS := 185.0
const BOUNDARY_RADIUS := 300.0

const SPAWN_POS := Vector3(-8.0, 0.2, 7.5)
const CAR_POS := Vector3(-13.0, 0.9, 3.0)
const CAR_YAW := PI * 0.5    # car faces east (the car's front is local +Z)

var noise_a: FastNoiseLite
var noise_b: FastNoiseLite
var rng := RandomNumberGenerator.new()

var _prop_mbs: Dictionary = {}         # Vector2i chunk -> MeshBuilder (small props, world space)
var _pbody: StaticBody3D
var _rects: Array = []                 # Rect2 no-spawn zones (x,z)
var _circles: Array = []               # Vector3(x, z, radius) no-spawn zones
var _coin_slots: Array = []


func build() -> void:
	rng.seed = 20260101
	noise_a = FastNoiseLite.new()
	noise_a.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise_a.frequency = 0.006
	noise_a.seed = 11
	noise_b = FastNoiseLite.new()
	noise_b.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise_b.frequency = 0.0045
	noise_b.seed = 77
	noise_b.fractal_octaves = 3
	_pbody = StaticBody3D.new()
	_pbody.name = "PropsBody"
	add_child(_pbody)

	GameState.loading_step.emit("terrain")
	await get_tree().process_frame
	_build_terrain()
	await get_tree().process_frame
	GameState.loading_step.emit("roads")
	_build_roads()
	await get_tree().process_frame
	GameState.loading_step.emit("town")
	await _build_town()
	GameState.loading_step.emit("props")
	await get_tree().process_frame
	_build_props()
	await get_tree().process_frame
	GameState.loading_step.emit("forest")
	_build_forest()
	_build_boundary()
	await get_tree().process_frame
	GameState.loading_step.emit("finishing")
	_finish_props()
	apply_quality(GameState.quality)


# ================================================================ terrain
func terrain_height(x: float, z: float) -> float:
	var r := sqrt(x * x + z * z)
	if r < FLAT_RADIUS:
		return 0.0
	var roll_t := smoothstep(FLAT_RADIUS, FLAT_RADIUS + 90.0, r)
	var h := roll_t * noise_a.get_noise_2d(x, z) * 7.0 + roll_t * 4.0
	var m_t := smoothstep(FLAT_RADIUS + 25.0, FLAT_RADIUS + 160.0, r)
	var ridge := 1.0 - absf(noise_b.get_noise_2d(x, z))
	h += m_t * (28.0 + 120.0 * (0.35 + 0.65 * ridge * ridge))
	return h


func _terrain_color(y: float, nrm: Vector3, x: float, z: float) -> Color:
	var r := sqrt(x * x + z * z)
	var slope := 1.0 - nrm.y
	var grass := Color(0.17, 0.26, 0.12)
	var dirt := Color(0.27, 0.22, 0.15)
	var rock := Color(0.3, 0.3, 0.33)
	var snow := Color(0.62, 0.68, 0.8)
	var c := grass.lerp(dirt, clampf(noise_a.get_noise_2d(x * 3.0, z * 3.0) * 0.8 + 0.2, 0.0, 0.7))
	c = c.lerp(Color(0.24, 0.21, 0.15), 1.0 - smoothstep(90.0, 150.0, r))
	c = c.lerp(rock, clampf(smoothstep(0.15, 0.4, slope) + smoothstep(30.0, 60.0, y) * 0.5, 0.0, 1.0))
	c = c.lerp(snow, smoothstep(85.0, 110.0, y))
	return c


func _build_terrain() -> void:
	var n := WORLD_CELLS + 1
	var half := WORLD_CELLS * CELL * 0.5
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var uvs := PackedVector2Array()
	var tangs := PackedFloat32Array()
	verts.resize(n * n)
	norms.resize(n * n)
	cols.resize(n * n)
	uvs.resize(n * n)
	tangs.resize(n * n * 4)
	for j in range(n):
		for i in range(n):
			var x: float = -half + float(i) * CELL
			var z: float = -half + float(j) * CELL
			var y := terrain_height(x, z)
			var idx := j * n + i
			verts[idx] = Vector3(x, y, z)
			uvs[idx] = Vector2(x, z) / 10.0
			# the town plateau is perfectly flat: skip the 4 extra height lookups there (faster loading)
			var nrm := Vector3.UP
			if x * x + z * z > 25600.0:
				var hl := terrain_height(x - CELL, z)
				var hr := terrain_height(x + CELL, z)
				var hd := terrain_height(x, z - CELL)
				var hu := terrain_height(x, z + CELL)
				nrm = Vector3(hl - hr, 2.0 * CELL, hd - hu).normalized()
			norms[idx] = nrm
			var tn := (Vector3(1, 0, 0) - nrm * nrm.x).normalized()
			tangs[idx * 4] = tn.x
			tangs[idx * 4 + 1] = tn.y
			tangs[idx * 4 + 2] = tn.z
			tangs[idx * 4 + 3] = 1.0
			cols[idx] = _terrain_color(y, nrm, x, z)
	# split into 16x16-cell chunks so the parts of the terrain outside the view are culled
	var cc := 16
	var cn := cc + 1
	var faces := PackedVector3Array()
	var mat := Mats.get_mat("terrain")
	for cj in range(WORLD_CELLS / cc):
		for ci in range(WORLD_CELLS / cc):
			var cv := PackedVector3Array()
			var cnorm := PackedVector3Array()
			var ccol := PackedColorArray()
			var cuv := PackedVector2Array()
			var ctan := PackedFloat32Array()
			var cidx := PackedInt32Array()
			var ccx := -half + (float(ci) + 0.5) * float(cc) * CELL
			var ccz := -half + (float(cj) + 0.5) * float(cc) * CELL
			var near := sqrt(ccx * ccx + ccz * ccz) < 380.0
			for j in range(cn):
				for i in range(cn):
					var g := (cj * cc + j) * n + (ci * cc + i)
					cv.append(verts[g])
					cnorm.append(norms[g])
					ccol.append(cols[g])
					cuv.append(uvs[g])
					ctan.append_array(PackedFloat32Array([tangs[g * 4], tangs[g * 4 + 1], tangs[g * 4 + 2], tangs[g * 4 + 3]]))
			for j in range(cc):
				for i in range(cc):
					var a := j * cn + i
					var b := a + 1
					var c := a + cn
					var d := c + 1
					cidx.append_array(PackedInt32Array([a, b, d, a, d, c]))
					if near:
						faces.append_array(PackedVector3Array([cv[a], cv[b], cv[d], cv[a], cv[d], cv[c]]))
			var arrays: Array = []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX] = cv
			arrays[Mesh.ARRAY_NORMAL] = cnorm
			arrays[Mesh.ARRAY_TANGENT] = ctan
			arrays[Mesh.ARRAY_COLOR] = ccol
			arrays[Mesh.ARRAY_TEX_UV] = cuv
			arrays[Mesh.ARRAY_INDEX] = cidx
			var mesh := ArrayMesh.new()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			var mi := MeshInstance3D.new()
			mi.name = "Terrain_%d_%d" % [ci, cj]
			mi.mesh = mesh
			mi.material_override = mat
			add_child(mi)
	var body := StaticBody3D.new()
	body.name = "TerrainBody"
	var cs := CollisionShape3D.new()
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	shape.backface_collision = true
	cs.shape = shape
	body.add_child(cs)
	add_child(body)


## Called by game.gd when the graphics preset changes: trees only cast shadows on High.
func apply_quality(q: int) -> void:
	for t in get_tree().get_nodes_in_group("tree_mmi"):
		(t as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if q >= 2 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


# ================================================================== roads
func _ribbon(a: Vector3, b: Vector3, width: float, y: float, mat_key: String, v_tile: float) -> void:
	var dir := (b - a).normalized()
	var right := dir.cross(Vector3.UP).normalized()
	var seg_len := a.distance_to(b)
	var hw := width * 0.5
	var up := Vector3(0, y, 0)
	var verts := PackedVector3Array([a - right * hw + up, a + right * hw + up, b - right * hw + up, b + right * hw + up])
	var uvs := PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(0, seg_len / v_tile), Vector2(1, seg_len / v_tile)])
	var norms := PackedVector3Array([Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP])
	var indices := PackedInt32Array([0, 2, 3, 0, 3, 1])
	var tg := PackedFloat32Array()
	for i in range(4):
		tg.append_array(PackedFloat32Array([right.x, right.y, right.z, 1.0]))
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TANGENT] = tg
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = Mats.get_road_mat() if mat_key == "road" else Mats.get_mat(mat_key)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _build_roads() -> void:
	var y := 0.06
	_ribbon(Vector3(-165, 0, 0), Vector3(165, 0, 0), 9.0, y, "road", 8.0)
	_ribbon(Vector3(0, 0, -165), Vector3(0, 0, -4.5), 7.0, y, "road", 8.0)
	_ribbon(Vector3(0, 0, 4.5), Vector3(0, 0, 165), 7.0, y, "road", 8.0)
	for zz in [-48.0, 48.0]:
		_ribbon(Vector3(-110, 0, zz), Vector3(-3.5, 0, zz), 7.0, y, "road", 8.0)
		_ribbon(Vector3(3.5, 0, zz), Vector3(110, 0, zz), 7.0, y, "road", 8.0)
	# Willow Lane: from the main street north, then east to the little shop
	_ribbon(Vector3(88, 0, -4.5), Vector3(88, 0, -34), 5.0, y, "road", 8.0)
	_ribbon(Vector3(90.5, 0, -34), Vector3(116, 0, -34), 5.0, y + 0.012, "road", 8.0)


func _on_road(x: float, z: float, margin: float) -> bool:
	if absf(z) < 4.5 + margin and absf(x) < 170.0:
		return true
	if absf(x) < 3.5 + margin and absf(z) < 170.0:
		return true
	for zz in [-48.0, 48.0]:
		if absf(z - zz) < 3.5 + margin and absf(x) < 112.0:
			return true
	return false


func _blocked(x: float, z: float, margin: float) -> bool:
	if _on_road(x, z, margin):
		return true
	for r in _rects:
		var rc: Rect2 = r
		if rc.grow(margin).has_point(Vector2(x, z)):
			return true
	for c in _circles:
		var cv: Vector3 = c
		if Vector2(x, z).distance_to(Vector2(cv.x, cv.y)) < cv.z + margin:
			return true
	return false


# ============================================================ building kit
func _solid(mb: MeshBuilder, body: StaticBody3D, key: String, center: Vector3, size: Vector3, bs: Basis = Basis.IDENTITY, collide: bool = true) -> void:
	mb.add_box(key, center, size, bs)
	if collide:
		var cs := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = size
		cs.shape = sh
		cs.transform = Transform3D(bs, center)
		body.add_child(cs)


func _wall_piece(mb: MeshBuilder, body: StaticBody3D, key: String, origin: Vector3, axis: int, a: float, b: float, y0: float, y1: float, thick: float) -> void:
	if b - a < 0.02 or y1 - y0 < 0.02:
		return
	var mid := (a + b) * 0.5
	var yc := (y0 + y1) * 0.5
	if axis == 0:
		_solid(mb, body, key, origin + Vector3(mid, yc, 0.0), Vector3(b - a, y1 - y0, thick))
	else:
		_solid(mb, body, key, origin + Vector3(0.0, yc, mid), Vector3(thick, y1 - y0, b - a))


## Wall with rectangular openings. ops: [[centre, width, y0, y1], ...] measured
## along the wall from its centre. axis 0 = along X, 1 = along Z.
func _wall(mb: MeshBuilder, body: StaticBody3D, key: String, origin: Vector3, axis: int, length: float, height: float, thick: float, ops: Array) -> void:
	var sorted_ops: Array = ops.duplicate()
	sorted_ops.sort_custom(func(p, q): return p[0] < q[0])
	var cursor := -length * 0.5
	for o in sorted_ops:
		var x0: float = maxf(float(o[0]) - float(o[1]) * 0.5, -length * 0.5)
		var x1: float = minf(float(o[0]) + float(o[1]) * 0.5, length * 0.5)
		if x0 > cursor + 0.01:
			_wall_piece(mb, body, key, origin, axis, cursor, x0, 0.0, height, thick)
		if float(o[2]) > 0.01:
			_wall_piece(mb, body, key, origin, axis, x0, x1, 0.0, float(o[2]), thick)
		if float(o[3]) < height - 0.01:
			_wall_piece(mb, body, key, origin, axis, x0, x1, float(o[3]), height, thick)
		cursor = x1
	if cursor < length * 0.5 - 0.01:
		_wall_piece(mb, body, key, origin, axis, cursor, length * 0.5, 0.0, height, thick)


func _roof_gable(mb: MeshBuilder, key: String, wall_key: String, w: float, d: float, h: float, rise: float) -> void:
	var half := d * 0.5
	var ang := atan2(rise, half)
	var slope_len := sqrt(half * half + rise * rise)
	var ov := 0.5
	var size := Vector3(w + 2.0 * ov, 0.14, slope_len + ov)
	var base_f := Vector3(0.0, h + rise * 0.5, -half * 0.5)
	var dir_f := Vector3(0.0, -sin(ang), -cos(ang))
	var nrm_f := Vector3(0.0, cos(ang), -sin(ang))
	mb.add_box(key, base_f + dir_f * ov * 0.5 + nrm_f * 0.07, size, Basis(Vector3.RIGHT, -ang))
	var base_b := Vector3(0.0, h + rise * 0.5, half * 0.5)
	var dir_b := Vector3(0.0, -sin(ang), cos(ang))
	var nrm_b := Vector3(0.0, cos(ang), sin(ang))
	mb.add_box(key, base_b + dir_b * ov * 0.5 + nrm_b * 0.07, size, Basis(Vector3.RIGHT, ang))
	mb.add_box(key, Vector3(0.0, h + rise + 0.08, 0.0), Vector3(w + 2.0 * ov, 0.14, 0.35))
	mb.add_gable_x(wall_key, w * 0.5 + 0.012, h, rise, d, 1.0)
	mb.add_gable_x(wall_key, -w * 0.5 - 0.012, h, rise, d, -1.0)


func _sign(parent: Node3D, text: String, pos: Vector3, rot_y: float, px: float, col: Color) -> Label3D:
	var l := Label3D.new()
	if Loc.S.has(text):
		l.set_meta("loc_key", text)
		l.add_to_group("loc_sign")
		l.text = Loc.t(text)
	else:
		l.text = text
	l.font = load("res://assets/fonts/DejaVuSans-Bold.ttf") as Font
	l.font_size = 96
	l.pixel_size = px
	l.modulate = col
	l.outline_size = 12
	l.outline_modulate = Color(0, 0, 0, 1)
	l.shaded = false
	l.position = pos
	l.rotation.y = rot_y
	parent.add_child(l)
	return l


func _omni(pos: Vector3, col: Color, energy: float, rng_m: float, flicker: bool) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.light_color = col
	l.light_energy = energy
	l.omni_range = rng_m
	l.shadow_enabled = false
	l.add_to_group("lod_light")
	l.distance_fade_enabled = true
	l.distance_fade_begin = 70.0
	l.distance_fade_length = 25.0
	add_child(l)
	l.position = pos
	if flicker:
		l.add_to_group("flicker")
		l.set_meta("base_energy", energy)
	return l


func _add_pickup(d: Dictionary, pos: Vector3) -> void:
	if GameState.has_flag("picked_" + str(d["pid"])):
		return
	var p := Pickup.new()
	p.setup(d)
	add_child(p)
	p.position = pos


func _make_building(o: Dictionary) -> Node3D:
	var w: float = o["w"]
	var d: float = o["d"]
	var h: float = o["h"]
	var node := Node3D.new()
	node.name = str(o["id"])
	node.position = Vector3(o["x"], 0.0, o["z"])
	node.rotation.y = o["rot"]
	node.set_meta("w", w)
	node.set_meta("d", d)
	add_child(node)
	var body := StaticBody3D.new()
	node.add_child(body)
	var mb := MeshBuilder.new()
	var t := 0.25
	var wall_key: String = o["wall"]
	var door_cx: float = o.get("door_cx", -w * 0.25)

	var front_ops: Array = [[door_cx, 1.1, 0.0, 2.1]]
	front_ops.append_array(o.get("extra_front", []))
	front_ops.append_array(o.get("front_windows", [[w * 0.25, 1.2, 1.0, 2.1]]))
	var back_ops: Array = o.get("back_windows", [[-w * 0.2, 1.2, 1.0, 2.1], [w * 0.2, 1.2, 1.0, 2.1]])
	var side_ops: Array = o.get("side_windows", [[0.0, 1.2, 1.0, 2.1]])
	var left_ops: Array = o.get("left_windows", side_ops)
	var right_ops: Array = o.get("right_windows", side_ops)
	var lit: bool = o.get("lit", true)

	_solid(mb, body, "floor", Vector3(0, -0.04, 0), Vector3(w, 0.2, d))
	_solid(mb, body, "plaster_c", Vector3(0, h + 0.07, 0), Vector3(w, 0.15, d), Basis.IDENTITY, false)
	_wall(mb, body, wall_key, Vector3(0, 0, -d * 0.5), 0, w + t, h, t, front_ops)
	_wall(mb, body, wall_key, Vector3(0, 0, d * 0.5), 0, w + t, h, t, back_ops)
	_wall(mb, body, wall_key, Vector3(-w * 0.5, 0, 0), 1, d - t, h, t, left_ops)
	_wall(mb, body, wall_key, Vector3(w * 0.5, 0, 0), 1, d - t, h, t, right_ops)
	_add_panes(mb, Vector3(0, 0, -d * 0.5), 0, front_ops, lit, 0)
	_add_panes(mb, Vector3(0, 0, d * 0.5), 0, back_ops, lit, 3)
	_add_panes(mb, Vector3(-w * 0.5, 0, 0), 1, left_ops, lit, 5)
	_add_panes(mb, Vector3(w * 0.5, 0, 0), 1, right_ops, lit, 9)
	if o.has("partition_x"):
		_wall(mb, body, wall_key, Vector3(float(o["partition_x"]), 0, 0), 1, d - t, h, 0.2, [])

	if o.get("type", "gable") == "gable":
		_roof_gable(mb, str(o.get("roof", "roof_red")), wall_key, w, d, h, float(o.get("rise", 1.7)))
	else:
		_solid(mb, body, str(o.get("roof", "roof_metal")), Vector3(0, h + 0.3, 0), Vector3(w + 0.6, 0.3, d + 0.6), Basis.IDENTITY, false)

	if o.get("furnish", true):
		_solid(mb, body, "wood", Vector3(w * 0.5 - 1.4, 0.4, d * 0.5 - 1.0), Vector3(1.3, 0.8, 0.85))
		_solid(mb, body, "wood", Vector3(-0.5, 0.9, d * 0.5 - 0.45), Vector3(1.6, 1.8, 0.4))
		if o.get("bed", true):
			_solid(mb, body, "wood", Vector3(-w * 0.5 + 1.2, 0.3, d * 0.5 - 1.5), Vector3(1.1, 0.6, 2.1))
	for bx in o.get("boxes", []):
		var collide: bool = bx[3] if bx.size() > 3 else true
		_solid(mb, body, str(bx[0]), bx[1], bx[2], Basis.IDENTITY, collide)

	var mi := MeshInstance3D.new()
	mi.mesh = mb.build()
	mi.visibility_range_end = 150.0
	node.add_child(mi)

	# occluder: things hidden behind this building are not drawn (inside the building it is ignored)
	var occ := OccluderInstance3D.new()
	var bo := BoxOccluder3D.new()
	bo.size = Vector3(w - 0.3, h - 0.1, d - 0.3)
	occ.occluder = bo
	occ.position = Vector3(0, h * 0.5, 0)
	node.add_child(occ)

	# front door
	var door := Door.new()
	door.door_id = str(o["id"]) + "_front"
	door.required_item = str(o.get("door_req", ""))
	door.locked_hint = str(o.get("door_hint", "m_locked"))
	door.unlock_flag = str(o.get("unlock_flag", ""))
	node.add_child(door)
	door.position = Vector3(door_cx - 0.55, 0.0, -d * 0.5)
	node.set_meta("door_world", node.transform * Vector3(door_cx, 1.1, -d * 0.5))

	if o.has("sign"):
		_sign(node, str(o["sign"]), Vector3(0, h + 0.9, -d * 0.5 - 0.2), PI, 0.012, Color(0.9, 0.85, 0.7))

	# no-spawn footprint (axis aligned: rot is 0, PI or PI/2)
	var rw := w
	var rd := d
	if absf(sin(float(o["rot"]))) > 0.7:
		rw = d
		rd = w
	_rects.append(Rect2(Vector2(float(o["x"]) - rw * 0.5 - 1.5, float(o["z"]) - rd * 0.5 - 1.5), Vector2(rw + 3.0, rd + 3.0)))
	return node


## Window glass: warm lit panes (the town is inhabited) or dark glass; ops entries may carry a 5th item = material key.
func _add_panes(mb: MeshBuilder, origin: Vector3, axis: int, ops: Array, lit_default: bool, seed_i: int) -> void:
	var i := seed_i
	for o in ops:
		if float(o[2]) < 0.5:
			continue
		var key := "window_lit" if (lit_default and (i * 7 + 3) % 5 != 0) else "window_dark"
		if o.size() > 4:
			key = str(o[4])
		i += 1
		var wd := float(o[1])
		var yc := (float(o[2]) + float(o[3])) * 0.5
		var hh := float(o[3]) - float(o[2])
		if axis == 0:
			mb.add_box(key, origin + Vector3(float(o[0]), yc, 0.0), Vector3(wd, hh, 0.05))
		else:
			mb.add_box(key, origin + Vector3(0.0, yc, float(o[0])), Vector3(0.05, hh, wd))


func _table_pos(b: Node3D, slot: int) -> Vector3:
	var w: float = b.get_meta("w")
	var d: float = b.get_meta("d")
	return b.transform * Vector3(w * 0.5 - 1.4 + float(slot - 1) * 0.35, 0.82, d * 0.5 - 1.0)


# =================================================================== town
var spots: Dictionary = {}       # named world positions used by the story director
var refs: Dictionary = {}        # named nodes (hotel lights, wardrobe, monster...)
var triggers: Dictionary = {}    # Area3D triggers by name


func _front_pos(b: Node3D, dx: float, dz: float) -> Vector3:
	var d: float = b.get_meta("d")
	return b.transform * Vector3(dx, 0.0, -d * 0.5 - dz)


func _trigger(tname: String, pos: Vector3, size: Vector3) -> Area3D:
	var a := Area3D.new()
	a.name = "Trigger_" + tname
	a.collision_layer = 0
	a.collision_mask = 6
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	a.add_child(cs)
	add_child(a)
	a.position = pos
	triggers[tname] = a
	return a


func _build_town() -> void:
	var shops: Array = [
		{"id": "cafe", "x": -45.0, "z": -13.5, "rot": PI, "w": 12.0, "d": 9.0, "h": 4.4, "wall": "brick", "type": "flat", "roof": "roof_metal", "sign": "sign_cafe", "bed": false},
		{"id": "bakery", "x": -22.0, "z": -13.5, "rot": PI, "w": 10.0, "d": 8.0, "h": 4.0, "wall": "siding_red", "type": "flat", "roof": "roof_metal", "sign": "sign_bakery", "bed": false},
		{"id": "hall", "x": 26.0, "z": -14.0, "rot": PI, "w": 16.0, "d": 10.0, "h": 5.5, "wall": "brick", "type": "gable", "roof": "roof_dark", "sign": "sign_hall", "bed": false, "rise": 2.4},
		{"id": "school", "x": -80.0, "z": -14.0, "rot": PI, "w": 20.0, "d": 10.0, "h": 4.5, "wall": "plaster_a", "type": "gable", "roof": "roof_red", "sign": "sign_school", "bed": false, "rise": 2.2},
		{"id": "post", "x": -46.0, "z": 13.5, "rot": 0.0, "w": 10.0, "d": 8.0, "h": 4.2, "wall": "plaster_c", "type": "flat", "roof": "roof_metal", "sign": "sign_post", "bed": false},
		{"id": "grocery", "x": -20.0, "z": 13.5, "rot": 0.0, "w": 8.0, "d": 8.0, "h": 4.0, "wall": "siding_green", "type": "flat", "roof": "roof_metal", "sign": "sign_grocery", "bed": false},
		{"id": "pharmacy", "x": 22.0, "z": 13.5, "rot": 0.0, "w": 10.0, "d": 8.0, "h": 4.0, "wall": "plaster_b", "type": "flat", "roof": "roof_metal", "sign": "sign_pharmacy", "bed": false},
	]
	var sn: Dictionary = {}
	for s in shops:
		sn[s["id"]] = _make_building(s)
		await get_tree().process_frame

	var school: Node3D = sn["school"]
	var dp := _table_pos(school, 1)
	_add_pickup({"pid": "drawing", "kind": "note", "item_id": "clue_drawing", "is_clue": true, "title": "c_drawing", "text": "c_drawing_t", "flags": ["got_drawing"], "glow": true}, dp)
	GameState.markers["school"] = dp
	spots["school"] = dp
	var bk: Node3D = sn["bakery"]
	spots["baker"] = _front_pos(bk, -float(bk.get_meta("w")) * 0.25, 1.6)
	GameState.markers["baker"] = spots["baker"] + Vector3(0, 1.8, 0)

	# missing-child posters
	var poster_pos: Array = [Vector3(-30.0, 1.25, -5.9), Vector3(6.0, 1.25, 5.4), Vector3(-45.0, 1.1, 24.0)]
	for i in range(poster_pos.size()):
		_add_pickup({"pid": "poster_%d" % i, "kind": "note", "item_id": "clue_poster_%d" % i, "is_clue": true, "title": "c_poster", "text": "c_poster_t"}, poster_pos[i])

	var wall_cycle: Array = ["siding_blue", "siding_white", "plaster_a", "siding_green", "plaster_b", "siding_red"]
	var roof_cycle: Array = ["roof_red", "roof_dark"]
	var specs: Array = []
	for x in [-85.0, -60.0, -35.0, 35.0, 60.0]:
		specs.append([x, -57.5, PI])
	for x in [-75.0, -50.0, 40.0, 70.0]:
		specs.append([x, -38.5, 0.0])
	for x in [40.0, 70.0]:
		specs.append([x, 38.5, PI])
	for x in [-85.0, -55.0, 35.0, 65.0]:
		specs.append([x, 57.5, 0.0])
	for i in range(specs.size()):
		var hs: Array = specs[i]
		if i % 4 == 0:
			await get_tree().process_frame
		_make_building({
			"id": "house_%d" % i, "x": hs[0], "z": hs[1], "rot": hs[2], "w": 7.5, "d": 7.0, "h": 3.2,
			"wall": wall_cycle[i % wall_cycle.size()], "roof": roof_cycle[i % 2], "type": "gable",
		})
	await get_tree().process_frame
	_build_park()
	_build_plaza()
	await get_tree().process_frame
	_build_lane_and_shop()
	await get_tree().process_frame
	_build_hotel()
	spots["spawn"] = SPAWN_POS
	spots["car"] = CAR_POS
	spots["exit"] = Vector3(163.0, 1.0, 0.0)
	GameState.markers["exit"] = spots["exit"]


# ------------------------------------------------------------------- park
func _build_park() -> void:
	_rects.append(Rect2(Vector2(-92.0, 20.0), Vector2(66.0, 28.0)))
	_ribbon(Vector3(-88, 0, 34), Vector3(-30, 0, 34), 2.4, 0.075, "concrete", 6.0)
	_ribbon(Vector3(-60, 0, 22), Vector3(-60, 0, 46), 2.4, 0.095, "concrete", 6.0)
	# swing set
	for sx in [-61.8, -58.2]:
		for sz in [31.0, 33.0]:
			_pbox("metal", Vector3(sx, 1.2, sz), Vector3(0.12, 2.4, 0.12))
	_pbox("metal", Vector3(-61.8, 2.4, 32.0), Vector3(0.12, 0.12, 2.2), Basis.IDENTITY, false)
	_pbox("metal", Vector3(-58.2, 2.4, 32.0), Vector3(0.12, 0.12, 2.2), Basis.IDENTITY, false)
	_pbox("metal", Vector3(-60.0, 2.4, 32.0), Vector3(3.8, 0.12, 0.12), Basis.IDENTITY, false)
	for sx in [-60.8, -59.2]:
		_pbox("wood", Vector3(sx, 0.55, 32.0), Vector3(0.45, 0.06, 0.3), Basis.IDENTITY, false)
		_pbox("metal", Vector3(sx, 1.5, 32.0), Vector3(0.03, 1.8, 0.03), Basis.IDENTITY, false)
	# slide
	_pbox("wood", Vector3(-52.0, 1.5, 30.0), Vector3(1.2, 0.1, 1.2))
	for sx in [-52.5, -51.5]:
		_pbox("metal", Vector3(sx, 0.75, 29.6), Vector3(0.1, 1.5, 0.1))
	_pbox("barrier", Vector3(-52.0, 0.75, 31.8), Vector3(0.9, 0.08, 2.5), Basis(Vector3.RIGHT, 0.55))
	# sandbox + seesaw + benches
	_pbox("wood", Vector3(-55.0, 0.15, 38.0), Vector3(3.2, 0.3, 3.2))
	_pbox("sand", Vector3(-55.0, 0.2, 38.0), Vector3(2.8, 0.3, 2.8), Basis.IDENTITY, false)
	_pbox("wood", Vector3(-70.0, 0.5, 36.0), Vector3(3.0, 0.1, 0.3), Basis(Vector3(0, 0, 1), 0.15))
	_pbox("metal", Vector3(-70.0, 0.25, 36.0), Vector3(0.2, 0.5, 0.4))
	for bp in [Vector3(-75, 0, 27), Vector3(-45, 0, 40), Vector3(-65, 0, 42)]:
		_pbox("wood", bp + Vector3(0, 0.45, 0), Vector3(1.8, 0.1, 0.5))
		_pbox("wood", bp + Vector3(0, 0.8, 0.25), Vector3(1.8, 0.5, 0.08), Basis.IDENTITY, false)
		_pbox("metal", bp + Vector3(-0.8, 0.22, 0), Vector3(0.08, 0.44, 0.4), Basis.IDENTITY, false)
		_pbox("metal", bp + Vector3(0.8, 0.22, 0), Vector3(0.08, 0.44, 0.4), Basis.IDENTITY, false)
	_sign_post(Vector3(-88.0, 0, 30.0), "sign_park", PI * 0.5)
	var toy_pos := Vector3(-55.0, 0.5, 38.6)
	_add_pickup({"pid": "toy", "kind": "toy", "item_id": "toy_car", "name": "i_toy", "desc": "i_toy_d", "flags": ["got_toy"], "glow": true}, toy_pos)
	GameState.markers["toy"] = toy_pos
	spots["toy"] = toy_pos
	# park trees
	var pine := _make_tree_mesh(false)
	var xf: Array = []
	for tp in [Vector3(-85, 0, 24), Vector3(-82, 0, 44), Vector3(-72, 0, 45), Vector3(-48, 0, 24), Vector3(-33, 0, 30), Vector3(-34, 0, 44), Vector3(-66, 0, 25), Vector3(-90, 0, 36)]:
		var sc := rng.randf_range(0.8, 1.2)
		xf.append(Transform3D(Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(sc, sc, sc)), tp))
		var cs := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = Vector3(0.6, 5.0, 0.6)
		cs.shape = sh
		cs.position = tp + Vector3(0, 2.5, 0)
		_pbody.add_child(cs)
	_spawn_multimesh(pine, xf, 130.0, true)


func _sign_post(pos: Vector3, key: String, yaw: float) -> void:
	_pbox("wood", pos + Vector3(0, 1.2, 0), Vector3(0.14, 2.4, 0.14))
	var holder := Node3D.new()
	add_child(holder)
	_sign(holder, key, pos + Vector3(0, 2.3, 0), yaw, 0.012, Color(0.95, 0.9, 0.75))


# ------------------------------------------------------------------ plaza
func _build_plaza() -> void:
	var c := Vector3(22.0, 0.0, -29.0)
	_rects.append(Rect2(Vector2(8.0, -38.0), Vector2(30.0, 18.0)))
	_pbox("concrete", c + Vector3(0, 0.05, 0), Vector3(22.0, 0.1, 14.0), Basis.IDENTITY, false)
	_pbox("concrete", c + Vector3(0, 0.3, 0), Vector3(5.0, 0.6, 5.0))
	_pbox("water", c + Vector3(0, 0.55, 0), Vector3(4.2, 0.1, 4.2), Basis.IDENTITY, false)
	_pbox("concrete", c + Vector3(0, 1.1, 0), Vector3(0.6, 1.0, 0.6))
	_pbox("concrete", c + Vector3(0, 1.75, 0), Vector3(1.6, 0.3, 1.6), Basis.IDENTITY, false)
	for bx in [-8.0, 8.0]:
		_pbox("wood", c + Vector3(bx, 0.45, 2.0), Vector3(0.5, 0.1, 2.0))
		_pbox("wood", c + Vector3(bx + (0.28 if bx < 0 else -0.28), 0.8, 2.0), Vector3(0.08, 0.5, 2.0), Basis.IDENTITY, false)
	spots["old"] = c + Vector3(-6.4, 0.0, 2.0)
	GameState.markers["old"] = spots["old"] + Vector3(0, 1.8, 0)
	_lamp(c.x - 10.0, c.z + 6.5, -1.0, true, false)
	_lamp(c.x + 10.0, c.z + 6.5, -1.0, true, false)


# ------------------------------------------------------- Willow Lane + shop
func _build_lane_and_shop() -> void:
	_rects.append(Rect2(Vector2(82.0, -40.0), Vector2(36.0, 38.0)))
	# warning sign in the middle of the lane
	for sx in [86.4, 89.6]:
		_pbox("wood", Vector3(sx, 1.2, -9.0), Vector3(0.15, 2.4, 0.15))
	_pbox("wood", Vector3(88.0, 1.9, -9.0), Vector3(3.6, 1.1, 0.12), Basis.IDENTITY, false)
	var holder := Node3D.new()
	add_child(holder)
	var lb := _sign(holder, "DO NOT APPROACH", Vector3(88.0, 1.9, -8.92), 0.0, 0.016, Color(0.9, 0.1, 0.08))
	lb.remove_from_group("loc_sign")     # always English
	spots["sign"] = Vector3(88.0, 1.6, -9.5)
	GameState.markers["sign"] = spots["sign"]
	_trigger("sign", Vector3(88.0, 2.0, -12.5), Vector3(7.0, 4.0, 6.0))
	_lamp(85.2, -17.0, 1.0, true, true)
	_lamp(90.8, -28.0, -1.0, true, true)
	# the small shop at the end of the lane (its front faces west)
	var shop := _make_building({
		"id": "curio", "x": 122.0, "z": -34.0, "rot": PI * 0.5, "w": 8.0, "d": 7.0, "h": 3.8,
		"wall": "siding_blue", "roof": "roof_dark", "type": "gable", "sign": "sign_shop", "bed": false,
	})
	var dw: Vector3 = shop.get_meta("door_world")
	GameState.markers["shop"] = dw
	spots["shop_door"] = dw
	spots["shopkeeper"] = shop.transform * Vector3(0.0, 0.0, 2.3)
	spots["shopkeeper_yaw"] = shop.rotation.y
	_omni(shop.transform * Vector3(0, 3.0, 0), Color(1.0, 0.82, 0.55), 1.6, 9.0, false)
	var cp := shop.transform * Vector3(0.0, 0.5, 1.3)
	_pbox("wood", cp, Vector3(3.0, 1.0, 0.8), Basis(Vector3.UP, shop.rotation.y))
	_trigger("shop_near", dw + Vector3(-3.0, 1.0, 0.0), Vector3(8.0, 3.0, 8.0))


# ------------------------------------------------------------------ hotel
func _build_hotel() -> void:
	var hx := 108.0
	var hz := 17.0
	var h := 4.2
	var wc := "plaster_c"
	var boxes: Array = []
	# interior walls (hotel-local coordinates)
	boxes.append([wc, Vector3(0, h * 0.5, -6.4), Vector3(0.2, h, 3.2)])
	boxes.append([wc, Vector3(0, h * 0.5, 2.4), Vector3(0.2, h, 11.2)])
	boxes.append([wc, Vector3(-8.8, h * 0.5, 2.0), Vector3(8.4, h, 0.2)])
	boxes.append([wc, Vector3(-1.7, h * 0.5, 2.0), Vector3(3.4, h, 0.2)])
	boxes.append([wc, Vector3(3.0, h * 0.5, -5.275), Vector3(0.2, h, 5.45)])
	boxes.append([wc, Vector3(3.0, h * 0.5, 3.275), Vector3(0.2, h, 9.45)])
	boxes.append([wc, Vector3(4.75, h * 0.5, 0.0), Vector3(3.5, h, 0.2)])
	boxes.append([wc, Vector3(10.45, h * 0.5, 0.0), Vector3(5.1, h, 0.2)])
	# cell walls (metal) in the generator room
	boxes.append(["metal", Vector3(-10.0, h * 0.5, 3.55), Vector3(0.12, h, 2.9)])
	boxes.append(["metal", Vector3(-10.0, h * 0.5, 7.0), Vector3(0.12, h, 1.8)])
	# furniture
	boxes.append(["wood", Vector3(-9.5, 0.55, -3.2), Vector3(3.6, 1.1, 0.9)])          # reception desk
	boxes.append(["wood", Vector3(-4.5, 0.3, -6.9), Vector3(2.6, 0.6, 0.9)])           # sofa
	boxes.append(["wood", Vector3(-11.5, 0.3, 0.0), Vector3(0.9, 0.6, 2.4)])           # sofa 2
	boxes.append(["floor", Vector3(11.5, 0.35, -5.6), Vector3(1.7, 0.7, 2.2)])         # room 7 bed
	boxes.append(["wood", Vector3(12.7, 0.3, -3.2), Vector3(0.5, 0.6, 0.5)])
	boxes.append(["wood", Vector3(6.8, 0.4, -7.4), Vector3(1.8, 0.8, 0.7)])
	for k in range(4):                                                                   # nursery beds
		boxes.append(["canvas", Vector3(4.0, 0.25, 1.5 + float(k) * 1.7), Vector3(0.9, 0.5, 1.4)])
	boxes.append(["wood", Vector3(12.2, 0.2, 7.2), Vector3(1.2, 0.4, 0.8)])
	boxes.append(["wood", Vector3(9.5, 0.3, 7.3), Vector3(0.6, 0.6, 0.6)])
	boxes.append(["metal", Vector3(-6.0, 0.7, 6.9), Vector3(3.0, 1.4, 1.2)])           # generator
	boxes.append(["rust", Vector3(-4.3, 1.25, 7.4), Vector3(0.3, 2.5, 0.3)])
	boxes.append(["wood", Vector3(-12.2, 0.2, 7.0), Vector3(1.0, 0.4, 2.0)])           # cell bed
	var hotel := _make_building({
		"id": "hotel", "x": hx, "z": hz, "rot": 0.0, "w": 26.0, "d": 16.0, "h": h,
		"wall": "plaster_a", "roof": "roof_dark", "type": "gable", "rise": 2.6, "furnish": false,
		"door_cx": -6.5, "sign": "sign_hotel",
		"front_windows": [[-10.5, 2.0, 0.9, 2.5], [-2.5, 1.6, 0.9, 2.5], [6.0, 2.0, 0.9, 2.5], [10.0, 2.0, 0.9, 2.5]],
		"back_windows": [[-8.0, 1.4, 1.0, 2.3], [-3.0, 1.4, 1.0, 2.3], [8.0, 1.4, 1.0, 2.3]],
		"left_windows": [[-3.0, 1.4, 1.0, 2.4], [4.0, 1.4, 1.0, 2.4]],
		"right_windows": [[-4.0, 1.4, 1.0, 2.3, "glass_clear"], [4.0, 1.2, 1.0, 2.2]],
		"boxes": boxes,
	})
	refs["hotel"] = hotel
	var T := hotel.transform
	# doors
	var d7 := Door.new()
	d7.door_id = "room7"
	hotel.add_child(d7)
	d7.position = Vector3(3.0, 0.0, -2.55)
	d7.rotation.y = -PI * 0.5
	var dg := Door.new()
	dg.door_id = "gen_room"
	dg.width = 1.2
	dg.required_item = "staff_key"
	dg.locked_hint = "m_gen_locked"
	dg.unlock_flag = "gen_room_open"
	hotel.add_child(dg)
	dg.position = Vector3(-4.6, 0.0, 2.0)
	var dc := Door.new()
	dc.door_id = "cell"
	dc.required_item = "cell_key"
	dc.locked_hint = "m_cell_locked"
	hotel.add_child(dc)
	dc.position = Vector3(-10.0, 0.0, 5.0)
	dc.rotation.y = -PI * 0.5
	dc.open_angle_deg = 100.0
	# lights (story-controlled lights use light_energy, never visibility)
	_omni(T * Vector3(-6.5, 3.6, -2.0), Color(1.0, 0.86, 0.62), 2.2, 14.0, false)
	_omni(T * Vector3(1.5, 3.6, -2.0), Color(1.0, 0.86, 0.62), 1.6, 9.0, true)
	refs["room_light"] = _omni(T * Vector3(8.0, 3.6, -4.0), Color(1.0, 0.88, 0.66), 2.2, 10.0, false)
	refs["gen_light"] = _omni(T * Vector3(-6.0, 3.6, 5.0), Color(1.0, 0.92, 0.75), 0.0, 12.0, false)
	_omni(T * Vector3(8.0, 3.2, 4.0), Color(0.6, 0.7, 1.0), 0.5, 8.0, true)
	refs["floods"] = [
		_omni(T * Vector3(-11.0, 4.0, -10.5), Color(1.0, 0.97, 0.85), 0.0, 20.0, false),
		_omni(T * Vector3(0.0, 4.0, -11.0), Color(1.0, 0.97, 0.85), 0.0, 20.0, false),
		_omni(T * Vector3(11.0, 4.0, -10.5), Color(1.0, 0.97, 0.85), 0.0, 20.0, false),
	]
	for fl in refs["floods"]:
		(fl as Light3D).remove_from_group("lod_light")
	for l in ["room_light", "gen_light"]:
		(refs[l] as Light3D).remove_from_group("lod_light")
	# room 7: light switch, secret wardrobe, window monster
	var sw := StoryProp.new()
	sw.setup({"prompt": "p_light", "event": "light", "range": 2.4})
	hotel.add_child(sw)
	sw.position = Vector3(3.3, 1.35, -3.6)
	refs["switch"] = sw
	var wd := Node3D.new()
	hotel.add_child(wd)
	wd.position = Vector3(7.2, 0.0, -0.45)
	var wbody := StaticBody3D.new()
	var wcs := CollisionShape3D.new()
	var wsh := BoxShape3D.new()
	wsh.size = Vector3(1.6, 2.1, 0.6)
	wcs.shape = wsh
	wcs.position = Vector3(0, 1.05, 0)
	wbody.add_child(wcs)
	wd.add_child(wbody)
	var wmb := MeshBuilder.new()
	wmb.add_box("wood", Vector3(0, 1.05, 0), Vector3(1.6, 2.1, 0.6))
	wmb.add_box("brass", Vector3(-0.2, 1.0, -0.31), Vector3(0.06, 0.2, 0.03))
	wmb.add_box("brass", Vector3(0.2, 1.0, -0.31), Vector3(0.06, 0.2, 0.03))
	var wmi := MeshInstance3D.new()
	wmi.mesh = wmb.build()
	wd.add_child(wmi)
	refs["wardrobe"] = wd
	var wp := StoryProp.new()
	wp.setup({"prompt": "p_wardrobe", "event": "wardrobe", "point": Vector3(0, 1.0, -0.9), "range": 2.6})
	wp.enabled = false
	wd.add_child(wp)
	refs["wardrobe_prop"] = wp
	var mon := Npc.new()
	mon.setup({"id": "monster", "traits": ["zombie"], "solid": false, "look": false})
	hotel.add_child(mon)
	mon.position = Vector3(14.3, 0.0, -4.0)
	mon.rotation.y = PI * 0.5
	mon.visible = false
	refs["monster"] = mon
	var ml := OmniLight3D.new()
	ml.light_color = Color(0.5, 0.65, 1.0)
	ml.light_energy = 0.0
	ml.omni_range = 4.5
	hotel.add_child(ml)
	ml.position = Vector3(15.6, 1.8, -4.0)
	refs["monster_light"] = ml
	# nursery names + music box + lullaby; generator
	var names: Array = ["LEO", "SARA", "OMAR", "ADAM"]
	for k in range(4):
		var nl := Label3D.new()
		nl.text = names[k]
		nl.font_size = 64
		nl.pixel_size = 0.006
		nl.modulate = Color(0.9, 0.8, 0.6)
		nl.shaded = false
		nl.rotation.y = PI * 0.5
		nl.position = Vector3(3.2, 1.5, 1.5 + float(k) * 1.7)
		hotel.add_child(nl)
	var gp := StoryProp.new()
	gp.setup({"prompt": "p_gen", "event": "generator", "range": 3.0})
	gp.enabled = false
	hotel.add_child(gp)
	gp.position = Vector3(-6.0, 1.2, 6.0)
	refs["gen_prop"] = gp
	var lull := AudioStreamPlayer3D.new()
	lull.stream = AudioBank.get_stream("lullaby", true)
	lull.volume_db = -4.0
	lull.unit_size = 4.0
	lull.max_distance = 30.0
	hotel.add_child(lull)
	lull.position = Vector3(9.5, 1.0, 6.0)
	refs["lullaby"] = lull
	# pickups
	var key_pos: Vector3 = T * Vector3(-9.5, 1.2, -3.2)
	_add_pickup({"pid": "staff_key", "kind": "key", "item_id": "staff_key", "name": "i_staff", "desc": "i_staff_d", "flags": ["got_staff_key"], "glow": true}, key_pos)
	_add_pickup({"pid": "cell_key", "kind": "key", "item_id": "cell_key", "name": "i_cell", "desc": "i_cell_d", "flags": ["got_cell_key"], "glow": true}, T * Vector3(-2.0, 1.5, 7.6))
	_add_pickup({"pid": "music", "kind": "note", "item_id": "clue_music", "is_clue": true, "title": "c_music", "text": "c_music_t", "glow": true}, T * Vector3(9.5, 0.75, 7.3))
	_add_pickup({"pid": "ledger", "kind": "note", "item_id": "clue_ledger", "is_clue": true, "title": "c_ledger", "text": "c_ledger_t"}, T * Vector3(-6.0, 1.5, 6.2))
	# spots and markers
	spots["hotel_front"] = T * Vector3(-6.5, 0.0, -10.5)
	spots["hotel_park"] = Vector3(100.0, 0.9, 6.5)
	spots["lobby_player"] = T * Vector3(-6.5, 0.2, -5.5)
	spots["lobby_yaw"] = 0.0
	spots["shopkeeper_hotel"] = T * Vector3(-8.0, 0.0, -5.0)
	spots["room7"] = T * Vector3(8.0, 0.2, -4.0)
	spots["adam_cell"] = T * Vector3(-12.0, 0.0, 5.5)
	spots["nursery"] = T * Vector3(8.0, 0.2, 4.0)
	spots["guests"] = [T * Vector3(-9.5, 0.0, -4.4), T * Vector3(-12.0, 0.0, -6.5), T * Vector3(-3.0, 0.0, -0.6), T * Vector3(-7.5, 0.0, 0.8)]
	spots["hunters"] = [Vector3(104.0, 0.0, 3.0), Vector3(114.0, 0.0, -2.0), Vector3(128.0, 0.0, 4.0), Vector3(142.0, 0.0, -3.0), Vector3(96.0, 0.0, 12.0)]
	GameState.markers["room7"] = spots["room7"] + Vector3(0, 1.0, 0)
	GameState.markers["switch"] = T * Vector3(3.3, 1.35, -3.6)
	GameState.markers["wardrobe"] = T * Vector3(7.2, 1.2, -1.0)
	GameState.markers["desk"] = key_pos
	GameState.markers["gen_door"] = T * Vector3(-4.0, 1.2, 2.0)
	GameState.markers["cell_key"] = T * Vector3(-2.0, 1.5, 7.6)
	GameState.markers["cell"] = T * Vector3(-11.0, 1.2, 5.5)
	GameState.markers["generator"] = T * Vector3(-6.0, 1.4, 6.0)
	GameState.markers["hotel_door"] = spots["hotel_front"] + Vector3(0, 1.2, 0)
	# triggers
	_trigger("hotel_zone", T * Vector3(0, 2.1, 0), Vector3(27.0, 5.0, 17.0))
	_trigger("room7", T * Vector3(8.0, 1.5, -4.0), Vector3(8.0, 3.0, 6.5))
	_trigger("exit", Vector3(163.0, 2.0, 0.0), Vector3(6.0, 4.0, 14.0))
	_lamp(96.0, 7.0, -1.0, true, false)
	_lamp(120.0, 7.0, -1.0, true, false)


# ================================================================== props
func _prop_mb(center: Vector3) -> MeshBuilder:
	var k := Vector2i(int(floor(center.x / 90.0)), int(floor(center.z / 90.0)))
	if not _prop_mbs.has(k):
		_prop_mbs[k] = MeshBuilder.new()
	return _prop_mbs[k]


func _pbox(key: String, center: Vector3, size: Vector3, bs: Basis = Basis.IDENTITY, collide: bool = true) -> void:
	_solid(_prop_mb(center), _pbody, key, center, size, bs, collide)


func _barrier(pos: Vector3, yaw: float, length: float, text: String) -> void:
	var bs := Basis(Vector3.UP, yaw)
	var half := length * 0.5
	for sx in [-half, half]:
		_pbox("metal", pos + bs * Vector3(sx, 0.6, 0), Vector3(0.18, 1.2, 0.18), bs)
	_pbox("barrier", pos + bs * Vector3(0, 1.0, 0), Vector3(length, 0.28, 0.08), bs, false)
	_pbox("barrier", pos + bs * Vector3(0, 0.55, 0), Vector3(length, 0.28, 0.08), bs, false)
	# invisible-ish solid block so nothing drives through
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(length, 1.4, 0.4)
	cs.shape = sh
	cs.transform = Transform3D(bs, pos + Vector3(0, 0.7, 0))
	_pbody.add_child(cs)
	var holder := Node3D.new()
	add_child(holder)
	_sign(holder, text, pos + bs * Vector3(0, 1.9, 0), yaw + PI, 0.012, Color(1.0, 0.5, 0.15))


func _wreck(x: float, z: float, yaw: float, key: String) -> void:
	var bs := Basis(Vector3.UP, yaw)
	var c := Vector3(x, 0.0, z)
	_pbox(key, c + bs * Vector3(0, 0.65, 0), Vector3(1.8, 0.7, 4.2), bs)
	_pbox(key, c + bs * Vector3(0, 1.25, 0.3), Vector3(1.6, 0.6, 2.1), bs)
	_pbox("car_glass", c + bs * Vector3(0, 1.3, 0.3), Vector3(1.64, 0.35, 1.9), bs, false)
	for wx in [-0.9, 0.9]:
		for wz in [-1.3, 1.3]:
			_pbox("rubber", c + bs * Vector3(wx, 0.35, wz), Vector3(0.25, 0.7, 0.7), bs, false)


func _lamp(x: float, z: float, side: float, with_light: bool, flicker: bool) -> void:
	_pbox("metal", Vector3(x, 2.75, z), Vector3(0.16, 5.5, 0.16))
	_pbox("metal", Vector3(x, 5.45, z + side * 0.6), Vector3(0.1, 0.1, 1.2), Basis.IDENTITY, false)
	_pbox("lamp", Vector3(x, 5.35, z + side * 1.1), Vector3(0.5, 0.12, 0.3), Basis.IDENTITY, false)
	if with_light:
		_omni(Vector3(x, 5.0, z + side * 1.1), Color(1.0, 0.76, 0.45), 1.8, 15.0, flicker)


func _build_props() -> void:
	# street lamps along the main street (the town is alive: they are all lit)
	for x in [-105.0, -75.0, -45.0, -15.0, 15.0, 45.0, 75.0, 105.0]:
		_lamp(x, -6.3, 1.0, true, false)
	for x in [-90.0, -60.0, -30.0, 30.0, 60.0, 90.0]:
		_lamp(x, 6.3, -1.0, true, false)
	# parked cars
	_wreck(-30.0, -2.7, PI * 0.5, "wreck_a")
	_wreck(14.0, 2.8, -PI * 0.5, "wreck_b")
	_wreck(50.0, -2.7, PI * 0.5, "wreck_c")
	_wreck(-62.0, 2.8, -PI * 0.5, "wreck_b")
	_wreck(2.0, -30.0, 0.0, "wreck_a")
	_wreck(-55.0, -45.0, PI * 0.5, "wreck_c")
	# hedges and bushes around the town
	var bush_mesh := SphereMesh.new()
	bush_mesh.radius = 0.7
	bush_mesh.height = 1.0
	bush_mesh.radial_segments = 6
	bush_mesh.rings = 3
	bush_mesh.material = Mats.get_mat("bush")
	var xs: Array = []
	var tries := 0
	while xs.size() < 200 and tries < 2000:
		tries += 1
		var bx := rng.randf_range(-115.0, 135.0)
		var bz := rng.randf_range(-78.0, 78.0)
		if _blocked(bx, bz, 1.5):
			continue
		var sc := rng.randf_range(0.7, 1.6)
		xs.append(Transform3D(Basis.from_scale(Vector3(sc, sc * rng.randf_range(0.7, 1.1), sc)), Vector3(bx, 0.3 * sc, bz)))
	_spawn_multimesh(bush_mesh, xs, 90.0)


func _finish_props() -> void:
	# one mesh per 90 m chunk, so chunks outside the camera view are culled
	for k in _prop_mbs.keys():
		var mb: MeshBuilder = _prop_mbs[k]
		var mi := MeshInstance3D.new()
		mi.name = "Props_%d_%d" % [k.x, k.y]
		mi.mesh = mb.build()
		mi.visibility_range_end = 150.0
		add_child(mi)


# ================================================================== forest
func _make_tree_mesh(dead: bool) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var trunk := SurfaceTool.new()
	trunk.begin(Mesh.PRIMITIVE_TRIANGLES)
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.12
	cyl.bottom_radius = 0.26
	cyl.height = 4.2 if dead else 3.4
	cyl.radial_segments = 5
	cyl.rings = 1
	trunk.append_from(cyl, 0, Transform3D(Basis.IDENTITY, Vector3(0, cyl.height * 0.5, 0)))
	if dead:
		var br := CylinderMesh.new()
		br.top_radius = 0.03
		br.bottom_radius = 0.09
		br.height = 1.8
		br.radial_segments = 4
		br.rings = 1
		trunk.append_from(br, 0, Transform3D(Basis(Vector3(0, 0, 1), 0.9), Vector3(0.6, 3.2, 0)))
		trunk.append_from(br, 0, Transform3D(Basis(Vector3(0, 0, 1), -0.8), Vector3(-0.55, 2.6, 0)))
	trunk.set_material(Mats.get_tree_mat("bark"))
	trunk.commit(mesh)
	if not dead:
		var leaf := SurfaceTool.new()
		leaf.begin(Mesh.PRIMITIVE_TRIANGLES)
		var layers: Array = [[1.9, 3.0, 3.2], [1.5, 2.6, 4.8], [1.0, 2.2, 6.3]]
		for ly in layers:
			var cone := CylinderMesh.new()
			cone.top_radius = 0.0
			cone.bottom_radius = ly[0]
			cone.height = ly[1]
			cone.radial_segments = 6
			cone.rings = 1
			leaf.append_from(cone, 0, Transform3D(Basis.IDENTITY, Vector3(0, ly[2], 0)))
		leaf.set_material(Mats.get_tree_mat("leaves"))
		leaf.commit(mesh)
	return mesh


func _spawn_multimesh(mesh: Mesh, xforms: Array, vis_end: float, is_tree: bool = false) -> void:
	if xforms.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in range(xforms.size()):
		mm.set_instance_transform(i, xforms[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.visibility_range_end = vis_end
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if is_tree:
		mmi.add_to_group("tree_mmi")
	add_child(mmi)


func _build_forest() -> void:
	var pine_mesh := _make_tree_mesh(false)
	var dead_mesh := _make_tree_mesh(true)
	var pine_chunks: Dictionary = {}
	var dead_chunks: Dictionary = {}
	var tbody := StaticBody3D.new()
	tbody.name = "TreeBody"
	add_child(tbody)
	var placed := 0
	var tries := 0
	while placed < 520 and tries < 4000:
		tries += 1
		var x := rng.randf_range(-320.0, 320.0)
		var z := rng.randf_range(-320.0, 320.0)
		var r := sqrt(x * x + z * z)
		if r > 330.0:
			continue
		if absf(x) < 125.0 and absf(z) < 82.0:
			continue
		if _blocked(x, z, 4.0):
			continue
		var y := terrain_height(x, z)
		if y > 55.0:
			continue
		if absf(terrain_height(x + 3.0, z) - y) / 3.0 > 0.75 or absf(terrain_height(x, z + 3.0) - y) / 3.0 > 0.75:
			continue
		var sc := rng.randf_range(0.8, 1.5)
		var xf := Transform3D(Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(sc, sc, sc)), Vector3(x, y - 0.1, z))
		var ck := Vector2i(int(floor(x / 100.0)), int(floor(z / 100.0)))
		var is_dead := rng.randf() < 0.12
		var target: Dictionary = dead_chunks if is_dead else pine_chunks
		if not target.has(ck):
			target[ck] = []
		target[ck].append(xf)
		placed += 1
		if r < 200.0:
			var cs := CollisionShape3D.new()
			var sh := BoxShape3D.new()
			sh.size = Vector3(0.55 * sc, 5.0, 0.55 * sc)
			cs.shape = sh
			cs.position = Vector3(x, y + 2.5, z)
			tbody.add_child(cs)
	for k in pine_chunks.keys():
		_spawn_multimesh(pine_mesh, pine_chunks[k], 130.0, true)
	for k in dead_chunks.keys():
		_spawn_multimesh(dead_mesh, dead_chunks[k], 130.0, true)


func _build_boundary() -> void:
	var body := StaticBody3D.new()
	body.name = "Boundary"
	var n := 28
	for i in range(n):
		var th := TAU * float(i) / float(n)
		var cs := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = Vector3(TAU * BOUNDARY_RADIUS / float(n) + 4.0, 200.0, 2.0)
		cs.shape = sh
		cs.transform = Transform3D(Basis(Vector3.UP, -(th + PI * 0.5)), Vector3(cos(th) * BOUNDARY_RADIUS, 60.0, sin(th) * BOUNDARY_RADIUS))
		body.add_child(cs)
	add_child(body)
