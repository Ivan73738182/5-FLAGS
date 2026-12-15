class_name PoseLibrary
extends RefCounted
## Procedural poses for the soldier rig (tools/rig_tool.py).
## Angles are Euler radians added on top of the rest pose, one entry per bone name.
## Soldier axes: forward = +X, up = +Y, lateral = Z (right side = +Z).
##   forward swing of a leg or arm = +Z, forward lean of the spine = -Z, knee bend = -Z.
## Key "_hips" is a position offset for the Hips bone.

const FINGERS := ["Thumb", "Index", "Middle", "Ring", "Pinky"]


static func quat(e: Vector3) -> Quaternion:
	return Quaternion(Vector3.UP, e.y) * Quaternion(Vector3.RIGHT, e.x) * Quaternion(Vector3.BACK, e.z)


static func pose_for(state: String, ph: float) -> Dictionary:
	var p := {}
	var t := ph * TAU
	match state:
		"walk":
			_locomotion(p, t, 0.32, 0.55, 0.16, 0.012)
		"run":
			_locomotion(p, t, 0.55, 0.9, 0.26, 0.02)
		"sprint":
			_locomotion(p, t, 0.75, 1.2, 0.38, 0.03)
		"crouch":
			_crouch(p, 0.0)
		"crouch_walk":
			_crouch(p, 0.22 * sin(t))
		"prone":
			_prone(p, 0.0)
		"prone_crawl":
			_prone(p, sin(t))
		"jump":
			_hold(p)
			_set_both(p, "UpperLeg", Vector3(0.0, 0.0, 0.5))
			_set_both(p, "LowerLeg", Vector3(0.0, 0.0, -0.9))
		"land":
			_crouch(p, 0.0)
			p["_hips"] = Vector3(0.0, -0.12 * (1.0 - ph), 0.0)
		"turn_left":
			_turn(p, ph, 1.0)
		"turn_right":
			_turn(p, ph, -1.0)
		"hit":
			_hold(p)
			var a := sin(PI * ph)
			_add(p, "Spine", Vector3(0.0, 0.0, 0.25 * a))
			_add(p, "Head", Vector3(0.0, 0.2 * a, 0.15 * a))
		"victory":
			p["LeftUpperArm"] = Vector3(2.9, 0.0, 0.0)
			p["RightUpperArm"] = Vector3(2.9, 0.0, 0.0)
			_hold_fingers(p, 0.2)
			p["_hips"] = Vector3(0.0, 0.02 * absf(sin(t)), 0.0)
		"defeat":
			_hold(p)
			p["LeftUpperArm"] = Vector3(0.0, 0.0, 0.25)
			p["RightUpperArm"] = Vector3(0.0, 0.0, 0.25)
			_add(p, "Spine", Vector3(0.0, 0.0, -0.5 * ph))
			_add(p, "Head", Vector3(0.0, 0.0, -0.4 * ph))
			_set_both(p, "LowerLeg", Vector3(0.0, 0.0, -0.4 * ph))
		_:
			_hold(p)
			_add(p, "Spine", Vector3(0.0, 0.0, 0.02 * sin(t)))
			p["_hips"] = Vector3(0.0, 0.008 * sin(t), 0.0)
	return p


## Rifle hold: both upper arms forward, elbows bent, fingers curled.
static func _hold(p: Dictionary) -> void:
	p["LeftUpperArm"] = Vector3(0.0, 0.0, 1.0)
	p["RightUpperArm"] = Vector3(0.0, 0.0, 1.0)
	p["LeftLowerArm"] = Vector3(0.0, 0.0, -0.55)
	p["RightLowerArm"] = Vector3(0.0, 0.0, -0.55)
	_hold_fingers(p, 0.7)


static func _hold_fingers(p: Dictionary, curl: float) -> void:
	for side in ["Left", "Right"]:
		var s := -1.0 if side == "Left" else 1.0
		for f in FINGERS:
			for k in [1, 2, 3]:
				p["%s%s_%d" % [side, f, k]] = Vector3(curl * s, 0.0, 0.0)


static func _locomotion(p: Dictionary, t: float, leg: float, knee: float, arm: float, bob: float) -> void:
	_hold(p)
	for side in ["Left", "Right"]:
		var phase := 0.0 if side == "Left" else PI
		var sw := sin(t + phase)
		_add(p, side + "UpperLeg", Vector3(0.0, 0.0, leg * sw))
		_add(p, side + "LowerLeg", Vector3(0.0, 0.0, -knee * (0.5 - 0.5 * cos(t + phase))))
		_add(p, side + "UpperArm", Vector3(0.0, 0.0, -arm * sw))
	_add(p, "Spine", Vector3(0.0, 0.0, -0.05 - leg * 0.08))
	p["_hips"] = Vector3(0.0, bob * (0.5 + 0.5 * cos(2.0 * t)), 0.0)


static func _crouch(p: Dictionary, stride: float) -> void:
	_hold(p)
	for side in ["Left", "Right"]:
		var sw := stride if side == "Right" else -stride
		_add(p, side + "UpperLeg", Vector3(0.0, 0.0, 0.95 + sw))
		_add(p, side + "LowerLeg", Vector3(0.0, 0.0, -1.55 + 0.5 * sw))
	_add(p, "Spine", Vector3(0.0, 0.0, -0.35))
	_add(p, "Head", Vector3(0.0, 0.0, 0.35))
	p["_hips"] = Vector3(0.0, -0.22, 0.0)


## Lying on the belly: the whole chain turned -90 degrees about Z, head forward.
static func _prone(p: Dictionary, reach: float) -> void:
	_add(p, "Hips", Vector3(0.0, 0.0, -PI * 0.5))
	p["_hips"] = Vector3(0.0, 0.12, 0.0)
	for side in ["Left", "Right"]:
		var sw := reach if side == "Right" else -reach
		p[side + "UpperArm"] = Vector3(0.0, 0.0, PI - 0.45 + 0.25 * sw)
		p[side + "LowerArm"] = Vector3(0.0, 0.0, -0.7 + 0.2 * sw)
		_add(p, side + "UpperLeg", Vector3(0.0, 0.0, 0.25 * sw))
	_add(p, "Head", Vector3(0.0, 0.0, -0.25))
	_hold_fingers(p, 0.7)


static func _turn(p: Dictionary, ph: float, direction: float) -> void:
	_hold(p)
	var a := sin(PI * ph) * 0.3 * direction
	_add(p, "Spine", Vector3(0.0, a, 0.0))
	_add(p, "Hips", Vector3(0.0, a * 0.5, 0.0))


static func _set_both(p: Dictionary, part: String, value: Vector3) -> void:
	p["Left" + part] = value
	p["Right" + part] = value


static func _add(p: Dictionary, bone: String, delta: Vector3) -> void:
	var current: Vector3 = p.get(bone, Vector3.ZERO)
	p[bone] = current + delta
