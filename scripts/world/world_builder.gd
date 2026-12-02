class_name WorldBuilder
extends Node3D
# Builds the whole M2 slice world procedurally (original geometry + PBR
# StandardMaterial3D, no downloaded meshes — Kenney downloads are 403 on
# this VM, see AssetLicenses.md). Terrain: analytic heightmap ArrayMesh with
# vertex colours + HeightMapShape3D collision (non-uniform scale 4,1,4 so the
# 129x129 grid spans 512 m). Foliage/rocks/grass are MultiMeshInstance3D.

const DoorScript := preload("res://scripts/world/door.gd")

const GRID := 129
const CELL := 4.0

var window_mat: StandardMaterial3D
var lamp_mat: StandardMaterial3D
var beacon: Node3D
var beacon_marker: MeshInstance3D
var shards: Array[Node3D] = []
var lamps: Array[OmniLight3D] = []
# FIX-20: the interactive doors (Phase D). Only buildings given a
# Door node are enterable this way; the rest keep their open doors.
# Untyped Array on purpose: the Door class_name is registered in the
# editor's global class cache, which a headless/CI run may not have
# rebuilt yet — a typed Array[Door] fails to parse there.
var doors: Array = []
var parcel_pos := Vector3(-58.0, 0.0, -14.0)
var dock_pos := Vector3(-40.0, 0.0, 150.0)
var player_spawn := Vector3(-54.0, 0.0, -28.0)
var vehicle_spawn := Vector3(-52.0, 0.0, -28.0)

func build() -> Dictionary:
	_build_materials()
	_build_terrain()
	_build_road()
	_build_bridge()
	_build_water()
	_build_houses()
	_build_foliage()
	_build_lamps_signs_fences()
	_build_beacon()
	_build_shards()
	_build_boundaries()
	# Snap spawn heights to the terrain.
	player_spawn.y = TerrainData.height_at(player_spawn.x, player_spawn.z) + 0.1
	vehicle_spawn.y = TerrainData.height_at(vehicle_spawn.x, vehicle_spawn.z) + 0.6
	parcel_pos.y = TerrainData.height_at(parcel_pos.x, parcel_pos.z) + 0.1
	dock_pos.y = TerrainData.height_at(dock_pos.x, dock_pos.z) + 0.1
	return {
		"beacon": beacon, "beacon_marker": beacon_marker, "shards": shards,
		"parcel_pos": parcel_pos, "dock_pos": dock_pos,
		"player_spawn": player_spawn, "vehicle_spawn": vehicle_spawn,
	}

