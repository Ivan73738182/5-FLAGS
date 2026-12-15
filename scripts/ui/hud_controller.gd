class_name HUDController
extends CanvasLayer
## Mobile HUD: team flag counts, match timer, five flag indicators, the flag under the player,
## crosshair, compass, health, ammo, kill feed, hit flash, death screen, pause menu and the
## end-of-round screen. It reads state from the Events bus. The only direct link is the player,
## used for the compass heading.

signal restart_requested
signal menu_requested
signal resume_requested
signal pause_requested

const SETTINGS_SCENE := "res://scenes/settings_panel.tscn"
const TEAM_NAMES := {Teams.WHITE: "НАШ", Teams.YELLOW: "ВАРАГ"}
const FLAG_NAMES := ["A", "B", "C", "D", "E"]
const NEUTRAL := Color(0.22, 0.23, 0.26)
const PANEL_BG := Color(0.05, 0.06, 0.08, 0.80)
const RESPAWN_TIME := 4.0

var player: PlayerController
var _root: Control
var _white_score: Label
var _yellow_score: Label
var _timer_label: Label
var _flag_cells: Dictionary = {}          # point id -> {"style": StyleBoxFlat, "label": Label}
var _hold_banner: Label
var _crosshair: Control
var _spread := 0.0
var _capture_info: Label
var _capture_bar: ProgressBar
var _capture_fill: StyleBoxFlat
var _nearby: CapturePoint = null
var _compass: Control
var _feed: VBoxContainer
var _health_bar: ProgressBar
var _health_fill: StyleBoxFlat
var _health_label: Label
var _ammo_label: Label
var _flash: ColorRect
var _death_panel: Control
var _respawn_label: Label
var _respawn_left := 0.0
var _pause_button: Button
var _pause_panel: Control
var _end_panel: Control
var _end_title: Label
var _end_body: Label
var _settings: SettingsPanel
var _ended := false


func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	_root = Control.new()
	_root.name = "Root"
	_place(_root, Control.PRESET_FULL_RECT, Rect2())
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	_build_top_bar()
	_build_centre()
	_build_corners()
	_build_overlays()

	_settings = (load(SETTINGS_SCENE) as PackedScene).instantiate() as SettingsPanel
	add_child(_settings)
	_settings.visible = false
	_settings.closed.connect(_on_settings_closed)

	Events.capture_progress_changed.connect(_on_capture_progress)
	Events.capture_status_changed.connect(_on_capture_status)
	Events.flags_score_changed.connect(_on_flags_score)
	Events.match_time_changed.connect(_on_time)
	Events.final_hold_changed.connect(_on_final_hold)
	Events.player_health_changed.connect(_on_health)
	Events.player_ammo_changed.connect(_on_ammo)
	Events.player_was_hit.connect(_on_hit)
	Events.player_died.connect(_on_died)
	Events.player_respawned.connect(_on_respawned)
	Events.kill_feed.connect(_on_kill_feed)


func _process(delta: float) -> void:
	if get_tree().paused:
		return
	_spread = maxf(0.0, _spread - delta * 20.0)
	_crosshair.queue_redraw()
	_compass.queue_redraw()
	if _death_panel.visible:
		_respawn_left = maxf(0.0, _respawn_left - delta)
		_respawn_label.text = "Возрождение через %d с" % ceili(_respawn_left)


## Escape key on desktop. The HUD is always processed, so it still gets the key while the tree is paused.
func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo or key.keycode != KEY_ESCAPE:
		return
	if _ended:
		menu_requested.emit()
	elif get_tree().paused:
		resume_requested.emit()
	else:
		pause_requested.emit()
	get_viewport().set_input_as_handled()


func bind_player(p: PlayerController) -> void:
	player = p


## The flag the player stands near (or null). Called by game.gd a few times per second.
func set_nearby_point(p: CapturePoint) -> void:
	_nearby = p
	_refresh_capture_info()


