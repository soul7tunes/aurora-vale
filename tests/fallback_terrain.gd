extends Node3D
# Built-in terrain fallback: heightmap function -> ArrayMesh + HeightMapShape3D collision. No plugin.
func _ready():
	var size := 64
	var scale := 8.0
	var heights := PackedFloat32Array()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var h := func(x: int, z: int) -> float:
		return 6.0 * sin(x * 0.12) * cos(z * 0.1) + 2.0 * sin(x * 0.31 + z * 0.17)
	for z in range(size):
		for x in range(size):
			heights.append(h.call(x, z))
	for z in range(size - 1):
		for x in range(size - 1):
			var i0 := z * size + x
			var i1 := i0 + 1
			var i2 := i0 + size
			var i3 := i2 + 1
			var v := func(i: int) -> Vector3:
				var gx := i % size
				var gz := i / size
				return Vector3((gx - size / 2) * scale, heights[i], (gz - size / 2) * scale)
			st.add_vertex(v.call(i0)); st.add_vertex(v.call(i2)); st.add_vertex(v.call(i1))
			st.add_vertex(v.call(i1)); st.add_vertex(v.call(i2)); st.add_vertex(v.call(i3))
	st.generate_normals()
	var mesh := st.commit()
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	add_child(mi)
	var body := StaticBody3D.new()
	var col := CollisionShape3D.new()
	var shape := HeightMapShape3D.new()
	shape.map_width = size
	shape.map_depth = size
	shape.map_data = heights
	col.shape = shape
	body.add_child(col)
	add_child(body)
	print("FALLBACK_TERRAIN_OK verts=", size * size, " tris=", (size - 1) * (size - 1) * 2)
