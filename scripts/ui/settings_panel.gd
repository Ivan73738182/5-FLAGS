class_name SettingsPanel
extends Control
## Settings card: camera sensitivity, invert Y, sound volume and graphics quality.
## Sensitivity, volume and invert apply at once. Quality is read when a round starts.
## Everything is saved to user://settings.cfg when the panel closes.

signal closed

const QUALITY_LABELS := ["LOW · для слабых телефонов", "MEDIUM · средние телефоны", "HIGH · мощные телефоны"]

var _sens_slider: HSlider
var _sens_value: Label
var _volume_slider: HSlider
var _volume_value: Label
var _invert: CheckBox
var _quality: OptionButton


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP

	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.72)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(560, 0)
	card.add_theme_stylebox_override("panel", _box(Color(0.05, 0.06, 0.08, 0.96), Color(1, 1, 1, 0.3), 18, 2))
	center.add_child(card)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 16)
	card.add_child(box)
	box.add_child(_label("НАСТРОЙКИ", 40, Color.WHITE))

	# camera sensitivity
	var sens_row := HBoxContainer.new()
	sens_row.add_theme_constant_override("separation", 12)
	box.add_child(sens_row)
	sens_row.add_child(_label("Чувствительность камеры", 20, Color(0.9, 0.9, 0.9)))
	_sens_value = _label("", 20, Color(1, 0.85, 0.2))
	sens_row.add_child(_sens_value)
	_sens_slider = _slider(0.2, 2.0, 0.05, GameSettings.look_sensitivity)
	box.add_child(_sens_slider)
	_sens_value.text = "%.2f" % GameSettings.look_sensitivity
	_sens_slider.value_changed.connect(_on_sensitivity)
	_sens_slider.drag_ended.connect(_on_drag_ended)

	# sound volume
	var vol_row := HBoxContainer.new()
	vol_row.add_theme_constant_override("separation", 12)
	box.add_child(vol_row)
	vol_row.add_child(_label("Громкость звуков", 20, Color(0.9, 0.9, 0.9)))
	_volume_value = _label("", 20, Color(1, 0.85, 0.2))
	vol_row.add_child(_volume_value)
	_volume_slider = _slider(0.0, 1.0, 0.05, GameSettings.sfx_volume)
	box.add_child(_volume_slider)
	_volume_value.text = "%d%%" % int(round(GameSettings.sfx_volume * 100.0))
	_volume_slider.value_changed.connect(_on_volume)
	_volume_slider.drag_ended.connect(_on_drag_ended)

	# invert Y
	_invert = CheckBox.new()
	_invert.text = "Инвертировать ось Y"
	_invert.add_theme_font_size_override("font_size", 20)
	_invert.button_pressed = GameSettings.invert_y
	_invert.toggled.connect(_on_invert)
	box.add_child(_invert)

	# graphics quality
	box.add_child(_label("Качество графики", 20, Color(0.9, 0.9, 0.9)))
	_quality = OptionButton.new()
	_quality.add_theme_font_size_override("font_size", 20)
	for label in QUALITY_LABELS:
		_quality.add_item(label)
	_quality.select(GameSettings.quality)
	_quality.item_selected.connect(_on_quality)
	box.add_child(_quality)
	box.add_child(_label("Качество применится в следующем раунде.", 16, Color(0.7, 0.7, 0.7)))

	var back := Button.new()
	back.text = "НАЗАД"
	back.custom_minimum_size = Vector2(0, 60)
	back.add_theme_font_size_override("font_size", 24)
	back.add_theme_stylebox_override("normal", _box(Color(0.12, 0.13, 0.15, 0.95), Color(1, 1, 1, 0.35), 14, 2))
	back.add_theme_stylebox_override("hover", _box(Color(0.2, 0.21, 0.24, 0.95), Color(1, 1, 1, 0.6), 14, 2))
	back.pressed.connect(_on_back)
	box.add_child(back)


func _on_sensitivity(value: float) -> void:
	GameSettings.look_sensitivity = value
	_sens_value.text = "%.2f" % value


func _on_volume(value: float) -> void:
	GameSettings.sfx_volume = value
	_volume_value.text = "%d%%" % int(round(value * 100.0))
	Events.settings_changed.emit()


func _on_invert(on: bool) -> void:
	GameSettings.invert_y = on


func _on_quality(index: int) -> void:
	GameSettings.quality = index


func _on_drag_ended(_value_changed: bool) -> void:
	GameSettings.save_settings()


func _on_back() -> void:
	GameSettings.save_settings()
	visible = false
	closed.emit()


func _slider(min_value: float, max_value: float, step: float, value: float) -> HSlider:
	var s := HSlider.new()
	s.min_value = min_value
	s.max_value = max_value
	s.step = step
	s.value = value
	s.custom_minimum_size = Vector2(520, 36)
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
