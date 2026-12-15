class_name MapBuilder
extends Node3D
## Procedural 220 m x 220 m map: hills, roads, two bases, buildings, containers, barriers,
## boulders, watchtowers, perimeter walls and trees. Everything is generated from code with a
## fixed seed, so every match starts on the same map. The ground mesh and its collision are
## built from the same triangles, so they always match.

const HALF := 110.0            # the map runs from -HALF to +HALF on X and Z
const CELL := 2.5              # ground grid resolution in metres
const ROAD_HALF := 4.5         # half width of a road (roads are 9 m wide)
const BASE_RADIUS := 16.0
const BASE_WHITE := Vector3(-86.0, 0.0, 0.0)
const BASE_YELLOW := Vector3(86.0, 0.0, 0.0)
const FLAGS: Array = [
	{"id": 0, "name": "A", "pos": Vector3(-60.0, 0.0, 44.0)},
	{"id": 1, "name": "B", "pos": Vector3(-32.0, 0.0, -50.0)},
	{"id": 2, "name": "C", "pos": Vector3(0.0, 0.0, 0.0)},
	{"id": 3, "name": "D", "pos": Vector3(32.0, 0.0, 50.0)},
	{"id": 4, "name": "E", "pos": Vector3(60.0, 0.0, -44.0)},
]
const COLOR_GRASS := Color(0.30, 0.38, 0.19)
const COLOR_DRY := Color(0.44, 0.40, 0.27)
const COLOR_ROCK := Color(0.42, 0.41, 0.39)
const COLOR_ROAD := Color(0.22, 0.21, 0.20)
const COLOR_CONCRETE := Color(0.58, 0.57, 0.54)
const COLOR_BRICK := Color(0.50, 0.36, 0.28)
const COLOR_ROOF := Color(0.26, 0.26, 0.27)
const COLOR_WOOD := Color(0.40, 0.29, 0.18)
const COLOR_WALL := Color(0.45, 0.43, 0.40)
const CONTAINER_COLORS: Array = [
	Color(0.55, 0.19, 0.13), Color(0.17, 0.28, 0.40), Color(0.28, 0.33, 0.20), Color(0.46, 0.42, 0.18),
]
const CONTAINER_SIZE := Vector3(6.0, 2.6, 2.4)
const BARRIER_SIZE := Vector3(3.0, 1.1, 0.6)

var _noise := FastNoiseLite.new()
var _rng := RandomNumberGenerator.new()
var _mats: Dictionary = {}
var _occupied: Array[Vector3] = []   # x, z, radius of everything placed (buildings, cover, boulders)
var _solids: Node3D
var _decor: Node3D


## Builds the whole map under this node and returns the layout used by the game:
## {"flags": Array of {id, name, pos}, "spawns": {team: Array of {pos, yaw}}}.
func build(profile: Dictionary) -> Dictionary:
	_rng.seed = 5151
	_noise.seed = 2026
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = 0.011
	_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	_noise.fractal_octaves = 3
	_solids = Node3D.new()
	_solids.name = "Solids"
	add_child(_solids)
	_decor = Node3D.new()
	_decor.name = "Decor"
	add_child(_decor)

	_build_ground()
	_build_roads()
	_build_bases()
	_build_perimeter()
	_build_buildings(9)
	_build_cover()
	_build_boulders(14)
	_build_watchtower(Vector3(-98.0, 0.0, -20.0), 0.0)
	_build_watchtower(Vector3(98.0, 0.0, 20.0), PI)
	_build_trees(int(profile.get("trees", 70)))

	return {
		"flags": FLAGS,
		"spawns": {
			Teams.WHITE: _spawn_points(BASE_WHITE, -PI * 0.5),
			Teams.YELLOW: _spawn_points(BASE_YELLOW, PI * 0.5),
		},
	}


## Height of the ground at a world X/Z position. Used by the mesh, the buildings and the spawns.
func ground_height(x: float, z: float) -> float:
	return _noise.get_noise_2d(x, z) * 7.0 * _flatten(x, z)


