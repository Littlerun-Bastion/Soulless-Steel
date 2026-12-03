extends CanvasLayer

const LOCKING_SPRITES = {
	"locking": preload("res://assets/images/ui/player_ui/locking_on_highlight.png"),
	"locked": preload("res://assets/images/ui/player_ui/locked_on_highlight.png"),
	"locking_ecm": preload("res://assets/images/ui/player_ui/locking_on_ecm_highlight.png")
}
const HOLE_FADE_DUR = .1
const BULLET_THRESHOLD = .75 #Below this structural health (armour and components) hits leave holes
const BULLET_CHANCE = .8 #Chance that a bullet will appear on hud
const LOCKING_INIT_SCALE = .15
const LOCKING_FINAL_SCALE = .25
const LOCKING_INIT_BLINK = .7
const LOCKING_FINAL_BLINK = 15.0
const BLINK_PITCH_TARGET_MOD = .40

@onready var Cursor = $SubViewportContainer/SubViewport/MechaCursorCrosshair
@onready var PlayerRadar = $SubViewportContainer/SubViewport/PlayerRadar
@onready var DashCooldown = $SubViewportContainer/SubViewport/DashCooldown
@onready var Bulletholes = $SubViewportContainer/SubViewport/Bulletholes
@onready var LockingSprite = $SubViewportContainer/SubViewport/LockingSprite
@onready var LockingAnim = $SubViewportContainer/SubViewport/LockingSprite/AnimationPlayer
@onready var ConstantBlinkingSFX = $SubViewportContainer/SubViewport/ConstantBlinkingSFX
@onready var StatusChirpSFX = $SubViewportContainer/SubViewport/StatusChirpSFX
# Bottom left: frame readout + gauges (shield, coolant, hull temperature,
# battery, dash, load). Bottom right: weapon list. Both are built in code
# (game/ui/hud/).
@onready var hud_status: HudStatus = $SubViewportContainer/SubViewport/HudStatus
@onready var hud_weapons: HudWeapons = $SubViewportContainer/SubViewport/HudWeapons
# Top: the strip text (site, grid square, clock), one alert at a time in the
# middle, and the [E] prompt over the nearest container (all game/ui/hud/).
@onready var top_strip: HudTopStrip = $TopStrip
@onready var hud_alerts: HudAlerts = $SubViewportContainer/SubViewport/HudAlerts
@onready var interact_prompt: InteractPrompt = $SubViewportContainer/SubViewport/InteractPrompt
@onready var exit_marker: ExitMarker = $SubViewportContainer/SubViewport/ExitMarker
# Ping contacts (wards, drones) as markers through walls (game/ui/hud/).
@onready var hud_contacts: HudContacts = $SubViewportContainer/SubViewport/HudContacts
# Brackets round the salvage sources in sight (game/ui/hud/).
@onready var hud_salvage: HudSalvage = $SubViewportContainer/SubViewport/HudSalvage
# Mechas the Seeker covers, outlined (game/ui/hud/).
@onready var hud_vision_outlines: HudVisionOutlines = $SubViewportContainer/SubViewport/HudVisionOutlines
# Local: name tags and speech boxes over mechas, the feed (top left) and the
# quick chat menu under it (game/ui/hud/).
@onready var hud_world_labels: HudWorldLabels = $SubViewportContainer/SubViewport/HudWorldLabels
@onready var hud_local_feed: HudLocalFeed = $SubViewportContainer/SubViewport/HudLocalFeed
@onready var hud_quick_chat: HudQuickChat = $SubViewportContainer/SubViewport/HudQuickChat
# The sensor sweep's aim and readout, under the alerts (game/ui/hud/).
@onready var hud_sweep: HudSweep = $SubViewportContainer/SubViewport/HudSweep
@onready var hud_viewport: SubViewport = $SubViewportContainer/SubViewport
@onready var mission_tracker = $SubViewportContainer/SubViewport/MissionTracker

signal booted

const CINEMATIC_LAYER := 1 << 1

var _full_cull_mask := 0
var _cinematic := false
var _boot: HudBoot = null


var player = false
var mechas

