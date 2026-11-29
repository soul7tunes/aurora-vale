class_name TerrainData
extends RefCounted
# Single source of truth for slice terrain heights. The world mesh, collision,
# road, houses, trees and spawns all sample this function, so nothing ever
# floats or sinks. 512 m x 512 m valley, centre (0,0).
# Layout: village pad west (-70,-30), lake along the south edge (z > 165),
# road loop ellipse centre (-40, 0) rx 150 rz 120, hills rising to the rim.

const SIZE := 512.0
const HALF := 256.0
const VILLAGE_POS := Vector2(-70.0, -30.0)
const LAKE_Z := 165.0
const ROAD_CENTER := Vector2(-40.0, 0.0)
const ROAD_RX := 150.0
const ROAD_RZ := 120.0

static func _smooth(a: float, b: float, x: float) -> float:
	var t := clampf((x - a) / (b - a), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)

static func road_distance(x: float, z: float) -> float:
	# Approximate distance to the road-loop ellipse (radial, in metres).
	var dx := (x - ROAD_CENTER.x) / ROAD_RX
	var dz := (z - ROAD_CENTER.y) / ROAD_RZ
	var r := sqrt(dx * dx + dz * dz)
	var px := ROAD_CENTER.x + dx / maxf(r, 0.0001) * ROAD_RX
	var pz := ROAD_CENTER.y + dz / maxf(r, 0.0001) * ROAD_RZ
	return Vector2(x - px, z - pz).length()

static func _seg_dist(x: float, z: float, ax: float, az: float, bx: float, bz: float) -> float:
	var abx: float = bx - ax
	var abz: float = bz - az
	var t: float = clampf(((x - ax) * abx + (z - az) * abz) / (abx * abx + abz * abz), 0.0, 1.0)
	var px: float = ax + abx * t
	var pz: float = az + abz * t
	return Vector2(x - px, z - pz).length()

static func stream_distance(x: float, z: float) -> float:
	# Stream runs from the north-east hills down to the lake, crossing the
	# road loop at its east point (110, 0) where the wooden bridge stands.
	return _seg_dist(x, z, 130.0, -100.0, 70.0, 200.0)

static func height_at(x: float, z: float) -> float:
	# Rim mountains: rise steeply outside 70% of the half-size.
	var edge: float = maxf(absf(x), absf(z)) / HALF
	var rim: float = _smooth(0.62, 1.0, edge)
	rim = rim * rim * 52.0
	# Rolling hills.
	var hills: float = 5.0 * sin(x * 0.03) * cos(z * 0.027)
	hills += 2.5 * sin(x * 0.11 + 1.7) * sin(z * 0.09 + 0.6)
	hills += 1.2 * sin(x * 0.23 + 4.0) * cos(z * 0.19 + 2.0)
	var h: float = 3.0 + hills + rim
	# Stream channel carved toward the lake (suppressed under the road so
	# the bridge deck stays level; the banks show on either side).
	var sd: float = stream_distance(x, z)
	var carve: float = 1.8 * (1.0 - _smooth(0.0, 5.0, sd)) * _smooth(4.0, 10.0, road_distance(x, z))
	h -= carve
	# Flatten the village pad toward y = 3.2.
	var vd: float = Vector2(x, z).distance_to(VILLAGE_POS)
	var vf: float = 1.0 - _smooth(35.0, 75.0, vd)
	h = lerpf(h, 3.2, vf)
	# Flatten the road corridor toward y = 3.4.
	var rd: float = road_distance(x, z)
	var rf: float = 1.0 - _smooth(4.0, 16.0, rd)
	h = lerpf(h, 3.4, rf)
	# Lake basin: drop below the water plane (y = 0.3) south of LAKE_Z.
	var lf: float = _smooth(LAKE_Z, LAKE_Z + 35.0, z)
	h = lerpf(h, -2.5, lf)
	# Keep the lake shore gentle near the delivery dock.
	var dock_d: float = Vector2(x, z).distance_to(Vector2(-40.0, 150.0))
	var df: float = 1.0 - _smooth(8.0, 30.0, dock_d)
	h = lerpf(h, 1.2, df)
	return h

static func ground_color(x: float, z: float, h: float, slope: float) -> Color:
	var grass := Color(0.15, 0.40, 0.12)
	var grass_dry := Color(0.32, 0.38, 0.14)
	var dirt := Color(0.38, 0.27, 0.16)
	var rock := Color(0.45, 0.44, 0.42)
	var sand := Color(0.78, 0.70, 0.50)
	var n: float = 0.5 + 0.5 * sin(x * 0.35 + z * 0.21) * sin(z * 0.31 - x * 0.13)
	var c: Color = grass.lerp(grass_dry, n * 0.35)
	var rd: float = road_distance(x, z)
	if rd < 7.0:
		c = c.lerp(dirt, 1.0 - _smooth(3.5, 7.0, rd))
	if h < 1.6:
		c = c.lerp(sand, _smooth(1.6, 0.4, h))
	if slope > 0.55 or h > 26.0:
		c = c.lerp(rock, clampf((slope - 0.55) * 2.0 + _smooth(26.0, 40.0, h), 0.0, 1.0))
	return c
