extends "res://game/combat/CombatScene.gd"

# Expedition is the big-map living-world game mode. The ExpeditionDirector
# populates the map with NPCs and Entity packs (creatures, game/entities/) and
# keeps it alive (respawns, redirects, ambient events, encounters). Its
# Entities wait off the map in camps (CampField) until someone could notice
# them. Arena (game/arena/) is the separate ladder mode.
#
# Combat plumbing shared with Arena (effects, deaths, pause, extraction,
# triggers, intro, prewarm, debug cam) lives in game/combat/CombatScene.gd.
# This script only does what's specific to Expedition: the map-driven layout,
# nav-aware spawning, the director, and the extraction flow.
#
# Required scene children (added in the .tscn), besides CombatScene's:
#   - Map (instance of database/maps/*.tscn)  provides BG, Walls, NavigationRegion2D,
#                                             StartPositions, Exits, Triggers and
#                                             (optionally) SpawnZones. The player
#                                             spawns at the first start position.
#   - ExpeditionDirector (Node)  the ExpeditionDirector.gd manager
#
# The map owns its layout: exits are found via the "exit_point" group, spawn
# zones via Map.get_spawn_zones(), and map triggers are connected on _ready
# ("story:..." triggers go to StoryDirector).
# Player.tscn has its own Camera2D — no scene-level camera required.
#
# Stakes (hardcore extraction): the run starts as soon as the player spawns
# (PlayerProgress.begin_expedition). Extracting keeps the mecha and cargo;
# dying, quitting from the pause menu or leaving the scene any other way loses
# them (PlayerProgress.lose_expedition). Parts can't be swapped mid-run, so the
# Mech OS equipment window is view-only here.

const QUIT_WARNING := "Quitting abandons the expedition: your mecha and everything in its cargo will be lost."

# Destroyed NPCs leave a Wreck holding salvage (WreckLoot decides what).
# The oldest wrecks nobody has open are removed past MAX_WRECKS, so a long
# run with respawns doesn't pile them up.
const WRECK = preload("res://game/mecha/Wreck.tscn")
const EXTRACTION_SUMMARY = preload("res://game/expedition/ExtractionSummary.tscn")
const MAX_WRECKS := 12
# Dead Entities leave a Carcass of bio salvage; capped separately (Coyotes
# die in numbers) so they never push out mecha wrecks. Entities with
# leaves_carcass off (tick swarms) leave none.
const CARCASS = preload("res://game/entities/Carcass.tscn")
const MAX_CARCASSES := 16
const DEFAULT_SITE := "Helwan"

@onready var ExpeditionDirector = $ExpeditionDirector

var Wrecks: Node2D
var Carcasses: Node2D
var Entities: Node2D
var _death_debrief := {}


func _ready() -> void:
	# FrameSpikeDetector is an autoload — its mark trail survives scene
	# changes and misattributes reload hitches to stale combat marks.
	# Stamp the boundary so teardown/load spikes are labeled correctly.
	FrameSpikeDetector.mark("scene_load:Expedition")
	randomize()
	ShaderEffects.reset_shader_effect("arena")
	ShaderEffects.play_transition(0.0, 5000.0, 5.0)
	_setup_sight_lighting()
	_setup_exits()
	_setup_triggers()
	_setup_wrecks()
	_setup_entities()
	_add_player()
	_preload_map()
	_start_combat_log()
	_setup_heatmap()
	_begin_stakes()

	# The intro cover must be up BEFORE the prewarm: _prewarm_fx awaits
	# several frames in which the scene actively renders (that's how the
	# pipelines compile), and those frames were visible as a flash of raw
	# scene + the player's force-emitted particles.
	IntroAnimation.play_boot(_boot())

	# Compile FX shader pipelines before anyone can shoot. NPCs fight each
	# other, so the first impact can happen before the player ever fires —
	# this must finish before ExpeditionDirector populates the world.
	await _prewarm_fx()

	ExpeditionDirector.start(self)

	# Freeze AI until the boot finishes. Must run after
	# ExpeditionDirector.start (it iterates existing mechas), and the boot may only
	# end (release, or the skip-intro stop) after the freeze: its ending
	# signal unfreezes everyone.
	set_mechas_block_status(true)
	IntroAnimation.release()
	if Debug.get_setting("skip_intro"):
		await get_tree().create_timer(.01).timeout
		IntroAnimation.stop_animation()

	# Tier 3: surface a clear goal via the standard mission system.
	# ExpeditionDirector still tracks its own kills for tuning; this adds player-facing
	# objectives on top.
	_setup_mission()