var cockpit_warning_active = false
var cockpit_warning_timer = 0.0
var flagged_warning_active = false


func toggle_inventory():
	pass




# The squad orders menu (made in setup, beside the quick chat menu).
var hud_squad_orders: HudSquadOrders = null
# Brackets round the map's exits and the hub's facilities, and the arrows
# to the facilities (game/ui/hud/; made in setup, under the salvage brackets).
var hud_markers: HudMarkers = null


# The quick chat and squad orders menus take their keys before the game and
# the pause menu do.
func _input(event: InputEvent) -> void:
	if player and (hud_quick_chat.handle_input(event) or (hud_squad_orders != null and hud_squad_orders.handle_input(event))):
		get_viewport().set_input_as_handled()


func _process(dt):
	var profile_start := FrameProfiler.start()
	_process_step(dt)
	FrameProfiler.add("hud", profile_start)


func _process_step(dt):
	if player:
		update_cursor()
		
		# The status names show as an alert (HudAlerts); the chirp stays here.
		if player.has_any_status():
			if not StatusChirpSFX.playing:
				StatusChirpSFX.play()
		else:
			StatusChirpSFX.playing = false
		
		var v_trans = get_viewport().canvas_transform
		if player.get_locked_to():
			LockingSprite.texture = LOCKING_SPRITES.locked
			LockingSprite.global_position = v_trans * player.get_locked_to().global_position
			LockingSprite.scale = Vector2(LOCKING_FINAL_SCALE, LOCKING_FINAL_SCALE)
			LockingAnim.play("static")
			if not ConstantBlinkingSFX.playing:
				ConstantBlinkingSFX.play()
		elif player.get_locking_to():
			# Locking has begun (the settle is over): the sprite is on the
			# target from now on, growing and blinking faster with the
			# progress. This is the reveal (Mecha's lock rules).
			ConstantBlinkingSFX.stop()
			LockingSprite.texture = LOCKING_SPRITES.locking
			var prog = player.get_locking_to().progress
			var mecha = player.get_locking_to().mecha
			var pos = mecha.global_position
			var sc = LOCKING_INIT_SCALE -  LOCKING_INIT_SCALE*prog + LOCKING_FINAL_SCALE*prog
			var blink_speed = LOCKING_INIT_BLINK -  LOCKING_INIT_BLINK*prog + LOCKING_FINAL_BLINK*prog
			if player.ecm_strength_difference > 0.0:
				LockingSprite.texture = LOCKING_SPRITES.locking_ecm
			LockingSprite.scale = Vector2(sc, sc)
			LockingSprite.global_position = v_trans * pos
			LockingAnim.play("blinking")
			LockingAnim.speed_scale = blink_speed
		else:
			ConstantBlinkingSFX.stop()
			LockingAnim.stop()
			LockingSprite.hide()
		_update_lock_warning(dt)


# THE LOCK WARNING: someone locking the player (Mecha.lock_warning). While
# it narrows, a beep that comes faster as the lock grows, from
# LOCK_BEEP_SLOW to LOCK_BEEP_FAST s apart; once locked, a steady tone. The
# text is HudAlerts', the arc the radar's. Placeholder sounds.
const LOCK_BEEP_SLOW := 0.6
const LOCK_BEEP_FAST := 0.08
const LOCK_BEEP_SFX := "select"
const LOCK_TONE_STREAM := preload("res://assets/audio/sfx/example_locked_tone.ogg")
const LOCK_TONE_PITCH := 0.7
var _lock_beep_timer := 0.0
var _lock_tone: AudioStreamPlayer = null


func _update_lock_warning(dt: float) -> void:
	var warning: Dictionary = player.lock_warning() if player.has_method("lock_warning") else {}
	var locked: bool = not warning.is_empty() and warning.state == "locked"
	if _lock_tone == null:
		_lock_tone = AudioStreamPlayer.new()
		_lock_tone.stream = LOCK_TONE_STREAM
		_lock_tone.pitch_scale = LOCK_TONE_PITCH
		_lock_tone.bus = &"SFX"
		add_child(_lock_tone)
	if locked and not _lock_tone.playing:
		_lock_tone.play()
	elif not locked and _lock_tone.playing:
		_lock_tone.stop()
	if warning.is_empty() or locked:
		_lock_beep_timer = 0.0
		return
	_lock_beep_timer -= dt
	if _lock_beep_timer <= 0.0:
		AudioManager.play_sfx(LOCK_BEEP_SFX)
		_lock_beep_timer = lock_beep_interval(float(warning.progress))


