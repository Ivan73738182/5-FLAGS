class_name CapturePoint
extends Area3D
## One of the five flags (FLAG A..E).
## control runs from -1 (fully YELLOW) to +1 (fully WHITE). The owner changes only when the
## control reaches the full value of the other team. Progress freezes while both teams are inside.

enum Status { NEUTRAL, CAPTURING_WHITE, CAPTURING_YELLOW, CONTROLLED_WHITE, CONTROLLED_YELLOW, CONTESTED }

const CAPTURE_RATE := 0.16      # progress per second for one soldier inside the zone
const EXTRA_RATE := 0.05        # extra progress per additional soldier (only first 4 count)
const REGEN_RATE := 0.08        # with nobody inside, progress drifts back to the owner's side (zero when neutral)
const ZONE_RADIUS := 7.0
const ZONE_HEIGHT := 4.0
const NEUTRAL_COLOR := Color(0.55, 0.56, 0.58)
const STATUS_TEXT := {
	Status.NEUTRAL: "НЕЙТРАЛЬНО",
	Status.CAPTURING_WHITE: "ЗАХВАТ: НАШ",
	Status.CAPTURING_YELLOW: "ЗАХВАТ: ВАРАГ",
	Status.CONTROLLED_WHITE: "ПОД КОНТРОЛЕМ: НАШ",
	Status.CONTROLLED_YELLOW: "ПОД КОНТРОЛЕМ: ВАРАГ",
	Status.CONTESTED: "СПОРНАЯ ТОЧКА",
}

var point_id := 0
var point_name := "A"
var owner_team: int = Teams.NONE
var control := 0.0
var status: int = Status.NEUTRAL
var frozen := false
var present_white := 0   # living WHITE bodies inside the zone right now
var present_yellow := 0  # living YELLOW bodies inside the zone right now

var _visual_color: Color = NEUTRAL_COLOR
var _last_control := 0.0
var _time := 0.0
var _ring_mat: StandardMaterial3D
var _cloth_mat: StandardMaterial3D
var _cloth_pivot: Node3D
var _letter: Label3D
var _info: Label3D


func setup(id: int, letter: String) -> void:
	point_id = id
	point_name = letter
	monitoring = true
	monitorable = false
	collision_layer = 0
	collision_mask = 2  # soldiers and the player live on layer 2
	var shape := CylinderShape3D.new()
	shape.radius = ZONE_RADIUS
	shape.height = ZONE_HEIGHT
	var zone := CollisionShape3D.new()
	zone.shape = shape
	zone.position.y = ZONE_HEIGHT * 0.5
	add_child(zone)
	_build_visual()
	Events.capture_status_changed.emit(point_id, status)
	Events.capture_progress_changed.emit(point_id, control)


func is_owned_by(team: int) -> bool:
	return owner_team == team


func status_text() -> String:
	var pct := int(round(absf(control) * 100.0))
	var text: String = STATUS_TEXT[status]
	if status == Status.CAPTURING_WHITE or status == Status.CAPTURING_YELLOW:
		text += " %d%%" % pct
	return text


func freeze_point() -> void:
	frozen = true
	set_physics_process(false)


func _build_visual() -> void:
	var ring := MeshInstance3D.new()
	var ring_mesh := CylinderMesh.new()
	ring_mesh.top_radius = ZONE_RADIUS
	ring_mesh.bottom_radius = ZONE_RADIUS
	ring_mesh.height = 0.05
	ring_mesh.radial_segments = 36
	ring.mesh = ring_mesh
	ring.position.y = 0.03
	_ring_mat = _make_mat(NEUTRAL_COLOR, true)
	ring.material_override = _ring_mat
	add_child(ring)

	var pole := MeshInstance3D.new()
	var pole_mesh := CylinderMesh.new()
	pole_mesh.top_radius = 0.05
	pole_mesh.bottom_radius = 0.07
	pole_mesh.height = 3.6
	pole.mesh = pole_mesh
	pole.position.y = 1.8
	pole.material_override = _make_mat(Color(0.18, 0.18, 0.19), false)
	add_child(pole)

	_cloth_pivot = Node3D.new()
	_cloth_pivot.position = Vector3(0.0, 3.4, 0.0)
	add_child(_cloth_pivot)
	var cloth := MeshInstance3D.new()
	var cloth_mesh := BoxMesh.new()
	cloth_mesh.size = Vector3(1.1, 0.7, 0.03)
	cloth.mesh = cloth_mesh
	cloth.position = Vector3(0.55, 0.0, 0.0)
	_cloth_mat = _make_mat(NEUTRAL_COLOR, false)
	cloth.material_override = _cloth_mat
	_cloth_pivot.add_child(cloth)

	_letter = Label3D.new()
	_letter.text = point_name
	_letter.font_size = 120
	_letter.pixel_size = 0.012
	_letter.outline_size = 14
	_letter.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_letter.position = Vector3(0.0, 4.7, 0.0)
	add_child(_letter)

	_info = Label3D.new()
	_info.text = ""
	_info.font_size = 40
	_info.pixel_size = 0.012
	_info.outline_size = 10
	_info.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_info.position = Vector3(0.0, 4.0, 0.0)
	_info.visible = false
	add_child(_info)


