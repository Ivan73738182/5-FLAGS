extends Node3D
## Root of one round. Builds the world, spawns the player and the bots, connects the systems
## through signals (Events autoload), and handles pause, the end of the round, restart and
## return to the menu. Nothing in here knows how a flag is captured or how a bot thinks.

const PLAYER_SCENE := "res://scenes/player.tscn"
const SOLDIER_SCENE := "res://scenes/soldier.tscn"
const HUD_SCENE := "res://scenes/hud.tscn"
const MENU_SCENE := "res://scenes/main.tscn"
const RESPAWN_PLAYER := 4.0
const RESPAWN_BOT := 6.0
const NEARBY_RANGE := 26.0

var profile: Dictionary = {}
var map: MapBuilder
var captures: CaptureManager
var teams: TeamManager
var match_mgr: MatchManager
var player: PlayerController
var bots: Array[Soldier] = []
var hud: HUDController
var mobile: MobileInput
var sun: DirectionalLight3D
var _nearby_timer := 0.0
var _round_over := false


func _ready() -> void:
	profile = GameSettings.profile()
	_build_environment()

	map = MapBuilder.new()
	map.name = "Map"
	add_child(map)
	var layout: Dictionary = map.build(profile)

	var flags_root := Node3D.new()
	flags_root.name = "Flags"
	add_child(flags_root)
	captures = CaptureManager.new()
	captures.name = "CaptureManager"
	add_child(captures)
	captures.setup(layout["flags"], flags_root)

	teams = TeamManager.new()
	teams.name = "TeamManager"
	add_child(teams)
	teams.setup(layout["spawns"])

	match_mgr = MatchManager.new()
	match_mgr.name = "MatchManager"
	add_child(match_mgr)
	match_mgr.setup(captures)

	var input_layer := CanvasLayer.new()
	input_layer.name = "InputLayer"
	input_layer.layer = 5
	add_child(input_layer)
	mobile = MobileInput.new()
	mobile.name = "MobileInput"
	input_layer.add_child(mobile)

	hud = (load(HUD_SCENE) as PackedScene).instantiate() as HUDController
	hud.name = "HUD"
	add_child(hud)
	hud.restart_requested.connect(_restart_round)
	hud.menu_requested.connect(_to_menu)
	hud.resume_requested.connect(_set_paused.bind(false))
	hud.pause_requested.connect(_set_paused.bind(true))

	Events.match_ended.connect(_on_match_ended)
	Events.player_died.connect(_on_player_died)
	Events.point_owner_changed.connect(_on_point_owner_changed)

	_spawn_player()
	_spawn_bots()
	hud.bind_player(player)
	match_mgr.start_match()
	Sfx.start_ambient()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	Events.kill_feed.emit("Раунд начался: захватите все пять флагов")


func _process(delta: float) -> void:
	_nearby_timer -= delta
	if _nearby_timer > 0.0 or _round_over:
		return
	_nearby_timer = 0.2
	if player.is_alive():
		hud.set_nearby_point(captures.nearest_point(player.global_position, NEARBY_RANGE))
	else:
		hud.set_nearby_point(null)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_on_back_pressed()
	elif what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		if match_mgr != null and match_mgr.running and not get_tree().paused:
			_set_paused(true)


func _on_back_pressed() -> void:
	if _round_over:
		_to_menu()
	else:
		_set_paused(not get_tree().paused)


func _set_paused(paused: bool) -> void:
	if _round_over:
		return
	get_tree().paused = paused
	hud.set_pause_visible(paused)
	mobile.reset_state()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if paused else Input.MOUSE_MODE_CAPTURED


# ----------------------------------------------------------------- spawning

func _spawn_player() -> void:
	player = (load(PLAYER_SCENE) as PackedScene).instantiate() as PlayerController
	player.name = "Player"
	add_child(player)
	player.team = Teams.WHITE
	player.mobile = mobile
	var spawn: Dictionary = teams.pick_spawn(Teams.WHITE, _enemy_positions(Teams.WHITE))
	player.respawn(spawn["pos"], spawn["yaw"])
	teams.play_spawn_effect(self, spawn["pos"], Teams.WHITE)


func _spawn_bots() -> void:
	var scene := load(SOLDIER_SCENE) as PackedScene
	var per_team: int = int(profile.get("bots_per_team", 3))
	for team in [Teams.WHITE, Teams.YELLOW]:
		for i in per_team:
			var bot := scene.instantiate() as Soldier
			bot.name = "Bot_%s_%d" % [Teams.name_of(team), i]
			add_child(bot)
			var spawn: Dictionary = teams.pick_spawn(team, _enemy_positions(team))
			bot.setup(team, spawn["pos"], spawn["yaw"], captures)
			bot.died.connect(_on_bot_died)
			bots.append(bot)
			teams.play_spawn_effect(self, spawn["pos"], team)