# ----------------------------------------------------------------- ground

func _flatten(x: float, z: float) -> float:
	# 1 = natural hills, 0 = perfectly flat. Bases, flags, roads and the map edge are kept flat.
	var f := smoothstep(0.0, 22.0, HALF - maxf(absf(x), absf(z)))
	f = minf(f, smoothstep(16.0, 34.0, Vector2(x - BASE_WHITE.x, z).length()))
	f = minf(f, smoothstep(16.0, 34.0, Vector2(x - BASE_YELLOW.x, z).length()))
	for flag in FLAGS:
		var fp: Vector3 = flag["pos"]
		f = minf(f, smoothstep(6.0, 18.0, Vector2(x - fp.x, z - fp.z).length()))
	f = minf(f, smoothstep(ROAD_HALF, ROAD_HALF + 8.0, absf(z)))
	f = minf(f, smoothstep(ROAD_HALF, ROAD_HALF + 8.0, absf(x)))
	return f


func _build_ground() -> void:
	var n := int(round(HALF * 2.0 / CELL))
	var step := HALF * 2.0 / float(n)
	var heights := PackedFloat32Array()
	heights.resize((n + 1) * (n + 1))
	for i in range(n + 1):
		for j in range(n + 1):
			heights[i * (n + 1) + j] = ground_height(-HALF + i * step, -HALF + j * step)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(n):
		for j in range(n):
			var p00 := _grid_point(heights, n, i, j, step)
			var p10 := _grid_point(heights, n, i + 1, j, step)
			var p01 := _grid_point(heights, n, i, j + 1, step)
			var p11 := _grid_point(heights, n, i + 1, j + 1, step)
			# clockwise seen from above, so the top face is the front face
			_add_ground_vertex(st, p00)
			_add_ground_vertex(st, p10)
			_add_ground_vertex(st, p01)
			_add_ground_vertex(st, p10)
			_add_ground_vertex(st, p11)
			_add_ground_vertex(st, p01)
	st.generate_normals()
	var mesh := st.commit()

	var mi := MeshInstance3D.new()
	mi.name = "GroundMesh"
	mi.mesh = mesh
	var ground_mat := StandardMaterial3D.new()
	ground_mat.vertex_color_use_as_albedo = true
	ground_mat.roughness = 0.95
	mi.material_override = ground_mat
	add_child(mi)

	var body := StaticBody3D.new()
	body.name = "GroundBody"
	var cs := CollisionShape3D.new()
	var shape := mesh.create_trimesh_shape()
	shape.backface_collision = true
	cs.shape = shape
	body.add_child(cs)
	add_child(body)


func _grid_point(heights: PackedFloat32Array, n: int, i: int, j: int, step: float) -> Vector3:
	return Vector3(-HALF + i * step, heights[i * (n + 1) + j], -HALF + j * step)


func _add_ground_vertex(st: SurfaceTool, p: Vector3) -> void:
	var t := clampf((p.y + 1.0) / 7.0, 0.0, 1.0)
	st.set_color(COLOR_GRASS.lerp(COLOR_ROCK, t * t).lerp(COLOR_DRY, 0.3))
	st.add_vertex(p)


func _build_roads() -> void:
	# one road west-east and one road north-south, crossing at flag C
	_road_strip(0.0)
	_road_strip(PI * 0.5)


func _road_strip(yaw: float) -> void:
	var mi := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(HALF * 2.0 - 16.0, ROAD_HALF * 2.0)
	mi.mesh = plane
	mi.position = Vector3(0.0, 0.04, 0.0)
	mi.rotation.y = yaw
	mi.material_override = _mat(COLOR_ROAD, 0.9)
	_decor.add_child(mi)


# ----------------------------------------------------------------- bases, perimeter

