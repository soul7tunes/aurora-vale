class_name Minimap
extends Control
# Minimap-lite: top-down dot map of the 512 m slice. Draws the lake, road
# loop, player (teal), vehicle (gold) and objective (diamond). No textures.

var main_ref: AuroraMain = null

func _ready() -> void:
	custom_minimum_size = Vector2(150, 150)

func _to_map(p: Vector3) -> Vector2:
	# World (-256..256) -> map (8..142).
	var s := size.x / 512.0
	return Vector2((p.x + 256.0) * s, (p.z + 256.0) * s)

func _draw() -> void:
	var bg := Color(0.07, 0.10, 0.14, 0.78)
	draw_circle(size * 0.5, size.x * 0.5, bg)
	draw_arc(size * 0.5, size.x * 0.5 - 1.0, 0, TAU, 48, Color(0.9, 0.9, 0.9, 0.5), 1.5)
	if main_ref == null:
		return
	# Lake (south strip), clipped to the circle as a circular segment.
	# The old draw_rect stuck out past the circle's lower corners.
	var lake_top: float = (165.0 + 256.0) / 512.0 * size.y
	var c := size * 0.5
	var r := size.x * 0.5
	var dy := lake_top - c.y
	if dy < r and dy > -r:
		var dx := sqrt(r * r - dy * dy)
		var a_right := atan2(dy, dx)
		var a_left := atan2(dy, -dx)
		var seg := PackedVector2Array()
		seg.append(Vector2(c.x - dx, lake_top))
		seg.append(Vector2(c.x + dx, lake_top))
		var steps := 20
		for i in range(1, steps):
			var a := a_right + (a_left - a_right) * float(i) / float(steps)
			seg.append(c + Vector2(cos(a), sin(a)) * r)
		seg.append(Vector2(c.x - dx, lake_top))
		draw_colored_polygon(seg, Color(0.15, 0.45, 0.65, 0.9))
	# Road loop ellipse.
	var centre := _to_map(Vector3(-40, 0, 0))
	var rx := 150.0 / 512.0 * size.x
	var rz := 120.0 / 512.0 * size.y
	draw_arc(centre, rx, 0, TAU, 64, Color(0.85, 0.70, 0.45, 0.9), 3.0)
	# Objective diamond.
	if main_ref.mission.state == "pickup" or main_ref.mission.state == "deliver":
		var op := _to_map(main_ref.mission.objective_pos)
		var diamond := PackedVector2Array([
			op + Vector2(0, -7), op + Vector2(5, 0), op + Vector2(0, 7), op + Vector2(-5, 0)])
		draw_colored_polygon(diamond, Color(1.0, 0.75, 0.2))
	# Vehicle dot (gold square).
	var vp := _to_map(main_ref.vehicle.global_position)
	draw_rect(Rect2(vp - Vector2(3, 3), Vector2(6, 6)), Color(1.0, 0.8, 0.2))
	# Player dot (teal circle) + facing tick.
	var pp := _to_map(main_ref.player.global_position)
	draw_circle(pp, 5.0, Color(0.1, 0.85, 0.8))
	draw_circle(pp, 5.0, Color(1, 1, 1, 0.8))
	draw_circle(pp, 3.0, Color(0.1, 0.85, 0.8))
