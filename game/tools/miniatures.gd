extends SceneTree
## Builds the miniatures of the armies from simple shapes and renders each to out/miniatures/, all of them our own
## models (ADR-053). tools/build_unit_art.py paints them and packs them into the game's atlas. Part of `make art`.
## A model faces +x and stands on y = 0; one unit is a little over half a man's height.

const OUT := "res://../out/miniatures"
const SIZE := Vector2i(1024, 896)
const STEEL := Color(0.17, 0.18, 0.17)
const RUBBER := Color(0.09, 0.09, 0.09)
const TRACK := Color(0.1, 0.1, 0.095)
const SKIN := Color(0.62, 0.47, 0.36)
const TANK_CREW_BLACK := Color(0.09, 0.09, 0.09)
## Per army the colours of its vehicles, uniforms and helmets.
const NATIONS: Dictionary[String, Array] = {
	"DEU": [Color(0.205, 0.22, 0.23), Color(0.265, 0.30, 0.25), Color(0.19, 0.215, 0.20)],
	"POL": [Color(0.27, 0.265, 0.18), Color(0.275, 0.295, 0.185), Color(0.20, 0.215, 0.14)],
	"FRA": [Color(0.225, 0.255, 0.195), Color(0.385, 0.32, 0.225), Color(0.235, 0.25, 0.25)],
	"GBR": [Color(0.265, 0.24, 0.165), Color(0.30, 0.245, 0.17), Color(0.225, 0.22, 0.155)],
}

## The army being built.
var nation: String = "DEU"
var hull: Color
var cloth: Color
var node: Node3D
## Where the shot leaves the gun of the model built last.
var muzzle: Vector3


func mat(c: Color, metal: float = 0.15, rough: float = 0.75) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.metallic = metal
	m.roughness = rough
	return m


func put(mesh: Mesh, at: Vector3, c: Color, rot: Vector3 = Vector3.ZERO, metal: float = 0.15) -> MeshInstance3D:
	var i := MeshInstance3D.new()
	i.mesh = mesh
	i.material_override = mat(c, metal)
	i.position = at
	i.rotation_degrees = rot
	node.add_child(i)
	return i


func box(size: Vector3, at: Vector3, c: Color, rot: Vector3 = Vector3.ZERO) -> void:
	var b := BoxMesh.new()
	b.size = size
	put(b, at, c, rot)


func cyl(r1: float, r2: float, h: float, at: Vector3, c: Color, rot: Vector3 = Vector3.ZERO, seg: int = 20) -> void:
	var b := CylinderMesh.new()
	b.top_radius = r2
	b.bottom_radius = r1
	b.height = h
	b.radial_segments = seg
	put(b, at, c, rot)


func ball(r: float, at: Vector3, c: Color, squash: float = 1.0) -> void:
	var b := SphereMesh.new()
	b.radius = r
	b.height = r * 2.0
	put(b, at, c).scale.y = squash


func rod(a: Vector3, b: Vector3, r1: float, r2: float, c: Color) -> void:
	var m := CylinderMesh.new()
	m.bottom_radius = r1
	m.top_radius = r2
	m.height = a.distance_to(b)
	m.radial_segments = 14
	var i := put(m, (a + b) / 2.0, c)
	i.quaternion = Quaternion(Vector3.UP, (b - a).normalized())


## A wedge plate: the side outline in x/y, pulled out over z.


func prism(outline: PackedVector2Array, depth: float, z: float, c: Color, taper: float = 1.0) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	var top: float = -INF
	var low: float = INF
	for p: Vector2 in outline:
		top = maxf(top, p.y)
		low = minf(low, p.y)
	var v := func(p: Vector2, s: float) -> Vector3: return Vector3(p.x, p.y, z + s * depth / 2.0 * lerpf(1.0, taper, (p.y - low) / (top - low)))
	var n: int = outline.size()
	for i: int in n:
		var a: Vector2 = outline[i]
		var b: Vector2 = outline[(i + 1) % n]
		for q: Vector3 in [v.call(a, -1.0), v.call(b, -1.0), v.call(b, 1.0), v.call(a, -1.0), v.call(b, 1.0), v.call(a, 1.0)]:
			st.add_vertex(q)
	var idx: PackedInt32Array = Geometry2D.triangulate_polygon(outline)
	for t: int in range(0, idx.size(), 3):
		for s: float in [-1.0, 1.0]:
			for k: int in 3:
				st.add_vertex(v.call(outline[idx[t + k]], s))
	st.generate_normals()
	var i := put(st.commit(), Vector3.ZERO, c)
	(i.material_override as StandardMaterial3D).cull_mode = BaseMaterial3D.CULL_DISABLED


