class_name FactionData
extends Resource
## Static definition of one of the four factions (GDD §7). One .tres per faction in res://data/factions/.
## Per-run state (strength, reputation) arrives in Milestone 2 and will live in RunState, not here.

@export var id: StringName
@export var display_name: String
## Direction from the field toward this faction's lands. North (Humans) = (0, -1).
@export var direction: Vector2i
@export var color: Color = Color.WHITE
## The troop this faction sends. Milestone 1 uses one troop type per faction.
@export var troop: UnitData


static func load_all() -> Array[FactionData]:
	var result: Array[FactionData] = []
	for resource in ResourceDirectory.load_all("res://data/factions/"):
		if resource is FactionData:
			result.append(resource)
	return result
