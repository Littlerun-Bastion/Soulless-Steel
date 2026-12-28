extends TestSuite

# HitReportTest: every round, rocket, blast and laser beam that lands on a
# mecha's hull is reported through Mecha.register_hit, once, after its
# damage, as a melee hit is. So took_damage fires (the HUD's damage burst, an
# NPC's barks, the combat log), Local hears of the attack
# (LocalPilots.note_attack: first strike, treachery, witnesses) and an NPC
# turns to where the shot came from (its "from"), even when the round never
# came past its NearbyProjectile area. A bounce off the armour and a round
# the armour stops are hits too; a raised shield taking the round isn't. The
# combat log (CombatRecorder) keeps one entry for a hit that both damages a
# component and is reported. A round's pips count toward pressured_by() once.
# A cockpit kill is still credited to the shooter. First in a real Test Arena
# (the player and its NPCs), where acid whose Spitter is dead by the time it
# lands gives the NPC no attacker, then each kind of round on plain mechas. Then
# the other hits: a creature's (EntityAttack: bite, whip, strike, drain; no
# Local note, it isn't a pilot), melee (once, as before), and a distant NPC's
# burst (Enemy._rough_hits: once if a round landed on the hull, else only
# heard).

const TEST_ARENA := preload("res://game/arena/TestArena.tscn")
const MECHA := preload("res://game/mecha/Mecha.tscn")
const ROUND := "res://database/parts/projectiles/MA-L127_projectile.tscn"
const ROUND_ID := "MA-L127"
const ROCKET := "res://database/parts/projectiles/RP6_rocket.tscn"
const LASER := "TORI-LZ1"
const SHELL_WEAPON := "MA-GL44"
const ENEMY := preload("res://game/mecha/Enemy.tscn")
const STALKER := preload("res://game/entities/Stalker.tscn")
const SHOTS := 12
const LANE := 3000.0
## How far the arena NPC stands from the player.
const RANGE := 600.0


var _scene = null
var _arena: StubArenaSafe = null
var _lane := 0


func _init() -> void:
	time_scale = 1.0
	case_timeout = 120


func run_tests() -> void:
	await case("a player's round on an NPC is reported: took_damage and Local's first strike", _test_player_round)
	await case("an NPC shot from out of sight turns to its shooter from the hit alone", _test_turns)
	await case("acid from a Spitter that is dead when it lands is no attacker", _test_orphan_acid)
	await case("an NPC's round on the player: one report, one combat log entry naming the part", _test_player_hit)
	if is_instance_valid(_scene):
		_scene.queue_free()
		_scene = null
		await wait_frames(3)
	await case("a round through the armour or stopped by it is reported once, its pressure counted once", _test_round_once)
	await case("a round bouncing off the hull is reported once; one a raised shield takes isn't", _test_bounce)
	await case("a rocket's direct hit is reported once; a blast once, however many parts it reaches", _test_rocket_and_blast)
	await case("a laser beam is reported once per mecha it hits, never to its firer", _test_laser)
	await case("a round's cockpit kill is credited to its shooter", _test_cockpit_kill)
	await case("a creature's bite, whip, strike and drain are each reported once; one the shield stops isn't", _test_creature)
	await case("a melee hit is still reported once", _test_melee)
	await case("a distant NPC's burst with a round on the hull is reported once: Local, the turn", _test_distant_burst)
	await case("a distant NPC's burst that lands nothing is heard, not reported", _test_distant_miss)
	if is_instance_valid(_arena):
		_arena.queue_free()
		_arena = null
		await wait_frames(2)


func before_each() -> void:
	if _scene != null:
		return
	if is_instance_valid(_arena):
		_arena.queue_free()
		await wait_frames(2)
	_arena = StubArenaSafe.new()
	_arena.local_pilots = LocalPilots.new()
	_arena.random_extent = 3000.0
	add_child(_arena)
	await get_tree().physics_frame


# ---- In a real Test Arena ----