## How far apart (s) the warning's beeps come at `progress` (0..1).
static func lock_beep_interval(progress: float) -> float:
	return lerpf(LOCK_BEEP_SLOW, LOCK_BEEP_FAST, clampf(progress, 0.0, 1.0))

func _ready() -> void:
	_full_cull_mask = hud_viewport.canvas_cull_mask
	_draw_in_cinematic(hud_world_labels)
	_boot = HudBoot.new()
	_boot.booted.connect(booted.emit)
	_boot.lit_changed.connect(_refresh_top_strip)
	add_child(_boot)


func _draw_in_cinematic(item: Node) -> void:
	if item is CanvasItem:
		item.visibility_layer |= CINEMATIC_LAYER
	for child in item.get_children():
		_draw_in_cinematic(child)


## While a scene plays only the names and speech over the mechas stay drawn.
func set_cinematic(on: bool) -> void:
	_cinematic = on
	hud_viewport.canvas_cull_mask = CINEMATIC_LAYER if on else _full_cull_mask
	_refresh_top_strip()


func is_cinematic() -> bool:
	return hud_viewport.canvas_cull_mask == CINEMATIC_LAYER


## Nothing drawn until boot() brings it back.
func go_dark() -> void:
	_boot.go_dark(_boot_systems())
	_refresh_top_strip()


func boot() -> void:
	_boot.boot()


func is_dark() -> bool:
	return _boot.is_dark()


func is_booting() -> bool:
	return _boot.is_booting()


func get_boot_log_text() -> String:
	return _boot.get_log_text()


func _boot_systems() -> Array:
	var systems := [
		["FRAME", [hud_status]],
		["WEAPONS", [hud_weapons]],
		["TARGETING", [Cursor, LockingSprite, DashCooldown]],
		["RADAR", [PlayerRadar]],
		["NAV", [top_strip, mission_tracker, exit_marker, interact_prompt]],
	]
	if hud_markers != null:
		systems[4][1].append(hud_markers)
	var named := []
	for system in systems:
		named.append_array(system[1])
	systems.append(["COMMS", hud_viewport.get_children().filter(func(n): return n is CanvasItem and not n in named)])
	return systems


func _refresh_top_strip() -> void:
	top_strip.visible = not _cinematic and player is Node and _boot.is_lit(top_strip)


func setup(player_ref, mechas_ref):
	player = player_ref
	mechas = mechas_ref
	player.connect("took_damage",Callable(self,"_on_player_took_damage"))
	player.connect("shoot_signal",Callable(self,"_on_player_shoot"))
	player.connect("update_reload_mode",Callable(self,"_on_reload_mode_update"))
	player.connect("update_lock_mode",Callable(self,"_on_lock_mode_update"))
	player.connect("reloading",Callable(self,"_on_reloading"))
	player.connect("finished_reloading",Callable(self,"update_cursor"))
	player.connect("component_damaged",Callable(self,"_on_component_damaged"))
	player.connect("component_destroyed_alert",Callable(self,"_on_component_destroyed"))
	player.connect("cockpit_exposed",Callable(self,"_on_cockpit_exposed"))
	player.connect("core_shell_destroyed",Callable(self,"_on_core_shell_destroyed"))
	player.connect("flagged",Callable(self,"_on_flagged"))
	player.connect("system_degraded",Callable(self,"_on_system_degraded"))
	Cursor.connect("enter_lock_mode",Callable(player,"_on_enter_lock_mode"))
	setup_cursor()
	hud_status.setup(player)
	hud_weapons.is_lost = hud_status.wireframe.is_weapon_lost
	hud_weapons.setup(player)
	hud_alerts.setup(player)
	interact_prompt.setup(player)
	hud_contacts.setup(player, mechas)
	hud_salvage.setup(player)
	hud_vision_outlines.setup(player)
	hud_world_labels.setup(player, mechas)
	hud_quick_chat.setup(player)
	if hud_squad_orders == null:
		hud_squad_orders = HudSquadOrders.new()
		hud_squad_orders.theme = hud_quick_chat.theme
		hud_quick_chat.get_parent().add_child(hud_squad_orders)
		hud_squad_orders.position = hud_quick_chat.position
	hud_squad_orders.setup(player)
	if hud_markers == null:
		hud_markers = HudMarkers.new()
		hud_markers.theme = hud_salvage.theme
		hud_salvage.add_sibling(hud_markers)
	hud_markers.setup(player)
	hud_sweep.setup(player)
	player.swept.connect(_on_player_swept)
	player.device_destroyed.connect(_on_player_device_destroyed)
	top_strip.setup(player)
	if player.build.chipset.has_radar:
		PlayerRadar.setup(player)
		PlayerRadar.show()
	else:
		PlayerRadar.hide()
	DashCooldown.setup(player)
	hud_alerts.extracting = false
	for bullethole in Bulletholes.get_children():
		bullethole.modulate.a = 0

