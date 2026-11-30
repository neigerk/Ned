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
## Undead were raised, moved, hidden, destroyed or healed.
signal undead_changed
signal souls_changed(souls: int)
signal mana_changed(current: float, maximum: float)
## Ned learned a new Almanac page (the run's config may have changed: energy, HP, costs...).
signal almanac_changed
## A building went up, fell, went dormant or woke up, or the house got a Bone Renovation.
signal buildings_changed
## Ned's side (undead, spells, traps) killed a tradesman or citizen: `penalty` reputation lost.
signal civilian_killed(faction_id: StringName, is_tradesman: bool, penalty: float)

enum Action { TILL, SOW, HARVEST, REPAIR, BUILD, SUMMON }
enum Phase { SEASON, WAVE, GAME_OVER }

const WAVE_IN_PROGRESS := "The armies are fighting! Wait for the wave to end."
const RUN_OVER := "Ned's farming days are over."
const NOT_IN_TOWN := "Ned isn't in a town."
const REPAIR_MATERIALS: Array[StringName] = [&"wood", &"thatch"]
const LOCKED_TEXT := "Ned doesn't know how yet. A page in the Tome teaches it."
## Loot key for coins lying on a tile. Harvesting it adds to Ned's gold.
const GOLD_LOOT := &"gold"

var config: GameConfig
var crops: Dictionary[StringName, CropData] = {}
var factions: Dictionary[StringName, FactionData] = {}
var undead_types: Dictionary[StringName, UndeadData] = {}
## Buildings and the house's Bone Renovations (renovation_stage > 0), in display order.
var buildings: Dictionary[StringName, BuildingData] = {}
var spells: Dictionary[StringName, SpellData] = {}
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
## The wave being fought: {"factions": [a, b], "troops": {id: count}, "hostile": {id: bool},
## "undead_seen": {id: reputation lost}}.
var current_wave: Dictionary = {}
## Souls harvested from the dead: spent on summoning (GDD §10.5).
var souls: int = 0
## Spent on spells. Refills at the start of each wave and regenerates slowly during it.
var mana: float = 0.0
## Ned's undead, in the order they were raised.
var undead: Array[UndeadRecord] = []
## Ned's Almanac (GDD §13.3): every page that exists, and the ones he's learned this run.
var almanac: Dictionary[StringName, UpgradeNode] = {}
var almanac_owned: Array[StringName] = []
## Lifetime-of-this-run counters, for Soul Ink at the end.
var souls_harvested_total: int = 0
var undead_raised_total: int = 0
## True if the player ended the run themselves ("Let the Tome take me").
var gave_up := false
## Bone Renovations built onto the house so far (GDD §11.1), and the race of bones in each stage.
var renovation_stage := 0
var renovation_kin: Array[StringName] = []

var _rng := RandomNumberGenerator.new()
var _next_undead_id := 1
var _next_build_order := 1
var _crops_destroyed_this_wave := 0
var _fields_lost_this_wave := 0


## `game_config` becomes this run's own config: Almanac pages change it during the run, so pass a
## copy (GameState passes the base config with the Tome applied), never the shared loaded file.
func _init(game_config: GameConfig, crop_list: Array[CropData], faction_list: Array[FactionData] = [],
		rng_seed: int = -1, undead_list: Array[UndeadData] = [], building_list: Array[BuildingData] = [],
		almanac_pages: Dictionary[StringName, UpgradeNode] = {}, spell_list: Array[SpellData] = []) -> void:
	config = game_config
	almanac = almanac_pages
	for spell in spell_list:
		spells[spell.id] = spell
	if rng_seed >= 0:
		_rng.seed = rng_seed
	else:
		_rng.randomize()
	for crop in crop_list:
		crops[crop.id] = crop
	for faction in faction_list:
		factions[faction.id] = faction
	for undead_type in undead_list:
		undead_types[undead_type.id] = undead_type
	for building in building_list:
		buildings[building.id] = building
	ledger = FactionLedger.new(config, factions)
	field = FieldModel.new(config.field_size)
	_place_obstacles()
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
	souls = config.starting_souls
	_plan_next_wave(true)


# --- Between-waves actions -------------------------------------------------

## Energy an action costs. Pass the tile for REPAIR: repairing a field (tilled soil or a crop)
## costs the same as tilling, so upgrades that make tilling cheaper make field repairs cheaper too.
func action_cost(action: Action, coords := Vector2i(-1, -1)) -> int:
	var cost := 0
	match action:
		Action.TILL:
			cost = config.till_cost
		Action.SOW:
			cost = config.sow_cost
		Action.HARVEST:
			cost = config.harvest_cost
		Action.REPAIR:
			var tile := field.get_tile(coords)
			cost = config.till_cost if tile != null and tile.is_worked() else config.repair_cost
		Action.BUILD:
			cost = config.build_cost
		Action.SUMMON:
			cost = config.summon_cost
	return maxi(cost, 0)  # Upgrades lower costs; they never pay Ned for working.


## Energy for one trip to town.
func town_cost() -> int:
	return maxi(config.town_cost, 0)


