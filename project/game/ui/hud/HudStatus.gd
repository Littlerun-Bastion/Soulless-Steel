class_name HudStatus
extends HBoxContainer

## Bottom-left HUD block: the frame readout (240 x 240), the gauges, and
## the throttle and the sound meter beside them.
## (No armour gauge: the frame readout shows the component damage.)
##   SHIELD                  SC as a share of its capacity; "12.3/20 · SS 2.67"
##                           (SC, capacity, strength). The name says its state:
##                           UP (bright), READY (dim), RECHARGING and the
##                           seconds left after it broke, OFFLINE with no
##                           projector working. Hidden with no generator
##   INT COOLANT             internal heat as a share of the overheat point
##   EXT TEMP                outer hull temperature; the tick marks where heat
##                           starts damaging components, past it the row is bright
##   BATTERY                 the energy weapons' reserve, "312 / 500 kWh";
##                           hidden when the generator has none
##   DASH F B L R · WT       dash directions (bright = ready) and the load;
##                           over capacity the load inverts (replaces LoadIndicator)
##   THR                     the throttle (the mouse wheel while aiming): an
##                           upright bar to the right of the gauges, with the
##                           setting under it, "70%". Below full the name and
##                           the setting are bright; at nothing the bar is
##                           too and the setting reads STOP
##   (no name)               the noise the mecha is making: a thin upright bar
##                           against the throttle's right side, with a
##                           flicker. Under the tick nobody hears it: it
##                           stands low while the mecha does, and rises with
##                           the throttle while it moves (drive_level). Past
##                           Mecha.QUIET_THROTTLE its movement is heard, and
##                           the bar is over the tick and bright: the further
##                           the sound carries the higher (sound_level), up
##                           to about 100 m at full throttle. Each sound the
##                           mecha makes (Mecha.made_sound) lifts it too and
##                           falls back; gunfire and a weapon spooling up,
##                           which mechas round about take as a lead, stand
##                           above any movement
## Everything reads the player each frame, except the load (every 0.25 s:
## it walks every part).
## While the MechOS sidebar is out, the block moves right to clear it
## (FieldMode.rail_right), following the sidebar as it slides.

const WIREFRAME := preload("res://game/ui/WireframeDisplay.tscn")
const FRAME_SIZE := 240
const GAUGES_WIDTH := 320
const THROTTLE_WIDTH := 54
const THROTTLE_BAR := 8
const SOUND_BAR := 4
## The sound meter. The tick sits at SOUND_THRESHOLD of the bar. Noise
## nobody hears reads from SOUND_IDLE (standing) to SOUND_SILENT_TOP (moving
## at Mecha.QUIET_THROTTLE). A sound that is heard reads from
## SOUND_HEARD_FLOOR: a quiet one up to SOUND_QUIET_TOP when it carries
## QUIET_RANGE px, a loud one from there up, filling the bar when it carries
## LOUD_RANGE px.
const SOUND_THRESHOLD := 0.5
const SOUND_IDLE := 0.12
const SOUND_SILENT_TOP := 0.44
const SOUND_HEARD_FLOOR := 0.56
const SOUND_QUIET_TOP := 0.8
const QUIET_RANGE := 2000.0
const LOUD_RANGE := 20000.0
## How long (s) a sound's lift takes to fall to about a third, how much of the
## level the flicker moves it by, and how often (s) the flicker changes.
const SOUND_FALL_TIME := 0.9
const SOUND_FLICKER := 0.1
const SOUND_FLICKER_INTERVAL := 0.06
const RAIL_GAP := 16.0          # space between the sidebar and the block
const LOAD_INTERVAL := 0.25
const EXT_TEMP_RANGE := 1.5   # the bar runs to 1.5 x the component-damage point
const DASH_DIRS := {"fwd": "F", "rwd": "B", "left": "L", "right": "R"}

var player = null
var wireframe: WireframeDisplay

var _rows: Dictionary = {}       # key -> {"name": Label, "value": Label, "gauge": HudGauge, "box": Control}
var _dash_labels: Dictionary = {}
var _weight_label: Label
var _throttle_name: Label
var _throttle_value: Label
var _throttle_gauge: HudGauge
var _sound_gauge: HudGauge
var _sound_level := 0.0
var _sound_lift := 0.0
var _sound_flicker := 0.0
var _sound_flicker_timer := 0.0
var _damage_label: Label
var _load_timer := 0.0
var _base_left := 0.0


