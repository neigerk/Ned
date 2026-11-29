class_name Hud
extends CanvasLayer
## Grey-box HUD for Milestone 0: season and energy, inventory, selected tile and its actions, End Season.
## Built in code to keep iteration quick; it can become a designed scene once the layout settles.

signal action_requested(action: RunState.Action, crop_id: StringName)
signal end_season_requested

const NO_TILE := Vector2i(-1, -1)
const TEXT_COLOR := Color(0.95, 0.92, 0.82)
const MUTED_COLOR := Color(0.7, 0.66, 0.58)
const ERROR_COLOR := Color(1.0, 0.58, 0.45)

var _run: RunState
var _selected := NO_TILE

var _season_label: Label
var _energy_bar: ProgressBar
var _energy_label: Label
var _gold_label: Label
var _seed_list: Label
var _harvest_list: Label
var _tile_title: Label
var _tile_detail: Label
var _till_button: Button
var _sow_button: Button
var _seed_picker: OptionButton
var _harvest_button: Button
var _message: Label
var _message_tween: Tween
var _banner: VBoxContainer
var _banner_title: Label
var _banner_subtitle: Label
var _banner_tween: Tween


func setup(run: RunState) -> void:
	_run = run
	_build()
	_run.energy_changed.connect(func(_current: int, _maximum: int) -> void: _refresh())
	_run.inventory_changed.connect(_refresh)
	_run.season_changed.connect(func(_season: Seasons.Season, _year: int) -> void: _refresh())
	_run.tile_changed.connect(func(coords: Vector2i) -> void:
		if coords == _selected:
			_refresh_tile_panel())
	_refresh()


func set_selected_tile(coords: Vector2i) -> void:
	_selected = coords
	_refresh_tile_panel()


func selected_seed() -> StringName:
	if _seed_picker.selected < 0:
		return &""
	var meta: Variant = _seed_picker.get_item_metadata(_seed_picker.selected)
	return meta if meta is StringName else &""


func show_message(text: String, is_error := false) -> void:
	_message.text = text
	_message.add_theme_color_override("font_color", ERROR_COLOR if is_error else TEXT_COLOR)
	if _message_tween:
		_message_tween.kill()
	_message.modulate.a = 1.0
	_message_tween = create_tween()
	_message_tween.tween_interval(2.6)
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


# --- Refresh ---------------------------------------------------------------

func _refresh() -> void:
	_season_label.text = "%s · Year %d" % [Seasons.display_name(_run.season), _run.year]
	_energy_bar.max_value = _run.max_energy
	_energy_bar.value = _run.energy
	_energy_label.text = "%d / %d" % [_run.energy, _run.max_energy]
	_gold_label.text = "Gold: %d" % _run.gold

	var seed_lines: PackedStringArray = []
	var harvest_lines: PackedStringArray = []
	for crop_id: StringName in _run.crops:
		var crop := _run.crops[crop_id]
		var seed_count: int = _run.seeds.get(crop_id, 0)
		if seed_count > 0:
			seed_lines.append("%s ×%d  (%s)" % [crop.display_name, seed_count, Seasons.display_name(crop.plant_season)])
		var crop_count: int = _run.harvested.get(crop_id, 0)
		if crop_count > 0:
			harvest_lines.append("%s ×%d  (%dg each)" % [crop.display_name, crop_count, crop.sell_value])
	_seed_list.text = "\n".join(seed_lines) if not seed_lines.is_empty() else "None"
	_harvest_list.text = "\n".join(harvest_lines) if not harvest_lines.is_empty() else "Nothing yet"

	_rebuild_seed_picker()
	_refresh_tile_panel()


## Keeps the chosen seed if it's still owned and in season, otherwise picks an in-season seed.
func _rebuild_seed_picker() -> void:
	var previous := selected_seed()
	_seed_picker.clear()
	var keep_index := -1
	var in_season_index := -1
	for crop_id: StringName in _run.crops:
		var count: int = _run.seeds.get(crop_id, 0)
		if count <= 0:
			continue
		var crop := _run.crops[crop_id]
		var index := _seed_picker.item_count
		_seed_picker.add_item("%s ×%d" % [crop.display_name, count])
		_seed_picker.set_item_metadata(index, crop_id)
		var in_season := crop.plant_season == _run.season
		if crop_id == previous and in_season:
			keep_index = index
		if in_season and in_season_index < 0:
			in_season_index = index
	if _seed_picker.item_count == 0:
		_seed_picker.add_item("No seeds")
		_seed_picker.set_item_metadata(0, &"")
		_seed_picker.disabled = true
		_seed_picker.select(0)
		return
	_seed_picker.disabled = false
	_seed_picker.select(keep_index if keep_index >= 0 else maxi(in_season_index, 0))