func wheel(at: Vector3, r: float, w: float, rubber: bool = true) -> void:
	cyl(r, r, w, at, RUBBER if rubber else hull.darkened(0.3), Vector3(90, 0, 0), 26)
	cyl(r * 0.62, r * 0.55, w + 0.06, at, hull.darkened(0.12), Vector3(90, 0, 0), 22)
	cyl(r * 0.2, r * 0.2, w + 0.14, at, STEEL, Vector3(90, 0, 0), 12)


## The German Panzer IV: six wheels, skirtless, with a short gun.


func tank_deu() -> void:
	muzzle = Vector3(3.4, 1.975, 0)
	for z: float in [-1.15, 1.15]:
		prism(PackedVector2Array([Vector2(-2.75, 0.75), Vector2(-2.35, 0.08), Vector2(2.2, 0.08), Vector2(2.75, 0.72), Vector2(2.55, 1.02), Vector2(-2.5, 1.02)]), 0.46, z, TRACK)
		for i: int in 27:
			box(Vector3(0.07, 0.06, 0.5), Vector3(-2.3 + i * 0.172, 0.07, z), STEEL.lightened(0.1))
		for i: int in 6:
			wheel(Vector3(-1.85 + i * 0.73, 0.4, z + 0.1 * signf(z)), 0.33, 0.42)
		for i: int in 3:
			wheel(Vector3(-1.3 + i * 1.3, 0.9, z + 0.08 * signf(z)), 0.12, 0.4)
		wheel(Vector3(2.38, 0.68, z + 0.08 * signf(z)), 0.33, 0.42, false)
		wheel(Vector3(-2.4, 0.68, z + 0.08 * signf(z)), 0.31, 0.42, false)
		box(Vector3(5.3, 0.05, 0.62), Vector3(0, 1.1, z), hull.darkened(0.1))
	prism(PackedVector2Array([Vector2(-2.6, 0.5), Vector2(2.2, 0.4), Vector2(2.65, 0.85), Vector2(1.6, 1.2), Vector2(-2.7, 1.2)]), 1.85, 0, hull.darkened(0.08))
	prism(PackedVector2Array([Vector2(-2.55, 1.12), Vector2(1.45, 1.12), Vector2(1.3, 1.62), Vector2(-1.35, 1.62), Vector2(-2.5, 1.42)]), 2.1, 0, hull)
	box(Vector3(0.05, 0.12, 0.5), Vector3(1.4, 1.42, 0.5), Color(0.04, 0.04, 0.04))
	ball(0.13, Vector3(1.42, 1.35, -0.5), STEEL)
	prism(PackedVector2Array([Vector2(-1.15, 1.62), Vector2(0.95, 1.62), Vector2(0.72, 2.2), Vector2(-0.9, 2.2)]), 1.7, 0, hull.lightened(0.04), 0.74)
	box(Vector3(0.62, 0.42, 1.25), Vector3(-1.2, 1.9, 0), hull.darkened(0.06))
	cyl(0.36, 0.33, 0.3, Vector3(-0.45, 2.33, 0), hull, Vector3.ZERO, 18)
	cyl(0.27, 0.27, 0.04, Vector3(-0.45, 2.5, 0), hull.darkened(0.25))
	box(Vector3(0.22, 0.42, 0.72), Vector3(0.93, 1.92, 0), hull.darkened(0.1))
	rod(Vector3(0.95, 1.93, 0), Vector3(1.7, 1.94, 0), 0.12, 0.1, hull.darkened(0.15))
	rod(Vector3(1.7, 1.94, 0), Vector3(3.25, 1.97, 0), 0.07, 0.06, STEEL)
	rod(Vector3(3.15, 1.97, 0), Vector3(3.4, 1.975, 0), 0.1, 0.1, STEEL)
	box(Vector3(0.9, 0.22, 0.3), Vector3(-1.9, 1.24, 1.15), Color(0.27, 0.22, 0.15))
	box(Vector3(1.4, 0.08, 0.1), Vector3(0.6, 1.2, 1.32), Color(0.25, 0.2, 0.13))
	rod(Vector3(-1.4, 1.6, -0.9), Vector3(-1.7, 3.3, -0.9), 0.02, 0.012, STEEL)
	for i: int in 5:
		box(Vector3(0.12, 0.05, 0.36), Vector3(2.05 + i * 0.1, 1.09 - i * 0.045, 0), Color(0.12, 0.12, 0.115))
	cyl(0.13, 0.13, 1.3, Vector3(-2.75, 1.05, 0), Color(0.22, 0.14, 0.1), Vector3(90, 0, 0))
	box(Vector3(0.34, 0.03, 0.46), Vector3(0.05, 2.2, 0.0), hull.darkened(0.2))
	for x: float in [-1.9, -1.4]:
		box(Vector3(0.36, 0.03, 0.8), Vector3(x, 1.53, 0), hull.darkened(0.25), Vector3(0, 0, 9))
	commander(Vector3(-0.45, 1.5, 0))


