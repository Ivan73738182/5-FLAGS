class_name PlayerController
extends CharacterBody3D
## First-person player: movement, stances (stand / crouch / prone), jump,
## hitscan rifle with magazine and reload, health and respawn.
## Touch input comes from MobileInput (set by game.gd as `mobile`).

signal fired(hit_position: Vector3, hit_something: bool)

const RADIUS := 0.3
const WALK_SPEED := 4.2
const RUN_SPEED := 6.4
const SPRINT_SPEED := 8.6
const CROUCH_SPEED := 2.4
const PRONE_SPEED := 1.1
const JUMP_VELOCITY := 5.0
const GRAVITY := 16.0
const MAX_HP := 100.0
const MAGAZINE := 30
const RESERVE := 90
const FIRE_INTERVAL := 0.1
const RELOAD_TIME := 1.9
const RANGE := 350.0
const BODY_DAMAGE := 25.0
const HEAD_DAMAGE := 100.0
const STEP_DISTANCE := 2.2

enum Stance { STAND, CROUCH, PRONE }
const STANCE_HEIGHT := {Stance.STAND: 1.8, Stance.CROUCH: 1.15, Stance.PRONE: 0.62}
const EYE_HEIGHT := {Stance.STAND: 1.6, Stance.CROUCH: 1.0, Stance.PRONE: 0.42}
const DIP := {Stance.STAND: 0.0, Stance.CROUCH: 0.05, Stance.PRONE: 0.12}

var team := Teams.WHITE
var mobile: MobileInput = null
var health := MAX_HP
var alive := true
var stance: int = Stance.STAND
var magazine := MAGAZINE
var reserve := RESERVE
var camera_ctrl: CameraController
var arms: FirstPersonArms
var _shape: CapsuleShape3D
var _shape_node: CollisionShape3D
var _cooldown := 0.0
var _reload_left := 0.0
var _speed_now := 0.0
var _step_dist := 0.0
var _was_on_floor := true


func _ready() -> void:
	add_to_group("combatants")
	collision_layer = 2
	collision_mask = 1
	_shape = CapsuleShape3D.new()
	_shape.radius = RADIUS
	_shape.height = STANCE_HEIGHT[Stance.STAND]
	_shape_node = CollisionShape3D.new()
	_shape_node.shape = _shape
	_shape_node.position.y = _shape.height * 0.5
	add_child(_shape_node)
	camera_ctrl = CameraController.new()
	camera_ctrl.name = "Head"
	camera_ctrl.position.y = EYE_HEIGHT[Stance.STAND]
	add_child(camera_ctrl)
	camera_ctrl.setup(self)
	arms = FirstPersonArms.new()
	arms.name = "FirstPersonArms"
	camera_ctrl.camera.add_child(arms)
	arms.setup(camera_ctrl.camera)
	Events.player_health_changed.emit(int(health))
	Events.player_ammo_changed.emit(magazine, reserve)


func get_team() -> int:
	return team


func is_alive() -> bool:
	return alive


func _physics_process(delta: float) -> void:
	if mobile == null or not alive:
		return
	_cooldown = maxf(0.0, _cooldown - delta)
	var look := mobile.consume_look()
	camera_ctrl.apply_look(look)

	if mobile.consume_press("crouch"):
		_set_stance(Stance.STAND if stance == Stance.CROUCH else Stance.CROUCH)
	if mobile.consume_press("prone"):
		_set_stance(Stance.CROUCH if stance == Stance.PRONE else Stance.PRONE)
	var jump_pressed := mobile.consume_press("jump")

	var input := mobile.move_vector
	var sprinting := mobile.is_held("sprint") and stance == Stance.STAND and input.y > 0.6
	var max_speed := WALK_SPEED
	match stance:
		Stance.STAND:
			if sprinting:
				max_speed = SPRINT_SPEED
			elif input.length() > 0.75:
				max_speed = RUN_SPEED
		Stance.CROUCH:
			max_speed = CROUCH_SPEED
		Stance.PRONE:
			max_speed = PRONE_SPEED
	var wish := transform.basis.x * input.x - transform.basis.z * input.y
	if wish.length() > 1.0:
		wish = wish.normalized()
	var target := wish * max_speed * minf(1.0, input.length())
	var k := minf(1.0, delta * 10.0)
	velocity.x = lerpf(velocity.x, target.x, k)
	velocity.z = lerpf(velocity.z, target.z, k)

	if not is_on_floor():
		velocity.y -= GRAVITY * delta
	elif jump_pressed and stance == Stance.STAND:
		velocity.y = JUMP_VELOCITY
		Sfx.play("jump")
	move_and_slide()

	_speed_now = Vector2(velocity.x, velocity.z).length()
	if is_on_floor() and not _was_on_floor:
		Sfx.play("land")
	_was_on_floor = is_on_floor()
	if is_on_floor() and _speed_now > 2.0:
		_step_dist += _speed_now * delta
		if _step_dist > STEP_DISTANCE:
			_step_dist = 0.0
			Sfx.play("step", randf_range(0.9, 1.1))

	var k2 := minf(1.0, delta * 12.0)
	_shape.height = lerpf(_shape.height, STANCE_HEIGHT[stance], k2)
	_shape_node.position.y = _shape.height * 0.5
	camera_ctrl.position.y = lerpf(camera_ctrl.position.y, EYE_HEIGHT[stance], k2)
	camera_ctrl.set_zoom(mobile.is_held("aim"), sprinting)
	camera_ctrl.update_bob(delta, _speed_now if is_on_floor() else 0.0)

	if mobile.consume_press("reload") and magazine < MAGAZINE and reserve > 0 and _reload_left <= 0.0:
		_start_reload()
	if _reload_left > 0.0:
		_reload_left -= delta
		if _reload_left <= 0.0:
			_finish_reload()
	elif magazine == 0 and reserve > 0:
		_start_reload()
	elif mobile.is_held("fire") and _cooldown <= 0.0:
		_fire()

	var dip: float = DIP[stance] + (0.09 if sprinting else 0.0)
	arms.tick(delta, look, _speed_now, dip, mobile.is_held("aim"))