func set_pause_visible(shown: bool) -> void:
	_pause_panel.visible = shown
	_pause_button.visible = not shown
	if not shown:
		_settings.visible = false


func show_end(team: int, player_team: int, stats: Dictionary) -> void:
	_ended = true
	_pause_panel.visible = false
	_settings.visible = false
	_death_panel.visible = false
	_pause_button.visible = false
	_hold_banner.visible = false
	if team == Teams.NONE:
		_end_title.text = "НИЧЬЯ"
		_end_title.add_theme_color_override("font_color", Color.WHITE)
	elif team == player_team:
		_end_title.text = "ПОБЕДА"
		_end_title.add_theme_color_override("font_color", Teams.color_of(team))
	else:
		_end_title.text = "ПОРАЖЕНИЕ"
		_end_title.add_theme_color_override("font_color", Color(0.90, 0.28, 0.25))

	var flags: Dictionary = stats.get("flags", {})
	var seconds: Dictionary = stats.get("flag_seconds", {})
	var captures: Dictionary = stats.get("captures", {})
	var deaths: Dictionary = stats.get("deaths", {})
	var lines := PackedStringArray()
	var winner_text := "никто"
	if team != Teams.NONE:
		winner_text = "%s (%s)" % [TEAM_NAMES[team], Teams.name_of(team)]
	lines.append("Победитель: " + winner_text)
	var reason: String = stats.get("reason", "timeout")
	lines.append("Причина: " + ("все пять флагов удержаны" if reason == "final_hold" else "время вышло"))
	lines.append("Время матча: " + _format_time(float(stats.get("time_played", 0.0))))
	lines.append("Флаги в конце: %s %d · %s %d" % [
		TEAM_NAMES[Teams.WHITE], int(flags.get(Teams.WHITE, 0)),
		TEAM_NAMES[Teams.YELLOW], int(flags.get(Teams.YELLOW, 0))])
	lines.append("Секунд под контролем: %d · %d" % [int(seconds.get(Teams.WHITE, 0.0)), int(seconds.get(Teams.YELLOW, 0.0))])
	lines.append("Захваты: %d · %d" % [int(captures.get(Teams.WHITE, 0)), int(captures.get(Teams.YELLOW, 0))])
	lines.append("Гибели: %d · %d" % [int(deaths.get(Teams.WHITE, 0)), int(deaths.get(Teams.YELLOW, 0))])
	_end_body.text = "\n".join(lines)
	_end_panel.visible = true


# ----------------------------------------------------------------- building the layout

func _build_top_bar() -> void:
	var top := HBoxContainer.new()
	top.alignment = BoxContainer.ALIGNMENT_CENTER
	top.add_theme_constant_override("separation", 6)
	_place(top, Control.PRESET_CENTER_TOP, Rect2(-320, 10, 640, 52))
	_root.add_child(top)

	var white := _score_panel(TEAM_NAMES[Teams.WHITE] + " · WHITE", Teams.color_of(Teams.WHITE))
	top.add_child(white["panel"])
	_white_score = white["value"]

	var timer_panel := PanelContainer.new()
	timer_panel.add_theme_stylebox_override("panel", _box(PANEL_BG, Color(1, 1, 1, 0.25), 10, 1))
	_timer_label = _label("15:00", 30, Color.WHITE)
	timer_panel.add_child(_timer_label)
	top.add_child(timer_panel)

	var yellow := _score_panel("YELLOW · " + TEAM_NAMES[Teams.YELLOW], Teams.color_of(Teams.YELLOW))
	top.add_child(yellow["panel"])
	_yellow_score = yellow["value"]

	var flags := HBoxContainer.new()
	flags.alignment = BoxContainer.ALIGNMENT_CENTER
	flags.add_theme_constant_override("separation", 8)
	_place(flags, Control.PRESET_CENTER_TOP, Rect2(-240, 68, 480, 46))
	_root.add_child(flags)
	for id in FLAG_NAMES.size():
		var cell := PanelContainer.new()
		cell.custom_minimum_size = Vector2(52, 44)
		var style := _box(NEUTRAL, Color(0.6, 0.6, 0.6, 0.8), 10, 2)
		cell.add_theme_stylebox_override("panel", style)
		var letter := _label(FLAG_NAMES[id], 24, Color.WHITE)
		letter.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cell.add_child(letter)
		flags.add_child(cell)
		_flag_cells[id] = {"style": style, "label": letter}

	_hold_banner = _label("", 20, Color.WHITE)
	_hold_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_place(_hold_banner, Control.PRESET_CENTER_TOP, Rect2(-300, 120, 600, 34))
	_hold_banner.visible = false
	_root.add_child(_hold_banner)