func _build_bases() -> void:
	_base_disc(BASE_WHITE, Teams.color_of(Teams.WHITE))
	_base_disc(BASE_YELLOW, Teams.color_of(Teams.YELLOW))
	# base cover, fixed positions, mirrored between the two sides
	_structure(CONTAINER_SIZE, -100.0, -12.0, 0.0, CONTAINER_COLORS[2], 0, false, 0.6)
	_structure(CONTAINER_SIZE, -100.0, 12.0, 0.0, CONTAINER_COLORS[0], 0, false, 0.6)
	_structure(BARRIER_SIZE, -76.0, -10.0, 0.0, COLOR_CONCRETE, 0, false, 0.95)
	_structure(BARRIER_SIZE, -76.0, 10.0, 0.0, COLOR_CONCRETE, 0, false, 0.95)
	_structure(CONTAINER_SIZE, 100.0, 12.0, PI, CONTAINER_COLORS[1], 0, false, 0.6)
	_structure(CONTAINER_SIZE, 100.0, -12.0, PI, CONTAINER_COLORS[3], 0, false, 0.6)
	_structure(BARRIER_SIZE, 76.0, 10.0, PI, COLOR_CONCRETE, 0, false, 0.95)
	_structure(BARRIER_SIZE, 76.0, -10.0, PI, COLOR_CONCRETE, 0, false, 0.95)


func _base_disc(center: Vector3, team_color: Color) -> void:
	var outer := MeshInstance3D.new()
	var outer_mesh := CylinderMesh.new()
	outer_mesh.top_radius = BASE_RADIUS
	outer_mesh.bottom_radius = BASE_RADIUS
	outer_mesh.height = 0.12
	outer.mesh = outer_mesh
	outer.position = Vector3(center.x, 0.06, center.z)
	outer.material_override = _mat(team_color, 0.7)
	_decor.add_child(outer)

	var inner := MeshInstance3D.new()
	var inner_mesh := CylinderMesh.new()
	inner_mesh.top_radius = BASE_RADIUS - 2.0
	inner_mesh.bottom_radius = BASE_RADIUS - 2.0
	inner_mesh.height = 0.14
	inner.mesh = inner_mesh
	inner.position = Vector3(center.x, 0.07, center.z)
	inner.material_override = _mat(COLOR_CONCRETE, 0.9)
	_decor.add_child(inner)


func _build_perimeter() -> void:
	var y := 1.5  # 5 m walls, from -1 m (buried) to 4 m above the flat edge
	_solid_box(Vector3(2.0 * HALF + 2.4, 5.0, 1.2), Vector3(0.0, y, -HALF), 0.0, COLOR_WALL, 0.95)
	_solid_box(Vector3(2.0 * HALF + 2.4, 5.0, 1.2), Vector3(0.0, y, HALF), 0.0, COLOR_WALL, 0.95)
	_solid_box(Vector3(1.2, 5.0, 2.0 * HALF + 2.4), Vector3(-HALF, y, 0.0), 0.0, COLOR_WALL, 0.95)
	_solid_box(Vector3(1.2, 5.0, 2.0 * HALF + 2.4), Vector3(HALF, y, 0.0), 0.0, COLOR_WALL, 0.95)


# ----------------------------------------------------------------- buildings and cover

func _build_buildings(target: int) -> void:
	var placed := 0
	var tries := 0
	while placed < target and tries < 800:
		tries += 1
		var floors := _rng.randi_range(1, 3)
		var size := Vector3(_rng.randf_range(9.0, 15.0), 3.6 * floors, _rng.randf_range(8.0, 12.0))
		var p := Vector2(_rng.randf_range(-HALF + 22.0, HALF - 22.0), _rng.randf_range(-HALF + 22.0, HALF - 22.0))
		var yaw := float(_rng.randi_range(0, 3)) * PI * 0.5
		if not _is_free(p, Vector2(size.x, size.z).length() * 0.5 + 1.0):
			continue
		var color := COLOR_CONCRETE if _rng.randf() < 0.6 else COLOR_BRICK
		_structure(size, p.x, p.y, yaw, color, floors, true, 0.8)
		placed += 1


