extends Node2D

enum TYPE {INSTANT, REGULAR, COMPLEX}

## The small hit a round with no impact fuse makes as it breaks up against a
## wall or a vehicle (_break_up).
const WALL_IMPACT := preload("res://game/weapons/BallisticImpactMini.tscn")

var LightEffect
var Collision
var thrusters_on = false

signal bullet_impact
signal create_projectile
signal create_trail

#ITEM ATTRIBUTES
@export var part_name : String
@export var manufacturer_name : String
@export var manufacturer_name_short : String
@export var tagline : String
@export var tags :Array[String] = ["arm_weapon"]
@export var price := 0.0
@export var weight := 1.0
@export var description : String
@export var image : Texture2D
@export var item_size := [3,2]

#PROJECTILE ATTRIBUTES
@export var type : TYPE
@export var projectile_size := 1.0
@export var projectile_size_scaling := 0.0
@export var projectile_size_scaling_var := 0.0
@export var bullet_drag := 1.0
@export var bullet_drag_var := 0.0
@export var muzzle_min_speed := 0.0
@export var is_overtime := false
@export var decal_type:= "bullet_hole"
@export var texture_variations = []
@export var light_energy:= 0.5
@export var muzzle_speed:= 400
@export var life_time = -1.0
@export var life_time_var = 0.0
## How far (px) a round flies before it is removed, when it meets nothing.
@export var max_flight_distance := 20000.0
@export var random_rotation := false
@export var release_aligned := true
@export var momentum_corrected := false
@export var inherit_velocity := false

@export var impact_effect : PackedScene
@export var impact_size := 1.0
@export var hitstop := false
@export var trail : PackedScene

#---TRAILS AND IMPACTS---#
@export var smoke_density = 500
@export var smoke_lifetime = 10.0

#---DAMAGE---#
@export var base_damage := 1
@export var armor_pen := 1
@export var shield_mult := 1.0
@export var dropoff_modifier := 0.8 
@export var heat_damage := 10.0
@export var status_damage := 0.0
@export var status_type : String
@export var impact_force := 0.0

#----COMPLEX PROJECTILE BEHAVIOURS----#

#---PROPULSION---#
@export var stages := 1
@export var stage_max_speed :Array[int] = [0]
@export var stage_min_speed :Array[int] = [0]
@export var stage_acceleration :Array[float] = [0]
@export var stage_deceleration :Array[float] = [0]
@export var stage_thrust_delay :Array[float] = [0.0]
@export var stage_turn_rate :Array[float] = [0.0]
@export var stage_wiggle_amount :Array[float] = [0.0]
@export var stage_wiggle_freq :Array[float] = [0.0]
@export var stage_wiggle_err :Array[float] = [0.0]
@export var stage_seeker_type :Array[String] = ["IR"]
@export var stage_seeker_delay :Array[float] = [0.0]
@export var stage_seeker_angle :Array[float] = [0.0]

#---FUSE---#
@export var fuse_arm_time := 0.0
@export var fuse_timer := 3.0
@export var fuse_proximity_distance := 0.0
@export var fuse_detection_type : String
@export var fuse_angle := 360.0
@export var fuse_is_contact_enabled := true

#---PAYLOAD---#
@export var payload_explosion : Resource
@export var payload_explosion_damage := 0.0
@export var payload_explosion_shield_mult := 1.0
@export var payload_explosion_heat_damage := 0.0
@export var payload_explosion_status_damage := 0.0
@export var payload_explosion_status_type : String
@export var payload_explosion_force := 0.0
@export var payload_explosion_radius := 0.0
@export var payload_explosion_angle := 360.0
@export var payload_explosion_hitstop := false
@export var payload_subprojectile : PackedScene
@export var payload_subprojectile_count := 0
@export var payload_subprojectile_spread := 0.0
@export var payload_subprojectile_rate := 0.0
## A scene left where the round goes off (a smoke canister's cloud), put
## beside the round. Not on a roof burst.
@export var payload_spawn : PackedScene

