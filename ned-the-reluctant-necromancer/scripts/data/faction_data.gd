class_name FactionData
extends Resource
## Static definition of one of the four factions (GDD §7). One .tres per faction in res://data/factions/.
## Per-run state (strength, reputation) lives in FactionLedger, not here.

@export var id: StringName
@export var display_name: String
## Direction from the field toward this faction's lands. North (Humans) = (0, -1).
@export var direction: Vector2i
@export var color: Color = Color.WHITE
## The faction this one starts out hating most (Humans <-> Orcs, Elves <-> Dwarves).
@export var rival: StringName
## The troop this faction sends. One troop type per faction for now.
@export var troop: UnitData
## Non-combatants crossing the field during waves (GDD §6.3). Only their HP, speed, size,
## bones and soul value matter.
@export var tradesman: UnitData
@export var citizen: UnitData

@export_group("Market")
## Crop ids whose seeds this town sells.
@export var seeds_sold: Array[StringName] = []
## Common materials this town sells (GDD §12.2: each is sold by two non-rival factions).
@export var materials_sold: Array[StringName] = []
## The material only this faction makes. Sold once the faction is strong enough and
## Ned is at least Friendly with it (GDD §12.2).
@export var specialty: StringName
@export var specialty_strength: float = 90.0

@export_group("Undead Disdain")
## Reputation lost per undead this faction sees on Ned's field during a wave (GDD §8.3).
@export var undead_disdain: float = 1.0
## This faction's own race's bones...
@export var kin_bones: StringName
## ...and the disdain for seeing undead made from them (Dwarves: -2 per undead dwarf).
@export var kin_disdain: float = 1.0


## Reputation this faction loses for seeing one undead raised from `kin` bones.
func disdain_for(kin: StringName) -> float:
	return kin_disdain if kin != &"" and kin == kin_bones else undead_disdain


func produces(item_or_crop_id: StringName) -> bool:
	return item_or_crop_id in seeds_sold or item_or_crop_id in materials_sold or item_or_crop_id == specialty


static func load_all() -> Array[FactionData]:
	var result: Array[FactionData] = []
	for resource in ResourceDirectory.load_all("res://data/factions/"):
		if resource is FactionData:
			result.append(resource)
	return result
