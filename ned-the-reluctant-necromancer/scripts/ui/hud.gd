class_name Hud
extends CanvasLayer
## The HUD (scenes/ui/hud.tscn): season, energy and health, inventory, the next-wave rumor, the
## selected tile's actions, the tile hover popup, the town screen, the factions panel, wave status,
## and the end-of-run screen. Layout lives in the scene; this script fills it in.
## Runs while the game is paused (process mode ALWAYS, set in main.tscn).

signal action_requested(action: RunState.Action, option: StringName)
signal end_season_requested
signal restart_requested
signal town_requested
signal town_chosen(faction_id: StringName)
signal town_closed

const NO_TILE := Vector2i(-1, -1)
const TEXT_COLOR := Color(0.95, 0.92, 0.82)
const MUTED_COLOR := Color(0.7, 0.66, 0.58)
const ERROR_COLOR := Color(1.0, 0.58, 0.45)
const WAVE_COLOR := Color(1.0, 0.75, 0.4)

var _run: RunState
var _selected := NO_TILE
var _hovered := NO_TILE
var _hover_mouse := Vector2.ZERO
var _wave_text := ""
var _speed_text := ""
var _message_tween: Tween
var _banner_tween: Tween

@onready var _season_label: Label = %SeasonLabel
@onready var _phase_label: Label = %PhaseLabel
@onready var _energy_bar: ProgressBar = %EnergyBar
@onready var _energy_value: Label = %EnergyValue
@onready var _ned_bar: ProgressBar = %NedBar
@onready var _ned_value: Label = %NedValue
@onready var _house_bar: ProgressBar = %HouseBar
@onready var _house_value: Label = %HouseValue
@onready var _gold_label: Label = %GoldLabel
@onready var _rumor_label: Label = %RumorLabel
@onready var _seed_list: Label = %SeedList
@onready var _harvest_list: Label = %HarvestList
@onready var _material_list: Label = %MaterialList
@onready var _action_panel: PanelContainer = %ActionPanel
@onready var _tile_title: Label = %TileTitle
@onready var _till_button: Button = %TillButton
@onready var _sow_button: Button = %SowButton
@onready var _option_picker: OptionButton = %OptionPicker
@onready var _harvest_button: Button = %HarvestButton
@onready var _repair_button: Button = %RepairButton
@onready var _factions_button: Button = %FactionsButton
@onready var _town_button: Button = %TownButton
@onready var _end_button: Button = %EndSeasonButton
@onready var _factions_panel: FactionsPanel = %FactionsPanel
@onready var _message: Label = %MessageLabel
@onready var _banner: Control = %Banner
@onready var _banner_title: Label = %BannerTitle
@onready var _banner_subtitle: Label = %BannerSubtitle
@onready var _tile_popup: TilePopup = %TilePopup
@onready var _town_screen: TownScreen = %TownScreen
@onready var _run_over: Control = %RunOver
@onready var _run_over_title: Label = %RunOverTitle
@onready var _run_over_reason: Label = %RunOverReason
@onready var _run_over_stats: Label = %RunOverStats
@onready var _run_over_hint: Label = %RunOverHint