# The Test Arena, opened once for the cases that use it. Every NPC is held
# still and the Entities are sent far off.
func _open_scene() -> bool:
	if is_instance_valid(_scene):
		return true
	PlayerProgress.reset()
	var saved_skip: bool = Debug.debug_settings["skip_intro"]
	Debug.debug_settings["skip_intro"] = true
	_scene = TEST_ARENA.instantiate()
	add_child(_scene)
	var is_ready := await wait_until(func(): return _scene.all_mechas.size() > 2 and _scene.local_pilots.live, 20.0)
	Debug.debug_settings["skip_intro"] = saved_skip
	check(is_ready, "the Test Arena started and Local went live")
	if not is_ready:
		return false
	for mecha in _scene.all_mechas:
		if mecha != _scene.player:
			mecha.set_pause(true)
	for entity in _scene.get_entities():
		if is_instance_valid(entity):
			entity.global_position += Vector2(60000, 60000)
	return true


# One NPC RANGE px above the player, its back to it; the other NPCs far off.
func _stage() -> Node:
	var player = _scene.player
	var npcs: Array = _scene.all_mechas.filter(func(m): return m != player and m.has_method("_took_round"))
	var npc = npcs[0]
	for i in range(1, npcs.size()):
		npcs[i].global_position = player.global_position + Vector2(30000 + i * 600, 30000)
	npc.global_position = player.global_position + Vector2(0, -RANGE)
	npc.global_rotation = 0.0
	npc.most_recent_attacker = null
	await wait_frames(4)
	return npc


# A real MA-L127 round from `shooter` at `target`, put in the scene the way a
# shot is (CombatScene._spawn_projectile); waits until it is gone. Returns
# where it was fired from. `pen`, when given, is the round's armour pen.
func _shoot_in_scene(shooter, target, pen = null) -> Vector2:
	var from: Vector2 = shooter.global_position + shooter.global_position.direction_to(target.global_position) * 150.0
	var args := {"projectile": load(ROUND), "pos": from, "dir": from.direction_to(target.global_position),
			"seeker_target": null, "bullet_spread_delay": 0, "muzzle_flash": null,
			"pos_reference": null, "node_reference": null}
	var before: int = _scene.Projectiles.get_child_count()
	_scene._spawn_projectile(shooter, args, ROUND_ID)
	var round_node = _scene.Projectiles.get_child(before) if _scene.Projectiles.get_child_count() > before else null
	check(round_node != null, "(the round is in the scene)")
	if round_node != null and pen != null:
		round_node.armor_pen = pen
	await _wait_gone(round_node)
	return from


func _test_player_round() -> void:
	if not await _open_scene():
		return
	var player = _scene.player
	var local: LocalPilots = _scene.local_pilots
	var npc = await _stage()
	var reports := _count_reports(npc)
	var noted := []
	local.attack_noted.connect(func(a, v): noted.append([a, v]))
	var from := await _shoot_in_scene(player, npc)
	check(not npc._hit_facing.is_empty(), "(the round reached the NPC's armour)")
	check_eq(reports[0], 1, "took_damage fires once")
	check(noted.size() == 1 and noted[0][0] == player and noted[0][1] == npc, "Local hears the player attacked it (witnesses)")
	check(local.struck_first(player, npc), "the player struck first")
	var source = npc.last_damage_source
	check(source is Dictionary and source.get("body") == player, "the player is who hit it")
	check(source is Dictionary and source.get("from") is Vector2 and source.from.distance_to(from) < 1.0,
			"and the hit knows where it was fired from")


func _test_turns() -> void:
	if not await _open_scene():
		return
	var player = _scene.player
	var npc = await _stage()
	# A round that never comes past the NearbyProjectile area (fired from
	# inside it, or flying through it within a frame): only the hit tells.
	var area: Area2D = npc.get_node("NearbyProjectile")
	area.monitoring = false
	await get_tree().physics_frame
	check(not npc.is_in_sight(player), "(the NPC can't see the player behind it)")
	await _shoot_in_scene(player, npc)
	area.monitoring = true
	check(not npc._hit_facing.is_empty(), "(the round hit it)")
	check(is_same(npc.most_recent_attacker, player), "the NPC takes the shooter as its attacker")
	check(npc.under_fire_timer > 0.0, "and knows it is under fire")


