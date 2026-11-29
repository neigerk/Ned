class_name TownScreen
extends Control
## The town trip (GDD §5.4). Page 1 picks which town to visit; page 2 is that town's market:
## buy seeds and materials, sell crops, donate, and listen for rumors. One trip = one town.

signal town_chosen(faction_id: StringName)
signal closed

const MUTED_COLOR := Color(0.7, 0.66, 0.58)
const ERROR_COLOR := Color(1.0, 0.58, 0.45)
const GOOD_COLOR := Color(0.6, 0.9, 0.5)
## North, east, south, west: the order the roads go around the field.
const DIRECTION_NAMES := {Vector2i(0, -1): "north", Vector2i(1, 0): "east", Vector2i(0, 1): "south", Vector2i(-1, 0): "west"}

var _run: RunState
var _refresh_queued := false

@onready var _title: Label = %Title
@onready var _close_button: Button = %CloseButton
@onready var _picker_page: Control = %PickerPage
@onready var _faction_buttons: VBoxContainer = %FactionButtons
@onready var _market_page: Control = %MarketPage
@onready var _standing: Label = %Standing
@onready var _tabs: TabContainer = %Tabs
@onready var _buy_list: VBoxContainer = %BuyList
@onready var _sell_list: VBoxContainer = %SellList
@onready var _donate_list: VBoxContainer = %DonateList
@onready var _rumor_text: Label = %RumorText
@onready var _hear_button: Button = %HearButton
@onready var _gold_label: Label = %GoldLabel
@onready var _message: Label = %Message


func setup(run: RunState) -> void:
	_run = run
	_close_button.pressed.connect(_on_close_pressed)
	_hear_button.pressed.connect(func() -> void: _report(_run.hear_rumors(), "Ned buys a round and keeps his ears open."))
	_run.inventory_changed.connect(_queue_refresh)
	_run.wave_plan_changed.connect(_queue_refresh)
	_run.ledger.reputation_changed.connect(func(_a: StringName, _b: StringName, _v: float) -> void: _queue_refresh())
	_run.ledger.strength_changed.connect(func(_f: StringName, _v: float) -> void: _queue_refresh())


## Rebuilds the lists at the end of the frame. Rebuilding right away would free the very button
## whose press caused the change, while it's still handling the press.
func _queue_refresh() -> void:
	if not _refresh_queued:
		_refresh_queued = true
		_refresh_market.call_deferred()


func is_open() -> bool:
	return visible


## Page 1: which town? Towns Ned can't visit are shown with the reason.
func open_picker() -> void:
	_title.text = "Go to Town"
	_close_button.text = "Cancel"
	_picker_page.visible = true
	_market_page.visible = false
	_message.text = ""
	for child in _faction_buttons.get_children():
		child.queue_free()
	for faction: FactionData in _ordered_factions():
		var button := Button.new()
		button.focus_mode = Control.FOCUS_NONE
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		var tier := FactionLedger.TIER_NAMES[_run.ledger.tier(faction.id, FactionLedger.NED)]
		button.text = "%s  (%s road)  ·  %s" % [faction.display_name, DIRECTION_NAMES.get(faction.direction, "?"), tier]
		var reason := _run.can_visit_town(faction.id)
		button.disabled = reason != ""
		button.tooltip_text = reason if reason != "" else "Buy, sell, donate and hear rumors. Costs %d energy." % _run.config.town_cost
		var faction_id := faction.id
		button.pressed.connect(func() -> void: town_chosen.emit(faction_id))
		_faction_buttons.add_child(button)
	visible = true


## Page 2: the market of the town Ned is visiting.
func open_market() -> void:
	var faction := _run.factions[_run.town_faction]
	_title.text = "%s Market" % faction.display_name
	_close_button.text = "Leave Town"
	_picker_page.visible = false
	_market_page.visible = true
	_tabs.current_tab = 0
	_message.text = "Ned arrives at the %s market." % faction.display_name
	_message.add_theme_color_override("font_color", MUTED_COLOR)
	visible = true
	_refresh_market()


func _on_close_pressed() -> void:
	if _market_page.visible:
		_run.leave_town()
	visible = false
	closed.emit()


func _refresh_market() -> void:
	_refresh_queued = false
	if not visible or not _market_page.visible or _run.town_faction == &"":
		return
	var id := _run.town_faction
	var faction := _run.factions[id]
	var rep := _run.ledger.reputation(id, FactionLedger.NED)
	_standing.text = "Standing: %s (%d)   ·   Strength: %d   ·   Their rivals: the %s" % [
		FactionLedger.TIER_NAMES[_run.ledger.tier(id, FactionLedger.NED)], roundi(rep),
		roundi(_run.ledger.strength[id]), _run.factions[faction.rival].display_name if _run.factions.has(faction.rival) else "?"]
	_gold_label.text = "Ned's gold: %d" % _run.gold
	_build_buy_list(id)
	_build_sell_list(id)
	_build_donate_list(id, faction)
	if _run.rumor_known and _run.next_wave_factions.size() == 2:
		_rumor_text.text = "Word in the tavern is that the %s and the %s will clash on Ned's farm next." % [
			_run.factions[_run.next_wave_factions[0]].display_name, _run.factions[_run.next_wave_factions[1]].display_name]
		_hear_button.disabled = true
	elif _run.next_wave_factions.size() < 2:
		_rumor_text.text = "The tavern is quiet. Nobody has an army left to march."
		_hear_button.disabled = true
	else:
		_rumor_text.text = "Soldiers drink here before they march. A little listening could tell Ned who's coming next."
		_hear_button.disabled = false


