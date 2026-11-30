class_name UpgradeNode
extends Resource
## One node in a skill web: the Tome (permanent, paid in Soul Ink) or Ned's Almanac (this run only,
## paid mostly in crops). GDD §13. One .tres per node in res://data/tome/ or res://data/almanac/.
##
## Effects are tuning changes: each key names a GameConfig property and the value is added to it
## (ints are rounded, a bool turns on for any value > 0). Because every system reads the run's
## config, an upgrade works anywhere without special code. A page can also unlock content:
## buildings, undead and spells with `unlock_id` = this page's id.

const TOME_DIRECTORY := "res://data/tome"
const ALMANAC_DIRECTORY := "res://data/almanac"
## Cost keys that aren't items: the Tome's currency and gold.
const SOUL_INK := &"soul_ink"
const GOLD := &"gold"

@export var id: StringName
@export var display_name: String
## Tome chapter or Almanac branch, e.g. "I. The Mortal Coil" or "Green Thumb".
@export var chapter: String
## What it does, in plain words (shown on the card).
@export var effect_text: String
@export_multiline var flavor_text: String
## Where it sits in the web (grid cells; the screen spaces them out).
@export var grid_position: Vector2 = Vector2.ZERO
## The node becomes available once Ned owns ANY of these. Empty = available from the start.
@export var requires: Array[StringName] = []
## Soul Ink for Tome nodes; crop ids (harvested crops), item ids (materials) and gold for the Almanac.
@export var cost: Dictionary[StringName, int] = {}
## GameConfig property -> amount added.
@export var effects: Dictionary[StringName, float] = {}


static func load_all(directory: String) -> Dictionary[StringName, UpgradeNode]:
	var result: Dictionary[StringName, UpgradeNode] = {}
	for resource in ResourceDirectory.load_all(directory):
		var node := resource as UpgradeNode
		if node != null:
			result[node.id] = node
	return result


## True if Ned may buy this node, given the nodes he already owns (owning it already doesn't count).
func is_available(owned: Array[StringName]) -> bool:
	if requires.is_empty():
		return true
	for required in requires:
		if required in owned:
			return true
	return false


## Adds this node's effects to a config (normally the run's own copy, never the shared file).
## The node's id also goes into `config.unlocks`: content whose unlock_id names this page
## (a building, an undead recipe, a spell) becomes available.
func apply_to(config: GameConfig) -> void:
	if id != &"" and not config.unlocks.has(id):
		config.unlocks.append(id)
	for property in effects:
		var current: Variant = config.get(property)
		match typeof(current):
			TYPE_INT:
				config.set(property, int(current) + roundi(effects[property]))
			TYPE_FLOAT:
				config.set(property, float(current) + effects[property])
			TYPE_BOOL:
				config.set(property, bool(current) or effects[property] > 0.0)
			_:
				push_warning("UpgradeNode %s: GameConfig has no number property '%s'" % [id, property])


## "3 Potato, 2 Gold" / "6 Soul Ink".
func cost_text(crops: Dictionary = {}) -> String:
	var parts: PackedStringArray = []
	for key in cost:
		var label := ""
		if key == SOUL_INK:
			label = "Soul Ink"
		elif key == GOLD:
			label = "Gold"
		elif crops.has(key):
			label = crops[key].display_name
		else:
			label = Items.display_name(key)
		parts.append("%d %s" % [cost[key], label])
	return ", ".join(parts)