func _boot() -> Dictionary:
	var site := get_site_name()
	return CLIBoots.deployment(player, "DEPLOYMENT: " + site.to_upper(), CLIBoots.deploy_command(site), CLIBoots.SIGN_OFF)


# The map joins the light layer the darkness and vision cones act on
# (MapSenses.join_sight_light), and so does each hand-made scene the map
# streams in.
func _setup_sight_lighting() -> void:
	if not has_node("Map"):
		return
	MapSenses.join_sight_light($Map)
	for scene in get_tree().get_nodes_in_group("streamed_scene"):
		if scene.has_signal("streamed_in") and not scene.streamed_in.is_connected(_on_scene_streamed_in):
			scene.streamed_in.connect(_on_scene_streamed_in)


func _on_scene_streamed_in(instance: Node) -> void:
	MapSenses.join_sight_light(instance)


# The map's chunk meshes round the player's start load now, while the
# loading screen is up (MapStreamer.preload_around), so play never waits
# for a chunk on screen. How many and how long go to preload_report.
var preload_report := {}


func _preload_map() -> void:
	var streamer := MapStreamer.find(self)
	if streamer == null or player == null:
		return
	var cam: Camera2D = player.get_cam() if player.has_method("get_cam") else null
	var zoom: Vector2 = cam.zoom if cam != null else Vector2.ONE
	var view := get_viewport().get_visible_rect().size / zoom
	var started := Time.get_ticks_usec()
	var loaded := streamer.preload_around(player.global_position, view)
	preload_report = {"chunks": loaded, "ms": (Time.get_ticks_usec() - started) / 1000.0}


func _setup_triggers() -> void:
	# map_trigger instances under the Map's Triggers node. They only fire for
	# the player (see map_trigger.gd).
	if not (has_node("Map") and $Map.has_method("get_triggers")):
		return
	for trigger in $Map.get_triggers():
		if trigger.has_signal("trigger_entered"):
			trigger.connect("trigger_entered", Callable(self, "_on_player_trigger_entered"))


# ---- CombatScene hooks ----

# Tell ExpeditionDirector before removal so it can attribute the kill.
func _before_mecha_removed(mecha) -> void:
	if ExpeditionDirector:
		ExpeditionDirector.notify_mecha_died(mecha)


# A dead NPC leaves a wreck; the player's mecha is lost, and leaves only its
# body.
func _leave_body(mecha) -> void:
	if mecha == player:
		super._leave_body(mecha)
	else:
		_spawn_wreck(mecha)


# The corpse becomes a Carcass the player can loot.
func _before_entity_removed(entity) -> void:
	if ExpeditionDirector:
		ExpeditionDirector.notify_entity_died(entity)
	if not entity.leaves_carcass:
		return
	_spawn_carcass(entity)
	entity.queue_free()


func _on_player_hit(mecha, is_status) -> void:
	super._on_player_hit(mecha, is_status)
	if not is_status:
		ExpeditionDirector.notify_player_damaged()


# The player landing hits is a fight too (ExpeditionDirector.player_in_fight):
# every NPC's and Entity's hits are watched for the player's. Every hit on
# the hull, a round's or a melee one, goes through register_hit
# (took_damage); one that gets through damages a component too
# (component_damaged). Both only restart the director's clock, so a hit
# heard both ways counts once.
func _connect_mecha_signals(mecha) -> void:
	super._connect_mecha_signals(mecha)
	if mecha != player:
		mecha.took_damage.connect(_on_other_hit)
		mecha.component_damaged.connect(_on_other_component_damaged.bind(mecha))


func register_entity(entity) -> void:
	super.register_entity(entity)
	if not entity.hit_taken.is_connected(_on_entity_hit):
		entity.hit_taken.connect(_on_entity_hit)


func _on_other_hit(mecha, is_status) -> void:
	if not is_status:
		_note_hit_by_player(mecha.last_damage_source)


# Heat damage isn't anyone's hit, whoever hit the mecha last.
func _on_other_component_damaged(_part, _component, _hp, _max_hp, mecha) -> void:
	if str(mecha.get("damage_cause")) != "heat":
		_note_hit_by_player(mecha.last_damage_source)


func _on_entity_hit(entity) -> void:
	_note_hit_by_player(entity.last_damage_source)


