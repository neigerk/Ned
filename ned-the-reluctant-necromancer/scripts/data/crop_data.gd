class_name CropData
extends Resource
## Static definition of one crop type. One .tres per crop lives in res://data/crops/ (GDD §9.3).

## Unique key used in inventories and save data. Must match across files.
@export var id: StringName
@export var display_name: String
## Seeds can only be sown in this season.
@export var plant_season: Seasons.Season = Seasons.Season.SPRING
## Number of waves the crop must survive before it can be harvested.
@export_range(1, 10) var growth_stages: int = 2
## Base gold value when sold in town. Reputation and "made here" adjust it (see Market).
@export var sell_value: int = 1
## Base gold price of one seed in a town that sells it.
@export var seed_price: int = 1
## Durability against trampling and combat (used from Milestone 1).
@export var max_hp: int = 20
## Grey-box color of the ripe produce.
@export var color: Color = Color.WHITE