func _build_cover() -> void:
	# two containers and two barriers in a ring around every flag, outside the capture zone
	for flag in FLAGS:
		var fp: Vector3 = flag["pos"]
		var placed := 0
		var tries := 0
		while placed < 4 and tries < 60:
			tries += 1
			var angle := _rng.randf() * TAU
			var dist := _rng.randf_range(14.0, 18.0)
			var p := Vector2(fp.x + cos(angle) * dist, fp.z + sin(angle) * dist)
			var yaw := _rng.randf() * TAU
			var ok := _place_container(p, yaw) if placed < 2 else _place_barrier(p, yaw)
			if ok:
				placed += 1
	# scattered cover across the map
	var containers := 0
	var barriers := 0
	var tries_total := 0
	while (containers < 8 or barriers < 12) and tries_total < 900:
		tries_total += 1
		var p := Vector2(_rng.randf_range(-HALF + 12.0, HALF - 12.0), _rng.randf_range(-HALF + 12.0, HALF - 12.0))
		var yaw := _rng.randf() * TAU
		if containers < 8 and _rng.randf() < 0.4:
			if _place_container(p, yaw):
				containers += 1
		elif barriers < 12:
			if _place_barrier(p, yaw):
				barriers += 1


func _place_container(p: Vector2, yaw: float) -> bool:
	if not _is_free(p, 4.0):
		return false
	var color: Color = CONTAINER_COLORS[_rng.randi() % CONTAINER_COLORS.size()]
	_structure(CONTAINER_SIZE, p.x, p.y, yaw, color, 0, false, 0.6)
	return true


func _place_barrier(p: Vector2, yaw: float) -> bool:
	if not _is_free(p, 2.0):
		return false
	_structure(BARRIER_SIZE, p.x, p.y, yaw, COLOR_CONCRETE, 0, false, 0.95)
	return true


func _build_boulders(count: int) -> void:
	var placed := 0
	var tries := 0
	while placed < count and tries < 400:
		tries += 1
		var p := Vector2(_rng.randf_range(-HALF + 8.0, HALF - 8.0), _rng.randf_range(-HALF + 8.0, HALF - 8.0))
		var r := _rng.randf_range(1.2, 2.4)
		if not _is_free(p, r + 1.0):
			continue
		var body := StaticBody3D.new()
		body.position = Vector3(p.x, ground_height(p.x, p.y) + r * 0.2, p.y)
		var mi := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = r
		sm.height = r * 1.4
		sm.radial_segments = 8
		sm.rings = 5
		mi.mesh = sm
		mi.material_override = _mat(COLOR_ROCK, 0.95)
		body.add_child(mi)
		var cs := CollisionShape3D.new()
		var ss := SphereShape3D.new()
		ss.radius = r * 0.8
		cs.shape = ss
		body.add_child(cs)
		_solids.add_child(body)
		_occupied.append(Vector3(p.x, p.y, r))
		placed += 1


## Watchtower with four solid legs, a platform, rails and a roof. Decorative: the player cannot climb it.
func _build_watchtower(p: Vector3, yaw: float) -> void:
	var half := 1.5
	var lo := _footprint_base_y(p.x, p.z, half + 0.2, half + 0.2, yaw)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var leg := _local_to_world(p, yaw, sx * half, sz * half)
			_structure(Vector3(0.3, 9.0, 0.3), leg.x, leg.y, yaw, COLOR_WOOD, 0, false, 0.9)
	_solid_box(Vector3(4.0, 0.3, 4.0), Vector3(p.x, lo + 6.0, p.z), yaw, COLOR_WOOD, 0.9)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var post := _local_to_world(p, yaw, sx * 2.0, sz * 2.0)
			_deco_box(Vector3(0.12, 2.4, 0.12), Vector3(post.x, lo + 7.4, post.y), yaw, COLOR_WOOD)
	# rails on the four sides
	for side in [-1.0, 1.0]:
		var along_x := _local_to_world(p, yaw, 0.0, side * 2.0)
		_deco_box(Vector3(4.0, 1.0, 0.08), Vector3(along_x.x, lo + 6.65, along_x.y), yaw, COLOR_WOOD)
		var along_z := _local_to_world(p, yaw, side * 2.0, 0.0)
		_deco_box(Vector3(0.08, 1.0, 4.0), Vector3(along_z.x, lo + 6.65, along_z.y), yaw, COLOR_WOOD)
	_deco_box(Vector3(4.6, 0.2, 4.6), Vector3(p.x, lo + 8.6, p.z), yaw, COLOR_ROOF)