func _score_panel(title: String, color: Color) -> Dictionary:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _box(PANEL_BG, color, 10, 2))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	panel.add_child(row)
	row.add_child(_label(title, 20, color))
	var value := _label("0", 30, Color.WHITE)
	row.add_child(value)
	return {"panel": panel, "value": value}


func _build_centre() -> void:
	_crosshair = Control.new()
	_crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place(_crosshair, Control.PRESET_CENTER, Rect2(-40, -40, 80, 80))
	_crosshair.draw.connect(_draw_crosshair)
	_root.add_child(_crosshair)

	_capture_info = _label("", 20, Color.WHITE)
	_capture_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_place(_capture_info, Control.PRESET_CENTER, Rect2(-240, 46, 480, 28))
	_root.add_child(_capture_info)

	_capture_bar = ProgressBar.new()
	_capture_bar.min_value = 0.0
	_capture_bar.max_value = 1.0
	_capture_bar.value = 0.0
	_capture_bar.show_percentage = false
	_capture_fill = _box(Color.WHITE, Color(0, 0, 0, 0), 6, 0)
	_capture_bar.add_theme_stylebox_override("fill", _capture_fill)
	_capture_bar.add_theme_stylebox_override("background", _box(Color(0, 0, 0, 0.45), Color(0, 0, 0, 0), 6, 0))
	_place(_capture_bar, Control.PRESET_CENTER, Rect2(-120, 78, 240, 12))
	_capture_bar.visible = false
	_root.add_child(_capture_bar)


func _build_corners() -> void:
	# compass, top right
	_compass = Control.new()
	_compass.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place(_compass, Control.PRESET_TOP_RIGHT, Rect2(-146, 14, 132, 132))
	_compass.draw.connect(_draw_compass)
	_root.add_child(_compass)

	# kill feed, under the compass
	_feed = VBoxContainer.new()
	_feed.alignment = BoxContainer.ALIGNMENT_BEGIN
	_feed.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place(_feed, Control.PRESET_TOP_RIGHT, Rect2(-360, 156, 346, 180))
	_root.add_child(_feed)

	# pause button, top left
	_pause_button = Button.new()
	_pause_button.text = "II"
	_pause_button.add_theme_font_size_override("font_size", 26)
	_pause_button.add_theme_stylebox_override("normal", _box(PANEL_BG, Color(1, 1, 1, 0.5), 33, 2))
	_pause_button.add_theme_stylebox_override("hover", _box(PANEL_BG, Color(1, 1, 1, 0.8), 33, 2))
	_pause_button.add_theme_stylebox_override("pressed", _box(Color(0.3, 0.28, 0.1, 0.9), Color(1, 0.85, 0.1), 33, 2))
	_place(_pause_button, Control.PRESET_TOP_LEFT, Rect2(16, 14, 66, 66))
	_pause_button.pressed.connect(_emit_pause)
	_root.add_child(_pause_button)

	# health, bottom left
	var health_box := VBoxContainer.new()
	health_box.add_theme_constant_override("separation", 4)
	health_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place(health_box, Control.PRESET_BOTTOM_LEFT, Rect2(16, -96, 320, 80))
	_root.add_child(health_box)
	_health_label = _label("100", 26, Color.WHITE)
	health_box.add_child(_health_label)
	_health_bar = ProgressBar.new()
	_health_bar.min_value = 0.0
	_health_bar.max_value = 100.0
	_health_bar.value = 100.0
	_health_bar.show_percentage = false
	_health_bar.custom_minimum_size = Vector2(300, 14)
	_health_fill = _box(Color.WHITE, Color(0, 0, 0, 0), 6, 0)
	_health_bar.add_theme_stylebox_override("fill", _health_fill)
	_health_bar.add_theme_stylebox_override("background", _box(Color(0, 0, 0, 0.45), Color(0, 0, 0, 0), 6, 0))
	health_box.add_child(_health_bar)

	# ammo, bottom right
	var ammo_box := VBoxContainer.new()
	ammo_box.alignment = BoxContainer.ALIGNMENT_END
	ammo_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place(ammo_box, Control.PRESET_BOTTOM_RIGHT, Rect2(-250, -110, 234, 94))
	_root.add_child(ammo_box)
	var weapon := _label("АВТОМАТ КОЛАШ", 16, Color(0.85, 0.85, 0.85))
	weapon.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ammo_box.add_child(weapon)
	_ammo_label = _label("30 / 90", 40, Color.WHITE)
	_ammo_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ammo_box.add_child(_ammo_label)


