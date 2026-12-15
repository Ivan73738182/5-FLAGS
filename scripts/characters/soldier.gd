class_name Soldier
extends CharacterBody3D
## Third-person soldier for both teams (bots for now). It takes the nearest flag that is not
## ours, shoots any visible enemy, and plays the procedural animation set. The AI lives in
## _think(); a network player can later drive the same body with remote input.

signal died(soldier: Soldier)

const MAX_HP := 100.0
const WALK := 2.4
const RUN := 4.3
const SIGHT := 70.0
const FIGHT_RANGE := 40.0
const FIRE_INTERVAL := 0.55
const DAMAGE := 12.0
const MODEL_SCALE := 1.8
const RIFLE_SCALE := 0.483        # AK is 0.87 m, soldier is 1.8 m: 0.87 / 1.8
const RIFLE_POS := Vector3(0.099, 0.0275, 0.0034)  # places the grip on the right wrist
const RIFLE_ROT_Y := -PI * 0.5    # barrel along the soldier's forward (+X in the rig)
const RIFLE_SCENE := "res://assets/weapons/ak_rifle.glb"
const MODEL_PATHS := {
	Teams.WHITE: "res://assets/characters/white_soldier/white_soldier_rigged.glb",
	Teams.YELLOW: "res://assets/characters/yellow_soldier/yellow_soldier_rigged.glb",
}

var team := Teams.WHITE
var health := MAX_HP
var alive := true
var frozen := false  # round is over: no AI, only the end animation
var animator: CharacterAnimator
var model: Node3D
var captures: CaptureManager
var target_point: CapturePoint = null
var _enemy: Node3D = null
var _think_timer := 0.0
var _fire_timer := 0.0
var _stuck_timer := 0.0
var _last_pos := Vector3.ZERO
var _sidestep := 0.0
var _sidestep_timer := 0.0
var _hurt_timer := 0.0
var _fall_tween: Tween = null
var _rng := RandomNumberGenerator.new()


func setup(new_team: int, spawn_pos: Vector3, yaw: float, capture_manager: CaptureManager) -> void:
	team = new_team
	captures = capture_manager
	collision_layer = 2
	collision_mask = 1
	add_to_group("combatants")
	_rng.randomize()
	_sidestep = 1.0 if _rng.randf() < 0.5 else -1.0
	global_position = spawn_pos
	rotation.y = yaw
	_last_pos = spawn_pos
	_build_visual()


func get_team() -> int:
	return team


func is_alive() -> bool:
	return alive


func _build_visual() -> void:
	model = Node3D.new()
	model.name = "Model"
	model.scale = Vector3.ONE * MODEL_SCALE
	model.position = Vector3(0.0, 0.9, 0.0)  # rig feet are at y = -0.5, scaled by 1.8, so lift 0.9
	model.rotation.y = PI * 0.5  # rig faces +X, Godot forward is -Z
	add_child(model)
	_build_collision()
	var body := (load(MODEL_PATHS[team]) as PackedScene).instantiate() as Node3D
	model.add_child(body)
	animator = CharacterAnimator.new()
	animator.name = "Animator"
	add_child(animator)
	animator.setup(model)
	_attach_rifle(body)


func _build_collision() -> void:
	var shape := CapsuleShape3D.new()
	shape.radius = 0.3
	shape.height = 1.8
	var node := CollisionShape3D.new()
	node.shape = shape
	node.position.y = 0.9  # origin sits on the floor, capsule stands above it
	add_child(node)


func _attach_rifle(body: Node3D) -> void:
	var skeleton := CharacterAnimator._find_skeleton(body)
	if skeleton == null:
		return
	var attach := BoneAttachment3D.new()
	attach.name = "RifleAttach"
	attach.bone_name = "RightHand"
	skeleton.add_child(attach)
	var rifle := (load(RIFLE_SCENE) as PackedScene).instantiate() as Node3D
	rifle.scale = Vector3.ONE * RIFLE_SCALE
	rifle.rotation.y = RIFLE_ROT_Y
	rifle.position = RIFLE_POS
	attach.add_child(rifle)


func _physics_process(delta: float) -> void:
	if not alive:
		return
	if frozen:
		velocity = Vector3.ZERO
		_update_animation(delta, false)
		return
	_think_timer -= delta
	if _think_timer <= 0.0:
		_think_timer = 0.35 + _rng.randf() * 0.3
		_think()
	_fire_timer = maxf(0.0, _fire_timer - delta)
	_hurt_timer = maxf(0.0, _hurt_timer - delta)
	_sidestep_timer = maxf(0.0, _sidestep_timer - delta)

	var dir := Vector3.ZERO
	var speed := WALK
	var fighting := _enemy != null and is_instance_valid(_enemy) and _can_see(_enemy)
	if fighting:
		var to_enemy := _enemy.global_position - global_position
		to_enemy.y = 0.0
		_face(to_enemy, delta)
		if to_enemy.length() > FIGHT_RANGE:
			dir = to_enemy.normalized()
		else:
			dir = to_enemy.cross(Vector3.UP).normalized() * _sidestep
		_try_fire(to_enemy)
	elif target_point != null:
		var to_point := target_point.global_position - global_position
		to_point.y = 0.0
		if to_point.length() > 3.0:
			dir = to_point.normalized()
			speed = RUN
			_face(to_point, delta)
	if _sidestep_timer > 0.0 or _stuck_timer > 1.5:
		dir = dir.rotated(Vector3.UP, _sidestep * 0.9) if dir.length() > 0.01 else dir
	dir = _avoid_obstacles(dir)

	var target := dir * speed
	velocity.x = lerpf(velocity.x, target.x, minf(1.0, delta * 8.0))
	velocity.z = lerpf(velocity.z, target.z, minf(1.0, delta * 8.0))
	if not is_on_floor():
		velocity.y -= 16.0 * delta
	else:
		velocity.y = 0.0
	move_and_slide()
	_update_stuck(delta)
	_update_animation(delta, fighting)