# The acid then hits in its own name (AcidGlob._splash), and it is no mecha
# or creature: an NPC choosing a target must not take it for one.
func _test_orphan_acid() -> void:
	if not await _open_scene():
		return
	var npc = await _stage()
	npc.under_fire_timer = 0.0
	var glob := AcidGlob.new()
	_scene.add_child(glob)
	var hits := []
	glob.splashed.connect(func(_glob, mechas): hits.append_array(mechas))
	glob.launch(null, _scene, npc.global_position + Vector2(0, -800), npc.global_position, 0.3)
	var landed := await wait_until(func(): return not hits.is_empty(), 5.0)
	check(landed and hits.has(npc), "(the acid landed on it)")
	check(npc.under_fire_timer > 0.0, "the NPC knows it is under fire")
	check(npc.last_attack_position is Vector2, "and where")
	check(npc.most_recent_attacker == null, "but takes nobody as its attacker")
	check(not npc.knowledge.knows(glob), "nor the acid for a contact")
	check(not npc._candidate_targets().has(glob), "nor for a target")


func _test_player_hit() -> void:
	if not await _open_scene():
		return
	var player = _scene.player
	var npc = await _stage()
	_soft(player)
	var rec := CombatRecorder.of(player)
	check(rec != null, "(the player has a combat recorder)")
	if rec == null:
		return
	var reports := _count_reports(player)
	var damaged := [0]
	player.component_damaged.connect(func(_p, _c, _hp, _max): damaged[0] += 1)
	var hits_before := rec.hits.size()
	var lines_before := _hit_lines().size()
	await _shoot_in_scene(npc, player, 10)
	check_eq(damaged[0], 1, "(the round got through and damaged a component)")
	check_eq(reports[0], 1, "took_damage fires once (the HUD's damage burst)")
	check_eq(rec.hits.size() - hits_before, 1, "the combat log keeps one entry for the hit")
	var lines := _hit_lines()
	check_eq(lines.size() - lines_before, 1, "and writes one \"Hit by\" line")
	if lines.size() > lines_before:
		var part: String = str(rec.hits.back().part)
		check(part != "", "the entry knows the part hit")
		check(str(lines.back()).begins_with("Hit by ") and str(lines.back()).ends_with(
				" · " + CombatRecorder.PART_NAMES.get(part, part).to_lower()), "the line names it (%s)" % lines.back())


# ---- Each kind of round, on plain mechas ----

func _mecha(pos: Vector2, design := PlayerProgress.DEFAULT_MECHA) -> Mecha:
	var mecha: Mecha = MECHA.instantiate()
	mecha.mech_inventory = Inventory.new()
	mecha.position = pos
	_arena.add_child(mecha)
	mecha.set_parts_from_design(design.duplicate())
	mecha.global_rotation = 0.0
	mecha.paused = true
	_arena.mechas.append(mecha)
	return mecha


# A fresh target on a lane of its own, settled in the physics space.
func _target() -> Mecha:
	_lane += 1
	var mecha := _mecha(Vector2(0, _lane * LANE))
	await get_tree().physics_frame
	await get_tree().physics_frame
	return mecha


func _fire(path: String, shooter, pos: Vector2, dir: Vector2) -> Node:
	var p = load(path).instantiate()
	p.setup(shooter, {"pos": pos, "dir": dir, "seeker_target": null}, ROUND_ID)
	_arena.add_child(p)
	return p


# Every armour face at `level`: at 1, every high-AP round gets through.
func _soft(mecha, level := 1) -> void:
	for part in mecha.armor:
		for side in mecha.armor[part]:
			mecha.armor[part][side].level = level


# took_damage from hits (not a status's) on `mecha`, counted in [0].
func _count_reports(mecha) -> Array:
	var reports := [0]
	mecha.took_damage.connect(func(_m, is_status): reports[0] += 0 if is_status else 1)
	return reports


