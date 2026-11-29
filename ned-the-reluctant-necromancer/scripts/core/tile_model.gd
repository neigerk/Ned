class_name TileModel
extends RefCounted
## Runtime state of one field tile (GDD §4.2). Plain data plus small helpers; the rules live in RunState.

enum State { WILD, TILLED, SOWN, MATURE, DESTROYED, HOUSE }

const STATE_NAMES := {
	State.WILD: "Wild Ground",
	State.TILLED: "Tilled Soil",
	State.SOWN: "Growing Crop",
	State.MATURE: "Ripe Crop",
	State.DESTROYED: "Ruined Crop",
	State.HOUSE: "Ned's House",
}

var coords: Vector2i
var state: State = State.WILD
var crop: CropData = null
## Waves survived since sowing. Mature once stage == crop.growth_stages.
var stage: int = 0
var crop_hp: int = 0


func _init(tile_coords: Vector2i) -> void:
	coords = tile_coords


func plant(crop_data: CropData) -> void:
	crop = crop_data
	stage = 0
	crop_hp = crop_data.max_hp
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


func clear_to_tilled() -> void:
	crop = null
	stage = 0
	crop_hp = 0
	state = State.TILLED


func state_name() -> String:
	return STATE_NAMES[state]
