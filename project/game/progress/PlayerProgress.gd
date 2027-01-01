extends Node

# PlayerProgress owns everything the player has earned or built up:
#   - money          : credits, spent in the Store and on repairs, earned by
#                      selling in the Hangar (and from Arena matches); below
#                      zero is debt (charge_repairs)
#   - current mecha  : the design dictionary the player pilots, and the grades
#                      of its parts (current_grades; parts in inventories
#                      carry theirs on the stack, item_stack.grade)
#   - stash          : the hangar grid inventory (bought and looted parts/items)
#   - mech cargo     : the grid inventory carried inside the mecha
#   - materials      : crafting materials from recycling salvage (Materials):
#                      material id -> whole stored units (kg of Steel, mL
#                      of Oil...). A ledger: they take no stash space
#   - blueprints     : parts the Fabricator can build (learned by recycling)
#   - facilities     : Hangar facility levels (Facilities)
#   - Local          : the callsign other pilots see, whether the next
#                      deployment is Anonymous, and reputation (LocalPilots)
#
# Story position lives in StoryDirector; settings live in Profile.
# Profile only packs/unpacks this data into the save file under "progress".
#
# Part helpers (add_part, remove_part, count_part, get_owned_parts) treat the
# stash as the single source of owned-but-unequipped parts. part_type is always
# a PartManager key: "head", "core", "arm_weapon", "shoulder_weapon", etc.
#
# Anything that changes progress saves the profile unless should_save = false
# (use that to batch several changes, then save once).
#
# Expedition stakes (begin/extract/lose_expedition): Expedition is hardcore.
# The equipped mecha and its cargo go out with the player and are lost unless
# they extract; the stash and money at home are always safe. The in-expedition
# flag is saved, so a crash or closing the game mid-run counts as abandoning
# it — FileManager resolves that on the next boot.
#
# Salvage is worth exactly its materials. Recycling it at home is lossless:
# it gives its whole composition (parts scale by their grade), and the loss
# is at the Fabricator, which takes twice the composition. Currency items
# (.50 Cartridges, item_data.CURRENCY_TAG) sell and recycle 1 to 1 into
# credits; out on an expedition they are cargo like any loot, lost with the
# mecha. With the "auto_salvage" setting on and Recycler Mk II built,
# extracting recycles the cargo's salvage (parts stay).
#
# Testing: game/test/suites/PlayerProgressTest.tscn runs self-checks (F6 in the
# editor) with autosave off, restoring the real progress afterwards.

signal money_changed(new_amount)
signal mecha_changed(design)
signal expedition_lost(report)
signal expedition_started
signal expedition_extracted
signal materials_changed(materials)
signal blueprints_changed
signal facilities_changed
signal local_profile_changed  # callsign, Anonymous or reputation

# Why an expedition was lost (the "reason" in a loss report).
const LOSS_DESTROYED := "destroyed"   # the player's mecha was destroyed
const LOSS_ABANDONED := "abandoned"   # quit, closed the game or crashed mid-run

const DEFAULT_MECHA := {
	"head": "MSV-L3J-H", "core": "MSV-L3J-C", "shoulders": "MSV-L3J-SG",
	"generator": "type_1_gen", "chipset": "type_2_chip", "chassis": "MSV-L3J-L",
	"thruster": "type_1_thruster",
	"arm_weapon_left": "MA-L127", "arm_weapon_right": "MA-L127",
	"shoulder_weapon_left": false, "shoulder_weapon_right": false,
	"internal": false,
}
# The stash at the start; the Stash facility makes it bigger (Facilities).
const STASH_SIZE := Vector2i(8, 20)
# Slots a mecha can't deploy without; weapons and the internal bay are
# optional.
const REQUIRED_SLOTS := ["head", "core", "shoulders", "chassis", "generator", "chipset", "thruster"]
# Credits a brand-new profile starts with.
const STARTING_MONEY := 1000
# Selling pays this share of an item's value (the Store sells at full value).
const SELL_RATE := 0.5
# Sales worth more than this (credits) ask before they go through.
const SELL_CONFIRM_OVER := 1000
# Recycling this many copies of a part teaches its blueprint (one Refined or
# Prototype copy is enough).
const BLUEPRINT_COPIES := 3
# Every PartManager part type.
const PART_TYPES := ["head", "core", "shoulders", "chassis", "generator", "chipset", "thruster",
		"arm_weapon", "shoulder_weapon", "internal"]
# The callsign of a new profile, and the longest one allowed. Placeholders.
const DEFAULT_CALLSIGN := "Drifter"
const MAX_CALLSIGN_LENGTH := 16

