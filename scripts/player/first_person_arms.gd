class_name FirstPersonArms
extends Node3D
## First-person arms and AK. Both hang under the camera so they stay on screen.
## Placement comes from assets/player_arms/viewmodel.json (written by tools/viewmodel.py):
## the right hand sits on the pistol grip. The WeaponSocket is the attach point for the rifle.

const ARMS_SCENE := "res://assets/player_arms/player_arms_rigged.glb"
const AK_SCENE := "res://assets/weapons/ak_rifle.glb"
const VIEWMODEL := "res://assets/player_arms/viewmodel.json"
const FINGERS := ["Thumb", "Index", "Middle", "Ring", "Pinky"]

var arms_root: Node3D
var weapon_socket: Node3D
var _skeleton: Skeleton3D
var _arms_base := Vector3.ZERO
var _socket_base := Vector3.ZERO
var _sway := Vector3.ZERO
var _bob_phase := 0.0
var _kick := 0.0
var _reload_t := 0.0
var _dip := 0.0


func setup(_camera: Camera3D) -> void:
	var data := _load_viewmodel()
	var arms_d: Dictionary = data.get("arms", {})
	var ak_d: Dictionary = data.get("ak", {})

	arms_root = Node3D.new()
	arms_root.name = "ArmsRoot"
	add_child(arms_root)
	var arms_node := (load(ARMS_SCENE) as PackedScene).instantiate() as Node3D
	arms_root.add_child(arms_node)
	arms_root.rotation.y = PI  # the model's hands point +Z, the camera looks down -Z
	arms_root.scale = Vector3.ONE * float(arms_d.get("scale", 0.5))
	_arms_base = _vec(arms_d.get("position", [0.0, -0.3, -0.5]), Vector3(0.0, -0.3, -0.5))
	arms_root.position = _arms_base

	weapon_socket = Node3D.new()
	weapon_socket.name = "WeaponSocket"
	add_child(weapon_socket)
	var ak := (load(AK_SCENE) as PackedScene).instantiate() as Node3D
	weapon_socket.add_child(ak)
	weapon_socket.scale = Vector3.ONE * float(ak_d.get("scale", 0.87))
	_socket_base = _vec(ak_d.get("position", [0.16, -0.24, -0.46]), Vector3(0.16, -0.24, -0.46))
	weapon_socket.position = _socket_base

	_skeleton = _find_skeleton(arms_node)
	_grip_fingers()


func tick(delta: float, look: Vector2, speed: float, dip_target: float, aiming: bool) -> void:
	var sway_target := Vector3(-look.x * 0.00012, look.y * 0.0001, 0.0)
	_sway = _sway.lerp(sway_target, minf(1.0, delta * 8.0))
	_dip = lerpf(_dip, dip_target, minf(1.0, delta * 6.0))
	_kick = move_toward(_kick, 0.0, delta * 7.0)
	var moving := clampf(speed / 4.0, 0.0, 1.0)
	_bob_phase += delta * (5.0 + 4.0 * moving) * TAU * 0.5
	var bob := Vector3(cos(_bob_phase) * 0.006, absf(sin(_bob_phase)) * 0.008, 0.0) * moving
	var reload_dip := 0.0
	if _reload_t > 0.0:
		_reload_t = maxf(0.0, _reload_t - delta / 1.9)
		reload_dip = sin(PI * (1.0 - _reload_t)) * 0.18
	var kick := Vector3(0.0, 0.006, 0.05) * _kick
	var common := _sway + bob + kick + Vector3(0.0, -_dip - reload_dip, 0.0)
	var aim_shift := Vector3(-0.1, 0.02, 0.0) if aiming else Vector3.ZERO
	arms_root.position = _arms_base + common + aim_shift * 0.4
	weapon_socket.position = _socket_base + common + aim_shift


func play_fire() -> void:
	_kick = 1.0


func play_reload() -> void:
	_reload_t = 1.0


func _load_viewmodel() -> Dictionary:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(VIEWMODEL))
	if parsed is Dictionary:
		return parsed
	return {}


func _vec(value, fallback: Vector3) -> Vector3:
	if value is Array and value.size() == 3:
		return Vector3(float(value[0]), float(value[1]), float(value[2]))
	return fallback


func _find_skeleton(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node as Skeleton3D
	for child in node.get_children():
		var found := _find_skeleton(child)
		if found:
			return found
	return null


## Static grip: fingers of both hands curled around the rifle.
func _grip_fingers() -> void:
	if _skeleton == null:
		return
	for side in ["Right", "Left"]:
		for finger in FINGERS:
			for k in [1, 2, 3]:
				var idx := _skeleton.find_bone("%s%s_%d" % [side, finger, k])
				if idx >= 0:
					_skeleton.set_bone_pose_rotation(idx, Quaternion(Vector3.RIGHT, 0.5 + 0.15 * k))