## Returns "" if the action is allowed, otherwise a player-facing reason why not.
## `option` is the seed for SOW, the material (&"wood" / &"thatch") for repairing the house,
## the building id for BUILD, and the undead type for SUMMON.
func check_action(action: Action, coords: Vector2i, option: StringName = &"") -> String:
	var phase_error := _season_only()
	if phase_error != "":
		return phase_error
	var tile := field.get_tile(coords)
	if tile == null:
		return "That's outside the field."
	if tile.state == TileModel.State.HOUSE and action != Action.REPAIR and action != Action.BUILD:
		return "That's Ned's house. Best not to dig it up."
	if tile.state == TileModel.State.STRUCTURE and action != Action.REPAIR and action != Action.HARVEST:
		return "The %s stands here." % tile.building.display_name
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
		Action.BUILD:
			var building_error := _check_build(tile, buildings.get(option))
			if building_error != "":
				return building_error
		Action.SUMMON:
			var undead_type: UndeadData = undead_types.get(option)
			if undead_type == null or not undead_type.summonable:
				return "Choose what to raise."
			if not is_unlocked(undead_type.unlock_id):
				return LOCKED_TEXT
			if control_used() + undead_type.control_cost > control_limit():
				return "Ned can't control any more undead (%d/%d)." % [control_used(), control_limit()]
			var lacking := _missing_recipe(undead_type.recipe)
			if lacking != "":
				return "Raising a %s takes %s. Missing: %s." % [undead_type.display_name, undead_type.recipe_text(), lacking]
	if energy < action_cost(action, coords):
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
			tile.plant(crops[option], config.crop_hp_multiplier)
			seeds[option] -= 1
			inventory_changed.emit()
		Action.HARVEST:
			if _harvest_tile(tile):
				inventory_changed.emit()
		Action.REPAIR:
			if tile.state == TileModel.State.HOUSE:
				var material := house_repair_material(option)
				materials[material] -= config.house_repair_material_cost
				house_hp = minf(house_hp + house_repair_amount(material), config.house_max_hp)
				inventory_changed.emit()
				house_hp_changed.emit(house_hp, config.house_max_hp)
			elif tile.state == TileModel.State.STRUCTURE and tile.building.obstacle:
				damage_structure(coords, config.obstacle_clear_damage)  # Clearing (GDD §4.5).
			elif tile.state == TileModel.State.STRUCTURE:
				_spend_materials(tile.building.repair_cost())
				tile.hp = tile.max_hp
				inventory_changed.emit()
			else:
				tile.hp = tile.max_hp  # Field repairs restore full durability (GDD §5.5).
		Action.BUILD:
			var building := buildings[option]
			var kin := _spend_ingredients(building_recipe(building))
			if building.is_renovation():
				renovation_stage = building.renovation_stage
				renovation_kin.append(kin)
				if building.house_max_hp_bonus > 0.0:
					config.house_max_hp += building.house_max_hp_bonus
					house_hp += building.house_max_hp_bonus
					house_hp_changed.emit(house_hp, config.house_max_hp)
				buildings_changed.emit()
			else:
				tile.build(building, _next_build_order)
				_next_build_order += 1
				buildings_changed.emit()
			inventory_changed.emit()
		Action.SUMMON:
			var undead_type := undead_types[option]
			var kin := _spend_recipe(undead_type)
			undead.append(UndeadRecord.new(_next_undead_id, undead_type, coords, kin, undead_max_hp(undead_type)))
			_next_undead_id += 1
			undead_raised_total += 1
			inventory_changed.emit()
			undead_changed.emit()
	energy -= action_cost(action, coords)
	energy_changed.emit(energy, max_energy)
	tile_changed.emit(coords)
	return ""


## True if content with this unlock id is available this run (an empty id always is).
func is_unlocked(unlock_id: StringName) -> bool:
	return unlock_id == &"" or config.unlocks.has(unlock_id)


## Collects everything on a tile: the ripe crop (maybe a bonus one) and any loot. Returns true if
## Ned got anything.
func _harvest_tile(tile: TileModel) -> bool:
	var got_something := false
	for item_id in tile.loot:
		if item_id == GOLD_LOOT:
			gold += tile.loot[item_id]
		elif crops.has(item_id):
			seeds[item_id] = seeds.get(item_id, 0) + tile.loot[item_id]  # Seeds a troop was carrying.
		else:
			materials[item_id] = materials.get(item_id, 0) + tile.loot[item_id]
		got_something = true
	tile.loot.clear()
	if tile.state == TileModel.State.MATURE:
		var harvested_id := tile.crop.id
		var amount := 2 if _rng.randf() < config.bonus_harvest_chance else 1
		harvested[harvested_id] = harvested.get(harvested_id, 0) + amount
		got_something = true
		tile.till(config.tilled_soil_hp)  # The soil stays worked after the harvest.
	return got_something


## "" if Ned could put some building here (or a Bone Renovation, on the house), whether or not he
## can afford one yet; otherwise why not. The Build menu opens on such tiles so the player can
## see every building's cost and plan ahead.
func check_build_site(coords: Vector2i) -> String:
	var phase_error := _season_only()
	if phase_error != "":
		return phase_error
	var tile := field.get_tile(coords)
	if tile == null:
		return "That's outside the field."
	if tile.state == TileModel.State.HOUSE:
		return ""
	if tile.state == TileModel.State.STRUCTURE:
		return "The %s stands here." % tile.building.display_name
	if tile.has_crop_growing():
		return "Harvest or clear the crop first."
	if not undead_posted_at(coords).is_empty():
		return "Move the undead standing here first."
	return ""