var money: float = 0.0
var current_mecha: Dictionary = DEFAULT_MECHA.duplicate()
# Grades of the fitted parts: design slot -> grade (Grades), only for parts
# that aren't Standard.
var current_grades: Dictionary = {}
var stash_inventory: Inventory = null
var mech_inventory: Inventory = null
var materials: Dictionary = {}  # material id -> amount
# Blueprints for the Fabricator: "part_type:part_id" -> copies recycled
# towards it, BLUEPRINT_COPIES once it's known (see learn_from).
var blueprints: Dictionary = {}
# Hangar facility levels (Facilities): facility id -> level. A missing one is
# at its starting level.
var facilities: Dictionary = {}
var in_expedition := false
# What the last lost expedition cost, until something shows it to the player
# (game-over screen or main menu). Saved, so it survives a crash.
var pending_loss_report: Dictionary = {}
# How often each frame loss lesson has been shown (FrameLossReport): lesson
# id -> count. The least shown of those that apply is picked next.
var lessons_seen: Dictionary = {}
# Local (LocalPilots): the player's callsign, whether the next deployment is
# Anonymous (fixed for the run once deployed), and reputation.
var callsign := DEFAULT_CALLSIGN
var deploy_anonymous := false
var reputation := 0
# What the last extraction's auto-salvage recycled (material id -> amount).
var last_auto_salvage: Dictionary = {}

var autosave := true  # tests turn this off so the real profile isn't written


# ---- Local ----

func get_callsign() -> String:
	return callsign


# Trimmed and cut to MAX_CALLSIGN_LENGTH; an empty one keeps the old one.
func set_callsign(value: String, should_save := true) -> void:
	value = clean_callsign(value)
	if value == "" or value == callsign:
		return
	callsign = value
	local_profile_changed.emit()
	if should_save:
		_save()


func clean_callsign(value: String) -> String:
	return value.strip_edges().left(MAX_CALLSIGN_LENGTH)


func set_deploy_anonymous(value: bool, should_save := true) -> void:
	deploy_anonymous = value
	local_profile_changed.emit()
	if should_save:
		_save()


func get_reputation() -> int:
	return reputation


func add_reputation(amount: int, should_save := true) -> void:
	if amount == 0:
		return
	reputation += amount
	_log("reputation = %d" % reputation)
	local_profile_changed.emit()
	if should_save:
		_save()


# ---- Money ----

func get_money() -> float:
	return money


func can_afford(amount: float) -> bool:
	return money >= amount


func add_money(amount: float, should_save := true) -> void:
	_set_money(money + amount, should_save)


# Returns false (and changes nothing) when the player can't afford it.
func spend_money(amount: float, should_save := true) -> bool:
	if not can_afford(amount):
		return false
	_set_money(money - amount, should_save)
	return true


# Takes a repair bill (RepairBill) from the credits. Unlike spend_money it
# always goes through: what the credits don't cover leaves them negative,
# which is debt. In debt the Store refuses purchases (can_afford), and
# anything earned pays the debt off first, simply by adding to the balance.
func charge_repairs(amount: int, should_save := true) -> void:
	if amount <= 0:
		return
	_log("repairs charged: %d" % amount)
	_set_money(money - amount, should_save)


func is_in_debt() -> bool:
	return money < 0.0


# A profile created from nothing (no save on disk) starts with some credits.
# Called by FileManager before it writes the new profile.
func start_new_profile() -> void:
	_set_money(STARTING_MONEY, false)


func _set_money(value: float, should_save: bool) -> void:
	money = value
	_log("money = " + str(money))
	money_changed.emit(money)
	if should_save:
		_save()


# ---- Current mecha ----

func get_current_mecha() -> Dictionary:
	return current_mecha


func set_current_mecha(design: Dictionary, should_save := true) -> void:
	current_mecha = design
	mecha_changed.emit(current_mecha)
	if should_save:
		_save()


func get_current_grades() -> Dictionary:
	return current_grades


# Set before set_current_mecha (which saves). Standard and unknown grades are
# left out.
func set_current_grades(grades: Dictionary) -> void:
	current_grades = _grades_from_dict(grades)


# ---- Inventories ----

func get_stash_inventory() -> Inventory:
	if stash_inventory == null:
		stash_inventory = Inventory.new()
		var size := Facilities.stash_size()
		stash_inventory.initialize_grid(size.x, size.y)
	return stash_inventory


func set_stash_inventory(inv: Inventory) -> void:
	stash_inventory = inv


# Cargo is sized by the core, so a fresh one is left uninitialised for the
# Hangar to size (see HangarScreen._ready).
func get_mech_inventory() -> Inventory:
	if mech_inventory == null:
		mech_inventory = Inventory.new()
	return mech_inventory


func set_mech_inventory(inv: Inventory) -> void:
	mech_inventory = inv


# ---- Parts in the stash ----

# Returns false when the stash has no room; nothing is added in that case.
func add_part(part_type: String, part_id: String, should_save := true, grade := Grades.STANDARD) -> bool:
	var stack := item_stack.new()
	stack.kind = item_stack.ItemKind.PART
	stack.item_category = "part"
	stack.item_type = part_type
	stack.item_id = part_id
	stack.grade = Grades.of(grade)
	if not get_stash_inventory().add_stack_to_first_available_slot(stack):
		return false
	if should_save:
		_save()
	return true