func _note_hit_by_player(source_info) -> void:
	if typeof(source_info) == TYPE_DICTIONARY and is_instance_valid(player) \
			and is_same(source_info.get("body"), player):
		ExpeditionDirector.notify_player_landed_hit()


# take_loss_report so the hub doesn't repeat it.
func _on_player_destroyed() -> String:
	# How the frame was lost, and one lesson, to the combat log (LOG › COMBAT).
	FrameLossReport.write(player, CombatRecorder.of(player))
	var report := PlayerProgress.lose_expedition(PlayerProgress.LOSS_DESTROYED)
	PlayerProgress.take_loss_report()  # shown on the debrief, not again in the hub
	_death_debrief = {"report": report, "kills": player_kills.size(), "details": _run_details(player.global_position)}
	return ""

func _show_death_screen(_game_over_text: String) -> void:
	var summary: ExtractionSummary = EXTRACTION_SUMMARY.instantiate()
	add_child(summary)
	summary.show_written_off(_death_debrief.get("report", {}), _death_debrief.get("kills", 0), MissionManager.current_mission, _death_debrief.get("details", {}))
	await summary.continued
	Home.go("home")

   # Exit (the one nearest pos, by grid square) and run time, for the debrief.
func _run_details(pos: Vector2) -> Dictionary:
	var details := {"time": PlayerHUD.top_strip.elapsed}
	var nearest: Node2D = null
	for exit in get_tree().get_nodes_in_group("exit_point"):
		if nearest == null or pos.distance_squared_to(exit.global_position) < pos.distance_squared_to(nearest.global_position):
			nearest = exit
	if nearest != null:
		var square = PlayerHUD.top_strip.grid_square(nearest.global_position)
		details["exit"] = "EXIT " + square if square != "" else "EXIT"
	return details
# ---- Wrecks ----

# Drawn under the mechas (sibling order), above the map.
func _setup_wrecks() -> void:
	Wrecks = Node2D.new()
	Wrecks.name = "Wrecks"
	add_child(Wrecks)
	move_child(Wrecks, Mechas.get_index())
	Carcasses = Node2D.new()
	Carcasses.name = "Carcasses"
	add_child(Carcasses)
	move_child(Carcasses, Mechas.get_index())


# The loot is rolled first, so the parts that come off the body are ones not
# in it (MechaBody.choose_shed). Built now, from the dying mecha; added to the
# map later in the same frame, before the mecha is freed, like a carcass:
# a round kills from inside a collision callback, where adding the wreck's
# interact range (an Area2D) is an engine error.
func _spawn_wreck(mecha) -> void:
	var wreck = WRECK.instantiate()
	wreck.position = mecha.global_position
	# Parts that came off before it died aren't on the wreck to salvage.
	var loot := WreckLoot.roll(mecha.get_intact_design_data())
	wreck.setup(mecha.mecha_name, loot)
	wreck.kill_record = mecha.kill_record
	wreck.copy_mecha_visuals(mecha)
	_add_wreck.call_deferred(wreck, MechaBody.choose_shed(mecha, loot), _player_can_see_point(mecha.global_position))


func _add_wreck(wreck: Wreck, shed: Array, on_screen: bool) -> void:
	if not is_inside_tree():
		wreck.free()
		return
	Wrecks.add_child(wreck)
	_shed(wreck.body, shed, on_screen)
	_trim_oldest(Wrecks, MAX_WRECKS)


# Built now, from the dying Entity; added to the map after the physics step:
# a bullet kills from inside a collision callback, where adding a node with
# its own Area2D (the carcass's interact range) is an engine error.
func _spawn_carcass(entity) -> void:
	var carcass: Carcass = CARCASS.instantiate()
	carcass.position = entity.global_position
	carcass.setup_from(entity)
	_add_carcass.call_deferred(carcass)


func _add_carcass(carcass: Carcass) -> void:
	if not is_inside_tree():
		carcass.free()
		return
	Carcasses.add_child(carcass)
	_trim_oldest(Carcasses, MAX_CARCASSES)


# Wrecks or carcasses past the limit go, oldest first (child order); never
# one the player has open.
func _trim_oldest(container: Node, limit: int) -> void:
	var wrecks := container.get_children().filter(func(w): return not w.is_queued_for_deletion())
	var excess := wrecks.size() - limit
	for wreck in wrecks:
		if excess <= 0:
			break
		if wreck.is_open:
			continue
		wreck.queue_free()
		excess -= 1


# ---- Entities ----

