extends CanvasLayer

const ITEM_TOOLTIP := preload("res://game/mecha/ItemTooltip.tscn")
const ICONS := "res://game/ui/mech_os/icons/"
## Gap (px) between a kill record and the loot window it sits beside.
const KILL_RECORD_GAP := 16.0

# Registry of available apps: app_id -> PackedScene
var app_registry: Dictionary = {}
var app_openers: Dictionary = {}  # app_id -> Callable

# Currently open windows: app_id -> MechWindow instance
var open_windows: Dictionary = {}

# The control node that holds all windows
@onready var window_layer: Control = $WindowLayer
@onready var taskbar: Panel = $Taskbar
@onready var drag_layer: Control = $DragLayer


var is_active: bool = true
var drag_manager: DragManager = null
var mouse_over_window: bool = false
var player_ref: Node = null

# Whether the equipment window lets parts be swapped. Expedition turns this
# off (no part swaps mid-run); the Hangar zone will control it later.
var equipment_customizable: bool = true
# Whether inventory right-click menus offer Recycle. Only the Hangar turns it
# on (PlayerProgress also refuses during an expedition).
var recycling_enabled: bool = false

## The apps of home, on the sidebar only there (the hub, and the Hangar
## screen for some): set_home_apps.
const HOME_APPS := ["materials", "fabricator", "facilities", "net", "stash", "simulator", "pilots"]

signal deployment_changed

## On in the hub, a field where the home apps stay on the sidebar
## (FieldMode hides nothing there).
var home_field := false:
	set(value):
		if home_field == value:
			return
		home_field = value
		if field_mode != null:
			field_mode.home_changed()
## On while the pilot is at the desk in the hub: a window is open there, so
## the sidebar and the windows stay up and the pointer is free without the
## free-cursor key (the Hub sets it; FieldMode reads it).
var desk_open := false
var field_mode: FieldMode = null

## Set by the hub: DEP's button calls it with the chosen site (a
## DeploymentsWindow.SITES entry, or {} to stand down) instead of launching
## the expedition, and the hub sends the pilot out by the road. Not valid
## anywhere else.
var deploy_handler := Callable()
## The site the pilot is cleared to deploy to ({} for none): set by the hub,
## shown by DEP.
var cleared_site: Dictionary = {}:
	set(value):
		cleared_site = value
		deployment_changed.emit()

var context_menu: ContextMenu = null
var context_actions: Dictionary = {}
var _rmb_armed: bool = false


func _ready() -> void:
	layer = 10  # above game world, below pause menu
	drag_manager = DragManager.new()
	add_child(drag_manager)
	drag_manager.setup(drag_layer)
	_register_apps()
	var tooltip: ItemTooltip = ITEM_TOOLTIP.instantiate()
	drag_layer.add_child(tooltip)
	drag_manager.tooltip = tooltip
	context_menu = ContextMenu.new()
	add_child(context_menu)  # last child, so it draws above windows and the drag layer
	_register_context_actions()
	MouseManager.cursor_mode_changed.connect(_on_cursor_mode_changed)
	_on_cursor_mode_changed(MouseManager.cursor_mode)
	field_mode = FieldMode.new()
	add_child(field_mode)

#func _process(_delta: float) -> void:
#	if not is_active:
#		return
#	
#	var was_over := mouse_over_window
##	mouse_over_window = _is_mouse_over_any_window()
	
#	if mouse_over_window and not was_over:
##		MouseManager.show_cursor()
#	elif not mouse_over_window and was_over:
#		MouseManager.hide_cursor()

# Item tooltips: only while the mouse belongs to Mech OS and no menu is up.
func _process(_delta: float) -> void:
	if not is_active or MouseManager.is_aiming() or context_menu.is_open():
		drag_manager.update_tooltip(false)
	else:
		drag_manager.update_tooltip(true)

