class_name SpellData
extends Resource
## A spell Ned casts during a wave, aimed at a spot on the field (GDD §10.5). Costs mana.
## One .tres per spell in res://data/spells/. What each spell does is coded in WaveDirector
## (by id); its numbers live here.

enum Target {
	## Anywhere on the field.
	POINT,
	## A fresh corpse from this wave, near the aimed spot.
	CORPSE,
	## A tile of the field (the Bone Wall).
	TILE,
}

@export var id: StringName
@export var display_name: String
@export_multiline var description: String
## Order on the spell bar (and its number key during a wave).
@export var order: int = 0
@export var target: Target = Target.POINT
@export var mana_cost: float = 15.0
## How far from the aimed spot it reaches (or, for CORPSE spells, how close a corpse must be).
@export var radius: float = 4.0
## How long it lasts.
@export var seconds: float = 3.0
## Damage dealt at once (Corpse Explosion)...
@export var damage: float = 0.0
## ...or every second while it lasts (Wither).
@export var damage_per_second: float = 0.0
## Speed multiplier for units caught in it (Wither).
@export var slow_factor: float = 1.0
@export var color: Color = Color(0.6, 0.25, 0.9)
## The Tome page that teaches it. Empty = known from the start.
@export var unlock_id: StringName


static func load_all() -> Array[SpellData]:
	var result: Array[SpellData] = []
	for resource in ResourceDirectory.load_all("res://data/spells/"):
		if resource is SpellData:
			result.append(resource)
	result.sort_custom(func(a: SpellData, b: SpellData) -> bool: return a.order < b.order)
	return result
