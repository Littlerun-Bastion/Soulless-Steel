extends TestSuite

# ExpeditionRunTest plays the Expedition mode end to end on the real map
# (Expedition.tscn, big_map) with the real player, enemies and director:
#   - a successful run: spawn with the saved mecha and cargo, shoot an enemy,
#     kill it, loot its wreck (which carries its kill record), extract through
#     an exit, and the cargo is home; the scene has heat trails and hears its
#     car alarms
#   - dying: everything brought out is lost, the game-over screen says what
#   - pausing and resuming; quitting from the pause menu (warned first)
#     abandons the run
#   - Entities: Coyote packs, Fishers and tick swarms spawn away from the
#     player (in camps, all woken here), none of the first species do, NPCs
#     fight them, gunfire reaches them, the intro freeze holds them, kills
#     count, and a dead one leaves a carcass of bio salvage to loot
#
# Enemies and Entities are frozen after spawning and the director stopped, so
# the player isn't attacked at random and results don't depend on luck. Scene
# changes (Continue, Return) are captured, not performed (TransitionManager).

const EXPEDITION := preload("res://game/expedition/Expedition.tscn")
const SALVAGE := preload("res://database/items/salvage/control_cabinet.tres")

var _scene = null
var _saved_skip_intro = null


func _init() -> void:
	slow = true
	time_scale = 2.0  # projectiles must not skip past their target


func run_tests() -> void:
	_saved_skip_intro = Debug.debug_settings.get("skip_intro")
	Debug.debug_settings["skip_intro"] = true

	await _start_expedition()
	await case("the expedition starts", _test_start)
	await case("the HUD names a map place the player walks into", _test_landmark_notice)
	await case("player weapons damage an enemy", _test_shooting)
	await case("a destroyed enemy leaves a wreck with loot", _test_kill_and_wreck)
	await case("no part swaps or recycling mid-run", _test_field_rules)
	await case("extracting brings the cargo home", _test_extract)
	await _close_expedition()

	await _start_expedition()
	await case("dying loses the mecha and cargo", _test_death)
	await _close_expedition()

	await _start_expedition()
	await case("Entities roam the map", _test_entities_spawned)
	await case("newcomers come in a ring round the player, on open ground; NPCs wander near", _test_spawn_ring)
	await case("NPCs and Coyotes fight", _test_npcs_fight_entities)
	await case("gunfire reaches Entities", _test_entities_hear)
	await case("the intro freeze holds Entities too", _test_entities_freeze)
	await case("killing an Entity counts for the player", _test_entity_kill)
	await case("a dead Entity leaves a carcass of bio salvage", _test_carcass_loot)
	await case("an Entity killed mid-collision leaves its carcass cleanly", _test_kill_in_collision)
	await case("pausing and resuming", _test_pause)
	await case("quitting from the pause menu abandons the expedition", _test_abandon)

	Debug.debug_settings["skip_intro"] = _saved_skip_intro


# ---- Setup ----

# Fresh progress with a known cargo, then the real Expedition scene.
func _start_expedition() -> void:
	PlayerProgress.reset()
	# A saved cargo is already sized (by the core, in the Hangar).
	var cargo := Inventory.new()
	cargo.initialize_grid(6, 8)
	cargo.add_stack_anywhere(item_stack.from_generic(SALVAGE))
	PlayerProgress.set_mech_inventory(cargo)
	TransitionManager.captured.clear()
	_scene = EXPEDITION.instantiate()
	add_child(_scene)
	# The director populates the world after the FX prewarm.
	var populated := await wait_until(func(): return _enemies().size() > 0, 20.0)
	check(populated, "enemies spawned")
	check(await wait_until(func(): return not _scene.mechas_blocked, 5.0), "the intro let everyone go")
	_scene.ExpeditionDirector.set_process(false)
	# NPCs are held still before the camps wake and right after (the camps'
	# own NPCs): an NPC's scouting sweep in the frames before _freeze_world
	# would alert the creatures it just put on the map.
	_hold_npcs()
	_wake_camps()
	_hold_npcs()
	await wait_frames(2)
	_freeze_world()


