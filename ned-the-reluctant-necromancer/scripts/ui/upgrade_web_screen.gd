class_name UpgradeWebScreen
extends Control
## A skill web (GDD §13): the Tome or Ned's Almanac. Pages are laid out by their grid_position,
## one column per chapter or branch, with lines to the pages they grow from. Click a page to read
## it; the button on the right buys it. The owner (the HUD) says what each page costs and whether
## it can be bought, so this screen works for both trees.

signal learn_requested(node_id: StringName)
signal primary_pressed
signal secondary_pressed

enum Status { OWNED, READY, AVAILABLE, LOCKED }

const NODE_SIZE := Vector2(150, 58)
const HEADER_HEIGHT := 34.0
const MAX_ROW_HEIGHT := 130.0
const MUTED_COLOR := Color(0.7, 0.66, 0.58)
const ERROR_COLOR := Color(1.0, 0.58, 0.45)
const READY_TEXT_COLOR := Color(0.55, 0.9, 0.5)
const STYLE := {
	Status.OWNED: {"bg": Color(0.42, 0.34, 0.12), "border": Color(0.96, 0.78, 0.3)},
	Status.READY: {"bg": Color(0.2, 0.3, 0.16), "border": Color(0.55, 0.9, 0.5)},
	Status.AVAILABLE: {"bg": Color(0.3, 0.24, 0.16), "border": Color(0.6, 0.5, 0.35)},
	Status.LOCKED: {"bg": Color(0.15, 0.14, 0.12), "border": Color(0.3, 0.27, 0.22)},
}
const LINE_COLORS := {
	Status.OWNED: Color(0.96, 0.78, 0.3, 0.9),
	Status.AVAILABLE: Color(0.7, 0.6, 0.45, 0.7),
	Status.LOCKED: Color(0.35, 0.32, 0.27, 0.6),
}

## Escape triggers the primary button only when it just closes the screen.
var closable := true

var _nodes: Dictionary[StringName, UpgradeNode] = {}
var _owned: Array[StringName] = []
## node id -> "" if it can be bought now, otherwise why not.
var _check := Callable()
var _crops: Dictionary = {}
var _buttons: Dictionary[StringName, Button] = {}
var _selected: StringName = &""
var _secondary_confirm_text := ""
var _secondary_text := ""
var _secondary_armed := false

@onready var _title: Label = %Title
@onready var _currency: Label = %Currency
@onready var _subtitle: Label = %Subtitle
@onready var _web: Control = %Web
@onready var _node_name: Label = %NodeName
@onready var _node_chapter: Label = %NodeChapter
@onready var _node_effect: Label = %NodeEffect
@onready var _node_flavor: Label = %NodeFlavor
@onready var _node_cost: Label = %NodeCost
@onready var _node_status: Label = %NodeStatus
@onready var _buy_button: Button = %BuyButton
@onready var _note: Label = %Note
@onready var _primary: Button = %PrimaryButton
@onready var _secondary: Button = %SecondaryButton


func _ready() -> void:
	_web.draw.connect(_draw_links)
	_web.resized.connect(_layout)
	_buy_button.pressed.connect(func() -> void:
		if _selected != &"":
			learn_requested.emit(_selected))
	_primary.pressed.connect(func() -> void: primary_pressed.emit())
	_secondary.pressed.connect(_on_secondary)


## Shows a web. `check` is called with a node id and returns "" if it can be bought, or why not.
## `secondary_confirm_text`, if set, makes the secondary button ask "are you sure" first.
func open(title: String, subtitle: String, note: String, nodes: Dictionary[StringName, UpgradeNode],
		buy_label: String, primary_text: String, secondary_text := "", secondary_confirm_text := "") -> void:
	_title.text = title
	_subtitle.text = subtitle
	_note.text = note
	_buy_button.text = buy_label
	_primary.text = primary_text
	_secondary_text = secondary_text
	_secondary_confirm_text = secondary_confirm_text
	_secondary_armed = false
	_secondary.text = secondary_text
	_secondary.visible = secondary_text != ""
	if nodes != _nodes:
		_nodes = nodes
		_selected = &""
		_build_buttons()
	visible = true


## Redraws every page for what Ned owns now and what he can afford.
func update(owned: Array[StringName], currency_text: String, check: Callable, crops: Dictionary = {}) -> void:
	_owned = owned
	_check = check
	_crops = crops
	_currency.text = currency_text
	for node_id in _buttons:
		_style_button(_buttons[node_id], status_of(node_id), node_id == _selected)
	_show_detail()
	_web.queue_redraw()


func is_open() -> bool:
	return visible


func status_of(node_id: StringName) -> Status:
	if node_id in _owned:
		return Status.OWNED
	if _check.is_valid() and _check.call(node_id) == "":
		return Status.READY
	if _nodes.has(node_id) and _nodes[node_id].is_available(_owned):
		return Status.AVAILABLE
	return Status.LOCKED


func select(node_id: StringName) -> void:
	_selected = node_id
	for id in _buttons:
		_style_button(_buttons[id], status_of(id), id == _selected)
	_show_detail()


func selected() -> StringName:
	return _selected


func _unhandled_key_input(event: InputEvent) -> void:
	if visible and closable and event.is_pressed() and event is InputEventKey and event.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		primary_pressed.emit()


func _on_secondary() -> void:
	if _secondary_confirm_text != "" and not _secondary_armed:
		_secondary_armed = true
		_secondary.text = _secondary_confirm_text
		return
	_secondary_armed = false
	_secondary.text = _secondary_text
	secondary_pressed.emit()