func _build_overlays() -> void:
	_flash = ColorRect.new()
	_flash.color = Color(0.8, 0.05, 0.05, 0.0)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place(_flash, Control.PRESET_FULL_RECT, Rect2())
	_root.add_child(_flash)

	# death screen (only the countdown; the game respawns the player itself)
	_death_panel = _full_overlay(Color(0.25, 0.02, 0.02, 0.45), false)
	var death_box := _centred(_death_panel)
	death_box.add_child(_label("ВЫ ВЫБЫЛИ ИЗ СТРОЯ", 30, Color.WHITE))
	_respawn_label = _label("", 22, Color(1, 0.85, 0.3))
	death_box.add_child(_respawn_label)
	_death_panel.visible = false

	# pause menu
	_pause_panel = _full_overlay(Color(0, 0, 0, 0.6), true)
	var pause_box := _centred(_pause_panel)
	pause_box.add_theme_constant_override("separation", 14)
	pause_box.add_child(_label("ПАУЗА", 40, Color.WHITE))
	pause_box.add_child(_button("ПРОДОЛЖИТЬ", _emit_resume))
	pause_box.add_child(_button("НАСТРОЙКИ", _open_settings))
	pause_box.add_child(_button("В МЕНЮ", _emit_menu))
	_pause_panel.visible = false

	# end of round
	_end_panel = _full_overlay(Color(0, 0, 0, 0.72), true)
	var end_center := CenterContainer.new()
	_place(end_center, Control.PRESET_FULL_RECT, Rect2())
	_end_panel.add_child(end_center)
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(520.0, 0.0)
	card.add_theme_stylebox_override("panel", _box(PANEL_BG, Color(1, 1, 1, 0.35), 18, 2))
	end_center.add_child(card)
	var end_box := VBoxContainer.new()
	end_box.add_theme_constant_override("separation", 16)
	card.add_child(end_box)
	_end_title = _label("", 44, Color.WHITE)
	_end_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	end_box.add_child(_end_title)
	_end_body = _label("", 20, Color(0.9, 0.9, 0.9))
	_end_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	end_box.add_child(_end_body)
	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 12)
	buttons.add_child(_button("НОВЫЙ РАУНД", _emit_restart, 230.0))
	buttons.add_child(_button("В МЕНЮ", _emit_menu, 200.0))
	end_box.add_child(buttons)
	_end_panel.visible = false


