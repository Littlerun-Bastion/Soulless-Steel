class_name HubPilots
extends Node

## The other pilots in the hub: a few mechas that stroll from place to place
## and stop there for a while, so the hub is lived in. They are scripted
## (Enemy.set_scripted) for as long as they are here: they don't think, fight
## or speak, they shove nobody, and they aren't on Local.
##
## They walk between the map's StrollSpots (Marker2Ds, Map.get_stroll_spots),
## which keep clear of the facilities, the Hangar's lane and the exit. No two
## of them are ever headed for, or stopped at, the same one. A map with fewer
## than two spots gets no pilots.

## How many there are, and how many of them start at the spots nearest to
## where the pilot arrives. Placeholders.
const COUNT := 6
const NEAR_ARRIVAL := 2
## None starts within this distance (px) of the pilot.
const ARRIVAL_CLEARANCE := 1200.0
## The share of their throttle they walk at. At Mecha.QUIET_THROTTLE or under
## they make no sound that others hear.
const THROTTLE := 0.4
## How long (s) one stays at a spot, and how long at most before it first
## sets off. Placeholders.
const STAY_MIN := 5.0
const STAY_MAX := 20.0
const FIRST_STAY_MAX := 3.0
## One goes to one of this many spots, the nearest free ones.
const NEAREST_SPOTS := 4
## How near (px) a spot counts as there.
const ARRIVED := 200.0
## One that gets no further than STUCK_DISTANCE (px) in STUCK_TIME (s) gives
## up on where it was going and picks another spot.
const STUCK_TIME := 8.0
const STUCK_DISTANCE := 120.0

## The pilots' mechas.
var mechas: Array[Mecha] = []

var _hub = null
var _spots: PackedVector2Array = []
# By mecha: the spot it is at or going to, how long (s) it still stays there
# (0 while it walks), and where it was `since` s ago.
var _trips := {}


## Puts the pilots on `hub`'s map. The pilot must be on it already.
func start(hub) -> void:
	_hub = hub
	for spot in hub.get_node("Map").get_stroll_spots():
		_spots.append(spot.global_position)
	if _spots.size() < 2:
		return
	for spot in _starting_spots():
		var design: Dictionary = NPCManager.random_design_data()
		design["anonymous"] = false
		var mecha: Mecha = hub.add_enemy(design, "", _spots[spot], false)
		mecha.set_scripted(true)
		mecha.stroll_throttle = THROTTLE
		mecha.hides_debug_state = true
		mecha.global_rotation = randf() * TAU
		mechas.append(mecha)
		_trips[mecha] = {"spot": spot, "stay": randf_range(0.1, FIRST_STAY_MAX), "from": mecha.global_position, "since": 0.0}


## Whether a pilot is on its way somewhere (not stopped at a spot).
func is_walking(mecha) -> bool:
	return _trips.has(mecha) and _trips[mecha].stay <= 0.0


## The position of the spot a pilot is at or going to.
func get_destination(mecha) -> Vector2:
	return _spots[_trips[mecha].spot]


func _physics_process(dt: float) -> void:
	if mechas.is_empty():
		return
	# Without the route grid they would walk straight into the buildings.
	var buildings := BuildingField.find(_hub)
	if buildings != null and not buildings.routes_ready():
		return
	for mecha in mechas.duplicate():
		if not is_instance_valid(mecha) or mecha.is_dead:
			mechas.erase(mecha)
			_trips.erase(mecha)
			continue
		_update_trip(mecha, _trips[mecha], dt)


func _update_trip(mecha: Mecha, trip: Dictionary, dt: float) -> void:
	if trip.stay > 0.0:
		trip.stay -= dt
		if trip.stay <= 0.0:
			_set_off(mecha, trip)
		return
	if mecha.global_position.distance_to(_spots[trip.spot]) <= ARRIVED:
		mecha.stop_walking()
		trip.stay = randf_range(STAY_MIN, STAY_MAX)
		return
	trip.since += dt
	if trip.since >= STUCK_TIME:
		if mecha.global_position.distance_to(trip.from) < STUCK_DISTANCE:
			_set_off(mecha, trip)
			return
		trip.from = mecha.global_position
		trip.since = 0.0


func _set_off(mecha: Mecha, trip: Dictionary) -> void:
	trip.stay = 0.0
	trip.since = 0.0
	trip.from = mecha.global_position
	var free := _free_spots(mecha.global_position)
	if not free.is_empty():
		trip.spot = free.slice(0, NEAREST_SPOTS).pick_random()
	mecha.walk_to(_spots[trip.spot])


# The spots nobody is at or going to, nearest to `pos` first.
func _free_spots(pos: Vector2) -> Array:
	var taken := _trips.values().map(func(trip): return trip.spot)
	var free := range(_spots.size()).filter(func(spot): return not spot in taken)
	free.sort_custom(func(a, b): return pos.distance_squared_to(_spots[a]) < pos.distance_squared_to(_spots[b]))
	return free


# Where each pilot starts: NEAR_ARRIVAL of them at the spots nearest to the
# pilot, the others anywhere. A spot is always left free to go to.
func _starting_spots() -> Array:
	var arrival: Vector2 = _hub.player.global_position
	var free := _free_spots(arrival).filter(func(spot): return arrival.distance_to(_spots[spot]) >= ARRIVAL_CLEARANCE)
	var near := free.slice(0, NEAR_ARRIVAL)
	var others := free.slice(NEAR_ARRIVAL)
	others.shuffle()
	return (near + others).slice(0, mini(COUNT, _spots.size() - 1))
