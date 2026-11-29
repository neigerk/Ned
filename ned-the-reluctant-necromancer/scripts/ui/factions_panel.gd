class_name FactionsPanel
extends PanelContainer
## The reputation web at a glance (GDD §15.3): each faction's strength, what it thinks of Ned,
## and what it thinks of the other factions. Colored by tier.

const TIER_COLORS := {
	FactionLedger.Tier.ALLIED: Color(0.45, 0.9, 0.5),
	FactionLedger.Tier.FRIENDLY: Color(0.7, 0.9, 0.55),
	FactionLedger.Tier.NEUTRAL: Color(0.9, 0.88, 0.8),
	FactionLedger.Tier.WARY: Color(1.0, 0.72, 0.4),
	FactionLedger.Tier.HOSTILE: Color(1.0, 0.4, 0.35),
}
const ORDER: Array[StringName] = [&"humans", &"elves", &"orcs", &"dwarves"]

var _run: RunState
var _refresh_queued := false

@onready var _grid: GridContainer = %Grid


func setup(run: RunState) -> void:
	_run = run
	_run.ledger.reputation_changed.connect(func(_a: StringName, _b: StringName, _v: float) -> void: _queue_refresh())
	_run.ledger.strength_changed.connect(func(_f: StringName, _v: float) -> void: _queue_refresh())
	_run.ledger.faction_destroyed.connect(func(_f: StringName) -> void: _queue_refresh())
	_refresh()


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
	for child in _grid.get_children():
		_grid.remove_child(child)
		child.queue_free()
	var ids := _ordered_ids()
	_grid.columns = 3 + ids.size()
	_cell("", Color.WHITE)
	_cell("Strength", Color.WHITE)
	_cell("Ned", Color.WHITE)
	for other in ids:
		_cell("→ " + _run.factions[other].display_name, Color.WHITE)
	for id in ids:
		var faction := _run.factions[id]
		var alive := _run.ledger.is_alive(id)
		_cell(faction.display_name, faction.color.lightened(0.4))
		_cell(str(roundi(_run.ledger.strength[id])) if alive else "fallen", Color.WHITE if alive else Color(0.6, 0.6, 0.6))
		_opinion_cell(id, FactionLedger.NED, alive)
		for other in ids:
			if other == id:
				_cell("—", Color(0.5, 0.5, 0.5))
			else:
				_opinion_cell(id, other, alive)


func _opinion_cell(from_id: StringName, to_id: StringName, alive: bool) -> void:
	if not alive:
		_cell("", Color.WHITE)
		return
	var value := _run.ledger.reputation(from_id, to_id)
	var tier := _run.ledger.tier(from_id, to_id)
	var text := "%d" % roundi(value)
	if to_id == FactionLedger.NED:
		text += " " + FactionLedger.TIER_NAMES[tier]
	_cell(text, TIER_COLORS[tier])


func _cell(text: String, color: Color) -> void:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 14)
	label.add_theme_color_override("font_color", color)
	_grid.add_child(label)


func _ordered_ids() -> Array[StringName]:
	var result: Array[StringName] = []
	for id in ORDER:
		if _run.factions.has(id):
			result.append(id)
	for id in _run.factions:
		if not id in result:
			result.append(id)
	return result