func _wait_gone(p, frames := 120) -> void:
	var t := 0
	while is_instance_valid(p) and t < frames:
		await get_tree().physics_frame
		t += 1
	await wait_frames(3)


# The combat log's "Hit by" lines (not what the damage did: "... destroyed").
func _hit_lines() -> Array:
	return MechLog.lines.filter(func(line): return line.source == CombatRecorder.SOURCE \
			and str(line.text).begins_with("Hit by ")).map(func(line): return line.text)


func _test_round_once() -> void:
	var shooter := _mecha(Vector2(0, -90000))
	var through := 0
	var stopped := 0
	for i in SHOTS * 2:
		var target := await _target()
		var rec := CombatRecorder.attach(target)
		_soft(target, 1 if i % 2 == 0 else 3)
		var reports := _count_reports(target)
		var damaged := [0]
		target.component_damaged.connect(func(_p, _c, _hp, _max): damaged[0] += 1)
		var from := Vector2(-1000.0, target.global_position.y + randf_range(-20.0, 20.0))
		var p := _fire(ROUND, shooter, from, Vector2.RIGHT)
		# Through: AP 10 into level 1. Stopped: AP 3 into level 3 (stops, or glances off).
		p.armor_pen = 10 if i % 2 == 0 else 3
		var bounced := [false]
		p.bullet_impact.connect(func(_pr, _e, clear, body): bounced[0] = bounced[0] or (body == target and not clear and i % 2 == 1))
		await _wait_gone(p)
		if not check(not target._hit_facing.is_empty(), "(shot %d reached the armour)" % i):
			continue
		if bounced[0]:
			continue  # a bounce: _test_bounce
		if damaged[0] > 0:
			through += 1
		else:
			stopped += 1
		check_eq(reports[0], 1, "shot %d (%s): reported once" % [i, "through" if damaged[0] > 0 else "stopped"])
		check_eq(rec.hits.size(), 1, "shot %d: one combat log entry" % i)
		check_eq(target._pressure.size(), damaged[0], "shot %d: its pressure counted once per damage" % i)
		var source = target.last_damage_source
		check(source is Dictionary and source.get("body") == shooter and source.get("from") is Vector2
				and source.from.distance_to(from) < 1.0, "shot %d: the shooter and where it fired from" % i)
		check_eq(target.last_damage_weapon, ROUND_ID, "shot %d: and its weapon" % i)
		if damaged[0] > 0:
			check(target.pressured_by() == shooter, "shot %d: the shooter pressed it" % i)
	check(through > 0, "some rounds got through (%d)" % through)
	check(stopped > 0, "the armour stopped some (%d)" % stopped)


func _test_bounce() -> void:
	var shooter := _mecha(Vector2(0, -90000))
	var bounced := 0
	for i in SHOTS:
		var target := await _target()
		var reports := _count_reports(target)
		var p := _fire(ROUND, shooter, Vector2(-1000.0, target.global_position.y + randf_range(-20.0, 20.0)), Vector2.RIGHT)
		p.armor_pen = -10
		var impacts := [0]
		p.bullet_impact.connect(func(_pr, _e, clear, body): impacts[0] += 1 if body == target and not clear else 0)
		await _wait_gone(p)
		if impacts[0] > 0:
			bounced += 1
			check_eq(reports[0], 1, "a bounce is reported once")
			check(target.last_damage_source is Dictionary and target.last_damage_source.get("body") == shooter,
					"and the shooter is who hit")
	check(bounced > 0, "some rounds bounced (%d of %d)" % [bounced, SHOTS])

	# A raised shield takes it, bounced or stopped: not a hit on the hull.
	for pen in [0, 3]:
		var target := await _target()
		target.shield_up()
		target.shield_strength = 2.0
		await get_tree().physics_frame
		var reports := _count_reports(target)
		var p := _fire(ROUND, shooter, Vector2(-1000.0, target.global_position.y), Vector2.RIGHT)
		p.armor_pen = pen
		var shielded := [false]
		p.bullet_impact.connect(func(pr, _e, _c, _b): shielded[0] = shielded[0] or pr.shield_hit)
		await _wait_gone(p)
		check(shielded[0], "(AP %d met the shield)" % pen)
		check(target._hit_facing.is_empty(), "(and not the armour)")
		check_eq(reports[0], 0, "a round the shield took (AP %d) isn't reported" % pen)


