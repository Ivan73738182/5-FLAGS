class_name CharacterAnimator
extends Node
## Builds an AnimationPlayer (one shared AnimationLibrary of 15 states) and an AnimationTree
## state machine on a soldier model. Every frame: call request() for the base state,
## call process_anim(), and play_oneshot() for jump / hit / victory / defeat.

const STATES := {
	"idle": {"len": 2.4, "loop": true},
	"walk": {"len": 0.9, "loop": true},
	"run": {"len": 0.66, "loop": true},
	"sprint": {"len": 0.56, "loop": true},
	"crouch": {"len": 1.0, "loop": true},
	"crouch_walk": {"len": 0.9, "loop": true},
	"prone": {"len": 1.0, "loop": true},
	"prone_crawl": {"len": 1.4, "loop": true},
	"jump": {"len": 0.6, "loop": false},
	"land": {"len": 0.45, "loop": false},
	"turn_left": {"len": 0.5, "loop": false},
	"turn_right": {"len": 0.5, "loop": false},
	"hit": {"len": 0.35, "loop": false},
	"victory": {"len": 1.6, "loop": true},
	"defeat": {"len": 1.2, "loop": false},
}

static var _libraries: Dictionary = {}  # skeleton path -> shared AnimationLibrary

var anim_player: AnimationPlayer
var anim_tree: AnimationTree
var _playback: AnimationNodeStateMachinePlayback
var _base := "idle"
var _base_speed := 1.0
var _current := ""
var _oneshot_left := 0.0


func setup(model: Node3D) -> void:
	var skeleton := _find_skeleton(model)
	if skeleton == null:
		push_error("CharacterAnimator: model has no Skeleton3D")
		return
	anim_player = AnimationPlayer.new()
	anim_player.name = "AnimationPlayer"
	model.add_child(anim_player)
	var lib_key := str(model.get_path_to(skeleton))
	if not _libraries.has(lib_key):
		_libraries[lib_key] = _build_library(model, skeleton)
	anim_player.add_animation_library("", _libraries[lib_key])

	anim_tree = AnimationTree.new()
	anim_tree.name = "AnimationTree"
	model.add_child(anim_tree)
	anim_tree.anim_player = anim_tree.get_path_to(anim_player)
	anim_tree.tree_root = _build_state_machine()
	anim_tree.active = true
	_playback = anim_tree.get("parameters/playback") as AnimationNodeStateMachinePlayback
	_playback.start("idle")
	_current = "idle"


func request(state: String, speed_scale: float = 1.0) -> void:
	_base = state
	_base_speed = speed_scale


func play_oneshot(state: String) -> void:
	if _playback == null or not STATES.has(state):
		return
	_oneshot_left = float(STATES[state]["len"])
	_playback.travel(state)
	_current = state
	anim_player.speed_scale = 1.0


## Hard reset (used on respawn): drops a running one-shot and returns to the given state.
func reset(state: String = "idle") -> void:
	_oneshot_left = 0.0
	_base = state
	_base_speed = 1.0
	if _playback != null:
		_playback.travel(state)
		_current = state


## Call every frame. Switches back to the base state when a one-shot has finished.
func process_anim(delta: float) -> void:
	if _playback == null:
		return
	if _oneshot_left > 0.0:
		_oneshot_left -= delta
		return
	anim_player.speed_scale = _base_speed
	if _current != _base:
		_playback.travel(_base)
		_current = _base


func _build_state_machine() -> AnimationNodeStateMachine:
	var sm := AnimationNodeStateMachine.new()
	var names: Array = STATES.keys()
	for n in names:
		var node := AnimationNodeAnimation.new()
		node.animation = n
		sm.add_node(n, node)
	for a in names:
		for b in names:
			if a == b:
				continue
			var tr := AnimationNodeStateMachineTransition.new()
			tr.xfade_time = 0.15
			tr.switch_mode = AnimationNodeStateMachineTransition.SWITCH_MODE_IMMEDIATE
			sm.add_transition(a, b, tr)
	return sm


static func _build_library(model: Node3D, skeleton: Skeleton3D) -> AnimationLibrary:
	var lib := AnimationLibrary.new()
	var base := str(model.get_path_to(skeleton))
	for state in STATES:
		var info: Dictionary = STATES[state]
		var length: float = info["len"]
		var loop: bool = info["loop"]
		var samples := 16 if loop else 8
		var poses: Array[Dictionary] = []
		for s in range(samples + 1):
			poses.append(PoseLibrary.pose_for(state, float(s) / float(samples)))
		var anim := Animation.new()
		anim.length = length
		anim.loop_mode = Animation.LOOP_LINEAR if loop else Animation.LOOP_NONE
		for b in range(skeleton.get_bone_count()):
			var bone := skeleton.get_bone_name(b)
			var rt := anim.add_track(Animation.TYPE_ROTATION_3D)
			anim.track_set_path(rt, NodePath(base + ":" + bone))
			for s in range(samples + 1):
				var e: Vector3 = poses[s].get(bone, Vector3.ZERO)
				anim.track_insert_key(rt, length * float(s) / float(samples), PoseLibrary.quat(e))
		var pt := anim.add_track(Animation.TYPE_POSITION_3D)
		anim.track_set_path(pt, NodePath(base + ":Hips"))
		for s in range(samples + 1):
			var hips: Vector3 = poses[s].get("_hips", Vector3.ZERO)
			anim.track_insert_key(pt, length * float(s) / float(samples), hips)
		lib.add_animation(state, anim)
	return lib


static func _find_skeleton(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node as Skeleton3D
	for child in node.get_children():
		var found := _find_skeleton(child)
		if found:
			return found
	return null