func _build_trees(count: int) -> void:
	var trunks: Array[Transform3D] = []
	var canopies: Array[Transform3D] = []
	var bushes: Array[Transform3D] = []
	var trunk_bodies := StaticBody3D.new()
	trunk_bodies.name = "TreeColliders"
	_solids.add_child(trunk_bodies)

	var placed := 0
	var tries := 0
	while placed < count and tries < count * 12:
		tries += 1
		var p := Vector2(_rng.randf_range(-HALF + 6.0, HALF - 6.0), _rng.randf_range(-HALF + 6.0, HALF - 6.0))
		if not _is_free(p, 1.2):
			continue
		var s := _rng.randf_range(0.85, 1.25)
		var y := ground_height(p.x, p.y)
		var xf_basis := Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s, s, s))
		trunks.append(Transform3D(xf_basis, Vector3(p.x, y + 1.6 * s, p.y)))
		canopies.append(Transform3D(xf_basis, Vector3(p.x, y + 6.2 * s, p.y)))
		var cs := CollisionShape3D.new()
		var cyl := CylinderShape3D.new()
		cyl.radius = 0.3 * s
		cyl.height = 3.2 * s
		cs.shape = cyl
		cs.position = Vector3(p.x, y + 1.6 * s, p.y)
		trunk_bodies.add_child(cs)
		placed += 1

	for i in count * 2:
		var p := Vector2(_rng.randf_range(-HALF + 6.0, HALF - 6.0), _rng.randf_range(-HALF + 6.0, HALF - 6.0))
		if not _is_free(p, 1.0):
			continue
		var s := _rng.randf_range(0.7, 1.3)
		var bush_basis := Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s, s, s))
		bushes.append(Transform3D(bush_basis, Vector3(p.x, ground_height(p.x, p.y) + 0.5 * s, p.y)))

	_multimesh(_cylinder(0.26, 0.26, 3.2), trunks, COLOR_WOOD)
	_multimesh(_cylinder(0.0, 1.7, 6.0), canopies, Color(0.13, 0.27, 0.15))
	var bush := SphereMesh.new()
	bush.radius = 0.9
	bush.height = 1.3
	bush.radial_segments = 8
	bush.rings = 4
	_multimesh(bush, bushes, Color(0.19, 0.31, 0.14))


# ----------------------------------------------------------------- helpers

func _spawn_points(base: Vector3, yaw: float) -> Array:
	var out: Array = []
	for i in 6:
		var x := base.x + (float(i % 3) - 1.0) * 4.0
		var z := base.z + (float(floori(float(i) / 3.0)) - 0.5) * 6.0
		out.append({"pos": Vector3(x, ground_height(x, z), z), "yaw": yaw})
	return out


## True when a circle of the given radius at p does not touch bases, flags, roads or other objects.
func _is_free(p: Vector2, radius: float) -> bool:
	if p.distance_to(Vector2(BASE_WHITE.x, BASE_WHITE.z)) < BASE_RADIUS + 8.0 + radius:
		return false
	if p.distance_to(Vector2(BASE_YELLOW.x, BASE_YELLOW.z)) < BASE_RADIUS + 8.0 + radius:
		return false
	for flag in FLAGS:
		var fp: Vector3 = flag["pos"]
		if p.distance_to(Vector2(fp.x, fp.z)) < 9.0 + radius:
			return false
	if absf(p.y) < ROAD_HALF + 3.0 + radius or absf(p.x) < ROAD_HALF + 3.0 + radius:
		return false
	for o in _occupied:
		if p.distance_to(Vector2(o.x, o.y)) < radius + o.z:
			return false
	return true


