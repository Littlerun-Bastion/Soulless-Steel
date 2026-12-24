extends Node2D

@export var is_tutorial := false
## Where a run on this map takes place, shown on the HUD's top strip.
@export var site_name := "Helwan"


func get_bg():
	return $BG


func get_bushes():
	return $Bushes.get_children()


func get_props():
	return $Props.get_children()


func get_walls():
	return $Walls.get_children()


func get_start_positions():
	return $StartPositions.get_children()


func get_exits():
	return $Exits.get_children()


func get_trees():
	return $Trees.get_children()


func get_buildings():
	return $Buildings.get_children()

func get_texts():
	return $Texts.get_children()

func get_navigation_polygon():
	return $NavigationRegion2D.navpoly

func get_triggers():
	return $Triggers.get_children()

# Optional: only maps built for Expedition have SpawnZones (Marker2Ds used for
# soft spawns). Arena maps don't, so this returns [] for them.
func get_spawn_zones():
	if has_node("SpawnZones"):
		return $SpawnZones.get_children()
	return []

# Optional: Marker2Ds the hub's other pilots walk between (HubPilots); [] for
# maps without them.
func get_stroll_spots():
	if has_node("StrollSpots"):
		return $StrollSpots.get_children()
	return []

# Optional: Marker2Ds where Expedition grows Entity nests (Cysts); [] for maps
# without them.
func get_cyst_sites():
	if has_node("CystSites"):
		return $CystSites.get_children()
	return []