func setup(run: RunState) -> void:
	_run = run
	_till_button.pressed.connect(func() -> void: action_requested.emit(RunState.Action.TILL, &""))
	_sow_button.pressed.connect(func() -> void: action_requested.emit(RunState.Action.SOW, selected_option()))
	_harvest_button.pressed.connect(func() -> void: action_requested.emit(RunState.Action.HARVEST, &""))
	_repair_button.pressed.connect(func() -> void: action_requested.emit(RunState.Action.REPAIR, selected_option()))
	_option_picker.item_selected.connect(func(_index: int) -> void: _refresh_tile_panel())
	_end_button.pressed.connect(func() -> void: end_season_requested.emit())
	_town_button.pressed.connect(func() -> void: town_requested.emit())
	_factions_button.pressed.connect(toggle_factions_panel)
	%RetryButton.pressed.connect(func() -> void: restart_requested.emit())
	_town_screen.setup(run)
	_town_screen.town_chosen.connect(func(faction_id: StringName) -> void: town_chosen.emit(faction_id))
	_town_screen.closed.connect(func() -> void: town_closed.emit())
	_factions_panel.setup(run)

	_run.energy_changed.connect(func(_current: int, _maximum: int) -> void: _refresh())
	_run.inventory_changed.connect(_refresh)
	_run.season_changed.connect(func(_season: Seasons.Season, _year: int) -> void: _refresh())
	_run.phase_changed.connect(func(_phase: RunState.Phase) -> void: _refresh())
	_run.town_changed.connect(func(_faction_id: StringName) -> void: _refresh())
	_run.wave_plan_changed.connect(_refresh_rumor)
	_run.ned_hp_changed.connect(func(_current: float, _maximum: float) -> void: _refresh_health())
	_run.house_hp_changed.connect(func(_current: float, _maximum: float) -> void:
		_refresh_health()
		_refresh_popup())
	_run.ledger.reputation_changed.connect(func(_a: StringName, _b: StringName, _v: float) -> void: _refresh_town_button())
	_run.tile_changed.connect(func(coords: Vector2i) -> void:
		if coords == _selected:
			_refresh_tile_panel()
		if coords == _hovered:
			_refresh_popup())
	_refresh()


func set_selected_tile(coords: Vector2i) -> void:
	_selected = coords
	_refresh_tile_panel()


## The seed to sow, or the material to repair the house with, depending on the selected tile.
func selected_option() -> StringName:
	if _option_picker.selected < 0:
		return &""
	var meta: Variant = _option_picker.get_item_metadata(_option_picker.selected)
	return meta if meta is StringName else &""


## Updates the hover popup for the tile under the mouse (NO_TILE hides it).
func set_hovered_tile(coords: Vector2i, mouse_position: Vector2) -> void:
	_hovered = coords
	_hover_mouse = mouse_position
	_refresh_popup()


## True while a window (the town) is covering the field and should take the player's input.
func is_modal_open() -> bool:
	return _town_screen.is_open() or _run_over.visible


func open_town_picker() -> void:
	_tile_popup.visible = false
	_town_screen.open_picker()


func close_town_screen() -> void:
	_town_screen.visible = false


func open_town_market() -> void:
	_town_screen.open_market()


func toggle_factions_panel() -> void:
	_factions_panel.toggle()


## Live troop counts during a wave, e.g. "Humans 6 · Orcs 4". Empty outside waves.
func set_wave_status(text: String) -> void:
	_wave_text = text
	_refresh_phase_label()


## "2× speed", "PAUSED", or "" for normal speed.
func set_speed_status(text: String) -> void:
	_speed_text = text
	_refresh_phase_label()


func show_message(text: String, is_error := false) -> void:
	_message.text = text
	_message.add_theme_color_override("font_color", ERROR_COLOR if is_error else TEXT_COLOR)
	if _message_tween:
		_message_tween.kill()
	_message.modulate.a = 1.0
	_message_tween = create_tween()
	_message_tween.tween_interval(3.0)
	_message_tween.tween_property(_message, "modulate:a", 0.0, 0.6)


func show_banner(title: String, subtitle: String) -> void:
	_banner_title.text = title
	_banner_subtitle.text = subtitle
	if _banner_tween:
		_banner_tween.kill()
	_banner.modulate.a = 0.0
	_banner_tween = create_tween()
	_banner_tween.tween_property(_banner, "modulate:a", 1.0, 0.35)
	_banner_tween.tween_interval(1.6)
	_banner_tween.tween_property(_banner, "modulate:a", 0.0, 0.7)


func show_run_over(won: bool, reason: String) -> void:
	_town_screen.visible = false
	_tile_popup.visible = false
	_run_over_title.text = "Victory!" if won else "Game Over"
	_run_over_reason.text = reason
	_run_over_stats.text = "Ned survived %d wave%s and made it to %s of Year %d." % [
		_run.waves_survived, "" if _run.waves_survived == 1 else "s",
		Seasons.display_name(_run.season), _run.year]
	_run_over_hint.visible = not won
	_run_over.visible = true
	_run_over.modulate.a = 0.0
	create_tween().tween_property(_run_over, "modulate:a", 1.0, 0.8)