# This match's Local channel: the feed and quick chat (CombatScene).
func setup_local(local: LocalPilots) -> void:
	hud_local_feed.setup(local)
	hud_quick_chat.local = local


# Mecha.say, once CombatScene has found the player hears it.
func show_speech(mecha, text: String, seconds: float) -> void:
	hud_world_labels.show_speech(mecha, text, seconds)


# A buddy-up offer from `name` (CombatScene.offer_buddy): the prompt with its
# keys (Player.ACCEPT_ACTION, DECLINE_ACTION), up as long as the offer
# stands (hide_offer), over any passing notice.
func show_offer(offer_name: String) -> void:
	hud_alerts.show_prompt("%s OFFERS TO BUDDY UP · [%s] ACCEPT · [%s] DECLINE" % [offer_name.to_upper(),
			MechUI.key_name("accept_offer"), MechUI.key_name("decline_offer")])


# The offer was answered, lapsed or its pilot is gone: its prompt goes.
func hide_offer() -> void:
	hud_alerts.clear_prompt()


# A passing line about the player's squad ("ORDER: HOLD HERE", "<NAME> JOINED
# YOUR SQUAD"); "" clears the notice on show.
func show_squad_notice(text: String) -> void:
	hud_alerts.show_notice(text, HudAlerts.NOTICE_TIME if text != "" else 0.0)


# Someone's sweep found the player: an alert and a log line, no bearing.
func _on_player_swept() -> void:
	hud_alerts.show_swept()
	MechLog.write("SNS", "You were swept", MechLog.Kind.COMBAT)


# One of the player's devices was shot: only a mecha can do that, so someone
# is there.
func _on_player_device_destroyed(device) -> void:
	var kind := str(device.kind)
	hud_alerts.show_notice("%s DESTROYED" % kind.to_upper())
	MechLog.write("SNS", "%s destroyed" % kind.capitalize(), MechLog.Kind.COMBAT)


# Off unless a mode asks for it (Expedition, whose exits are far out).
func setup_exit_marker(exits: Array) -> void:
	exit_marker.setup(player, exits)


func set_extracting(value: bool) -> void:
	hud_alerts.extracting = value


# What the alert calls leaving through an exit, for a mode where that isn't
# an extraction (the hub: "DEPLOYING", "DEPLOYMENT CANCELLED").
func set_extract_words(doing: String, cancelled: String) -> void:
	hud_alerts.extract_word = doing
	hud_alerts.cancelled_text = cancelled


# A passing line in the alert slot.
func show_notice(text: String, seconds := HudAlerts.NOTICE_TIME) -> void:
	hud_alerts.show_notice(text, seconds)


# The site name and the map area for the grid square in the top strip
# (Expedition calls it; Arena shows no site).
func set_site(site_name: String, bounds: Rect2) -> void:
	top_strip.set_site(site_name, bounds)


