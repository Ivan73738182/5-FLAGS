extends SceneTree
## Headless smoke test for CI. Starts one round on the LOW profile, runs 600 frames and checks
## that the main systems exist and are running. Any failed check makes the job fail.
## Run with: godot --headless --script res://tools/smoke_test.gd

const FRAMES := 600

var _frames := 0
var _game: Node = null
var _failures := 0


func _initialize() -> void:
	GameSettings.quality = 0
	_game = (load("res://scenes/game.tscn") as PackedScene).instantiate()
	root.add_child(_game)


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames == FRAMES:
		var captures = _game.get("captures")
		var player = _game.get("player")
		_check(captures != null and captures.points.size() == 5, "five flags exist")
		_check(player != null and player.is_alive(), "player is alive")
		_check(_game.get("bots").size() == 4, "LOW profile spawns 2 bots per team")
		_check(_game.get("match_mgr") != null and _game.get("match_mgr").running, "match is running")
		_check(_game.get("hud") != null, "HUD exists")
		print("SMOKE: %d failure(s) after %d frames" % [_failures, FRAMES])
		quit(1 if _failures > 0 else 0)
	return false


func _check(ok: bool, label: String) -> void:
	if ok:
		print("OK    " + label)
	else:
		_failures += 1
		printerr("FAIL  " + label)