func is_game_over_shown() -> bool:
	return _run_over.visible


func is_action_panel_shown() -> bool:
	return _action_panel.visible


func is_popup_shown() -> bool:
	return _tile_popup.visible


# --- Refresh ---------------------------------------------------------------

func _refresh() -> void:
	_season_label.text = "%s · Year %d" % [Seasons.display_name(_run.season), _run.year]
	_energy_bar.max_value = _run.max_energy
	_energy_bar.value = _run.energy
	_energy_value.text = "%d / %d" % [_run.energy, _run.max_energy]
	_gold_label.text = "Gold: %d" % _run.gold
	_refresh_health()
	_refresh_phase_label()
	_refresh_rumor()

	var seed_lines: PackedStringArray = []
	var harvest_lines: PackedStringArray = []
	for crop_id: StringName in _run.crops:
		var crop := _run.crops[crop_id]
		var seed_count: int = _run.seeds.get(crop_id, 0)
		if seed_count > 0:
			seed_lines.append("%s ×%d  (%s)" % [crop.display_name, seed_count, Seasons.display_name(crop.plant_season)])
		var crop_count: int = _run.harvested.get(crop_id, 0)
		if crop_count > 0:
			harvest_lines.append("%s ×%d  (~%dg each)" % [crop.display_name, crop_count, crop.sell_value])
	var material_lines: PackedStringArray = []
	for item_id: StringName in _run.materials:
		if _run.materials[item_id] > 0:
			material_lines.append("%s ×%d" % [Items.display_name(item_id), _run.materials[item_id]])
	_seed_list.text = "\n".join(seed_lines) if not seed_lines.is_empty() else "None"
	_harvest_list.text = "\n".join(harvest_lines) if not harvest_lines.is_empty() else "Nothing yet"
	_material_list.text = "\n".join(material_lines) if not material_lines.is_empty() else "Nothing yet"

	var in_season := _run.phase == RunState.Phase.SEASON
	_action_panel.visible = in_season  # Seasonal actions only make sense between waves.
	_end_button.disabled = not in_season
	_end_button.text = "End Season" if in_season else ("Wave in progress" if _run.phase == RunState.Phase.WAVE else "Run over")
	_refresh_town_button()
	_refresh_tile_panel()


func _refresh_health() -> void:
	_ned_bar.max_value = _run.config.ned_max_hp
	_ned_bar.value = _run.ned_hp
	_ned_value.text = "%d / %d" % [ceili(_run.ned_hp), ceili(_run.config.ned_max_hp)]
	_house_bar.max_value = _run.config.house_max_hp
	_house_bar.value = _run.house_hp
	_house_value.text = "%d / %d" % [ceili(_run.house_hp), ceili(_run.config.house_max_hp)]


func _refresh_phase_label() -> void:
	var parts: PackedStringArray = []
	match _run.phase:
		RunState.Phase.SEASON:
			parts.append("In town: the %s" % _run.factions[_run.town_faction].display_name if _run.town_faction != &"" else "Plan the season's work")
		RunState.Phase.WAVE:
			parts.append("WAVE: " + _wave_text if _wave_text != "" else "WAVE")
		RunState.Phase.GAME_OVER:
			parts.append("Run over")
	if _speed_text != "":
		parts.append(_speed_text)
	_phase_label.text = "   ".join(parts)
	_phase_label.add_theme_color_override("font_color", WAVE_COLOR if _run.phase == RunState.Phase.WAVE else MUTED_COLOR)


func _refresh_rumor() -> void:
	var names := _faction_names(_run.next_wave_factions)
	if _run.phase == RunState.Phase.WAVE and not _run.current_wave.is_empty():
		_rumor_label.text = "Fighting: " + " vs ".join(_faction_names(_run.current_wave.factions))
	elif _run.next_wave_factions.size() < 2:
		_rumor_label.text = "No armies left to march."
	elif _run.rumor_known:
		_rumor_label.text = "Next wave: %s (rumor)" % " vs ".join(names)
	else:
		_rumor_label.text = "Next wave: unknown. Hear rumors in town."