func _mat(color: Color, rough: float = 0.9, metallic: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metallic
	return m

func _build_materials() -> void:
	window_mat = StandardMaterial3D.new()
	window_mat.albedo_color = Color(1.0, 0.85, 0.5)
	window_mat.emission_enabled = true
	window_mat.emission = Color(1.0, 0.75, 0.35)
	window_mat.emission_energy_multiplier = 0.35
	lamp_mat = StandardMaterial3D.new()
	lamp_mat.albedo_color = Color(1.0, 0.9, 0.6)
	lamp_mat.emission_enabled = true
	lamp_mat.emission = Color(1.0, 0.8, 0.45)
	lamp_mat.emission_energy_multiplier = 0.4

func _build_terrain() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var heights := PackedFloat32Array()
	heights.resize(GRID * GRID)
	for gz in range(GRID):
		for gx in range(GRID):
			var x: float = (float(gx) - (GRID - 1) / 2.0) * CELL
			var z: float = (float(gz) - (GRID - 1) / 2.0) * CELL
			heights[gz * GRID + gx] = TerrainData.height_at(x, z)
	# FIX-22 (Phase E): triangle winding. In Godot 4 the front face
	# of a triangle is CLOCKWISE when viewed from the front, and
	# generate_normals() follows that convention. The previous order
	# (i0,i2,i1) / (i1,i2,i3) is counter-clockwise viewed from above,
	# so every generated normal pointed DOWN (mean Y -0.92, measured
	# 2 Dec 2026): the sun contributed nothing, the terrain was lit
	# only by weak sky ambient (dark), and the beige fog then washed
	# it to pale cream. Reversed order gives up-facing normals.
	for gz in range(GRID - 1):
		for gx in range(GRID - 1):
			var i0 := gz * GRID + gx
			var i1 := i0 + 1
			var i2 := i0 + GRID
			var i3 := i2 + 1
			_add_terrain_tri(st, heights, i0, i1, i2)
			_add_terrain_tri(st, heights, i1, i3, i2)
	st.generate_normals()
	var mesh := st.commit()
	var ground_mat := StandardMaterial3D.new()
	ground_mat.vertex_color_use_as_albedo = true
	ground_mat.roughness = 1.0
	var mi := MeshInstance3D.new()
	mi.name = "Terrain"
	mi.mesh = mesh
	mi.material_override = ground_mat
	add_child(mi)
	# Collision: HeightMapShape3D is 1 unit per cell, so scale X/Z by CELL.
	var body := StaticBody3D.new()
	body.name = "TerrainBody"
	var col := CollisionShape3D.new()
	var shape := HeightMapShape3D.new()
	shape.map_width = GRID
	shape.map_depth = GRID
	shape.map_data = heights
	col.shape = shape
	col.scale = Vector3(CELL, 1.0, CELL)
	body.add_child(col)
	add_child(body)
	print("WORLD_TERRAIN_OK verts=", GRID * GRID, " tris=", (GRID - 1) * (GRID - 1) * 2)

func _terrain_vertex(heights: PackedFloat32Array, i: int) -> Vector3:
	var gx := i % GRID
	var gz := i / GRID
	var x: float = (float(gx) - (GRID - 1) / 2.0) * CELL
	var z: float = (float(gz) - (GRID - 1) / 2.0) * CELL
	return Vector3(x, heights[i], z)

func _add_terrain_tri(st: SurfaceTool, heights: PackedFloat32Array, a: int, b: int, c: int) -> void:
	for i in [a, b, c]:
		var idx: int = i
		var v := _terrain_vertex(heights, idx)
		var slope := 0.0
		# Cheap slope estimate from neighbours for the rock blend.
		var gx: int = idx % GRID
		var gz: int = idx / GRID
		if gx > 0 and gx < GRID - 1 and gz > 0 and gz < GRID - 1:
			var dh: float = absf(heights[idx + 1] - heights[idx - 1]) + absf(heights[idx + GRID] - heights[idx - GRID])
			slope = dh / (CELL * 2.0)
		st.set_color(TerrainData.ground_color(v.x, v.z, v.y, slope))
		st.add_vertex(v)

func _road_point(t: float) -> Vector3:
	var x: float = TerrainData.ROAD_CENTER.x + TerrainData.ROAD_RX * cos(t)
	var z: float = TerrainData.ROAD_CENTER.y + TerrainData.ROAD_RZ * sin(t)
	return Vector3(x, TerrainData.height_at(x, z) + 0.12, z)

func _build_road() -> void:
	var segments := 160
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var road_col := Color(0.40, 0.31, 0.21)
	var edge_col := Color(0.72, 0.64, 0.48)
	var dash_col := Color(0.92, 0.82, 0.45)
	var prev_l := Vector3.ZERO
	var prev_r := Vector3.ZERO
	var prev_el := Vector3.ZERO
	var prev_er := Vector3.ZERO
	for s in range(segments + 1):
		var t: float = TAU * float(s) / float(segments)
		var p := _road_point(t)
		var tangent := Vector3(-sin(t) * TerrainData.ROAD_RX, 0.0, cos(t) * TerrainData.ROAD_RZ).normalized()
		var side := Vector3(-tangent.z, 0.0, tangent.x)
		var l: Vector3 = p - side * 3.75
		var r: Vector3 = p + side * 3.75
		var el: Vector3 = p - side * 4.25
		var er: Vector3 = p + side * 4.25
		if s > 0:
			_add_quad(st, prev_l, prev_r, r, l, road_col)
			_add_quad(st, prev_el, prev_l, l, el, edge_col)
			_add_quad(st, prev_r, prev_er, er, r, edge_col)
			# Centre dashes: one 2 m dash every ~12 m of arc.
			if s % 6 == 0:
				var mid := (prev_l + prev_r + l + r) * 0.25
				var dl: Vector3 = mid - side * 0.18 + tangent * 1.1
				var dr: Vector3 = mid + side * 0.18 + tangent * 1.1
				var dl2: Vector3 = mid - side * 0.18 - tangent * 1.1
				var dr2: Vector3 = mid + side * 0.18 - tangent * 1.1
				_add_quad(st, dl2, dr2, dr, dl, dash_col)
		prev_l = l
		prev_r = r
		prev_el = el
		prev_er = er
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = "Road"
	mi.mesh = st.commit()
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 1.0
	mi.material_override = m
	add_child(mi)

func _add_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color) -> void:
	# FIX-22 (Phase E): same winding fix as the terrain. The previous
	# (a,b,c)+(a,c,d) order is counter-clockwise viewed from above,
	# so generate_normals() gave the road straight-down normals
	# (mean Y -1.0, measured 2 Dec 2026) and the sun never lit it.
	# Reversed order (a,c,b)+(a,d,c) gives up-facing normals.
	st.set_color(col)
	st.add_vertex(a)
	st.set_color(col)
	st.add_vertex(c)
	st.set_color(col)
	st.add_vertex(b)
	st.set_color(col)
	st.add_vertex(a)
	st.set_color(col)
	st.add_vertex(d)
	st.set_color(col)
	st.add_vertex(c)