#---INDIRECT FLIGHT---#
# A round fired by a designator weapon carries its landing point
# (args.target_pos). An indirect round (args.indirect) flies straight to it
# at muzzle_speed, over walls, vehicles and mechas, with no fuses running;
# the sprite grows by up to arc_height (x its size) mid-flight to show the
# arc. Where it comes down on a building it bursts on the roof and hurts
# nothing; elsewhere an impact-fused round goes off and any other round
# stays where it landed with its timer and proximity fuses starting. A
# direct round with a landing point flies as usual and goes off there if it
# hasn't hit anything first.
@export var arc_height := 0.6
## Airborne speed (px/s) of an indirect round; 0 uses muzzle_speed.
@export var indirect_speed := 0.0
#
# A round with a blast-free payload of submunitions (a cluster missile)
# fired by a designator spreads them over its target: each submunition drops
# indirect onto a random point within args.cluster_radius of the round's
# landing point and goes off where it lands (args.burst_on_landing), even
# if the round released them early (its timer fuse) or was stopped by a
# wall. A roof burst releases nothing.

var args
var original_mecha_info
var part_id	
var seeker_target
var dying
var lifetime = 0.0
var wiggle_lifetime = 0.0
var wiggle_error_lifetime = 0.0
var speed = 0.0
var dir
var mech_hit
var shield_hit
var final_damage = 0.0
var distance = 0.0
var acceleration = 0.0
var deceleration = 0.0
var max_speed = 0.0
var min_speed = 0.0
var wiggle_amount = 0.0
var wiggle_freq = 0.0
var wiggle_err = 0.0
var cur_wiggle_err = 0.0
var seeker_angle = 0.0
var seeker_type : String
var turn_rate = 0.0
var is_seeking = false
var target_dir : Vector2
var true_dir : Vector2
var inherited_velocity : Vector2
var velocity : Vector2
var payload_expended = false
var explosion_targets = []
var fuse_waiting = false
var has_impacted = false
var is_trail_created = false
# Stopped where it is: an impact-fused round going off against a wall or a
# vehicle, a designator's cluster round releasing its submunitions there, or
# an indirect round that landed with its timer and proximity fuses running.
var cover_stopped = false
# Landing point from the designator (null without one), where the flight
# started and how far it is.
var target_pos = null
var flight_start := Vector2.ZERO
var flight_distance := 0.0
var flight_travelled := 0.0
var is_airborne := false
var roof_burst := false
var cluster_radius := 0.0
var burst_on_landing := false
# Where the round was before this frame's move: where a contact hit came from
# (Mecha.shield_check).
var _last_position := Vector2.ZERO

func _ready():
	LightEffect = get_node("Sprite2D/LightEffect")
	Collision = get_node("CollisionShape2D")
	# The blast reaches devices (wards, drones) too, on their own layer.
	var blast := get_node_or_null("Explosion") as Area2D
	if blast != null:
		blast.set_collision_mask_value(Device.DEVICE_LAYER, true)

# Main physics loop - handles movement, guidance, and collision detection
func _physics_process(dt):
	if not is_trail_created:
		instance_trail()
		is_trail_created = true

	if dying:
		return
	_last_position = position

	if cover_stopped:
		lifetime += dt
		_check_fuses()
		return

	if is_airborne:
		_fly_indirect(dt)
		return

	# Update propulsion (thrust, acceleration) and guidance (homing)
	propulsion(dt)
	guidance(dt)
	lifetime += dt
	wiggle_lifetime += dt
	
	# Update wiggle error for evasive movement
	if wiggle_error_lifetime < 1/wiggle_freq:
		wiggle_error_lifetime += dt
	else:
		wiggle_error_lifetime = 0
		cur_wiggle_err = randf_range(-wiggle_amount * wiggle_err,wiggle_amount * wiggle_err)
	
	# Building walls and vehicles (see MapSenses). These rounds don't go
	# through walls: each one ends at the first wall it hits, or at a vehicle
	# that stops it. An impact-fused round goes off there. A designator's
	# cluster round (a landing point and a cluster radius) releases its
	# submunitions there, which still drop onto its circle. Any other round
	# breaks up against it (WALL_IMPACT) and releases nothing.
	var cover := MapSenses.trace_shot(get_world_2d(), position, position + (velocity*dt), armor_pen, true, true)
	if cover.stop != null:
		position = cover.stop - dir * 4.0
		speed = 0
		velocity = Vector2.ZERO
		if fuse_is_contact_enabled or (cluster_radius > 0.0 and target_pos != null and payload_subprojectile):
			cover_stopped = true
			payload()
		else:
			_break_up()
		return

	# Raycast movement - ONLY checks terrain, NOT mechas, building walls or
	# vehicles. Mechas are handled by body_shape_entered for homing to work
	var space_state = get_world_2d().direct_space_state
	var query = PhysicsRayQueryParameters2D.create(position, position + (velocity*dt), MapSenses.SHOT_MASK)
	query.exclude = [self]
	var result = space_state.intersect_ray(query)
	
	if result and result.collider:
		var is_mecha = result.collider.is_in_group("mecha")
		
		# For mechas: ALWAYS just move through, let body_shape_entered handle collision
		# This allows homing to work properly
		if is_mecha:
			position += velocity*dt
		else:
			# Hit terrain/wall (or an Entity) - stop and die
			position = result.position
			speed = 0
			hit_entity(result.collider)
			end_on_hit(result.collider)
			return
	else:
		position += velocity*dt
	
	# Update projectile state
	distance += speed*dt
	# A round that met nothing doesn't fly on for ever.
	if distance >= max_flight_distance:
		queue_free()
		return
	rotation_degrees = rad_to_deg(dir.angle()) + 90
	
	# Apply wiggle movement if configured
	if wiggle_amount > 0.0 and wiggle_freq > 0.0:
		dir = true_dir.rotated((cos(2*PI*wiggle_lifetime*wiggle_freq) * deg_to_rad(wiggle_amount)))
	else:
		dir = true_dir
		
	final_damage = base_damage * (pow(dropoff_modifier, distance/1000))
	if target_pos != null and position.distance_squared_to(flight_start) >= flight_distance * flight_distance:
		position = target_pos
		payload()
		return
	_check_fuses()