# Removes one copy. Returns false when the stash doesn't have it.
func remove_part(part_type: String, part_id: String, should_save := true) -> bool:
	for stack in _get_stash_stacks():
		if stack.kind == item_stack.ItemKind.PART and stack.item_type == part_type and stack.item_id == part_id:
			if stack.quantity > 1:
				stack.quantity -= 1
			else:
				get_stash_inventory().remove_item_stack(stack)
			if should_save:
				_save()
			return true
	return false


func count_part(part_type: String, part_id: String) -> int:
	return int(get_owned_parts(part_type).get(part_id, 0))


# {part_id: count} of parts in the stash, optionally only of one part_type.
func get_owned_parts(part_type := "") -> Dictionary:
	var owned := {}
	for stack in _get_stash_stacks():
		if stack.kind != item_stack.ItemKind.PART:
			continue
		if part_type != "" and stack.item_type != part_type:
			continue
		owned[stack.item_id] = owned.get(stack.item_id, 0) + stack.quantity
	return owned


func _get_stash_stacks() -> Array:
	var stacks := []
	var inv := get_stash_inventory()
	for y in range(inv.grid_height):
		for x in range(inv.grid_width):
			var cell = inv.grid[y][x]
			if cell["stack"] != null and cell["origin_x"] == x and cell["origin_y"] == y:
				stacks.append(cell["stack"])
	return stacks


# ---- Materials and recycling ----

# A copy; change counts through add_materials / recycling.
func get_materials() -> Dictionary:
	return materials.duplicate()


func get_material_count(material_id: String) -> int:
	return int(materials.get(material_id, 0))


func add_materials(amounts: Dictionary, should_save := true) -> void:
	for material_id in amounts:
		var amount := int(amounts[material_id])
		if amount != 0:
			materials[material_id] = get_material_count(material_id) + amount
	_log("materials = " + str(materials))
	materials_changed.emit(get_materials())
	if should_save:
		_save()


# Salvage and parts with a composition can be recycled, and currency (into
# credits) — at home only: recycling mid-run would turn loot into materials
# that can't be lost.
func can_recycle(stack: item_stack) -> bool:
	if in_expedition or stack == null:
		return false
	return is_currency(stack) or not recycle_value(stack).is_empty()


# What recycling the whole stack yields: material id -> amount. Salvage
# gives exactly its composition; a part's grade scales its yield, rounded
# to the nearest unit.
func recycle_value(stack: item_stack) -> Dictionary:
	var value := {}
	if stack == null:
		return value
	var composition := stack.get_composition()
	var mult := Grades.recycle_mult(stack.grade) if stack.is_part() else 1.0
	for material_id in composition:
		var amount := roundi(int(composition[material_id]) * stack.quantity * mult)
		if amount > 0:
			value[material_id] = amount
	return value


# Recycler Mk III by-products: the credits recycling this salvage pays on
# top of its materials (Facilities.byproduct_rate of what they are worth).
# Parts and currency give none.
func recycle_byproducts(stack: item_stack) -> int:
	if stack == null or stack.is_part() or is_currency(stack):
		return 0
	return int(floor(Materials.value_of(recycle_value(stack)) * Facilities.byproduct_rate()))


# Removes the stack from inv and adds its materials (currency: its credits;
# by-products: credits too). Returns the materials gained ({} if it can't
# be recycled, and for currency).
func recycle_stack(inv: Inventory, stack: item_stack, should_save := true) -> Dictionary:
	if inv == null or not can_recycle(stack) or not inv.get_stacks().has(stack):
		return {}
	if is_currency(stack):
		inv.remove_item_stack(stack)
		add_money(currency_value(stack), should_save)
		return {}
	var gained := recycle_value(stack)
	var byproducts := recycle_byproducts(stack)
	inv.remove_item_stack(stack)
	learn_from(stack)
	if byproducts > 0:
		add_money(byproducts, false)
	add_materials(gained, should_save)
	return gained


# Recycles every piece of salvage in inv, currency included. Parts stay,
# weapons included: they are only recycled one at a time. Saves once.
func recycle_all(inv: Inventory) -> Dictionary:
	var gained := {}
	if inv == null:
		return gained
	var any := false
	for stack in inv.get_stacks():
		if stack.is_part() or not can_recycle(stack):
			continue
		any = true
		var got := recycle_stack(inv, stack, false)
		for material_id in got:
			gained[material_id] = int(gained.get(material_id, 0)) + int(got[material_id])
	if any:
		_save()
	return gained


# ---- Currency ----

# A .50 Cartridge and the like: money in item form (item_data.CURRENCY_TAG).
func is_currency(stack: item_stack) -> bool:
	if stack == null or stack.is_part():
		return false
	var source = stack.get_resource()
	var tags = source.get("tags") if source != null else null
	return tags is Array and item_data.CURRENCY_TAG in tags


# What a currency stack is worth: its price per item, 1 to 1 (no sell rate).
func currency_value(stack: item_stack) -> int:
	if not is_currency(stack):
		return 0
	var price = stack.get_resource().get("price")
	return int(price) * stack.quantity if price is int or price is float else 0


