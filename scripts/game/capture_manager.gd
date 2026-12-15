class_name CaptureManager
extends Node
## Owns the five CapturePoints. Counts flags per team, keeps "flag-seconds" for the timeout
## tie-break and answers "where should this bot go" for the AI.

const POINT_SCENE := "res://scenes/capture_point.tscn"

var points: Array[CapturePoint] = []
var flag_seconds := {Teams.WHITE: 0.0, Teams.YELLOW: 0.0}
var _second_timer := 0.0
var _last_counts := Vector2i(-1, -1)


## layout: Array of Dictionary {id: int, name: String, pos: Vector3}, built by MapBuilder.
func setup(layout: Array, parent: Node3D) -> void:
	var scene := load(POINT_SCENE) as PackedScene
	for entry in layout:
		var p := scene.instantiate() as CapturePoint
		parent.add_child(p)
		p.position = entry["pos"]
		p.setup(int(entry["id"]), String(entry["name"]))
		points.append(p)
	Events.point_owner_changed.connect(_on_owner_changed)
	_emit_counts()


func _physics_process(delta: float) -> void:
	_second_timer += delta
	if _second_timer >= 1.0:
		_second_timer -= 1.0
		flag_seconds[Teams.WHITE] = float(flag_seconds[Teams.WHITE]) + count_owned(Teams.WHITE)
		flag_seconds[Teams.YELLOW] = float(flag_seconds[Teams.YELLOW]) + count_owned(Teams.YELLOW)


func count_owned(team: int) -> int:
	var n := 0
	for p in points:
		if p.owner_team == team:
			n += 1
	return n


func owns_all(team: int) -> bool:
	return not points.is_empty() and count_owned(team) == points.size()


func get_point(id: int) -> CapturePoint:
	for p in points:
		if p.point_id == id:
			return p
	return null


## The nearest flag the team does not own. An owned flag with enemies inside is also a target.
## A random spread keeps bots from walking in one line.
func pick_target_for(team: int, from_pos: Vector3) -> CapturePoint:
	var best: CapturePoint = null
	var best_score := INF
	for p in points:
		var enemies_inside := p.present_yellow if team == Teams.WHITE else p.present_white
		if p.owner_team == team and enemies_inside == 0:
			continue
		var score := from_pos.distance_to(p.global_position) + randf() * 25.0
		if p.owner_team == team:
			score *= 0.5
		if score < best_score:
			best_score = score
			best = p
	return best


func nearest_point(pos: Vector3, max_distance: float) -> CapturePoint:
	var best: CapturePoint = null
	var best_dist := max_distance
	for p in points:
		var d := pos.distance_to(p.global_position)
		if d < best_dist:
			best_dist = d
			best = p
	return best


func freeze_all() -> void:
	for p in points:
		p.freeze_point()
	set_physics_process(false)


func _on_owner_changed(_point_id: int, _team: int) -> void:
	_emit_counts()


func _emit_counts() -> void:
	var counts := Vector2i(count_owned(Teams.WHITE), count_owned(Teams.YELLOW))
	if counts != _last_counts:
		_last_counts = counts
		Events.flags_score_changed.emit(counts.x, counts.y)