func _refresh_tile_panel() -> void:
	_till_button.text = "Till (%d)" % _run.action_cost(RunState.Action.TILL)
	_sow_button.text = "Sow (%d)" % _run.action_cost(RunState.Action.SOW)
	_harvest_button.text = "Harvest (%d)" % _run.action_cost(RunState.Action.HARVEST)
	var tile := _run.field.get_tile(_selected)
	if tile == null:
		_tile_title.text = "No tile selected"
		_tile_detail.text = "Left-click a tile on the field to see what Ned can do there."
		for button in [_till_button, _sow_button, _harvest_button]:
			button.disabled = true
			button.tooltip_text = "Select a tile first."
		return
	_tile_title.text = tile.state_name()
	_tile_detail.text = _describe(tile)
	_update_button(_till_button, RunState.Action.TILL, &"")
	_update_button(_sow_button, RunState.Action.SOW, selected_seed())
	_update_button(_harvest_button, RunState.Action.HARVEST, &"")


func _update_button(button: Button, action: RunState.Action, crop_id: StringName) -> void:
	var error := _run.check_action(action, _selected, crop_id)
	button.disabled = error != ""
	button.tooltip_text = error if error != "" else "Costs %d energy." % _run.action_cost(action)


func _describe(tile: TileModel) -> String:
	match tile.state:
		TileModel.State.WILD:
			return "Overgrown and untouched. Till it to get it ready for planting."
		TileModel.State.TILLED:
			return "Freshly tilled soil, ready for seeds."
		TileModel.State.SOWN:
			return "%s, growing (%d/%d). Grows one stage each time a wave ends." % [
				tile.crop.display_name, tile.stage, tile.crop.growth_stages]
		TileModel.State.MATURE:
			return "%s, ready to harvest! Worth %d gold in town." % [tile.crop.display_name, tile.crop.sell_value]
		TileModel.State.DESTROYED:
			return "A trampled, ruined crop. Harvest to clear it away."
		TileModel.State.HOUSE:
			return "Ned's house. \"A real bargain,\" the salesman said."
	return ""


# --- Construction ----------------------------------------------------------

func _build() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = _make_theme()
	add_child(root)

	# Top-left: season, energy, gold, inventory.
	var status := PanelContainer.new()
	root.add_child(status)
	_place(status, Vector2(0, 0), Vector2(16, 16), Control.GROW_DIRECTION_END, Control.GROW_DIRECTION_END)
	var status_box := VBoxContainer.new()
	status_box.add_theme_constant_override("separation", 6)
	status.add_child(status_box)
	_season_label = _label(status_box, "", 24)
	var energy_row := HBoxContainer.new()
	energy_row.add_theme_constant_override("separation", 8)
	status_box.add_child(energy_row)
	_label(energy_row, "Energy")
	_energy_bar = ProgressBar.new()
	_energy_bar.custom_minimum_size = Vector2(140, 18)
	_energy_bar.show_percentage = false
	_energy_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	energy_row.add_child(_energy_bar)
	_energy_label = _label(energy_row, "")
	_gold_label = _label(status_box, "")
	status_box.add_child(HSeparator.new())
	_label(status_box, "Seeds", 18)
	_seed_list = _label(status_box, "")
	_seed_list.add_theme_color_override("font_color", MUTED_COLOR)
	_label(status_box, "Harvested", 18)
	_harvest_list = _label(status_box, "")
	_harvest_list.add_theme_color_override("font_color", MUTED_COLOR)

	# Bottom-center: selected tile and its actions.
	var tile_panel := PanelContainer.new()
	root.add_child(tile_panel)
	_place(tile_panel, Vector2(0.5, 1), Vector2(0, -16), Control.GROW_DIRECTION_BOTH, Control.GROW_DIRECTION_BEGIN)
	var tile_box := VBoxContainer.new()
	tile_box.add_theme_constant_override("separation", 6)
	tile_panel.add_child(tile_box)
	_tile_title = _label(tile_box, "", 20)
	_tile_detail = _label(tile_box, "")
	_tile_detail.add_theme_color_override("font_color", MUTED_COLOR)
	_tile_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tile_detail.custom_minimum_size = Vector2(470, 44)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	tile_box.add_child(actions)
	_till_button = _button(actions, func() -> void: action_requested.emit(RunState.Action.TILL, &""))
	_sow_button = _button(actions, func() -> void: action_requested.emit(RunState.Action.SOW, selected_seed()))
	_seed_picker = OptionButton.new()
	_seed_picker.focus_mode = Control.FOCUS_NONE
	_seed_picker.custom_minimum_size = Vector2(170, 0)
	_seed_picker.item_selected.connect(func(_index: int) -> void: _refresh_tile_panel())
	actions.add_child(_seed_picker)
	_harvest_button = _button(actions, func() -> void: action_requested.emit(RunState.Action.HARVEST, &""))

	# Bottom-right: End Season.
	var end_button := _button(root, func() -> void: end_season_requested.emit())
	end_button.text = "End Season"
	end_button.tooltip_text = "Crops grow, the season changes, and Ned's energy refills."
	end_button.custom_minimum_size = Vector2(190, 60)
	end_button.add_theme_font_size_override("font_size", 20)
	_place(end_button, Vector2(1, 1), Vector2(-16, -16), Control.GROW_DIRECTION_BEGIN, Control.GROW_DIRECTION_BEGIN)

	# Top-right: controls help.
	var help := _label(root, "WASD / Arrows: move Ned\nLeft-click: select tile   Right-click: walk\n1 Till   2 Sow   3 Harvest\nEnter: End Season   Esc: deselect", 13)
	help.add_theme_color_override("font_color", MUTED_COLOR)
	help.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_outline(help, 4)
	_place(help, Vector2(1, 0), Vector2(-16, 16), Control.GROW_DIRECTION_BEGIN, Control.GROW_DIRECTION_END)

	# Top-center: short feedback messages.
	_message = _label(root, "", 20)
	_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_message.modulate.a = 0.0
	_outline(_message, 8)
	_place(_message, Vector2(0.5, 0), Vector2(0, 20), Control.GROW_DIRECTION_BOTH, Control.GROW_DIRECTION_END)

	# Center: season banner.
	_banner = VBoxContainer.new()
	_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner.modulate.a = 0.0
	root.add_child(_banner)
	_place(_banner, Vector2(0.5, 0.16), Vector2.ZERO, Control.GROW_DIRECTION_BOTH, Control.GROW_DIRECTION_BOTH)
	_banner_title = _label(_banner, "", 60)
	_banner_subtitle = _label(_banner, "", 20)
	for label in [_banner_title, _banner_subtitle]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_outline(label, 10)


