extends Node
## Player settings and quality profiles (autoload "GameSettings"). Saved to user://settings.cfg.

const PATH := "user://settings.cfg"
const QUALITY_NAMES := ["LOW", "MEDIUM", "HIGH"]

var look_sensitivity: float = 1.0   # 0.2 .. 2.0
var invert_y: bool = false
var sfx_volume: float = 0.8         # 0 .. 1
var quality: int = 1                # 0 LOW, 1 MEDIUM, 2 HIGH


func _ready() -> void:
	load_settings()


func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		return
	look_sensitivity = clampf(float(cfg.get_value("controls", "look_sensitivity", look_sensitivity)), 0.2, 2.0)
	invert_y = bool(cfg.get_value("controls", "invert_y", invert_y))
	sfx_volume = clampf(float(cfg.get_value("audio", "sfx_volume", sfx_volume)), 0.0, 1.0)
	quality = clampi(int(cfg.get_value("graphics", "quality", quality)), 0, 2)


func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("controls", "look_sensitivity", look_sensitivity)
	cfg.set_value("controls", "invert_y", invert_y)
	cfg.set_value("audio", "sfx_volume", sfx_volume)
	cfg.set_value("graphics", "quality", quality)
	cfg.save(PATH)
	Events.settings_changed.emit()


## Numbers for each quality level. Read by game.gd, map_builder.gd and the match setup.
func profile() -> Dictionary:
	match quality:
		0:
			return {"shadows": false, "shadow_size": 1024, "msaa": Viewport.MSAA_DISABLED,
				"render_scale": 0.75, "view_distance": 220.0, "bots_per_team": 2, "trees": 40}
		2:
			return {"shadows": true, "shadow_size": 4096, "msaa": Viewport.MSAA_2X,
				"render_scale": 1.0, "view_distance": 420.0, "bots_per_team": 4, "trees": 110}
	return {"shadows": true, "shadow_size": 2048, "msaa": Viewport.MSAA_DISABLED,
		"render_scale": 0.9, "view_distance": 320.0, "bots_per_team": 3, "trees": 70}