# The director's Entities wait in camps (CampField): every one is put on
# the map, whole, and the camps stop there.
func _wake_camps() -> void:
	var camps: CampField = _scene.ExpeditionDirector.camps
	if camps == null:
		return
	camps.set_process(false)
	camps.awake_budget = 1000
	for camp in camps.camps.duplicate():
		camps.wake(camp)


func _hold_npcs() -> void:
	for enemy in _enemies():
		enemy.set_pause(true)


func _freeze_world() -> void:
	_hold_npcs()
	for entity in _scene.get_entities():
		entity.set_pause(true)


func _close_expedition() -> void:
	if is_instance_valid(_scene):
		_scene.queue_free()
		await wait_frames(2)
	_scene = null


func _player() -> Mecha:
	return _scene.player if is_instance_valid(_scene) else null


func _enemies() -> Array:
	if not is_instance_valid(_scene):
		return []
	return _scene.all_mechas.filter(func(m): return is_instance_valid(m) and m != _scene.player and not m.is_dead)


func _action(target_type: String, id: String) -> Dictionary:
	for action in MechOS.context_actions.get(target_type, []):
		if action.get("id") == id:
			return action
	return {}


# ---- A successful run ----

func _test_start() -> void:
	var player := _player()
	check(player != null, "player spawned")
	check(PlayerProgress.is_in_expedition(), "the run has begun (stakes on)")
	check_eq(player.build.arm_weapon_left.part_id, PlayerProgress.DEFAULT_MECHA["arm_weapon_left"], "player has the saved mecha")
	check(player.mech_inventory == PlayerProgress.get_mech_inventory(), "player carries the saved cargo")
	var marker: ExitMarker = _scene.PlayerHUD.exit_marker
	check(marker.exits.size() == 4 and marker.visible, "the HUD points to the nearest of the map's 4 exits")
	check(marker.nearest != null and marker.nearest.global_position.distance_to(player.global_position) > 9000.0,
			"no exit next to the spawn any more: the nearest is out at the map's edge")
	check(player.mech_inventory.get_stacks().any(func(s): return s.item == SALVAGE), "cargo still holds what was packed")
	check(MissionManager.current_mission != null, "a mission is running")
	var recorder := CombatRecorder.of(player)
	check(recorder != null and recorder.mecha == player, "what happens to the frame goes to the combat log (CombatRecorder)")
	# The site comes from the map (Map.site_name), Helwan unless it says otherwise.
	var map: Node = _scene.get_node("Map")
	check_eq(_scene.get_site_name(), "Helwan", "the run takes place at the map's site")
	check_eq(_scene.PlayerHUD.top_strip.get("_site"), "HELWAN", "the HUD shows the site")
	map.site_name = "Test Ridge"
	check_eq(_scene.get_site_name(), "Test Ridge", "a map can name its own site")
	map.site_name = ""
	check_eq(_scene.get_site_name(), "Helwan", "a map with no site name falls back to Helwan")
	map.site_name = "Helwan"


# A named place (Landmarks) 150 m from the player: walking in shows its name
# as a notice and in the top strip; walking out takes it off the strip. The
# generated map's own Landmarks node is used when it has one (its places put
# back after), otherwise one is added for the case.
func _test_landmark_notice() -> void:
	var player := _player()
	var field := Landmarks.find(_scene)
	var added := field == null
	var saved: MapLandmarks = null
	if added:
		field = Landmarks.new()
		_scene.get_node("Map").add_child(field)
	else:
		saved = field.landmarks
	var start := player.global_position
	var place := start + Vector2(3000, 0)
	var test_places := MapLandmarks.new()
	test_places.add("Test Garden", "garden", place, 600.0)
	field.landmarks = test_places
	_scene._watch_landmarks()
	await wait_seconds(0.6)
	var strip: HudTopStrip = _scene.PlayerHUD.top_strip
	check_eq(strip.get("_place"), "", "outside it, the strip shows no place")
	player.global_position = place
	var named := await wait_until(func(): return _scene.PlayerHUD.hud_alerts.get_current() == "TEST GARDEN", 3.0)
	check(named, "walking in, the HUD names the place (%s)" % _scene.PlayerHUD.hud_alerts.get_current())
	check_eq(strip.get("_place"), "TEST GARDEN", "and the top strip shows it")
	player.global_position = start
	await wait_seconds(0.6)
	check_eq(strip.get("_place"), "", "walking out takes it off the strip")
	if added:
		field.queue_free()
	else:
		field.landmarks = saved