func _build_bridge() -> void:
	# Wooden bridge where the road crosses the stream (east point of loop).
	var bp := _road_point(0.0)  # t=0 -> east point (110, 0)
	var bridge := Node3D.new()
	bridge.name = "Bridge"
	bridge.position = Vector3(bp.x, bp.y + 0.05, bp.z)
	add_child(bridge)
	var wood := _mat(Color(0.55, 0.38, 0.20), 0.95)
	var wood_dark := _mat(Color(0.38, 0.26, 0.14), 0.95)
	# 6 planks across the road direction (road runs N-S here, planks E-W).
	for i in range(6):
		var plank := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(1.6, 0.14, 8.6)
		plank.mesh = bm
		plank.material_override = wood if i % 2 == 0 else wood_dark
		plank.position = Vector3(0.0, 0.0, -4.0 + float(i) * 1.6)
		bridge.add_child(plank)
	# Rails on both sides.
	for side in [-4.5, 4.5]:
		for pz in [-4.4, 0.0, 4.4]:
			var post := MeshInstance3D.new()
			var pm := BoxMesh.new()
			pm.size = Vector3(0.18, 1.1, 0.18)
			post.mesh = pm
			post.material_override = wood_dark
			post.position = Vector3(side, 0.6, pz)
			bridge.add_child(post)
		var rail := MeshInstance3D.new()
		var rm := BoxMesh.new()
		rm.size = Vector3(0.14, 0.14, 9.4)
		rail.mesh = rm
		rail.material_override = wood_dark
		rail.position = Vector3(side, 1.05, 0.0)
		bridge.add_child(rail)

func _build_water() -> void:
	# Lake plane (south edge) + stream strip.
	var water_mat := StandardMaterial3D.new()
	water_mat.albedo_color = Color(0.15, 0.45, 0.65, 0.85)
	water_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	water_mat.roughness = 0.15
	water_mat.metallic = 0.25
	var lake := MeshInstance3D.new()
	lake.name = "Lake"
	var lm := PlaneMesh.new()
	lm.size = Vector2(520.0, 110.0)
	lake.mesh = lm
	lake.material_override = water_mat
	lake.position = Vector3(0.0, 0.3, 205.0)
	add_child(lake)
	var stream := MeshInstance3D.new()
	stream.name = "Stream"
	var sm := PlaneMesh.new()
	sm.size = Vector2(7.0, 300.0)
	stream.mesh = sm
	stream.material_override = water_mat
	# Stream runs from (130,-100) to (70,200): centre (100,50), angle.
	stream.position = Vector3(100.0, 2.1, 50.0)
	stream.rotation.y = atan2(60.0, 300.0)
	add_child(stream)

