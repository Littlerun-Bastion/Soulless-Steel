class_name BuildingFootprints
extends Resource

# Outlines of a map's generated buildings, in building-id order, in map px.
# Polygon i is points[starts[i]] up to, but not including, points[starts[i + 1]].
# The roof meshes tag each building's geometry with the same id.
#
# state[i] is building i's ruin state (INTACT, DAMAGED, GUTTED, COLLAPSED) and
# district[i] its district (a MapDistricts code). Either array may be empty
# (a map made before they existed): every building is then intact, in the
# residential district.
#
# height[i] is building i's height in metres (0 for one drawn flat on the
# ground, as a ruin is) and style[i] how its walls are drawn (PLAIN ...
# BLANK, see BuildingWall.gdshader). With `height` empty the map's buildings
# are flat: the roofs don't lean (see BuildingField).
#
# info_image() packs what the building shaders read per building (height,
# wall style, wall tone, a random value) into one texel per id. The map
# build saves it as a texture for the generated scene's materials, so the
# buildings stand in the editor; BuildingField makes it again from the
# footprints when the game runs.

enum { INTACT, DAMAGED, GUTTED, COLLAPSED }

const STATE_NAMES := ["intact", "damaged", "gutted", "collapsed"]

enum { PLAIN, WINDOWS, BALCONY, GLASS, SHOP, INDUSTRIAL, BLANK }

const STYLE_NAMES := ["plain", "windows", "balcony", "glass", "shop", "industrial", "blank"]

## Texels per row of info_image().
const INFO_WIDTH := 512

@export var points := PackedVector2Array()
@export var starts := PackedInt32Array()
@export var state := PackedByteArray()
@export var district := PackedByteArray()
@export var height := PackedFloat32Array()
@export var style := PackedByteArray()


func count() -> int:
	return maxi(0, starts.size() - 1)


func polygon(i: int) -> PackedVector2Array:
	return points.slice(starts[i], starts[i + 1])


func state_of(i: int) -> int:
	return state[i] if i < state.size() else INTACT


func district_of(i: int) -> int:
	return district[i] if i < district.size() else MapDistricts.RESIDENTIAL


func has_heights() -> bool:
	return height.size() == count() and count() > 0


func height_of(i: int) -> float:
	return height[i] if i < height.size() else 0.0


func style_of(i: int) -> int:
	return style[i] if i < style.size() else PLAIN


# One texel per building id, row by row (INFO_WIDTH to a row, as many rows
# as the buildings need): r the height in metres, g the wall style, b the
# wall tone, a a random value per building.
func info_image() -> Image:
	var n := count()
	@warning_ignore("integer_division")
	var rows := maxi(1, (n + INFO_WIDTH - 1) / INFO_WIDTH)
	var data := PackedFloat32Array()
	data.resize(INFO_WIDTH * rows * 4)
	for i in n:
		var wall := style_of(i)
		data[i * 4] = height_of(i)
		data[i * 4 + 1] = wall
		data[i * 4 + 2] = wall_tone(i, wall, state_of(i))
		data[i * 4 + 3] = _hash01(i, 2.0)
	return Image.create_from_data(INFO_WIDTH, rows, false, Image.FORMAT_RGBAF, data.to_byte_array())


# A building's wall tone (the value its walls are drawn in before shading),
# from its style, its ruin state and its id.
static func wall_tone(i: int, wall: int, ruin: int) -> float:
	var base: float = [0.3, 0.3, 0.31, 0.27, 0.3, 0.33, 0.31][clampi(wall, 0, BLANK)]
	var tone := base + (_hash01(i, 1.0) - 0.5) * 0.12
	return tone * (0.85 if ruin == DAMAGED else 1.0)


static func _hash01(i: int, salt: float) -> float:
	return fposmod(sin(i * 12.9898 + salt * 78.233) * 43758.5453, 1.0)