func _input(event: InputEvent) -> void:
	if not is_active or MouseManager.is_aiming():
		return

	if context_menu.is_open():
		if context_menu.handle_input(event):
			get_viewport().set_input_as_handled()
			return
		if context_menu.is_mouse_over():
			return  # leave it for the menu's buttons (stops drags starting underneath)

	if drag_manager.handle_input(event):
		get_viewport().set_input_as_handled()
		return

	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
		if event.pressed:
			_rmb_armed = true
		elif _rmb_armed:
			_rmb_armed = false
			if _open_context_menu():
				get_viewport().set_input_as_handled()


func _register_apps() -> void:
	# Register window scenes here
	# Example:
	# register_app("inventory", preload("res://game/ui/mech_os/windows/InventoryWindow.tscn"))
	# register_app("hangar", preload("res://game/ui/mech_os/windows/DeploymentsWindow.tscn"))

	register_app("equipment", preload("res://game/ui/mech_os/windows/EquipmentWindow.tscn"), "EQP", preload(ICONS + "eqp.svg"), "Equipment")
	register_app("mech_cargo", null, "CGO", preload(ICONS + "cgo.svg"), "Mech cargo")
	app_openers["mech_cargo"] = _open_mech_cargo
	# Home only: what is kept there (the hub's Warehouse).
	register_app("stash", null, "STS", preload(ICONS + "sts.svg"), "Stash")
	app_openers["stash"] = open_stash
	set_app_available("stash", false)
	register_app("materials", preload("res://game/ui/mech_os/windows/MaterialsWindow.tscn"), "MAT", preload(ICONS + "mat.svg"), "Materials")
	set_app_available("materials", false)
	# Hangar only too, like MAT: the Fabricator and the facilities.
	register_app("fabricator", preload("res://game/ui/mech_os/windows/FabricatorWindow.tscn"), "FAB", preload(ICONS + "fab.svg"), "Fabricator")
	set_app_available("fabricator", false)
	register_app("facilities", preload("res://game/ui/mech_os/windows/FacilitiesWindow.tscn"), "FAC", preload(ICONS + "fac.svg"), "Facilities")
	set_app_available("facilities", false)
	register_app("messenger", preload("res://game/ui/mech_os/windows/MessengerWindow.tscn"), "MSG", preload(ICONS + "msg.svg"), "Messenger")
	register_app("deployments", preload("res://game/ui/mech_os/windows/DeploymentsWindow.tscn"), "DEP", preload(ICONS + "dep.svg"), "Deployments")
	# Home only: the other modes (test arena, observer, the onboarding again).
	register_app("simulator", preload("res://game/ui/mech_os/windows/SimulatorWindow.tscn"), "SIM", preload(ICONS + "sim.svg"), "Simulator")
	set_app_available("simulator", false)
	register_app("pilots", null, "PLT", preload(ICONS + "plt.svg"), "Pilots")
	app_openers["pilots"] = open_profiles
	set_app_available("pilots", false)
	register_app("log", preload("res://game/ui/mech_os/windows/LogWindow.tscn"), "LOG", preload(ICONS + "log.svg"), "Log")
	register_app("local", preload("res://game/ui/mech_os/windows/LocalWindow.tscn"), "LOC", preload(ICONS + "loc.svg"), "Local")
	register_app("system", preload("res://game/ui/mech_os/windows/SystemWindow.tscn"), "SYS", preload(ICONS + "sys.svg"), "System", true)
	# The browser: Hangar only for now, like MAT (HangarScreen turns it on).
	register_app("net", preload("res://game/ui/mech_os/windows/NetWindow.tscn"), "NET", preload(ICONS + "net.svg"), "Browser", true)
	app_openers["net"] = open_net
	set_app_available("net", false)
	# No sidebar tile: opened by "Compare to..." on a part (open_compare).
	register_app("compare", preload("res://game/ui/mech_os/windows/CompareWindow.tscn"))


func open_profiles() -> void:
	TransitionManager.transition_to(Profiles.SCENE_PATH, "Loading Pilot Profiles...")


func register_app(app_id: String, scene: PackedScene, code: String = "",
		icon: Texture2D = null, full_name: String = "", bottom: bool = false) -> void:
	app_registry[app_id] = scene
	if code != "":
		taskbar.add_app_button(app_id, code, icon, full_name, bottom)