func _gable_roof(width: float, depth: float, height: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hw := width / 2.0
	var hd := depth / 2.0
	var eave := 0.4
	# Two sloped quads + two gable triangles.
	var a := Vector3(-hw - eave, 0.0, -hd - eave)
	var b := Vector3(hw + eave, 0.0, -hd - eave)
	var c := Vector3(hw + eave, 0.0, hd + eave)
	var d := Vector3(-hw - eave, 0.0, hd + eave)
	var ridge_l := Vector3(-hw - eave, height, 0.0)
	var ridge_r := Vector3(hw + eave, height, 0.0)
	# South slope (a-b-ridge), north slope (d-c-ridge), gables.
	_add_tri(st, a, b, ridge_r)
	_add_tri(st, a, ridge_r, ridge_l)
	_add_tri(st, d, ridge_r, c)
	_add_tri(st, d, ridge_l, ridge_r)
	_add_tri(st, Vector3(-hw, 0.0, -hd), Vector3(-hw, 0.0, hd), Vector3(-hw, height, 0.0))
	_add_tri(st, Vector3(hw, 0.0, -hd), Vector3(hw, height, 0.0), Vector3(hw, 0.0, hd))
	st.generate_normals()
	return st.commit()

func _add_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)

# One wall segment: a thin box, visual + matching collision.
# Used so houses are hollow with a real door opening (FIX-15).
func _add_wall_box(house: Node3D, body: StaticBody3D, size: Vector3, pos: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	house.add_child(mi)
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	col.position = pos
	body.add_child(col)

func _make_house(pos: Vector3, rot_y: float, wall_col: Color, roof_col: Color, w: float = 7.0, d: float = 5.5, with_door: bool = false) -> Node3D:
	var house := Node3D.new()
	house.position = pos
	house.rotation.y = rot_y
	var gy: float = TerrainData.height_at(pos.x, pos.z)
	house.position.y = gy
	var wall_mat := _mat(wall_col, 0.9)
	var body := StaticBody3D.new()
	house.add_child(body)
	# FIX-15 (scale pass): houses are HOLLOW with a REAL door opening,
	# so the 1.8 m character (0.7 m wide) can walk in and out. Walls
	# are 0.2 m thick; the door is 1.1 m wide x 2.1 m high (0.4 m width
	# and 0.3 m head clearance for the character). The south wall has
	# the opening; the other three walls are solid. The old solid
	# 7x3x5.5 collision box made the door a painted-on panel.
	var t := 0.2
	var door_w := 1.1
	var door_h := 2.1
	# North wall (full).
	_add_wall_box(house, body, Vector3(w, 3.0, t), Vector3(0, 1.5, -d / 2.0 + t / 2.0), wall_mat)
	# South wall: left + right segments + lintel above the door.
	var seg_w := w / 2.0 - door_w / 2.0
	var seg_cx := (w / 2.0 + door_w / 2.0) / 2.0
	_add_wall_box(house, body, Vector3(seg_w, 3.0, t), Vector3(-seg_cx, 1.5, d / 2.0 - t / 2.0), wall_mat)
	_add_wall_box(house, body, Vector3(seg_w, 3.0, t), Vector3(seg_cx, 1.5, d / 2.0 - t / 2.0), wall_mat)
	_add_wall_box(house, body, Vector3(door_w, 3.0 - door_h, t), Vector3(0, door_h + (3.0 - door_h) / 2.0, d / 2.0 - t / 2.0), wall_mat)
	# East / west walls (fit between north and south walls).
	_add_wall_box(house, body, Vector3(t, 3.0, d - 2.0 * t), Vector3(w / 2.0 - t / 2.0, 1.5, 0), wall_mat)
	_add_wall_box(house, body, Vector3(t, 3.0, d - 2.0 * t), Vector3(-w / 2.0 + t / 2.0, 1.5, 0), wall_mat)
	var roof := MeshInstance3D.new()
	roof.mesh = _gable_roof(w, d, 2.2)
	roof.material_override = _mat(roof_col, 0.85)
	roof.position.y = 3.0
	house.add_child(roof)
	# FIX-20 (Phase D): one test building gets a REAL interactive door.
	# It starts CLOSED (blocks the doorway with collision) and opens
	# around its hinge when the player presses Interact. The other
	# houses keep the old visual-only door, swung open against the
	# left jamb, so their doorways stay walkable.
	if with_door:
		var door_node := DoorScript.new()
		door_node.name = "Door"
		door_node.setup(door_w, door_h, Vector3(-door_w / 2.0, 0.0, d / 2.0 - t / 2.0), _mat(Color(0.35, 0.22, 0.12), 0.9))
		house.add_child(door_node)
		doors.append(door_node)
	else:
		# Door panel, swung open inward against the left jamb (visual only,
		# no collision — it never blocks the doorway).
		var door := MeshInstance3D.new()
		var dm := BoxMesh.new()
		dm.size = Vector3(door_w, door_h, 0.06)
		door.mesh = dm
		door.material_override = _mat(Color(0.35, 0.22, 0.12), 0.9)
		door.position = Vector3(-door_w / 2.0, door_h / 2.0, d / 2.0 - t - door_w / 2.0)
		door.rotation.y = PI / 2.0
		house.add_child(door)
	# Windows: emissive, brighten at night via shared window_mat.
	# Sill at 1.25 m — the 1.28 m jump just clears it (see SCALE.md).
	for wx in [-(w / 2.0 - 1.3), w / 2.0 - 1.3]:
		for wz in [-1.0, 1.0]:
			var win := MeshInstance3D.new()
			var wmesh := BoxMesh.new()
			wmesh.size = Vector3(0.9, 0.9, 0.1)
			win.mesh = wmesh
			win.material_override = window_mat
			# Place on front/back faces: z = +/-d/2.
			win.position = Vector3(wx, 1.7, (d / 2.0 + 0.03) * signf(wz))
			house.add_child(win)
	# Chimney.
	var chim := MeshInstance3D.new()
	var cm := BoxMesh.new()
	cm.size = Vector3(0.7, 1.6, 0.7)
	chim.mesh = cm
	chim.material_override = _mat(Color(0.55, 0.50, 0.46), 0.95)
	chim.position = Vector3(w / 2.0 - 1.0, 3.9, -d / 4.0)
	house.add_child(chim)
	return house

func _build_houses() -> void:
	var specs: Array = [
		[Vector3(-78.0, 0, -38.0), 0.4, Color(0.93, 0.85, 0.70), Color(0.72, 0.32, 0.20)],
		[Vector3(-62.0, 0, -46.0), -0.3, Color(0.88, 0.80, 0.62), Color(0.35, 0.42, 0.30)],
		[Vector3(-84.0, 0, -16.0), 1.2, Color(0.90, 0.78, 0.60), Color(0.55, 0.25, 0.22)],
		# FIX-15: this house was at (-56,-14), rot 2.6 — its rotated
		# footprint reached (-57.6,-18.2), overlapping the depot door
		# approach AND the parcel at (-58,-14). The player walking to
		# the depot door was wedged against its wall. Moved 8 m east
		# to (-48,-14): 11.7 m from the depot centre (half-diagonals
		# sum 7.8 m), 10 m from the parcel, still on the village pad.
		# FIX-20: this is the ONE test building with a real
		# interactive door (Phase D) — closed by default, opens on
		# its hinge with the Interact key.
		[Vector3(-48.0, 0, -14.0), 2.6, Color(0.85, 0.72, 0.55), Color(0.30, 0.35, 0.45), true],
	]
	for s in specs:
		var h := _make_house(s[0], s[1], s[2], s[3], 7.0, 5.5, bool(s[4]) if s.size() > 4 else false)
		h.name = "House"
		add_child(h)
	# Depot shed (parcel pickup point) + crate.
	var depot := _make_house(Vector3(-58.0, 0, -20.0), 0.0, Color(0.70, 0.55, 0.38), Color(0.45, 0.35, 0.25), 5.0, 4.5)
	depot.name = "Depot"
	add_child(depot)
	var crate := MeshInstance3D.new()
	var cm := BoxMesh.new()
	cm.size = Vector3(1.0, 1.0, 1.0)
	crate.mesh = cm
	crate.material_override = _mat(Color(0.72, 0.52, 0.28), 0.9)
	crate.position = Vector3(parcel_pos.x, TerrainData.height_at(parcel_pos.x, parcel_pos.z) + 0.5, parcel_pos.z)
	crate.rotation.y = 0.5
	crate.name = "ParcelCrate"
	add_child(crate)
	var label := Label3D.new()
	label.text = "PARCEL"
	label.font_size = 64
	label.position = crate.position + Vector3(0.0, 1.4, 0.0)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	add_child(label)

func _multimesh(mesh: Mesh, mat: Material, transforms: Array[Transform3D], node_name: String) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = transforms.size()
	for i in range(transforms.size()):
		mm.set_instance_transform(i, transforms[i])
	var inst := MultiMeshInstance3D.new()
	inst.name = node_name
	inst.multimesh = mm
	inst.material_override = mat
	add_child(inst)
	return inst

func _build_foliage() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 12345
	# Trees: pines on the east + north hills, clear of road/village/lake.
	var trunk_t: Array[Transform3D] = []
	var canopy_t: Array[Transform3D] = []
	var tries := 0
	while trunk_t.size() < 130 and tries < 3000:
		tries += 1
		var x: float = rng.randf_range(-240.0, 240.0)
		var z: float = rng.randf_range(-240.0, 150.0)
		var p := Vector2(x, z)
		if p.distance_to(TerrainData.VILLAGE_POS) < 70.0:
			continue
		if TerrainData.road_distance(x, z) < 9.0:
			continue
		if z > TerrainData.LAKE_Z - 10.0:
			continue
		if TerrainData.stream_distance(x, z) < 6.0:
			continue
		var h: float = TerrainData.height_at(x, z)
		var s: float = rng.randf_range(0.8, 1.5)
		var rot := Basis(Vector3.UP, rng.randf() * TAU)
		trunk_t.append(Transform3D(rot.scaled(Vector3(s, s, s)), Vector3(x, h + 1.0 * s, z)))
		canopy_t.append(Transform3D(rot.scaled(Vector3(s, s, s)), Vector3(x, h + 3.4 * s, z)))
	var trunk_mesh := CylinderMesh.new()
	trunk_mesh.top_radius = 0.18
	trunk_mesh.bottom_radius = 0.3
	trunk_mesh.height = 2.2
	_multimesh(trunk_mesh, _mat(Color(0.36, 0.24, 0.14), 1.0), trunk_t, "TreeTrunks")
	var canopy_mesh := CylinderMesh.new()
	canopy_mesh.top_radius = 0.12
	canopy_mesh.bottom_radius = 1.9
	canopy_mesh.height = 4.2
	_multimesh(canopy_mesh, _mat(Color(0.16, 0.42, 0.18), 0.95), canopy_t, "TreeCanopies")
	# Rocks near the rim and hills.
	var rock_t: Array[Transform3D] = []
	var rock_radii: Array[float] = []
	tries = 0
	while rock_t.size() < 70 and tries < 2000:
		tries += 1
		var x: float = rng.randf_range(-245.0, 245.0)
		var z: float = rng.randf_range(-245.0, 160.0)
		if TerrainData.road_distance(x, z) < 8.0:
			continue
		if Vector2(x, z).distance_to(TerrainData.VILLAGE_POS) < 60.0:
			continue
		var h: float = TerrainData.height_at(x, z)
		var s := Vector3(rng.randf_range(0.5, 1.6), rng.randf_range(0.4, 1.0), rng.randf_range(0.5, 1.6))
		var rot := Basis(Vector3.UP, rng.randf() * TAU).scaled(s)
		rock_t.append(Transform3D(rot, Vector3(x, h + 0.2, z)))
		# FIX-22: the collider radius is the rock's widest extent.
		rock_radii.append(maxf(s.x, maxf(s.y, s.z)))
	var rock_mesh := SphereMesh.new()
	rock_mesh.radius = 1.0
	rock_mesh.height = 2.0
	rock_mesh.radial_segments = 8
	rock_mesh.rings = 4
	_multimesh(rock_mesh, _mat(Color(0.48, 0.47, 0.45), 1.0), rock_t, "Rocks")
	# Grass tufts near the village and road.
	var grass_t: Array[Transform3D] = []
	tries = 0
	while grass_t.size() < 450 and tries < 4000:
		tries += 1
		var x: float = rng.randf_range(-200.0, 200.0)
		var z: float = rng.randf_range(-200.0, 150.0)
		var rd: float = TerrainData.road_distance(x, z)
		if rd < 5.5:
			continue
		if Vector2(x, z).distance_to(TerrainData.VILLAGE_POS) > 130.0 and rd > 12.0:
			continue
		if z > TerrainData.LAKE_Z - 5.0:
			continue
		var h: float = TerrainData.height_at(x, z)
		var s: float = rng.randf_range(0.6, 1.3)
		grass_t.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s, s)), Vector3(x, h + 0.25 * s, z)))
	var grass_mesh := CylinderMesh.new()
	grass_mesh.top_radius = 0.05
	grass_mesh.bottom_radius = 0.35
	grass_mesh.height = 0.6
	_multimesh(grass_mesh, _mat(Color(0.45, 0.62, 0.25), 1.0), grass_t, "Grass")
	# FIX-22: collision for major trees + large rocks (audit B2).
	# ONE StaticBody3D with a shape per trunk/rock — grouped
	# geometry, not one physics body per object (200 shapes in one
	# static body is cheap: static shapes never pair with each
	# other). Grass stays non-collidable by design — decorative,
	# 450 tufts, no gameplay value in blocking it. Trees are kept
	# >= 9 m and rocks >= 8 m from the road, so the colliders never
	# block the road itself.
	var foliage_body := StaticBody3D.new()
	foliage_body.name = "FoliageCollision"
	for t in trunk_t:
		var col := CollisionShape3D.new()
		var cyl := CylinderShape3D.new()
		cyl.radius = 0.35
		cyl.height = 2.2
		col.shape = cyl
		col.transform = t
		foliage_body.add_child(col)
	for i in range(rock_t.size()):
		var rcol := CollisionShape3D.new()
		var sph := SphereShape3D.new()
		sph.radius = rock_radii[i]
		rcol.shape = sph
		# A sphere needs no rotation; identity basis avoids any
		# non-uniform-scale issue from the visual transform.
		rcol.transform = Transform3D(Basis(), rock_t[i].origin)
		foliage_body.add_child(rcol)
	add_child(foliage_body)

