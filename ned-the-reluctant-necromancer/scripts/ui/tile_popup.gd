class_name TilePopup
extends PanelContainer
## Small status card that follows the mouse over the field (GDD §15.4). Shows the tile's name,
## health, crop and growth, and anything lying on it. Nothing for empty wild ground.

const CURSOR_OFFSET := Vector2(18, 18)
const MUTED_COLOR := Color(0.7, 0.66, 0.58)

var _fill := StyleBoxFlat.new()

@onready var _title: Label = %Title
@onready var _health_row: HBoxContainer = %HealthRow
@onready var _health_bar: ProgressBar = %HealthBar
@onready var _health_value: Label = %HealthValue
@onready var _detail: Label = %Detail
@onready var _items: Label = %Items


func _ready() -> void:
	_fill.set_corner_radius_all(3)
	_health_bar.add_theme_stylebox_override("fill", _fill)


## Shows the card for `tile` next to the cursor, or hides it if there's nothing to say.
func show_tile(run: RunState, tile: TileModel, mouse_position: Vector2) -> void:
	var posted: Array[UndeadRecord] = []
	if tile != null:
		posted = run.undead_posted_at(tile.coords)
	if tile == null or (tile.state == TileModel.State.WILD and not tile.has_loot() and posted.is_empty() and not tile.bone_wall):
		visible = false
		return
	_title.text = tile.state_name()

	var hp := -1.0
	var max_hp := 0.0
	if tile.state == TileModel.State.HOUSE:
		hp = run.house_hp
		max_hp = run.config.house_max_hp
	elif tile.is_worked() or tile.state == TileModel.State.STRUCTURE:
		hp = tile.hp
		max_hp = tile.max_hp
	_health_row.visible = hp >= 0.0
	if _health_row.visible:
		var ratio := hp / max_hp if max_hp > 0.0 else 1.0
		_health_bar.max_value = max_hp
		_health_bar.value = hp
		_health_value.text = "%d / %d" % [ceili(hp), ceili(max_hp)]
		_fill.bg_color = Color(0.4, 0.75, 0.3) if ratio > 0.5 else (Color(0.9, 0.75, 0.25) if ratio > 0.25 else Color(0.85, 0.3, 0.25))

	var detail := ""
	match tile.state:
		TileModel.State.TILLED:
			detail = "Ready for seeds"
		TileModel.State.SOWN:
			detail = "%s, growing %d/%d" % [tile.crop.display_name, tile.stage, tile.crop.growth_stages]
		TileModel.State.MATURE:
			detail = "%s, ripe! Worth about %d gold" % [tile.crop.display_name, tile.crop.sell_value]
		TileModel.State.STRUCTURE:
			detail = tile.building.description
			if tile.building.crypt_capacity > 0:
				detail = "Hiding %d of %d undead (all Crypts)" % [run.crypt_occupancy(), run.crypt_capacity()]
			if tile.building.obstacle:
				var drops: PackedStringArray = []
				for item_id in tile.building.clear_drops:
					drops.append("%d %s" % [tile.building.clear_drops[item_id], run.loot_name(item_id)])
				detail = "In the way. Clear it (Repair key, %d damage a go) or let a battle break it, for %s." % [
					roundi(run.config.obstacle_clear_damage), ", ".join(drops)]
			if tile.dormant:
				detail = "Dormant: Ned couldn't spare its %d soul%s. It does nothing and crumbles each season until paid." % [
					tile.building.soul_upkeep, "" if tile.building.soul_upkeep == 1 else "s"]
		TileModel.State.HOUSE:
			var renovation := run.current_renovation()
			if renovation != null:
				detail = "Bone Renovations %d/4: %s. Repairs up to %d HP after each wave for up to %d soul%s." % [
					run.renovation_stage, renovation.display_name, roundi(renovation.repair_per_wave),
					renovation.repair_souls, "" if renovation.repair_souls == 1 else "s"]
				if run.house_thorns() > 0.0:
					detail += "
Thorns: %d damage to any troop that strikes the house." % roundi(run.house_thorns())
	if tile.bone_wall:
		detail = "A Bone Wall stands here for now." if detail == "" else detail + "\nA Bone Wall stands here for now."
	for record in posted:
		var line := ""
		if record.is_laborer():
			line = "%s (works here)" % record.data.display_name
		else:
			line = "%s %d/%d (guarding)" % [record.data.display_name, ceili(record.hp), ceili(record.max_hp)]
		detail = line if detail == "" else detail + "\n" + line
	_detail.text = detail
	_detail.visible = detail != ""

	var items: PackedStringArray = []
	for item_id in tile.loot:
		items.append("%s ×%d" % [run.loot_name(item_id), tile.loot[item_id]])
	_items.text = "On the ground: " + ", ".join(items)
	_items.visible = not items.is_empty()

	visible = true
	reset_size()
	var screen := get_viewport_rect().size
	var at := mouse_position + CURSOR_OFFSET
	at.x = minf(at.x, screen.x - size.x - 4.0)
	at.y = minf(at.y, screen.y - size.y - 4.0)
	position = at
