class_name TileModel
extends RefCounted
## Runtime state of one field tile (GDD §4.2). Plain data plus small helpers; the rules live in RunState.
##
## Worked tiles (tilled soil, growing and ripe crops) have hit points. Troops wear them down, and at
## 0 HP the tile reverts to wild ground, losing any crop on it.

enum State { WILD, TILLED, SOWN, MATURE, HOUSE }

const STATE_NAMES := {
	State.WILD: "Wild Ground",
	State.TILLED: "Tilled Soil",
	State.SOWN: "Growing Crop",
	State.MATURE: "Ripe Crop",
	State.HOUSE: "Ned's House",
}

var coords: Vector2i
var state: State = State.WILD
var crop: CropData = null
## Waves survived since sowing. Mature once stage == crop.growth_stages.
var stage: int = 0
## Durability of the tilled soil or the crop on it. Unused on wild ground and the house.
var hp: float = 0.0
var max_hp: float = 0.0
## Things lying on the tile, independent of the crop: item id -> count (bones, later goods).
var loot: Dictionary[StringName, int] = {}


func _init(tile_coords: Vector2i) -> void:
	coords = tile_coords


func till(soil_hp: float) -> void:
	crop = null
	stage = 0
	hp = soil_hp
	max_hp = soil_hp
	state = State.TILLED


func plant(crop_data: CropData) -> void:
	crop = crop_data
	stage = 0
	hp = float(crop_data.max_hp)
	max_hp = hp
	state = State.SOWN


## Advances a growing crop one stage. Returns true if it just became mature.
func grow() -> bool:
	if state != State.SOWN:
		return false
	stage += 1
	if stage >= crop.growth_stages:
		stage = crop.growth_stages
		state = State.MATURE
		return true
	return false


## Trampled flat: back to wild ground. Loot stays where it lies.
func revert_to_wild() -> void:
	crop = null
	stage = 0
	hp = 0.0
	max_hp = 0.0
	state = State.WILD


## Tilled soil and crops can be worn down by troops; wild ground and the house can't.
func is_worked() -> bool:
	return state == State.TILLED or state == State.SOWN or state == State.MATURE


func has_crop_growing() -> bool:
	return state == State.SOWN or state == State.MATURE


func has_loot() -> bool:
	return not loot.is_empty()


func loot_total() -> int:
	var total := 0
	for item_id in loot:
		total += loot[item_id]
	return total


## Durability as 0..1 (1 for tiles without hit points).
func health() -> float:
	if max_hp <= 0.0:
		return 1.0
	return clampf(hp / max_hp, 0.0, 1.0)


func state_name() -> String:
	return STATE_NAMES[state]
