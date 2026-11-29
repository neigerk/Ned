class_name RunState
extends RefCounted
## Everything about the current run (one life of Ned): field, energy, season, inventory, health,
## the factions (via FactionLedger), town visits, and the phase.
## Pure game logic with no nodes, so it can be tested headless. Views listen to the signals.
##
## Flow: SEASON (spend energy, maybe visit a town) -> start_wave() -> WAVE (real-time battle,
## run by WaveDirector) -> resolve_wave() -> SEASON ... until the run ends (GAME_OVER).

signal energy_changed(current: int, maximum: int)
signal tile_changed(coords: Vector2i)
signal inventory_changed
signal season_changed(season: Seasons.Season, year: int)
signal phase_changed(phase: Phase)
signal ned_hp_changed(current: float, maximum: float)
signal house_hp_changed(current: float, maximum: float)
## Ned entered a town (faction id) or left one (&"").
signal town_changed(faction_id: StringName)
## The next wave's matchup was rolled, or Ned heard the rumor about it.
signal wave_plan_changed
signal run_ended(won: bool, reason: String)

enum Action { TILL, SOW, HARVEST, REPAIR }
enum Phase { SEASON, WAVE, GAME_OVER }

const WAVE_IN_PROGRESS := "The armies are fighting! Wait for the wave to end."
const RUN_OVER := "Ned's farming days are over."
const NOT_IN_TOWN := "Ned isn't in a town."
const REPAIR_MATERIALS: Array[StringName] = [&"wood", &"thatch"]

var config: GameConfig
var crops: Dictionary[StringName, CropData] = {}
var factions: Dictionary[StringName, FactionData] = {}
var ledger: FactionLedger
var field: FieldModel
var phase: Phase = Phase.SEASON
var won := false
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
## Item id -> collected materials (wood, bones and so on).
var materials: Dictionary[StringName, int] = {}
var ned_hp: float = 0.0
var house_hp: float = 0.0
## The town Ned is currently visiting, or &"" when he's at the farm.
var town_faction: StringName = &""
## The two factions that will fight next wave. Rolled when the season starts; the player only
## learns it by listening to rumors in town (GDD §5.4).
var next_wave_factions: Array[StringName] = []
var rumor_known := false
## The wave being fought: {"factions": [a, b], "troops": {id: count}, "hostile": {id: bool}}.
var current_wave: Dictionary = {}

var _rng := RandomNumberGenerator.new()
var _crops_destroyed_this_wave := 0
var _fields_lost_this_wave := 0


func _init(game_config: GameConfig, crop_list: Array[CropData], faction_list: Array[FactionData] = [], rng_seed: int = -1) -> void:
	config = game_config
	if rng_seed >= 0:
		_rng.seed = rng_seed
	else:
		_rng.randomize()
	for crop in crop_list:
		crops[crop.id] = crop
	for faction in faction_list:
		factions[faction.id] = faction
	ledger = FactionLedger.new(config, factions)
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
	_plan_next_wave(true)


# --- Between-waves actions -------------------------------------------------

func action_cost(action: Action) -> int:
	match action:
		Action.TILL:
			return config.till_cost
		Action.SOW:
			return config.sow_cost
		Action.HARVEST:
			return config.harvest_cost
		Action.REPAIR:
			return config.repair_cost
	return 0