func _full_overlay(color: Color, blocks_touch: bool) -> Control:
	var overlay := Control.new()
	_place(overlay, Control.PRESET_FULL_RECT, Rect2())
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP if blocks_touch else Control.MOUSE_FILTER_IGNORE
	var dim := ColorRect.new()
	dim.color = color
	dim.mouse_filter = Control.MOUSE_FILTER_STOP if blocks_touch else Control.MOUSE_FILTER_IGNORE
	_place(dim, Control.PRESET_FULL_RECT, Rect2())
	overlay.add_child(dim)
	_root.add_child(overlay)
	return overlay


func _centred(overlay: Control) -> VBoxContainer:
	var center := CenterContainer.new()
	_place(center, Control.PRESET_FULL_RECT, Rect2())
	overlay.add_child(center)
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 10)
	center.add_child(box)
	return box


func _open_settings() -> void:
	_pause_panel.visible = false
	_settings.visible = true


func _on_settings_closed() -> void:
	_settings.visible = false
	_pause_panel.visible = get_tree().paused


func _emit_pause() -> void:
	pause_requested.emit()


func _emit_resume() -> void:
	resume_requested.emit()


func _emit_menu() -> void:
	menu_requested.emit()


func _emit_restart() -> void:
	restart_requested.emit()


# ----------------------------------------------------------------- reactions to events

func _on_capture_progress(point_id: int, control: float) -> void:
	if not _flag_cells.has(point_id):
		return
	var style: StyleBoxFlat = _flag_cells[point_id]["style"]
	var team_color := Teams.color_of(Teams.WHITE) if control >= 0.0 else Teams.color_of(Teams.YELLOW)
	style.bg_color = NEUTRAL.lerp(team_color, minf(1.0, absf(control)))
	style.border_color = team_color
	if _nearby != null and _nearby.point_id == point_id:
		_refresh_capture_info()


func _on_capture_status(point_id: int, _status: int) -> void:
	if _nearby != null and _nearby.point_id == point_id:
		_refresh_capture_info()


func _refresh_capture_info() -> void:
	if _nearby == null:
		_capture_info.text = ""
		_capture_bar.visible = false
		return
	var color := Teams.color_of(Teams.WHITE) if _nearby.control >= 0.0 else Teams.color_of(Teams.YELLOW)
	_capture_info.text = "FLAG %s · %s" % [_nearby.point_name, _nearby.status_text()]
	_capture_info.add_theme_color_override("font_color", color)
	_capture_bar.value = absf(_nearby.control)
	_capture_fill.bg_color = color
	_capture_bar.visible = true


func _on_flags_score(white: int, yellow: int) -> void:
	_white_score.text = str(white)
	_yellow_score.text = str(yellow)


func _on_time(seconds: float) -> void:
	var s := int(ceil(seconds))
	_timer_label.text = "%02d:%02d" % [int(float(s) / 60.0), s % 60]


func _on_final_hold(seconds: float, team: int) -> void:
	if team == Teams.NONE or seconds <= 0.0:
		_hold_banner.visible = false
		return
	_hold_banner.visible = true
	_hold_banner.text = "ФИНАЛЬНЫЙ УДЕРЖ · %s · %d с" % [TEAM_NAMES[team], ceili(seconds)]
	_hold_banner.add_theme_color_override("font_color", Teams.color_of(team))


func _on_health(hp: int) -> void:
	_health_bar.value = hp
	_health_label.text = "ЗДОРОВЬЕ  %d" % hp
	var t := clampf(float(hp) / 100.0, 0.0, 1.0)
	_health_fill.bg_color = Color(1.0, 0.25, 0.20).lerp(Color(0.95, 0.95, 0.95), t)


func _on_ammo(magazine: int, reserve: int) -> void:
	_ammo_label.text = "%d / %d" % [magazine, reserve]
	_spread = 8.0


func _on_hit() -> void:
	_flash.color.a = 0.35
	var tween := create_tween()
	tween.tween_property(_flash, "color:a", 0.0, 0.4)


func _on_died() -> void:
	_respawn_left = RESPAWN_TIME
	_death_panel.visible = true


func _on_respawned() -> void:
	_death_panel.visible = false