# ---- Auto-salvage ----

# Whether extracting recycles the cargo's salvage: the "auto_salvage"
# setting (SYS) is on and the Recycler is Mk II or better.
func auto_salvage_on() -> bool:
	return bool(Profile.get_option("auto_salvage")) and Facilities.auto_salvage_unlocked()


# ---- Hangar facilities (Facilities) ----

func get_facility_level(id: String) -> int:
	return int(facilities.get(id, Facilities.start_level(id)))


# Facilities.upgrade calls this (and saves). A bigger Stash grows the grid.
func set_facility_level(id: String, value: int) -> void:
	facilities[id] = clampi(value, Facilities.start_level(id), Facilities.max_level(id))
	if id == Facilities.STASH:
		fit_stash()
	facilities_changed.emit()


# Grows a stash smaller than the Stash facility allows, keeping every item
# where it is.
func fit_stash() -> void:
	if stash_inventory == null:
		return
	var size := Facilities.stash_size()
	if stash_inventory.grid_width < size.x or stash_inventory.grid_height < size.y:
		stash_inventory.grow_to(maxi(size.x, stash_inventory.grid_width), maxi(size.y, stash_inventory.grid_height))


# ---- Blueprints and spending materials (the Fabricator) ----

func blueprint_key(part_type: String, part_id: String) -> String:
	return "%s:%s" % [part_type, part_id]


# Copies recycled towards a part's blueprint, 0..BLUEPRINT_COPIES.
func blueprint_progress(part_type: String, part_id: String) -> int:
	return int(blueprints.get(blueprint_key(part_type, part_id), 0))


func knows_blueprint(part_type: String, part_id: String) -> bool:
	return blueprint_progress(part_type, part_id) >= BLUEPRINT_COPIES


# Every blueprint started or known, as [part_type, part_id] pairs.
func get_blueprints() -> Array:
	var result := []
	for key in blueprints:
		result.append(str(key).split(":", true, 1))
	return result


# Recycling a part takes it apart: a step towards its blueprint, or all of it
# for a Refined or Prototype copy. Called by recycle_stack (saved with it).
func learn_from(stack: item_stack) -> void:
	if stack == null or not stack.is_part() or knows_blueprint(stack.item_type, stack.item_id):
		return
	var key := blueprint_key(stack.item_type, stack.item_id)
	var best := Grades.of(stack.grade) in [Grades.REFINED, Grades.PROTOTYPE]
	blueprints[key] = BLUEPRINT_COPIES if best else mini(int(blueprints.get(key, 0)) + stack.quantity, BLUEPRINT_COPIES)
	if knows_blueprint(stack.item_type, stack.item_id):
		_log("blueprint learned: " + key)
	blueprints_changed.emit()


func has_materials(amounts: Dictionary) -> bool:
	for material_id in amounts:
		if get_material_count(material_id) < int(amounts[material_id]):
			return false
	return true


# Takes the materials, or nothing (returns false) if any are short.
func spend_materials(amounts: Dictionary, should_save := true) -> bool:
	if not has_materials(amounts):
		return false
	var negative := {}
	for material_id in amounts:
		negative[material_id] = -int(amounts[material_id])
	add_materials(negative, should_save)
	return true


# ---- Selling ----

# Anything with a value can be sold — at home only, like recycling.
func can_sell(stack: item_stack) -> bool:
	return not in_expedition and sell_value(stack) > 0


# What selling the whole stack pays: SELL_RATE of its value (price, scaled by
# a part's grade), in whole credits (0 for things with no value). Currency
# sells 1 to 1.
func sell_value(stack: item_stack) -> int:
	if stack == null:
		return 0
	if is_currency(stack):
		return currency_value(stack)
	var source = stack.get_resource()
	var price = source.get("price") if source != null else null
	if not (price is int or price is float) or price <= 0:
		return 0
	return int(floor(price * Grades.value_mult(stack.grade) * SELL_RATE * stack.quantity))


# Removes the stack from inv and pays for it. Returns the credits earned
# (0 if it can't be sold).
func sell_stack(inv: Inventory, stack: item_stack, should_save := true) -> int:
	if inv == null or not can_sell(stack) or not inv.get_stacks().has(stack):
		return 0
	var earned := sell_value(stack)
	inv.remove_item_stack(stack)
	add_money(earned, should_save)
	return earned


# What "Sell all salvage" would pay for inv: everything but parts.
func salvage_sell_value(inv: Inventory) -> int:
	var total := 0
	if inv == null:
		return total
	for stack in inv.get_stacks():
		if not stack.is_part():
			total += sell_value(stack)
	return total


# Sells every piece of salvage in inv. Parts stay, weapons included: they are
# only sold one at a time. Saves once. Returns the credits earned.
func sell_all_salvage(inv: Inventory) -> int:
	var earned := 0
	if inv == null:
		return earned
	for stack in inv.get_stacks():
		if not stack.is_part():
			earned += sell_stack(inv, stack, false)
	if earned > 0:
		_save()
	return earned