func _has_headroom(target_height: float) -> bool:
	var current: float = STANCE_HEIGHT[stance]
	if target_height <= current:
		return true
	return not test_move(global_transform, Vector3.UP * (target_height - current))


func _set_stance(target: int) -> void:
	if target == stance:
		return
	if target == Stance.STAND and not _has_headroom(STANCE_HEIGHT[Stance.STAND]):
		return
	if target == Stance.CROUCH and stance == Stance.PRONE and not _has_headroom(STANCE_HEIGHT[Stance.CROUCH]):
		return
	stance = target


func _start_reload() -> void:
	_reload_left = RELOAD_TIME
	Sfx.play("reload")
	arms.play_reload()


func _finish_reload() -> void:
	var need := MAGAZINE - magazine
	var taken := mini(need, reserve)
	magazine += taken
	reserve -= taken
	Events.player_ammo_changed.emit(magazine, reserve)


func _fire() -> void:
	if magazine <= 0:
		return
	_cooldown = FIRE_INTERVAL
	magazine -= 1
	Events.player_ammo_changed.emit(magazine, reserve)
	Sfx.play("shot", randf_range(0.95, 1.05))
	var aiming := mobile.is_held("aim")
	camera_ctrl.add_recoil(0.02 if aiming else 0.035)
	arms.play_fire()

	var cam := camera_ctrl.camera
	var origin := cam.global_position
	var cam_basis := cam.global_transform.basis
	var spread := 0.004 if aiming else 0.012
	if _speed_now > 2.0:
		spread *= 1.6
	var dir := (-cam_basis.z + cam_basis.x * randf_range(-spread, spread) + cam_basis.y * randf_range(-spread, spread)).normalized()
	var query := PhysicsRayQueryParameters3D.create(origin, origin + dir * RANGE)
	query.exclude = [get_rid()]
	query.collision_mask = 3
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		fired.emit(origin + dir * RANGE, false)
		return
	var hit_point: Vector3 = hit["position"]
	var node := hit["collider"] as Node3D
	if node and node.has_method("receive_hit"):
		var headshot := hit_point.y - node.global_position.y > 1.42
		node.call("receive_hit", HEAD_DAMAGE if headshot else BODY_DAMAGE, team, headshot)
	fired.emit(hit_point, true)


## Called by the soldier or the match when this player takes damage.
func receive_hit(amount: float, from_team: int, _headshot: bool) -> void:
	if not alive or from_team == team:
		return
	health = maxf(0.0, health - amount)
	Events.player_health_changed.emit(int(health))
	Events.player_was_hit.emit()
	Sfx.play("hit")
	if health <= 0.0:
		_die()


func _die() -> void:
	alive = false
	arms.visible = false
	_reload_left = 0.0
	mobile.reset_state()
	Events.player_died.emit()


func respawn(spawn_position: Vector3, yaw: float) -> void:
	global_position = spawn_position
	rotation.y = yaw
	velocity = Vector3.ZERO
	health = MAX_HP
	alive = true
	stance = Stance.STAND
	magazine = MAGAZINE
	reserve = RESERVE
	arms.visible = true
	Events.player_health_changed.emit(int(health))
	Events.player_ammo_changed.emit(magazine, reserve)
	Events.player_respawned.emit()