# Airborne: straight at the landing point, or with a seeker target (a locked
# VLS missile) at wherever that target is now.
func _fly_indirect(dt: float) -> void:
	if is_instance_valid(seeker_target) and seeker_target is Node2D:
		target_pos = seeker_target.global_position
	var to_target: Vector2 = target_pos - position
	var step := maxf(indirect_speed if indirect_speed > 0.0 else float(muzzle_speed), 1.0) * dt
	if to_target.length() <= step:
		_land()
		return
	dir = to_target.normalized()
	position += dir * step
	flight_travelled += step
	var t := flight_travelled / (flight_travelled + to_target.length() - step)
	change_scaling(projectile_size * (1.0 + arc_height * sin(PI * t)))
	if release_aligned:
		rotation_degrees = rad_to_deg(dir.angle()) + 90


func _land() -> void:
	is_airborne = false
	change_scaling(projectile_size)
	position = target_pos
	if MapSenses.building_key_at(self, global_position) != "":
		roof_burst = true
		payload()
	elif fuse_is_contact_enabled or burst_on_landing:
		payload()
	else:
		speed = 0
		velocity = Vector2.ZERO
		cover_stopped = true
		var fuse_area := get_node_or_null("Fuse") as Area2D
		fuse_waiting = fuse_area != null and fuse_area.has_overlapping_bodies()


func _check_fuses():
	# Check for timed fuse trigger
	if lifetime > fuse_timer and fuse_timer > 0.0:
		payload()
	
	# Check for proximity fuse trigger
	if fuse_waiting == true:
		var in_range_targets = $Fuse.get_overlapping_bodies()
		for body in in_range_targets:
			if not is_fuse_target(body):
				in_range_targets.erase(body)
			else:
				fuse(null, body, null, null)

