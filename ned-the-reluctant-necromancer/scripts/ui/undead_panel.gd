class_name UndeadPanel
extends PanelContainer
## Ned's undead at a glance (GDD §10): health, where each one is, and buttons to post it at the
## selected tile or hide it in the Crypt. Orders are free but only between waves.

signal post_requested(record_id: int)
signal hide_requested(record_id: int)

const MUTED_COLOR := Color(0.7, 0.66, 0.58)

var _run: RunState
var _selected := Vector2i(-1, -1)
var _refresh_queued := false

@onready var _title: Label = %Title
@onready var _list: VBoxContainer = %List
@onready var _note: Label = %Note


func setup(run: RunState) -> void:
	_run = run
	_run.undead_changed.connect(_queue_refresh)
	_run.souls_changed.connect(func(_souls: int) -> void: _queue_refresh())
	_run.phase_changed.connect(func(_phase: RunState.Phase) -> void: _queue_refresh())
	_run.tile_changed.connect(func(_coords: Vector2i) -> void: _queue_refresh())
	_refresh()


func set_selected_tile(coords: Vector2i) -> void:
	_selected = coords
	_queue_refresh()


func toggle() -> void:
	visible = not visible
	if visible:
		_refresh()


func _queue_refresh() -> void:
	if not _refresh_queued:
		_refresh_queued = true
		_refresh.call_deferred()


func _refresh() -> void:
	_refresh_queued = false
	if _run == null:
		return
	_title.text = "Undead   %d / %d control   ·   %d souls" % [_run.control_used(), _run.control_limit(), _run.souls]
	for child in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	if _run.undead.is_empty():
		_muted(_list, "Ned hasn't raised anything yet. Gather bones (Harvest) and souls (stand near the fighting), then Summon on a tile.")
	var in_season := _run.phase == RunState.Phase.SEASON
	var tile := _run.field.get_tile(_selected)
	var post_reason := ""
	if not in_season:
		post_reason = "Orders have to wait until the wave is over."
	elif tile == null:
		post_reason = "Select a tile first."
	elif tile.blocks_movement():
		post_reason = "Undead can't stand inside a building."
	for record in _run.undead:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var label := Label.new()
		label.text = "%s  %d/%d  ·  %s" % [record.data.display_name, ceili(record.hp), ceili(record.max_hp), record.describe_location()]
		if record.is_laborer():
			label.text += "  (laborer)"
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(label)
		var record_id := record.id
		var post := _button(row, "Post here", func() -> void: post_requested.emit(record_id))
		post.disabled = post_reason != "" or (record.post == _selected and not record.in_crypt)
		post.tooltip_text = post_reason if post_reason != "" else "Move it to the selected tile."
		var hide_reason := ""
		if not in_season:
			hide_reason = "Orders have to wait until the wave is over."
		elif record.in_crypt:
			hide_reason = "Already in the Crypt."
		elif _run.crypt_capacity() == 0:
			hide_reason = "Build a Crypt first."
		elif _run.crypt_occupancy() >= _run.crypt_capacity():
			hide_reason = "The Crypt is full."
		var hide_button := _button(row, "Hide", func() -> void: hide_requested.emit(record_id))
		hide_button.disabled = hide_reason != ""
		hide_button.tooltip_text = hide_reason if hide_reason != "" else "Hide it in the Crypt: no one sees it, but it won't fight."
		_list.add_child(row)
	if _run.crypt_capacity() > 0:
		_note.text = "Crypt: %d / %d hidden. Undead out on the field anger the factions that see them." % [_run.crypt_occupancy(), _run.crypt_capacity()]
	else:
		_note.text = "Undead out on the field anger the factions that see them. A Crypt (Build) can hide them."


func _button(row: HBoxContainer, text: String, on_pressed: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(on_pressed)
	row.add_child(button)
	return button


func _muted(list: VBoxContainer, text: String) -> void:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size = Vector2(420, 0)
	label.add_theme_color_override("font_color", MUTED_COLOR)
	list.add_child(label)