func _test_rocket_and_blast() -> void:
	var shooter := _mecha(Vector2(0, -90000))
	# A rocket into a mecha, with no landing point (so no blast on the hit):
	# its direct hit, reported once.
	var target := await _target()
	var reports := _count_reports(target)
	var p := _fire(ROCKET, shooter, Vector2(-1000.0, target.global_position.y), Vector2.RIGHT)
	await _wait_gone(p)
	check(not target._hit_facing.is_empty(), "(the rocket reached the armour)")
	check_eq(reports[0], 1, "the rocket's direct hit is reported once")
	check(target.last_damage_source is Dictionary and target.last_damage_source.get("body") == shooter,
			"as the shooter's")

	# A shell bursting next to a mecha reaches several parts: one report.
	var design := PlayerProgress.DEFAULT_MECHA.duplicate()
	design["shoulder_weapon_left"] = SHELL_WEAPON
	for core_id in PartManager.get_parts("core"):
		if PartManager.get_part("core", core_id).has_left_shoulder:
			design["core"] = core_id
			break
	var gunner := _mecha(Vector2(-6000, 90000), design)
	await get_tree().physics_frame
	var shots := []
	gunner.create_projectile.connect(func(_m, shot_args, weapon): shots.append([shot_args, weapon]))
	gunner.shoot("shoulder_weapon_left")
	if not check(not shots.is_empty(), "(the %s fired)" % SHELL_WEAPON):
		return
	var victim := await _target()
	var rec := CombatRecorder.attach(victim)
	var blast_reports := _count_reports(victim)
	var parts := {}
	victim.component_damaged.connect(func(part, _c, _hp, _max): parts[part] = true)
	var at: Vector2 = victim.global_position + Vector2(-120, 0)
	var args: Dictionary = shots[0][0].duplicate()
	var from: Vector2 = at + Vector2(-800, 0)
	args["pos"] = from
	args["target_pos"] = at
	args["indirect"] = true
	args["dir"] = from.direction_to(at)
	args["align_dir"] = args.dir
	var shell = ProjectileManager.create(gunner, args, shots[0][1]).node
	shell.armor_pen = 6
	shell.muzzle_speed = 400
	_arena.add_child(shell)
	await _wait_gone(shell, 600)
	check(parts.size() >= 1, "(the blast damaged %d part(s))" % parts.size())
	check_eq(blast_reports[0], 1, "the blast is reported once")
	check(victim.last_damage_source is Dictionary and victim.last_damage_source.get("body") == gunner
			and victim.last_damage_source.get("from") is Vector2 and victim.last_damage_source.from.distance_to(from) < 1.0,
			"as the gunner's, from where it fired")
	var component_hits: int = rec.hits.size()
	check(component_hits >= 1, "the combat log has the blast's hits (%d)" % component_hits)


func _test_laser() -> void:
	var design := PlayerProgress.DEFAULT_MECHA.duplicate()
	design["shoulder_weapon_left"] = LASER
	for core_id in PartManager.get_parts("core"):
		if PartManager.get_part("core", core_id).has_left_shoulder:
			design["core"] = core_id
			break
	var shooter := _mecha(Vector2(-3000, 3000), design)
	shooter.global_rotation = 0.0
	var beams := []
	shooter.create_projectile.connect(func(m, args, weapon):
		var data = ProjectileManager.create(m, args, weapon)
		beams.append(data.node)
		_arena.add_child(data.node))
	var o := shooter.global_position
	var near := _mecha(o + Vector2(0, -600))
	var far := _mecha(o + Vector2(0, -1400))
	await get_tree().physics_frame
	var counts := {}
	for m in [shooter, near, far]:
		counts[m] = _count_reports(m)
	check_eq(shooter.fire_at_point("shoulder_weapon_left", o + Vector2(0, -1000)), "", "(the laser fires)")
	check(await wait_until(func(): return not beams.is_empty() and beams.all(func(b): return not is_instance_valid(b)), 3.0),
			"(the beam swept and went out)")
	check_eq(counts[near][0], 1, "the near mecha: reported once")
	check_eq(counts[far][0], 1, "the far mecha: reported once")
	check_eq(counts[shooter][0], 0, "the firer: never")
	check(near.last_damage_source is Dictionary and near.last_damage_source.get("body") == shooter
			and near.last_damage_source.get("from") is Vector2, "as the firer's, from its muzzle")