## Head and shoulders of the commander in his hatch; the Germans wore black.


func commander(at: Vector3) -> void:
	var crew: Color = TANK_CREW_BLACK if nation == "DEU" else cloth
	rod(at + Vector3(0, 0.75, 0), at + Vector3(0, 1.28, 0), 0.27, 0.2, crew)
	rod(at + Vector3(0.02, 1.2, -0.17), at + Vector3(0.02, 1.2, 0.17), 0.12, 0.12, crew)
	rod(at + Vector3(0, 1.15, 0.26), at + Vector3(0.3, 0.95, 0.2), 0.09, 0.07, crew)
	ball(0.13, at + Vector3(0.02, 1.45, 0), SKIN, 1.15)
	ball(0.16, at + Vector3(-0.02, 1.53, 0), Color(0.07, 0.07, 0.07) if nation == "DEU" else Color(0.25, 0.17, 0.1), 0.6)


func tracks(z: float, half: float, high: float, width: float) -> void:
	prism(PackedVector2Array([Vector2(-half, high * 0.68), Vector2(-half * 0.84, 0.06), Vector2(half * 0.78, 0.06), Vector2(half, high * 0.68), Vector2(half * 0.94, high), Vector2(-half * 0.92, high)]), width, z, TRACK)
	for i: int in roundi(half * 9.4):
		box(Vector3(0.07, 0.06, width + 0.04), Vector3(-half * 0.82 + i * 0.172, 0.05, z), STEEL.lightened(0.1))


## The Polish 7TP: high and short, with small wheels in pairs.


func tank_pol() -> void:
	muzzle = Vector3(2.35, 2.2, 0)
	for z: float in [-1.0, 1.0]:
		var o: float = z + 0.08 * signf(z)
		tracks(z, 2.3, 1.0, 0.36)
		for i: int in 8:
			wheel(Vector3(-1.62 + i * 0.43 + (0.09 if i > 3 else 0.0), 0.26, o), 0.19, 0.36)
		for x: float in [-0.98, 0.78]:
			box(Vector3(1.35, 0.1, 0.1), Vector3(x, 0.52, o + 0.16 * signf(z)), hull.darkened(0.2))
			box(Vector3(0.16, 0.36, 0.1), Vector3(x, 0.66, o + 0.16 * signf(z)), hull.darkened(0.2))
		for i: int in 4:
			wheel(Vector3(-1.3 + i * 0.85, 0.93, o), 0.1, 0.36)
		wheel(Vector3(1.95, 0.66, o), 0.3, 0.38, false)
		wheel(Vector3(-1.95, 0.66, o), 0.28, 0.38, false)
		box(Vector3(4.4, 0.05, 0.5), Vector3(0, 1.07, z), hull.darkened(0.1))
	prism(PackedVector2Array([Vector2(-2.1, 0.5), Vector2(1.8, 0.45), Vector2(2.2, 0.85), Vector2(1.2, 1.2), Vector2(-2.2, 1.2)]), 1.65, 0, hull.darkened(0.06))
	prism(PackedVector2Array([Vector2(-2.15, 1.1), Vector2(1.1, 1.1), Vector2(0.95, 1.85), Vector2(-0.95, 1.85), Vector2(-1.2, 1.55), Vector2(-2.15, 1.5)]), 1.75, 0, hull)
	prism(PackedVector2Array([Vector2(-0.95, 1.85), Vector2(0.75, 1.85), Vector2(0.6, 2.45), Vector2(-0.8, 2.45)]), 1.45, 0, hull.lightened(0.04), 0.82)
	box(Vector3(0.6, 0.4, 0.95), Vector3(-1.0, 2.15, 0), hull.darkened(0.06))
	cyl(0.1, 0.1, 0.24, Vector3(0.2, 2.56, 0.35), hull.darkened(0.15))
	box(Vector3(0.16, 0.36, 0.6), Vector3(0.75, 2.15, 0), hull.darkened(0.15))
	rod(Vector3(0.8, 2.16, 0), Vector3(2.35, 2.2, 0), 0.06, 0.045, STEEL)
	rod(Vector3(0.8, 2.05, 0.22), Vector3(1.4, 2.07, 0.22), 0.04, 0.03, STEEL)
	rod(Vector3(-2.0, 1.25, 0.86), Vector3(-0.9, 1.3, 0.9), 0.1, 0.1, Color(0.22, 0.14, 0.1))
	commander(Vector3(-0.35, 1.7, -0.1))


