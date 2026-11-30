class_name Hud
extends CanvasLayer
## The HUD (scenes/ui/hud.tscn): season, energy, health, mana, inventory, souls and undead, the
## next-wave rumor, the selected tile's actions (between waves) or Ned's spells (during waves),
## the tile hover popup, the town screen, the factions and undead panels, wave status, the
## end-of-run screen, and the two skill webs (Ned's Almanac during a run, the Tome between runs).
## Layout lives in the scene; this script fills it in.
## Runs while the game is paused (process mode ALWAYS, set in main.tscn).

signal action_requested(action: RunState.Action, option: StringName)
signal end_season_requested
signal restart_requested
signal town_requested
signal town_chosen(faction_id: StringName)
signal town_closed
signal undead_post_requested(record_id: int)
signal undead_hide_requested(record_id: int)
signal almanac_learn_requested(node_id: StringName)
signal tome_unlock_requested(node_id: StringName)
signal give_up_requested
## A spell button was clicked: aim it at the field next.
signal spell_requested(spell_id: StringName)
## Pause menu choices (Esc with nothing selected).
signal resume_requested
signal main_menu_requested
signal quit_requested

## Which web the web screen is showing. TOME_READ is browsing during a run; TOME_WRITE is after death.
enum WebMode { NONE, ALMANAC, TOME_READ, TOME_WRITE }

const NO_TILE := Vector2i(-1, -1)
const TEXT_COLOR := Color(0.95, 0.92, 0.82)
const MUTED_COLOR := Color(0.7, 0.66, 0.58)
const ERROR_COLOR := Color(1.0, 0.58, 0.45)
const WAVE_COLOR := Color(1.0, 0.75, 0.4)
const THEME := preload("res://ui/theme.tres")

var _run: RunState
var _selected := NO_TILE
var _hovered := NO_TILE
var _hover_mouse := Vector2.ZERO
var _wave_text := ""
var _speed_text := ""
var _message_tween: Tween
var _banner_tween: Tween
## The choice menu (seeds, repair materials, buildings, undead) and what it's choosing for.
var _menu := PopupMenu.new()
var _menu_action: RunState.Action
var _menu_options: Array[StringName] = []
var _meta: MetaProgress
var _tome: Dictionary[StringName, UpgradeNode] = {}
var _web_mode := WebMode.NONE
## Soul Ink the run that just ended paid into the Tome.
var _ink_earned := 0
## spell id -> its button on the spell bar.
var _spell_buttons: Dictionary[StringName, Button] = {}
## The spell waiting for a click on the field (&"" when none).
var _aiming: StringName = &""

@onready var _season_label: Label = %SeasonLabel
@onready var _phase_label: Label = %PhaseLabel
@onready var _energy_bar: ProgressBar = %EnergyBar
@onready var _energy_value: Label = %EnergyValue
@onready var _ned_bar: ProgressBar = %NedBar
@onready var _ned_value: Label = %NedValue
@onready var _house_bar: ProgressBar = %HouseBar
@onready var _house_value: Label = %HouseValue
@onready var _mana_name: Label = %ManaName
@onready var _mana_bar: ProgressBar = %ManaBar
@onready var _mana_value: Label = %ManaValue
@onready var _gold_label: Label = %GoldLabel
@onready var _necro_label: Label = %NecroLabel
@onready var _rumor_label: Label = %RumorLabel
@onready var _seed_list: Label = %SeedList
@onready var _harvest_list: Label = %HarvestList
@onready var _material_list: Label = %MaterialList
@onready var _action_panel: PanelContainer = %ActionPanel
@onready var _tile_title: Label = %TileTitle
@onready var _till_button: Button = %TillButton
@onready var _sow_button: Button = %SowButton
@onready var _harvest_button: Button = %HarvestButton
@onready var _repair_button: Button = %RepairButton
@onready var _build_button: Button = %BuildButton
@onready var _summon_button: Button = %SummonButton
@onready var _undead_button: Button = %UndeadButton
@onready var _factions_button: Button = %FactionsButton
@onready var _town_button: Button = %TownButton
@onready var _end_button: Button = %EndSeasonButton
@onready var _factions_panel: FactionsPanel = %FactionsPanel
@onready var _undead_panel: UndeadPanel = %UndeadPanel
@onready var _message: Label = %MessageLabel
@onready var _banner: Control = %Banner
@onready var _banner_title: Label = %BannerTitle
@onready var _banner_subtitle: Label = %BannerSubtitle
@onready var _tile_popup: TilePopup = %TilePopup
@onready var _town_screen: TownScreen = %TownScreen
@onready var _run_over: Control = %RunOver
@onready var _pause_menu: Control = %PauseMenu
@onready var _run_over_title: Label = %RunOverTitle
@onready var _run_over_reason: Label = %RunOverReason
@onready var _run_over_stats: Label = %RunOverStats
@onready var _run_over_hint: Label = %RunOverHint
@onready var _run_over_ink: Label = %RunOverInk
@onready var _web_screen: UpgradeWebScreen = %WebScreen
@onready var _almanac_button: Button = %AlmanacButton
@onready var _tome_button: Button = %TomeButton
@onready var _spell_panel: PanelContainer = %SpellPanel
@onready var _spell_hint: Label = %SpellHint
@onready var _spell_row: HBoxContainer = %SpellButtons