func _test_cockpit_kill() -> void:
	var shooter := _mecha(Vector2(0, -90000))
	var target := await _target()
	_soft(target)
	target.enter_flagged_state()
	target.flag_grace = 0.0
	# Only the cockpit left to hit, wherever the round lands.
	for part in target.components:
		for comp_name in target.components[part]:
			if comp_name != "cockpit":
				target.components[part][comp_name].disabled = true
	var reports := _count_reports(target)
	for i in SHOTS:
		if target.is_dead:
			break
		var shot := _fire(ROUND, shooter, Vector2(-1000.0, target.global_position.y), Vector2.RIGHT)
		shot.armor_pen = 10
		await _wait_gone(shot)
	if not check(target.is_dead, "(a round got through to the cockpit)"):
		return
	var source = target.last_damage_source
	check(source is Dictionary and source.get("body") == shooter, "the kill is the shooter's")
	check_eq(target.last_damage_weapon, ROUND_ID, "with its weapon")
	var after: int = reports[0]
	var p := _fire(ROUND, shooter, Vector2(-1000.0, target.global_position.y), Vector2.RIGHT)
	await _wait_gone(p)
	check_eq(reports[0], after, "a round on the dead mecha isn't reported")


# ---- Creatures, melee and the distant tier ----

func _creature(pos: Vector2) -> Entity:
	var stalker: Entity = STALKER.instantiate()
	stalker.position = pos
	_arena.add_child(stalker)
	stalker.setup(_arena)
	stalker.set_pause(true)
	return stalker


# An NPC that thinks for itself, held still.
func _npc(pos: Vector2) -> Mecha:
	var npc = ENEMY.instantiate()
	npc.mech_inventory = Inventory.new()
	npc.position = pos
	_arena.add_child(npc)
	npc.setup(_arena, PlayerProgress.DEFAULT_MECHA.duplicate(), "Hit report test")
	npc.global_rotation = 0.0
	npc.set_scripted(false)
	npc.paused = true
	_arena.mechas.append(npc)
	return npc


func _test_creature() -> void:
	var target := await _target()
	_soft(target)
	var rec := CombatRecorder.attach(target)
	var stalker := _creature(target.global_position + Vector2(-150, 0))
	await get_tree().physics_frame
	var reports := _count_reports(target)
	var damaged := [0]
	target.component_damaged.connect(func(_p, _c, _hp, _max): damaged[0] += 1)

	# A bite through the armour (pen 10 into level 1).
	EntityAttack.hit_mecha(stalker, target, 1, 10)
	check_eq(damaged[0], 1, "(the bite got through)")
	check_eq(reports[0], 1, "a bite is reported once")
	check_eq(rec.hits.size(), 1, "with one combat log entry")
	var source = target.last_damage_source
	check(source is Dictionary and source.get("body") == stalker and source.get("from") is Vector2
			and source.from.distance_to(stalker.global_position) < 1.0, "as the creature's, from where it is")
	check_eq(target.last_damage_weapon, str(stalker.mecha_name), "named by the creature")

	# A whip on what is bolted outside, a hit with no damage (a Coyote's
	# bite), a harpoon's drain: one report each.
	EntityAttack.hit_external(stalker, target, 1)
	check_eq(reports[0], 2, "a whip is reported once")
	EntityAttack.struck(stalker, target, target.global_position, Vector2.RIGHT)
	check_eq(reports[0], 3, "a hit that damages nothing is reported once")
	EntityAttack.hit_through(stalker, target, 1)
	check_eq(reports[0], 4, "a drain is reported once")
	check_eq(rec.hits.size(), 4, "one combat log entry each")
	var local: LocalPilots = _arena.local_pilots
	check(not local.struck_first(stalker, target), "Local notes no creature (it isn't a pilot)")

	# A raised shield stopping the bite: no hit on the hull.
	var shielded := await _target()
	shielded.shield_up()
	shielded.shield_strength = 10.0
	var biter := _creature(shielded.global_position + Vector2(-400, 0))
	await get_tree().physics_frame
	var shield_reports := _count_reports(shielded)
	EntityAttack.hit_mecha(biter, shielded, 1, 0)
	check(shielded._hit_facing.is_empty(), "(the shield took it)")
	check_eq(shield_reports[0], 0, "a bite the shield stops isn't reported")