# The player shoots the left arm; as each shot leaves the barrel the enemy is
# put in its path (shots have random spread), so the real projectile has to
# fly, collide and deal damage for this to pass.
func _test_shooting() -> void:
	var player := _player()
	var enemy: Mecha = _enemies()[0]
	# The player only fires in aim mode, and turns toward the mouse; hold it
	# still (paused) so the aim doesn't wander.
	MouseManager.force_pointer(false)
	check(MouseManager.is_aiming(), "aim mode is on in combat")
	player.set_pause(true)
	var shots := [0]
	# The enemy goes 400 px down the line of fire, or short of the first
	# building wall on it: the player starts facing a random way, often at a
	# building, and walls stop rounds.
	var world := player.get_world_2d()
	var into_line_of_fire := func(_mecha, args, _weapon):
		shots[0] += 1
		var from: Vector2 = args["pos"]
		var reach := 400.0
		var walls := MapSenses.wall_hits(world, from, from + args["dir"] * reach)
		if not walls.is_empty():
			reach = maxf(from.distance_to(walls[0]) - 60.0, 90.0)
		enemy.global_position = from + args["dir"] * reach
	player.create_projectile.connect(into_line_of_fire)
	# Projectiles hit a component (armour panel, actuator...) and either
	# penetrate and damage it or deflect; keep firing until one gets through.
	var hits := []
	enemy.component_damaged.connect(func(part, component, hp, max_hp): hits.append([part, component, hp, max_hp]))
	var hit := await wait_until(func():
		player.shoot("arm_weapon_left")
		return not hits.is_empty(), 6.0)
	player.create_projectile.disconnect(into_line_of_fire)
	check(shots[0] > 0, "the player's weapon fires")
	check(hit, "a player projectile damaged one of the enemy's components (%d shots)" % shots[0])
	if hit:
		check(hits[0][2] < hits[0][3], "the component lost hp (%s %s: %s/%s)" % hits[0])
		var source = enemy.last_damage_source
		check(typeof(source) == TYPE_DICTIONARY and source.get("name") == "Player", "the damage is credited to the player")
		check_eq(_scene.ExpeditionDirector.time_since_player_landed_hit, 0.0,
				"and the director knows the player landed a hit (a fight, player_in_fight)")
	player.set_pause(false)


func _test_kill_and_wreck() -> void:
	var enemy: Mecha = _enemies()[0]
	var wrecks_before: int = _scene.Wrecks.get_child_count()
	var kills_before: int = _scene.player_kills.size()
	var enemy_name: String = enemy.mecha_name
	enemy.last_damage_source = {"body": _player(), "name": "Player"}
	enemy.die({"body": _player(), "name": "Player"}, "test")
	var wrecked := await wait_until(func(): return _scene.Wrecks.get_child_count() > wrecks_before, 8.0)
	if not check(wrecked, "a wreck appears where the enemy died"):
		return
	# (The shooting case can already have finished another enemy off.)
	check(_scene.player_kills.size() > kills_before and enemy_name in _scene.player_kills, "the kill counts for the player")
	var wreck = _scene.Wrecks.get_children()[-1]
	check_eq(wreck.kill_record.get("killer"), LocalPilots.name_of(_player()), "the wreck carries its kill record (KillRecord)")
	check(_scene.heat_trails != null and HeatTrails.find(_scene) == _scene.heat_trails, "the scene has its heat trails")
	var vehicles := VehicleField.find(_scene)
	check(vehicles == null or vehicles.alarm_started.is_connected(_scene._on_car_alarm), "and hears its car alarms")
	# Salvage is random (30% per part); make sure there's something to take.
	if wreck.inventory.is_empty():
		wreck.populate_stacks([item_stack.from_generic(SALVAGE)])
	var cargo: Inventory = _player().mech_inventory
	var cargo_before := cargo.get_stacks().size()
	var loot: int = wreck.inventory.get_stacks().size()
	var take_all := _action("inventory", "take_all")
	var ctx := {"type": "inventory", "inventory": wreck.inventory}
	check(take_all["visible_if"].call(ctx), "Take all offered on the wreck")
	take_all["run"].call(ctx)
	check(cargo.get_stacks().size() > cargo_before, "loot moved into the cargo (%d items in the wreck)" % loot)


