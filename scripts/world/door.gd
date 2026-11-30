class_name Door
extends Node3D
# Door — one interactive building door (FIX-20, Phase D).
# A real door, not a painted panel: it starts CLOSED and blocks the
# doorway with collision, shows an OPEN prompt when the player is
# near, and rotates around its actual hinge (the left jamb) when the
# player presses Interact. The collision rotates with the panel, so
# the doorway only becomes walkable once the door has swung open.
# Other houses keep their permanently-open visual doors; each building
# has its own clearly configured interaction state, and only the
# buildings given a Door node are enterable this way.
#
# Local space: the hinge pivot sits at the left jamb of the doorway
# (x = -door_w/2, z = wall plane). The panel is a child of the pivot,
# offset +door_w/2, so rotating the pivot swings the panel around the
# jamb. Closed = rotation.y 0 (panel spans the doorway); open =
# rotation.y = open_angle (panel swung inward, ~109 deg).

const DEFAULT_OPEN_ANGLE := -1.9
const DEFAULT_SWING_DURATION := 1.0
const DEFAULT_INTERACTION_RADIUS := 2.5

var open_angle: float = DEFAULT_OPEN_ANGLE
var swing_duration: float = DEFAULT_SWING_DURATION
var interaction_radius: float = DEFAULT_INTERACTION_RADIUS
var is_open: bool = false
var open_amount: float = 0.0

var _target: float = 0.0
var _hinge: Node3D
var _panel: MeshInstance3D

func setup(door_w: float, door_h: float, hinge_pos: Vector3, mat: Material) -> void:
	# The Door node itself sits AT the hinge (the left jamb), so its
	# global position IS the interaction point — the player standing
	# at the door is in range, not 3 m away at the house centre.
	position = hinge_pos
	_hinge = Node3D.new()
	_hinge.name = "DoorHinge"
	add_child(_hinge)
	_panel = MeshInstance3D.new()
	_panel.name = "DoorPanel"
	var bm := BoxMesh.new()
	bm.size = Vector3(door_w, door_h, 0.06)
	_panel.mesh = bm
	_panel.material_override = mat
	_panel.position = Vector3(door_w * 0.5, door_h * 0.5, 0.0)
	_hinge.add_child(_panel)
	# Collision rides the hinge, so it swings with the panel and the
	# doorway is only clear once the door is actually open.
	var body := StaticBody3D.new()
	body.name = "DoorBody"
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(door_w, door_h, 0.06)
	col.shape = shape
	col.position = Vector3(door_w * 0.5, door_h * 0.5, 0.0)
	body.add_child(col)
	_hinge.add_child(body)

func interact() -> void:
	# Flip the settled state at the START of the swing so the prompt
	# updates immediately; the panel catches up over swing_duration.
	is_open = not is_open
	_target = 1.0 if is_open else 0.0

func is_animating() -> bool:
	return not is_equal_approx(open_amount, _target)

func interaction_position() -> Vector3:
	return global_position

func prompt_text() -> String:
	return "CLOSE DOOR  (E)" if is_open else "OPEN DOOR  (E)"

func _process(delta: float) -> void:
	if is_equal_approx(open_amount, _target):
		return
	open_amount = move_toward(open_amount, _target, delta / swing_duration)
	_hinge.rotation.y = open_amount * open_angle