# What selling everything in the mecha's cargo would pay (the debrief shows it).
func cargo_sell_value() -> int:
	var total := 0
	if mech_inventory != null:
		for stack in mech_inventory.get_stacks():
			total += sell_value(stack)
	return total


# ---- Expedition stakes ----

func begin_expedition() -> void:
	in_expedition = true
	_log("expedition started")
	expedition_started.emit()
	_save()


func is_in_expedition() -> bool:
	return in_expedition


# Cargo already lives in mech_inventory, so extracting only has to end the
# run and save what the player brought back. With auto-salvage on
# (auto_salvage_on), the cargo's salvage is then recycled; what it gave is
# kept in last_auto_salvage ({} when nothing was).
func extract_expedition() -> void:
	if not in_expedition:
		return
	in_expedition = false
	_log("expedition extracted")
	# Listeners (PilotNet's gigs) see the cargo brought home, before any
	# auto-salvage; their changes go into the same save.
	expedition_extracted.emit()
	last_auto_salvage = {}
	if auto_salvage_on() and mech_inventory != null:
		var money_before := money
		last_auto_salvage = recycle_all(mech_inventory)
		var credits := int(money - money_before)
		if not last_auto_salvage.is_empty() or credits > 0:
			var text := Materials.describe(last_auto_salvage)
			if credits > 0:
				text += (", " if text != "" else "") + "%d CT" % credits
			MechLog.write("HANGAR", "Auto-salvage: " + text, MechLog.Kind.LOOT)
	_save()


# Loses everything that went out: the cargo is emptied and the player starts
# over in DEFAULT_MECHA. Stash and money are untouched. Returns the loss
# report (also kept as pending until take_loss_report), or {} when no
# expedition is running — so dying after extracting costs nothing.
func lose_expedition(reason: String) -> Dictionary:
	if not in_expedition:
		return {}
	var report := {
		"reason": reason,
		"mecha": _describe_mecha(current_mecha, current_grades),
		"cargo": _describe_inventory(mech_inventory),
	}
	in_expedition = false
	pending_loss_report = report
	mech_inventory = null  # the next core to be equipped sizes a fresh one
	current_grades = {}  # the default mecha is all Standard
	set_current_mecha(DEFAULT_MECHA.duplicate(), false)
	_log("expedition lost (%s)" % reason)
	_save()
	expedition_lost.emit(report)
	return report


# A part that came off in the field (RepairBill.written_off_slots) is
# written off: each slot gets DEFAULT_MECHA's standard part (no grade).
# Returns the names of the parts written off.
func write_off_slots(slots: Array, should_save := true) -> Array:
	var names := []
	if slots.is_empty():
		return names
	var design := current_mecha.duplicate()
	for slot in slots:
		var part_id = design.get(slot)
		if typeof(part_id) == TYPE_STRING and part_id != "":
			names.append(Grades.label(current_grades.get(slot), _part_display_name(_part_type_for_slot(slot), part_id)))
		design[slot] = DEFAULT_MECHA.get(slot, false)
		current_grades.erase(slot)
	_log("written off: %s" % ", ".join(names))
	set_current_mecha(design, should_save)
	return names


# Called once the profile is loaded at boot: a run that was still going when
# the game closed is lost.
func resolve_abandoned_expedition() -> bool:
	if not in_expedition:
		return false
	lose_expedition(LOSS_ABANDONED)
	return true


## How many times frame loss lesson `id` has been shown.
func lesson_count(id: String) -> int:
	return int(lessons_seen.get(id, 0))


## Counts frame loss lesson `id` as shown once more.
func note_lesson(id: String, should_save := true) -> void:
	lessons_seen[id] = lesson_count(id) + 1
	if should_save:
		_save()


func has_loss_report() -> bool:
	return not pending_loss_report.is_empty()


# Returns the pending loss report and clears it, so it's only shown once.
func take_loss_report() -> Dictionary:
	var report := pending_loss_report
	if report.is_empty():
		return report
	pending_loss_report = {}
	_save()
	return report


# Player-facing lines for a loss report (game-over screen, main menu).
func format_loss_report(report: Dictionary) -> String:
	if report.is_empty():
		return ""
	var lines := []
	var mecha: Array = report.get("mecha", [])
	var cargo: Array = report.get("cargo", [])
	lines.append("Mecha lost: " + (", ".join(mecha) if not mecha.is_empty() else "none"))
	lines.append("Cargo lost: " + (", ".join(cargo) if not cargo.is_empty() else "empty"))
	lines.append("Your stash and credits are safe. A standard mecha has been issued.")
	return "\n".join(lines)


# "Name" / "Name x3" for everything in the mech cargo (extraction summary).
func describe_cargo() -> Array:
	return _describe_inventory(mech_inventory)


# Part names of every equipped part ("Refined X" for graded ones), in
# DEFAULT_MECHA slot order.
func _describe_mecha(design: Dictionary, grades := {}) -> Array:
	var names := []
	for slot in DEFAULT_MECHA:
		var part_id = design.get(slot)
		if typeof(part_id) == TYPE_STRING and part_id != "":
			names.append(Grades.label(grades.get(slot), _part_display_name(_part_type_for_slot(slot), part_id)))
	return names