## The French SOMUA S35: a rounded cast hull over covered tracks, and a small round turret.


func tank_fra() -> void:
	muzzle = Vector3(2.15, 2.06, 0.05)
	for z: float in [-0.95, 0.95]:
		var o: float = z + 0.08 * signf(z)
		tracks(z, 2.6, 1.02, 0.4)
		for i: int in 8:
			wheel(Vector3(-1.75 + i * 0.5, 0.26, o), 0.19, 0.4)
		wheel(Vector3(2.2, 0.66, o), 0.3, 0.42, false)
		wheel(Vector3(-2.2, 0.66, o), 0.32, 0.42, false)
		prism(PackedVector2Array([Vector2(-1.95, 0.36), Vector2(1.75, 0.36), Vector2(2.0, 0.9), Vector2(-2.0, 0.9)]), 0.08, o + 0.24 * signf(z), hull.darkened(0.05))
		for i: int in 4:
			box(Vector3(0.05, 0.5, 0.04), Vector3(-1.4 + i * 0.95, 0.63, o + 0.29 * signf(z)), hull.darkened(0.25))
	prism(PackedVector2Array([Vector2(-2.5, 0.8), Vector2(-2.3, 0.5), Vector2(2.0, 0.5), Vector2(2.5, 0.8), Vector2(2.45, 1.05), Vector2(2.1, 1.25), Vector2(1.2, 1.4), Vector2(0.8, 1.72), Vector2(-0.8, 1.72), Vector2(-2.3, 1.4)]), 2.1, 0, hull, 0.72)
	cyl(0.78, 0.72, 0.2, Vector3(0.05, 1.8, 0), hull)
	ball(0.76, Vector3(0.05, 1.98, 0), hull.lightened(0.04), 0.72)
	ball(0.3, Vector3(-0.1, 2.5, 0), hull.lightened(0.02), 0.85)
	box(Vector3(0.4, 0.34, 0.5), Vector3(0.68, 2.0, 0), hull.darkened(0.12))
	rod(Vector3(0.8, 2.02, 0.05), Vector3(2.15, 2.06, 0.05), 0.075, 0.055, STEEL)
	rod(Vector3(0.75, 2.0, -0.24), Vector3(1.4, 2.02, -0.24), 0.04, 0.03, STEEL)
	for i: int in 5:
		box(Vector3(0.1, 0.03, 1.1), Vector3(-1.95 + i * 0.2, 1.52 + i * 0.04, 0), hull.darkened(0.3), Vector3(0, 0, 12))
	box(Vector3(0.9, 0.18, 0.24), Vector3(-1.5, 1.25, 0.98), Color(0.27, 0.22, 0.15))


## A British cruiser tank: long and low on four big wheels, with an angular turret.


func tank_gbr() -> void:
	muzzle = Vector3(2.75, 1.82, 0)
	for z: float in [-1.05, 1.05]:
		var o: float = z + 0.08 * signf(z)
		tracks(z, 2.75, 0.95, 0.34)
		for i: int in 4:
			wheel(Vector3(-1.65 + i * 1.08, 0.46, o), 0.46, 0.34)
		wheel(Vector3(2.42, 0.62, o), 0.26, 0.36, false)
		wheel(Vector3(-2.42, 0.62, o), 0.28, 0.36, false)
		box(Vector3(5.3, 0.05, 0.5), Vector3(0, 1.03, z), hull.darkened(0.1))
		box(Vector3(1.0, 0.2, 0.34), Vector3(1.1, 1.14, z), hull.darkened(0.04))
	prism(PackedVector2Array([Vector2(-2.6, 0.45), Vector2(2.3, 0.4), Vector2(2.65, 0.8), Vector2(1.7, 1.05), Vector2(1.2, 1.4), Vector2(-0.9, 1.4), Vector2(-2.65, 1.18)]), 1.75, 0, hull)
	prism(PackedVector2Array([Vector2(-1.05, 1.4), Vector2(0.8, 1.4), Vector2(1.1, 1.72), Vector2(0.7, 2.12), Vector2(-0.95, 2.12), Vector2(-1.35, 1.72)]), 1.75, 0, hull.lightened(0.04), 0.7)
	cyl(0.28, 0.27, 0.12, Vector3(-0.4, 2.18, 0.1), hull.darkened(0.12))
	box(Vector3(0.24, 0.36, 0.55), Vector3(0.98, 1.76, 0), hull.darkened(0.15))
	rod(Vector3(1.0, 1.78, 0), Vector3(2.75, 1.82, 0), 0.06, 0.045, STEEL)
	rod(Vector3(1.0, 1.7, 0.2), Vector3(1.6, 1.72, 0.2), 0.05, 0.05, STEEL)
	for i: int in 6:
		box(Vector3(0.1, 0.03, 1.2), Vector3(-2.3 + i * 0.2, 1.25 + i * 0.026, 0), hull.darkened(0.3))
	rod(Vector3(-0.9, 2.1, -0.4), Vector3(-1.1, 3.4, -0.4), 0.02, 0.012, STEEL)
	commander(Vector3(-0.4, 1.38, 0.1))