func _think() -> void:
	_enemy = _find_enemy()
	if target_point == null or target_point.owner_team == team or _rng.randf() < 0.05:
		if captures:
			target_point = captures.pick_target_for(team, global_position)
	if _sidestep_timer <= 0.0 and _rng.randf() < 0.3:
		_sidestep = [-1.0, 1.0][_rng.randi() % 2]


func _find_enemy() -> Node3D:
	var best: Node3D = null
	var best_dist := SIGHT
	for node in get_tree().get_nodes_in_group("combatants"):
		var other := node as Node3D
		if other == null or other == self or not other.has_method("get_team"):
			continue
		if int(other.call("get_team")) == team or not other.call("is_alive"):
			continue
		var d := global_position.distance_to(other.global_position)
		if d < best_dist and _can_see(other):
			best_dist = d
			best = other
	return best


func _eye() -> Vector3:
	return global_position + Vector3(0.0, 1.5, 0.0)


func _can_see(other: Node3D) -> bool:
	var query := PhysicsRayQueryParameters3D.create(_eye(), other.global_position + Vector3(0.0, 1.4, 0.0))
	query.exclude = [get_rid()]
	query.collision_mask = 3
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	return not hit.is_empty() and hit["collider"] == other


func _try_fire(to_enemy: Vector3) -> void:
	if _fire_timer > 0.0 or to_enemy.length() > SIGHT:
		return
	_fire_timer = FIRE_INTERVAL * (0.8 + 0.4 * _rng.randf())
	var dist := to_enemy.length()
	if dist < 60.0:
		Sfx.play("shot", randf_range(0.9, 1.1) * 1.2)
	var hit_chance := clampf(1.0 - dist / 90.0, 0.15, 0.8)
	if _rng.randf() > hit_chance or _enemy == null:
		return
	_enemy.call("receive_hit", DAMAGE, team, false)


func _face(direction: Vector3, delta: float) -> void:
	if direction.length() < 0.01:
		return
	var target_yaw := atan2(-direction.x, -direction.z)
	rotation.y = lerp_angle(rotation.y, target_yaw, minf(1.0, delta * 6.0))


func _avoid_obstacles(dir: Vector3) -> Vector3:
	if dir.length() < 0.01:
		return dir
	var from := global_position + Vector3(0.0, 0.9, 0.0)
	var query := PhysicsRayQueryParameters3D.create(from, from + dir * 1.4)
	query.exclude = [get_rid()]
	query.collision_mask = 1
	if get_world_3d().direct_space_state.intersect_ray(query).is_empty():
		return dir
	var side := 1.0 if _sidestep >= 0.0 else -1.0
	return dir.rotated(Vector3.UP, side * 1.2).normalized()


func _update_stuck(delta: float) -> void:
	_stuck_timer += delta
	if _stuck_timer < 1.5:
		return
	if global_position.distance_to(_last_pos) < 0.25:
		_sidestep = -_sidestep if _sidestep != 0.0 else 1.0
		_sidestep_timer = 1.0
	_last_pos = global_position
	_stuck_timer = 0.0


func _update_animation(delta: float, fighting: bool) -> void:
	if frozen:
		animator.process_anim(delta)
		return
	var horizontal := Vector2(velocity.x, velocity.z).length()
	var state := "idle"
	var anim_speed := 1.0
	if horizontal > 3.0:
		state = "run"
		anim_speed = horizontal / RUN
	elif horizontal > 0.25:
		state = "walk"
		anim_speed = horizontal / WALK
	if fighting and state == "run":
		state = "walk"
	animator.request(state, clampf(anim_speed, 0.6, 1.6))
	animator.process_anim(delta)


## Called by a bullet from the player or another soldier.
func receive_hit(amount: float, from_team: int, _headshot: bool) -> void:
	if not alive or frozen or from_team == team:
		return
	health = maxf(0.0, health - amount)
	_hurt_timer = 0.3
	animator.play_oneshot("hit")
	if health <= 0.0:
		_die()


func _die() -> void:
	alive = false
	set_deferred("collision_layer", 0)
	animator.play_oneshot("defeat")
	_fall_tween = create_tween()
	_fall_tween.tween_property(self, "rotation:x", -1.45, 0.5)
	_fall_tween.parallel().tween_property(self, "position:y", position.y + 0.2, 0.5)  # keeps the body above the floor
	died.emit(self)


func respawn(spawn_pos: Vector3, yaw: float) -> void:
	if _fall_tween:
		_fall_tween.kill()
	rotation = Vector3(0.0, yaw, 0.0)
	global_position = spawn_pos
	velocity = Vector3.ZERO
	health = MAX_HP
	alive = true
	frozen = false
	_enemy = null
	target_point = null
	set_deferred("collision_layer", 2)
	animator.reset("idle")  # drops the defeat one-shot that may still be running


## The round is over: stop the AI and play the end animation.
func end_round(won: bool) -> void:
	frozen = true
	target_point = null
	_enemy = null
	var end_state := "victory" if won else "defeat"
	animator.request(end_state)  # the base state must match, or the one-shot returns to locomotion
	animator.play_oneshot(end_state)
