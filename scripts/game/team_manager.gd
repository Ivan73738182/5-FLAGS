class_name TeamManager
extends Node
## Spawn points for both teams and the spawn-in effect. Positions come from MapBuilder's layout.
## Spawns are chosen far from living enemies, so nobody appears next to a shooter.

var spawns: Dictionary = {}   # team -> Array of {pos: Vector3, yaw: float}


func setup(spawn_layout: Dictionary) -> void:
	spawns = spawn_layout


func pick_spawn(team: int, enemy_positions: Array) -> Dictionary:
	var options: Array = spawns.get(team, [])
	if options.is_empty():
		return {"pos": Vector3.ZERO, "yaw": 0.0}
	var best: Dictionary = options[0]
	var best_score := -INF
	for option in options:
		var spawn: Dictionary = option
		var pos: Vector3 = spawn["pos"]
		var nearest := INF
		for enemy in enemy_positions:
			nearest = minf(nearest, pos.distance_to(enemy))
		var score := (nearest if nearest < INF else 100.0) + randf() * 4.0
		if score > best_score:
			best_score = score
			best = spawn
	return best


## A translucent light column in the team colour that fades out over 1.2 s.
func play_spawn_effect(parent: Node3D, pos: Vector3, team: int) -> void:
	var beam := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.6
	mesh.bottom_radius = 0.6
	mesh.height = 7.0
	mesh.radial_segments = 12
	beam.mesh = mesh
	var mat := StandardMaterial3D.new()
	var color := Teams.color_of(team)
	mat.albedo_color = color
	mat.albedo_color.a = 0.45
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 2.0
	beam.material_override = mat
	parent.add_child(beam)
	beam.global_position = pos + Vector3(0.0, 3.5, 0.0)
	var tween := beam.create_tween()
	tween.tween_property(beam, "scale", Vector3(0.05, 1.0, 0.05), 1.2)
	tween.parallel().tween_property(mat, "albedo_color:a", 0.0, 1.2)
	tween.tween_callback(beam.queue_free)