## An eight-wheeled armoured car; the German one carries its aerial on a frame.


func car() -> void:
	muzzle = Vector3(2.0, 1.97, 0.05)
	prism(PackedVector2Array([Vector2(-2.5, 1.0), Vector2(-2.1, 0.62), Vector2(2.1, 0.62), Vector2(2.55, 0.95), Vector2(1.2, 1.28), Vector2(-2.0, 1.28)]), 1.9, 0, hull)
	prism(PackedVector2Array([Vector2(-2.05, 1.27), Vector2(1.2, 1.27), Vector2(0.8, 1.72), Vector2(-1.5, 1.72)]), 1.75, 0, hull.lightened(0.03), 0.7)
	box(Vector3(0.05, 0.1, 0.35), Vector3(1.02, 1.5, 0.3), Color(0.03, 0.03, 0.03))
	prism(PackedVector2Array([Vector2(-0.85, 1.72), Vector2(0.65, 1.72), Vector2(0.45, 2.12), Vector2(-0.65, 2.12)]), 1.2, 0, hull, 0.72)
	rod(Vector3(0.5, 1.93, 0.05), Vector3(2.0, 1.97, 0.05), 0.055, 0.035, STEEL)
	rod(Vector3(0.5, 1.93, -0.2), Vector3(1.1, 1.95, -0.2), 0.04, 0.03, STEEL)
	for z: float in [-0.9, 0.9]:
		for x: float in [-1.75, -0.75, 0.75, 1.75]:
			wheel(Vector3(x, 0.45, z), 0.45, 0.32)
			box(Vector3(0.95, 0.06, 0.42), Vector3(x, 0.98, z * 1.04), hull.darkened(0.1))
	if nation != "DEU":
		return
	for x: float in [-1.6, 0.6]:
		rod(Vector3(x, 1.6, 0.5), Vector3(x, 2.45, 0.5), 0.02, 0.02, STEEL)
		rod(Vector3(x, 1.6, -0.5), Vector3(x, 2.45, -0.5), 0.02, 0.02, STEEL)
	for z: float in [-0.5, 0.0, 0.5]:
		rod(Vector3(-1.75, 2.45, z), Vector3(0.75, 2.45, z), 0.025, 0.025, STEEL)


## An army truck with a canvas roof.


func truck() -> void:
	var canvas := Color(0.29, 0.27, 0.2)
	box(Vector3(5.4, 0.16, 0.9), Vector3(0, 0.78, 0), Color(0.1, 0.1, 0.1))
	box(Vector3(3.1, 0.5, 2.0), Vector3(-1.2, 1.15, 0), hull)
	for i: int in 4:
		box(Vector3(0.07, 0.52, 2.06), Vector3(-2.6 + i * 0.93, 1.15, 0), hull.darkened(0.2))
	prism(PackedVector2Array([Vector2(-2.72, 1.4), Vector2(0.3, 1.4), Vector2(0.3, 2.35), Vector2(-2.72, 2.35)]), 1.96, 0, canvas, 0.86)
	var arch := CylinderMesh.new()
	arch.top_radius = 0.84
	arch.bottom_radius = 0.84
	arch.height = 3.02
	put(arch, Vector3(-1.21, 2.33, 0), canvas.lightened(0.05), Vector3(0, 0, 90)).scale = Vector3(0.42, 1, 1)
	for i: int in 4:
		box(Vector3(0.05, 0.96, 1.92), Vector3(-2.6 + i * 0.93, 1.88, 0), canvas.darkened(0.25))
	prism(PackedVector2Array([Vector2(0.4, 0.9), Vector2(1.35, 0.9), Vector2(1.35, 1.45), Vector2(1.15, 2.1), Vector2(0.4, 2.15)]), 1.75, 0, hull, 0.92)
	prism(PackedVector2Array([Vector2(1.34, 1.48), Vector2(1.38, 1.48), Vector2(1.2, 2.0), Vector2(1.16, 2.0)]), 1.45, 0, Color(0.08, 0.1, 0.11))
	box(Vector3(0.5, 0.4, 1.8), Vector3(0.85, 1.75, 0), Color(0.08, 0.1, 0.11))
	prism(PackedVector2Array([Vector2(1.35, 0.8), Vector2(2.6, 0.8), Vector2(2.6, 1.32), Vector2(1.35, 1.5)]), 1.05, 0, hull.lightened(0.03), 0.8)
	box(Vector3(0.05, 0.45, 0.7), Vector3(2.62, 1.05, 0), Color(0.07, 0.07, 0.07))
	box(Vector3(0.1, 0.14, 1.9), Vector3(2.8, 0.68, 0), STEEL)
	for z: float in [-0.85, 0.85]:
		wheel(Vector3(2.0, 0.46, z), 0.46, 0.28)
		wheel(Vector3(-0.95, 0.46, z), 0.46, 0.34)
		wheel(Vector3(-1.95, 0.46, z), 0.46, 0.34)
		prism(PackedVector2Array([Vector2(1.35, 0.72), Vector2(1.6, 1.02), Vector2(2.35, 1.02), Vector2(2.7, 0.78), Vector2(2.6, 0.95), Vector2(2.4, 1.08), Vector2(1.6, 1.08)]), 0.4, z, hull.darkened(0.1))
		ball(0.12, Vector3(2.6, 1.22, z * 0.78), Color(0.3, 0.3, 0.27))


