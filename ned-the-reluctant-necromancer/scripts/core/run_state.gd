class_name RunState
extends RefCounted
## Everything about the current run (one life of Ned): field, energy, season, inventory, health and phase.
## Pure game logic with no nodes, so it can be tested headless. Views listen to the signals.
##
## Flow: SEASON (spend energy) -> start_wave() -> WAVE (real-time battle, run by WaveDirector)
## -> resolve_wave() -> SEASON ... until Ned or the house reaches 0 HP -> GAME_OVER.

signal energy_changed(current: int, maximum: int)
signal tile_changed(coords: Vector2i)
signal inventory_changed
signal season_changed(season: Seasons.Season, year: int)
signal phase_changed(phase: Phase)
signal ned_hp_changed(current: float, maximum: float)
signal house_hp_changed(current: float, maximum: float)
signal game_over(reason: String)

enum Action { TILL, SOW, HARVEST }
enum Phase { SEASON, WAVE, GAME_OVER }

const WAVE_IN_PROGRESS := "The armies are fighting! Wait for the wave to end."
const RUN_OVER := "Ned's farming days are over."

var config: GameConfig
var crops: Dictionary[StringName, CropData] = {}
var factions: Dictionary[StringName, FactionData] = {}
var field: FieldModel
var phase: Phase = Phase.SEASON
var energy: int = 0
var max_energy: int = 0
var season: Seasons.Season = Seasons.Season.SPRING
var year: int = 1
var waves_survived: int = 0
var gold: int = 0
## Crop id -> seeds owned.
var seeds: Dictionary[StringName, int] = {}
## Crop id -> harvested produce owned.
var harvested: Dictionary[StringName, int] = {}
## Item id -> collected materials (bones and so on).
var materials: Dictionary[StringName, int] = {}
var ned_hp: float = 0.0
var house_hp: float = 0.0

var _crops_destroyed_this_wave := 0
var _fields_lost_this_wave := 0


func _init(game_config: GameConfig, crop_list: Array[CropData], faction_list: Array[FactionData] = []) -> void:
	config = game_config
	for crop in crop_list:
		crops[crop.id] = crop
	for faction in faction_list:
		factions[faction.id] = faction
	field = FieldModel.new(config.field_size)
	for coords in config.starting_tilled:
		var tile := field.get_tile(coords)
		if tile != null and tile.state == TileModel.State.WILD:
			tile.till(config.tilled_soil_hp)
	max_energy = config.max_energy
	energy = max_energy
	gold = config.starting_gold
	for crop_id in config.starting_seeds:
		seeds[crop_id] = config.starting_seeds[crop_id]
	ned_hp = config.ned_max_hp
	house_hp = config.house_max_hp


# --- Between-waves actions -------------------------------------------------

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
	if phase == Phase.WAVE:
		return WAVE_IN_PROGRESS
	if phase == Phase.GAME_OVER:
		return RUN_OVER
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
			# Harvest collects everything on the tile (GDD §4.3): a ripe crop and any loot.
			if tile.state != TileModel.State.MATURE and not tile.has_loot():
				if tile.state == TileModel.State.SOWN:
					return "The %s isn't ready yet (%d/%d)." % [tile.crop.display_name.to_lower(), tile.stage, tile.crop.growth_stages]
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
			tile.till(config.tilled_soil_hp)
		Action.SOW:
			tile.plant(crops[crop_id])
			seeds[crop_id] -= 1
			inventory_changed.emit()
		Action.HARVEST:
			var inventory_grew := false
			for item_id in tile.loot:
				materials[item_id] = materials.get(item_id, 0) + tile.loot[item_id]
				inventory_grew = true
			tile.loot.clear()
			if tile.state == TileModel.State.MATURE:
				var harvested_id := tile.crop.id
				harvested[harvested_id] = harvested.get(harvested_id, 0) + 1
				inventory_grew = true
				tile.till(config.tilled_soil_hp)  # The soil stays worked after the harvest.
			if inventory_grew:
				inventory_changed.emit()
	energy -= action_cost(action)
	energy_changed.emit(energy, max_energy)
	tile_changed.emit(coords)
	return ""