func _test_field_rules() -> void:
	var equipment = MechOS.open_app("equipment")
	check(equipment != null and not equipment.can_customize, "equipment is view-only in the field")
	MechOS.close_app("equipment")
	var cargo: Inventory = _player().mech_inventory
	var stack: item_stack = cargo.get_stacks()[0]
	check(not PlayerProgress.can_recycle(stack), "nothing can be recycled mid-run")
	check(not PlayerProgress.can_sell(stack), "or sold")
	check(not MechOS.recycling_enabled, "no Recycle or Sell in the menus")


func _test_extract() -> void:
	var player := _player()
	var carried: int = player.mech_inventory.get_stacks().size()
	var money_before := PlayerProgress.get_money()
	player.global_position = _scene.get_node("Map/Exits/Exit_W").global_position
	var extracted := await wait_until(func(): return not PlayerProgress.is_in_expedition(), 20.0)
	if not check(extracted, "standing on an exit extracts"):
		return
	check_eq(PlayerProgress.get_mech_inventory().get_stacks().size(), carried, "the cargo came home")
	var summary = _find_child_of_type(ExtractionSummary)
	check(summary != null and summary.visible, "the extraction summary shows")
	if summary != null:
		check(SALVAGE.display_name in summary.get_text(), "the summary lists the cargo")
		check("SALE VALUE" in summary.get_text() and "%d CT" % PlayerProgress.cargo_sell_value() in summary.get_text(),
				"and what it would sell for")
		var text: String = summary.get_text()
		check("REPAIRS" in text and "CREDITS" in text and "%d CT" % int(PlayerProgress.get_money()) in text,
				"the repair bill was charged and the credits left are shown")
		check(PlayerProgress.get_money() <= money_before, "repairs never add credits")
		summary.continue_button.pressed.emit()
		await wait_frames()
		check(TransitionManager.captured.has(Home.SCENE_PATH), "Continue returns to the hub")
	check(_scene.player == null, "the mecha left the map")


# ---- Dying ----

func _test_death() -> void:
	var player := _player()
	player.die({"name": "Test"}, "test")
	var lost := await wait_until(func(): return not PlayerProgress.is_in_expedition(), 10.0)
	if not check(lost, "dying ends the run"):
		return
	check(PlayerProgress.get_mech_inventory().is_empty(), "the cargo is lost")
	check(PlayerProgress.get_current_mecha() == PlayerProgress.DEFAULT_MECHA, "back to the default mecha")
	var shown := await wait_until(func():
		var s = _find_child_of_type(ExtractionSummary)
		return s != null and s.visible, 10.0)
	check(shown, "the written-off debrief shows")
	var summary = _find_child_of_type(ExtractionSummary)
	if summary != null:
		var text: String = summary.get_text()
		check(SALVAGE.display_name in text and "WRITTEN OFF" in text, "it lists the lost cargo as written off")
		check("UNSALVAGEABLE" in text, "and the mecha's parts as unsalvageable")
		check(ExtractionSummary.LOSS_REPORT_NOTE in text, "and points to the frame loss report")
		check(MechLog.lines.any(func(line): return line.source == CombatRecorder.SOURCE and str(line.text).begins_with("Frame lost")),
				"which is in the combat log")
		check(not PlayerProgress.has_loss_report(), "the loss isn't reported again in the hub")
		summary.continue_button.pressed.emit()
		await wait_frames()
		check(TransitionManager.captured.has(Home.SCENE_PATH), "Return goes to the hub")