# A named place of the map (Landmarks): show_place when the player enters
# it (a passing notice), set_place for the one the player is in now ("" for
# none), shown after the site in the top strip; a notice still waiting for
# a place the player has left is dropped.
func show_place(place_name: String) -> void:
	hud_alerts.show_place(place_name.to_upper())


func set_place(place_name: String) -> void:
	top_strip.set_place(place_name)
	hud_alerts.set_current_place(place_name.to_upper())


func set_pause(_value):
	#Cursor.visible = not value
	pass


# The mecha's build changed under the HUD (a refit in the hub's Hangar):
# what setup read from the build once is read again.
func refresh_build() -> void:
	if not player:
		return
	setup_cursor()
	update_cursor()
	if player.build.chipset and player.build.chipset.has_radar:
		PlayerRadar.setup(player)
		PlayerRadar.show()
	else:
		PlayerRadar.hide()


func setup_cursor():
	Cursor.set_max_ammo("left", player.get_clip_ammo("arm_weapon_left"))
	Cursor.set_max_ammo("right", player.get_clip_ammo("arm_weapon_right"))
	Cursor.set_lock_on_reticle_size(player.build.chipset.lock_on_reticle_size)


func update_cursor():
	Cursor.set_ammo("left", player.get_clip_ammo("arm_weapon_left"))
	Cursor.set_ammo("right", player.get_clip_ammo("arm_weapon_right"))


func player_died():
	player = false
	hud_status.player_died()
	hud_weapons.player_died()
	hud_alerts.player_died()
	interact_prompt.player_died()
	hud_contacts.player_died()
	hud_salvage.player_died()
	hud_vision_outlines.player_died()
	hud_world_labels.player_died()
	hud_local_feed.player_died()
	hud_quick_chat.player_died()
	if hud_squad_orders != null:
		hud_squad_orders.player_died()
	if hud_markers != null:
		hud_markers.player_died()
	hud_sweep.player_died()
	top_strip.player_died()
	top_strip.visible = false
	PlayerRadar.player_died()
	DashCooldown.player_died()
	Cursor.hide()


func play_blink_sound():
	var prog = LockingAnim.speed_scale/float(LOCKING_FINAL_BLINK - LOCKING_INIT_BLINK)
	var pitch = 1.0 + BLINK_PITCH_TARGET_MOD*prog
	AudioManager.play_sfx("blinking", false, pitch)


func _on_player_took_damage(_p, is_status):
	#Bullet holes logic
	if not player.is_shielding and NPCKnowledge._structural_health(player) < BULLET_THRESHOLD and\
	randf() <= BULLET_CHANCE and not is_status:
		var visible_holes = []
		for hole in Bulletholes.get_children():
			if hole.modulate.a == 0.0:
				visible_holes.append(hole)
		if not visible_holes.is_empty():
			var hole = visible_holes[randi() % visible_holes.size()]
			var tween = create_tween()
			hole.modulate.a = 0.0
			tween.tween_property(hole, "modulate:a", 1.0, HOLE_FADE_DUR)


func _on_player_shoot():
	update_cursor()


func _on_reload_mode_update(active):
	Cursor.set_reload_mode(active)


func _on_lock_mode_update(active):
	Cursor.set_lock_mode(active)


func _on_reloading(reload_time, side):
	Cursor.reloading(reload_time, side)


func _on_component_damaged(_part_name: String, _component_name: String, _hp: int, _max_hp: int):
	# TODO: Update component HP bars in UI
	pass

func _on_component_destroyed(_part_name: String, _component_name: String):
	# TODO: Show warning light/icon for destroyed component
	pass


func _on_cockpit_exposed(_hp: int):
	# TODO: Activate red warning flash for cockpit critical
	pass

func _on_core_shell_destroyed():
	# TODO: Deactivate cockpit warning, wait for flagged signal
	pass

func _on_flagged():
	# TODO: Show critical "mech flagged" UI
	pass

func _on_system_degraded(_system_name: String, _severity: float):
	# TODO: Update system status indicators
	# - Mobility bar showing % remaining
	# - Weapon offline icons
	# - Heat dispersion warning
	pass