## A soldier in a greatcoat; pose 0 walks, 1 aims, 2 kneels.


func soldier(at: Vector3, pose: int, s: float = 1.0) -> void:
	var t := func(x: float, y: float, z: float) -> Vector3: return at + Vector3(x, y, z) * s
	var drop: float = 0.42 if pose == 2 else 0.0
	var boot := Color(0.08, 0.07, 0.06) if nation == "DEU" else Color(0.17, 0.12, 0.08)
	if pose == 2:
		for q: Array in [[Vector3(0, 0.5, 0.1), Vector3(0.4, 0.5, 0.1), Vector3(0.4, 0.05, 0.1)], [Vector3(0, 0.5, -0.1), Vector3(-0.05, 0.1, -0.1), Vector3(-0.45, 0.08, -0.1)]]:
			rod(t.call(q[0].x, q[0].y, q[0].z), t.call(q[1].x, q[1].y, q[1].z), 0.11 * s, 0.1 * s, cloth.darkened(0.15))
			rod(t.call(q[1].x, q[1].y, q[1].z), t.call(q[2].x, q[2].y, q[2].z), 0.09 * s, 0.07 * s, boot)
	else:
		for q: Array in [[0.1, 0.24, 0.3], [-0.1, -0.16, -0.36]]:
			rod(t.call(0, 0.92, q[0]), t.call(q[1], 0.5, q[0]), 0.13 * s, 0.1 * s, cloth.darkened(0.15))
			rod(t.call(q[1], 0.5, q[0]), t.call(q[2], 0.06, q[0]), 0.1 * s, 0.08 * s, boot)
			rod(t.call(q[2] - 0.04, 0.05, q[0]), t.call(q[2] + 0.17, 0.05, q[0]), 0.07 * s, 0.05 * s, boot)
	rod(t.call(-0.03, (0.62 if pose != 2 else 0.8) - drop, 0), t.call(0.05, 1.05 - drop, 0), 0.265 * s, 0.185 * s, cloth)
	rod(t.call(0.04, 1.0 - drop, 0), t.call(0.1, 1.45 - drop, 0), 0.19 * s, 0.21 * s, cloth)
	cyl(0.205 * s, 0.205 * s, 0.05 * s, t.call(0.045, 1.02 - drop, 0), boot)
	ball(0.135 * s, t.call(0.1, 1.44 - drop, 0.15), cloth)
	ball(0.135 * s, t.call(0.1, 1.44 - drop, -0.15), cloth)
	box(Vector3(0.2, 0.36, 0.34) * s, t.call(-0.18, 1.28 - drop, 0), Color(0.24, 0.19, 0.13))
	cyl(0.07 * s, 0.07 * s, 0.36 * s, t.call(-0.2, 1.5 - drop, 0), Color(0.3, 0.29, 0.24), Vector3(90, 0, 0))
	ball(0.12 * s, t.call(0.16, 1.66 - drop, 0), SKIN, 1.2)
	var steel: Color = NATIONS[nation][2]
	var top: Vector3 = t.call(0.13, 1.76 - drop, 0)
	match nation:
		"DEU":  # deep, flared over ears and neck
			ball(0.178 * s, top, steel, 0.88)
			cyl(0.235 * s, 0.176 * s, 0.12 * s, top - Vector3(0.02, 0.055, 0) * s, steel)
		"GBR":  # a shallow bowl with a wide brim
			ball(0.17 * s, top, steel, 0.6)
			cyl(0.285 * s, 0.17 * s, 0.05 * s, top + Vector3(0, 0.005, 0) * s, steel)
		"FRA":  # small brim and a comb along the crown
			ball(0.17 * s, top, steel, 0.9)
			cyl(0.235 * s, 0.17 * s, 0.045 * s, top - Vector3(0, 0.03, 0) * s, steel)
			box(Vector3(0.24, 0.06, 0.04) * s, top + Vector3(0, 0.135, 0) * s, steel)
		_:  # a plain round shell
			ball(0.18 * s, top, steel, 0.95)
			cyl(0.215 * s, 0.18 * s, 0.05 * s, top - Vector3(0, 0.03, 0) * s, steel)
	box(Vector3(0.13, 0.17, 0.09) * s, t.call(0.02, 0.92 - drop, 0.24), Color(0.3, 0.27, 0.18))
	cyl(0.06 * s, 0.06 * s, 0.24 * s, t.call(-0.17, 0.95 - drop, 0.16), steel, Vector3(0, 0, 60))
	for q: float in [-0.08, 0.08]:
		box(Vector3(0.07, 0.09, 0.1) * s, t.call(0.235, 1.02 - drop, q), boot)
	ball(0.055 * s, t.call(0.27, 1.62 - drop, 0), SKIN)
	var butt := Vector3(-0.05, 1.1 - drop, 0.22)
	var tip := Vector3(0.72, 1.62 - drop, 0.1)
	if pose > 0:
		butt = Vector3(0.12, 1.5 - drop, 0.16)
		tip = Vector3(1.25, 1.54 - drop, 0.16)
	var mid: Vector3 = butt.lerp(tip, 0.55)
	rod(t.call(butt.x, butt.y, butt.z), t.call(mid.x, mid.y, mid.z), 0.05 * s, 0.035 * s, Color(0.26, 0.16, 0.09))
	rod(t.call(mid.x, mid.y, mid.z), t.call(tip.x, tip.y, tip.z), 0.022 * s, 0.018 * s, STEEL)
	rod(t.call(0.1, 1.43 - drop, 0.22), t.call(0.24, 1.16 - drop, 0.32), 0.08 * s, 0.07 * s, cloth)
	rod(t.call(0.24, 1.16 - drop, 0.32), t.call(mid.x - 0.12, mid.y - 0.03, mid.z), 0.07 * s, 0.05 * s, cloth)
	rod(t.call(0.12, 1.43 - drop, -0.2), t.call(mid.x + 0.05, mid.y - 0.05, mid.z), 0.08 * s, 0.05 * s, cloth)