# Initialize projectile with data from weapon
func setup(mecha, _args, _weapon):
	if random_rotation:
		$Image.rotation_degrees = randf_range(0,360)
	args = _args
	position = args.pos
	dir = args.dir.normalized()
	true_dir = args.dir.normalized()
	if release_aligned:
		rotation_degrees = rad_to_deg(dir.angle()) + 90
	else:
		rotation_degrees = rad_to_deg(args.align_dir.angle()) + 90
	seeker_target = args.seeker_target
	speed = muzzle_speed
	if inherit_velocity:
		inherited_velocity = args.inherited_velocity
	# "from": where it was fired from, which a shot wedge points back to
	# (Mecha.note_round_from).
	original_mecha_info = {
		"body": mecha,
		"name": mecha.mecha_name,
		"from": args.pos,
	}
	change_scaling(projectile_size)
	$Sprite2D/LightEffect.modulate.a = light_energy
	
	part_id = _weapon
	min_speed = muzzle_min_speed
	wiggle_lifetime += randf()
	
	# Set up fuse collision area
	if get_node_or_null("Fuse/FuseSensor"):
		var fuse_radius = CircleShape2D.new()
		fuse_radius.radius = fuse_proximity_distance
		$Fuse/FuseSensor.shape = fuse_radius
		
	# Set up explosion area
	if get_node_or_null("Explosion/ExplosionSensor"):
		var explosion_radius = CircleShape2D.new()
		explosion_radius.radius = payload_explosion_radius
		$Explosion/ExplosionSensor.shape = explosion_radius

	flight_start = position
	_last_position = position
	cluster_radius = float(args.get("cluster_radius", 0.0))
	burst_on_landing = bool(args.get("burst_on_landing", false))
	if args.get("target_pos") != null:
		target_pos = args.target_pos
		flight_distance = position.distance_to(target_pos)
		if args.get("indirect", false):
			is_airborne = true
			if flight_distance > 0.0:
				dir = position.direction_to(target_pos)
				true_dir = dir

	instance_trail()

# Physics collision handler - handles direct mecha hits when fuse_is_contact_enabled
# Uses Godot's physics system, allowing homing to work
func _on_Projectile_body_shape_entered(_body_id, body, body_shape_id, _local_shape):
	if is_airborne:
		return
	if body.is_in_group("mecha"):
		# Ignore chassis hits and non-contact projectiles
		if body.is_shape_id_chassis(body_shape_id) or not fuse_is_contact_enabled:
			return
		
		if original_mecha_info and original_mecha_info.has("body") and body != original_mecha_info.body:
			# Handle shield parry - reflects projectile
			if body.is_parrying and not is_overtime:
				dir = -dir
				rotation_degrees = rad_to_deg(dir.angle()) + 90
				original_mecha_info.body = body
				original_mecha_info.name = body.mecha_name
				original_mecha_info.from = global_position
				shield_hit = true
				return

			# A raised shield met from outside takes the direct hit
			# (Mecha.shield_check, a deflect or an impact): the round stops at
			# the bubble and goes off there as it would on the hull; nothing
			# reaches the armour. Touching the bubble of a shield that doesn't
			# stop it (from inside, or going down) does nothing.
			if not has_impacted and body.shield_blocks(_last_position):
				body.shield_check(_last_position, armor_pen, base_damage)
				position = body.shield_entry_point(_last_position, position)
				shield_hit = true
				emit_signal("bullet_impact", self, impact_effect, false, body)
				has_impacted = true
				mech_hit = true
			elif body.get_part_name_from_shape(body_shape_id) == "shield":
				return

			# NEW ARMOR SYSTEM - only process if not already impacted
			if not has_impacted:
				# Get collision point from shape intersection
				var shape = body.get_shape_from_id(body_shape_id)
				var shape_polygon
				# In the shape's own space: global_transform places it.
				if shape is CollisionShape2D:
					shape_polygon = ProjectileManager.generate_circle_polygon(shape.shape.radius, Vector2.ZERO)
				else:
					shape_polygon = shape.polygon
				var points = ProjectileManager.get_intersection_points(Collision.polygon, Collision.global_transform,\
																		shape_polygon, shape.global_transform)
				# Where the round went in: of the points where its outline
				# crosses the part's, the one nearest where it came from.
				var collision_point = global_position
				var nearest := INF
				for point in points:
					var d: float = (point as Vector2).distance_squared_to(_last_position)
					if d < nearest:
						nearest = d
						collision_point = point
				
				# Find which part was hit using physics point query
				var space_state = get_world_2d().direct_space_state
				var query = PhysicsPointQueryParameters2D.new()
				query.position = collision_point
				query.collide_with_bodies = true
				query.collision_mask = self.collision_mask
				
				var results = space_state.intersect_point(query, 10)
				var priority_order = ["head", "left_shoulder", "right_shoulder", "chassis", "core"]
				var best_part = "core"
				var best_priority = 999
				
				# Select highest priority part (head > shoulders > chassis > core)
				for result in results:
					if result.collider == body:
						var hit_name = body.get_part_name_from_shape(result.shape)
						var priority = priority_order.find(hit_name)
						if priority != -1 and priority < best_priority:
							best_priority = priority
							best_part = hit_name
				
				# Run armor check - ComplexProjectiles never deflect
				var pen_result = body.armor_check(
					best_part,
					collision_point,
					dir,
					armor_pen,
					base_damage
				)
				
				# Record attribution before damage: a cockpit kill inside
				# damage_component() calls die(), which reads last_damage_source.
				if pen_result.penetrated:
					body.last_damage_source = original_mecha_info
					body.last_damage_weapon = part_id

				# Damage component if penetrated and a component was selected
				if pen_result.penetrated and pen_result.component_name != "":
					body.damage_component(pen_result.part_name, pen_result.component_name, base_damage, dir)
				
				# Always add visual decal and impact effect
				body.add_decal(body_shape_id, collision_point, decal_type, Vector2(40, 40))
				emit_signal("bullet_impact", self, impact_effect, false, body)
				_report_hit(body)
				
				# Apply knockback
				if not is_overtime and impact_force > 0.0:
					body.knockback(impact_force, dir, true)
				
				has_impacted = true
				mech_hit = true
	
	# Die if hit non-mecha or overtime hit on different mecha
	if not body.is_in_group("mecha") or\
	(not is_overtime and original_mecha_info and body != original_mecha_info.body):
		if not body.is_in_group("mecha"):
			mech_hit = false
			hit_entity(body)
		end_on_hit(body)