# Creatures walk on the ground: drawn above wrecks, under the mechas.
func _setup_entities() -> void:
	Entities = Node2D.new()
	Entities.name = "Entities"
	add_child(Entities)
	move_child(Entities, Mechas.get_index())


# Spawns one Entity (e.g. Stalker.tscn) on the navmesh near spawn_position,
# moved out of any building or solid it would start in (_open_spot_near).
# `prepare`, if given, gets the Entity before it enters the tree.
func add_entity(scene: PackedScene, spawn_position: Vector2, prepare := Callable()) -> Entity:
	var entity: Entity = scene.instantiate()
	if prepare.is_valid():
		prepare.call(entity)
	entity.position = _open_spot_near(_ensure_position_on_nav(spawn_position))
	Entities.add_child(entity)
	entity.setup(self)
	register_entity(entity)
	return entity


## Takes a living NPC off the map without its dying or leaving Local (a
## roaming camp going back to sleep, CampField): out of its squad and the
## mecha list, then freed.
func stow_mecha(mecha) -> void:
	for squad in squads.duplicate():
		if squad.is_in(mecha):
			squad.remove(mecha)
			if squad.members.is_empty():
				squads.erase(squad)
	all_mechas.erase(mecha)
	mecha.queue_free()


# Sounds reach roaming camps off the map too (CampField.hear).
func _on_mecha_made_sound(sound_data) -> void:
	super._on_mecha_made_sound(sound_data)
	if ExpeditionDirector != null and ExpeditionDirector.camps != null:
		ExpeditionDirector.camps.hear(sound_data)


## What camps off the map add to `sweeper`'s sweep (Mecha.sweep,
## CampField.sweep_counts): {kind: count}.
func dormant_sweep_counts(sweeper: Node2D, direction: Vector2, width: float) -> Dictionary:
	if ExpeditionDirector == null or ExpeditionDirector.camps == null:
		return {}
	return ExpeditionDirector.camps.sweep_counts(sweeper, direction, width)


# ---- Stakes ----

func _begin_stakes() -> void:
	PilotNet.memorial.current_site = get_site_name()
	PlayerProgress.begin_expedition()
	MechOS.set_equipment_customizable(false)
	PauseMenu.quit_warning = QUIT_WARNING


# Leaving without extracting or dying (quit from pause, any other scene
# change) abandons the run; the hub then shows what was lost. Closing
# the game is caught on the next boot instead (FileManager.load_game).
func _exit_tree() -> void:
	if PlayerProgress.is_in_expedition():
		PlayerProgress.lose_expedition(PlayerProgress.LOSS_ABANDONED)
	MechOS.set_equipment_customizable(true)
	super._exit_tree()


# ---- Spawning ----

# What happens to the player's frame goes to the LOG's COMBAT tab from here on
# (CombatRecorder). Called just after _add_player; Onboarding calls it once it
# has crippled the frame, so the crippling isn't logged as a fight.
func _start_combat_log() -> void:
	CombatRecorder.attach(player)


## The cargo the player's mecha carries: the saved one, at stake on the run.
## Onboarding gives it a throwaway one instead.
func _player_cargo() -> Inventory:
	return PlayerProgress.get_mech_inventory()


func _add_player() -> void:
	player = PLAYER.instantiate()
	Mechas.add_child(player)
	# Hand over the saved cargo BEFORE setup: setup() equips the current
	# mecha, and equipping the core sizes mech_inventory to its cargo space
	# (keeping what's inside). Assigning it afterwards left a never-sized
	# (0x0) cargo for players who hadn't opened the Hangar yet.
	player.mech_inventory = _player_cargo()
	player.setup(self)
	player.position = _player_start_position()
	_connect_mecha_signals(player)
	player.took_damage.connect(_on_player_hit)
	player.connect("mecha_extracted", Callable(self, "_on_player_extracted"))
	all_mechas.append(player)
	_join_local(player)
	# Player.tscn has its own Camera2D — no extra setup needed
	_register_player()
	# The exits are out at the map's edges: point the way on the HUD.
	PlayerHUD.setup_exit_marker(get_tree().get_nodes_in_group("exit_point"))
	var navpoly = _get_map_nav_polygon()
	if navpoly:
		PlayerHUD.set_site(get_site_name(), _get_navpoly_bounds(navpoly))
	_watch_landmarks()


