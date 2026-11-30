class_name BuildingData
extends Resource
## A structure Ned can build (GDD §11). One .tres per building in res://data/buildings/.
## Most structures stand on a tile of their own and block movement; troops walk around them.
## Bone Renovations (§11.1) are built onto the house instead (renovation_stage > 0).

@export var id: StringName
@export var display_name: String
## Materials to build it (item id -> count). Repairing it fully costs half of this, rounded up (GDD §5.5).
@export var build_cost: Dictionary[StringName, int] = {}
## Souls and bones (any race, biggest pile first) it also takes to build.
@export var build_souls: int = 0
@export var build_bones: int = 0
@export var max_hp: float = 150.0
## False for things units walk over (a spike trap).
@export var blocks_movement: bool = true
@export var description: String
@export var color: Color = Color(0.5, 0.5, 0.5)
## The Tome page that teaches it. Empty = known from the start.
@export var unlock_id: StringName

@export_group("Effects")
## Undead it can hide (GDD §11.2 Crypt).
@export var crypt_capacity: int = 0
## Souls paid every season (GDD §10.5). Unpaid, the building goes dormant: no effect, and it
## crumbles a little each season until paid again.
@export var soul_upkeep: int = 0
## Extra control limit while it's active (Ossuary).
@export var control_bonus: int = 0
## Harvests the souls of units dying within this distance (Spirit Lantern).
@export var soul_radius: float = 0.0
## Damage per second to troops standing on it (Bone Spike Trap). The trap wears down as it works.
@export var trap_dps: float = 0.0
@export var trap_wear_per_second: float = 0.0
## Marching troops that pass within this distance stop to beat on it for decoy_seconds (Scarecrow).
@export var decoy_radius: float = 0.0
@export var decoy_seconds: float = 0.0

@export_group("Obstacle")
## A boulder or log that the run starts with (GDD §4.5). Never built or repaired. Ned can Clear it
## (the Repair action deals `obstacle_clear_damage`); fighting damages it too. When it breaks it
## leaves `clear_drops` on the tile.
@export var obstacle: bool = false
@export var clear_drops: Dictionary[StringName, int] = {}

@export_group("Bone Renovation")
## 1-4 for the house's Bone Renovations (built on the house, each needs the one before). 0 = a normal building.
@export var renovation_stage: int = 0
## After every wave the house repairs up to this much HP, for up to repair_souls souls (fewer if it needs less).
@export var repair_per_wave: float = 0.0
@export var repair_souls: int = 0
## Added to the house's max HP when built.
@export var house_max_hp_bonus: float = 0.0
## Thorns: damage dealt back to a troop each time it strikes the house (the latest stage's value counts).
@export var thorns_damage: float = 0.0


func is_renovation() -> bool:
	return renovation_stage > 0


## "4 Stone, 2 Wood, 1 soul, 3 bones (any)".
func cost_text(cost: Dictionary[StringName, int] = build_cost, with_souls_and_bones := true) -> String:
	var parts: PackedStringArray = []
	for item_id in cost:
		parts.append("%d %s" % [cost[item_id], Items.display_name(item_id)])
	if with_souls_and_bones:
		if build_souls > 0:
			parts.append("%d soul%s" % [build_souls, "" if build_souls == 1 else "s"])
		if build_bones > 0:
			parts.append("%d bones (any)" % build_bones)
	return ", ".join(parts)


## Materials for a full repair: half the build materials, rounded up. Souls and bones aren't needed.
func repair_cost() -> Dictionary[StringName, int]:
	var cost: Dictionary[StringName, int] = {}
	for item_id in build_cost:
		cost[item_id] = ceili(build_cost[item_id] / 2.0)
	return cost


static func load_all() -> Array[BuildingData]:
	var result: Array[BuildingData] = []
	for resource in ResourceDirectory.load_all("res://data/buildings/"):
		if resource is BuildingData:
			result.append(resource)
	# Normal buildings first (by name), then the house's renovations in order.
	result.sort_custom(func(a: BuildingData, b: BuildingData) -> bool:
		if a.renovation_stage != b.renovation_stage:
			return a.renovation_stage < b.renovation_stage
		return a.display_name < b.display_name)
	return result