# Shows or hides an app's taskbar button, for apps that only make sense on
# some screens. Hiding it closes the app's window.
func set_app_available(app_id: String, available: bool) -> void:
	taskbar.set_app_button_visible(app_id, available)
	if not available and open_windows.has(app_id):
		close_app(app_id)


func is_app_available(app_id: String) -> bool:
	return taskbar.is_app_button_visible(app_id)


## Shows or hides the HOME_APPS tiles (all of them, or the ones listed).
func set_home_apps(available: bool, apps: Array = HOME_APPS) -> void:
	for app_id in apps:
		set_app_available(app_id, available)


func open_app(app_id: String) -> MechWindow:
	if open_windows.has(app_id):
		focus_window(open_windows[app_id])
		return open_windows[app_id]
	
	if not app_registry.has(app_id):
		push_error("MechOS: Unknown app_id '%s'" % app_id)
		return null
	
	var scene: PackedScene = app_registry[app_id]
	if scene == null:
		return null  # on the sidebar, but its window isn't built yet
	var window: MechWindow = scene.instantiate()
	window.app_id = app_id
	
	window_layer.add_child(window)
	window.size = window.min_size
	
	open_windows[app_id] = window
	taskbar.set_app_open(app_id, true)
	
	window.closed.connect(_on_window_closed)
	window.focused.connect(_on_window_focused)
	
	# Auto-setup for windows that need the player reference
	if window.has_method("setup") and player_ref != null:
		if window is EquipmentWindow:
			window.setup(player_ref)
			window.set_customize(equipment_customizable)
	
	_center_window(window)
	focus_window(window)
	
	return window

func close_app(app_id: String) -> void:
	context_menu.close()
	if not open_windows.has(app_id):
		return
	var window = open_windows[app_id]
	drag_manager.unregister_window(window)
	open_windows.erase(app_id)
	taskbar.set_app_open(app_id, false)
	window.queue_free()


func toggle_app(app_id: String) -> void:
	if not is_app_available(app_id):
		return
	if open_windows.has(app_id):
		if open_windows[app_id].closable:
			close_app(app_id)
		else:
			focus_window(open_windows[app_id])
	elif app_openers.has(app_id):
		app_openers[app_id].call()		
	else:
		open_app(app_id)


func focus_window(window: MechWindow) -> void:
	for app_id in open_windows:
		open_windows[app_id].set_focused(false)
	window.move_to_front()
	window.set_focused(true)


func is_app_open(app_id: String) -> bool:
	return open_windows.has(app_id)

func set_active(active: bool) -> void:
	is_active = active
	visible = active
	if not active:
		close_all()
		#if mouse_over_window:
		#	mouse_over_window = false
		#	MouseManager.hide_cursor()


func close_all() -> void:
	context_menu.close()
	drag_manager.cancel_drag()
	for app_id in open_windows.keys():
		close_app(app_id)
	#if mouse_over_window:
	#	mouse_over_window = false
	#	MouseManager.hide_cursor()
		

func _is_mouse_over_any_window() -> bool:
	var mouse_pos := get_viewport().get_mouse_position()
	
	# Check taskbar
	if taskbar.get_global_rect().has_point(mouse_pos):
		return true
	
	# Check open windows
	for app_id in open_windows:
		var window: MechWindow = open_windows[app_id]
		if window.visible and window.get_global_rect().has_point(mouse_pos):
			return true
	
	return false

func _on_window_closed(window: MechWindow) -> void:
	context_menu.close()
	drag_manager.unregister_window(window)
	if open_windows.has(window.app_id):
		open_windows.erase(window.app_id)
		taskbar.set_app_open(window.app_id, false)
	window.queue_free()

func _on_window_focused(window: MechWindow) -> void:
	focus_window(window)


func _center_window(window: MechWindow) -> void:
	var screen_size := get_viewport().get_visible_rect().size
	window.position = ((screen_size - window.size) * 0.5).floor()