func setup(run: RunState) -> void:
	_run = run
	_menu.theme = THEME
	_menu.id_pressed.connect(_on_menu_chosen)
	add_child(_menu)
	_till_button.pressed.connect(func() -> void: trigger_action(RunState.Action.TILL))
	_sow_button.pressed.connect(func() -> void: trigger_action(RunState.Action.SOW))
	_harvest_button.pressed.connect(func() -> void: trigger_action(RunState.Action.HARVEST))
	_repair_button.pressed.connect(func() -> void: trigger_action(RunState.Action.REPAIR))
	_build_button.pressed.connect(func() -> void: trigger_action(RunState.Action.BUILD))
	_summon_button.pressed.connect(func() -> void: trigger_action(RunState.Action.SUMMON))
	_end_button.pressed.connect(func() -> void: end_season_requested.emit())
	%ResumeButton.pressed.connect(func() -> void: resume_requested.emit())
	%MainMenuButton.pressed.connect(func() -> void: main_menu_requested.emit())
	%QuitButton.pressed.connect(func() -> void: quit_requested.emit())
	_town_button.pressed.connect(func() -> void: town_requested.emit())
	_factions_button.pressed.connect(toggle_factions_panel)
	_undead_button.pressed.connect(toggle_undead_panel)
	%RetryButton.pressed.connect(func() -> void: open_tome(true))
	_almanac_button.pressed.connect(toggle_almanac)
	_tome_button.pressed.connect(func() -> void: open_tome(false))
	_web_screen.learn_requested.connect(_on_web_learn)
	_web_screen.primary_pressed.connect(_on_web_primary)
	_web_screen.secondary_pressed.connect(func() -> void:
		close_web()
		give_up_requested.emit())
	_town_screen.setup(run)
	_town_screen.town_chosen.connect(func(faction_id: StringName) -> void: town_chosen.emit(faction_id))
	_town_screen.closed.connect(func() -> void: town_closed.emit())
	_factions_panel.setup(run)
	_undead_panel.setup(run)
	_undead_panel.post_requested.connect(func(record_id: int) -> void: undead_post_requested.emit(record_id))
	_undead_panel.hide_requested.connect(func(record_id: int) -> void: undead_hide_requested.emit(record_id))

	_run.energy_changed.connect(func(_current: int, _maximum: int) -> void: _refresh())
	_run.inventory_changed.connect(_refresh)
	_run.season_changed.connect(func(_season: Seasons.Season, _year: int) -> void: _refresh())
	_run.phase_changed.connect(func(_phase: RunState.Phase) -> void: _refresh())
	_run.town_changed.connect(func(_faction_id: StringName) -> void: _refresh())
	_run.undead_changed.connect(_refresh)
	_run.almanac_changed.connect(_refresh)
	_run.inventory_changed.connect(refresh_web)
	_run.souls_changed.connect(func(_souls: int) -> void: _refresh_necromancy())
	_run.mana_changed.connect(func(_current: float, _maximum: float) -> void:
		_refresh_necromancy()
		_refresh_spells())
	_run.buildings_changed.connect(_refresh)
	_build_spell_buttons()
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
	_undead_panel.set_selected_tile(coords)
	_refresh_tile_panel()