func _check_build(tile: TileModel, building: BuildingData) -> String:
	if building == null or building.obstacle:
		return "Choose something to build."
	if not is_unlocked(building.unlock_id):
		return LOCKED_TEXT
	if building.is_renovation():
		if tile.state != TileModel.State.HOUSE:
			return "Bone Renovations are built onto Ned's house."
		if building.renovation_stage <= renovation_stage:
			return "The house already has its %s." % building.display_name
		if building.renovation_stage != renovation_stage + 1:
			return "The house needs the renovation before this one first."
	else:
		if tile.state == TileModel.State.HOUSE:
			return "Ned's house only takes Bone Renovations."
		if tile.has_crop_growing():
			return "Harvest or clear the crop first."
		if not undead_posted_at(tile.coords).is_empty():
			return "Move the undead standing here first."
		if building.blocks_movement:
			if field.is_road_mouth(tile.coords):
				return "That's where a road comes in. The armies would only knock it down."
			if not field.roads_stay_connected(tile.coords):
				return "That would wall the roads off from each other. The armies need a way through."
	var missing := _missing_recipe(building_recipe(building))
	if missing != "":
		return "The %s needs %s." % [building.display_name, missing]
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
	if tile.state == TileModel.State.STRUCTURE:
		if tile.building.obstacle:
			return ""  # Clearing it: only energy.
		if tile.hp >= tile.max_hp:
			return "The %s doesn't need repairs." % tile.building.display_name
		var missing := _missing_materials(tile.building.repair_cost())
		if missing != "":
			return "Repairing the %s takes %s." % [tile.building.display_name, missing]
		return ""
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


## "" if Ned has these materials, otherwise what's missing ("2 Stone, 1 Wood").
func _missing_materials(cost: Dictionary[StringName, int]) -> String:
	var missing: PackedStringArray = []
	for item_id in cost:
		var short: int = cost[item_id] - materials.get(item_id, 0)
		if short > 0:
			missing.append("%d more %s" % [short, Items.display_name(item_id)])
	return ", ".join(missing)


func _spend_materials(cost: Dictionary[StringName, int]) -> void:
	for item_id in cost:
		materials[item_id] -= cost[item_id]


# --- Necromancy (GDD §10) --------------------------------------------------

func control_used() -> int:
	var used := 0
	for record in undead:
		used += record.data.control_cost
	return used


## How many undead Ned can command: the base limit plus active buildings like the Ossuary (GDD §10.2).
func control_limit() -> int:
	var limit := config.control_limit
	for tile in field.all_tiles():
		if tile.has_active_building():
			limit += tile.building.control_bonus
	return limit


## Active buildings that harvest souls (Spirit Lanterns): [{coords, radius}].
func soul_lanterns() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for tile in field.all_tiles():
		if tile.has_active_building() and tile.building.soul_radius > 0.0:
			result.append({"coords": tile.coords, "radius": tile.building.soul_radius})
	return result


## Max HP of a newly raised undead of this type (Tome upgrades raise it).
func undead_max_hp(undead_type: UndeadData) -> float:
	return undead_type.max_hp * config.undead_hp_multiplier


func bones_owned() -> int:
	var total := 0
	for item_id in materials:
		if Items.is_bones(item_id):
			total += materials[item_id]
	return total


## "" if Ned can pay this recipe, otherwise what's missing. Keys: SOULS, ANY_BONES, or item ids.
func _missing_recipe(recipe: Dictionary[StringName, int]) -> String:
	var missing: PackedStringArray = []
	var specific_bones := 0
	for key in recipe:
		var need := recipe[key]
		if need <= 0:
			continue
		if key == UndeadData.SOULS:
			if souls < need:
				missing.append("%d soul%s" % [need - souls, "" if need - souls == 1 else "s"])
		elif key == UndeadData.ANY_BONES:
			continue
		else:
			if Items.is_bones(key):
				specific_bones += need
			if materials.get(key, 0) < need:
				missing.append("%d %s" % [need - materials.get(key, 0), Items.display_name(key)])
	var any_needed: int = recipe.get(UndeadData.ANY_BONES, 0)
	if any_needed > 0 and bones_owned() - specific_bones < any_needed:
		missing.append("%d bones" % (any_needed - maxi(bones_owned() - specific_bones, 0)))
	return ", ".join(missing)


## Everything a building costs, as a recipe (materials, souls and any bones).
func building_recipe(building: BuildingData) -> Dictionary[StringName, int]:
	var recipe: Dictionary[StringName, int] = building.build_cost.duplicate()
	if building.build_souls > 0:
		recipe[UndeadData.SOULS] = building.build_souls
	if building.build_bones > 0:
		recipe[UndeadData.ANY_BONES] = building.build_bones
	return recipe


## Pays a recipe and returns the kin (race) of the bones used.
func _spend_recipe(undead_type: UndeadData) -> StringName:
	var kin := _spend_ingredients(undead_type.recipe)
	return undead_type.kin_bones if undead_type.kin_bones != &"" else kin


## Pays a recipe (souls, any bones, items) and returns the race of most of the bones used (&"" if none).
func _spend_ingredients(recipe: Dictionary[StringName, int]) -> StringName:
	var used := {}
	for key in recipe:
		if key == UndeadData.SOULS:
			souls -= recipe[key]
			souls_changed.emit(souls)
		elif key != UndeadData.ANY_BONES:
			materials[key] -= recipe[key]
			if Items.is_bones(key):
				used[key] = used.get(key, 0) + recipe[key]
	var any_needed: int = recipe.get(UndeadData.ANY_BONES, 0)
	while any_needed > 0:
		# Take from the biggest pile of bones first.
		var best: StringName = &""
		for item_id in materials:
			if Items.is_bones(item_id) and materials[item_id] > 0 and (best == &"" or materials[item_id] > materials[best]):
				best = item_id
		materials[best] -= 1
		used[best] = used.get(best, 0) + 1
		any_needed -= 1
	var kin: StringName = &""
	for item_id in used:
		if kin == &"" or used[item_id] > used[kin]:
			kin = item_id
	return kin