# The map's named places (Landmarks, on generated maps): the HUD names a
# place as the player enters it, and the top strip shows the one the player
# is in.
func _watch_landmarks() -> void:
	var landmarks := Landmarks.find(self)
	if landmarks == null:
		return
	if not landmarks.player_entered.is_connected(_on_landmark_entered):
		landmarks.player_entered.connect(_on_landmark_entered)
	if not landmarks.place_changed.is_connected(_on_place_changed):
		landmarks.place_changed.connect(_on_place_changed)


func _on_landmark_entered(index: int) -> void:
	var landmarks := Landmarks.find(self)
	if landmarks != null and is_instance_valid(PlayerHUD):
		PlayerHUD.show_place(landmarks.name_of(index))


func _on_place_changed(index: int) -> void:
	var landmarks := Landmarks.find(self)
	if landmarks != null and is_instance_valid(PlayerHUD):
		PlayerHUD.set_place(landmarks.name_of(index))


# A design's "anonymous" and "squad_tag" (add_squad) go on the NPC before
# it joins Local: a tagged squad's members are never Anonymous. With join_local false it doesn't join: the caller hands it
# a place there (a camp's pilot, CampField).
func add_enemy(design_data, enemy_name: String, spawn_position = null, join_local := true) -> Mecha:
	var enemy = ENEMY.instantiate()
	# Caller can pass an explicit position (used by ExpeditionDirector soft-spawns);
	# otherwise pick from Map start positions / SpawnZones via the helper.
	var pos: Vector2
	if spawn_position is Vector2:
		pos = spawn_position
	else:
		pos = _random_spawn_position()
	# Snap to a position inside the nav polygon. Spawning outside leaves the
	# NPC unable to path (NavAgent has no anchor) and they'd sit forever.
	pos = _ensure_position_on_nav(pos)
	pos = _clear_spawn_spot(pos)
	enemy.position = pos
	Mechas.add_child(enemy)
	_connect_mecha_signals(enemy)
	all_mechas.append(enemy)
	enemy.setup(self, design_data, enemy_name)
	if design_data is Dictionary:
		if design_data.has("anonymous"):
			enemy.is_anonymous = design_data["anonymous"] == true
		var tag = design_data.get("squad_tag", "")
		if tag is String and tag != "" and design_data.get("anonymous", false) != true:
			enemy.squad_tag = tag
			enemy.is_anonymous = false
	if join_local:
		_join_local(enemy)
	return enemy


## Squads: tags shown in Local, the chance a squad is Anonymous (no tag, no
## names), how far apart its members spawn (px). Placeholders.
const SQUAD_TAGS := ["HLX", "KRV", "OBS", "TNR", "VGL", "ZEP", "MRK", "DNT", "SBL", "ASH"]
const SQUAD_ANONYMOUS_CHANCE := 0.1
const SQUAD_SPAWN_SPACING := 600.0
var _used_squad_tags := {}


## Spawns a squad of `size` NPCs (NPCManager.pick_squad_designs) round
## `spawn_position` (a random spawn spot when null), named `name_prefix`_0,
## _1..., and returns the Squad. Its members share a tag in Local, or are all
## Anonymous.
func add_squad(size: int, name_prefix: String, spawn_position = null) -> Squad:
	var squad := Squad.new()
	var tag := _free_squad_tag()
	squad.setup(tag, randf() < SQUAD_ANONYMOUS_CHANCE)
	var centre: Vector2 = spawn_position if spawn_position is Vector2 else _random_spawn_position()
	var designs: Array = NPCManager.pick_squad_designs(size)
	for i in designs.size():
		var design: Dictionary = designs[i]
		if squad.anonymous:
			design["anonymous"] = true
		else:
			design["squad_tag"] = tag
		var at := centre + Vector2.from_angle(TAU * i / maxi(designs.size(), 1)) * (SQUAD_SPAWN_SPACING if i > 0 else 0.0)
		var enemy := add_enemy(design, "%s_%d" % [name_prefix, i], at)
		squad.add(enemy)
	squads.append(squad)
	return squad


## Spawns a companion for the player (a mission's, or a test's): a generic
## NPC (`design` empty: a random one) COMPANION_SPAWN_DISTANCE px beside the
## player, in the player's squad. Returns it, or null without a player.
const COMPANION_SPAWN_DISTANCE := 500.0
var _companions_made := 0


func add_companion(design: Dictionary = {}, companion_name := "") -> Mecha:
	if not is_instance_valid(player):
		return null
	if design.is_empty():
		design = NPCManager.random_design_data()
	if companion_name == "":
		companion_name = "Companion_%d" % _companions_made
	_companions_made += 1
	var side: Vector2 = player.get_facing().orthogonal() * (1.0 if _companions_made % 2 == 1 else -1.0)
	var enemy := add_enemy(design, companion_name, player.global_position + side * COMPANION_SPAWN_DISTANCE)
	var squad := player_squad(true)
	squad.add(enemy)
	return enemy