func _make_lamp(pos: Vector3, with_light: bool) -> void:
	var lamp := Node3D.new()
	lamp.position = Vector3(pos.x, TerrainData.height_at(pos.x, pos.z), pos.z)
	var pole := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = 0.07
	pm.bottom_radius = 0.1
	pm.height = 3.4
	pole.mesh = pm
	pole.material_override = _mat(Color(0.15, 0.15, 0.17), 0.6, 0.6)
	pole.position.y = 1.7
	lamp.add_child(pole)
	var globe := MeshInstance3D.new()
	var gm := SphereMesh.new()
	gm.radius = 0.28
	gm.height = 0.56
	globe.mesh = gm
	globe.material_override = lamp_mat
	globe.position.y = 3.5
	lamp.add_child(globe)
	if with_light:
		var light := OmniLight3D.new()
		light.position.y = 3.4
		light.light_color = Color(1.0, 0.8, 0.5)
		light.light_energy = 0.0
		light.omni_range = 14.0
		light.omni_attenuation = 1.2
		lamp.add_child(light)
		lamps.append(light)
	add_child(lamp)

func _build_lamps_signs_fences() -> void:
	_make_lamp(Vector3(-70.0, 0, -30.0), true)   # village square
	_make_lamp(Vector3(-58.0, 0, -14.0), true)   # depot
	_make_lamp(Vector3(-40.0, 0, 146.0), true)   # dock
	_make_lamp(Vector3(-84.0, 0, -30.0), false)
	_make_lamp(Vector3(20.0, 0, 60.0), false)
	_make_lamp(Vector3(-120.0, 0, 40.0), false)
	# Signposts with readable Label3D text.
	_add_sign(Vector3(-52.0, 0, -34.0), "LAKESIDE  ->\nDOCK 300 m")
	_add_sign(Vector3(104.0, 0, 6.0), "BRIDGE\nVALE ROAD")
	# Fence run along the village green.
	var fence_mat := _mat(Color(0.55, 0.40, 0.22), 0.95)
	for i in range(9):
		var post := MeshInstance3D.new()
		var pm := BoxMesh.new()
		pm.size = Vector3(0.16, 1.1, 0.16)
		post.mesh = pm
		post.material_override = fence_mat
		var fx: float = -95.0 + float(i) * 3.0
		post.position = Vector3(fx, TerrainData.height_at(fx, -8.0) + 0.55, -8.0)
		add_child(post)
	for rail_y in [0.5, 0.95]:
		var rail := MeshInstance3D.new()
		var rm := BoxMesh.new()
		rm.size = Vector3(25.0, 0.1, 0.08)
		rail.mesh = rm
		rail.material_override = fence_mat
		rail.position = Vector3(-83.0, TerrainData.height_at(-83.0, -8.0) + rail_y, -8.0)
		add_child(rail)

