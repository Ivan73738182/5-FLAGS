class_name Teams
extends RefCounted
## Team ids and helpers shared by every system. Team 0 means "nobody".

const NONE := 0
const WHITE := 1
const YELLOW := 2


static func name_of(team: int) -> String:
	match team:
		WHITE:
			return "WHITE"
		YELLOW:
			return "YELLOW"
	return "NONE"


static func color_of(team: int) -> Color:
	match team:
		WHITE:
			return Color(0.96, 0.96, 0.96)
		YELLOW:
			return Color(1.0, 0.82, 0.12)
	return Color(0.5, 0.5, 0.5)


static func opponent(team: int) -> int:
	return YELLOW if team == WHITE else WHITE