func open_inventory(app_id: String, inv: Inventory, title: String) -> MechWindow:
	if open_windows.has(app_id):
		focus_window(open_windows[app_id])
		return open_windows[app_id]
	
	var scene: PackedScene = preload("res://game/ui/mech_os/windows/InventoryWindow.tscn")
	var window = scene.instantiate()
	window.app_id = app_id
	
	window_layer.add_child(window)
	window.size = window.min_size
	
	open_windows[app_id] = window
	taskbar.set_app_open(app_id, true)
	
	window.closed.connect(_on_window_closed)
	window.focused.connect(_on_window_focused)
	
	window.setup(inv, title)
	_center_window(window)
	focus_window(window)

	return window


## Shows a wreck's kill record (KillRecordWindow) to the left of `beside`
## (its loot window), or centred, and closes it when `beside` goes. One at a
## time: a new one replaces the last.
func open_kill_record(record: Dictionary, beside: MechWindow = null) -> MechWindow:
	close_app("kill_record")
	var window: KillRecordWindow = preload("res://game/ui/mech_os/windows/KillRecordWindow.tscn").instantiate()
	window.app_id = "kill_record"
	window_layer.add_child(window)
	window.size = window.min_size
	open_windows["kill_record"] = window
	window.closed.connect(_on_window_closed)
	window.focused.connect(_on_window_focused)
	window.setup(record)
	if is_instance_valid(beside):
		window.position = Vector2(maxf(beside.position.x - window.size.x - KILL_RECORD_GAP, 0.0), beside.position.y)
		beside.tree_exiting.connect(_close_kill_record_of.bind(window))
		focus_window(beside)
	else:
		_center_window(window)
	return window


func _close_kill_record_of(window: MechWindow) -> void:
	if open_windows.get("kill_record") == window:
		close_app("kill_record")


## Opens NET (or brings it to the front) and loads the address, the home
## page when it's empty. Nothing while NET isn't available (the field, the
## title screen).
func open_net(url := "") -> MechWindow:
	if not is_app_available("net"):
		return null
	var window: NetWindow = open_app("net")
	if window != null:
		window.navigate(url if url != "" else NetWindow.HOME_URL)
	return window


## Opens COMPARE on a part ({"part_type", "part_id", "grade", "place"}, see
## CompareWindow), replacing what it showed.
func open_compare(subject: Dictionary) -> MechWindow:
	if subject.is_empty():
		return null
	var window: CompareWindow = open_app("compare")
	if window != null:
		window.set_subject(subject)
	return window

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		close_all()
#
func open_equipment(mecha: Mecha) -> MechWindow:
	var window = open_app("equipment")
	if window != null and window.has_method("setup"):
		window.setup(mecha)
		window.set_customize(equipment_customizable)
	return window
	
func set_player(player: Node) -> void:
	player_ref = player


func set_equipment_customizable(enabled: bool) -> void:
	equipment_customizable = enabled
	if open_windows.has("equipment"):
		open_windows["equipment"].set_customize(enabled)

# In AIM the mouse belongs to the mech: windows and taskbar ignore it.
func _on_cursor_mode_changed(_mode) -> void:
	var behaviour := Control.MOUSE_BEHAVIOR_DISABLED if MouseManager.is_aiming() \
		else Control.MOUSE_BEHAVIOR_INHERITED
	window_layer.mouse_behavior_recursive = behaviour
	taskbar.mouse_behavior_recursive = behaviour
	if MouseManager.is_aiming():
		context_menu.close()
		drag_manager.cancel_drag()
		_rmb_armed = false

#Context Menu Functions

func register_context_action(target_type: String, action: Dictionary) -> void:
	if not context_actions.has(target_type):
		context_actions[target_type] = []
	context_actions[target_type].append(action)


func _open_context_menu() -> bool:
	var context := _find_context_target(get_viewport().get_mouse_position())
	if context.is_empty():
		return false
	return open_context_menu(context)