## Returns "" if the action is allowed, otherwise a player-facing reason why not.
## `option` is the seed for SOW, and the material (&"wood" / &"thatch") for repairing the house.
func check_action(action: Action, coords: Vector2i, option: StringName = &"") -> String:
	var phase_error := _season_only()
	if phase_error != "":
		return phase_error
	var tile := field.get_tile(coords)
	if tile == null:
		return "That's outside the field."
	if tile.state == TileModel.State.HOUSE and action != Action.REPAIR:
		return "That's Ned's house. Best not to dig it up."
	match action:
		Action.TILL:
			if tile.state != TileModel.State.WILD:
				return "Only wild ground can be tilled."
		Action.SOW:
			if tile.state != TileModel.State.TILLED:
				return "Seeds need an empty, tilled tile."
			var crop: CropData = crops.get(option)
			if crop == null:
				return "Choose a seed to sow."
			if seeds.get(option, 0) <= 0:
				return "Ned has no %s seeds left." % crop.display_name.to_lower()
			if crop.plant_season != season:
				return "%s must be planted in %s." % [crop.display_name, Seasons.display_name(crop.plant_season)]
		Action.HARVEST:
			# Harvest collects everything on the tile (GDD §4.3): a ripe crop and any loot.
			if tile.state != TileModel.State.MATURE and not tile.has_loot():
				if tile.state == TileModel.State.SOWN:
					return "The %s isn't ready yet (%d/%d)." % [tile.crop.display_name.to_lower(), tile.stage, tile.crop.growth_stages]
				return "There's nothing to harvest here."
		Action.REPAIR:
			var repair_error := _check_repair(tile, option)
			if repair_error != "":
				return repair_error
	if energy < action_cost(action):
		return "Ned is too tired. End the season to rest."
	return ""


## Validates and applies an action. Returns "" on success, otherwise the reason it failed.
func perform_action(action: Action, coords: Vector2i, option: StringName = &"") -> String:
	var error := check_action(action, coords, option)
	if error != "":
		return error
	var tile := field.get_tile(coords)
	match action:
		Action.TILL:
			tile.till(config.tilled_soil_hp)
		Action.SOW:
			tile.plant(crops[option])
			seeds[option] -= 1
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
		Action.REPAIR:
			if tile.state == TileModel.State.HOUSE:
				var material := house_repair_material(option)
				materials[material] -= config.house_repair_material_cost
				house_hp = minf(house_hp + house_repair_amount(material), config.house_max_hp)
				inventory_changed.emit()
				house_hp_changed.emit(house_hp, config.house_max_hp)
			else:
				tile.hp = tile.max_hp  # Field repairs restore full durability (GDD §5.5).
	energy -= action_cost(action)
	energy_changed.emit(energy, max_energy)
	tile_changed.emit(coords)
	return ""


## HP one house repair restores with this material (thatch repairs half as much as wood).
func house_repair_amount(material: StringName) -> float:
	if material == &"thatch":
		return config.house_repair_wood_hp * config.house_repair_thatch_factor
	return config.house_repair_wood_hp


## The material a house repair would use: the requested one, or wood if Ned has enough,
## otherwise thatch. Returns &"" if he can't afford either.
func house_repair_material(requested: StringName = &"") -> StringName:
	var cost := config.house_repair_material_cost
	if requested in REPAIR_MATERIALS:
		return requested if materials.get(requested, 0) >= cost else &""
	for material in REPAIR_MATERIALS:
		if materials.get(material, 0) >= cost:
			return material
	return &""


func _check_repair(tile: TileModel, option: StringName) -> String:
	if tile.state == TileModel.State.HOUSE:
		if house_hp >= config.house_max_hp:
			return "The house is in one piece. For now."
		if house_repair_material(option) == &"":
			var cost := config.house_repair_material_cost
			if option in REPAIR_MATERIALS:
				return "Repairing with %s takes %d %s." % [Items.display_name(option).to_lower(), cost, Items.display_name(option).to_lower()]
			return "House repairs take %d wood or %d thatch. Buy some in town." % [cost, cost]
		return ""
	if not tile.is_worked():
		return "Wild ground has nothing to repair."
	if tile.hp >= tile.max_hp:
		return "This field doesn't need repairs."
	return ""


# --- Town visits (GDD §5.4) ------------------------------------------------

func can_visit_town(faction_id: StringName) -> String:
	var phase_error := _season_only()
	if phase_error != "":
		return phase_error
	if not factions.has(faction_id):
		return "There's no such town."
	if not ledger.is_alive(faction_id):
		return "The %s are gone. Only ruins remain." % factions[faction_id].display_name
	if ledger.is_hostile_to_ned(faction_id):
		return "The %s won't let Ned through their gates." % factions[faction_id].display_name
	if town_faction != &"":
		return "Ned is already in town."
	if energy < config.town_cost:
		return "Ned is too tired for the trip. End the season to rest."
	return ""