func _build_buy_list(id: StringName) -> void:
	_clear(_buy_list)
	for entry in Market.stock(_run, id):
		var item_id: StringName = entry.id
		var price: int = entry.price
		var label := ""
		match entry.kind:
			"seed":
				var crop := _run.crops[item_id]
				label = "%s seeds  (plant in %s)  ·  %dg" % [crop.display_name, Seasons.display_name(crop.plant_season), price]
			"material":
				label = "%s  ·  %dg" % [Items.display_name(item_id), price]
			"specialty":
				label = "%s  (specialty)  ·  %dg" % [Items.display_name(item_id), price]
		var reason: String = entry.reason
		var buttons: Array = []
		for count: int in [1, 5]:
			var cost: int = price * count
			var why := reason if reason != "" else ("Not enough gold." if _run.gold < cost else "")
			buttons.append(["Buy %d" % count, func() -> void: _report(_run.buy(item_id, count), "Bought %d %s." % [count, _item_name(item_id)]), why])
		_row(_buy_list, label, buttons, reason)


func _build_sell_list(id: StringName) -> void:
	_clear(_sell_list)
	var any := false
	for crop_id: StringName in _run.crops:
		var count: int = _run.harvested.get(crop_id, 0)
		if count <= 0:
			continue
		any = true
		var price := Market.sell_price(_run, id, crop_id)
		var note := "  (they grow it here)" if _run.factions[id].produces(crop_id) else ""
		var label := "%s ×%d  ·  %dg each%s" % [_run.crops[crop_id].display_name, count, price, note]
		_row(_sell_list, label, [
			["Sell 1", func() -> void: _report(_run.sell_crop(crop_id, 1), "Sold 1 %s for %dg." % [_run.crops[crop_id].display_name.to_lower(), price]), ""],
			["Sell all", func() -> void: _report(_run.sell_crop(crop_id, count), "Sold %d %s for %dg." % [count, _run.crops[crop_id].display_name.to_lower(), price * count]), ""],
		])
	if not any:
		_muted_label(_sell_list, "Ned has no harvested crops to sell.")


func _build_donate_list(id: StringName, faction: FactionData) -> void:
	_clear(_donate_list)
	var rival_name: String = _run.factions[faction.rival].display_name if _run.factions.has(faction.rival) else "their rivals"
	_muted_label(_donate_list, "Donations raise Ned's standing and make the %s stronger. The %s won't like it. Goods the town makes itself count for half." % [faction.display_name, rival_name])
	for amount in [5, 20]:
		_row(_donate_list, "%d gold" % amount, [
			["Donate", func() -> void: _report(_run.donate_gold(amount), "Donated %d gold." % amount), "" if _run.gold >= amount else "Not enough gold."],
		])
	for crop_id: StringName in _run.crops:
		var count: int = _run.harvested.get(crop_id, 0)
		if count > 0:
			_row(_donate_list, "%s ×%d" % [_run.crops[crop_id].display_name, count], [
				["Donate 1", func() -> void: _report(_run.donate_goods(crop_id, 1), "Donated a %s." % _run.crops[crop_id].display_name.to_lower()), ""],
			])
	for item_id: StringName in _run.materials:
		var count: int = _run.materials[item_id]
		if count > 0 and not Items.is_bones(item_id):
			_row(_donate_list, "%s ×%d" % [Items.display_name(item_id), count], [
				["Donate 1", func() -> void: _report(_run.donate_goods(item_id, 1), "Donated 1 %s." % Items.display_name(item_id).to_lower()), ""],
			])


## Shows the outcome of a trade: the error if it failed, otherwise the success text.
func _report(error: String, success: String) -> void:
	_message.text = error if error != "" else success
	_message.add_theme_color_override("font_color", ERROR_COLOR if error != "" else GOOD_COLOR)
	_queue_refresh()


func _item_name(item_id: StringName) -> String:
	if _run.crops.has(item_id):
		return "%s seeds" % _run.crops[item_id].display_name.to_lower()
	return Items.display_name(item_id).to_lower()


## One line in a list: a label and some buttons. Each button is [text, callable, disabled_reason].
func _row(list: VBoxContainer, text: String, buttons: Array, note := "") -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var label := Label.new()
	label.text = text
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if note != "":
		label.text += "\n" + note
		label.add_theme_color_override("font_color", MUTED_COLOR)
	row.add_child(label)
	for spec in buttons:
		var button := Button.new()
		button.text = spec[0]
		button.focus_mode = Control.FOCUS_NONE
		button.disabled = spec[2] != ""
		button.tooltip_text = spec[2]
		button.pressed.connect(spec[1])
		row.add_child(button)
	list.add_child(row)


func _muted_label(list: VBoxContainer, text: String) -> void:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_color_override("font_color", MUTED_COLOR)
	list.add_child(label)


func _clear(list: Container) -> void:
	for child in list.get_children():
		list.remove_child(child)
		child.queue_free()


func _ordered_factions() -> Array[FactionData]:
	var order := [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]
	var result: Array[FactionData] = []
	for direction in order:
		for faction: FactionData in _run.factions.values():
			if faction.direction == direction:
				result.append(faction)
	return result