# Opens the menu at the mouse for a context built elsewhere, for screens that
# handle their own right-click. The context needs "type" and a "source" node
# (the menu checks it's still valid).
func open_context_menu(context: Dictionary) -> bool:
	var mouse_pos := get_viewport().get_mouse_position()
	context["screen_pos"] = mouse_pos
	var actions := _get_context_actions(context)
	if actions.is_empty():
		return false
	context_menu.open(actions, context, mouse_pos)
	return true


# Walk up from the hovered Control; the first node that claims the click wins.
func _find_context_target(global_pos: Vector2) -> Dictionary:
	var node: Node = get_viewport().gui_get_hovered_control()
	while node != null:
		if node.has_method("get_context_target"):
			var target: Dictionary = node.get_context_target(global_pos)
			if not target.is_empty():
				target["source"] = node
				return target
		node = node.get_parent()
	return {}


func _get_context_actions(context: Dictionary) -> Array:
	var result: Array = []
	for action in context_actions.get(context["type"], []):
		var visible_if = action.get("visible_if")
		if visible_if is Callable and not visible_if.call(context):
			continue
		result.append(action)
	result.sort_custom(func(a, b): return a.get("priority", 0) < b.get("priority", 0))
	return result


func _register_context_actions() -> void:
	register_context_action("window", {
		"id": "centre", "label": "Centre", "priority": 10,
		"run": func(ctx): _center_window(ctx["target"]),
	})
	register_context_action("window", {
		"id": "close", "label": "Close", "priority": 100, "group": "close",
		"visible_if": func(ctx): return ctx["target"].closable,
		"run": func(ctx): close_app(ctx["target"].app_id),
	})

	# Looting: move items from any other inventory (container, wreck) into
	# the player's cargo without dragging.
	register_context_action("item", {
		"id": "take", "label": "Take", "priority": 0,
		"visible_if": _is_loot_context,
		"enabled_if": func(ctx): return "" if _player_cargo().has_room_for(ctx["stack"]) else "NO SPACE",
		"run": func(ctx):
			ctx["inventory"].transfer_stack_to(ctx["stack"], _player_cargo())
			refresh_inventory_windows(),
	})
	for target_type in ["item", "inventory"]:
		register_context_action(target_type, {
			"id": "take_all", "label": "Take all", "priority": 1,
			"visible_if": _is_loot_context,
			"enabled_if": func(ctx): return "" if _cargo_fits_any(ctx["inventory"]) else "NO SPACE",
			"run": func(ctx):
				ctx["inventory"].transfer_all_to(_player_cargo())
				refresh_inventory_windows(),
		})

	# A part anywhere: in a grid ("item" with a part stack), in an EQP slot or
	# on amazing.com ("part"). CompareWindow reads both shapes.
	for target_type in ["item", "part"]:
		register_context_action(target_type, {
			"id": "compare", "label": "Compare to...", "priority": 5, "group": "inspect",
			"visible_if": func(ctx): return not CompareWindow.subject_from_context(ctx).is_empty(),
			"run": func(ctx): open_compare(CompareWindow.subject_from_context(ctx)),
		})
	# A part on an amazing.com page.
	register_context_action("part", {
		"id": "view_product", "label": "View product", "priority": 2, "group": "store",
		"visible_if": func(ctx): return ctx.get("from_store", false) and is_app_available("net"),
		"run": func(ctx): open_net(NetSites.product_url(ctx["part_type"], ctx["part_id"])),
	})
	register_context_action("part", {
		"id": "add_to_cart", "label": "Add to cart", "priority": 3, "group": "store",
		"visible_if": func(ctx): return ctx.get("from_store", false),
		"enabled_if": func(ctx): return "" if Store.is_listed(ctx["part_type"], ctx["part_id"]) else "NOT SOLD",
		"run": func(ctx):
			Store.add_to_cart(ctx["part_type"], ctx["part_id"])
			AudioManager.play_sfx("keystrike"),
	})
	# NET's Manufacturers menu: every maker's own site.
	var makers := Manufacturers.real_ids()
	for i in makers.size():
		var maker_id: String = makers[i]
		register_context_action("net_makers", {
			"id": "maker_" + maker_id, "label": Manufacturers.display_name(maker_id), "priority": i,
			"run": func(ctx):
				var window = ctx.get("window")
				if is_instance_valid(window):
					window.navigate(Manufacturers.domain_of(maker_id)),
		})

	# Recycling (Hangar only): salvage and parts -> materials. Only offered
	# when the context says recycling is allowed here ("recycle_allowed", set by
	# the Hangar); PlayerProgress also refuses during an expedition. Shown greyed
	# out for things that can't be recycled, so the option is discoverable.
	# The label previews what recycling gives; weapons and high tech ask first.
	register_context_action("item", {
		"id": "recycle", "priority": 20, "group": "recycle",
		"label": func(ctx): return _recycle_label(ctx["stack"]),
		"visible_if": func(ctx): return ctx.get("recycle_allowed", false),
		"enabled_if": func(ctx): return "" if PlayerProgress.can_recycle(ctx["stack"]) else "CAN'T RECYCLE",
		"confirm": func(ctx): return _recycle_question(ctx["stack"]),
		"run": func(ctx):
			PlayerProgress.recycle_stack(ctx["inventory"], ctx["stack"])
			_refresh_after_inventory_change(ctx),
	})
	for target_type in ["item", "inventory"]:
		register_context_action(target_type, {
			"id": "recycle_all", "label": "Recycle all salvage", "priority": 21, "group": "recycle",
			"visible_if": func(ctx): return ctx.get("recycle_allowed", false) and not ctx["inventory"].is_empty(),
			"enabled_if": func(ctx): return "" if _has_recyclable(ctx["inventory"]) else "NO SALVAGE",
			"confirm": func(ctx): return "Confirm: includes high-tech salvage?" if _has_high_tech(ctx["inventory"]) else "",
			"run": func(ctx):
				PlayerProgress.recycle_all(ctx["inventory"])
				_refresh_after_inventory_change(ctx),
		})

	# Selling (Hangar only, like recycling): items -> credits, at
	# PlayerProgress.SELL_RATE of their value. Big sales ask first.
	register_context_action("item", {
		"id": "sell", "priority": 30, "group": "sell",
		"label": func(ctx): return _sell_label(PlayerProgress.sell_value(ctx["stack"]), "Sell"),
		"visible_if": func(ctx): return ctx.get("recycle_allowed", false),
		"enabled_if": func(ctx): return "" if PlayerProgress.can_sell(ctx["stack"]) else "NO VALUE",
		"confirm": func(ctx): return _sell_question(PlayerProgress.sell_value(ctx["stack"])),
		"run": func(ctx):
			PlayerProgress.sell_stack(ctx["inventory"], ctx["stack"])
			_refresh_after_inventory_change(ctx),
	})
	for target_type in ["item", "inventory"]:
		register_context_action(target_type, {
			"id": "sell_all", "priority": 31, "group": "sell",
			"label": func(ctx): return _sell_label(PlayerProgress.salvage_sell_value(ctx["inventory"]), "Sell all salvage"),
			"visible_if": func(ctx): return ctx.get("recycle_allowed", false) and not ctx["inventory"].is_empty(),
			"enabled_if": func(ctx): return "" if _has_sellable_salvage(ctx["inventory"]) else "NO SALVAGE",
			"confirm": func(ctx): return _sell_question(PlayerProgress.salvage_sell_value(ctx["inventory"])),
			"run": func(ctx):
				PlayerProgress.sell_all_salvage(ctx["inventory"])
				_refresh_after_inventory_change(ctx),
		})


