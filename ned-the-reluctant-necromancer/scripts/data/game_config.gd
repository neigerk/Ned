class_name GameConfig
extends Resource
## Starting values and tuning numbers for a run (GDD §18). Edit res://data/game_config.tres, not code.

@export_group("Field")
@export var field_size: int = 7
## Tiles that start the run already tilled.
@export var starting_tilled: Array[Vector2i] = []
@export var ned_start_tile: Vector2i = Vector2i(3, 4)
## Durability of freshly tilled soil. Troops wear it down; at 0 it reverts to wild ground.
@export var tilled_soil_hp: float = 40.0

@export_group("Energy")
@export var max_energy: int = 30
@export var till_cost: int = 10
@export var sow_cost: int = 10
@export var harvest_cost: int = 10

@export_group("Starting Inventory")
@export var starting_gold: int = 0
## Crop id -> number of seeds.
@export var starting_seeds: Dictionary[StringName, int] = {}

@export_group("Health")
@export var ned_max_hp: float = 100.0
@export var house_max_hp: float = 500.0

@export_group("Waves")
## Faction ids that fight each wave. Milestone 1: always the same pair (GDD §14.5 tutorial matchup).
@export var wave_factions: Array[StringName] = [&"humans", &"orcs"]
@export var wave_batches: int = 3
## Troops per faction in each batch.
@export var wave_batch_size: int = 3
## Seconds between batches.
@export var wave_batch_interval: float = 5.0

@export_group("Collateral Damage")
## Hits splash onto Ned, the house and crops within this distance of the target (GDD §6.4).
@export var collateral_radius: float = 1.3
## Share of a hit's damage that splashes onto Ned or the house.
@export var collateral_fraction: float = 0.5