# A direct hit or a blast that reached the hull is a hit the mecha hears of
# (Mecha.register_hit), after its damage, as a melee hit is. Its pips'
# pressure is counted by damage_component, so none here. A copy, so the
# mecha's record isn't changed by what happens to the round after.
func _report_hit(body) -> void:
	body.register_hit(original_mecha_info.duplicate(), 0.0, str(part_id) if part_id != null else "")


# Entities (creatures) have no armour parts: a direct hit is one hit, armour
# pen against their armour rating. Only for contact-fused rounds, like mecha
# hits; anything that isn't an Entity or a device (Device) is ignored.
func hit_entity(body) -> void:
	if has_impacted or dying or not fuse_is_contact_enabled:
		return
	if not is_instance_valid(body) or not (body.is_in_group("entity") or body.is_in_group("device")):
		return
	has_impacted = true
	mech_hit = true
	body.take_hit(base_damage, armor_pen, dir, original_mecha_info, impact_force, false, global_position)


# What sets off a proximity fuse and takes blast damage: mechas and Entities.
func is_fuse_target(body) -> bool:
	return body.is_in_group("mecha") or body.is_in_group("entity")


# What a blast hurts: fuse targets, and devices (wards, drones), which don't
# set fuses off.
func is_blast_target(body) -> bool:
	return is_fuse_target(body) or body.is_in_group("device")

func get_image():
	if texture_variations.is_empty() or randf() > 1.0/float(texture_variations.size() + 1):
		return $Image.texture
	else:
		texture_variations.shuffle()
		return texture_variations.front()

func get_collision():
	return $CollisionShape3D.polygon

# A round stopped by something it hit. A designator round with a blast goes
# off there (it acts where it hits, not at its landing point); any other
# round just ends, its direct hit already done.
func end_on_hit(body) -> void:
	if target_pos != null and (payload_explosion_radius > 0.0 or payload_subprojectile):
		payload()
	else:
		die(body)


func die(body):
	if dying:
		return
	dying = true
	if not is_overtime:
		emit_signal("bullet_impact", self, impact_effect, true, body)
	queue_free()


# Against a wall or a vehicle with no impact fuse: a small hit and nothing
# more, no payload and no blast.
func _break_up() -> void:
	if dying:
		return
	dying = true
	payload_expended = true
	emit_signal("bullet_impact", self, WALL_IMPACT, true, null)
	queue_free()

func change_scaling(sc):
	var vec = Vector2(sc,sc)
	$Sprite2D.scale = vec
	$CollisionShape2D.scale = vec

# Get current propulsion stage based on lifetime and stage delays
func get_propulsion_stage():
	var cur_stage = 0
	var total_delay = 0
	for idx in stages:
		total_delay += stage_thrust_delay[cur_stage]
		if lifetime < total_delay:
			break
		cur_stage += 1
	return cur_stage

# Get propulsion variable for current stage (max_speed, acceleration, etc.)
func get_propulsion_var(var_name, stage):
	var var_data = get("stage_"+var_name)
	if var_data.size() >= stage:
		return var_data[stage - 1]
	return var_data.back()

