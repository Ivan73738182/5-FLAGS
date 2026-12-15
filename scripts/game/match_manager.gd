class_name MatchManager
extends Node
## Round rules.
## - The round lasts 15 minutes.
## - A team that holds all five flags starts a final hold of 12 s. If the other team takes back
##   even one flag, the hold resets.
## - At the timeout the team with more flags wins. A tie goes to the team with more flag-seconds.
##   If that is also tied, the round is a draw.
## Emits Events.match_time_changed, Events.final_hold_changed and Events.match_ended.

const MATCH_LENGTH := 900.0
const FINAL_HOLD := 12.0

var captures: CaptureManager
var time_left := MATCH_LENGTH
var running := false
var winner: int = Teams.NONE
var hold_team: int = Teams.NONE
var hold_left := FINAL_HOLD
var deaths: Dictionary = {Teams.WHITE: 0, Teams.YELLOW: 0}
var captures_made: Dictionary = {Teams.WHITE: 0, Teams.YELLOW: 0}


func setup(capture_manager: CaptureManager) -> void:
	captures = capture_manager
	Events.point_owner_changed.connect(_on_owner_changed)


func start_match() -> void:
	time_left = MATCH_LENGTH
	running = true
	winner = Teams.NONE
	hold_team = Teams.NONE
	hold_left = FINAL_HOLD
	deaths = {Teams.WHITE: 0, Teams.YELLOW: 0}
	captures_made = {Teams.WHITE: 0, Teams.YELLOW: 0}
	Events.match_time_changed.emit(time_left)
	Events.final_hold_changed.emit(0.0, Teams.NONE)


func register_death(team: int) -> void:
	deaths[team] = int(deaths[team]) + 1


func _process(delta: float) -> void:
	if not running or captures == null:
		return
	time_left = maxf(0.0, time_left - delta)
	Events.match_time_changed.emit(time_left)
	_check_final_hold(delta)
	if running and time_left <= 0.0:
		_end_by_timeout()


func _check_final_hold(delta: float) -> void:
	var holder: int = Teams.NONE
	if captures.owns_all(Teams.WHITE):
		holder = Teams.WHITE
	elif captures.owns_all(Teams.YELLOW):
		holder = Teams.YELLOW

	if holder == Teams.NONE:
		if hold_team != Teams.NONE or hold_left < FINAL_HOLD:
			hold_team = Teams.NONE
			hold_left = FINAL_HOLD
			Events.final_hold_changed.emit(0.0, Teams.NONE)
		return

	if holder != hold_team:
		hold_team = holder
		hold_left = FINAL_HOLD
	hold_left = maxf(0.0, hold_left - delta)
	Events.final_hold_changed.emit(hold_left, hold_team)
	if hold_left <= 0.0:
		_end(hold_team, "final_hold")


func _end_by_timeout() -> void:
	var white_flags := captures.count_owned(Teams.WHITE)
	var yellow_flags := captures.count_owned(Teams.YELLOW)
	var result: int = Teams.NONE
	if white_flags != yellow_flags:
		result = Teams.WHITE if white_flags > yellow_flags else Teams.YELLOW
	else:
		var white_time: float = captures.flag_seconds[Teams.WHITE]
		var yellow_time: float = captures.flag_seconds[Teams.YELLOW]
		if white_time != yellow_time:
			result = Teams.WHITE if white_time > yellow_time else Teams.YELLOW
	_end(result, "timeout")


func _end(team: int, reason: String) -> void:
	if not running:
		return
	running = false
	winner = team
	captures.freeze_all()
	var stats := {
		"reason": reason,
		"time_played": MATCH_LENGTH - time_left,
		"flags": {Teams.WHITE: captures.count_owned(Teams.WHITE), Teams.YELLOW: captures.count_owned(Teams.YELLOW)},
		"flag_seconds": {Teams.WHITE: captures.flag_seconds[Teams.WHITE], Teams.YELLOW: captures.flag_seconds[Teams.YELLOW]},
		"deaths": deaths.duplicate(),
		"captures": captures_made.duplicate(),
	}
	Events.match_ended.emit(team, stats)


func _on_owner_changed(_point_id: int, team: int) -> void:
	if running and team != Teams.NONE:
		captures_made[team] = int(captures_made[team]) + 1