func _enemy_positions(team: int) -> Array:
	var out: Array = []
	for node in get_tree().get_nodes_in_group("combatants"):
		var body := node as Node3D
		if body == null or not body.has_method("get_team"):
			continue
		if body.call("get_team") != team and body.call("is_alive"):
			out.append(body.global_position)
	return out


# ----------------------------------------------------------------- reactions to events

func _on_player_died() -> void:
	match_mgr.register_death(player.get_team())
	Events.kill_feed.emit("Вы выбыли из строя")
	if match_mgr.running:
		get_tree().create_timer(RESPAWN_PLAYER, false).timeout.connect(_respawn_player)


func _respawn_player() -> void:
	if not match_mgr.running or player.is_alive():
		return
	var spawn: Dictionary = teams.pick_spawn(player.get_team(), _enemy_positions(player.get_team()))
	player.respawn(spawn["pos"], spawn["yaw"])
	teams.play_spawn_effect(self, spawn["pos"], player.get_team())


func _on_bot_died(soldier: Soldier) -> void:
	var team := soldier.get_team()
	match_mgr.register_death(team)
	Events.kill_feed.emit("%s: солдат выбыл" % Teams.name_of(team))
	if match_mgr.running:
		get_tree().create_timer(RESPAWN_BOT, false).timeout.connect(_respawn_bot.bind(soldier))


func _respawn_bot(bot: Soldier) -> void:
	if not is_instance_valid(bot) or not match_mgr.running or bot.is_alive():
		return
	var team := bot.get_team()
	var spawn: Dictionary = teams.pick_spawn(team, _enemy_positions(team))
	bot.respawn(spawn["pos"], spawn["yaw"])
	teams.play_spawn_effect(self, spawn["pos"], team)


func _on_point_owner_changed(point_id: int, team: int) -> void:
	var point := captures.get_point(point_id)
	var letter := point.point_name if point != null else "?"
	Events.kill_feed.emit("%s захватил флаг %s" % [Teams.name_of(team), letter])


func _on_match_ended(team: int, stats: Dictionary) -> void:
	_round_over = true
	mobile.enabled = false
	mobile.reset_state()
	player.set_physics_process(false)
	player.set_process(false)
	player.set_process_unhandled_input(false)
	for bot in bots:
		if is_instance_valid(bot) and bot.is_alive():
			bot.end_round(bot.get_team() == team)
	if team == Teams.NONE:
		Sfx.play("state")
	elif team == player.get_team():
		Sfx.play("win")
	else:
		Sfx.play("lose")
	Sfx.stop_ambient()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	hud.show_end(team, player.get_team(), stats)


func _restart_round() -> void:
	get_tree().paused = false
	Sfx.stop_ambient()
	get_tree().reload_current_scene()


func _to_menu() -> void:
	get_tree().paused = false
	Sfx.stop_ambient()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().change_scene_to_file(MENU_SCENE)


# ----------------------------------------------------------------- environment

func _build_environment() -> void:
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.30, 0.50, 0.76)
	sky_mat.sky_horizon_color = Color(0.70, 0.78, 0.84)
	sky_mat.ground_horizon_color = Color(0.60, 0.64, 0.62)
	sky_mat.ground_bottom_color = Color(0.24, 0.26, 0.21)
	var sky := Sky.new()
	sky.sky_material = sky_mat

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.8
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_light_color = Color(0.70, 0.78, 0.84)
	env.fog_density = 0.0016 if float(profile.get("view_distance", 320.0)) > 300.0 else 0.0026
	var world := WorldEnvironment.new()
	world.name = "WorldEnvironment"
	world.environment = env
	add_child(world)

	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-52.0, -35.0, 0.0)
	sun.light_energy = 1.1
	sun.light_color = Color(1.0, 0.95, 0.86)
	sun.shadow_enabled = bool(profile.get("shadows", true))
	sun.directional_shadow_max_distance = 90.0
	add_child(sun)

	RenderingServer.directional_shadow_atlas_set_size(int(profile.get("shadow_size", 2048)), true)
	var vp := get_viewport()
	vp.scaling_3d_scale = float(profile.get("render_scale", 1.0))
	vp.msaa_3d = profile.get("msaa", Viewport.MSAA_DISABLED)
