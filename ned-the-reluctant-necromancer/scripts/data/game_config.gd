class_name GameConfig
extends Resource
## Starting values and tuning numbers for a run (GDD §18). Edit res://data/game_config.tres, not code.

@export_group("Field")
@export var field_size: int = 7
## Tiles that start the run already tilled.
@export var starting_tilled: Array[Vector2i] = []
@export var ned_start_tile: Vector2i = Vector2i(3, 4)

@export_group("Energy")
@export var max_energy: int = 30
@export var till_cost: int = 10
@export var sow_cost: int = 10
@export var harvest_cost: int = 10

@export_group("Starting Inventory")
@export var starting_gold: int = 0
## Crop id -> number of seeds.
@export var starting_seeds: Dictionary[StringName, int] = {}
