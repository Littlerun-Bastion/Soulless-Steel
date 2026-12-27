class_name SalvagePickup
extends Node2D

# The node of one SalvageField source that is picked up, not searched (the
# pieces of a destroyed car): Interact moves everything that fits straight
# into the player's cargo, with no window. What doesn't fit stays. The field
# makes and frees the node and owns its inventory.
#
# With no window to show it, the mech reports what was taken (take(), which a
# Carcass uses too): a line on the HUD (Player.salvaged), the whole list in
# the log, and a sound.
#
# Needs a child Area2D named InteractArea (the field adds it): the player
# coming into it can use the pickup (Mecha.add_interactable).

signal picked_up(pickup: SalvagePickup, moved: int)

## How many kinds of item the HUD line names; the log has them all.
const NOTICE_ITEMS := 2
const CARGO_FULL := "CARGO FULL"
## Placeholders.
const TAKEN_SFX := "confirm"
const FULL_SFX := "deny_softer"

## The field's index of the source this node stands for.
var source_index := -1
var inventory: Inventory = null
var display_name := ""
var interact_verb := "PICK UP"
## Never open: a pickup has no window (InteractPrompt hides open things).
var is_open := false

var _player: Node = null


func _ready() -> void:
	add_to_group("interactable")
	var area := get_node_or_null("InteractArea") as Area2D
	if area != null:
		area.body_entered.connect(_on_body_entered)
		area.body_exited.connect(_on_body_exited)


func _exit_tree() -> void:
	if is_instance_valid(_player):
		_player.remove_interactable(self)
	_player = null


func interact(by: Node) -> void:
	if by == null or not by.has_method("is_player") or not by.is_player():
		return
	var cargo: Inventory = by.get("mech_inventory")
	if cargo == null or inventory == null:
		return
	var moved := take(inventory, by, display_name)
	picked_up.emit(self, moved)


# Moves everything that fits from `from` into the player's cargo and reports
# it (see the top). Returns how many stacks moved. Says nothing when there
# was nothing to take.
static func take(from: Inventory, player: Node, source_name: String) -> int:
	var before := from.get_stacks()
	if before.is_empty():
		return 0
	var moved := from.transfer_all_to(player.get("mech_inventory"))
	var left := from.get_stacks()
	var taken := {}  # item name -> how many
	for stack in before:
		if not left.has(stack):
			var item_name: String = stack.get_display_name()
			taken[item_name] = int(taken.get(item_name, 0)) + stack.quantity
	var source := source_name.left(1).to_upper() + source_name.substr(1).to_lower()
	if moved == 0:
		MechLog.write("LOT", "Cargo full: %s left behind" % source.to_lower(), MechLog.Kind.LOOT, true)
	else:
		MechLog.write("LOT", "%s: %s%s" % [source, ", ".join(_amounts(taken)),
				"" if left.is_empty() else " (cargo full, the rest left behind)"], MechLog.Kind.LOOT)
	AudioManager.play_sfx(TAKEN_SFX if moved > 0 else FULL_SFX)
	if player.has_signal("salvaged"):
		player.emit_signal("salvaged", notice_text(taken, not left.is_empty()))
	return moved


# The HUD line: "SALVAGED · SCRAP METAL ×2 · CAR BATTERY · +2 MORE", with
# "CARGO FULL" at the end if something was left; "! CARGO FULL" for nothing
# taken.
static func notice_text(taken: Dictionary, full: bool) -> String:
	if taken.is_empty():
		return "! " + CARGO_FULL
	var words := _amounts(taken)
	var line := ["SALVAGED"]
	line.append_array(words.slice(0, NOTICE_ITEMS))
	if words.size() > NOTICE_ITEMS:
		line.append("+%d MORE" % (words.size() - NOTICE_ITEMS))
	if full:
		line.append(CARGO_FULL)
	return " · ".join(line).to_upper()


# ["Scrap Metal ×2", "Car Battery"]
static func _amounts(taken: Dictionary) -> Array:
	return taken.keys().map(func(item_name):
		return item_name if taken[item_name] <= 1 else "%s ×%d" % [item_name, taken[item_name]])


func _on_body_entered(body: Node) -> void:
	if body.is_in_group("mecha") and body.has_method("is_player") and body.is_player():
		body.add_interactable(self)
		_player = body


func _on_body_exited(body: Node) -> void:
	if body.is_in_group("mecha") and body.has_method("is_player") and body.is_player():
		body.remove_interactable(self)
		_player = null