# Handle thrust, acceleration, and velocity
func propulsion(dt):
	var cur_stage = get_propulsion_stage()
	if cur_stage > 0:
		# Multi-stage propulsion active
		velocity = (speed + inherited_velocity.length()) * dir 
		acceleration = get_propulsion_var("acceleration", cur_stage)
		deceleration = get_propulsion_var("deceleration", cur_stage)
		max_speed = get_propulsion_var("max_speed", cur_stage)
		min_speed = get_propulsion_var("min_speed", cur_stage)
		wiggle_amount = get_propulsion_var("wiggle_amount", cur_stage)
		wiggle_freq = get_propulsion_var("wiggle_freq", cur_stage)
		wiggle_amount += cur_wiggle_err
		wiggle_err = get_propulsion_var("wiggle_err", cur_stage)
		
		# Correct momentum on first stage activation
		if not momentum_corrected:
			true_dir = args.align_dir
			momentum_corrected = true
		release_aligned = true
		
		# Apply acceleration or deceleration
		if thrusters_on:
			speed += acceleration*dt
		else:
			speed -= deceleration*dt
			
		# Clamp to speed limits
		if speed > max_speed:
			speed = max_speed
		elif speed < min_speed:
			speed = min_speed
	elif cur_stage == 0:
		# No stages active - simple ballistic flight with drag
		speed = max(speed - (bullet_drag + randf_range(-bullet_drag_var, bullet_drag_var)) * dt, muzzle_min_speed)
		velocity = (speed * true_dir) + inherited_velocity

# Handle homing/seeking behavior
func guidance(dt):
	var cur_stage = get_propulsion_stage()
	
	# Update sprite/collision rotation
	if release_aligned:
		$Sprite2D.global_rotation_degrees = rad_to_deg(dir.angle()) + 90
		$CollisionShape2D.global_rotation_degrees = rad_to_deg(dir.angle()) + 90
	else:
		$Sprite2D.global_rotation_degrees = rad_to_deg(args.align_dir.angle()) + 90
		$CollisionShape2D.global_rotation_degrees = rad_to_deg(args.align_dir.angle()) + 90
		
	# Get guidance parameters for current stage
	if cur_stage > 0:
		seeker_type = get_propulsion_var("seeker_type", cur_stage)
		seeker_angle = get_propulsion_var("seeker_angle", cur_stage)
		turn_rate = get_propulsion_var("turn_rate", cur_stage)
	
	# Determine if we can see the target based on seeker type
	match seeker_type:
		"IR":  # Infrared - tracks heat signature
			rotation_degrees = rad_to_deg(dir.angle()) + 90
			if seeker_target and is_instance_valid(seeker_target):
				is_seeking = true
				# Can only track if target is hot enough (>10% heat)
				if seeker_target.internal_temp / seeker_target.overheat_temp > 0.1:
					is_seeking = true
				else:
					is_seeking = false
		"RCS":  # Radar cross-section
			rotation_degrees = rad_to_deg(dir.angle()) + 90
			if seeker_target and is_instance_valid(seeker_target):
				pass
		"Laser":  # Laser guidance
			rotation_degrees = rad_to_deg(dir.angle()) + 90
			if seeker_target and is_instance_valid(seeker_target):
				pass
		_:
			is_seeking = false
	
	# Apply homing if we have a valid target
	if is_seeking and seeker_target and is_instance_valid(seeker_target):
		target_dir = seeker_target.position - position
		var turn_angle = true_dir.angle_to(target_dir)
		
		# Only home if target is within seeker cone
		if abs(turn_angle) < deg_to_rad(seeker_angle):
			var current_turn = deg_to_rad(turn_rate) * sign(turn_angle) * dt
			true_dir = true_dir.rotated(current_turn)
			
		# Enable thrust when locked on target
		if abs(turn_angle) < deg_to_rad(10) and is_instance_valid(seeker_target):
			thrusters_on = true
		elif not is_instance_valid(seeker_target) or seeker_target == null:
			thrusters_on = true
		else:
			thrusters_on = false

