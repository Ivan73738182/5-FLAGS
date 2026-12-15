extends Node
## Global signal bus (autoload "Events"). Systems talk through these signals,
## so no script needs a direct reference to HUD, match or capture code.

signal capture_status_changed(point_id: int, status: int)
signal capture_progress_changed(point_id: int, control: float)
signal point_owner_changed(point_id: int, owner_team: int)
signal flags_score_changed(white_flags: int, yellow_flags: int)
signal match_time_changed(seconds_left: float)
signal final_hold_changed(seconds_left: float, team: int)
signal match_ended(winner_team: int, stats: Dictionary)
signal player_health_changed(hp: int)
signal player_ammo_changed(magazine: int, reserve: int)
signal player_died()
signal player_respawned()
signal player_was_hit()
signal kill_feed(text: String)
signal settings_changed()