## Runs an action on the selected tile. Actions that need a choice (which seed, which material,
## which building, which undead) open a small menu first.
func trigger_action(action: RunState.Action) -> void:
	var tile := _run.field.get_tile(_selected)
	match action:
		RunState.Action.SOW:
			_open_menu(action, _seed_choices(), _sow_button)
		RunState.Action.BUILD:
			_open_menu(action, _building_choices(), _build_button)
		RunState.Action.SUMMON:
			_open_menu(action, _undead_choices(), _summon_button)
		RunState.Action.REPAIR:
			if tile != null and tile.state == TileModel.State.HOUSE:
				_open_menu(action, _repair_choices(), _repair_button)
			else:
				action_requested.emit(action, &"")
		_:
			action_requested.emit(action, &"")


func is_menu_open() -> bool:
	return _menu.visible


## Updates the hover popup for the tile under the mouse (NO_TILE hides it).
func set_hovered_tile(coords: Vector2i, mouse_position: Vector2) -> void:
	_hovered = coords
	_hover_mouse = mouse_position
	_refresh_popup()


## True while a window (the town) is covering the field and should take the player's input.
func is_modal_open() -> bool:
	return _town_screen.is_open() or _run_over.visible or _web_screen.is_open() or _pause_menu.visible


func open_pause_menu() -> void:
	_menu.hide()
	_tile_popup.visible = false
	_pause_menu.visible = true


func close_pause_menu() -> void:
	_pause_menu.visible = false


func is_pause_menu_open() -> bool:
	return _pause_menu.visible


## Escape closes the pause menu again (it opened with Escape too).
func _unhandled_key_input(event: InputEvent) -> void:
	if _pause_menu.visible and event.is_pressed() and not event.is_echo() and event is InputEventKey 			and (event as InputEventKey).keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		resume_requested.emit()


## The Tome lives outside the run (GameState), so it's handed over separately.
func setup_meta(meta: MetaProgress, tome: Dictionary[StringName, UpgradeNode]) -> void:
	_meta = meta
	_tome = tome
	_meta.changed.connect(refresh_web)


# --- Skill webs (GDD §13) ----------------------------------------------------

## Ned's Almanac: this run's farming know-how, bought with crops (between waves only).
func toggle_almanac() -> void:
	if _web_mode == WebMode.ALMANAC:
		close_web()
		return
	if _run.phase != RunState.Phase.SEASON:
		show_message("Ned can only study his Almanac between waves.", true)
		return
	_close_side_windows()
	_web_mode = WebMode.ALMANAC
	_web_screen.closable = true
	_web_screen.open("Ned's Almanac",
		"Ned's farming know-how, learned in this life. Pay with crops he grew. All of it is forgotten when he dies.",
		"Learning a page opens up the pages connected to it.", _run.almanac, "Learn", "Close")
	refresh_web()