func find_undead(record_id: int) -> UndeadRecord:
	for record in undead:
		if record.id == record_id:
			return record
	return null


## Undead standing guard on (or working from) a tile, not counting ones hidden in a Crypt.
func undead_posted_at(coords: Vector2i) -> Array[UndeadRecord]:
	var result: Array[UndeadRecord] = []
	for record in undead:
		if record.post == coords and not record.in_crypt:
			result.append(record)
	return result


## Moves an undead to guard (or work from) a tile. Free, but only between waves. Takes it out
## of the Crypt if it was hidden there.
func post_undead(record_id: int, coords: Vector2i) -> String:
	var phase_error := _season_only()
	if phase_error != "":
		return phase_error
	var record := find_undead(record_id)
	var tile := field.get_tile(coords)
	if record == null:
		return "That undead is gone."
	if tile == null:
		return "That's outside the field."
	if tile.blocks_movement():
		return "Undead can't stand inside a building."
	record.post = coords
	record.in_crypt = false
	undead_changed.emit()
	return ""


func crypt_capacity() -> int:
	var capacity := 0
	for tile in field.all_tiles():
		if tile.state == TileModel.State.STRUCTURE:
			capacity += tile.building.crypt_capacity
	return capacity


func crypt_occupancy() -> int:
	var count := 0
	for record in undead:
		if record.in_crypt:
			count += 1
	return count


## Hides an undead in the Crypt: it won't fight, and no faction sees it (GDD §8.3).
func hide_in_crypt(record_id: int) -> String:
	var phase_error := _season_only()
	if phase_error != "":
		return phase_error
	var record := find_undead(record_id)
	if record == null:
		return "That undead is gone."
	if record.in_crypt:
		return "It's already in the Crypt."
	if crypt_capacity() == 0:
		return "Ned needs to build a Crypt first."
	if crypt_occupancy() >= crypt_capacity():
		return "The Crypt is full (%d/%d)." % [crypt_occupancy(), crypt_capacity()]
	record.in_crypt = true
	undead_changed.emit()
	return ""


## Combat undead out on the field, where troops can see them.
func visible_undead() -> Array[UndeadRecord]:
	var result: Array[UndeadRecord] = []
	for record in undead:
		if record.is_visible_to_troops():
			result.append(record)
	return result


func harvest_soul(amount: int = 1) -> void:
	if phase == Phase.GAME_OVER:
		return
	souls += amount
	souls_harvested_total += amount
	souls_changed.emit(souls)
	if config.mana_per_soul > 0.0 and phase == Phase.WAVE:
		regen_mana(config.mana_per_soul * amount)


func spend_mana(cost: float) -> bool:
	if mana < cost:
		return false
	mana -= cost
	mana_changed.emit(mana, config.max_mana)
	return true


func regen_mana(amount: float) -> void:
	if mana >= config.max_mana:
		return
	mana = minf(mana + amount, config.max_mana)
	mana_changed.emit(mana, config.max_mana)


## One of Ned's undead killed a faction's troop (GDD §8.3).
func undead_killed_troop(faction_id: StringName) -> void:
	ledger.change_reputation(faction_id, FactionLedger.NED,
		-config.undead_kill_reputation_penalty * config.undead_disdain_multiplier)


## Ned's spells or traps killed a faction's troop: the same small reputation loss as an undead kill.
func ned_killed_troop(faction_id: StringName) -> void:
	undead_killed_troop(faction_id)


## A tradesman or citizen died on the field. If Ned's side killed them (undead, spells, traps,
## GDD §8.3) their faction takes it very badly. Returns the reputation lost.
func civilian_died(faction_id: StringName, is_tradesman: bool, by_ned: bool) -> float:
	if not by_ned or not factions.has(faction_id):
		return 0.0
	var penalty := config.tradesman_kill_reputation_penalty if is_tradesman else config.citizen_kill_reputation_penalty
	ledger.change_reputation(faction_id, FactionLedger.NED, -penalty)
	civilian_killed.emit(faction_id, is_tradesman, penalty)
	return penalty


## A tradesman reached his destination's road: both towns profit (GDD §6.8).
func trade_arrived(home: StringName, destination: StringName) -> void:
	if phase == Phase.WAVE:
		ledger.trade_arrived(home, destination)


## What a killed tradesman leaves behind (GDD §6.3, §12.2): some of his town's common materials,
## and its specialty once the town is strong enough (whatever Ned's reputation).
func tradesman_goods(faction_id: StringName) -> Dictionary[StringName, int]:
	var goods: Dictionary[StringName, int] = {}
	var faction: FactionData = factions.get(faction_id)
	if faction == null:
		return goods
	for i in config.tradesman_goods:
		if faction.materials_sold.is_empty():
			break
		var item: StringName = faction.materials_sold[_rng.randi_range(0, faction.materials_sold.size() - 1)]
		goods[item] = goods.get(item, 0) + 1
	if faction.specialty != &"" and ledger.strength.get(faction_id, 0.0) >= faction.specialty_strength:
		goods[faction.specialty] = goods.get(faction.specialty, 0) + 1
	return goods


## Picks up to `count` of an item off a tile (e.g. a corpse's bones getting up and walking). Returns how many.
func take_loot(coords: Vector2i, item_id: StringName, count: int) -> int:
	var tile := field.get_tile(coords)
	if tile == null or count <= 0:
		return 0
	var taken := mini(count, tile.loot.get(item_id, 0))
	if taken <= 0:
		return 0
	tile.loot[item_id] -= taken
	if tile.loot[item_id] <= 0:
		tile.loot.erase(item_id)
	tile_changed.emit(coords)
	return taken