func _refresh_town_button() -> void:
	_town_button.text = "Go to Town (%d)" % _run.config.town_cost
	var reason := _season_check_for_town()
	_town_button.disabled = reason != ""
	_town_button.tooltip_text = reason if reason != "" else "Visit one town: buy, sell, donate, hear rumors."


func _season_check_for_town() -> String:
	if _run.phase != RunState.Phase.SEASON:
		return RunState.WAVE_IN_PROGRESS if _run.phase == RunState.Phase.WAVE else RunState.RUN_OVER
	if _run.energy < _run.config.town_cost:
		return "Ned is too tired for the trip."
	for faction_id in _run.factions:
		if _run.can_visit_town(faction_id) == "":
			return ""
	return "No town will have Ned."


## Fills the picker with seeds, or with repair materials when the house is selected.
func _rebuild_option_picker(for_house: bool) -> void:
	var previous := selected_option()
	_option_picker.clear()
	var keep_index := -1
	var preferred_index := -1
	if for_house:
		for material in RunState.REPAIR_MATERIALS:
			var count: int = _run.materials.get(material, 0)
			var index := _option_picker.item_count
			_option_picker.add_item("%s ×%d  (+%d HP)" % [Items.display_name(material), count, roundi(_run.house_repair_amount(material))])
			_option_picker.set_item_metadata(index, material)
			var affordable := count >= _run.config.house_repair_material_cost
			if material == previous and affordable:
				keep_index = index
			if affordable and preferred_index < 0:
				preferred_index = index
	else:
		for crop_id: StringName in _run.crops:
			var count: int = _run.seeds.get(crop_id, 0)
			if count <= 0:
				continue
			var crop := _run.crops[crop_id]
			var index := _option_picker.item_count
			_option_picker.add_item("%s seeds ×%d" % [crop.display_name, count])
			_option_picker.set_item_metadata(index, crop_id)
			var in_season := crop.plant_season == _run.season
			if crop_id == previous and in_season:
				keep_index = index
			if in_season and preferred_index < 0:
				preferred_index = index
	if _option_picker.item_count == 0:
		_option_picker.add_item("No seeds")
		_option_picker.set_item_metadata(0, &"")
		_option_picker.disabled = true
		_option_picker.select(0)
		return
	_option_picker.disabled = false
	_option_picker.select(keep_index if keep_index >= 0 else maxi(preferred_index, 0))


func _refresh_tile_panel() -> void:
	_till_button.text = "Till (%d)" % _run.action_cost(RunState.Action.TILL)
	_sow_button.text = "Sow (%d)" % _run.action_cost(RunState.Action.SOW)
	_harvest_button.text = "Harvest (%d)" % _run.action_cost(RunState.Action.HARVEST)
	_repair_button.text = "Repair (%d)" % _run.action_cost(RunState.Action.REPAIR)
	var tile := _run.field.get_tile(_selected)
	_rebuild_option_picker(tile != null and tile.state == TileModel.State.HOUSE)
	if tile == null:
		_tile_title.text = "Select a tile: click it, or walk onto it"
		for button in [_till_button, _sow_button, _harvest_button, _repair_button]:
			button.disabled = true
			button.tooltip_text = "Select a tile first."
		return
	_tile_title.text = tile.state_name()
	_update_button(_till_button, RunState.Action.TILL, &"")
	_update_button(_sow_button, RunState.Action.SOW, selected_option())
	_update_button(_harvest_button, RunState.Action.HARVEST, &"")
	_update_button(_repair_button, RunState.Action.REPAIR, selected_option())


func _update_button(button: Button, action: RunState.Action, option: StringName) -> void:
	var error := _run.check_action(action, _selected, option)
	button.disabled = error != ""
	button.tooltip_text = error if error != "" else "Costs %d energy." % _run.action_cost(action)


func _refresh_popup() -> void:
	if is_modal_open():
		_tile_popup.visible = false
		return
	_tile_popup.show_tile(_run, _run.field.get_tile(_hovered), _hover_mouse)


func _faction_names(ids: Array) -> PackedStringArray:
	var names: PackedStringArray = []
	for id in ids:
		names.append(_run.factions[id].display_name if _run.factions.has(id) else String(id))
	return names