func _ready() -> void:
	theme_type_variation = &"BarGroup"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_base_left = offset_left
	_build_frame()
	_build_gauges()
	_build_throttle()
	MechUI.ignore_mouse(self)


func setup(player_ref) -> void:
	player = player_ref
	_sound_level = 0.0
	_sound_lift = 0.0
	if not player.made_sound.is_connected(_on_player_sound):
		player.made_sound.connect(_on_player_sound)
	wireframe.setup(player)
	_update_load()
	_update()


func player_died() -> void:
	player = null


func _process(delta: float) -> void:
	_clear_rail()
	if not is_instance_valid(player):
		return
	_update_sound(delta)
	_update()
	_load_timer -= delta
	if _load_timer <= 0.0:
		_load_timer = LOAD_INTERVAL
		_update_load()


## "WT 39.8 / 48 t" (tonnes)
static func format_weight(load_now: float, capacity: float) -> String:
	return "WT %s / %s t" % [MechUI.fmt(snappedf(load_now, 0.1)), MechUI.fmt(snappedf(capacity, 0.1))]


static func is_over(load_now: float, capacity: float) -> bool:
	return capacity > 0.0 and load_now > capacity


# ---- building -----------------------------------------------------------

func _build_frame() -> void:
	var frame := MechUI.pane(&"HudPanel")
	frame.custom_minimum_size = Vector2(FRAME_SIZE, FRAME_SIZE)
	frame.size_flags_vertical = Control.SIZE_SHRINK_END
	var area := Control.new()
	frame.add_child(area)
	area.add_child(MechUI.label(&"LabelMeta", "FRAME"))
	wireframe = WIREFRAME.instantiate()
	# The frame's inside is 216 x 216 (12px padding). The readout turns with
	# the mecha and reaches about 104px from its centre, so it sits at the
	# middle, nudged up clear of the damage note.
	wireframe.position = Vector2(108, 98)
	area.add_child(wireframe)
	_damage_label = MechUI.label(&"LabelMeta")
	_damage_label.position = Vector2(0, 216 - 18)
	_damage_label.clip_text = true
	_damage_label.size = Vector2(216, 18)
	area.add_child(_damage_label)
	add_child(frame)


func _build_gauges() -> void:
	var panel := MechUI.pane(&"HudPanel")
	panel.custom_minimum_size.x = GAUGES_WIDTH
	panel.size_flags_vertical = Control.SIZE_SHRINK_END
	var stack := MechUI.vbox(&"HudStack")
	panel.add_child(stack)
	for key in ["shield", "coolant", "ext_temp", "battery"]:
		stack.add_child(_make_row(key, {"shield": "SHIELD", "coolant": "INT COOLANT", "ext_temp": "EXT TEMP",
				"battery": "BATTERY"}[key]))

	var bottom := MechUI.hbox(&"BarRow")
	bottom.add_child(MechUI.label(&"LabelMeta", "DASH"))
	for dir in DASH_DIRS:
		var letter := MechUI.label(&"LabelMetaBright", DASH_DIRS[dir])
		bottom.add_child(letter)
		_dash_labels[dir] = letter
	bottom.add_child(MechUI.spacer())
	_weight_label = MechUI.label(&"LabelMeta")
	bottom.add_child(_weight_label)
	stack.add_child(bottom)
	add_child(panel)


func _build_throttle() -> void:
	var panel := MechUI.pane(&"HudPanel")
	panel.custom_minimum_size = Vector2(THROTTLE_WIDTH, FRAME_SIZE)
	panel.size_flags_vertical = Control.SIZE_SHRINK_END
	var stack := MechUI.vbox(&"HudStack")
	panel.add_child(stack)
	_throttle_name = MechUI.label(&"LabelMeta", "THR")
	_throttle_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# The two bars stand against each other, sharing the line between them.
	var bars := HBoxContainer.new()
	bars.add_theme_constant_override(&"separation", -1)
	bars.alignment = BoxContainer.ALIGNMENT_CENTER
	bars.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_throttle_gauge = _upright_gauge(THROTTLE_BAR)
	_sound_gauge = _upright_gauge(SOUND_BAR)
	_sound_gauge.marker = SOUND_THRESHOLD
	bars.add_child(_throttle_gauge)
	bars.add_child(_sound_gauge)
	_throttle_value = MechUI.label(&"LabelBody")
	_throttle_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stack.add_child(_throttle_name)
	stack.add_child(bars)
	stack.add_child(_throttle_value)
	add_child(panel)