# "Name" or "Name x3" for every stack in an inventory.
func _describe_inventory(inv: Inventory) -> Array:
	var names := []
	if inv == null:
		return names
	for y in range(inv.grid_height):
		for x in range(inv.grid_width):
			var cell = inv.grid[y][x]
			var stack: item_stack = cell["stack"]
			if stack == null or cell["origin_x"] != x or cell["origin_y"] != y:
				continue
			var item_name := "?"
			if stack.kind == item_stack.ItemKind.PART:
				item_name = Grades.label(stack.grade, _part_display_name(stack.item_type, stack.item_id))
			elif stack.item != null and stack.item.get("display_name"):
				item_name = stack.item.display_name
			names.append(item_name if stack.quantity <= 1 else "%s x%d" % [item_name, stack.quantity])
	return names


# Design slots name the side ("arm_weapon_left"); PartManager wants the type.
func _part_type_for_slot(slot: String) -> String:
	if "arm_weapon" in slot:
		return "arm_weapon"
	if "shoulder_weapon" in slot:
		return "shoulder_weapon"
	return slot


func _part_display_name(part_type: String, part_id: String) -> String:
	if PartManager.get_parts(part_type) is Dictionary and PartManager.is_valid_part(part_type, part_id):
		var part_name = PartManager.get_part(part_type, part_id).get("part_name")
		if typeof(part_name) == TYPE_STRING and part_name != "":
			return part_name
	return part_id


# ---- Save / load ----

func reset() -> void:
	money = 0.0
	current_mecha = DEFAULT_MECHA.duplicate()
	current_grades = {}
	stash_inventory = null
	mech_inventory = null
	materials = {}
	blueprints = {}
	facilities = {}
	in_expedition = false
	pending_loss_report = {}
	lessons_seen = {}
	last_auto_salvage = {}
	callsign = DEFAULT_CALLSIGN
	deploy_anonymous = false
	reputation = 0
	money_changed.emit(money)
	mecha_changed.emit(current_mecha)
	materials_changed.emit(get_materials())
	local_profile_changed.emit()


func get_save_data() -> Dictionary:
	return {
		"money": money,
		"current_mecha": current_mecha,
		"current_grades": current_grades,
		"stash_inventory": _inventory_to_dict(stash_inventory),
		"mech_inventory": _inventory_to_dict(mech_inventory),
		"materials": materials,
		"materials_units": LegacySave.UNITS_VERSION,
		"blueprints": blueprints,
		"facilities": facilities,
		"in_expedition": in_expedition,
		"pending_loss_report": pending_loss_report,
		"lessons_seen": lessons_seen,
		"callsign": callsign,
		"deploy_anonymous": deploy_anonymous,
		"reputation": reputation,
	}


func set_save_data(data) -> void:
	if typeof(data) != TYPE_DICTIONARY:
		return
	money = float(data.get("money", 0.0))
	current_grades = _grades_from_dict(data.get("current_grades", {}))  # older saves: all Standard
	current_mecha = _with_default_slots(data.get("current_mecha"))
	for slot in _replace_missing_parts(current_mecha):
		current_grades.erase(slot)
	in_expedition = bool(data.get("in_expedition", false))
	# Saves from before real units: their materials are converted, and the
	# removed salvage items in them are recycled (LegacySave). Cargo out on
	# an expedition is still at stake, so it is left as it is.
	var legacy := LegacySave.is_legacy(data)
	var old_items := {}
	# Stacks their own grid has no room for any more (their size changed since
	# the save) go to the stash.
	var homeless: Array[item_stack] = []
	stash_inventory = _inventory_from_dict(data.get("stash_inventory"), homeless, old_items, legacy)
	var cargo_homeless: Array[item_stack] = []
	mech_inventory = _inventory_from_dict(data.get("mech_inventory"), cargo_homeless, old_items, legacy and not in_expedition)
	if not in_expedition:
		homeless.append_array(cargo_homeless)
	var saved_materials = data.get("materials", {})
	if legacy and typeof(saved_materials) == TYPE_DICTIONARY:
		saved_materials = LegacySave.convert_materials(saved_materials)
	materials = _materials_from_dict(saved_materials)
	for material_id in old_items:
		materials[material_id] = get_material_count(material_id) + int(old_items[material_id])
	blueprints = _blueprints_from_dict(data.get("blueprints", {}))
	facilities = _facilities_from_dict(data.get("facilities", {}))
	fit_stash()
	_stash_homeless(homeless)
	var report = data.get("pending_loss_report", {})
	pending_loss_report = report if typeof(report) == TYPE_DICTIONARY else {}
	lessons_seen = {}
	var seen = data.get("lessons_seen", {})
	if typeof(seen) == TYPE_DICTIONARY:
		for id in seen:
			if (seen[id] is int or seen[id] is float) and int(seen[id]) > 0:
				lessons_seen[str(id)] = int(seen[id])
	var saved_callsign = data.get("callsign", DEFAULT_CALLSIGN)
	callsign = saved_callsign if saved_callsign is String and saved_callsign != "" else DEFAULT_CALLSIGN
	deploy_anonymous = bool(data.get("deploy_anonymous", false))
	reputation = int(data.get("reputation", 0))
	money_changed.emit(money)
	mecha_changed.emit(current_mecha)
	materials_changed.emit(get_materials())
	local_profile_changed.emit()