# --- Waves -----------------------------------------------------------------

## Ends the season's work and starts a wave. Returns "" on success.
func start_wave() -> String:
	if phase != Phase.SEASON:
		return "A wave is already under way." if phase == Phase.WAVE else RUN_OVER
	_crops_destroyed_this_wave = 0
	_fields_lost_this_wave = 0
	phase = Phase.WAVE
	phase_changed.emit(phase)
	return ""


## Wave resolution (GDD §6.8): surviving crops grow, the season advances, energy refills, Ned rests.
## Returns {"grown", "matured", "destroyed"} crop counts and "fields_lost" (bare tilled soil trampled
## back to wild ground), or {} if no wave was running.
func resolve_wave() -> Dictionary:
	if phase != Phase.WAVE:
		return {}
	var grown := 0
	var matured := 0
	for tile in field.all_tiles():
		if tile.state == TileModel.State.SOWN:
			grown += 1
			if tile.grow():
				matured += 1
			tile_changed.emit(tile.coords)
	waves_survived += 1
	season = Seasons.next(season)
	if season == Seasons.Season.SPRING:
		year += 1
	energy = max_energy
	ned_hp = config.ned_max_hp  # A season's rest heals Ned. The house needs repairs (not in yet).
	phase = Phase.SEASON
	energy_changed.emit(energy, max_energy)
	ned_hp_changed.emit(ned_hp, config.ned_max_hp)
	season_changed.emit(season, year)
	phase_changed.emit(phase)
	return {"grown": grown, "matured": matured, "destroyed": _crops_destroyed_this_wave,
		"fields_lost": _fields_lost_this_wave}


## Wears down tilled soil or the crop on it (trampling or combat, GDD §6.5).
## At 0 HP the tile reverts to wild ground and any crop on it is lost.
func damage_tile(coords: Vector2i, amount: float) -> void:
	var tile := field.get_tile(coords)
	if tile == null or not tile.is_worked() or amount <= 0.0:
		return
	var bucket_before := _health_bucket(tile)
	tile.hp -= amount
	if tile.hp <= 0.0:
		if tile.has_crop_growing():
			_crops_destroyed_this_wave += 1
		else:
			_fields_lost_this_wave += 1
		tile.revert_to_wild()
		tile_changed.emit(coords)
	elif _health_bucket(tile) != bucket_before:
		tile_changed.emit(coords)  # Only redraw when the damage is visibly different.


## Leaves items on a tile, e.g. bones where a troop died (GDD §10.1). Ignored off the field and on the house.
func drop_loot(coords: Vector2i, item_id: StringName, count: int) -> void:
	var tile := field.get_tile(coords)
	if tile == null or tile.state == TileModel.State.HOUSE or count <= 0:
		return
	tile.loot[item_id] = tile.loot.get(item_id, 0) + count
	tile_changed.emit(coords)


func damage_ned(amount: float) -> void:
	if phase == Phase.GAME_OVER or amount <= 0.0:
		return
	ned_hp = maxf(ned_hp - amount, 0.0)
	ned_hp_changed.emit(ned_hp, config.ned_max_hp)
	if ned_hp <= 0.0:
		_end_run("Ned got caught in the fighting one time too many.")


func damage_house(amount: float) -> void:
	if phase == Phase.GAME_OVER or amount <= 0.0:
		return
	house_hp = maxf(house_hp - amount, 0.0)
	house_hp_changed.emit(house_hp, config.house_max_hp)
	if house_hp <= 0.0:
		_end_run("Ned's house finally collapsed. The salesman would call it \"rustic\".")


func _end_run(reason: String) -> void:
	phase = Phase.GAME_OVER
	phase_changed.emit(phase)
	game_over.emit(reason)


func _health_bucket(tile: TileModel) -> int:
	return ceili(tile.health() * 4.0)