func _free_squad_tag() -> String:
	var free := SQUAD_TAGS.filter(func(t): return not _used_squad_tags.has(t))
	var tag: String = str(free.pick_random()) if not free.is_empty() else "%s%d" % [SQUAD_TAGS.pick_random(), _used_squad_tags.size()]
	_used_squad_tags[tag] = true
	return tag


# ---- Positions (read by Enemy.gd / behaviours / ExpeditionDirector) ----

# Used by behaviours like default.gd for wandering points.
# Prefers (in order): instanced Map's nav polygon, scene POIs, fallback to origin.
func get_random_position() -> Vector2:
	# If a Map scene is instanced as a child, use its random-position logic
	if has_node("Map") and $Map.has_method("get_navigation_polygon"):
		var navpoly = $Map.get_navigation_polygon()
		if navpoly:
			var bounds = _get_navpoly_bounds(navpoly)
			for _i in 20:
				var p = Vector2(
					randf_range(bounds.position.x, bounds.end.x),
					randf_range(bounds.position.y, bounds.end.y)
				)
				if Geometry2D.is_point_in_polygon(p, navpoly.get_outline(0)):
					return p
	# Fallback to POI markers if present
	if has_node("POIs") and $POIs.get_child_count() > 0:
		var poi = $POIs.get_children().pick_random()
		var jitter = Vector2(randf_range(-200, 200), randf_range(-200, 200))
		return poi.global_position + jitter
	return global_position


## How far (px) an NPC's wander leg goes on a map wider than twice this:
## get_wander_point keeps its points within this of the NPC, so NPCs explore
## round where they are instead of crossing the whole map each leg.
const WANDER_REACH := 20000.0


## A point for an NPC at `from` to wander to: within WANDER_REACH of it on
## the map's navigation outline, or get_random_position() on a map no wider
## than twice that (or when no point near was found).
func get_wander_point(from: Vector2) -> Vector2:
	var navpoly = _get_map_nav_polygon()
	if navpoly == null:
		return get_random_position()
	var bounds := _get_navpoly_bounds(navpoly)
	if maxf(bounds.size.x, bounds.size.y) <= 2.0 * WANDER_REACH:
		return get_random_position()
	for _i in 20:
		var p := from + Vector2.from_angle(randf() * TAU) * WANDER_REACH * sqrt(randf())
		if bounds.has_point(p) and Geometry2D.is_point_in_polygon(p, navpoly.get_outline(0)):
			return p
	return get_random_position()


func _get_navpoly_bounds(navpoly: NavigationPolygon) -> Rect2:
	var outline = navpoly.get_outline(0)
	if outline.size() == 0:
		return Rect2()
	var rect = Rect2(outline[0], Vector2.ZERO)
	for p in outline:
		rect = rect.expand(p)
	return rect


# The Map's site name (Map.site_name), or Helwan for a map that doesn't set one.
func get_site_name() -> String:
	var site = $Map.get("site_name") if has_node("Map") else null
	return site if site is String and site != "" else DEFAULT_SITE


# Returns the Map's NavigationPolygon if available, else null.
func _get_map_nav_polygon():
	if has_node("Map") and $Map.has_method("get_navigation_polygon"):
		return $Map.get_navigation_polygon()
	return null


# Whether a point is on the map's walkable ground (NPC position picking).
# True everywhere on a map with no navigation polygon.
func is_position_on_map(pos: Vector2) -> bool:
	var navpoly = _get_map_nav_polygon()
	if navpoly == null:
		return true
	return _is_position_on_nav(pos, navpoly)


# A position is "on the navmesh" if it's inside outline[0] (the outer
# boundary) AND not inside any other outline (those are holes — buildings,
# walls, etc.). Important for arena_oldgate which has many building footprints.
func _is_position_on_nav(pos: Vector2, navpoly) -> bool:
	if navpoly == null:
		return false
	var n = navpoly.get_outline_count()
	if n == 0:
		return false
	if not Geometry2D.is_point_in_polygon(pos, navpoly.get_outline(0)):
		return false
	# Reject if inside any hole
	for i in range(1, n):
		if Geometry2D.is_point_in_polygon(pos, navpoly.get_outline(i)):
			return false
	return true