# ---- Entities ----

# The pack's melee Coyotes (not its Spitters).
func _coyotes() -> Array:
	return _scene.get_entities().filter(func(e): return e is Coyote and not e is CoyoteSpitter and not e.is_dead)


func _test_spawn_ring() -> void:
	var director = _scene.ExpeditionDirector
	check(director.population_scale() > 1.0, "Helwan is bigger than reference_map_size, so the counts grow (x%.2f)" % director.population_scale())
	var from: Vector2 = _player().global_position
	var found := 0
	var good := 0
	for i in 20:
		var p = director._pick_open_spot(director.min_spawn_distance_from_player, director.max_spawn_distance_from_player)
		if p == null:
			continue
		found += 1
		var d: float = p.distance_to(from)
		if d >= director.min_spawn_distance_from_player and d <= director.max_spawn_distance_from_player \
				and _scene.is_spawn_spot_open(p) and not _scene.is_near_exit(p) and not director._in_player_sight(p):
			good += 1
	check(found >= 18, "a spot in the ring is found nearly every time (%d of 20)" % found)
	check_eq(good, found, "each is in the ring, on open ground, away from the exits and out of sight")
	var field := BuildingField.find(_scene)
	var inside := Vector2.INF
	for i in field.building_count():
		var c := field.polygon_centre(i)
		if field.building_at(c) == i:
			inside = c
			break
	check(inside != Vector2.INF and not _scene.is_spawn_spot_open(inside), "a spot inside a building isn't open ground")
	var far := 0
	for i in 20:
		if _scene.get_wander_point(from).distance_to(from) > _scene.WANDER_REACH:
			far += 1
	check_eq(far, 0, "an NPC's wander points stay within WANDER_REACH of it on a map this big")


func _test_entities_spawned() -> void:
	var director = _scene.ExpeditionDirector
	# The director's counts, scaled to the map's size (ExpeditionDirector.scaled).
	var packs_min: int = director.scaled(director.min_initial_packs)
	var fishers_min: int = director.scaled(director.min_initial_fishers)
	var fishers_max: int = director.scaled(director.max_initial_fishers)
	var swarms_min: int = director.scaled(director.min_initial_tick_swarms)
	var swarms_max: int = director.scaled(director.max_initial_tick_swarms)
	var pack_members: Array = _scene.get_entities().filter(func(e): return e is Coyote)
	check(pack_members.size() >= packs_min * director.min_pack_size,
			"at least %d packs of %d (%d Coyotes)" % [packs_min, director.min_pack_size, pack_members.size()])
	var packs := {}
	for coyote in pack_members:
		if coyote.pack != null:
			packs[coyote.pack] = true
	check(packs.keys().all(func(p): return p.members.any(func(m): return m is CoyoteSpitter)), "every pack has a Spitter")
	check(packs.keys().all(func(p): return not p.leader() is CoyoteSpitter), "and a Coyote leads it")
	var fishers: Array = _scene.get_entities().filter(func(e): return e is Fisher)
	check(fishers.size() >= fishers_min and fishers.size() <= fishers_max,
			"%d-%d Fishers (%d)" % [fishers_min, fishers_max, fishers.size()])
	check(fishers.all(func(f): return f.state == Fisher.State.DORMANT), "the Fishers lie dormant at the start")
	var swarms: Array = _scene.get_entities().filter(func(e): return e is TickSwarm)
	check(swarms.size() >= swarms_min and swarms.size() <= swarms_max,
			"%d-%d tick swarms (%d)" % [swarms_min, swarms_max, swarms.size()])
	check(_scene.get_entities().all(func(e): return e is Coyote or e is Fisher or e is TickSwarm),
			"none of the first species spawn (Stalker, Spitter, Brute, Cyst)")
	var player_pos: Vector2 = _player().global_position
	# Spawns are at least min_entity_distance_from_player away; pack members spread 250 around theirs.
	var nearest := INF
	for entity in _scene.get_entities():
		nearest = minf(nearest, entity.global_position.distance_to(player_pos))
	check(nearest > director.min_entity_distance_from_player - 400.0, "none spawn on top of the player (nearest %d)" % int(nearest))
	check(pack_members.all(func(s): return s.pack != null and s.pack.members.size() >= director.min_pack_size), "each Coyote is in a pack")
	check(_scene.Entities.get_index() < _scene.Mechas.get_index(), "drawn under the mechas")