## The Tome. After death (`at_run_end`) Ned writes pages with Soul Ink and then wakes up again;
## during a run he can only read it, or give up and let it take him.
func open_tome(at_run_end: bool) -> void:
	if _meta == null:
		return
	if not at_run_end and _run.phase != RunState.Phase.SEASON:
		show_message("The Tome stays shut while the armies fight.", true)
		return
	_close_side_windows()
	_run_over.visible = false
	_web_mode = WebMode.TOME_WRITE if at_run_end else WebMode.TOME_READ
	_web_screen.closable = not at_run_end
	if at_run_end:
		_web_screen.open("The Tome", "His body forgets, but the book remembers. Pages written here last forever.",
			"This life earned %d Soul Ink. Writing a page opens up the pages connected to it." % _ink_earned,
			_tome, "Write in the Tome", "Wake Up")
	else:
		_web_screen.open("The Tome", "Ned can only write in the Tome between lives. These pages last forever.",
			"Life %d. Hopeless? Ned can let the Tome take him now and keep this life's Soul Ink (%d so far)." % [
				_meta.runs_finished + 1, _run.soul_ink_earned()], _tome, "Write in the Tome", "Close",
			"Let the Tome take me", "Really? Click again to end this life")
	refresh_web()


func close_web() -> void:
	_web_mode = WebMode.NONE
	_web_screen.visible = false


func is_web_open() -> bool:
	return _web_screen.is_open()


func web_mode() -> WebMode:
	return _web_mode


## Redraws the open web for what Ned owns and can afford right now.
func refresh_web() -> void:
	match _web_mode:
		WebMode.ALMANAC:
			_web_screen.update(_run.almanac_owned, _almanac_currency_text(), _run.check_almanac, _run.crops)
		WebMode.TOME_READ:
			_web_screen.update(_meta.unlocked, "Soul Ink: %d" % _meta.soul_ink, func(node_id: StringName) -> String:
				var reason := _meta.check_unlock(_tome.get(node_id))
				return reason if reason != "" else "Pages are written between lives, after Ned dies.")
		WebMode.TOME_WRITE:
			_web_screen.update(_meta.unlocked, "Soul Ink: %d" % _meta.soul_ink, func(node_id: StringName) -> String:
				return _meta.check_unlock(_tome.get(node_id)))


func _almanac_currency_text() -> String:
	var parts: PackedStringArray = ["Gold %d" % _run.gold]
	for crop_id: StringName in _run.crops:
		var count: int = _run.harvested.get(crop_id, 0)
		if count > 0:
			parts.append("%s %d" % [_run.crops[crop_id].display_name, count])
	return "   ".join(parts)


func _on_web_learn(node_id: StringName) -> void:
	match _web_mode:
		WebMode.ALMANAC:
			almanac_learn_requested.emit(node_id)
		WebMode.TOME_WRITE:
			tome_unlock_requested.emit(node_id)


func _on_web_primary() -> void:
	if _web_mode == WebMode.TOME_WRITE:
		restart_requested.emit()  # "Wake Up": back to the first spring.
	else:
		close_web()


func _close_side_windows() -> void:
	_menu.hide()
	_tile_popup.visible = false
	_town_screen.visible = false


func open_town_picker() -> void:
	_tile_popup.visible = false
	_town_screen.open_picker()


func close_town_screen() -> void:
	_town_screen.visible = false


func open_town_market() -> void:
	_town_screen.open_market()


func toggle_factions_panel() -> void:
	_undead_panel.visible = false
	_factions_panel.toggle()


func toggle_undead_panel() -> void:
	_factions_panel.visible = false
	_undead_panel.toggle()


func is_undead_panel_open() -> bool:
	return _undead_panel.visible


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
	_message_tween.tween_interval(3.5)
	_message_tween.tween_property(_message, "modulate:a", 0.0, 0.6)


func show_banner(title: String, subtitle: String) -> void:
	_banner_title.text = title
	_banner_subtitle.text = subtitle
	if _banner_tween:
		_banner_tween.kill()
	_banner.modulate.a = 0.0
	_banner_tween = create_tween()
	_banner_tween.tween_property(_banner, "modulate:a", 1.0, 0.35)
	_banner_tween.tween_interval(1.8)
	_banner_tween.tween_property(_banner, "modulate:a", 0.0, 0.7)