func _upright_gauge(bar_thickness: int) -> HudGauge:
	var gauge := HudGauge.new()
	gauge.vertical = true
	gauge.thickness = bar_thickness
	gauge.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return gauge


## The throttle's setting as the bar shows it: "70%", or "STOP" at nothing.
static func format_throttle(throttle: float) -> String:
	var percent := roundi(clampf(throttle, 0.0, 1.0) * 100.0)
	return "STOP" if percent <= 0 else "%d%%" % percent


func get_throttle_text() -> String:
	return _throttle_value.text


func get_throttle_ratio() -> float:
	return _throttle_gauge.ratio


## Where a sound that is heard stands on the sound meter, over
## SOUND_THRESHOLD, from how it is heard (Mecha.create_sound's "quiet" or
## "loud") and how far it carries (px). One that carries nowhere stands at 0.
static func sound_level(volume_type: String, max_distance: float) -> float:
	if max_distance <= 0.0:
		return 0.0
	if volume_type == "loud":
		return SOUND_QUIET_TOP + (1.0 - SOUND_QUIET_TOP) * sqrt(clampf(max_distance / LOUD_RANGE, 0.0, 1.0))
	return SOUND_HEARD_FLOOR + (SOUND_QUIET_TOP - SOUND_HEARD_FLOOR) * clampf(max_distance / QUIET_RANGE, 0.0, 1.0)


## Where a mecha's movement stands on the sound meter, from how hard it is
## driving (Mecha.get_drive) and how far that is heard
## (Mecha.get_movement_sound_range): under SOUND_THRESHOLD while nobody
## hears it, over it once somebody can.
static func drive_level(drive: float, movement_range: float) -> float:
	if movement_range > 0.0:
		return sound_level("quiet", movement_range)
	return lerpf(SOUND_IDLE, SOUND_SILENT_TOP, clampf(drive / Mecha.QUIET_THROTTLE, 0.0, 1.0))


## The meter's level now, without its flicker.
func get_sound_level() -> float:
	return _sound_level


## Whether the mecha is heard now: over the tick.
func is_sound_loud() -> bool:
	return _sound_level >= SOUND_THRESHOLD


# Each sound the mecha itself makes lifts the level to where that sound
# stands; one its device makes somewhere else doesn't.
func _on_player_sound(sound_data) -> void:
	if sound_data.get("source") != player:
		return
	if not player.global_position.is_equal_approx(sound_data.get("position", player.global_position)):
		return
	_sound_lift = maxf(_sound_lift, sound_level(str(sound_data.get("volume_type", "quiet")),
			float(sound_data.get("max_distance", 0.0))))


# The level is where the mecha's movement stands now, or the lift its last
# sounds gave it while that is higher; the lift falls back between sounds.
# The bar shows the level with a flicker that is redrawn every
# SOUND_FLICKER_INTERVAL and grows with it.
func _update_sound(delta: float) -> void:
	_sound_lift *= exp(-delta / SOUND_FALL_TIME)
	if _sound_lift < 0.005:
		_sound_lift = 0.0
	_sound_level = maxf(_sound_lift, drive_level(player.get_drive(), player.get_movement_sound_range()))
	_sound_flicker_timer -= delta
	if _sound_flicker_timer <= 0.0:
		_sound_flicker_timer = SOUND_FLICKER_INTERVAL
		_sound_flicker = randf_range(-SOUND_FLICKER, SOUND_FLICKER)
	var loud := is_sound_loud()
	_sound_gauge.ratio = _sound_level * (1.0 + _sound_flicker)
	_sound_gauge.critical = loud


func _make_row(key: String, title: String) -> VBoxContainer:
	var box := MechUI.vbox(&"StatRow")
	var line := MechUI.hbox()
	var name_label := MechUI.label(&"LabelMeta", title)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var value := MechUI.label(&"LabelBody")
	line.add_child(name_label)
	line.add_child(value)
	var gauge := HudGauge.new()
	gauge.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(line)
	box.add_child(gauge)
	_rows[key] = {"name": name_label, "value": value, "gauge": gauge, "box": box}
	return box


# ---- updating -----------------------------------------------------------