# Proximity fuse - triggers when enemy enters detection radius
func fuse(_body_rid, body, _body_shape_index, _local_shape_index):
	if is_airborne:
		return
	if is_fuse_target(body) and fuse_proximity_distance > 0.0:
		# Wait for fuse to arm
		if lifetime < fuse_arm_time:
			fuse_waiting = true
			return
			
		var enemy_direction = body.position - position
		var detection_angle = dir.angle_to(enemy_direction)
		
		# Check if enemy is within detection cone
		if abs(detection_angle) < deg_to_rad(fuse_angle):
			# Raycast to ensure line of sight (vehicles don't block it)
			var space_state = get_world_2d().direct_space_state
			var query = PhysicsRayQueryParameters2D.create(position, body.position, MapSenses.SIGHT_MASK)
			query.exclude = [self]
			var result = space_state.intersect_ray(query)
			
			if result and result.collider and is_fuse_target(result.collider):
				# Check seeker requirements
				if fuse_detection_type == "IR":
					if result.collider.has_method("get_thermal_signature"):
						if result.collider.get_thermal_signature() > 0.1:
							payload()
							return
				elif fuse_detection_type == "RCS":
					payload()
					return
				elif fuse_detection_type == "Magnetic":
					payload()
					return

# Deploy payload - spawns subprojectiles and triggers explosion
func payload():
	if payload_expended:
		return
	else:
		payload_expended = true

	if payload_spawn and not roof_burst and get_parent():
		var spawned: Node = payload_spawn.instantiate()
		if spawned is Node2D:
			spawned.position = position
		get_parent().add_child(spawned)

	# Spawn subprojectiles (submunitions, cluster bomblets, etc.)
	if payload_subprojectile and payload_subprojectile_count > 0 and not roof_burst:
		for _i in range(payload_subprojectile_count):
			await get_tree().create_timer(max(payload_subprojectile_rate,0.01)).timeout
			var accuracy = deg_to_rad(randf_range(-payload_subprojectile_spread, payload_subprojectile_spread))
			var sub_args := {
				"projectile":payload_subprojectile,
				"pos": global_position,
				"pos_reference": null,
				"dir": dir.rotated(accuracy),
				"align_dir":dir,
				"seeker_target": seeker_target,
				"inherited_velocity": speed*dir,
				"node_reference": null,
				"bullet_spread_delay": 0,
				"muzzle_flash": null,
			}
			if cluster_radius > 0.0 and target_pos != null:
				var landing: Vector2 = target_pos + Vector2.RIGHT.rotated(randf() * TAU) * cluster_radius * sqrt(randf())
				sub_args["target_pos"] = landing
				sub_args["indirect"] = true
				sub_args["burst_on_landing"] = true
				sub_args["seeker_target"] = false
				sub_args["dir"] = global_position.direction_to(landing)
			emit_signal("create_projectile", original_mecha_info.body, sub_args, part_id)
	explosion()