## Lowest ground height under the four corners of a footprint. Used to stand objects on slopes.
func _footprint_base_y(x: float, z: float, hx: float, hz: float, yaw: float) -> float:
	var lo := INF
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var w := _local_to_world(Vector3(x, 0.0, z), yaw, sx * hx, sz * hz)
			lo = minf(lo, ground_height(w.x, w.y))
	return lo


## Local (x, z) offset of an object rotated by yaw, converted to world X/Z.
func _local_to_world(origin: Vector3, yaw: float, lx: float, lz: float) -> Vector2:
	var c := cos(yaw)
	var s := sin(yaw)
	return Vector2(origin.x + lx * c + lz * s, origin.z - lx * s + lz * c)


## Solid box on the ground. A plinth reaches below the lowest corner, so the box never floats.
func _structure(size: Vector3, x: float, z: float, yaw: float, color: Color, floors: int = 0,
		roof: bool = false, rough: float = 0.85) -> void:
	var lo := _footprint_base_y(x, z, size.x * 0.5, size.z * 0.5, yaw)
	var bottom := lo - 0.5
	var top := bottom + size.y
	var height := top - bottom
	var center_y := (bottom + top) * 0.5

	var body := StaticBody3D.new()
	body.position = Vector3(x, center_y, z)
	body.rotation.y = yaw
	var mesh := BoxMesh.new()
	mesh.size = Vector3(size.x, height, size.z)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _mat(color, rough)
	body.add_child(mi)
	var shape := BoxShape3D.new()
	shape.size = mesh.size
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)

	var window_mat := _mat(Color(0.10, 0.13, 0.17), 0.3, 0.2)
	for f in floors:
		for side in [-0.28, 0.28]:
			var win := MeshInstance3D.new()
			var wm := BoxMesh.new()
			wm.size = Vector3(1.1, 1.0, 0.05)
			win.mesh = wm
			win.material_override = window_mat
			win.position = Vector3(side * size.x, lo + 1.5 + float(f) * 3.6 - center_y, size.z * 0.5 + 0.03)
			body.add_child(win)
	_solids.add_child(body)

	if roof:
		_deco_box(Vector3(size.x + 0.6, 0.35, size.z + 0.6), Vector3(x, top + 0.175, z), yaw, COLOR_ROOF)
	_occupied.append(Vector3(x, z, Vector2(size.x, size.z).length() * 0.5 + 0.5))


func _solid_box(size: Vector3, pos: Vector3, yaw: float, color: Color, rough: float = 0.85) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = pos
	body.rotation.y = yaw
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = _mat(color, rough)
	body.add_child(mi)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	body.add_child(cs)
	_solids.add_child(body)
	return body


func _deco_box(size: Vector3, pos: Vector3, yaw: float, color: Color) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = _mat(color, 0.8)
	mi.position = pos
	mi.rotation.y = yaw
	_decor.add_child(mi)


func _cylinder(top_radius: float, bottom_radius: float, height: float) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = top_radius
	m.bottom_radius = bottom_radius
	m.height = height
	m.radial_segments = 6
	return m


func _multimesh(mesh: Mesh, xforms: Array[Transform3D], color: Color) -> void:
	if xforms.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = _mat(color, 0.9)
	_decor.add_child(mmi)


func _mat(color: Color, rough: float, metal: float = 0.0) -> StandardMaterial3D:
	var key := "%s|%.2f|%.2f" % [color.to_html(), rough, metal]
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metal
	_mats[key] = m
	return m