func _update() -> void:
	_update_shield()

	var coolant := float(player.internal_temp) / maxf(float(player.overheat_temp), 1.0)
	_set_row("coolant", "SATURATED" if coolant >= 1.0 else "%d%%" % roundi(coolant * 100.0), coolant, coolant >= 1.0)

	var damage_point: float = player.OVERHEAT_DAMAGE_TEMP
	var ext: float = player.external_temp
	_set_row("ext_temp", "%d°" % roundi(player.AMBIENT_TEMP + ext), ext / (damage_point * EXT_TEMP_RANGE),
			ext >= damage_point)
	_rows.ext_temp.gauge.marker = 1.0 / EXT_TEMP_RANGE

	var capacity := float(player.battery_capacity)
	_rows.battery.box.visible = capacity > 0.0
	if capacity > 0.0:
		_set_row("battery", "%d / %d kWh" % [roundi(player.battery), roundi(capacity)], player.battery / capacity, false)

	for dir in _dash_labels:
		var off_cooldown: bool = player.dash_cooldown[dir] <= 0.0
		_dash_labels[dir].theme_type_variation = &"LabelMetaBright" if off_cooldown else &"LabelDim"

	if wireframe.has_method("get_damage_summary"):
		_damage_label.text = wireframe.get_damage_summary()

	var throttle := clampf(float(player.throttle), 0.0, 1.0)
	var reduced := throttle < 0.995
	_throttle_gauge.ratio = throttle
	_throttle_gauge.critical = throttle <= 0.005
	_throttle_value.text = format_throttle(throttle)
	_throttle_value.theme_type_variation = &"LabelBodyBright" if reduced else &"LabelBody"
	_throttle_name.theme_type_variation = &"LabelMetaBright" if reduced else &"LabelMeta"


## The shield's state for the row: "up", "ready", "recharging" (the break
## cooldown) or "offline" (no projector working, or no generator).
static func shield_state(mecha) -> String:
	if mecha.is_shield_offline():
		return "offline"
	if mecha.is_shielding:
		return "up"
	if mecha.shield_break_timer > 0.0:
		return "recharging"
	return "ready"


## The row's name: "SHIELD · UP", "SHIELD · RECHARGING 2.4S".
static func shield_title(state: String, break_left: float) -> String:
	if state == "recharging":
		return "SHIELD · RECHARGING %sS" % MechUI.fmt(snappedf(break_left, 0.1))
	return "SHIELD · " + state.to_upper()


## The row's value: SC to one place over its capacity, and the strength,
## "12.3/20 · SS 2.67".
static func format_shield(sc: float, capacity: float, strength: float) -> String:
	return "%.1f/%s · SS %.2f" % [sc, MechUI.fmt(capacity), strength]


func _update_shield() -> void:
	var row: Dictionary = _rows.shield
	row.box.visible = player.build.generator != null
	if not row.box.visible:
		return
	var state := shield_state(player)
	var capacity := float(player.max_shield)
	row.name.text = shield_title(state, player.shield_break_timer)
	row.value.text = format_shield(player.shield, capacity, player.shield_strength)
	var up := state == "up"
	row.name.theme_type_variation = &"LabelMetaBright" if up else &"LabelDim"
	row.value.theme_type_variation = &"LabelBodyBright" if up else (&"LabelDim" if state == "offline" else &"LabelBody")
	row.gauge.ratio = player.shield / capacity if capacity > 0.0 else 0.0
	row.gauge.critical = up
	row.gauge.empty = state == "offline"


## How far right the block moves for a sidebar whose right edge is at x.
static func rail_push(rail_right: float, base_left: float) -> float:
	return maxf(0.0, rail_right + RAIL_GAP - base_left) if rail_right > 0.0 else 0.0


func _clear_rail() -> void:
	var left := _base_left + roundf(rail_push(FieldMode.rail_right, _base_left))
	if offset_left != left:
		offset_left = left


func _update_load() -> void:
	var load_now: float = player.get_total_weight()
	var capacity: float = player.get_stat("weight_capacity")
	_weight_label.text = format_weight(load_now, capacity)
	_weight_label.theme_type_variation = &"Badge" if is_over(load_now, capacity) else &"LabelMeta"


func _set_row(key: String, text: String, ratio: float, critical: bool) -> void:
	var row: Dictionary = _rows[key]
	row.value.text = text
	row.value.theme_type_variation = &"LabelBodyBright" if critical else &"LabelBody"
	row.name.theme_type_variation = &"LabelMetaBright" if critical else &"LabelMeta"
	row.gauge.ratio = ratio
	row.gauge.critical = critical