# Salvage only: "Recycle all salvage" never takes weapons.
func _has_recyclable(inv: Inventory) -> bool:
	for stack in inv.get_stacks():
		if not stack.is_part() and PlayerProgress.can_recycle(stack):
			return true
	return false


# Parts and high-tech salvage ask before they're recycled.
func _recycle_question(stack: item_stack) -> String:
	if not PlayerProgress.can_recycle(stack):
		return ""
	if stack.is_part():
		return "Confirm: recycle this part?"
	if _is_high_tech(stack):
		return "Confirm: recycle high-tech item?"
	return ""


# "Recycle (200 kg Steel, 40 L Oil)", "Recycle (250 ct)" for currency (and
# "+ 3 ct" for Recycler by-products), or just "Recycle" when it can't be.
func _recycle_label(stack: item_stack) -> String:
	if not PlayerProgress.can_recycle(stack):
		return "Recycle"
	if PlayerProgress.is_currency(stack):
		return "Recycle (%d ct)" % PlayerProgress.currency_value(stack)
	var text := Materials.describe(PlayerProgress.recycle_value(stack))
	var byproducts := PlayerProgress.recycle_byproducts(stack)
	if byproducts > 0:
		text += " + %d ct" % byproducts
	return "Recycle (%s)" % text


# "Sell (120 ct)", or just "Sell" when it's worth nothing.
func _sell_label(value: int, text: String) -> String:
	return "%s (%d ct)" % [text, value] if value > 0 else text