func _add_sign(pos: Vector3, text: String) -> void:
	var sign := Node3D.new()
	sign.position = Vector3(pos.x, TerrainData.height_at(pos.x, pos.z), pos.z)
	var post := MeshInstance3D.new()
	var pm := BoxMesh.new()
	pm.size = Vector3(0.14, 2.2, 0.14)
	post.mesh = pm
	post.material_override = _mat(Color(0.4, 0.28, 0.16), 0.95)
	post.position.y = 1.1
	sign.add_child(post)
	var board := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(2.2, 0.9, 0.08)
	board.mesh = bm
	board.material_override = _mat(Color(0.92, 0.85, 0.66), 0.9)
	board.position.y = 2.1
	sign.add_child(board)
	var label := Label3D.new()
	label.text = text
	label.font_size = 48
	label.position = Vector3(0.0, 2.1, 0.08)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	sign.add_child(label)
	add_child(sign)

func _build_beacon() -> void:
	beacon = Node3D.new()
	beacon.name = "ObjectiveBeacon"
	beacon.position = dock_pos
	var column := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.9
	cm.bottom_radius = 0.9
	cm.height = 30.0
	column.mesh = cm
	var cmat := StandardMaterial3D.new()
	cmat.albedo_color = Color(1.0, 0.75, 0.2, 0.25)
	cmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	cmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cmat.no_depth_test = false
	column.material_override = cmat
	column.position.y = 15.0
	beacon.add_child(column)
	beacon_marker = MeshInstance3D.new()
	var mm := SphereMesh.new()
	mm.radius = 0.6
	mm.height = 1.2
	beacon_marker.mesh = mm
	var mmat := StandardMaterial3D.new()
	mmat.albedo_color = Color(1.0, 0.8, 0.2)
	mmat.emission_enabled = true
	mmat.emission = Color(1.0, 0.7, 0.15)
	mmat.emission_energy_multiplier = 2.0
	beacon_marker.material_override = mmat
	beacon_marker.position.y = 4.0
	beacon.add_child(beacon_marker)
	add_child(beacon)

