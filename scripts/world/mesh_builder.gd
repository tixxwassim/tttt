class_name MeshBuilder
extends RefCounted
## Accumulates boxes/triangles into ONE ArrayMesh (one surface per material key).
## Merging geometry keeps draw calls low on mobile.

var tile: float = 2.0   # metres per texture tile
var _st: Dictionary = {}


func _surface(key: String) -> SurfaceTool:
	if not _st.has(key):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_st[key] = st
	return _st[key]


## Quad given clockwise (seen from the front): top-left, top-right, bottom-right, bottom-left.
func add_quad(key: String, tl: Vector3, tr: Vector3, br: Vector3, bl: Vector3, n: Vector3, uw: float, vh: float) -> void:
	var st := _surface(key)
	var pts: Array = [tl, tr, br, tl, br, bl]
	var uvs: Array = [Vector2(0, 0), Vector2(uw, 0), Vector2(uw, vh), Vector2(0, 0), Vector2(uw, vh), Vector2(0, vh)]
	for i in range(6):
		st.set_normal(n)
		st.set_uv(uvs[i])
		st.add_vertex(pts[i])


func add_box(key: String, c: Vector3, size: Vector3, b: Basis = Basis.IDENTITY) -> void:
	var hx := size.x * 0.5
	var hy := size.y * 0.5
	var hz := size.z * 0.5
	var t := 1.0 / tile
	# +Z
	add_quad(key, c + b * Vector3(-hx, hy, hz), c + b * Vector3(hx, hy, hz), c + b * Vector3(hx, -hy, hz), c + b * Vector3(-hx, -hy, hz), b * Vector3(0, 0, 1), size.x * t, size.y * t)
	# -Z
	add_quad(key, c + b * Vector3(hx, hy, -hz), c + b * Vector3(-hx, hy, -hz), c + b * Vector3(-hx, -hy, -hz), c + b * Vector3(hx, -hy, -hz), b * Vector3(0, 0, -1), size.x * t, size.y * t)
	# +X
	add_quad(key, c + b * Vector3(hx, hy, hz), c + b * Vector3(hx, hy, -hz), c + b * Vector3(hx, -hy, -hz), c + b * Vector3(hx, -hy, hz), b * Vector3(1, 0, 0), size.z * t, size.y * t)
	# -X
	add_quad(key, c + b * Vector3(-hx, hy, -hz), c + b * Vector3(-hx, hy, hz), c + b * Vector3(-hx, -hy, hz), c + b * Vector3(-hx, -hy, -hz), b * Vector3(-1, 0, 0), size.z * t, size.y * t)
	# +Y
	add_quad(key, c + b * Vector3(-hx, hy, -hz), c + b * Vector3(hx, hy, -hz), c + b * Vector3(hx, hy, hz), c + b * Vector3(-hx, hy, hz), b * Vector3(0, 1, 0), size.x * t, size.z * t)
	# -Y
	add_quad(key, c + b * Vector3(-hx, -hy, hz), c + b * Vector3(hx, -hy, hz), c + b * Vector3(hx, -hy, -hz), c + b * Vector3(-hx, -hy, -hz), b * Vector3(0, -1, 0), size.x * t, size.z * t)


## Triangular gable fill on an end wall at x = x_pos. side = +1 (east end) or -1 (west end).
func add_gable_x(key: String, x_pos: float, y0: float, rise: float, depth: float, side: float) -> void:
	var st := _surface(key)
	var apex := Vector3(x_pos, y0 + rise, 0.0)
	var zn := Vector3(x_pos, y0, -depth * 0.5)
	var zp := Vector3(x_pos, y0, depth * 0.5)
	var pts: Array
	if side > 0.0:
		pts = [apex, zn, zp]
	else:
		pts = [apex, zp, zn]
	var t := 1.0 / tile
	for p in pts:
		var v: Vector3 = p
		st.set_normal(Vector3(side, 0, 0))
		st.set_uv(Vector2(v.z * t, -v.y * t))
		st.add_vertex(v)


func build() -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for key in _st.keys():
		var st: SurfaceTool = _st[key]
		var mat := Mats.get_mat(key)
		if mat.normal_enabled:
			st.generate_tangents()
		st.set_material(mat)
		st.commit(mesh)
	return mesh