func _sell_question(value: int) -> String:
	return "Confirm: sell for %d ct?" % value if value > PlayerProgress.SELL_CONFIRM_OVER else ""


# Salvage only: "Sell all salvage" never takes parts or weapons.
func _has_sellable_salvage(inv: Inventory) -> bool:
	for stack in inv.get_stacks():
		if not stack.is_part() and PlayerProgress.can_sell(stack):
			return true
	return false


func _is_high_tech(stack: item_stack) -> bool:
	return PlayerProgress.can_recycle(stack) and stack.get_tech_tier() == item_data.TechTier.HIGH


func _has_high_tech(inv: Inventory) -> bool:
	for stack in inv.get_stacks():
		if not stack.is_part() and _is_high_tech(stack):
			return true
	return false


# Redraws Mech OS windows and the screen that opened the menu, if it can.
func _refresh_after_inventory_change(ctx: Dictionary) -> void:
	refresh_inventory_windows()
	var source = ctx.get("source")
	if is_instance_valid(source) and source.has_method("refresh"):
		source.refresh()


func _player_cargo() -> Inventory:
	if is_instance_valid(player_ref) and player_ref.get("mech_inventory") is Inventory:
		return player_ref.mech_inventory
	return null


# Right-clicked an inventory that isn't the player's own cargo or stash,
# while there is a cargo to take into.
func _is_loot_context(ctx: Dictionary) -> bool:
	var cargo := _player_cargo()
	var inv = ctx.get("inventory")
	return cargo != null and inv != cargo and inv != PlayerProgress.get_stash_inventory() and not inv.is_empty()


func _cargo_fits_any(source: Inventory) -> bool:
	var cargo := _player_cargo()
	for stack in source.get_stacks():
		if cargo.has_room_for(stack):
			return true
	return false


# Redraws every open inventory window and its item count / weight.
func refresh_inventory_windows() -> void:
	for window in open_windows.values():
		if window is InventoryWindow:
			window.refresh()
			
			
## The stash, with the mech cargo beside it to move things across. Home only.
func open_stash() -> MechWindow:
	if not is_app_available("stash"):
		return null
	var first := not open_windows.has("stash")
	var stash := open_inventory("stash", PlayerProgress.get_stash_inventory(), "STASH")
	if first and player_ref != null and player_ref.get("mech_inventory") != null and not open_windows.has("mech_cargo"):
		var cargo := open_inventory("mech_cargo", player_ref.mech_inventory, "MECH CARGO")
		var screen_size := get_viewport().get_visible_rect().size
		var gap := 20.0
		var left := maxf((screen_size.x - cargo.size.x - stash.size.x - gap) * 0.5, 80.0)
		cargo.position = Vector2(left, cargo.position.y).floor()
		stash.position = Vector2(left + cargo.size.x + gap, stash.position.y).floor()
		focus_window(stash)
	return stash


func _open_mech_cargo() -> void:
	if player_ref == null or player_ref.get("mech_inventory") == null:
		return
	open_inventory("mech_cargo", player_ref.mech_inventory, "MECH CARGO")