# --- Layout ----------------------------------------------------------------

func _build_buttons() -> void:
	for child in _web.get_children():
		_web.remove_child(child)
		child.queue_free()
	_buttons.clear()
	for column in _columns():
		var header := Label.new()
		header.name = "Header%d" % column
		header.text = _chapter_of_column(column)
		header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		header.add_theme_font_size_override("font_size", 14)
		header.add_theme_color_override("font_color", Color(0.96, 0.78, 0.3))
		_web.add_child(header)
	for node_id in _nodes:
		var node := _nodes[node_id]
		var button := Button.new()
		button.name = String(node_id)
		button.text = node.display_name
		button.focus_mode = Control.FOCUS_NONE
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		button.custom_minimum_size = NODE_SIZE
		button.size = NODE_SIZE
		button.add_theme_font_size_override("font_size", 15)
		button.pressed.connect(select.bind(node_id))
		_web.add_child(button)
		_buttons[node_id] = button
	_layout()


func _layout() -> void:
	var columns := _columns()
	if columns.is_empty():
		return
	var column_width := _web.size.x / columns.size()
	for i in columns.size():
		var header := _web.get_node_or_null("Header%d" % columns[i]) as Label
		if header != null:
			header.position = Vector2(i * column_width, 0.0)
			header.size = Vector2(column_width, HEADER_HEIGHT)
	# Many columns: pages narrow down so neighbours never touch.
	var node_size := Vector2(minf(NODE_SIZE.x, column_width - 12.0), NODE_SIZE.y)
	for node_id in _buttons:
		var button := _buttons[node_id]
		button.custom_minimum_size = node_size
		button.size = node_size
		button.position = _center_of(node_id) - node_size / 2.0
	_web.queue_redraw()


func _center_of(node_id: StringName) -> Vector2:
	var columns := _columns()
	var column_width := _web.size.x / maxf(columns.size(), 1.0)
	var rows := 1.0
	for id in _nodes:
		rows = maxf(rows, _nodes[id].grid_position.y + 1.0)
	var row_height := minf((_web.size.y - HEADER_HEIGHT) / rows, MAX_ROW_HEIGHT)
	var grid := _nodes[node_id].grid_position
	return Vector2((grid.x - columns[0] + 0.5) * column_width, HEADER_HEIGHT + (grid.y + 0.5) * row_height)


func _columns() -> Array[int]:
	var columns: Array[int] = []
	for node_id in _nodes:
		var column := floori(_nodes[node_id].grid_position.x)
		if column not in columns:
			columns.append(column)
	columns.sort()
	return columns


func _chapter_of_column(column: int) -> String:
	for node_id in _nodes:
		if floori(_nodes[node_id].grid_position.x) == column:
			return _nodes[node_id].chapter
	return ""


func _draw_links() -> void:
	for node_id in _nodes:
		for required in _nodes[node_id].requires:
			if not _nodes.has(required):
				continue
			var color: Color = LINE_COLORS[Status.LOCKED]
			if required in _owned and node_id in _owned:
				color = LINE_COLORS[Status.OWNED]
			elif required in _owned:
				color = LINE_COLORS[Status.AVAILABLE]
			_web.draw_line(_center_of(required), _center_of(node_id), color, 3.0, true)


# --- Pages -----------------------------------------------------------------

func _style_button(button: Button, status: Status, is_selected: bool) -> void:
	for state in ["normal", "hover", "pressed"]:
		var box := StyleBoxFlat.new()
		box.bg_color = STYLE[status].bg.lightened(0.12 if state == "hover" else 0.0)
		box.border_color = Color(1, 1, 1) if is_selected else STYLE[status].border
		box.set_border_width_all(3 if is_selected else 2)
		box.set_corner_radius_all(8)
		box.content_margin_left = 6
		box.content_margin_right = 6
		button.add_theme_stylebox_override(state, box)
	var text_color := MUTED_COLOR if status == Status.LOCKED else Color(0.97, 0.94, 0.85)
	for color_name in ["font_color", "font_hover_color", "font_pressed_color"]:
		button.add_theme_color_override(color_name, text_color)


func _show_detail() -> void:
	var node: UpgradeNode = _nodes.get(_selected)
	_node_chapter.visible = node != null
	_node_effect.visible = node != null
	_node_flavor.visible = node != null
	_node_cost.visible = node != null
	if node == null:
		_node_name.text = "Choose a page"
		_node_status.text = "Click a page in the web to read it."
		_node_status.add_theme_color_override("font_color", MUTED_COLOR)
		_buy_button.disabled = true
		return
	_node_name.text = node.display_name
	_node_chapter.text = node.chapter
	_node_effect.text = node.effect_text
	_node_flavor.text = node.flavor_text
	_node_cost.text = "Cost: " + node.cost_text(_crops)
	var status := status_of(_selected)
	var reason: String = _check.call(_selected) if _check.is_valid() else ""
	match status:
		Status.OWNED:
			_node_status.text = "Learned."
			_node_status.add_theme_color_override("font_color", Color(0.96, 0.78, 0.3))
		Status.READY:
			_node_status.text = "Ready."
			_node_status.add_theme_color_override("font_color", READY_TEXT_COLOR)
		_:
			_node_status.text = reason
			_node_status.add_theme_color_override("font_color", ERROR_COLOR)
	_buy_button.disabled = status != Status.READY