func infantry() -> void:
	soldier(Vector3(-0.95, 0, -0.65), 0)
	soldier(Vector3(0.7, 0, -0.6), 0)
	soldier(Vector3(0.1, 0, 0.85), 0, 1.04)


func infantry_fire() -> void:
	soldier(Vector3(-0.95, 0, -0.65), 1)
	soldier(Vector3(0.75, 0, -0.5), 2)
	soldier(Vector3(-0.1, 0, 0.85), 1, 1.04)
	muzzle = Vector3(-0.1, 0, 0.85) + Vector3(1.25, 1.54, 0.16) * 1.04


## In a battle its men fight on foot beside the truck.


func truck_fire() -> void:
	truck()
	soldier(Vector3(-0.9, 0, 1.75), 1, 0.92)
	soldier(Vector3(0.75, 0, 1.75), 2, 0.92)
	muzzle = Vector3(-0.9, 0, 1.75) + Vector3(1.25, 1.54, 0.16) * 0.92


func shield(x: float, h: float, w: float, y: float) -> void:
	prism(PackedVector2Array([Vector2(x, y), Vector2(x + 0.07, y), Vector2(x - 0.18, y + h), Vector2(x - 0.25, y + h)]), w, 0, hull)


## A light gun behind a low shield, with two men kneeling.