func _test_melee() -> void:
	var target := await _target()
	var rec := CombatRecorder.attach(target)
	var vex := _mecha(target.global_position + Vector2(-150, 0))
	var weapon = vex.build.arm_weapon_left
	await get_tree().physics_frame
	var reports := _count_reports(target)
	target.add_lingering_hitbox({"data": weapon, "origin": vex, "id": 1, "priority": 0, "dur": 0.5,
			"damage_mul": 1.0, "knockback_mul": 0.0})
	target.process_hitboxes(0.0)
	check_eq(reports[0], 1, "a melee hit is reported once")
	check_eq(rec.hits.size(), 1, "with one combat log entry")
	check(target.last_damage_source is Dictionary and target.last_damage_source.get("body") == vex, "as the attacker's")


func _test_distant_burst() -> void:
	var shooter := _npc(Vector2(-6000, 90000))
	var target := _npc(Vector2(-6000, 90800))
	await get_tree().physics_frame
	var local: LocalPilots = _arena.local_pilots
	var noted := []
	local.attack_noted.connect(func(a, v): noted.append([a, v]))
	var reports := _count_reports(target)
	var weapon = shooter.build.arm_weapon_left
	var round_info: Array = shooter._rough_round("arm_weapon_left")
	# Twenty rounds at point blank: some land on the hull, and none gets
	# through armour this thick (a broken core shell would start the Flag's
	# grace window, in which nothing is reported).
	_soft(target, 10)
	shooter._rough_hits(target, 20, round_info[0], int(round_info[1]), weapon, 0.0, 1000.0)
	check(not target._hit_facing.is_empty(), "(rounds reached the armour)")
	check_eq(reports[0], 1, "the burst is reported once")
	check(noted.size() == 1 and noted[0][0] == shooter and noted[0][1] == target, "Local hears of the attack (witnesses)")
	check(local.struck_first(shooter, target), "the shooter struck first")
	check(is_same(target.most_recent_attacker, shooter), "the target turns to its shooter")
	var source = target.last_damage_source
	check(source is Dictionary and source.get("body") == shooter and source.get("from") is Vector2
			and source.from.distance_to(shooter.global_position) < 1.0, "the shooter's hit, from where it was")
	check_eq(target.last_damage_weapon, str(weapon.part_id), "with its weapon")


func _test_distant_miss() -> void:
	var shooter := _npc(Vector2(-6000, 95000))
	var target := _npc(Vector2(-6000, 95800))
	await get_tree().physics_frame
	var reports := _count_reports(target)
	var round_info: Array = shooter._rough_round("arm_weapon_left")
	shooter._rough_hits(target, 0, round_info[0], int(round_info[1]), shooter.build.arm_weapon_left, 0.0, 1000.0)
	check_eq(reports[0], 0, "nothing landed: no report")
	check(is_same(target.most_recent_attacker, shooter), "but the target hears the shot and turns to it")
	check(not _arena.local_pilots.struck_first(shooter, target), "and Local notes no attack")