## One trip to one town costs energy; while there, every town activity is free (GDD §5.4).
func visit_town(faction_id: StringName) -> String:
	var error := can_visit_town(faction_id)
	if error != "":
		return error
	energy -= config.town_cost
	town_faction = faction_id
	energy_changed.emit(energy, max_energy)
	town_changed.emit(town_faction)
	return ""


func leave_town() -> void:
	if town_faction == &"":
		return
	town_faction = &""
	town_changed.emit(town_faction)


## Buys seeds (crop id) or a material from the town Ned is in.
func buy(item_id: StringName, count: int = 1) -> String:
	if town_faction == &"":
		return NOT_IN_TOWN
	var listed := false
	for entry in Market.stock(self, town_faction):
		if entry.id == item_id:
			listed = true
			if entry.reason != "":
				return entry.reason
	if not listed:
		return "The %s don't sell that." % factions[town_faction].display_name
	var total := Market.buy_price(self, town_faction, item_id) * count
	if gold < total:
		return "Ned can't afford that (%d gold)." % total
	gold -= total
	if crops.has(item_id):
		seeds[item_id] = seeds.get(item_id, 0) + count
	else:
		materials[item_id] = materials.get(item_id, 0) + count
	inventory_changed.emit()
	return ""


func sell_crop(crop_id: StringName, count: int = 1) -> String:
	if town_faction == &"":
		return NOT_IN_TOWN
	if harvested.get(crop_id, 0) < count:
		return "Ned doesn't have that many."
	var earned := Market.sell_price(self, town_faction, crop_id) * count
	harvested[crop_id] -= count
	gold += earned
	ledger.change_reputation(town_faction, FactionLedger.NED, earned * config.reputation_per_gold_sold)
	inventory_changed.emit()
	return ""


## Donates gold to the town: reputation and strength for them, and their rival takes offense.
func donate_gold(amount: int) -> String:
	if town_faction == &"":
		return NOT_IN_TOWN
	if amount <= 0 or gold < amount:
		return "Ned doesn't have that much gold."
	gold -= amount
	_apply_donation(float(amount), false)
	inventory_changed.emit()
	return ""


## Donates harvested crops or materials. Goods the town makes itself earn half the reputation.
func donate_goods(item_id: StringName, count: int = 1) -> String:
	if town_faction == &"":
		return NOT_IN_TOWN
	var value := 0
	if crops.has(item_id):
		if harvested.get(item_id, 0) < count:
			return "Ned doesn't have that many."
		harvested[item_id] -= count
		value = crops[item_id].sell_value * count
	else:
		if Items.is_bones(item_id):
			return "The townsfolk back away from the bones."
		if materials.get(item_id, 0) < count:
			return "Ned doesn't have that many."
		materials[item_id] -= count
		value = Items.base_price(item_id) * count
	_apply_donation(float(value), factions[town_faction].produces(item_id))
	inventory_changed.emit()
	return ""


func _apply_donation(value: float, own_goods: bool) -> void:
	var gain := value * config.reputation_per_gold_donated
	if own_goods:
		gain *= config.own_goods_donation_factor
	ledger.change_reputation(town_faction, FactionLedger.NED, gain)
	ledger.add_strength(town_faction, value * config.strength_per_gold_donated)
	var rival := factions[town_faction].rival
	if factions.has(rival):
		ledger.change_reputation(rival, FactionLedger.NED, -gain * config.rival_donation_penalty)


## Listening for rumors reveals which factions fight next wave.
func hear_rumors() -> String:
	if town_faction == &"":
		return NOT_IN_TOWN
	rumor_known = true
	wave_plan_changed.emit()
	return ""


# --- Waves -----------------------------------------------------------------