## An undead was destroyed for good. It leaves a bone behind where it fell.
func undead_destroyed(record_id: int, coords: Vector2i) -> void:
	var record := find_undead(record_id)
	if record == null:
		return
	undead.erase(record)
	var bones := record.kin if record.kin != &"" else &"human_bones"
	drop_loot(coords, bones, 1)
	undead_changed.emit()


## Laborers work at the start of each season (GDD §5.3): Zombie Tillers till the wild tile nearest
## their post, Ghoul Gatherers harvest the nearest ripe crop (or else the nearest pile of loot).
## Returns {"tilled": [coords], "gathered": [coords]}.
func _run_laborers() -> Dictionary:
	var tilled: Array[Vector2i] = []
	var gathered: Array[Vector2i] = []
	for record in undead:
		if not record.is_laborer() or record.in_crypt:
			continue
		for i in record.data.tills_per_season:
			var target := _nearest_tile(record.post, func(tile: TileModel) -> bool: return tile.state == TileModel.State.WILD)
			if target == Vector2i(-1, -1):
				break
			field.get_tile(target).till(config.tilled_soil_hp)
			tilled.append(target)
			tile_changed.emit(target)
		for i in record.data.harvests_per_season:
			var target := _nearest_tile(record.post, func(tile: TileModel) -> bool: return tile.state == TileModel.State.MATURE)
			if target == Vector2i(-1, -1):
				target = _nearest_tile(record.post, func(tile: TileModel) -> bool: return tile.has_loot())
			if target == Vector2i(-1, -1):
				break
			if _harvest_tile(field.get_tile(target)):
				gathered.append(target)
				tile_changed.emit(target)
	if not gathered.is_empty():
		inventory_changed.emit()
	return {"tilled": tilled, "gathered": gathered}


## The tile closest to `from` that passes `wanted` (a Callable taking a TileModel), or (-1, -1).
func _nearest_tile(from: Vector2i, wanted: Callable) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_distance := 1 << 30
	for tile in field.all_tiles():
		if not wanted.call(tile):
			continue
		var offset := tile.coords - from
		var distance := maxi(absi(offset.x), absi(offset.y)) * 10 + absi(offset.x) + absi(offset.y)
		if distance < best_distance:
			best = tile.coords
			best_distance = distance
	return best


# --- Buildings: upkeep and Bone Renovations (GDD §10.5, §11.1) -------------

## Every season, necromantic buildings eat souls (oldest building first). One that can't be paid
## goes dormant (no effect) and crumbles a little each season until it's paid again.
## Returns {"paid": souls spent, "dormant": [building names], "woke": [names], "collapsed": [names]}.
func _pay_upkeep() -> Dictionary:
	var result := {"paid": 0, "dormant": [], "woke": [], "collapsed": []}
	var due: Array[TileModel] = []
	for tile in field.all_tiles():
		if tile.state == TileModel.State.STRUCTURE and tile.building.soul_upkeep > 0:
			due.append(tile)
	due.sort_custom(func(a: TileModel, b: TileModel) -> bool: return a.built_order < b.built_order)
	var changed := false
	for tile in due:
		var cost := tile.building.soul_upkeep
		if souls >= cost:
			souls -= cost
			result.paid += cost
			if tile.dormant:
				tile.dormant = false
				result.woke.append(tile.building.display_name)
				changed = true
		else:
			if not tile.dormant:
				result.dormant.append(tile.building.display_name)
			tile.dormant = true
			changed = true
			var building_name := tile.building.display_name
			damage_structure(tile.coords, tile.max_hp * config.dormant_damage_fraction)
			if tile.state != TileModel.State.STRUCTURE:
				result.collapsed.append(building_name)
		tile_changed.emit(tile.coords)
	if result.paid > 0:
		souls_changed.emit(souls)
	if changed:
		buildings_changed.emit()
	return result


## The Bone Renovation the house has now (null if none).
## Damage the house's bone spikes deal back to each troop that strikes it (GDD §11.1). 0 without renovations.
func house_thorns() -> float:
	var renovation := current_renovation()
	return renovation.thorns_damage if renovation != null else 0.0


func current_renovation() -> BuildingData:
	for building: BuildingData in buildings.values():
		if building.renovation_stage == renovation_stage and renovation_stage > 0:
			return building
	return null


## The house's bones knit it back together after a wave, for souls (GDD §11.1): it repairs up to its
## stage's amount, never spends more souls than it needs, and skips the repair if Ned has none.
## Returns {"hp": repaired, "souls": spent}.
func _renovation_repair() -> Dictionary:
	var renovation := current_renovation()
	var missing := config.house_max_hp - house_hp
	if renovation == null or missing <= 0.0 or renovation.repair_souls <= 0 or souls <= 0:
		return {"hp": 0.0, "souls": 0}
	var per_soul := renovation.repair_per_wave / renovation.repair_souls
	var wanted := ceili(minf(missing, renovation.repair_per_wave) / per_soul - 0.0001)
	var spent := mini(wanted, souls)
	var repaired := minf(missing, spent * per_soul)
	souls -= spent
	house_hp += repaired
	souls_changed.emit(souls)
	house_hp_changed.emit(house_hp, config.house_max_hp)
	return {"hp": repaired, "souls": spent}


# --- Ned's Almanac (GDD §13.3) ---------------------------------------------