# Walks an out-of-nav position toward the navmesh center until it lands inside
# the polygon (and outside any hole). Falls back to a Map StartPosition
# (guaranteed valid) and finally the bounds center as a last resort.
func _ensure_position_on_nav(pos: Vector2) -> Vector2:
	var navpoly = _get_map_nav_polygon()
	if navpoly == null:
		return pos  # no nav data — caller takes its chances
	if _is_position_on_nav(pos, navpoly):
		return pos

	# Walk toward the nav center and test at increasing fractions
	var center = _get_navpoly_bounds(navpoly).get_center()
	for t in [0.2, 0.4, 0.6, 0.8, 0.95]:
		var test = pos.lerp(center, t)
		if _is_position_on_nav(test, navpoly):
			return test

	# Fallback: a Map StartPosition is guaranteed valid
	return get_safe_position()


# Soft-spawn Marker2Ds owned by the Map (empty if the map has none). Used by
# _random_spawn_position and ExpeditionDirector's offscreen soft spawns.
func get_spawn_zones() -> Array:
	if has_node("Map") and $Map.has_method("get_spawn_zones"):
		return $Map.get_spawn_zones()
	return []


# Where the map grows Entity nests (empty if it has none).
func get_cyst_sites() -> Array:
	if has_node("Map") and $Map.has_method("get_cyst_sites"):
		return $Map.get_cyst_sites()
	return []


# Returns a position guaranteed to be reachable — used as a last-resort
# relocate target for NPCs that get stuck outside the navmesh somehow.
func get_safe_position() -> Vector2:
	var spots := _npc_start_positions()
	if spots.size() > 0:
		return _clear_spawn_spot(spots.pick_random().global_position)
	var navpoly = _get_map_nav_polygon()
	if navpoly:
		return _get_navpoly_bounds(navpoly).get_center()
	return Vector2.ZERO


func _player_start_position() -> Vector2:
	# Prefer Map's first start position if a map is instanced
	if has_node("Map") and $Map.has_method("get_start_positions"):
		var spots = $Map.get_start_positions()
		if spots.size() > 0:
			return spots[0].global_position
	if has_node("PlayerStart"):
		return $PlayerStart.global_position
	return Vector2.ZERO


# A mecha put within SPAWN_VEHICLE_CLEARANCE (px) of a vehicle's edge would
# start inside it, where it can't push it away; one put within
# SPAWN_MECHA_CLEARANCE of another mecha would start touching it, and touching
# mechas lock each other's movement.
const SPAWN_VEHICLE_CLEARANCE := 160.0
const SPAWN_MECHA_CLEARANCE := 450.0


# The nearest spot to `pos` (searched in rings out to 2000 px) on open
# ground (is_spawn_spot_open) and clear of vehicles and other mechas; `pos`
# when nothing nearer is clear.
func _clear_spawn_spot(pos: Vector2) -> Vector2:
	var field := VehicleField.find(self)
	var ring := 0.0
	while ring <= 2000.0:
		var count := 1 if ring == 0.0 else maxi(8, ceili(TAU * ring / 300.0))
		for k in count:
			var p := pos + Vector2.from_angle(TAU * k / count) * ring
			if _clear_of_mechas(p) and (field == null or field.is_clear(p, SPAWN_VEHICLE_CLEARANCE)) \
					and is_spawn_spot_open(p):
				return p
		ring += 250.0
	return pos


## Whether a mecha or an Entity can be put at a global position: on the
## map's walkable ground (is_position_on_map), inside the play area
## (MapBounds), outside every building footprint and solid outline
## (BuildingField), and, once the route grid is built, on a square of it
## that can be crossed. Vehicles and other mechas aren't checked here.
func is_spawn_spot_open(pos: Vector2) -> bool:
	if not is_position_on_map(pos):
		return false
	var bounds := MapBounds.find(self)
	if bounds != null and not bounds.is_in_play_area(pos):
		return false
	var buildings := BuildingField.find(self)
	if buildings == null:
		return true
	if buildings.building_at(pos) >= 0 or buildings.is_in_solid(pos):
		return false
	return not is_inf(buildings.route_cost_at(pos))


# The nearest spot to `pos` on open ground (is_spawn_spot_open), searched in
# rings out to 1000 px; `pos` when none is.
func _open_spot_near(pos: Vector2) -> Vector2:
	var ring := 0.0
	while ring <= 1000.0:
		var count := 1 if ring == 0.0 else maxi(8, ceili(TAU * ring / 150.0))
		for k in count:
			var p := pos + Vector2.from_angle(TAU * k / count) * ring
			if is_spawn_spot_open(p):
				return p
		ring += 125.0
	return pos