## Ends the season's work and musters the next wave from the factions' strength.
## Returns "" on success; the plan is in `current_wave`.
func start_wave() -> String:
	if phase != Phase.SEASON:
		return "A wave is already under way." if phase == Phase.WAVE else RUN_OVER
	leave_town()
	_crops_destroyed_this_wave = 0
	_fields_lost_this_wave = 0
	var troops := {}
	var hostile := {}
	if next_wave_factions.size() == 2:
		var a := next_wave_factions[0]
		var b := next_wave_factions[1]
		troops[a] = ledger.muster_troops(a, b)
		troops[b] = ledger.muster_troops(b, a)
		for id in [a, b]:
			hostile[id] = ledger.is_hostile_to_ned(id)
	current_wave = {"factions": next_wave_factions.duplicate(), "troops": troops, "hostile": hostile}
	phase = Phase.WAVE
	phase_changed.emit(phase)
	return ""


## A troop marched out through another faction's road (GDD §6.8).
func troop_escaped(faction_id: StringName, into_faction: StringName, cost: float) -> void:
	ledger.troop_escaped(faction_id, into_faction, cost)


## Wave resolution (GDD §6.8): surviving crops grow, factions grow and cool off, ruined factions
## fall, the season advances, energy refills, Ned rests, and the next matchup is rolled.
## Returns crop counts ("grown", "matured", "destroyed", "fields_lost") and "fallen" (faction ids
## destroyed), or {} if no wave was running.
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
	var fallen := ledger.end_of_wave()
	waves_survived += 1
	season = Seasons.next(season)
	if season == Seasons.Season.SPRING:
		year += 1
	energy = max_energy
	ned_hp = config.ned_max_hp  # A season's rest heals Ned. The house needs repairs (GDD §5.5).
	current_wave = {}
	phase = Phase.SEASON
	_plan_next_wave(false)
	energy_changed.emit(energy, max_energy)
	ned_hp_changed.emit(ned_hp, config.ned_max_hp)
	season_changed.emit(season, year)
	phase_changed.emit(phase)
	_check_victory()
	return {"grown": grown, "matured": matured, "destroyed": _crops_destroyed_this_wave,
		"fields_lost": _fields_lost_this_wave, "fallen": fallen}


func _plan_next_wave(first: bool) -> void:
	rumor_known = false
	var alive := ledger.alive_factions()
	var planned: Array[StringName] = []
	if first and config.first_wave_factions.size() == 2 \
			and config.first_wave_factions[0] in alive and config.first_wave_factions[1] in alive:
		planned = config.first_wave_factions.duplicate()
	else:
		planned = ledger.pick_wave_pair(_rng)
	next_wave_factions = planned
	wave_plan_changed.emit()


## Diplomatic victory (GDD §14.2): Allied with the one faction left standing.
func _check_victory() -> void:
	var alive := ledger.alive_factions()
	if alive.size() == 1 and ledger.tier(alive[0], FactionLedger.NED) == FactionLedger.Tier.ALLIED:
		_end_run(true, "With every rival kingdom fallen, the %s name Ned their Royal Gravekeeper. He did not apply for the position." % factions[alive[0]].display_name)


# --- Damage ----------------------------------------------------------------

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
		_end_run(false, "Ned got caught in the fighting one time too many.")


func damage_house(amount: float) -> void:
	if phase == Phase.GAME_OVER or amount <= 0.0:
		return
	house_hp = maxf(house_hp - amount, 0.0)
	house_hp_changed.emit(house_hp, config.house_max_hp)
	if house_hp <= 0.0:
		_end_run(false, "Ned's house finally collapsed. The salesman would call it \"rustic\".")


func _end_run(victory: bool, reason: String) -> void:
	leave_town()
	won = victory
	phase = Phase.GAME_OVER
	phase_changed.emit(phase)
	run_ended.emit(victory, reason)


func _season_only() -> String:
	if phase == Phase.WAVE:
		return WAVE_IN_PROGRESS
	if phase == Phase.GAME_OVER:
		return RUN_OVER
	return ""


func _health_bucket(tile: TileModel) -> int:
	return ceili(tile.health() * 4.0)
