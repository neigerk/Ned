class_name RunState
extends RefCounted
## Everything about the current run (one life of Ned): field, energy, season and inventory.
## Pure game logic with no nodes, so it can be tested headless. Views listen to the signals.

signal energy_changed(current: int, maximum: int)
signal tile_changed(coords: Vector2i)
signal inventory_changed
signal season_changed(season: Seasons.Season, year: int)

enum Action { TILL, SOW, HARVEST }

var config: GameConfig
var crops: Dictionary[StringName, CropData] = {}
var field: FieldModel
var energy: int = 0
var max_energy: int = 0
var season: Seasons.Season = Seasons.Season.SPRING
var year: int = 1
var gold: int = 0
## Crop id -> seeds owned.
var seeds: Dictionary[StringName, int] = {}
## Crop id -> harvested produce owned.
var harvested: Dictionary[StringName, int] = {}


func _init(game_config: GameConfig, crop_list: Array[CropData]) -> void:
	config = game_config
	for crop in crop_list:
		crops[crop.id] = crop
	field = FieldModel.new(config.field_size)
	for coords in config.starting_tilled:
		var tile := field.get_tile(coords)
		if tile != null and tile.state == TileModel.State.WILD:
			tile.state = TileModel.State.TILLED
	max_energy = config.max_energy
	energy = max_energy
	gold = config.starting_gold
	for crop_id in config.starting_seeds:
		seeds[crop_id] = config.starting_seeds[crop_id]


func action_cost(action: Action) -> int:
	match action:
		Action.TILL:
			return config.till_cost
		Action.SOW:
			return config.sow_cost
		Action.HARVEST:
			return config.harvest_cost
	return 0


## Returns "" if the action is allowed, otherwise a player-facing reason why not.
func check_action(action: Action, coords: Vector2i, crop_id: StringName = &"") -> String:
	var tile := field.get_tile(coords)
	if tile == null:
		return "That's outside the field."
	if tile.state == TileModel.State.HOUSE:
		return "That's Ned's house. Best not to dig it up."
	match action:
		Action.TILL:
			if tile.state != TileModel.State.WILD:
				return "Only wild ground can be tilled."
		Action.SOW:
			if tile.state != TileModel.State.TILLED:
				return "Seeds need an empty, tilled tile."
			var crop: CropData = crops.get(crop_id)
			if crop == null:
				return "Choose a seed to sow."
			if seeds.get(crop_id, 0) <= 0:
				return "Ned has no %s seeds left." % crop.display_name.to_lower()
			if crop.plant_season != season:
				return "%s must be planted in %s." % [crop.display_name, Seasons.display_name(crop.plant_season)]
		Action.HARVEST:
			if tile.state == TileModel.State.SOWN:
				return "The %s isn't ready yet (%d/%d)." % [tile.crop.display_name.to_lower(), tile.stage, tile.crop.growth_stages]
			if tile.state != TileModel.State.MATURE and tile.state != TileModel.State.DESTROYED:
				return "There's nothing to harvest here."
	if energy < action_cost(action):
		return "Ned is too tired. End the season to rest."
	return ""


## Validates and applies an action. Returns "" on success, otherwise the reason it failed.
func perform_action(action: Action, coords: Vector2i, crop_id: StringName = &"") -> String:
	var error := check_action(action, coords, crop_id)
	if error != "":
		return error
	var tile := field.get_tile(coords)
	match action:
		Action.TILL:
			tile.state = TileModel.State.TILLED
		Action.SOW:
			tile.plant(crops[crop_id])
			seeds[crop_id] -= 1
			inventory_changed.emit()
		Action.HARVEST:
			# Harvest collects everything on the tile (GDD §4.3). For now that's the crop,
			# or it clears a ruined crop away. Bones and loot get added in Milestone 1.
			if tile.state == TileModel.State.MATURE:
				var harvested_id := tile.crop.id
				harvested[harvested_id] = harvested.get(harvested_id, 0) + 1
				inventory_changed.emit()
			tile.clear_to_tilled()
	energy -= action_cost(action)
	energy_changed.emit(energy, max_energy)
	tile_changed.emit(coords)
	return ""


## Ends the season. There are no waves yet in Milestone 0, so this skips straight to
## wave resolution (GDD §6.8): crops grow, the season advances, energy refills.
## Returns {"grown": crops that grew, "matured": crops that just became ripe}.
func end_season() -> Dictionary:
	var grown := 0
	var matured := 0
	for tile in field.all_tiles():
		if tile.state == TileModel.State.SOWN:
			grown += 1
			if tile.grow():
				matured += 1
			tile_changed.emit(tile.coords)
	season = Seasons.next(season)
	if season == Seasons.Season.SPRING:
		year += 1
	energy = max_energy
	energy_changed.emit(energy, max_energy)
	season_changed.emit(season, year)
	return {"grown": grown, "matured": matured}
