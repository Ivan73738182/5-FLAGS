class_name MobileInput
extends Control
## On-screen controls for phones. Left thumb = move joystick. Swipes on the right half = look.
## Buttons on the right = fire, jump, aim, sprint, crouch, prone, reload.
## Every touch is routed by where it starts, so buttons and the look area never fight.

signal button_pressed(button: String)

const BUTTONS := {
	"fire": Vector2(0.86, 0.80),
	"jump": Vector2(0.95, 0.58),
	"aim": Vector2(0.77, 0.60),
	"sprint": Vector2(0.95, 0.38),
	"crouch": Vector2(0.80, 0.93),
	"prone": Vector2(0.92, 0.93),
	"reload": Vector2(0.66, 0.93),
}
const LABELS := {
	"fire": "ОГОНЬ", "jump": "ПРЫЖОК", "aim": "ПРИЦЕЛ", "sprint": "БЕГ",
	"crouch": "ПРИСЕД", "prone": "ЛЁЖА", "reload": "ПЕРЕЗ",
}
const PAUSE_ZONE := Rect2(0.0, 0.0, 0.14, 0.2)  # fractions of the screen, top-left (pause button)

var move_vector := Vector2.ZERO  # x: right, y: forward (joystick up)
var enabled := true

var _look_pixels := Vector2.ZERO
var _joy_index := -1
var _joy_center := Vector2.ZERO
var _joy_radius := 100.0
var _joy_knob := Vector2.ZERO
var _look_index := -1
var _held: Dictionary = {}          # button -> touch index
var _press_flag: Dictionary = {}    # button -> true until consume_press()
var _centers: Dictionary = {}       # button -> pixel centre
var _button_radius := 60.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	resized.connect(_layout)
	_layout()


func _layout() -> void:
	var s := size
	_button_radius = minf(s.x, s.y) * 0.075
	_joy_center = Vector2(s.x * 0.14, s.y * 0.70)
	_joy_radius = minf(s.x, s.y) * 0.16
	for key in BUTTONS:
		var f: Vector2 = BUTTONS[key]
		_centers[key] = Vector2(s.x * f.x, s.y * f.y)
	queue_redraw()


func _input(event: InputEvent) -> void:
	if not enabled:
		return
	if event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		if t.pressed:
			_touch_down(t.index, t.position)
		else:
			_touch_up(t.index)
	elif event is InputEventScreenDrag:
		var d := event as InputEventScreenDrag
		if d.index == _joy_index:
			_update_joy(d.position)
		elif d.index == _look_index:
			_look_pixels += d.relative


func _touch_down(index: int, pos: Vector2) -> void:
	var zone := Rect2(PAUSE_ZONE.position * size, PAUSE_ZONE.size * size)
	if zone.has_point(pos):
		return
	for key in _centers:
		var c: Vector2 = _centers[key]
		if pos.distance_to(c) <= _button_radius * 1.25:
			_held[key] = index
			_press_flag[key] = true
			button_pressed.emit(key)
			return
	if _joy_index == -1 and pos.distance_to(_joy_center) <= _joy_radius * 1.6:
		_joy_index = index
		_update_joy(pos)
		return
	if _look_index == -1 and pos.x > size.x * 0.45:
		_look_index = index


func _touch_up(index: int) -> void:
	if index == _joy_index:
		_joy_index = -1
		_joy_knob = Vector2.ZERO
		move_vector = Vector2.ZERO
	if index == _look_index:
		_look_index = -1
	for key in _held.keys():
		if _held[key] == index:
			_held.erase(key)


func _update_joy(pos: Vector2) -> void:
	var v := pos - _joy_center
	if v.length() > _joy_radius:
		v = v.normalized() * _joy_radius
	_joy_knob = v
	var m := v / _joy_radius
	if m.length() < 0.12:
		m = Vector2.ZERO
	move_vector = Vector2(m.x, -m.y)


## Returns swipe pixels since the last call (the player turns them into camera rotation).
func consume_look() -> Vector2:
	var r := _look_pixels
	_look_pixels = Vector2.ZERO
	return r


func is_held(button: String) -> bool:
	return _held.has(button)


## True once per press of the button.
func consume_press(button: String) -> bool:
	if _press_flag.get(button, false):
		_press_flag[button] = false
		return true
	return false


func reset_state() -> void:
	_held.clear()
	_press_flag.clear()
	_look_pixels = Vector2.ZERO
	_joy_index = -1
	_look_index = -1
	move_vector = Vector2.ZERO
	_joy_knob = Vector2.ZERO


func _process(_delta: float) -> void:
	if enabled and is_visible_in_tree():
		queue_redraw()


func _draw() -> void:
	if not enabled:
		return
	var font := ThemeDB.fallback_font
	draw_arc(_joy_center, _joy_radius, 0.0, TAU, 48, Color(1, 1, 1, 0.35), 3.0)
	draw_circle(_joy_center + _joy_knob, _joy_radius * 0.38, Color(1, 1, 1, 0.28))
	for key in _centers:
		var c: Vector2 = _centers[key]
		var held: bool = _held.has(key)
		var fill := Color(1.0, 0.82, 0.12, 0.45) if held else Color(0.08, 0.09, 0.11, 0.55)
		draw_circle(c, _button_radius, fill)
		draw_arc(c, _button_radius, 0.0, TAU, 40, Color(1, 1, 1, 0.6), 2.0)
		draw_string(font, c + Vector2(-_button_radius, 5.0), String(LABELS[key]),
			HORIZONTAL_ALIGNMENT_CENTER, _button_radius * 2.0, 14, Color(1, 1, 1, 0.92))