## Whether a global position is within NPC_EXIT_CLEARANCE of one of the
## map's exits.
func is_near_exit(pos: Vector2) -> bool:
	var exits: Array = $Map.get_exits() if has_node("Map") and $Map.has_method("get_exits") else []
	for exit in exits:
		if pos.distance_to(exit.global_position) < NPC_EXIT_CLEARANCE:
			return true
	return false


func _clear_of_mechas(pos: Vector2) -> bool:
	for m in all_mechas:
		if is_instance_valid(m) and m.global_position.distance_to(pos) < SPAWN_MECHA_CLEARANCE:
			return false
	return true


# An NPC put within this distance (px) of an exit would extract a few
# seconds later, so NPC spawns and relocations keep this far away.
const NPC_EXIT_CLEARANCE := 1500.0


# The Map's start positions an NPC can use: every one except the player's
# (index 0) that is clear of the exits.
func _npc_start_positions() -> Array:
	var out := []
	if not has_node("Map") or not $Map.has_method("get_start_positions"):
		return out
	var spots: Array = $Map.get_start_positions()
	for i in range(1, spots.size()):
		if not is_near_exit(spots[i].global_position):
			out.append(spots[i])
	return out


func _random_spawn_position() -> Vector2:
	# Prefer Map's other start positions for varied spawn spread
	var pool := _npc_start_positions()
	if pool.size() > 0:
		var spot = pool.pick_random()
		var jitter = Vector2(randf_range(-200, 200), randf_range(-200, 200))
		return spot.global_position + jitter
	var zones := get_spawn_zones()
	if zones.size() > 0:
		var zone = zones.pick_random()
		var jitter = Vector2(randf_range(-100, 100), randf_range(-100, 100))
		return zone.global_position + jitter
	return Vector2(randf_range(-500, 500), randf_range(-500, 500))


# ---- Extraction and mission ----

# Ends the run (saving the cargo), takes the mecha off the map, shows the
# extraction summary, then returns to the hub (on the road in) on Continue. (No Arena
# payout/ladder flow here on purpose.)
func _on_player_extracted(_mecha) -> void:
	# Ends the run first, so nothing after this point can cost the cargo.
	PlayerProgress.extract_expedition()
	MissionManager.report_extraction()
	var kills := player_kills.size()
	var details := _run_details(player.global_position)
	details["damage"] = ExtractionSummary.collect_damage(player)
	details["value"] = PlayerProgress.cargo_sell_value()
	# Fixing the damage is paid for now, from the credits (into debt if need be).
	# Sections that came off are written off instead, and standard parts fitted.
	details["repairs"] = RepairBill.estimate(player)
	details["lost"] = ExtractionSummary.PARTS.keys().filter(func(p): return player.is_part_lost(p))
	details["written_off"] = PlayerProgress.write_off_slots(RepairBill.written_off_slots(player))
	PlayerProgress.charge_repairs(details.repairs)
	details["balance"] = PlayerProgress.get_money()
	_remove_extracted_player()

	var summary: ExtractionSummary = EXTRACTION_SUMMARY.instantiate()
	add_child(summary)
	summary.show_summary(PlayerProgress.describe_cargo(), kills, MissionManager.current_mission, details)
	await summary.continued
	Home.go("home", Home.ARRIVE_ROAD)


# The extracted mecha has left: off the map, so NPCs can't shoot it while the
# summary is up. Same teardown as a death, minus the game over.
func _remove_extracted_player() -> void:
	MechOS.close_all()
	activate_arena_cam()
	local_pilots.leave(player)
	all_mechas.erase(player)
	player.queue_free()
	player = null
	PlayerHUD.player_died()
	PlayerHUD.hide()
	if PauseMenu.is_paused():
		PauseMenu.toggle_pause()


# Standard "Survive and Extract" objectives mirrored from Arena's default.
# Kills are reported in CombatScene._on_mecha_died, extraction in _on_player_extracted.
func _setup_mission() -> void:
	var mission = MissionData.new()
	mission.mission_name = "Survive and Extract"
	mission.add_objective("kill", "Eliminate enemies", 3)
	mission.add_objective("extract", "Reach an exit and extract", 1)
	# Used only if no messenger contract is active (see MissionManager).
	MissionManager.start_default_mission(mission)