func _build_shards() -> void:
	var shard_positions: Array[Vector3] = [
		Vector3(-120.0, 0, -80.0),
		Vector3(60.0, 0, -60.0),
		Vector3(-10.0, 0, 120.0),
	]
	for i in range(shard_positions.size()):
		var p: Vector3 = shard_positions[i]
		var shard := Node3D.new()
		shard.position = Vector3(p.x, TerrainData.height_at(p.x, p.z) + 1.2, p.z)
		var gem := MeshInstance3D.new()
		var gm := SphereMesh.new()
		gm.radius = 0.45
		gm.height = 0.9
		gem.mesh = gm
		gem.scale = Vector3(0.7, 1.6, 0.7)
		var gmat := StandardMaterial3D.new()
		gmat.albedo_color = Color(0.3, 0.95, 0.9)
		gmat.emission_enabled = true
		gmat.emission = Color(0.2, 0.9, 0.85)
		gmat.emission_energy_multiplier = 2.5
		gem.material_override = gmat
		shard.add_child(gem)
		shard.set_meta("collected", false)
		# FIX-22: stable persistent id — the save file records which
		# exact shards were collected, not just how many.
		shard.set_meta("shard_id", "shard_%d" % i)
		shards.append(shard)
		add_child(shard)

func _build_boundaries() -> void:
	# Invisible walls at the slice edge so the player/vehicle stay in the
	# 512 m valley; the rim mountains are the visible fiction for them.
	var body := StaticBody3D.new()
	body.name = "Boundaries"
	for i in range(4):
		var col := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = Vector3(520.0, 60.0, 4.0)
		col.shape = shape
		match i:
			0:
				col.position = Vector3(0, 10, -258)
			1:
				col.position = Vector3(0, 10, 258)
			2:
				col.position = Vector3(-258, 10, 0)
				col.rotation.y = PI / 2.0
			3:
				col.position = Vector3(258, 10, 0)
				col.rotation.y = PI / 2.0
		body.add_child(col)
	add_child(body)