func _make_theme() -> Theme:
	var theme := Theme.new()
	theme.default_font_size = 16
	theme.set_color("font_color", "Label", TEXT_COLOR)

	var panel := StyleBoxFlat.new()
	panel.bg_color = Color(0.1, 0.09, 0.07, 0.88)
	panel.border_color = Color(0.45, 0.37, 0.25)
	panel.set_border_width_all(2)
	panel.set_corner_radius_all(8)
	panel.set_content_margin_all(12)
	theme.set_stylebox("panel", "PanelContainer", panel)

	var bar_bg := StyleBoxFlat.new()
	bar_bg.bg_color = Color(0.25, 0.21, 0.16)
	bar_bg.set_corner_radius_all(4)
	theme.set_stylebox("background", "ProgressBar", bar_bg)
	var bar_fill := StyleBoxFlat.new()
	bar_fill.bg_color = Color(0.96, 0.78, 0.3)
	bar_fill.set_corner_radius_all(4)
	theme.set_stylebox("fill", "ProgressBar", bar_fill)

	var states := {
		"normal": Color(0.32, 0.25, 0.16),
		"hover": Color(0.42, 0.33, 0.21),
		"pressed": Color(0.22, 0.17, 0.11),
		"disabled": Color(0.2, 0.18, 0.15, 0.85),
	}
	for type_name in ["Button", "OptionButton"]:
		for state: String in states:
			var box := StyleBoxFlat.new()
			box.bg_color = states[state]
			box.border_color = Color(0.55, 0.45, 0.3) if state != "disabled" else Color(0.3, 0.27, 0.22)
			box.set_border_width_all(1)
			box.set_corner_radius_all(6)
			box.content_margin_left = 12
			box.content_margin_right = 12
			box.content_margin_top = 6
			box.content_margin_bottom = 6
			theme.set_stylebox(state, type_name, box)
		theme.set_color("font_color", type_name, TEXT_COLOR)
		theme.set_color("font_hover_color", type_name, Color.WHITE)
		theme.set_color("font_disabled_color", type_name, Color(0.5, 0.47, 0.42))
	return theme


## Pins a control to an anchor point and lets it grow from there to fit its contents.
func _place(control: Control, anchor: Vector2, offset: Vector2, grow_h: Control.GrowDirection, grow_v: Control.GrowDirection) -> void:
	control.anchor_left = anchor.x
	control.anchor_right = anchor.x
	control.anchor_top = anchor.y
	control.anchor_bottom = anchor.y
	control.grow_horizontal = grow_h
	control.grow_vertical = grow_v
	control.offset_left = offset.x
	control.offset_right = offset.x
	control.offset_top = offset.y
	control.offset_bottom = offset.y


func _label(parent: Node, text: String, font_size := 0) -> Label:
	var label := Label.new()
	label.text = text
	if font_size > 0:
		label.add_theme_font_size_override("font_size", font_size)
	parent.add_child(label)
	return label


func _button(parent: Node, on_pressed: Callable) -> Button:
	var button := Button.new()
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(on_pressed)
	parent.add_child(button)
	return button


func _outline(label: Label, size: int) -> void:
	label.add_theme_constant_override("outline_size", size)
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