## `ink` is the Soul Ink this run paid into the Tome.
func show_run_over(won: bool, reason: String, ink: int) -> void:
	_close_side_windows()
	close_web()
	_ink_earned = ink
	_run_over_title.text = "Victory!" if won else "Game Over"
	_run_over_reason.text = reason
	_run_over_stats.text = "Ned survived %d wave%s and made it to %s of Year %d." % [
		_run.waves_survived, "" if _run.waves_survived == 1 else "s",
		Seasons.display_name(_run.season), _run.year]
	var lines: PackedStringArray = []
	for line in _run.soul_ink_breakdown():
		lines.append("%s = %d" % [line.label, line.amount])
	if lines.is_empty():
		lines.append("Nothing worth remembering this time.")
	_run_over_ink.text = "+%d Soul Ink\n%s" % [ink, "\n".join(lines)]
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


## For the smoke test: an action button's label and whether it can be pressed.
func action_text(action: RunState.Action) -> String:
	return _action_button(action).text


func is_action_enabled(action: RunState.Action) -> bool:
	return not _action_button(action).disabled


func _action_button(action: RunState.Action) -> Button:
	var buttons := [_till_button, _sow_button, _harvest_button, _repair_button, _build_button, _summon_button]
	return buttons[action]


func is_spell_panel_shown() -> bool:
	return _spell_panel.visible


# --- Spell bar (GDD §10.5) ---------------------------------------------------

## The spells Ned knows this run, in the order of their number keys during a wave.
func known_spells() -> Array[SpellData]:
	return _run.known_spells()


## Highlights the spell waiting for a click on the field (&"" for none).
func set_aiming(spell_id: StringName) -> void:
	_aiming = spell_id
	_refresh_spells()


func _build_spell_buttons() -> void:
	for child in _spell_row.get_children():
		_spell_row.remove_child(child)
		child.queue_free()
	_spell_buttons.clear()
	var number := 1
	for spell in known_spells():
		var button := Button.new()
		button.focus_mode = Control.FOCUS_NONE
		button.text = "%d  %s (%d)" % [number, spell.display_name, roundi(spell.mana_cost)]
		button.add_theme_color_override("font_color", spell.color.lightened(0.45))
		var spell_id := spell.id
		button.pressed.connect(func() -> void: spell_requested.emit(spell_id))
		_spell_row.add_child(button)
		_spell_buttons[spell.id] = button
		number += 1
	_refresh_spells()


func _refresh_spells() -> void:
	if known_spells().size() != _spell_buttons.size():
		_build_spell_buttons()  # A page taught a new spell.
		return
	for spell_id in _spell_buttons:
		var button := _spell_buttons[spell_id]
		var spell: SpellData = _run.spells[spell_id]
		var reason := _run.check_spell(spell_id)
		button.disabled = reason != ""
		button.tooltip_text = "%s\n%s" % [spell.description, reason] if reason != "" else spell.description
		button.modulate = Color(1.3, 1.3, 1.3) if spell_id == _aiming else Color.WHITE
	if _aiming != &"" and _run.spells.has(_aiming):
		_spell_hint.text = "%s: click the field to cast. Right-click or Esc to cancel." % _run.spells[_aiming].display_name
	else:
		_spell_hint.text = "Spells: press a number to cast at the cursor, or click one and then the field."


# --- Choice menus ------------------------------------------------------------

## Each choice: [label, option id, reason it's unavailable ("" if available)].
func _open_menu(action: RunState.Action, choices: Array, anchor: Button) -> void:
	if _run.field.get_tile(_selected) == null:
		show_message("Select a tile first.", true)
		return
	if choices.is_empty():
		show_message("There's nothing to choose from.", true)
		return
	_menu.clear()
	_menu_options.clear()
	_menu_action = action
	for i in choices.size():
		var choice: Array = choices[i]
		_menu.add_item(choice[0], i)
		_menu.set_item_disabled(i, choice[2] != "")
		_menu.set_item_tooltip(i, choice[2])
		_menu_options.append(choice[1])
	_menu.reset_size()
	var rect := anchor.get_global_rect()
	_menu.position = Vector2i(roundi(rect.position.x), roundi(rect.position.y - _menu.size.y - 6))
	_menu.popup()