func _make_mat(color: Color, translucent: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.roughness = 0.7
	m.albedo_color = color
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = 0.35
	if translucent:
		var c := color
		c.a = 0.35
		m.albedo_color = c
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m


func _physics_process(delta: float) -> void:
	_time += delta
	var white := 0
	var yellow := 0
	for body in get_overlapping_bodies():
		if not body.has_method("get_team") or not body.call("is_alive"):
			continue
		var team: int = body.call("get_team")
		if team == Teams.WHITE:
			white += 1
		elif team == Teams.YELLOW:
			yellow += 1
	present_white = white
	present_yellow = yellow
	_advance(delta, white, yellow)
	_update_visuals(delta)


func _advance(delta: float, white: int, yellow: int) -> void:
	if white > 0 and yellow > 0:
		pass  # contested: progress is frozen
	elif white > 0:
		control = minf(1.0, control + _rate(white) * delta)
	elif yellow > 0:
		control = maxf(-1.0, control - _rate(yellow) * delta)
	else:
		# nobody inside: progress drifts back to the owner's side, or to zero when neutral
		var home := 0.0
		if owner_team == Teams.WHITE:
			home = 1.0
		elif owner_team == Teams.YELLOW:
			home = -1.0
		control = move_toward(control, home, REGEN_RATE * delta)

	if control >= 1.0 and owner_team != Teams.WHITE:
		_set_owner(Teams.WHITE)
	elif control <= -1.0 and owner_team != Teams.YELLOW:
		_set_owner(Teams.YELLOW)

	var new_status := _status_for(white, yellow)
	if new_status != status:
		status = new_status
		Events.capture_status_changed.emit(point_id, status)
	if not is_equal_approx(control, _last_control):
		_last_control = control
		Events.capture_progress_changed.emit(point_id, control)


func _rate(count: int) -> float:
	return CAPTURE_RATE + EXTRA_RATE * float(mini(count, 4) - 1)


func _set_owner(team: int) -> void:
	owner_team = team
	Events.point_owner_changed.emit(point_id, team)
	Sfx.play("capture", 1.0 if team == Teams.WHITE else 0.8)


func _status_for(white: int, yellow: int) -> int:
	if white > 0 and yellow > 0:
		return Status.CONTESTED
	if yellow > 0 and owner_team != Teams.YELLOW:
		return Status.CAPTURING_YELLOW
	if white > 0 and owner_team != Teams.WHITE:
		return Status.CAPTURING_WHITE
	if owner_team == Teams.WHITE:
		return Status.CONTROLLED_WHITE
	if owner_team == Teams.YELLOW:
		return Status.CONTROLLED_YELLOW
	return Status.NEUTRAL


func _update_visuals(delta: float) -> void:
	var team_color := Teams.color_of(Teams.WHITE) if control >= 0.0 else Teams.color_of(Teams.YELLOW)
	var target := NEUTRAL_COLOR.lerp(team_color, absf(control))
	_visual_color = _visual_color.lerp(target, minf(1.0, delta * 3.0))
	_cloth_mat.albedo_color = _visual_color
	_cloth_mat.emission = _visual_color
	var ring_color := _visual_color
	ring_color.a = 0.35
	_ring_mat.albedo_color = ring_color
	_ring_mat.emission = _visual_color
	_cloth_pivot.rotation.y = sin(_time * 2.2) * 0.12
	_info.text = status_text()
	_info.visible = status != Status.NEUTRAL or absf(control) > 0.01