# Saves from before PlayerProgress kept money and the mecha in "stats" and the
# inventories at the top level. Builds the "progress" dictionary from those.
func migrate_legacy_save(data: Dictionary) -> Dictionary:
	var stats = data.get("stats", {})
	if typeof(stats) != TYPE_DICTIONARY:
		stats = {}
	return {
		"money": stats.get("money", 0.0),
		"current_mecha": stats.get("current_mecha"),
		"stash_inventory": data.get("stash_inventory"),
		"mech_inventory": data.get("mech_inventory"),
	}


# The required slots a design has nothing in, e.g. ["core"]. A mecha missing
# any of these mustn't deploy (it spawns broken).
func missing_parts(design) -> Array:
	var missing := []
	for slot in REQUIRED_SLOTS:
		var part_id = design.get(slot) if typeof(design) == TYPE_DICTIONARY else null
		if typeof(part_id) != TYPE_STRING or part_id == "":
			missing.append(slot)
	return missing


# ["core", "head"] -> "CORE, HEAD", for messages about missing_parts.
func describe_missing_parts(missing: Array) -> String:
	return ", ".join(missing.map(func(slot): return str(slot).to_upper()))


# Design slot -> grade, keeping only real slots with a grade other than
# Standard (Standard is what a missing entry means).
func _grades_from_dict(data) -> Dictionary:
	var result := {}
	if typeof(data) != TYPE_DICTIONARY:
		return result
	for slot in data:
		if DEFAULT_MECHA.has(str(slot)) and Grades.is_valid(data[slot]) and data[slot] != Grades.STANDARD:
			result[str(slot)] = data[slot]
	return result


# Known facilities, each clamped to its levels.
func _facilities_from_dict(data) -> Dictionary:
	var result := {}
	if typeof(data) != TYPE_DICTIONARY:
		return result
	for id in data:
		if str(id) in Facilities.ALL:
			result[str(id)] = clampi(int(data[id]), Facilities.start_level(id), Facilities.max_level(id))
	return result


# Blueprints for parts that were renamed or removed since the save are dropped.
func _blueprints_from_dict(data) -> Dictionary:
	var result := {}
	if typeof(data) != TYPE_DICTIONARY:
		return result
	for key in data:
		var parts := str(key).split(":", true, 1)
		var progress := clampi(int(data[key]), 0, BLUEPRINT_COPIES)  # JSON numbers load as floats
		if parts.size() != 2 or progress <= 0 or not parts[0] in PART_TYPES \
				or not PartManager.is_valid_part(parts[0], parts[1]):
			push_warning("PlayerProgress: dropping blueprint '%s' from save" % key)
			continue
		result[str(key)] = progress
	return result


# Materials that were renamed or removed since the save are dropped.
func _materials_from_dict(data) -> Dictionary:
	var result := {}
	if typeof(data) != TYPE_DICTIONARY:
		return result
	for material_id in data:
		var id := str(material_id)
		if not Materials.is_valid(id):
			push_warning("PlayerProgress: dropping unknown material '%s' from save" % id)
			continue
		var amount := int(data[material_id])  # JSON numbers load as floats
		if amount > 0:
			result[id] = amount
	return result


# Fills slots added to DEFAULT_MECHA since the design was saved.
func _with_default_slots(design) -> Dictionary:
	if typeof(design) != TYPE_DICTIONARY:
		return DEFAULT_MECHA.duplicate()
	for slot in DEFAULT_MECHA:
		if not design.has(slot):
			design[slot] = DEFAULT_MECHA[slot]
	return design


# The standard part (DEFAULT_MECHA) of a type, "" for one that has none.
func _standard_part(part_type: String) -> String:
	var part_id = DEFAULT_MECHA.get(part_type, DEFAULT_MECHA.get(part_type + "_left"))
	return part_id if part_id is String else ""


# What a saved part is now: itself, or the standard part of its type when it
# was renamed or removed since the save ("" when there is none). The log
# tells the player.
func _current_part(part_type: String, part_id: String) -> String:
	if part_type in PART_TYPES and PartManager.is_valid_part(part_type, part_id):
		return part_id
	var standard := _standard_part(part_type)
	push_warning("PlayerProgress: part '%s' (%s) from save doesn't exist, using '%s'" % [part_id, part_type, standard])
	MechLog.write("HGR", "%s is out of production. %s" % [part_id,
			"Replaced with %s" % _part_display_name(part_type, standard) if standard != "" else "Written off"])
	return standard


