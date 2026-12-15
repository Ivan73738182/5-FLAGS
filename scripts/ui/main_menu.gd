extends Control
## Main menu: start a round, open the settings card, or quit.

const GAME_SCENE := "res://scenes/game.tscn"
const SETTINGS_SCENE := "res://scenes/settings_panel.tscn"

var _settings: SettingsPanel


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)

	var bg := ColorRect.new()
	bg.color = Color(0.04, 0.05, 0.07)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	# two thin accent bars: white (WHITE team) and yellow (YELLOW team)
	var white_bar := ColorRect.new()
	white_bar.color = Color(0.95, 0.95, 0.95)
	white_bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	white_bar.offset_bottom = 6.0
	white_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(white_bar)
	var yellow_bar := ColorRect.new()
	yellow_bar.color = Color(1.0, 0.82, 0.12)
	yellow_bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	yellow_bar.offset_top = -6.0
	yellow_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(yellow_bar)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 14)
	center.add_child(box)

	var title := _label("5 FLAGS", 76, Color.WHITE)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var subtitle := _label("ЗАХВАТИ ВСЕ ПЯТЬ ФЛАГОВ", 20, Color(1.0, 0.85, 0.25))
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(subtitle)
	box.add_child(_spacer(26.0))

	box.add_child(_button("ИГРАТЬ", _on_play, true))
	box.add_child(_button("НАСТРОЙКИ", _on_settings, false))
	box.add_child(_button("ВЫХОД", _on_quit, false))

	var footer := _label("Версия 0.1.0 · локальные боты · сетевой режим пока не подключён", 14, Color(0.6, 0.6, 0.6))
	footer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	footer.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	footer.offset_top = -40.0
	footer.offset_bottom = -14.0
	footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(footer)

	_settings = (load(SETTINGS_SCENE) as PackedScene).instantiate() as SettingsPanel
	add_child(_settings)
	_settings.visible = false


func _on_play() -> void:
	get_tree().change_scene_to_file(GAME_SCENE)


func _on_settings() -> void:
	_settings.visible = true


func _on_quit() -> void:
	get_tree().quit()


func _button(text: String, on_press: Callable, primary: bool) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(320, 68 if primary else 60)
	b.add_theme_font_size_override("font_size", 28 if primary else 24)
	var border := Color(1.0, 0.82, 0.12) if primary else Color(1, 1, 1, 0.35)
	var fill := Color(0.16, 0.14, 0.04, 0.95) if primary else Color(0.10, 0.11, 0.13, 0.95)
	b.add_theme_color_override("font_color", Color.WHITE)
	b.add_theme_stylebox_override("normal", _box(fill, border, 16, 2))
	b.add_theme_stylebox_override("hover", _box(fill.lightened(0.12), border, 16, 2))
	b.add_theme_stylebox_override("pressed", _box(Color(0.3, 0.26, 0.06, 0.95), Color(1.0, 0.85, 0.2), 16, 2))
	b.pressed.connect(on_press)
	return b


func _spacer(height: float) -> Control:
	var s := Control.new()
	s.custom_minimum_size = Vector2(0, height)
	return s


func _label(text: String, font_size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	return l


func _box(bg: Color, border: Color, radius: int, border_width: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_width)
	sb.set_corner_radius_all(radius)
	return sb