# A Coyote whips an NPC: the NPC turns on it (and Entities always count as
# fair game, no flags or grudges needed).
func _test_npcs_fight_entities() -> void:
	var enemy = _enemies()[0]
	var coyote: Coyote = _coyotes()[0]
	# Behind it (mechas face -Y).
	coyote.global_position = enemy.global_position + Vector2(0, 300).rotated(enemy.global_rotation)
	# NPC fire makes an idle Coyote hunt the NPC. (The Coyote may already
	# have been after something when the world froze.)
	coyote.lose_target()
	coyote._set_state(Coyote.State.WANDER)
	coyote.take_hit(1.0, 5, Vector2.ZERO, {"body": enemy, "name": enemy.mecha_name})
	check(coyote.target == enemy, "a shot Coyote hunts its shooter")
	coyote.lose_target()
	# And the other way round: a whipped NPC turns on the Coyote.
	var damaged := [0]
	enemy.component_damaged.connect(func(_p, _c, _hp, _max): damaged[0] += 1)
	for _i in 4:
		EntityAttack.hit_external(coyote, enemy, 1)
	check(enemy.most_recent_attacker == coyote and enemy.under_fire_timer > 0.0, "the NPC knows it's under attack")
	# Whatever it was after before the world froze, it re-picks now.
	enemy.valid_target = false
	enemy._last_target_eval_ms = -100000
	enemy.check_for_targets(2000, 2000)
	check(enemy.valid_target == coyote, "the NPC targets the Coyote")
	check(damaged[0] > 0, "the whips damaged the NPC")


func _test_entities_hear() -> void:
	var coyote: Coyote = _coyotes()[0]
	coyote.set_pause(false)
	coyote.lose_target()
	_scene._on_mecha_made_sound({
		"volume_type": "loud", "type": "gunshot", "source": null,
		"position": coyote.global_position + Vector2(600, 0), "max_distance": 1500.0,
	})
	check_eq(coyote.state, Coyote.State.INVESTIGATE, "the Coyote goes to look")
	coyote.set_pause(true)


func _test_entities_freeze() -> void:
	for coyote in _coyotes():
		coyote.paused = false
	_scene.set_mechas_block_status(true)
	check(_coyotes().all(func(s): return s.paused), "every Entity is frozen with the mechas")
	_player().set_pause(false)  # the freeze includes the player; later cases need it moving


func _test_entity_kill() -> void:
	var coyote: Coyote = _coyotes()[0]
	var kills_before: int = _scene.player_kills.size()
	_scene.ExpeditionDirector.time_since_player_landed_hit = 999.0
	coyote.take_hit(100.0, 5, Vector2.ZERO, {"body": _player(), "name": "Player"})
	check_eq(_scene.ExpeditionDirector.time_since_player_landed_hit, 0.0, "the director knows the player landed a hit")
	check(coyote.is_dead, "the Coyote died")
	check(not _scene.get_entities().has(coyote), "it's off the scene's Entity list")
	check(_scene.player_kills.size() == kills_before + 1 and _scene.player_kills[-1] == "Coyote", "the kill counts for the player")
	check_eq(_scene.ExpeditionDirector.entity_kills, 1, "the director counts it")