## "" if Ned can learn this Almanac page now, otherwise why not.
func check_almanac(node_id: StringName) -> String:
	var phase_error := _season_only()
	if phase_error != "":
		return phase_error
	var node: UpgradeNode = almanac.get(node_id)
	if node == null:
		return "There's no such page."
	if node_id in almanac_owned:
		return "Ned already knows this."
	if not node.is_available(almanac_owned):
		return "Learn a neighbouring page first."
	var missing := _missing_cost(node.cost)
	if missing != "":
		return "Needs %s." % missing
	return ""


## Pays for an Almanac page (mostly crops Ned grew) and applies it to this run right away.
func learn_almanac(node_id: StringName) -> String:
	var error := check_almanac(node_id)
	if error != "":
		return error
	var node := almanac[node_id]
	for key in node.cost:
		if key == UpgradeNode.GOLD:
			gold -= node.cost[key]
		elif crops.has(key):
			harvested[key] -= node.cost[key]
		else:
			materials[key] -= node.cost[key]
	almanac_owned.append(node_id)
	apply_upgrade(node)
	inventory_changed.emit()
	almanac_changed.emit()
	return ""


## Applies an upgrade's effects to this run's config, and carries the change over to what Ned has
## right now: more max energy or HP also tops up the current value, and tougher crops toughen the
## ones already in the ground.
func apply_upgrade(node: UpgradeNode) -> void:
	var before := {"ned": config.ned_max_hp, "house": config.house_max_hp, "energy": config.max_energy,
		"mana": config.max_mana, "crops": config.crop_hp_multiplier}
	node.apply_to(config)
	ned_hp = clampf(ned_hp + config.ned_max_hp - before.ned, 0.0, config.ned_max_hp)
	house_hp = clampf(house_hp + config.house_max_hp - before.house, 0.0, config.house_max_hp)
	max_energy = config.max_energy
	energy = clampi(energy + config.max_energy - int(before.energy), 0, max_energy)
	mana = clampf(mana, 0.0, config.max_mana)
	if not is_equal_approx(config.crop_hp_multiplier, before.crops) and before.crops > 0.0:
		var ratio: float = config.crop_hp_multiplier / before.crops
		for tile in field.all_tiles():
			if tile.has_crop_growing() or tile.state == TileModel.State.MATURE:
				tile.max_hp *= ratio
				tile.hp *= ratio
				tile_changed.emit(tile.coords)
	energy_changed.emit(energy, max_energy)
	ned_hp_changed.emit(ned_hp, config.ned_max_hp)
	house_hp_changed.emit(house_hp, config.house_max_hp)
	mana_changed.emit(mana, config.max_mana)


## "" if Ned has all of this, otherwise what's missing. Crop ids mean harvested crops.
func _missing_cost(cost: Dictionary[StringName, int]) -> String:
	var missing: PackedStringArray = []
	for key in cost:
		var have := 0
		var label := ""
		if key == UpgradeNode.GOLD:
			have = gold
			label = "gold"
		elif crops.has(key):
			have = harvested.get(key, 0)
			label = crops[key].display_name
		else:
			have = materials.get(key, 0)
			label = Items.display_name(key)
		if have < cost[key]:
			missing.append("%d more %s" % [cost[key] - have, label])
	return ", ".join(missing)


# --- The end of a run (GDD §13.2, §14.4) -----------------------------------

## "Let the Tome take me": the player ends a hopeless run (between waves only). It still pays Soul Ink.
func give_up() -> String:
	var phase_error := _season_only()
	if phase_error != "":
		return phase_error
	gave_up = true
	_end_run(false, "Ned lies down in the furrows and lets the Tome take him. Somewhere, a page turns.")
	return ""


## What this run is worth in Soul Ink, line by line: [{"label": String, "amount": int}].
func soul_ink_breakdown() -> Array[Dictionary]:
	var lines: Array[Dictionary] = []
	var years := year - 1
	var sources := [
		["Waves survived", waves_survived, config.ink_per_wave],
		["Souls harvested", souls_harvested_total, config.ink_per_soul],
		["Undead raised", undead_raised_total, config.ink_per_undead_raised],
		["Full years on the farm", years, config.ink_per_year],
	]
	for source in sources:
		var count: int = source[1]
		var rate: int = source[2]
		if count > 0 and rate > 0:
			lines.append({"label": "%s: %d × %d" % [source[0], count, rate], "amount": count * rate})
	return lines


func soul_ink_earned() -> int:
	var total := 0
	for line in soul_ink_breakdown():
		total += int(line.amount)
	return total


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
	if energy < town_cost():
		return "Ned is too tired for the trip. End the season to rest."
	return ""


## One trip to one town costs energy; while there, every town activity is free (GDD §5.4).
func visit_town(faction_id: StringName) -> String:
	var error := can_visit_town(faction_id)
	if error != "":
		return error
	energy -= town_cost()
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
	var undead_seen := {}
	mana = config.max_mana
	mana_changed.emit(mana, config.max_mana)
	var tradesmen: Array[Dictionary] = []
	var citizens: Array[Dictionary] = []
	if next_wave_factions.size() == 2:
		var a := next_wave_factions[0]
		var b := next_wave_factions[1]
		ledger.record_wave(next_wave_factions)
		# The arriving armies see Ned's undead first, and that can be what tips them into hostility.
		# Each Bone Renovation on the house counts as one more undead (GDD §11.1).
		for id in [a, b]:
			var penalty := 0.0
			for record in visible_undead():
				penalty += factions[id].disdain_for(record.kin) * config.undead_disdain_multiplier
			for kin in renovation_kin:
				penalty += factions[id].disdain_for(kin) * config.undead_disdain_multiplier
			if penalty > 0.0:
				ledger.change_reputation(id, FactionLedger.NED, -penalty)
			undead_seen[id] = penalty
		troops[a] = ledger.muster_troops(a, b)
		troops[b] = ledger.muster_troops(b, a)
		for id in [a, b]:
			hostile[id] = ledger.is_hostile_to_ned(id)
		tradesmen = _plan_tradesmen(a, b)
		citizens = _plan_citizens()
	current_wave = {"factions": next_wave_factions.duplicate(), "troops": troops, "hostile": hostile,
		"undead_seen": undead_seen, "tradesmen": tradesmen, "citizens": citizens}
	phase = Phase.WAVE
	phase_changed.emit(phase)
	return ""


