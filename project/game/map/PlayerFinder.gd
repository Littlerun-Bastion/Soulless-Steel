@tool
class_name PlayerFinder
extends RefCounted

# Finds the player's mecha for a map node that needs it every frame (the
# talls, overheads, prop layers, landmarks). Each node keeps its own finder
# and calls find(self). The answer is kept for LOOKUP_TIME s, because walking
# the "mecha" group every frame is a waste for one node that rarely changes;
# a player that is gone is looked up again at once.

const LOOKUP_TIME := 1.0

var _player: Node2D = null
var _time_left := 0.0


## The player's mecha, or null when there is none. `from` is the node asking.
func find(from: Node) -> Node2D:
	_time_left -= from.get_process_delta_time()
	if _time_left > 0.0 and is_instance_valid(_player) and _player.is_inside_tree():
		return _player
	_time_left = LOOKUP_TIME
	_player = null
	for mech in from.get_tree().get_nodes_in_group("mecha"):
		if mech is Node2D and mech.has_method("is_player") and mech.is_player():
			_player = mech
			break
	return _player