func _on_kill_feed(text: String) -> void:
	var line := _label(text, 18, Color(0.95, 0.95, 0.95))
	line.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_feed.add_child(line)
	while _feed.get_child_count() > 5:
		var old := _feed.get_child(0)
		_feed.remove_child(old)
		old.queue_free()
	var tween := line.create_tween()
	tween.tween_interval(4.0)
	tween.tween_property(line, "modulate:a", 0.0, 0.8)
	tween.tween_callback(line.queue_free)


# ----------------------------------------------------------------- drawing

func _draw_crosshair() -> void:
	var c := Vector2(40, 40)
	var gap := 5.0 + _spread
	var arm := 9.0
	var col := Color(1, 1, 1, 0.92)
	_crosshair.draw_line(c + Vector2(-gap - arm, 0), c + Vector2(-gap, 0), col, 2.0)
	_crosshair.draw_line(c + Vector2(gap, 0), c + Vector2(gap + arm, 0), col, 2.0)
	_crosshair.draw_line(c + Vector2(0, -gap - arm), c + Vector2(0, -gap), col, 2.0)
	_crosshair.draw_line(c + Vector2(0, gap), c + Vector2(0, gap + arm), col, 2.0)
	_crosshair.draw_circle(c, 1.5, col)


func _draw_compass() -> void:
	var c := Vector2(66, 66)
	var r := 50.0
	_compass.draw_circle(c, 63.0, Color(0.03, 0.04, 0.05, 0.70))
	_compass.draw_arc(c, r, 0.0, TAU, 48, Color(1, 1, 1, 0.35), 2.0)
	var heading := 0.0
	if player != null:
		heading = fposmod(rad_to_deg(-player.rotation.y), 360.0)
	var font := ThemeDB.fallback_font
	var bearings := {"N": 0.0, "E": 90.0, "S": 180.0, "W": 270.0}
	for letter in bearings:
		var angle := deg_to_rad(float(bearings[letter]) - heading)
		var p := c + Vector2(sin(angle), -cos(angle)) * r
		var col := Color(1.0, 0.85, 0.2) if letter == "N" else Color.WHITE
		_compass.draw_string(font, p + Vector2(-6, 6), letter, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, col)
	# fixed pointer at the top shows where the player looks
	_compass.draw_colored_polygon(PackedVector2Array([
		c + Vector2(0, -r - 2), c + Vector2(-6, -r - 14), c + Vector2(6, -r - 14),
	]), Color(1.0, 0.85, 0.2))


# ----------------------------------------------------------------- small helpers

func _button(text: String, on_press: Callable, width: float = 300.0) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(width, 60)
	b.add_theme_font_size_override("font_size", 24)
	b.add_theme_color_override("font_color", Color(0.97, 0.97, 0.97))
	b.add_theme_stylebox_override("normal", _box(Color(0.12, 0.13, 0.15, 0.92), Color(1, 1, 1, 0.35), 14, 2))
	b.add_theme_stylebox_override("hover", _box(Color(0.20, 0.21, 0.24, 0.95), Color(1, 1, 1, 0.6), 14, 2))
	b.add_theme_stylebox_override("pressed", _box(Color(0.30, 0.28, 0.10, 0.95), Color(1, 0.85, 0.1, 0.9), 14, 2))
	b.pressed.connect(on_press)
	return b


func _label(text: String, font_size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("outline_size", 4)
	return l


func _box(bg: Color, border: Color, radius: int, border_width: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_width)
	sb.set_corner_radius_all(radius)
	return sb


func _place(c: Control, preset: int, box: Rect2) -> void:
	c.set_anchors_preset(preset)
	c.offset_left = box.position.x
	c.offset_top = box.position.y
	c.offset_right = box.end.x
	c.offset_bottom = box.end.y


func _format_time(seconds: float) -> String:
	var s := int(round(seconds))
	return "%02d:%02d" % [int(float(s) / 60.0), s % 60]
