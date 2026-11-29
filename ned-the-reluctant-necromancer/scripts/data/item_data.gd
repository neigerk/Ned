class_name ItemData
extends Resource
## A collectible material: common building materials, faction specialties, or bones.
## One .tres per item in res://data/items/ (GDD §12).

enum Category { MATERIAL, SPECIALTY, BONES }

@export var id: StringName
@export var display_name: String
@export var category: Category = Category.MATERIAL
## Base gold price in a town that sells it. Reputation adjusts it (see Market).
@export var base_price: int = 1
