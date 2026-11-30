class_name Home
extends RefCounted

## Home is the hub (game/hub/Hub.tscn): where the game boots to, and where
## every other mode returns. Modes leave for it through go(), which also says
## where in the hub the pilot arrives.

const SCENE_PATH := "res://game/hub/Hub.tscn"
## Names of the hub map's StartPositions the pilot can arrive at.
const ARRIVE_HANGAR := "Hangar"
const ARRIVE_ROAD := "Road"

## The start position the next hub load uses ("" for the map's first one).
## The hub clears it once used.
static var arrive_at := ""


static func go(command_line_text := "Rebooting System...", at := "") -> void:
	arrive_at = at
	TransitionManager.transition_to(SCENE_PATH, command_line_text)