## A troop marched out through another faction's road (GDD §6.8).
func troop_escaped(faction_id: StringName, into_faction: StringName, cost: float) -> void:
	ledger.troop_escaped(faction_id, into_faction, cost)


## Each fighting faction may send tradesmen to a third faction's road (GDD §6.3): one by chance,
## and a second once it's strong. [{"home": id, "destination": id}].
func _plan_tradesmen(a: StringName, b: StringName) -> Array[Dictionary]:
	var plan: Array[Dictionary] = []
	for pair in [[a, b], [b, a]]:
		var home: StringName = pair[0]
		if factions[home].tradesman == null or not ledger.is_alive(home):
			continue
		var count := 1 if _rng.randf() < config.tradesman_chance else 0
		if count > 0 and ledger.strength[home] >= config.second_tradesman_strength:
			count += 1
		for i in count:
			var destination := ledger.pick_trade_destination(home, pair[1], _rng)
			if destination != &"":
				plan.append({"home": home, "destination": destination})
	return plan


## Citizens of any living faction cross the field on errands to another faction's road.
func _plan_citizens() -> Array[Dictionary]:
	var plan: Array[Dictionary] = []
	var alive := ledger.alive_factions()
	if alive.size() < 2:
		return plan
	for i in _rng.randi_range(config.citizens_min, config.citizens_max):
		var home: StringName = alive[_rng.randi_range(0, alive.size() - 1)]
		if factions[home].citizen == null:
			continue
		var destination: StringName = home
		while destination == home:
			destination = alive[_rng.randi_range(0, alive.size() - 1)]
		plan.append({"home": home, "destination": destination})
	return plan


# --- Spells (GDD §10.5) ----------------------------------------------------

## Spells Ned knows this run, in spell-bar order.
func known_spells() -> Array[SpellData]:
	var result: Array[SpellData] = []
	for spell: SpellData in spells.values():
		if is_unlocked(spell.unlock_id):
			result.append(spell)
	result.sort_custom(func(x: SpellData, y: SpellData) -> bool: return x.order < y.order)
	return result


## "" if Ned can cast this spell right now (aim aside), otherwise why not.
func check_spell(spell_id: StringName) -> String:
	var spell: SpellData = spells.get(spell_id)
	if spell == null:
		return "There's no such spell."
	if not is_unlocked(spell.unlock_id):
		return LOCKED_TEXT
	if phase != Phase.WAVE:
		return "Spells are for the battle. Wait for the armies."
	if mana < spell.mana_cost:
		return "Not enough mana (%s costs %d)." % [spell.display_name, roundi(spell.mana_cost)]
	return ""


## Pays for a spell. Returns "" on success (the WaveDirector then makes it happen).
func cast_spell(spell_id: StringName) -> String:
	var error := check_spell(spell_id)
	if error != "":
		return error
	spend_mana(spells[spell_id].mana_cost)
	return ""


## "" if a Bone Wall can rise on this tile, otherwise why not. It can't block a road, cut the roads
## off from each other, or bury the house, a building or an undead's post.
func check_bone_wall(coords: Vector2i) -> String:
	var tile := field.get_tile(coords)
	if tile == null:
		return "Bone Walls rise on the field."
	if tile.bone_wall:
		return "There's already a wall there."
	if tile.state == TileModel.State.HOUSE or tile.state == TileModel.State.STRUCTURE:
		return "Something already stands there."
	if not undead_posted_at(coords).is_empty():
		return "One of Ned's undead stands guard there."
	if field.is_road_mouth(coords):
		return "That's where a road comes in. The armies need a way through."
	if not field.roads_stay_connected(coords):
		return "That would wall the roads off from each other."
	return ""


func raise_bone_wall(coords: Vector2i) -> String:
	var error := check_bone_wall(coords)
	if error != "":
		return error
	field.get_tile(coords).bone_wall = true
	tile_changed.emit(coords)
	return ""


func lower_bone_wall(coords: Vector2i) -> void:
	var tile := field.get_tile(coords)
	if tile != null and tile.bone_wall:
		tile.bone_wall = false
		tile_changed.emit(coords)


