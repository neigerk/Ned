class_name UnitData
extends Resource
## Static definition of a troop type. One .tres per unit lives in res://data/units/.

@export var id: StringName
@export var display_name: String
## Faction strength spent to field one of these (GDD §7.2). When a faction can't afford even
## its cheapest troop, it's destroyed (§7.3).
@export var strength_cost: float = 2.0

@export_group("Combat")
@export var max_hp: float = 30.0
@export var damage: float = 6.0
## Extra reach beyond touching the target (both units' radii are added on top).
@export var attack_range: float = 0.5
@export var attack_cooldown: float = 1.0
## Enemies closer than this get attacked (GDD §6.3 "aggression range").
@export var aggro_range: float = 6.0
## Shoots from a distance (attack_range is then the bow's reach): an arrow flies to the target.
@export var ranged: bool = false

@export_group("Movement")
@export var move_speed: float = 3.0
@export var radius: float = 0.35

@export_group("Farm Damage")
## Crop HP lost per second while standing on a crop tile (GDD §6.5).
@export var trample_dps: float = 4.0
## Crop HP lost on the target's tile with every hit.
@export var combat_crop_damage: float = 3.0

@export_group("Remains")
## Item dropped on the tile where this unit dies (GDD §10.1).
@export var bone_item: StringName
@export var bone_count: int = 2
## Souls Ned (or a Spirit Lantern) harvests when this unit dies nearby (GDD §10.5).
@export var soul_value: int = 1

@export_group("Grey-box Look")
@export var head_color: Color = Color(0.93, 0.75, 0.6)
@export var body_scale: float = 1.0