# Puts _current_part in every slot of `design` whose part is gone (false, an
# empty slot, when it has none). Returns those slots.
func _replace_missing_parts(design: Dictionary) -> Array:
	var replaced := []
	for slot in DEFAULT_MECHA:
		var part_id = design[slot]
		if not part_id is String or part_id == "":
			continue
		var now := _current_part(_part_type_for_slot(slot), part_id)
		if now != part_id:
			design[slot] = now if now != "" else false
			replaced.append(slot)
	return replaced


# Puts stacks in the stash, which grows if it has to: nothing is lost.
func _stash_homeless(stacks: Array[item_stack]) -> void:
	for stack in stacks:
		var stash := get_stash_inventory()
		while not stash.add_stack_anywhere(stack):
			stash.grow_to(maxi(stash.grid_width, mini(stack.width_cells(), stack.height_cells())), stash.grid_height + 1)


func _inventory_to_dict(inv: Inventory) -> Dictionary:
	if inv == null:
		return {}  # represent "no inventory" as empty dict

	var items: Array = []
	for y in range(inv.grid_height):
		for x in range(inv.grid_width):
			var cell = inv.grid[y][x]
			var stack: item_stack = cell["stack"]
			# Only serialize origin cells
			if stack == null or cell["origin_x"] != x or cell["origin_y"] != y:
				continue

			var entry := {
				"x": x,
				"y": y,
				"quantity": stack.quantity,
				"rotated": stack.rotated,
				"kind": stack.kind,
			}
			if stack.kind == item_stack.ItemKind.PART:
				entry["part_type"] = stack.item_type
				entry["part_name"] = stack.item_id
				if Grades.of(stack.grade) != Grades.STANDARD:
					entry["grade"] = stack.grade
			else:
				var path := ""
				if stack.item != null and stack.item.resource_path != "":
					path = stack.item.resource_path
				entry["item_path"] = path
			items.append(entry)

	return {
		"grid_width": inv.grid_width,
		"grid_height": inv.grid_height,
		"items": items,
	}


# A stack that no longer fits where it was goes to a free spot, or in
# `homeless` when there is none. With recycle_old, removed salvage items of
# old saves (LegacySave) are recycled into salvaged (material id -> amount)
# instead of being dropped.
func _inventory_from_dict(data, homeless: Array[item_stack], salvaged: Dictionary = {}, recycle_old := false) -> Inventory:
	# Be defensive: old saves might have wrong types here.
	if typeof(data) != TYPE_DICTIONARY or data.is_empty():
		return null

	var inv := Inventory.new()
	var w: int = int(data.get("grid_width", 0))
	var h: int = int(data.get("grid_height", 0))
	if w <= 0 or h <= 0:
		return inv
	inv.initialize_grid(w, h)
	var moved: Array[item_stack] = []

	for entry in data.get("items", []):
		if typeof(entry) != TYPE_DICTIONARY:
			continue

		var stack := item_stack.new()
		stack.quantity = int(entry.get("quantity", 1))
		stack.rotated = bool(entry.get("rotated", false))
		stack.kind = int(entry.get("kind", 0)) as item_stack.ItemKind

		if stack.kind == item_stack.ItemKind.PART:
			stack.item_category = "part"
			stack.grade = Grades.of(entry.get("grade"))  # older saves: Standard
			stack.item_type = str(entry.get("part_type", ""))
			stack.item_id = str(entry.get("part_name", ""))
			# The old Profile loader wrote to non-existent fields, so parts
			# re-saved by it lost their identity. Nothing to restore from them.
			if stack.item_type == "" or stack.item_id == "":
				push_warning("PlayerProgress: dropping saved part with no type/id at %s,%s" % [entry.get("x"), entry.get("y")])
				continue
			var part_id := _current_part(stack.item_type, stack.item_id)
			if part_id == "":
				continue
			if part_id != stack.item_id:
				stack.item_id = part_id
				stack.grade = Grades.STANDARD
		else:
			# Items whose file was removed or renamed since the save would
			# load as blank squares; drop them instead.
			var item_path := str(entry.get("item_path", ""))
			var res = load(item_path) if item_path != "" and ResourceLoader.exists(item_path) else null
			if res == null and recycle_old and LegacySave.is_old_item(item_path):
				var got := LegacySave.old_item_materials(item_path, stack.quantity)
				for material_id in got:
					salvaged[material_id] = int(salvaged.get(material_id, 0)) + int(got[material_id])
				_log("recycled old item '%s' from save" % item_path)
				continue
			if res == null:
				push_warning("PlayerProgress: dropping saved item '%s' (file missing)" % item_path)
				continue
			stack.item = res

		if not inv.place_item(stack, int(entry.get("x", 0)), int(entry.get("y", 0))):
			moved.append(stack)

	# Once the others are in their places.
	for stack in moved:
		if not inv.add_stack_anywhere(stack):
			homeless.append(stack)
	return inv


func _save() -> void:
	if autosave:
		FileManager.save_profile()


func _log(text: String) -> void:
	if Debug.get_setting("verbose_logging"):
		print("[PlayerProgress] ", text)
