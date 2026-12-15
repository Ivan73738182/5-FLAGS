class_name CameraController
extends Node3D
## Look control for the first-person camera. The body yaws (rotate_y), this node pitches,
## and field of view, recoil and head bob are handled here.

const BASE_FOV := 75.0
const AIM_FOV := 55.0
const SPRINT_FOV := 80.0
const PITCH_LIMIT := 1.43  # radians, about 82 degrees
const RAD_PER_PIXEL := 0.0042

var body: CharacterBody3D
var camera: Camera3D
var pitch := 0.0
var _recoil := 0.0
var _target_fov := BASE_FOV
var _bob_phase := 0.0
var _bob_offset := Vector3.ZERO


func setup(player_body: CharacterBody3D) -> void:
	body = player_body
	camera = Camera3D.new()
	camera.name = "Camera"
	camera.fov = BASE_FOV
	camera.near = 0.05
	camera.far = 400.0
	add_child(camera)
	camera.make_current()


## pixels: swipe distance on the screen since the last frame.
func apply_look(pixels: Vector2) -> void:
	var sens := GameSettings.look_sensitivity * RAD_PER_PIXEL
	var invert := -1.0 if GameSettings.invert_y else 1.0
	body.rotate_y(-pixels.x * sens)
	pitch = clampf(pitch - pixels.y * sens * invert, -PITCH_LIMIT, PITCH_LIMIT)


func add_recoil(amount: float) -> void:
	_recoil += amount


func set_zoom(aiming: bool, sprinting: bool) -> void:
	if sprinting:
		_target_fov = SPRINT_FOV
	elif aiming:
		_target_fov = AIM_FOV
	else:
		_target_fov = BASE_FOV


func update_bob(delta: float, speed: float) -> void:
	var amount := clampf(speed / 4.0, 0.0, 1.0)
	_bob_phase += delta * (5.0 + 4.0 * amount) * TAU * 0.5
	_bob_offset = Vector3(cos(_bob_phase) * 0.012, absf(sin(_bob_phase)) * 0.02, 0.0) * amount


func _process(delta: float) -> void:
	_recoil = move_toward(_recoil, 0.0, delta * 0.9)
	rotation.x = pitch + _recoil
	if camera:
		camera.fov = lerpf(camera.fov, _target_fov, minf(1.0, delta * 10.0))
		camera.position = _bob_offset