# AOE explosion damage - can hit multiple parts on multiple mechas.
# Building walls block blasts: a target is reached only from inside the same
# building or when both are outside (MapSenses.building_key_at), and only
# with no wall on the line between (the SIGHT_MASK ray below). A roof burst
# reaches nothing. Every mecha in the blast is hurt, the firer included.
func explosion():
	var space_state = get_world_2d().direct_space_state
	var blast_key := "roof" if roof_burst else MapSenses.building_key_at(self, global_position)

	# Cars in the blast radius take blast damage (see VehicleField), and
	# market stalls in it break (StallField). Both are always outside.
	if payload_explosion_radius > 0.0 and blast_key == "":
		var vehicles := VehicleField.find(self)
		if vehicles:
			vehicles.damage_in_radius(global_position, payload_explosion_radius, VehicleField.BLAST_DAMAGE)
		StallField.blast_at(global_position, payload_explosion_radius)

	# Process each mecha in explosion radius
	for body in explosion_targets.duplicate():
		if not is_instance_valid(body):
			continue  # destroyed before the blast went off
		if MapSenses.building_key_at(self, body.global_position) != blast_key:
			continue
		var ray = body.position - position
		ray = ray.normalized()
		var explosion_angle = dir.angle_to(ray)
		
		# Check if mecha is within explosion cone
		if abs(explosion_angle) < deg_to_rad(payload_explosion_angle):
			# Raycast to check line of sight (vehicles don't block it)
			var query = PhysicsRayQueryParameters2D.create(position, body.position, MapSenses.SIGHT_MASK)
			query.exclude = [self]
			var result = space_state.intersect_ray(query)
			# A blast inside the target's own shapes (a shell landing right on
			# it) has no line to check: the ray starts inside and misses it.
			if (not result or result.collider != body) and _blast_inside(body):
				result = {"collider": body, "position": position}

			# Entities and devices: one blast hit, no parts to spread it over,
			# marked as a blast's (is_aoe).
			if result and result.collider and (result.collider.is_in_group("entity") or result.collider.is_in_group("device")):
				result.collider.take_hit(base_damage, armor_pen, ray, original_mecha_info, payload_explosion_force,
						true, global_position)
				continue

			if result and result.collider and result.collider.is_in_group("mecha"):
				var hit_mecha = result.collider
				var explosion_center = result.position
				
				# Find all parts within explosion radius using area query
				var parts_hit = get_explosion_parts(hit_mecha, explosion_center, payload_explosion_radius)
				
				# Record attribution before damage: a cockpit kill inside
				# damage_component() calls die(), which reads last_damage_source.
				hit_mecha.last_damage_source = original_mecha_info
				hit_mecha.last_damage_weapon = part_id

				# A blast from outside a raised shield meets it instead of the
				# armour, one hit for each part it reaches (at least one: it
				# reached the bubble), so blasts and submunitions strip it fast.
				var shielded: bool = hit_mecha.shield_check(position, armor_pen, base_damage,
						maxi(parts_hit.size(), 1)) != ""
				var armour_parts: Array = [] if shielded else parts_hit

				# Run armor check for EACH part hit by explosion
				# Explosions can damage multiple parts simultaneously
				for hit_name in armour_parts:
					var pen_result = hit_mecha.armor_check(
						hit_name,
						explosion_center,
						ray,
						armor_pen,
						base_damage,
						true
					)
					
					# Damage component if penetrated and one was selected
					if pen_result.penetrated and pen_result.component_name != "":
						hit_mecha.damage_component(pen_result.part_name, pen_result.component_name, base_damage, ray)
				# One hit for the blast, however many parts it reached.
				if not armour_parts.is_empty():
					_report_hit(hit_mecha)
				
				# Apply knockback
				hit_mecha.knockback(payload_explosion_force, ray, true)
	die(false)

# Whether the blast point is inside one of `body`'s shapes.
func _blast_inside(body) -> bool:
	var query := PhysicsPointQueryParameters2D.new()
	query.position = global_position
	query.collide_with_bodies = true
	query.collision_mask = self.collision_mask
	for hit in get_world_2d().direct_space_state.intersect_point(query, 16):
		if hit.collider == body:
			return true
	return false

# Find all mech parts within explosion radius using physics area query
func get_explosion_parts(mecha, explosion_center: Vector2, explosion_radius: float) -> Array:
	var parts_hit = []
	
	var space_state = get_world_2d().direct_space_state
	var query = PhysicsShapeQueryParameters2D.new()
	
	# Create circular query area
	var circle = CircleShape2D.new()
	circle.radius = explosion_radius
	query.shape = circle
	query.transform = Transform2D(0, explosion_center)
	query.collide_with_bodies = true
	query.collision_mask = self.collision_mask
	
	var results = space_state.intersect_shape(query, 10)
	
	var parts_found = {}  # Deduplicate parts
	
	# Collect unique parts
	for result in results:
		if result.collider == mecha:
			var hit_name = mecha.get_part_name_from_shape(result.shape)
			# The shield's bubble isn't an armour part (explosion's
			# shield_check handles a raised one)
			if hit_name == "shield":
				continue
			if not parts_found.has(hit_name):
				parts_found[hit_name] = true
				parts_hit.append(hit_name)

	return parts_hit

# Track mechas (and Entities, devices) entering explosion radius
func _on_explosion_body_entered(body):
	if not is_blast_target(body):
		return
	if not explosion_targets.has(body):
		explosion_targets.append(body)

# Track mechas leaving explosion radius
func _on_explosion_body_exited(body):
	if not is_blast_target(body):
		return
	if explosion_targets.has(body):
		explosion_targets.erase(body)

# Handle fuse area exit - disable proximity trigger if no targets remain
func _on_fuse_body_shape_exited(_body_rid, body, _body_shape_index, _local_shape_index):
	var in_range = $Fuse.get_overlapping_bodies()
	for i in in_range:
		if not is_fuse_target(i):
			in_range.erase(body)
	if in_range == []:
		fuse_waiting = false

func instance_trail():
	emit_signal("create_trail", self, trail)
