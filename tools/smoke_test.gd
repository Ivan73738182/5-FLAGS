extends SceneTree
## Headless smoke test for CI. Starts one round on the LOW profile, runs 600 frames and checks
## that the main systems exist and are running. Any failed check makes the job fail.
## Run with: godot --headless --script res://tools/smoke_test.gd
##
## This file is started with --script, and Godot compiles it before the autoload singletons are
## registered. So the autoloads are never used here as bare names. They are looked up through the
## root node once the first frame has started (see _start_round).

const FRAMES := 600
const AUTOLOADS := ["Events", "GameSettings", "Sfx"]

var _frames := 0
var _game: Node = null
var _failures := 0


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames == 1:
		_start_round()
	elif _frames == FRAMES:
		_finish()
	return false


func _start_round() -> void:
	for autoload_name in AUTOLOADS:
		_check(root.get_node_or_null(NodePath(autoload_name)) != null, "autoload %s is running" % autoload_name)
	var settings := root.get_node_or_null(NodePath("GameSettings"))
	if settings != null:
		settings.set("quality", 0)  # LOW profile: no shadows, 2 bots per team
	var scene := load("res://scenes/game.tscn") as PackedScene
	_check(scene != null, "game scene loads")
	if scene == null:
		_finish()
		return
	_game = scene.instantiate()
	root.add_child(_game)


func _finish() -> void:
	if _game != null:
		var captures = _game.get("captures")
		var player = _game.get("player")
		var bots = _game.get("bots")
		var match_mgr = _game.get("match_mgr")
		_check(captures != null and captures.points.size() == 5, "five flags exist")
		_check(player != null and player.is_alive(), "player is alive")
		_check(bots != null and bots.size() == 4, "LOW profile spawns 2 bots per team")
		_check(match_mgr != null and match_mgr.running, "match is running")
		_check(_game.get("hud") != null, "HUD exists")
	print("SMOKE: %d failure(s) after %d frames" % [_failures, _frames])
	quit(1 if _failures > 0 else 0)


func _check(ok: bool, label: String) -> void:
	if ok:
		print("OK    " + label)
	else:
		_failures += 1
		printerr("FAIL  " + label)