func _on_menu_chosen(index: int) -> void:
	if index >= 0 and index < _menu_options.size():
		action_requested.emit(_menu_action, _menu_options[index])


func _seed_choices() -> Array:
	var choices: Array = []
	for crop_id: StringName in _run.crops:
		var count: int = _run.seeds.get(crop_id, 0)
		if count <= 0:
			continue
		var crop := _run.crops[crop_id]
		var reason := _run.check_action(RunState.Action.SOW, _selected, crop_id)
		choices.append(["%s seeds ×%d  (%s)" % [crop.display_name, count, Seasons.display_name(crop.plant_season)], crop_id, reason])
	if choices.is_empty():
		choices.append(["No seeds. Buy some in town.", &"", "No seeds."])
	return choices


func _repair_choices() -> Array:
	var choices: Array = []
	for material in RunState.REPAIR_MATERIALS:
		var count: int = _run.materials.get(material, 0)
		var label := "%s ×%d  →  +%d HP  (uses %d)" % [Items.display_name(material), count,
			roundi(_run.house_repair_amount(material)), _run.config.house_repair_material_cost]
		choices.append([label, material, _run.check_action(RunState.Action.REPAIR, _selected, material)])
	return choices


## On the house: its Bone Renovations. Anywhere else: the buildings. Locked ones say which Tome page teaches them.
func _building_choices() -> Array:
	var choices: Array = []
	var tile := _run.field.get_tile(_selected)
	var on_house := tile != null and tile.state == TileModel.State.HOUSE
	for building_id: StringName in _run.buildings:
		var building := _run.buildings[building_id]
		if building.obstacle or building.is_renovation() != on_house:
			continue
		if on_house and building.renovation_stage <= _run.renovation_stage:
			continue  # Already built.
		var label := "%s  (%s)" % [building.display_name, building.cost_text()]
		if building.soul_upkeep > 0:
			label += "  ·  %d soul/season" % building.soul_upkeep
		choices.append([label, building_id, _locked_reason(building.unlock_id,
			_run.check_action(RunState.Action.BUILD, _selected, building_id))])
	if choices.is_empty() and on_house:
		choices.append(["The house is as bony as it gets.", &"", "Nothing left to build."])
	return choices


func _undead_choices() -> Array:
	var choices: Array = []
	for undead_id: StringName in _run.undead_types:
		var undead_type := _run.undead_types[undead_id]
		if not undead_type.summonable:
			continue
		var role := "laborer" if undead_type.is_laborer() else "fighter"
		choices.append(["%s  (%s)  ·  %s" % [undead_type.display_name, role, undead_type.recipe_text()], undead_id,
			_locked_reason(undead_type.unlock_id, _run.check_action(RunState.Action.SUMMON, _selected, undead_id))])
	return choices


## Names the Tome page that teaches locked content, instead of the generic message.
func _locked_reason(unlock_id: StringName, reason: String) -> String:
	if reason == RunState.LOCKED_TEXT and _tome.has(unlock_id):
		return "Write \"%s\" in the Tome to learn this." % _tome[unlock_id].display_name
	return reason


# --- Refresh ---------------------------------------------------------------

func _refresh() -> void:
	_season_label.text = "%s · Year %d" % [Seasons.display_name(_run.season), _run.year]
	_energy_bar.max_value = _run.max_energy
	_energy_bar.value = _run.energy
	_energy_value.text = "%d / %d" % [_run.energy, _run.max_energy]
	_gold_label.text = "Gold: %d" % _run.gold
	_refresh_health()
	_refresh_necromancy()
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
	_action_panel.visible = in_season  # Seasonal actions only make sense between waves...
	_spell_panel.visible = _run.phase == RunState.Phase.WAVE and not _spell_buttons.is_empty()  # ...spells during them.
	if _run.phase != RunState.Phase.WAVE:
		_aiming = &""
	_refresh_spells()
	if not in_season:
		_menu.hide()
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