func anti_tank() -> void:
	muzzle = Vector3(2.4, 0.9, 0)
	for z: float in [-0.7, 0.7]:
		wheel(Vector3(0.1, 0.42, z), 0.42, 0.2)
		rod(Vector3(-0.1, 0.55, z * 0.3), Vector3(-2.2, 0.12, z * 0.9), 0.08, 0.06, hull.darkened(0.15))
	shield(0.35, 0.75, 1.9, 0.35)
	rod(Vector3(-0.6, 0.82, 0), Vector3(0.7, 0.85, 0), 0.12, 0.1, hull.darkened(0.1))
	rod(Vector3(0.7, 0.85, 0), Vector3(2.4, 0.9, 0), 0.055, 0.045, STEEL)
	soldier(Vector3(-0.95, 0, 0.35), 2, 0.95)
	soldier(Vector3(-1.75, 0, -0.55), 2, 0.95)


## A field howitzer with its barrel up, one man standing and one kneeling.


func artillery() -> void:
	muzzle = Vector3(2.55, 2.46, 0)
	for z: float in [-0.85, 0.85]:
		wheel(Vector3(0, 0.62, z), 0.62, 0.2)
		for i: int in 6:
			box(Vector3(0.05, 1.05, 0.24), Vector3(0, 0.62, z), hull.darkened(0.3), Vector3(0, 0, i * 30))
		rod(Vector3(-0.1, 0.6, z * 0.35), Vector3(-2.4, 0.12, z), 0.11, 0.08, hull.darkened(0.15))
	shield(0.35, 1.05, 1.7, 0.55)
	rod(Vector3(-0.8, 0.75, 0), Vector3(1.15, 1.75, 0), 0.2, 0.16, hull.darkened(0.08))
	rod(Vector3(-0.3, 1.2, 0), Vector3(1.0, 1.87, 0), 0.1, 0.1, hull)
	rod(Vector3(1.15, 1.75, 0), Vector3(2.35, 2.36, 0), 0.115, 0.1, STEEL)
	rod(Vector3(2.25, 2.31, 0), Vector3(2.55, 2.46, 0), 0.15, 0.15, STEEL)
	soldier(Vector3(-1.35, 0, 0.75), 0, 0.92)
	soldier(Vector3(-1.9, 0, -0.55), 2, 0.92)


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var viewport := SubViewport.new()
	viewport.size = SIZE
	viewport.transparent_bg = true
	viewport.msaa_3d = Viewport.MSAA_4X
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_COLOR
	world.environment.background_color = Color(0, 0, 0, 0)
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world.environment.ambient_light_color = Color(0.78, 0.78, 0.76)
	world.environment.ambient_light_energy = 0.8
	viewport.add_child(world)
	_add_light(viewport, Vector3(-48, -58, 0), 1.7, Color(1, 0.93, 0.8), true)
	_add_light(viewport, Vector3(-15, 140, 0), 0.7, Color(0.85, 0.9, 1), false)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.far = 60
	viewport.add_child(camera)
	await process_frame
	var tanks: Dictionary[String, Callable] = {"DEU": tank_deu, "POL": tank_pol, "FRA": tank_fra, "GBR": tank_gbr}
	var muzzles: Dictionary = {}
	for tag: String in NATIONS:
		nation = tag
		hull = NATIONS[tag][0]
		cloth = NATIONS[tag][1]
		# The model and how much of the world is in view: the same for a type and its battle pose.
		var models: Dictionary[String, Array] = {
			"infantry": [infantry, 3.6], "infantry_fire": [infantry_fire, 3.6], "armour": [tanks[tag], 6.2], "armoured_car": [car, 5.4],
			"motorised": [truck, 6.4], "motorised_fire": [truck_fire, 6.4], "anti_tank": [anti_tank, 4.8], "artillery": [artillery, 5.4],
		}
		for type: String in models:
			node = Node3D.new()
			viewport.add_child(node)
			muzzle = Vector3.ZERO
			(models[type][0] as Callable).call()
			camera.size = models[type][1]
			camera.position = Vector3(5.5, 5.2, 12.0)
			camera.look_at(Vector3(0, camera.size * 0.24, 0))
			for i: int in 2:
				await process_frame
			await RenderingServer.frame_post_draw
			viewport.get_texture().get_image().save_png("%s/%s_%s.png" % [OUT, tag, type])
			if muzzle != Vector3.ZERO:
				var at: Vector2 = camera.unproject_position(muzzle)
				muzzles["%s_%s" % [tag, type]] = [at.x, at.y]
			node.free()
	var file := FileAccess.open(OUT + "/muzzles.json", FileAccess.WRITE)
	file.store_string(JSON.stringify(muzzles))
	file.close()
	quit()


func _add_light(viewport: SubViewport, angles: Vector3, energy: float, colour: Color, shadow: bool) -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = angles
	sun.light_energy = energy
	sun.light_color = colour
	sun.shadow_enabled = shadow
	sun.directional_shadow_max_distance = 40
	sun.shadow_bias = 0.03
	viewport.add_child(sun)