func _test_carcass_loot() -> void:
	await wait_frames(2)  # carcasses land a frame after a death (the previous case's)
	var coyote: Coyote = _coyotes()[0]
	var where := coyote.global_position
	var carcasses_before: int = _scene.Carcasses.get_child_count()
	var ref: WeakRef = weakref(coyote)
	coyote.take_hit(100.0, 5, Vector2.ZERO, {"body": _player(), "name": "Player"})
	await wait_frames(2)
	check(_scene.Carcasses.get_child_count() == carcasses_before + 1, "a carcass is left behind")
	check(ref.get_ref() == null, "the Coyote itself is gone (the carcass is the corpse)")
	var carcass: Carcass = _scene.Carcasses.get_children()[-1]
	check(carcass.global_position.distance_to(where) < 1.0, "where it died")
	check(not carcass.inventory.is_empty(), "with bio salvage in it")
	check(carcass.inventory.get_stacks().all(func(s): return "bio" in s.item.tags), "only bio salvage")
	var cargo: Inventory = _player().mech_inventory
	var cargo_before := cargo.get_stacks().size()
	var take_all := _action("inventory", "take_all")
	var ctx := {"type": "inventory", "inventory": carcass.inventory}
	check(take_all["visible_if"].call(ctx), "Take all offered on the carcass")
	take_all["run"].call(ctx)
	check(cargo.get_stacks().size() > cargo_before, "the bio salvage is in the cargo")
	check(_scene.Carcasses.get_index() < _scene.Mechas.get_index(), "carcasses are drawn under the mechas")


# A bullet kills from inside the physics engine's collision callback (its
# Area2D's body_shape_entered), where adding a carcass (it has its own
# interact area) straight away is an engine error. Same here, with a plain
# Area2D doing the killing.
func _test_kill_in_collision() -> void:
	await wait_frames(2)  # carcasses land a frame after a death (earlier cases')
	var coyote: Coyote = _coyotes()[0]
	var carcasses_before: int = _scene.Carcasses.get_child_count()
	var player := _player()
	# Weak: the Coyote is freed once its carcass takes over.
	var ref: WeakRef = weakref(coyote)
	var killer := Area2D.new()
	var shape := CollisionShape2D.new()
	shape.shape = CircleShape2D.new()
	shape.shape.radius = 60.0
	killer.add_child(shape)
	killer.global_position = coyote.global_position
	killer.body_entered.connect(func(body):
		if body == ref.get_ref():
			body.take_hit(100.0, 5, Vector2.ZERO, {"body": player, "name": "Player"}))
	_scene.add_child(killer)
	var died := await wait_until(func(): return ref.get_ref() == null or ref.get_ref().is_dead, 2.0)
	check(died, "killed from inside a collision callback")
	await wait_frames(2)
	check(_scene.Carcasses.get_child_count() == carcasses_before + 1, "its carcass still appears")
	killer.queue_free()


# ---- Abandoning ----

func _test_pause() -> void:
	var pause = _scene.PauseMenu
	var player := _player()
	pause.toggle_pause()
	check(pause.is_paused(), "the pause menu opens")
	check(player.paused, "the player is frozen while paused")
	check(not MouseManager.is_aiming(), "the mouse is a pointer in the menu")
	pause._on_Resume_pressed()
	check(not pause.is_paused() and not player.paused, "Resume goes back to the fight")
	check(MouseManager.is_aiming(), "aiming again")


# Quitting from the pause menu warns first, then leaves (the scene change
# frees the Expedition, which abandons the run).
func _test_abandon() -> void:
	check(PlayerProgress.is_in_expedition(), "in a run")
	var pause = _scene.PauseMenu
	pause.toggle_pause()
	pause._on_Quit_pressed()
	check(pause.QuitWarning.visible and "lost" in pause.QuitWarning.text, "the first Quit warns what will be lost")
	check(TransitionManager.captured.is_empty(), "and doesn't leave yet")
	pause._on_Quit_pressed()
	check_eq(TransitionManager.captured, [Home.SCENE_PATH], "the second Quit leaves for the hub")
	await _close_expedition()
	check(not PlayerProgress.is_in_expedition(), "leaving ended the run")
	check(PlayerProgress.get_mech_inventory().is_empty(), "the cargo is lost")
	var report := PlayerProgress.take_loss_report()
	check_eq(report.get("reason"), PlayerProgress.LOSS_ABANDONED, "the hub will report it as abandoned")


func _find_child_of_type(type) -> Node:
	if not is_instance_valid(_scene):
		return null
	for child in _scene.get_children():
		if is_instance_of(child, type):
			return child
	return null