func _refresh_necromancy() -> void:
	_necro_label.text = "Souls: %d   Undead: %d / %d" % [_run.souls, _run.control_used(), _run.control_limit()]
	var in_wave := _run.phase == RunState.Phase.WAVE
	for control in [_mana_name, _mana_bar, _mana_value]:
		control.visible = in_wave
	_mana_bar.max_value = _run.config.max_mana
	_mana_bar.value = _run.mana
	_mana_value.text = "%d / %d" % [floori(_run.mana), roundi(_run.config.max_mana)]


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
	_town_button.text = "Go to Town (%d)" % _run.town_cost()
	var reason := _season_check_for_town()
	_town_button.disabled = reason != ""
	_town_button.tooltip_text = reason if reason != "" else "Visit one town: buy, sell, donate, hear rumors."


func _season_check_for_town() -> String:
	if _run.phase != RunState.Phase.SEASON:
		return RunState.WAVE_IN_PROGRESS if _run.phase == RunState.Phase.WAVE else RunState.RUN_OVER
	if _run.energy < _run.town_cost():
		return "Ned is too tired for the trip."
	for faction_id in _run.factions:
		if _run.can_visit_town(faction_id) == "":
			return ""
	return "No town will have Ned."


func _refresh_tile_panel() -> void:
	_till_button.text = "Till (%d)" % _run.action_cost(RunState.Action.TILL)
	_sow_button.text = "Sow... (%d)" % _run.action_cost(RunState.Action.SOW)
	_harvest_button.text = "Harvest (%d)" % _run.action_cost(RunState.Action.HARVEST)
	_repair_button.text = "Repair (%d)" % _run.action_cost(RunState.Action.REPAIR, _selected)  # "Clear" on a boulder or log.
	_build_button.text = "Build... (%d)" % _run.action_cost(RunState.Action.BUILD)
	_summon_button.text = "Summon... (%d)" % _run.action_cost(RunState.Action.SUMMON)
	var tile := _run.field.get_tile(_selected)
	var buttons := [_till_button, _sow_button, _harvest_button, _repair_button, _build_button, _summon_button]
	if tile == null:
		_tile_title.text = "Select a tile: click it, or walk onto it"
		for button in buttons:
			button.disabled = true
			button.tooltip_text = "Select a tile first."
		return
	_tile_title.text = tile.state_name()
	if tile.state == TileModel.State.STRUCTURE and tile.building.obstacle:
		_repair_button.text = "Clear (%d)" % _run.action_cost(RunState.Action.REPAIR, _selected)
	_update_button(_till_button, RunState.Action.TILL, [&""])
	_update_button(_harvest_button, RunState.Action.HARVEST, [&""])
	_update_button(_sow_button, RunState.Action.SOW, _run.crops.keys())
	var buildable: Array = _run.buildings.keys().filter(func(id: StringName) -> bool: return not _run.buildings[id].obstacle)
	_update_button(_build_button, RunState.Action.BUILD, buildable)
	if _build_button.disabled and _run.check_build_site(_selected) == "":
		# Nothing affordable yet, but the menu still opens so the player can see the costs and plan.
		_build_button.disabled = false
		_build_button.tooltip_text = "Nothing Ned can build yet. Open to see what each building needs."
	_update_button(_summon_button, RunState.Action.SUMMON, _run.undead_types.keys())
	var repair_options: Array = RunState.REPAIR_MATERIALS.duplicate() if tile.state == TileModel.State.HOUSE else [&""]
	_update_button(_repair_button, RunState.Action.REPAIR, repair_options)


## A button is enabled if any of its options is possible; otherwise its tooltip says why not.
func _update_button(button: Button, action: RunState.Action, options: Array) -> void:
	var first_error := ""
	for option in options:
		var error := _run.check_action(action, _selected, option)
		if error == "":
			button.disabled = false
			button.tooltip_text = "Costs %d energy." % _run.action_cost(action, _selected)
			return
		if first_error == "":
			first_error = error
	button.disabled = true
	button.tooltip_text = first_error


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