## Wave resolution (GDD §6.8): surviving crops grow, factions grow and cool off, ruined factions
## fall, the season advances, energy refills, Ned rests, and the next matchup is rolled.
## Returns crop counts ("grown", "matured", "destroyed", "fields_lost"), "fallen" (faction ids
## destroyed) and "tilled" (tiles laborers tilled), or {} if no wave was running.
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
			elif _rng.randf() < config.bonus_growth_chance and tile.grow():
				matured += 1
			tile_changed.emit(tile.coords)
	for tile in field.all_tiles():
		lower_bone_wall(tile.coords)  # The spell doesn't outlast the battle.
	var fallen := ledger.end_of_wave()
	var house_repair := _renovation_repair()
	waves_survived += 1
	season = Seasons.next(season)
	if season == Seasons.Season.SPRING:
		year += 1
	energy = max_energy
	ned_hp = config.ned_max_hp  # A season's rest heals Ned. The house needs repairs (GDD §5.5).
	for record in undead:
		record.hp = record.max_hp  # Ned patches his undead up between waves.
	current_wave = {}
	phase = Phase.SEASON
	_plan_next_wave(false)
	# Season start (GDD §5.3): laborers work, then buildings take their upkeep.
	var labor := _run_laborers()
	var upkeep := _pay_upkeep()
	energy_changed.emit(energy, max_energy)
	ned_hp_changed.emit(ned_hp, config.ned_max_hp)
	season_changed.emit(season, year)
	phase_changed.emit(phase)
	undead_changed.emit()
	_check_victory()
	return {"grown": grown, "matured": matured, "destroyed": _crops_destroyed_this_wave,
		"fields_lost": _fields_lost_this_wave, "fallen": fallen, "tilled": labor.tilled,
		"gathered": labor.gathered, "upkeep": upkeep, "house_repair": house_repair}


func _plan_next_wave(first: bool) -> void:
	rumor_known = config.rumors_known_at_season_start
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


## Boulders on the field's corners and fallen logs on the tiles beside them (GDD §4.5), so the
## quiet corners have to be cleared before Ned can farm them. A tile that isn't wild ground, or is
## a road mouth (on a tiny test field), is left alone.
func _place_obstacles() -> void:
	var last := field.size - 1
	var corner_data: BuildingData = buildings.get(config.corner_obstacle)
	var side_data: BuildingData = buildings.get(config.corner_side_obstacle)
	for corner: Vector2i in [Vector2i(0, 0), Vector2i(last, 0), Vector2i(0, last), Vector2i(last, last)]:
		var inward := Vector2i(1 if corner.x == 0 else -1, 1 if corner.y == 0 else -1)
		_place_obstacle(corner, corner_data)
		_place_obstacle(corner + Vector2i(inward.x, 0), side_data)
		_place_obstacle(corner + Vector2i(0, inward.y), side_data)


func _place_obstacle(coords: Vector2i, data: BuildingData) -> void:
	var tile := field.get_tile(coords)
	if data == null or tile == null or tile.state != TileModel.State.WILD or field.is_road_mouth(coords):
		return
	tile.build(data)


## What a dead troop drops besides its bones (GDD §6.3): `troop_goods_drop` picks, each a common
## material or a seed its town sells, or a purse of `troop_gold_min`-`troop_gold_max` gold.
func troop_goods(faction_id: StringName) -> Dictionary[StringName, int]:
	var goods: Dictionary[StringName, int] = {}
	var faction: FactionData = factions.get(faction_id)
	if faction == null:
		return goods
	var pool: Array[StringName] = []
	pool.append_array(faction.materials_sold)
	for crop_id in faction.seeds_sold:
		if crops.has(crop_id):
			pool.append(crop_id)
	if config.troop_gold_max > 0:
		pool.append(GOLD_LOOT)
	if pool.is_empty():
		return goods
	for i in config.troop_goods_drop:
		var item: StringName = pool[_rng.randi_range(0, pool.size() - 1)]
		var amount := 1
		if item == GOLD_LOOT:
			amount = _rng.randi_range(maxi(config.troop_gold_min, 1), maxi(config.troop_gold_max, config.troop_gold_min))
		goods[item] = goods.get(item, 0) + amount
	return goods


## A loot item's name for the player: "Wood", or "Carrot seeds" for a crop id.
func loot_name(item_id: StringName) -> String:
	if item_id == GOLD_LOOT:
		return "Gold"
	if crops.has(item_id):
		return "%s seeds" % crops[item_id].display_name
	return Items.display_name(item_id)


## Leaves items on a tile, e.g. bones where a troop died (GDD §10.1). Ignored off the field and on the house.
func drop_loot(coords: Vector2i, item_id: StringName, count: int) -> void:
	var tile := field.get_tile(coords)
	if tile == null or tile.state == TileModel.State.HOUSE or count <= 0:
		return
	tile.loot[item_id] = tile.loot.get(item_id, 0) + count
	tile_changed.emit(coords)


## Damages a building (collateral from fighting, GDD §6.4). At 0 HP it collapses to wild ground,
## and any undead hiding in a collapsed Crypt stumble out onto the rubble.
func damage_structure(coords: Vector2i, amount: float) -> void:
	var tile := field.get_tile(coords)
	if tile == null or tile.state != TileModel.State.STRUCTURE or amount <= 0.0:
		return
	var bucket_before := _health_bucket(tile)
	tile.hp -= amount
	if tile.hp > 0.0:
		if _health_bucket(tile) != bucket_before:
			tile_changed.emit(coords)
		return
	var lost_capacity := tile.building.crypt_capacity
	var drops := tile.building.clear_drops
	tile.revert_to_wild()
	for item_id in drops:
		tile.loot[item_id] = tile.loot.get(item_id, 0) + drops[item_id]
	tile_changed.emit(coords)
	buildings_changed.emit()
	if lost_capacity > 0:
		var overflow := crypt_occupancy() - crypt_capacity()
		for record in undead:
			if overflow <= 0:
				break
			if record.in_crypt:
				record.in_crypt = false
				record.post = coords
				overflow -= 1
		undead_changed.emit()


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
