extends SceneTree
## Headless tests for the run logic (RunState, FieldModel, TileModel), navigation (FieldNav)
## and the shipped data files. Run from the workspace root:
##   Godot_v4.7.2-stable_win64_console.exe --headless --path ned-the-reluctant-necromancer --script res://tests/test_run_state.gd

const S := Seasons.Season
const A := RunState.Action
const T := TileModel.State
const P := RunState.Phase

var _checks := 0
var _failures := 0


func _initialize() -> void:
	_test_new_run()
	_test_till()
	_test_sow()
	_test_energy_limit()
	_test_growth_and_harvest()
	_test_destroyed_tile_clears()
	_test_season_cycle()
	_test_house_and_bounds()
	_test_wave_phases()
	_test_crop_damage()
	_test_loot_and_harvest()
	_test_health_and_game_over()
	_test_nav_geometry()
	_test_nav_paths()
	_test_nav_constraints()
	_test_reputation_setup()
	_test_spend_share_and_muster()
	_test_wave_pairing()
	_test_escapes_growth_and_destruction()
	_test_wave_planning_in_run()
	_test_town_rules()
	_test_market_prices()
	_test_buying_and_selling()
	_test_donations()
	_test_rumors()
	_test_repairs()
	_test_victory()
	_test_summoning()
	_test_posting_and_crypt()
	_test_buildings()
	_test_undead_reputation()
	_test_laborers()
	_test_souls_and_mana()
	_test_undead_heal_and_death()
	_test_nav_structures()
	_test_shipped_data()
	_test_upgrade_nodes()
	_test_meta_progress()
	_test_almanac()
	_test_upgrade_hooks()
	_test_run_end()
	_test_shipped_webs()
	_test_unlocks()
	_test_m5_buildings()
	_test_upkeep()
	_test_renovations()
	_test_ghoul()
	_test_tradesmen_and_citizens()
	_test_smart_pairing()
	_test_spells_core()
	_test_shipped_m5_data()
	_test_obstacles()
	_test_troop_goods()
	_test_field_repair_cost()
	_test_build_site()
	_test_house_thorns()
	print("%d checks, %d failures" % [_checks, _failures])
	print("ALL TESTS PASSED" if _failures == 0 else "TESTS FAILED")
	quit(1 if _failures > 0 else 0)


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAIL: " + message)


func _crop(id: StringName, season: Seasons.Season, stages: int) -> CropData:
	var crop := CropData.new()
	crop.id = id
	crop.display_name = String(id).capitalize()
	crop.plant_season = season
	crop.growth_stages = stages
	crop.max_hp = 10
	return crop


func _make_run() -> RunState:
	var config := GameConfig.new()
	config.field_size = 7
	config.max_energy = 30
	config.till_cost = 10
	config.sow_cost = 10
	config.harvest_cost = 10
	config.ned_max_hp = 100.0
	config.house_max_hp = 200.0
	config.tilled_soil_hp = 20.0
	config.starting_tilled.append(Vector2i(2, 4))
	config.starting_seeds[&"potato"] = 2
	config.starting_seeds[&"wheat"] = 1
	var crop_list: Array[CropData] = [_crop(&"potato", S.SPRING, 2), _crop(&"wheat", S.SUMMER, 3)]
	return _must_exist(RunState.new(config, crop_list))


## If a game script fails to compile, .new() returns null and every later check would be skipped
## or crash quietly. Make that a loud failure instead.
func _must_exist(run: RunState) -> RunState:
	if run == null:
		_failures += 1
		printerr("FAIL: RunState couldn't be created. Is there a script error above?")
	return run


## Plays through one wave with nothing happening in it.
func _pass_season(run: RunState) -> Dictionary:
	run.start_wave()
	return run.resolve_wave()


func _test_new_run() -> void:
	var run := _make_run()
	_check(run.energy == 30 and run.max_energy == 30, "run starts with full energy")
	_check(run.season == S.SPRING and run.year == 1, "run starts in Spring, Year 1")
	_check(run.phase == P.SEASON, "run starts in the season phase")
	_check(run.field.house_coords == Vector2i(3, 3), "house is on the center tile")
	_check(run.field.get_tile(Vector2i(3, 3)).state == T.HOUSE, "center tile is the house")
	_check(run.field.get_tile(Vector2i(2, 4)).state == T.TILLED, "starting tiles are pre-tilled")
	_check(run.field.get_tile(Vector2i(0, 0)).state == T.WILD, "other tiles start wild")
	_check(run.seeds[&"potato"] == 2, "starting seeds are copied from config")
	_check(run.ned_hp == 100.0 and run.house_hp == 200.0, "Ned and the house start at full health")


func _test_till() -> void:
	var run := _make_run()
	var c := Vector2i(0, 0)
	_check(run.perform_action(A.TILL, c) == "", "can till wild ground")
	_check(run.field.get_tile(c).state == T.TILLED, "tilling makes the tile tilled")
	_check(run.field.get_tile(c).hp == 20.0, "fresh tilled soil has the configured durability")
	_check(run.field.get_tile(Vector2i(2, 4)).hp == 20.0, "pre-tilled starting tiles have durability too")
	_check(run.energy == 20, "tilling costs 10 energy")
	_check(run.perform_action(A.TILL, c) != "", "can't till an already tilled tile")
	_check(run.energy == 20, "a failed action costs no energy")


func _test_sow() -> void:
	var run := _make_run()
	var c := Vector2i(2, 4)
	_check(run.check_action(A.SOW, Vector2i(0, 0), &"potato") != "", "can't sow on wild ground")
	_check(run.check_action(A.SOW, c, &"wheat") != "", "can't sow a Summer seed in Spring")
	_check(run.check_action(A.SOW, c, &"") != "", "sowing needs a seed choice")
	_check(run.check_action(A.SOW, c, &"carrot") != "", "can't sow seeds Ned doesn't own")
	_check(run.perform_action(A.SOW, c, &"potato") == "", "can sow an in-season seed on tilled soil")
	var tile := run.field.get_tile(c)
	_check(tile.state == T.SOWN and tile.crop.id == &"potato" and tile.stage == 0, "sown tile holds the crop at stage 0")
	_check(tile.hp == 10.0 and tile.max_hp == 10.0, "a sown crop starts at the crop's full health")
	_check(run.seeds[&"potato"] == 1, "sowing uses up one seed")
	_check(run.perform_action(A.SOW, c, &"potato") != "", "can't sow on an occupied tile")


func _test_energy_limit() -> void:
	var run := _make_run()
	run.perform_action(A.TILL, Vector2i(0, 0))
	run.perform_action(A.TILL, Vector2i(1, 0))
	run.perform_action(A.TILL, Vector2i(2, 0))
	_check(run.energy == 0, "three actions use up 30 energy")
	_check(run.perform_action(A.TILL, Vector2i(3, 0)) != "", "no actions without energy")
	_check(run.field.get_tile(Vector2i(3, 0)).state == T.WILD, "a failed action doesn't change the tile")
	_pass_season(run)
	_check(run.energy == 30, "energy refills after the wave")


func _test_growth_and_harvest() -> void:
	var run := _make_run()
	var c := Vector2i(2, 4)
	run.perform_action(A.SOW, c, &"potato")
	_check(run.check_action(A.HARVEST, c) != "", "can't harvest a growing crop")
	var summary := _pass_season(run)
	var tile := run.field.get_tile(c)
	_check(tile.state == T.SOWN and tile.stage == 1, "crop grows one stage per wave")
	_check(summary.grown == 1 and summary.matured == 0, "summary counts growth")
	summary = _pass_season(run)
	_check(tile.state == T.MATURE and tile.stage == 2, "a 2-stage crop is ripe after 2 waves")
	_check(summary.matured == 1, "summary counts crops that ripened")
	_pass_season(run)
	_check(tile.stage == 2 and tile.state == T.MATURE, "ripe crops don't keep growing")
	_check(run.perform_action(A.HARVEST, c) == "", "can harvest a ripe crop")
	_check(run.harvested.get(&"potato", 0) == 1, "harvest adds produce to inventory")
	_check(tile.state == T.TILLED and tile.crop == null, "harvested tile goes back to tilled soil")
	_check(tile.hp == 20.0, "soil is back at full durability after a harvest")


func _test_destroyed_tile_clears() -> void:
	var run := _make_run()
	var c := Vector2i(2, 4)
	run.perform_action(A.SOW, c, &"potato")
	run.start_wave()
	run.damage_tile(c, 100.0)
	run.resolve_wave()
	var tile := run.field.get_tile(c)
	_check(tile.state == T.WILD and tile.crop == null, "a destroyed crop leaves wild ground")
	_check(run.check_action(A.HARVEST, c) != "", "there's nothing to harvest where a crop was destroyed")
	_check(run.check_action(A.TILL, c) == "", "the ground must be tilled again before replanting")


func _test_season_cycle() -> void:
	var run := _make_run()
	var expected: Array[Seasons.Season] = [S.SUMMER, S.FALL, S.WINTER, S.SPRING]
	for season in expected:
		_pass_season(run)
		_check(run.season == season, "season advances to %s" % Seasons.display_name(season))
	_check(run.year == 2, "a new year starts in Spring")
	_check(run.waves_survived == 4, "waves survived are counted")


func _test_house_and_bounds() -> void:
	var run := _make_run()
	for action: RunState.Action in [A.TILL, A.SOW, A.HARVEST]:
		_check(run.check_action(action, run.field.house_coords, &"potato") != "", "no actions on the house tile")
	_check(run.check_action(A.TILL, Vector2i(-1, 0)) != "", "no actions outside the field")
	_check(run.check_action(A.TILL, Vector2i(7, 7)) != "", "no actions past the far edge")
	_check(run.field.get_tile(Vector2i(7, 0)) == null, "out-of-bounds tiles are null")


func _test_wave_phases() -> void:
	var run := _make_run()
	_check(run.resolve_wave().is_empty(), "can't resolve a wave that hasn't started")
	_check(run.start_wave() == "", "can start a wave from the season phase")
	_check(run.phase == P.WAVE, "phase is WAVE during a wave")
	_check(run.start_wave() != "", "can't start a second wave mid-wave")
	_check(run.check_action(A.TILL, Vector2i(0, 0)) == RunState.WAVE_IN_PROGRESS, "no farming actions during a wave")
	_check(run.season == S.SPRING, "the season doesn't change until the wave ends")
	run.resolve_wave()
	_check(run.phase == P.SEASON and run.season == S.SUMMER, "resolving returns to the season phase and advances it")


func _test_crop_damage() -> void:
	var run := _make_run()
	var c := Vector2i(2, 4)
	run.perform_action(A.SOW, c, &"potato")
	run.start_wave()
	var tile := run.field.get_tile(c)
	run.damage_tile(c, 4.0)
	_check(tile.state == T.SOWN and is_equal_approx(tile.hp, 6.0), "damage lowers crop HP")
	run.damage_tile(c, 0.5)
	_check(is_equal_approx(tile.hp, 5.5), "small trample ticks add up")
	run.damage_tile(c, 10.0)
	_check(tile.state == T.WILD and tile.crop == null, "a crop at 0 HP is lost and the tile reverts to wild ground")
	run.damage_tile(c, 5.0)
	_check(tile.state == T.WILD and tile.hp == 0.0, "wild ground can't be damaged further")

	# Bare tilled soil wears down too.
	var soil := Vector2i(0, 0)
	run.field.get_tile(soil).till(20.0)
	run.damage_tile(soil, 15.0)
	_check(run.field.get_tile(soil).state == T.TILLED, "lightly trampled soil stays tilled")
	run.damage_tile(soil, 6.0)
	_check(run.field.get_tile(soil).state == T.WILD, "soil trampled to 0 reverts to wild ground")

	# Loot survives the tile being trampled.
	var bones := Vector2i(1, 1)
	run.field.get_tile(bones).till(20.0)
	run.drop_loot(bones, &"orc_bones", 2)
	run.damage_tile(bones, 50.0)
	_check(run.field.get_tile(bones).loot_total() == 2, "bones stay put when the tile is trampled")

	var summary := run.resolve_wave()
	_check(summary.destroyed == 1 and summary.grown == 0, "destroyed crops are counted and don't grow")
	_check(summary.fields_lost == 2, "trampled tilled fields are counted separately")


func _test_loot_and_harvest() -> void:
	var run := _make_run()
	var wild := Vector2i(0, 0)
	run.drop_loot(wild, &"orc_bones", 2)
	run.drop_loot(wild, &"orc_bones", 2)
	run.drop_loot(wild, &"human_bones", 1)
	run.drop_loot(run.field.house_coords, &"orc_bones", 2)
	_check(run.field.get_tile(wild).loot_total() == 5, "bones pile up on a tile")
	_check(not run.field.get_tile(run.field.house_coords).has_loot(), "nothing lands on the house")
	_check(run.check_action(A.HARVEST, wild) == "", "can harvest bones from wild ground")
	run.perform_action(A.HARVEST, wild)
	_check(run.materials.get(&"orc_bones", 0) == 4 and run.materials.get(&"human_bones", 0) == 1, "harvest collects bones")
	_check(not run.field.get_tile(wild).has_loot() and run.field.get_tile(wild).state == T.WILD, "the tile is emptied but not tilled")

	# Harvesting bones off a growing crop leaves the crop alone.
	var c := Vector2i(2, 4)
	run.perform_action(A.SOW, c, &"potato")
	run.drop_loot(c, &"human_bones", 2)
	_check(run.check_action(A.HARVEST, c) == "", "can harvest bones from a growing crop's tile")
	run.perform_action(A.HARVEST, c)
	var tile := run.field.get_tile(c)
	_check(tile.state == T.SOWN and not tile.has_loot(), "the growing crop stays after collecting bones")
	_check(run.materials[&"human_bones"] == 3, "bones are added to the existing stock")


func _test_health_and_game_over() -> void:
	var run := _make_run()
	run.start_wave()
	run.damage_ned(30.0)
	_check(run.ned_hp == 70.0, "Ned takes damage")
	run.resolve_wave()
	_check(run.ned_hp == 100.0, "Ned heals between waves")

	run.start_wave()
	run.damage_house(50.0)
	run.resolve_wave()
	_check(run.house_hp == 150.0, "house damage persists between waves")

	var reasons: Array[String] = []
	run.run_ended.connect(func(victory: bool, reason: String) -> void:
		if not victory:
			reasons.append(reason))
	run.start_wave()
	run.damage_ned(500.0)
	_check(run.ned_hp == 0.0 and run.phase == P.GAME_OVER, "Ned at 0 HP ends the run")
	_check(reasons.size() == 1, "game_over fires once")
	run.damage_house(500.0)
	_check(reasons.size() == 1 and run.house_hp == 150.0, "nothing more happens after game over")
	_check(run.check_action(A.TILL, Vector2i(0, 0)) == RunState.RUN_OVER, "no actions after game over")
	_check(run.start_wave() != "" and run.resolve_wave().is_empty(), "no waves after game over")

	var run2 := _make_run()
	run2.start_wave()
	run2.damage_house(250.0)
	_check(run2.phase == P.GAME_OVER, "the house at 0 HP ends the run")


func _test_nav_geometry() -> void:
	var nav := FieldNav.new(_make_run().field)
	_check(nav.tile_to_world(Vector2i(3, 3)) == Vector3.ZERO, "the house tile is at the world origin")
	for c in [Vector2i(0, 0), Vector2i(6, 6), Vector2i(2, 5)]:
		_check(nav.world_to_tile(nav.tile_to_world(c)) == c, "tile %s round-trips through world space" % c)
	_check(nav.is_tile_blocked(Vector2i(3, 3)) and not nav.is_tile_blocked(Vector2i(3, 4)), "only the house is blocked")
	var north := nav.ingress_point(Vector2i(0, -1))
	_check(north.z < -nav.half_extent() and is_zero_approx(north.x), "the north ingress is on the north road")
	_check(nav.distance_to_obstacle(Vector3.ZERO) == 0.0, "the house center is inside the obstacle")
	_check(is_equal_approx(nav.distance_to_obstacle(Vector3(0, 0, 3)), 1.0), "distance to the house edge")


func _test_nav_paths() -> void:
	var nav := FieldNav.new(_make_run().field)
	# North road to south road: straight through would hit the house, so the route must go around.
	var from := nav.ingress_point(Vector2i(0, -1))
	var to := nav.ingress_point(Vector2i(0, 1))
	var path := nav.find_path(from, to, 0.4)
	_check(not path.is_empty(), "there's a route from the north road to the south road")
	_check(path[path.size() - 1] == to, "the route ends at the destination")
	var clear := true
	var previous := from
	for point in path:
		if not nav.has_line_of_sight(previous, point, 0.35):
			clear = false
		previous = point
	_check(clear, "no leg of the route passes through the house")
	_check(path.size() <= 4, "the route is smoothed (got %d legs)" % path.size())

	# Open ground: one straight leg.
	var a := nav.tile_to_world(Vector2i(0, 6)) + Vector3(1.3, 0, -0.7)
	var b := nav.tile_to_world(Vector2i(2, 6))
	var straight := nav.find_path(a, b, 0.4)
	_check(straight.size() == 1 and straight[0] == b, "an unobstructed route is a single straight leg")
	_check(nav.find_path(a, nav.tile_to_world(Vector2i(3, 3))).is_empty(), "the house itself is unreachable")

	# Neighbouring roads meet at a corner of the field; the open ground there is off-limits.
	var half := nav.half_extent()
	_check(not nav.is_walkable_point(Vector3(-half - 3.0, 0, -half - 3.0)), "the ground beyond a field corner isn't walkable")
	_check(nav.is_walkable_point(Vector3(1.5, 0, -half - 4.0)), "roads are walkable")
	_check(nav.is_walkable_point(Vector3(half - 0.5, 0, half - 0.5)), "the whole field is walkable")
	var north_road := nav.ingress_point(Vector2i(0, -1))
	var east_edge := nav.edge_point(Vector2i(1, 0))
	_check(not nav.has_line_of_sight(north_road, east_edge, 0.35), "no straight line across the open corner between two roads")
	var corner_path := nav.find_path(north_road, east_edge, 0.35)
	var stays_on := not corner_path.is_empty()
	var from_point := north_road
	for point in corner_path:
		if not nav.has_line_of_sight(from_point, point, 0.0):
			stays_on = false
		from_point = point
	_check(stays_on, "a route from one road to the neighbouring road stays on the field")
	var strayed := Vector3(half + 3.0, 0, -half - 3.0)
	_check(nav.is_walkable_point(nav.constrain_to_walkable_area(strayed)), "a mover shoved off the map is put back on it")


func _test_nav_constraints() -> void:
	var nav := FieldNav.new(_make_run().field)
	var pushed := nav.push_out_of_obstacles(Vector3(0.5, 0, 1.5), 0.35)
	_check(nav.distance_to_obstacle(pushed) >= 0.35 - 0.001, "movers are pushed out of the house")
	_check(is_equal_approx(pushed.x, 0.5), "the push takes the shortest way out")
	var clamped := nav.constrain_to_field(Vector3(-100, 0, 100), 0.35)
	_check(is_equal_approx(clamped.x, -nav.half_extent() + 0.35) and is_equal_approx(clamped.z, nav.half_extent() - 0.35), "Ned is kept on the field")


# --- Factions, towns, repairs (Milestone 2) ----------------------------------

func _unit(id: StringName, cost: float) -> UnitData:
	var unit := UnitData.new()
	unit.id = id
	unit.strength_cost = cost
	unit.bone_item = &"human_bones"
	return unit


func _faction(id: StringName, dir: Vector2i, rival: StringName, cost: float, seed_ids: Array[StringName],
		material_ids: Array[StringName], specialty: StringName) -> FactionData:
	var faction := FactionData.new()
	faction.id = id
	faction.display_name = String(id).capitalize()
	faction.direction = dir
	faction.rival = rival
	faction.troop = _unit(StringName(String(id) + "_troop"), cost)
	faction.seeds_sold = seed_ids
	faction.materials_sold = material_ids
	faction.specialty = specialty
	faction.specialty_strength = 90.0
	# Disdain for undead, as in the shipped data.
	var disdain := {&"humans": [2.0, 2.0], &"elves": [2.0, 2.0], &"orcs": [0.5, 0.5], &"dwarves": [1.0, 2.0]}
	var race := {&"humans": &"human_bones", &"elves": &"elf_bones", &"orcs": &"orc_bones", &"dwarves": &"dwarf_bones"}
	faction.undead_disdain = disdain[id][0]
	faction.kin_disdain = disdain[id][1]
	faction.kin_bones = race[id]
	return faction


func _undead_type(id: StringName, recipe: Dictionary, kin: StringName, laborer := false) -> UndeadData:
	var undead_type := UndeadData.new()
	undead_type.id = id
	undead_type.display_name = String(id).capitalize()
	for key in recipe:
		undead_type.recipe[key] = recipe[key]
	undead_type.kin_bones = kin
	undead_type.max_hp = 30.0
	if laborer:
		undead_type.role = UndeadData.Role.LABORER
		undead_type.tills_per_season = 1
	return undead_type


## A run with four test factions mirroring the real setup, a fixed random seed, and default tuning.
func _make_world_run() -> RunState:
	var config := GameConfig.new()  # Script defaults: strength 60, rival rep -40, others -10...
	config.starting_seeds[&"potato"] = 2
	config.starting_gold = 100
	var crop_list: Array[CropData] = [_crop(&"potato", S.SPRING, 2), _crop(&"wheat", S.SUMMER, 3)]
	crop_list[0].sell_value = 4
	crop_list[0].seed_price = 2
	crop_list[1].sell_value = 9
	crop_list[1].seed_price = 3
	var p: Array[StringName] = [&"potato"]
	var w: Array[StringName] = [&"wheat"]
	var none: Array[StringName] = []
	var faction_list: Array[FactionData] = [
		_faction(&"humans", Vector2i(0, -1), &"orcs", 2.0, p, [&"metal", &"wood"] as Array[StringName], &"human_cloth"),
		_faction(&"elves", Vector2i(1, 0), &"dwarves", 2.0, w, [&"wood", &"thatch"] as Array[StringName], &"elvenwood"),
		_faction(&"orcs", Vector2i(0, 1), &"humans", 3.0, none, [&"stone", &"thatch"] as Array[StringName], &"orcish_hide"),
		_faction(&"dwarves", Vector2i(-1, 0), &"elves", 3.0, none, [&"stone", &"metal"] as Array[StringName], &"dwarven_steel"),
	]
	var undead_list: Array[UndeadData] = [
		_undead_type(&"footman", {&"souls": 1, &"human_bones": 3}, &"human_bones"),
		_undead_type(&"shieldbearer", {&"souls": 1, &"dwarf_bones": 3}, &"dwarf_bones"),
		_undead_type(&"tiller", {&"souls": 1, &"any_bones": 2}, &"", true),
	]
	var crypt := BuildingData.new()
	crypt.id = &"crypt"
	crypt.display_name = "Crypt"
	crypt.build_cost[&"stone"] = 4
	crypt.build_cost[&"wood"] = 3
	crypt.max_hp = 100.0
	crypt.crypt_capacity = 2
	var building_list: Array[BuildingData] = [crypt]
	return _must_exist(RunState.new(config, crop_list, faction_list, 1234, undead_list, building_list))


func _test_reputation_setup() -> void:
	var run := _make_world_run()
	var l := run.ledger
	_check(l.reputation(&"humans", &"orcs") == -40.0 and l.reputation(&"orcs", &"humans") == -40.0, "rivals start at -40")
	_check(l.reputation(&"humans", &"elves") == -10.0, "other factions start at -10")
	_check(l.reputation(&"dwarves", FactionLedger.NED) == 0.0, "everyone starts neutral toward Ned")
	l.change_reputation(&"humans", &"elves", 30.0)
	_check(l.reputation(&"humans", &"elves") == 20.0 and l.reputation(&"elves", &"humans") == -10.0, "reputation is one-sided")
	l.change_reputation(&"humans", &"elves", 500.0)
	_check(l.reputation(&"humans", &"elves") == 100.0, "reputation is capped at 100")
	_check(l.tier_of(75.0) == FactionLedger.Tier.ALLIED and l.tier_of(74.0) == FactionLedger.Tier.FRIENDLY, "Allied starts at 75")
	_check(l.tier_of(25.0) == FactionLedger.Tier.FRIENDLY and l.tier_of(0.0) == FactionLedger.Tier.NEUTRAL, "Friendly starts at 25")
	_check(l.tier_of(-25.0) == FactionLedger.Tier.WARY and l.tier_of(-50.0) == FactionLedger.Tier.HOSTILE, "Wary at -25, Hostile at -50")
	l.set_reputation(&"orcs", FactionLedger.NED, -60.0)
	_check(l.is_hostile_to_ned(&"orcs") and not l.is_hostile_to_ned(&"humans"), "hostility toward Ned is per faction")


func _test_spend_share_and_muster() -> void:
	var run := _make_world_run()
	var l := run.ledger
	l.set_reputation(&"humans", &"orcs", -100.0)
	_check(is_equal_approx(l.spend_share(&"humans", &"orcs"), 0.5), "full hatred spends 50% of strength")
	l.set_reputation(&"humans", &"orcs", 0.0)
	_check(is_equal_approx(l.spend_share(&"humans", &"orcs"), 0.1), "neutral spends 10%")
	l.set_reputation(&"humans", &"orcs", -40.0)
	_check(is_equal_approx(l.spend_share(&"humans", &"orcs"), 0.26), "rival hatred (-40) spends 26%")
	l.set_reputation(&"humans", &"orcs", 25.0)
	_check(is_equal_approx(l.spend_share(&"humans", &"orcs"), 0.05), "friendly factions spend less")
	l.set_reputation(&"humans", &"orcs", 50.0)
	_check(l.spend_share(&"humans", &"orcs") == 0.0, "at peace they don't fight at all")

	l.set_reputation(&"humans", &"orcs", -40.0)
	var count := l.muster_troops(&"humans", &"orcs")
	_check(count == 7, "60 strength x 26%% / cost 2 = 7 troops (got %d)" % count)
	_check(is_equal_approx(l.strength[&"humans"], 46.0), "mustered troops are paid for out of strength")
	l.set_reputation(&"elves", &"humans", 60.0)
	_check(l.muster_troops(&"elves", &"humans") == 0 and l.strength[&"elves"] == 60.0, "a faction at peace sends no one and spends nothing")
	l.strength[&"dwarves"] = 3.5
	_check(l.muster_troops(&"dwarves", &"elves") == 1, "a weak but angry faction still sends one troop")


func _test_wave_pairing() -> void:
	var run := _make_world_run()
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	var counts := {}
	for i in 3000:
		var pair := run.ledger.pick_wave_pair(rng)
		var key := "%s-%s" % [pair[0], pair[1]]
		counts[key] = counts.get(key, 0) + 1
	_check(counts.size() == 6, "all six matchups can happen (got %d)" % counts.size())
	var rival_pairs: int = counts.get("humans-orcs", 0) + counts.get("elves-dwarves", 0)
	_check(rival_pairs > 1300, "rivals fight more often than chance (%d of 3000)" % rival_pairs)
	run.ledger.destroyed[&"orcs"] = true
	var saw_orcs := false
	for i in 300:
		if &"orcs" in run.ledger.pick_wave_pair(rng):
			saw_orcs = true
	_check(not saw_orcs, "destroyed factions don't fight")


func _test_escapes_growth_and_destruction() -> void:
	var run := _make_world_run()
	var l := run.ledger
	run.troop_escaped(&"humans", &"orcs", 2.0)
	_check(l.strength[&"orcs"] == 58.0, "an escaped troop weakens the faction it marched into")
	_check(l.reputation(&"orcs", &"humans") == -42.0, "and that faction resents the attacker more")
	l.set_reputation(&"humans", &"elves", -30.0)
	l.strength[&"dwarves"] = 2.0  # Below the cost of one axeman (3).
	var fallen := l.end_of_wave()
	_check(is_equal_approx(l.strength[&"humans"], 66.0), "strength grows 10% after a wave")
	_check(is_equal_approx(l.reputation(&"humans", &"elves"), -29.0), "grudges drift 5% back toward the start")
	var expected_fallen: Array[StringName] = [&"dwarves"]
	_check(fallen == expected_fallen and not l.is_alive(&"dwarves"), "a faction that can't afford a troop is destroyed")
	_check(not &"dwarves" in l.alive_factions(), "destroyed factions are out of the war")
	_check(run.can_visit_town(&"dwarves") != "", "a destroyed faction's town is ruins")


func _test_wave_planning_in_run() -> void:
	var run := _make_world_run()
	var tutorial_pair: Array[StringName] = [&"humans", &"orcs"]
	_check(run.next_wave_factions == tutorial_pair, "the first wave is Humans vs Orcs")
	_check(not run.rumor_known, "the matchup starts unknown")
	run.ledger.set_reputation(&"orcs", FactionLedger.NED, -80.0)
	run.start_wave()
	var plan := run.current_wave
	_check(plan.factions == [&"humans", &"orcs"], "the wave uses the planned matchup")
	_check(plan.troops[&"humans"] == 7 and plan.troops[&"orcs"] == 5, "troop counts come from strength and hatred (got %s)" % [plan.troops])
	_check(plan.hostile[&"orcs"] and not plan.hostile[&"humans"], "hostility toward Ned is recorded per side")
	var result := run.resolve_wave()
	_check(result.fallen.is_empty(), "no one falls in a normal wave")
	_check(run.next_wave_factions.size() == 2 and run.current_wave.is_empty(), "the next matchup is rolled after the wave")


func _test_town_rules() -> void:
	var run := _make_world_run()
	_check(run.buy(&"potato") == RunState.NOT_IN_TOWN, "can't trade without visiting a town")
	_check(run.visit_town(&"humans") == "", "can visit a friendly-enough town")
	_check(run.energy == 20 and run.town_faction == &"humans", "the trip costs 10 energy")
	_check(run.visit_town(&"elves") != "", "one town per trip")
	run.buy(&"potato")
	run.buy(&"potato")
	_check(run.energy == 20, "trading in town costs no extra energy")
	run.leave_town()
	_check(run.town_faction == &"", "Ned can leave town")
	run.ledger.set_reputation(&"orcs", FactionLedger.NED, -55.0)
	_check(run.can_visit_town(&"orcs") != "", "hostile towns turn Ned away")
	run.energy = 5
	_check(run.can_visit_town(&"elves") != "", "the trip needs energy")
	run.energy = 30
	run.visit_town(&"elves")
	run.start_wave()
	_check(run.town_faction == &"", "the wave starting brings Ned home")
	_check(run.can_visit_town(&"elves") == RunState.WAVE_IN_PROGRESS, "no town trips during a wave")


func _test_market_prices() -> void:
	var run := _make_world_run()
	var l := run.ledger
	_check(Market.buy_price(run, &"humans", &"potato") == 2, "neutral pays the base seed price")
	_check(Market.buy_price(run, &"humans", &"wood") == 4, "neutral pays the base material price")
	l.set_reputation(&"humans", FactionLedger.NED, -30.0)
	_check(Market.buy_price(run, &"humans", &"wood") == 5, "wary pays 25% more (rounded up)")
	l.set_reputation(&"humans", FactionLedger.NED, 80.0)
	_check(Market.buy_price(run, &"humans", &"wood") == 4 and Market.buy_price(run, &"humans", &"metal") == 7, "allied gets 20% off (8 metal -> 7)")
	l.set_reputation(&"humans", FactionLedger.NED, 0.0)
	_check(Market.sell_price(run, &"humans", &"potato") == 2, "a town pays 60% for crops it grows itself (4 -> 2)")
	_check(Market.sell_price(run, &"elves", &"potato") == 4, "other towns pay full price")
	l.set_reputation(&"elves", FactionLedger.NED, 30.0)
	_check(Market.sell_price(run, &"elves", &"wheat") == 5, "friendly pays 10% more, except for their own crop (9 x 1.1 x 0.6)")


func _test_buying_and_selling() -> void:
	var run := _make_world_run()
	run.visit_town(&"humans")
	_check(run.buy(&"potato", 3) == "" and run.gold == 94 and run.seeds[&"potato"] == 5, "buying seeds costs gold and adds seeds")
	_check(run.buy(&"wood", 2) == "" and run.materials[&"wood"] == 2, "buying materials adds materials")
	_check(run.buy(&"thatch") != "", "a town only sells what it makes")
	_check(run.buy(&"human_cloth") != "", "the specialty starts locked")
	run.ledger.strength[&"humans"] = 95.0
	_check(run.buy(&"human_cloth") != "", "strength alone doesn't unlock the specialty")
	run.ledger.set_reputation(&"humans", FactionLedger.NED, 30.0)
	_check(run.buy(&"human_cloth") == "" and run.materials[&"human_cloth"] == 1, "strong + Friendly unlocks the specialty")
	run.gold = 1
	_check(run.buy(&"metal") != "" and run.gold == 1, "can't buy what Ned can't afford")
	run.harvested[&"potato"] = 3
	run.ledger.set_reputation(&"humans", FactionLedger.NED, 0.0)
	_check(run.sell_crop(&"potato", 2) == "" and run.gold == 5 and run.harvested[&"potato"] == 1, "selling pays gold (2 each here)")
	_check(run.ledger.reputation(&"humans", FactionLedger.NED) > 0.0, "selling improves reputation a little")
	_check(run.sell_crop(&"potato", 5) != "", "can't sell more than Ned has")


func _test_donations() -> void:
	var run := _make_world_run()
	var l := run.ledger
	run.visit_town(&"humans")
	_check(run.donate_gold(10) == "" and run.gold == 90, "donating gold spends it")
	_check(is_equal_approx(l.reputation(&"humans", FactionLedger.NED), 2.0), "10 gold buys +2 reputation")
	_check(is_equal_approx(l.strength[&"humans"], 65.0), "donations make the faction stronger")
	_check(is_equal_approx(l.reputation(&"orcs", FactionLedger.NED), -1.0), "the rival takes offense (half the gain)")
	run.materials[&"wood"] = 5
	run.donate_goods(&"wood", 5)  # 20 gold of value, but the Humans make wood themselves.
	_check(is_equal_approx(l.reputation(&"humans", FactionLedger.NED), 4.0), "goods the town makes are worth half the reputation")
	run.materials[&"thatch"] = 2
	run.donate_goods(&"thatch", 2)  # 6 gold of value, not made by Humans.
	_check(is_equal_approx(l.reputation(&"humans", FactionLedger.NED), 5.2), "other goods count fully")
	run.materials[&"orc_bones"] = 2
	_check(run.donate_goods(&"orc_bones", 2) != "" and run.materials[&"orc_bones"] == 2, "towns won't take bones")


func _test_rumors() -> void:
	var run := _make_world_run()
	_check(run.hear_rumors() == RunState.NOT_IN_TOWN, "rumors are heard in town")
	run.visit_town(&"elves")
	run.hear_rumors()
	_check(run.rumor_known, "listening reveals the next matchup")
	_pass_season(run)
	_check(not run.rumor_known, "each season's matchup has to be heard anew")


func _test_repairs() -> void:
	var run := _make_world_run()
	var A_REPAIR := RunState.Action.REPAIR
	var c := Vector2i(2, 4)
	run.field.get_tile(c).till(40.0)
	_check(run.check_action(A_REPAIR, c) != "", "an undamaged field doesn't need repair")
	run.field.get_tile(c).hp = 12.0
	_check(run.perform_action(A_REPAIR, c) == "" and run.field.get_tile(c).hp == 40.0, "field repair restores full durability")
	_check(run.energy == 20 and run.materials.is_empty(), "field repairs cost energy only")
	_check(run.check_action(A_REPAIR, Vector2i(0, 0)) != "", "wild ground can't be repaired")

	var house := run.field.house_coords
	_check(run.check_action(A_REPAIR, house) != "", "a healthy house doesn't need repair")
	run.house_hp = 300.0
	_check(run.check_action(A_REPAIR, house) != "", "house repairs need materials")
	run.materials[&"wood"] = 3
	run.materials[&"thatch"] = 2
	_check(run.perform_action(A_REPAIR, house) == "" and run.house_hp == 400.0 and run.materials[&"wood"] == 1, "wood is used first: +100 HP for 2 wood")
	_check(run.perform_action(A_REPAIR, house) == "" and run.house_hp == 450.0 and run.materials[&"thatch"] == 0, "thatch repairs half as much")
	run.energy = 30
	run.house_hp = 480.0
	run.materials[&"wood"] = 2
	run.perform_action(A_REPAIR, house, &"wood")
	_check(run.house_hp == 500.0, "repairs don't overfill the house")
	run.house_hp = 300.0
	run.materials[&"wood"] = 4
	run.materials[&"thatch"] = 2
	run.perform_action(A_REPAIR, house, &"thatch")
	_check(run.house_hp == 350.0 and run.materials[&"wood"] == 4, "the player can choose thatch")
	_check(run.check_action(A_REPAIR, house, &"thatch") != "", "can't repair with a material Ned has run out of")


func _test_victory() -> void:
	var run := _make_world_run()
	for id in [&"orcs", &"elves", &"dwarves"]:
		run.ledger.destroyed[id] = true
	run.start_wave()
	run.resolve_wave()
	_check(not run.won and run.phase == P.SEASON, "being the last faction standing isn't enough without Allied standing")
	var outcomes: Array = []
	run.run_ended.connect(func(victory: bool, _reason: String) -> void: outcomes.append(victory))
	run.ledger.set_reputation(&"humans", FactionLedger.NED, 90.0)
	run.start_wave()
	run.resolve_wave()
	_check(run.won and run.phase == P.GAME_OVER and outcomes == [true], "Allied with the last faction standing wins the run")


# --- Necromancy (Milestone 3) ------------------------------------------------

const SUMMON := RunState.Action.SUMMON
const BUILD := RunState.Action.BUILD


func _test_summoning() -> void:
	var run := _make_world_run()
	var c := Vector2i(0, 0)
	_check(run.check_action(SUMMON, c, &"footman") != "", "summoning needs souls and bones")
	run.souls = 2
	run.materials[&"human_bones"] = 2
	_check(run.check_action(SUMMON, c, &"footman").contains("Human Bones"), "the error says which bones are missing")
	run.materials[&"human_bones"] = 3
	_check(run.perform_action(SUMMON, c, &"footman") == "", "can summon with enough souls and bones")
	_check(run.undead.size() == 1 and run.undead[0].post == c and run.undead[0].kin == &"human_bones", "the undead guards the tile it was raised on")
	_check(run.souls == 1 and run.materials[&"human_bones"] == 0 and run.energy == 20, "summoning spends souls, bones and energy")
	_check(run.check_action(SUMMON, run.field.house_coords, &"footman") != "", "can't summon inside the house")

	# "Any bones" recipes take from the biggest pile, and the undead takes that race.
	run.souls = 5
	run.materials[&"orc_bones"] = 4
	run.materials[&"human_bones"] = 1
	run.perform_action(SUMMON, Vector2i(1, 0), &"tiller")
	_check(run.materials[&"orc_bones"] == 2 and run.materials[&"human_bones"] == 1, "any-bones recipes use the biggest pile first")
	_check(run.undead[1].kin == &"orc_bones", "a mixed-bone undead takes the race of most of its bones")

	# Control limit (3).
	run.energy = 30
	run.materials[&"human_bones"] = 9
	run.perform_action(SUMMON, Vector2i(2, 0), &"footman")
	_check(run.control_used() == 3, "three undead fill the control limit")
	_check(run.check_action(SUMMON, Vector2i(3, 0), &"footman").contains("control"), "can't raise more than the control limit")


func _test_posting_and_crypt() -> void:
	var run := _make_world_run()
	run.souls = 3
	run.materials[&"human_bones"] = 9
	run.perform_action(SUMMON, Vector2i(0, 0), &"footman")
	var footman := run.undead[0]
	_check(run.post_undead(footman.id, Vector2i(2, 2)) == "" and footman.post == Vector2i(2, 2), "undead can be re-posted for free")
	_check(run.energy == 20, "re-posting costs no energy")
	_check(run.post_undead(footman.id, run.field.house_coords) != "", "undead can't stand inside the house")
	_check(run.hide_in_crypt(footman.id) != "", "hiding needs a Crypt")
	run.materials[&"stone"] = 4
	run.materials[&"wood"] = 3
	_check(run.perform_action(BUILD, Vector2i(5, 5), &"crypt") == "", "can build a Crypt with the materials")
	_check(run.hide_in_crypt(footman.id) == "" and footman.in_crypt, "undead can hide in the Crypt")
	_check(run.visible_undead().is_empty(), "hidden undead aren't visible")
	run.energy = 30
	run.perform_action(SUMMON, Vector2i(0, 1), &"footman")
	run.perform_action(SUMMON, Vector2i(0, 2), &"footman")
	run.hide_in_crypt(run.undead[1].id)
	_check(run.hide_in_crypt(run.undead[2].id).contains("full"), "the Crypt has a capacity (2 here)")
	_check(run.post_undead(footman.id, Vector2i(3, 5)) == "" and not footman.in_crypt, "posting an undead brings it out of the Crypt")
	_check(run.post_undead(footman.id, Vector2i(5, 5)) != "", "undead can't stand inside a building")
	run.start_wave()
	_check(run.post_undead(footman.id, Vector2i(1, 1)) == RunState.WAVE_IN_PROGRESS, "undead can't be re-posted mid-wave")


func _test_buildings() -> void:
	var run := _make_world_run()
	var c := Vector2i(5, 5)
	_check(run.check_action(BUILD, c, &"crypt").contains("Stone"), "building needs materials")
	run.materials[&"stone"] = 8
	run.materials[&"wood"] = 6
	run.field.get_tile(Vector2i(2, 4)).till(40.0)
	run.field.get_tile(Vector2i(2, 4)).plant(run.crops[&"potato"])
	_check(run.check_action(BUILD, Vector2i(2, 4), &"crypt") != "", "can't build over a growing crop")
	run.souls = 1
	run.materials[&"human_bones"] = 3
	run.perform_action(SUMMON, Vector2i(4, 5), &"footman")
	_check(run.check_action(BUILD, Vector2i(4, 5), &"crypt") != "", "can't build where an undead stands")
	run.perform_action(BUILD, c, &"crypt")
	var tile := run.field.get_tile(c)
	_check(tile.state == T.STRUCTURE and tile.state_name() == "Crypt" and tile.hp == 100.0, "the Crypt stands on its tile")
	_check(run.materials[&"stone"] == 4 and run.materials[&"wood"] == 3, "building spends the materials")
	_check(run.check_action(RunState.Action.TILL, c) != "" and run.check_action(SUMMON, c, &"footman") != "", "nothing else can happen on a building's tile")

	run.hide_in_crypt(run.undead[0].id)
	run.start_wave()
	run.damage_structure(c, 40.0)
	_check(tile.hp == 60.0, "fighting damages buildings")
	run.damage_structure(c, 100.0)
	_check(tile.state == T.WILD and tile.building == null, "a destroyed building leaves wild ground")
	_check(not run.undead[0].in_crypt and run.undead[0].post == c, "undead in a collapsed Crypt stumble out onto the rubble")
	run.resolve_wave()

	run.post_undead(run.undead[0].id, Vector2i(0, 0))  # Off the rubble, so the Crypt can go back up.
	_check(run.perform_action(BUILD, c, &"crypt") == "", "the Crypt can be rebuilt")
	tile.hp = 30.0
	run.energy = 30
	run.materials[&"stone"] = 2
	run.materials[&"wood"] = 1
	_check(run.check_action(RunState.Action.REPAIR, c).contains("Wood"), "a repair needs half the build materials, rounded up (3 wood -> 2)")
	run.materials[&"wood"] = 2
	_check(run.perform_action(RunState.Action.REPAIR, c) == "" and tile.hp == 100.0, "repairing a building restores it fully")
	_check(run.materials[&"stone"] == 0 and run.materials[&"wood"] == 0, "the repair spent 2 stone and 2 wood")


func _test_undead_reputation() -> void:
	var run := _make_world_run()
	var l := run.ledger
	run.souls = 5
	run.materials[&"human_bones"] = 3
	run.materials[&"dwarf_bones"] = 3
	run.perform_action(SUMMON, Vector2i(0, 0), &"footman")
	run.perform_action(SUMMON, Vector2i(1, 0), &"shieldbearer")
	run.start_wave()  # Humans vs Orcs see a human and a dwarf undead.
	_check(is_equal_approx(l.reputation(&"humans", FactionLedger.NED), -4.0), "Humans lose 2 per visible undead")
	_check(is_equal_approx(l.reputation(&"orcs", FactionLedger.NED), -1.0), "Orcs barely mind (0.5 each)")
	_check(is_equal_approx(run.current_wave.undead_seen[&"humans"], 4.0), "the wave records what each side saw")
	_check(is_equal_approx(l.reputation(&"dwarves", FactionLedger.NED), 0.0), "factions not in the wave see nothing")
	run.resolve_wave()

	var run2 := _make_world_run()
	run2.souls = 5
	run2.materials[&"dwarf_bones"] = 3
	run2.materials[&"human_bones"] = 3
	run2.perform_action(SUMMON, Vector2i(0, 0), &"shieldbearer")
	run2.perform_action(SUMMON, Vector2i(1, 0), &"footman")
	var pair: Array[StringName] = [&"dwarves", &"elves"]
	run2.next_wave_factions = pair
	run2.ledger.set_reputation(&"dwarves", FactionLedger.NED, -47.0)
	run2.start_wave()
	_check(is_equal_approx(run2.ledger.reputation(&"dwarves", FactionLedger.NED), -50.0), "Dwarves lose 2 per undead dwarf and 1 per other undead")
	_check(run2.current_wave.hostile[&"dwarves"], "seeing undead can tip a faction into hostility that same wave")
	run2.undead_killed_troop(&"elves")
	_check(is_equal_approx(run2.ledger.reputation(&"elves", FactionLedger.NED), -6.0), "undead killing a faction's troop costs 2 more")

	var run3 := _make_world_run()
	run3.souls = 1
	run3.materials[&"human_bones"] = 3
	run3.materials[&"stone"] = 4
	run3.materials[&"wood"] = 3
	run3.perform_action(SUMMON, Vector2i(0, 0), &"footman")
	run3.perform_action(BUILD, Vector2i(5, 5), &"crypt")
	run3.hide_in_crypt(run3.undead[0].id)
	run3.start_wave()
	_check(run3.ledger.reputation(&"humans", FactionLedger.NED) == 0.0, "undead hidden in the Crypt aren't seen")


func _test_laborers() -> void:
	var run := _make_world_run()
	run.souls = 1
	run.materials[&"orc_bones"] = 2
	run.perform_action(SUMMON, Vector2i(0, 6), &"tiller")
	_check(run.visible_undead().is_empty(), "laborers don't count as visible undead")
	var result := _pass_season(run)
	_check(result.tilled.size() == 1, "a Zombie Tiller tills one tile per season")
	_check(run.field.get_tile(Vector2i(0, 6)).state == T.TILLED, "it starts with its own tile")
	result = _pass_season(run)
	var next: Vector2i = result.tilled[0]
	_check(maxi(absi(next.x), absi(next.y - 6)) == 1, "then the nearest wild tile (got %s)" % next)


func _test_souls_and_mana() -> void:
	var run := _make_world_run()
	run.harvest_soul()
	run.harvest_soul(2)
	_check(run.souls == 3, "souls are harvested")
	_check(run.mana == 0.0, "no mana between waves")
	run.start_wave()
	_check(run.mana == 30.0, "mana refills when a wave starts")
	_check(run.spend_mana(15.0) and run.mana == 15.0, "spells spend mana")
	_check(not run.spend_mana(20.0) and run.mana == 15.0, "can't overspend mana")
	run.regen_mana(100.0)
	_check(run.mana == 30.0, "mana regenerates up to the cap")


func _test_undead_heal_and_death() -> void:
	var run := _make_world_run()
	run.souls = 1
	run.materials[&"human_bones"] = 3
	run.perform_action(SUMMON, Vector2i(2, 2), &"footman")
	var record := run.undead[0]
	run.start_wave()
	record.hp = 5.0
	run.resolve_wave()
	_check(record.hp == 30.0, "undead heal fully between waves")
	run.start_wave()
	run.undead_destroyed(record.id, Vector2i(3, 2))
	_check(run.undead.is_empty() and run.control_used() == 0, "a destroyed undead is gone for good")
	_check(run.field.get_tile(Vector2i(3, 2)).loot.get(&"human_bones", 0) == 1, "it leaves a bone where it fell")


func _test_nav_structures() -> void:
	var run := _make_world_run()
	var nav := FieldNav.new(run.field)
	var c := Vector2i(1, 3)
	run.materials[&"stone"] = 4
	run.materials[&"wood"] = 3
	run.perform_action(BUILD, c, &"crypt")
	_check(not nav.is_tile_blocked(c), "nav doesn't know about the building until synced")
	nav.sync_tile(c)
	_check(nav.is_tile_blocked(c) and nav.is_tile_blocked(run.field.house_coords), "buildings block movement like the house")
	var from := nav.tile_to_world(Vector2i(0, 3))
	var to := nav.tile_to_world(Vector2i(2, 3))
	_check(not nav.has_line_of_sight(from, to, 0.35), "a building blocks the straight line past it")
	var path := nav.find_path(from, to, 0.35)
	var clear := not path.is_empty()
	var previous := from
	for point in path:
		if not nav.has_line_of_sight(previous, point, 0.3):
			clear = false
		previous = point
	_check(clear, "routes go around buildings")
	run.start_wave()
	run.damage_structure(c, 999.0)
	nav.sync_tile(c)
	_check(not nav.is_tile_blocked(c), "a destroyed building stops blocking")


func _test_shipped_data() -> void:
	var config := load("res://data/game_config.tres") as GameConfig
	_check(config != null, "game_config.tres loads as GameConfig")
	var crop_list := CropDatabase.load_all()
	_check(crop_list.size() == 8, "all 8 crop files load (got %d)" % crop_list.size())
	var ids := {}
	for crop in crop_list:
		_check(crop.id != &"", "%s has an id" % crop.display_name)
		_check(not ids.has(crop.id), "crop id %s is unique" % crop.id)
		_check(crop.growth_stages >= 1, "%s has at least one growth stage" % crop.id)
		ids[crop.id] = true
	var faction_list := FactionData.load_all()
	_check(faction_list.size() == 4, "all 4 faction files load (got %d)" % faction_list.size())
	var faction_ids := {}
	var directions := {}
	for faction in faction_list:
		faction_ids[faction.id] = faction
		directions[faction.direction] = true
	_check(directions.size() == 4, "each faction has its own direction")
	var sellers := {}
	for faction: FactionData in faction_list:
		var troop := faction.troop
		_check(troop != null and troop.max_hp > 0 and troop.strength_cost > 0, "%s have a usable troop" % faction.id)
		if troop != null:
			_check(Items.get_item(troop.bone_item) != null, "%s troops drop real bones" % faction.id)
		_check(faction_ids.has(faction.rival) and faction_ids[faction.rival].rival == faction.id, "%s and their rival name each other" % faction.id)
		for crop_id in faction.seeds_sold:
			_check(ids.has(crop_id), "%s sell real seeds (%s)" % [faction.id, crop_id])
		_check(faction.materials_sold.size() == 2, "%s sell two common materials" % faction.id)
		for item_id in faction.materials_sold:
			_check(Items.get_item(item_id) != null, "%s sell a real material (%s)" % [faction.id, item_id])
			if not sellers.has(item_id):
				sellers[item_id] = []
			sellers[item_id].append(faction)
		var specialty := Items.get_item(faction.specialty)
		_check(specialty != null and specialty.category == ItemData.Category.SPECIALTY, "%s have a specialty material" % faction.id)
	for item_id in sellers:
		var pair: Array = sellers[item_id]
		_check(pair.size() == 2, "%s is sold by exactly two factions" % item_id)
		if pair.size() == 2:
			_check(pair[0].rival != pair[1].id, "%s's two sellers aren't rivals (GDD §12.2)" % item_id)
	_check(Items.all_ids().size() == 12, "all 12 item files load (got %d)" % Items.all_ids().size())
	if config == null:
		return
	for crop_id in config.starting_seeds:
		_check(ids.has(crop_id), "starting seed %s is a real crop" % crop_id)
	for faction_id in config.first_wave_factions:
		_check(faction_ids.has(faction_id), "first-wave faction %s exists" % faction_id)
	for crop: CropData in crop_list:
		_check(crop.seed_price >= 1 and crop.seed_price < crop.sell_value, "%s seeds cost less than the crop sells for" % crop.id)
	var undead_list := UndeadData.load_all()
	_check(undead_list.size() == 7, "all 7 undead types load (got %d)" % undead_list.size())
	var laborers := 0
	var summonable := 0
	for undead_type in undead_list:
		_check(undead_type.recipe.get(UndeadData.SOULS, 0) >= 1, "%s costs at least one soul" % undead_type.id)
		for key in undead_type.recipe:
			_check(key == UndeadData.SOULS or key == UndeadData.ANY_BONES or Items.is_bones(key), "%s's recipe uses real ingredients (%s)" % [undead_type.id, key])
		if undead_type.summonable:
			summonable += 1
		if undead_type.is_laborer():
			laborers += 1
			_check(undead_type.tills_per_season + undead_type.harvests_per_season > 0, "laborer %s does some work" % undead_type.id)
		else:
			_check(undead_type.max_hp > 0 and undead_type.damage > 0 and undead_type.guard_radius > 0, "%s can fight" % undead_type.id)
	_check(laborers == 2, "there are two laborers (Zombie Tiller, Ghoul Gatherer)")
	_check(summonable == 6, "six undead can be summoned; the Risen Corpse only comes from its spell")
	var archer: UndeadData = null
	for undead_type in undead_list:
		if undead_type.id == &"skeleton_archer":
			archer = undead_type
	_check(archer != null and archer.ranged and archer.attack_range > 3.0 and archer.kin_bones == &"elf_bones",
		"the Skeleton Archer shoots from range and is raised from elf bones")
	var building_list := BuildingData.load_all()
	_check(building_list.size() == 12, "all 6 buildings, 2 obstacles and 4 Bone Renovations load (got %d)" % building_list.size())
	var stages: Array[int] = []
	for building in building_list:
		for item_id in building.build_cost:
			_check(Items.get_item(item_id) != null, "the %s is built from real materials (%s)" % [building.id, item_id])
		if building.is_renovation():
			stages.append(building.renovation_stage)
			_check(building.repair_per_wave > 0.0 and building.repair_souls > 0, "renovation %s repairs the house for souls" % building.id)
	var expected_stages: Array[int] = [1, 2, 3, 4]
	_check(stages == expected_stages, "the four Bone Renovations come in order (got %s)" % [stages])
	_check(building_list[0].renovation_stage == 0 and building_list[building_list.size() - 1].renovation_stage == 4,
		"buildings are listed before renovations")
	for faction: FactionData in faction_list:
		_check(Items.is_bones(faction.kin_bones), "%s have a race of bones for disdain" % faction.id)
	var dwarves: FactionData = faction_ids[&"dwarves"]
	_check(dwarves.disdain_for(&"dwarf_bones") == 2.0 and dwarves.disdain_for(&"human_bones") == 1.0, "Dwarves: -2 per undead dwarf, -1 per other undead (GDD §8.3)")
	var run := RunState.new(config, crop_list, faction_list)
	for coords in config.starting_tilled:
		_check(run.field.get_tile(coords) != null, "starting tilled tile %s is on the field" % coords)
		_check(coords != run.field.house_coords, "starting tilled tile isn't the house")
	_check(run.field.in_bounds(config.ned_start_tile), "Ned starts on the field")
	_check(config.ned_start_tile != run.field.house_coords, "Ned doesn't start inside the house")


# --- Milestone 4: the run loop ---------------------------------------------

func _page(id: StringName, cost: Dictionary, effects: Dictionary, requires: Array[StringName] = []) -> UpgradeNode:
	var node := UpgradeNode.new()
	node.id = id
	node.display_name = String(id).capitalize()
	node.requires = requires
	for key in cost:
		node.cost[key] = cost[key]
	for key in effects:
		node.effects[key] = effects[key]
	return node


func _test_upgrade_nodes() -> void:
	var config := GameConfig.new()
	_page(&"a", {}, {&"control_limit": 1.0, &"max_mana": 2.5, &"rumors_known_at_season_start": 1.0, &"till_cost": -5.0}).apply_to(config)
	_check(config.control_limit == 4 and config.max_mana == 32.5, "upgrades add to int and float settings")
	_check(config.rumors_known_at_season_start and config.till_cost == 5, "upgrades switch on flags and lower costs")
	var root := _page(&"root", {}, {})
	var leaf_requires: Array[StringName] = [&"x", &"root"]
	var leaf := _page(&"leaf", {}, {}, leaf_requires)
	var none: Array[StringName] = []
	var owned: Array[StringName] = [&"root"]
	_check(root.is_available(none), "a page with no neighbours is available from the start")
	_check(not leaf.is_available(none) and leaf.is_available(owned), "a page opens once ANY neighbour is owned")


func _test_meta_progress() -> void:
	var base := GameConfig.new()
	var after_heart: Array[StringName] = [&"heart"]
	var tome: Dictionary[StringName, UpgradeNode] = {
		&"heart": _page(&"heart", {&"soul_ink": 4}, {&"ned_max_hp": 25.0}),
		&"flesh": _page(&"flesh", {&"soul_ink": 10}, {&"max_energy": 10.0}, after_heart),
	}
	var meta := MetaProgress.new()
	_check(meta.check_unlock(tome[&"heart"]).contains("Soul Ink"), "Tome pages cost Soul Ink")
	meta.record_run(5, 3)
	_check(meta.soul_ink == 5 and meta.runs_finished == 1 and meta.best_waves == 3, "a finished run banks its Soul Ink")
	_check(meta.check_unlock(tome[&"flesh"]) != "", "Tome pages need a written neighbour first")
	_check(meta.unlock(tome[&"heart"]) == "" and meta.soul_ink == 1, "writing a page spends Soul Ink")
	_check(meta.unlock(tome[&"heart"]) != "", "a page can't be written twice")
	var config := meta.build_run_config(base, tome)
	_check(config.ned_max_hp == base.ned_max_hp + 25.0, "a new run starts with the Tome's upgrades")
	_check(base.ned_max_hp == 100.0 and config != base, "building a run config never changes the base config")
	var saved: Variant = JSON.parse_string(JSON.stringify(meta.to_dict()))
	var copy := MetaProgress.from_dict(saved)
	_check(copy.soul_ink == 1 and copy.unlocked == meta.unlocked and copy.runs_finished == 1, "the Tome survives a save and load")
	_check(MetaProgress.from_dict({}).soul_ink == 0, "a missing or empty save is a blank Tome")


func _make_almanac_run() -> RunState:
	var run := _make_run()
	var after_hoe: Array[StringName] = [&"hoe"]
	run.almanac = {
		&"hoe": _page(&"hoe", {&"potato": 2}, {&"till_cost": -5.0}),
		&"grit": _page(&"grit", {&"wheat": 1, &"gold": 3, &"wood": 1}, {&"max_energy": 10.0, &"ned_max_hp": 20.0}, after_hoe),
		&"stalks": _page(&"stalks", {}, {&"crop_hp_multiplier": 1.0}),
	}
	return run


func _test_almanac() -> void:
	var run := _make_almanac_run()
	_check(run.check_almanac(&"hoe").contains("Potato"), "Almanac pages cost harvested crops")
	run.harvested[&"potato"] = 3
	_check(run.check_almanac(&"grit").contains("neighbouring"), "Almanac pages need a learned neighbour")
	_check(run.learn_almanac(&"hoe") == "" and run.harvested[&"potato"] == 1, "learning a page spends its crops")
	_check(run.action_cost(A.TILL) == 5, "a learned page changes the run at once (cheaper tilling)")
	_check(run.learn_almanac(&"hoe") != "", "a page can't be learned twice")
	run.harvested[&"wheat"] = 1
	run.gold = 3
	run.materials[&"wood"] = 1
	run.energy = 10
	run.ned_hp = 50.0
	_check(run.learn_almanac(&"grit") == "", "pages can cost crops, gold and materials together")
	_check(run.gold == 0 and run.harvested[&"wheat"] == 0 and run.materials[&"wood"] == 0, "all of it is paid")
	_check(run.max_energy == 40 and run.energy == 20, "more max energy also tops up this season's energy")
	_check(run.config.ned_max_hp == 120.0 and run.ned_hp == 70.0, "more max HP also heals Ned by the same amount")
	run.perform_action(A.SOW, Vector2i(2, 4), &"potato")
	var tile := run.field.get_tile(Vector2i(2, 4))
	tile.hp = 4.0
	run.learn_almanac(&"stalks")
	_check(tile.max_hp == 20.0 and tile.hp == 8.0, "tougher crops also toughen the ones already planted")
	var other := _make_almanac_run()
	other.start_wave()
	_check(other.check_almanac(&"stalks") == RunState.WAVE_IN_PROGRESS, "the Almanac is studied between waves only")


func _test_upgrade_hooks() -> void:
	var run := _make_run()
	run.config.bonus_harvest_chance = 1.0
	run.config.bonus_growth_chance = 1.0
	run.config.crop_hp_multiplier = 2.0
	run.perform_action(A.SOW, Vector2i(2, 4), &"potato")
	_check(run.field.get_tile(Vector2i(2, 4)).max_hp == 20.0, "crops are planted with the crop HP multiplier")
	_pass_season(run)
	_check(run.field.get_tile(Vector2i(2, 4)).state == T.MATURE, "a bonus growth stage can ripen a crop early")
	run.perform_action(A.HARVEST, Vector2i(2, 4))
	_check(run.harvested.get(&"potato", 0) == 2, "a bonus harvest yields an extra crop")
	_check(run.action_cost(A.SOW) == 10, "normal costs are untouched")
	run.config.sow_cost = -20
	_check(run.action_cost(A.SOW) == 0, "upgrades never make an action cost less than nothing")

	var world := _make_world_run()
	var price_before := Market.buy_price(world, &"humans", &"wood")
	var sell_before := Market.sell_price(world, &"orcs", &"potato")
	world.config.buy_price_multiplier = 0.5
	world.config.crop_sell_multiplier = 2.0
	_check(Market.buy_price(world, &"humans", &"wood") == ceili(price_before * 0.5), "the buy price multiplier lowers town prices")
	_check(Market.sell_price(world, &"orcs", &"potato") == sell_before * 2, "the sell multiplier raises what towns pay")
	world.config.undead_disdain_multiplier = 0.5
	var rep := world.ledger.reputation(&"orcs", FactionLedger.NED)
	world.undead_killed_troop(&"orcs")
	_check(is_equal_approx(world.ledger.reputation(&"orcs", FactionLedger.NED), rep - 1.0), "the disdain multiplier softens undead reputation losses")
	world.config.mana_per_soul = 5.0
	world.start_wave()
	world.spend_mana(20.0)
	world.harvest_soul()
	_check(world.mana == 15.0 and world.souls_harvested_total == 1, "souls give mana during a wave with Soul Siphon")
	world.config.rumors_known_at_season_start = true
	world.resolve_wave()
	_check(world.rumor_known, "Ear to the Ground reveals the next matchup without a town trip")

	var config := GameConfig.new()
	config.starting_souls = 2
	config.undead_hp_multiplier = 1.5
	var crop_list: Array[CropData] = [_crop(&"potato", S.SPRING, 2)]
	var undead_list: Array[UndeadData] = [_undead_type(&"footman", {&"souls": 1, &"human_bones": 3}, &"human_bones")]
	var no_factions: Array[FactionData] = []
	var strong := _must_exist(RunState.new(config, crop_list, no_factions, 1, undead_list))
	_check(strong.souls == 2, "Grave Goods: the run starts with souls")
	strong.materials[&"human_bones"] = 3
	strong.perform_action(SUMMON, Vector2i(2, 2), &"footman")
	var base_hp := undead_list[0].max_hp
	_check(strong.undead.size() == 1 and strong.undead[0].max_hp == base_hp * 1.5 and strong.undead[0].hp == base_hp * 1.5,
		"Dense Marrow: undead are raised tougher")


func _test_run_end() -> void:
	var run := _make_world_run()
	run.config.ink_per_wave = 1
	run.config.ink_per_soul = 1
	run.config.ink_per_undead_raised = 2
	run.config.ink_per_year = 3
	_check(run.soul_ink_earned() == 0 and run.soul_ink_breakdown().is_empty(), "a run where nothing happened is worth nothing")
	for i in 4:
		_pass_season(run)
	run.harvest_soul(3)
	run.materials[&"human_bones"] = 3
	run.perform_action(SUMMON, Vector2i(2, 2), &"footman")
	_check(run.waves_survived == 4 and run.year == 2 and run.undead_raised_total == 1, "the run counts waves, years and undead raised")
	_check(run.soul_ink_earned() == 4 + 3 + 2 + 3, "Soul Ink: 1 per wave, 1 per soul, 2 per undead, 3 per year (got %d)" % run.soul_ink_earned())
	_check(run.soul_ink_breakdown().size() == 4, "each Soul Ink source gets its own line")
	run.start_wave()
	_check(run.give_up() == RunState.WAVE_IN_PROGRESS, "Ned can't give up in the middle of a wave")
	run.resolve_wave()
	_check(run.give_up() == "" and run.phase == P.GAME_OVER and run.gave_up and not run.won, "giving up ends the run")
	_check(run.give_up() == RunState.RUN_OVER, "a finished run can't end twice")


func _test_shipped_webs() -> void:
	var tome := UpgradeNode.load_all(UpgradeNode.TOME_DIRECTORY)
	var almanac := UpgradeNode.load_all(UpgradeNode.ALMANAC_DIRECTORY)
	_check(tome.size() == 20, "all 20 Tome pages load (got %d)" % tome.size())
	_check(almanac.size() == 12, "all 12 Almanac pages load (got %d)" % almanac.size())
	_check_web("Tome", tome, true)
	_check_web("Almanac", almanac, false)


func _check_web(web_name: String, web: Dictionary[StringName, UpgradeNode], is_tome: bool) -> void:
	var config := GameConfig.new()
	var crop_ids := {}
	for crop in CropDatabase.load_all():
		crop_ids[crop.id] = true
	var positions := {}
	var unlocked_by := _content_unlock_ids()
	for node_id: StringName in web:
		var node := web[node_id]
		_check(node.display_name != "" and node.effect_text != "" and node.chapter != "", "%s page %s has its text" % [web_name, node_id])
		_check(not node.effects.is_empty() or unlocked_by.has(node_id), "%s page %s does something" % [web_name, node_id])
		for property in node.effects:
			var value: Variant = config.get(property)
			_check(typeof(value) in [TYPE_INT, TYPE_FLOAT, TYPE_BOOL], "%s page %s changes a real setting (%s)" % [web_name, node_id, property])
		_check(not node.cost.is_empty(), "%s page %s has a price" % [web_name, node_id])
		for key in node.cost:
			if is_tome:
				_check(key == UpgradeNode.SOUL_INK, "Tome page %s costs only Soul Ink" % node_id)
			else:
				_check(key == UpgradeNode.GOLD or crop_ids.has(key) or Items.get_item(key) != null, "Almanac page %s costs real things (%s)" % [node_id, key])
		for required in node.requires:
			_check(web.has(required), "%s page %s grows from a real page (%s)" % [web_name, node_id, required])
		_check(not positions.has(node.grid_position), "%s page %s has its own spot in the web" % [web_name, node_id])
		positions[node.grid_position] = true
	# Every page can be reached by buying pages one at a time from the roots.
	var owned: Array[StringName] = []
	var grew := true
	while grew:
		grew = false
		for node_id: StringName in web:
			if node_id not in owned and web[node_id].is_available(owned):
				owned.append(node_id)
				grew = true
	_check(owned.size() == web.size(), "every %s page can be reached" % web_name)


## unlock id -> the content it unlocks (shipped buildings, undead and spells).
func _content_unlock_ids() -> Dictionary:
	var ids := {}
	for building in BuildingData.load_all():
		if building.unlock_id != &"":
			ids[building.unlock_id] = building.id
	for undead_type in UndeadData.load_all():
		if undead_type.unlock_id != &"":
			ids[undead_type.unlock_id] = undead_type.id
	for spell in SpellData.load_all():
		if spell.unlock_id != &"":
			ids[spell.unlock_id] = spell.id
	return ids


# --- Milestone 5: the vertical slice ---------------------------------------

func _building(id: StringName, cost: Dictionary, props: Dictionary = {}) -> BuildingData:
	var building := BuildingData.new()
	building.id = id
	building.display_name = String(id).capitalize()
	for key in cost:
		building.build_cost[key] = cost[key]
	building.max_hp = 100.0
	for key in props:
		building.set(key, props[key])
	return building


func _spell(id: StringName, mana: float, target := SpellData.Target.POINT, unlock: StringName = &"") -> SpellData:
	var spell := SpellData.new()
	spell.id = id
	spell.display_name = String(id).capitalize()
	spell.mana_cost = mana
	spell.target = target
	spell.unlock_id = unlock
	return spell


## A world run with test versions of the Milestone 5 buildings, renovations and spells.
func _make_m5_run() -> RunState:
	var run := _make_world_run()
	var list: Array[BuildingData] = [
		_building(&"fence", {&"wood": 1}),
		_building(&"trap", {&"metal": 1}, {"blocks_movement": false, "build_bones": 2, "trap_dps": 8.0}),
		_building(&"lantern", {}, {"build_souls": 1, "soul_upkeep": 1, "soul_radius": 6.0, "unlock_id": &"lantern_page"}),
		_building(&"ossuary", {}, {"build_bones": 2, "soul_upkeep": 2, "control_bonus": 2}),
		_building(&"beams", {}, {"build_bones": 2, "build_souls": 1, "renovation_stage": 1, "repair_per_wave": 15.0, "repair_souls": 1}),
		_building(&"shingles", {}, {"build_bones": 2, "renovation_stage": 2, "repair_per_wave": 30.0, "repair_souls": 3}),
		_building(&"walls", {}, {"renovation_stage": 3, "repair_per_wave": 40.0, "repair_souls": 3,
			"house_max_hp_bonus": 50.0, "unlock_id": &"walls_page"}),
	]
	for building in list:
		run.buildings[building.id] = building
	var spell_list: Array[SpellData] = [_spell(&"fear", 15.0), _spell(&"bone_wall", 20.0, SpellData.Target.TILE),
		_spell(&"wither", 20.0, SpellData.Target.POINT, &"wither_page")]
	for spell in spell_list:
		run.spells[spell.id] = spell
	return run


func _test_unlocks() -> void:
	var config := GameConfig.new()
	_page(&"walls_page", {}, {}).apply_to(config)
	_check(&"walls_page" in config.unlocks, "a page's id goes into the run's unlocks when it applies")
	var run := _make_m5_run()
	run.souls = 5
	_check(run.check_action(BUILD, Vector2i(0, 0), &"lantern") == RunState.LOCKED_TEXT, "locked buildings can't be built")
	_check(run.known_spells().size() == 2 and not run.is_unlocked(&"wither_page"), "locked spells aren't known")
	run.apply_upgrade(_page(&"lantern_page", {}, {}))
	run.apply_upgrade(_page(&"wither_page", {}, {}))
	_check(run.check_action(BUILD, Vector2i(0, 0), &"lantern") == "", "a Tome page unlocks its building")
	_check(run.known_spells().size() == 3 and run.known_spells()[2].id == &"wither", "and its spell, in spell-bar order")
	var ghoul := _undead_type(&"ghoul", {&"souls": 1, &"any_bones": 1}, &"", true)
	ghoul.unlock_id = &"ghoul_page"
	run.undead_types[&"ghoul"] = ghoul
	run.materials[&"orc_bones"] = 3
	_check(run.check_action(SUMMON, Vector2i(1, 1), &"ghoul") == RunState.LOCKED_TEXT, "locked undead can't be summoned")
	var risen := _undead_type(&"risen", {&"souls": 1}, &"")
	risen.summonable = false
	run.undead_types[&"risen"] = risen
	_check(run.check_action(SUMMON, Vector2i(1, 1), &"risen") != "", "spell-only undead can't be summoned")


func _test_m5_buildings() -> void:
	var run := _make_m5_run()
	run.energy = 1000
	run.materials[&"wood"] = 9
	run.materials[&"metal"] = 3
	run.materials[&"orc_bones"] = 4
	var mouth := run.field.road_mouths()[0]
	_check(mouth == Vector2i(3, 0), "the north road meets the field at (3, 0)")
	_check(run.check_action(BUILD, mouth, &"fence").contains("road"), "can't block a road where it meets the field")
	_check(run.check_action(BUILD, mouth, &"trap") == "", "a trap can go on a road: troops walk over it")
	for c in [Vector2i(2, 0), Vector2i(4, 0), Vector2i(2, 1)]:
		run.perform_action(BUILD, c, &"fence")
	_check(run.field.get_tile(Vector2i(2, 0)).blocks_movement(), "fences block movement")
	_check(run.check_action(BUILD, Vector2i(3, 1), &"fence").contains("wall the roads off"), "can't wall a road off from the others")
	_check(run.check_action(BUILD, Vector2i(4, 1), &"fence") == "", "a fence that leaves a way through is fine")
	var trap_tile := Vector2i(5, 5)
	run.perform_action(BUILD, trap_tile, &"trap")
	var tile := run.field.get_tile(trap_tile)
	_check(tile.state == T.STRUCTURE and not tile.blocks_movement(), "traps don't block movement")
	_check(run.materials[&"orc_bones"] == 2 and run.materials[&"metal"] == 2, "buildings can cost bones as well as materials")
	_check(run.field.roads_stay_connected(Vector2i(-1, -1)), "the roads are still connected")


func _test_upkeep() -> void:
	var run := _make_m5_run()
	run.apply_upgrade(_page(&"lantern_page", {}, {}))
	run.energy = 1000
	run.souls = 1
	run.materials[&"orc_bones"] = 2
	run.perform_action(BUILD, Vector2i(0, 0), &"lantern")
	run.perform_action(BUILD, Vector2i(6, 0), &"ossuary")
	var lantern := run.field.get_tile(Vector2i(0, 0))
	var ossuary := run.field.get_tile(Vector2i(6, 0))
	_check(run.souls == 0 and lantern.state == T.STRUCTURE and ossuary.state == T.STRUCTURE, "the Lantern costs a soul to build, the Ossuary bones")
	_check(run.control_limit() == 5, "an active Ossuary raises the control limit by 2")
	_check(run.soul_lanterns().size() == 1, "an active Spirit Lantern harvests souls")
	run.souls = 1
	var result := _pass_season(run)
	_check(result.upkeep.paid == 1 and run.souls == 0, "upkeep is paid every season, oldest building first")
	_check(not lantern.dormant and ossuary.dormant, "a building Ned can't pay for goes dormant")
	_check(run.control_limit() == 3, "a dormant Ossuary gives no extra control")
	_check(is_equal_approx(ossuary.hp, 90.0), "a dormant building crumbles 10%% of its max HP each season (hp %.1f)" % ossuary.hp)
	_check(ossuary.state_name().contains("dormant"), "a dormant building says so")
	run.souls = 3
	result = _pass_season(run)
	_check(not ossuary.dormant and result.upkeep.woke.size() == 1 and run.souls == 0, "paying again wakes it up")
	ossuary.hp = 5.0
	run.souls = 1
	result = _pass_season(run)
	_check(ossuary.state == T.WILD and "Ossuary" in result.upkeep.collapsed, "a neglected building falls apart")
	_check(run.soul_lanterns().size() == 1 and not lantern.dormant, "the paid Lantern keeps working")


func _test_renovations() -> void:
	var run := _make_m5_run()
	var house := run.field.house_coords
	run.config.house_max_hp = 200.0
	run.house_hp = 200.0
	run.energy = 1000
	run.souls = 10
	run.materials[&"orc_bones"] = 10
	_check(run.check_action(BUILD, house, &"fence").contains("Bone Renovations"), "the house only takes Bone Renovations")
	_check(run.check_action(BUILD, Vector2i(0, 0), &"beams").contains("house"), "renovations go onto the house")
	_check(run.check_action(BUILD, house, &"shingles") != "", "renovations are built in order")
	_check(run.perform_action(BUILD, house, &"beams") == "" and run.renovation_stage == 1, "Bone Beams go onto the house")
	_check(run.souls == 9 and run.materials[&"orc_bones"] == 8, "a renovation costs souls and bones")
	_check(run.check_action(BUILD, house, &"beams") != "", "a stage can't be built twice")
	run.house_hp = 190.0
	run.souls = 5
	var result := _pass_season(run)
	_check(run.house_hp == 200.0 and run.souls == 4 and result.house_repair.souls == 1, "after a wave the bones repair the house for souls")
	result = _pass_season(run)
	_check(result.house_repair.souls == 0 and run.souls == 4, "a house at full health takes no souls")
	run.perform_action(BUILD, house, &"shingles")  # 30 HP for 3 souls: 10 HP per soul.
	run.house_hp = 185.0
	_pass_season(run)
	_check(run.house_hp == 200.0 and run.souls == 2, "auto-repair never spends more souls than it needs (souls %d)" % run.souls)
	run.house_hp = 100.0
	run.souls = 1
	_pass_season(run)
	_check(run.house_hp == 110.0 and run.souls == 0, "with too few souls it repairs what it can (hp %.0f)" % run.house_hp)
	_pass_season(run)
	_check(run.house_hp == 110.0, "with no souls the repair is skipped")
	_check(run.check_action(BUILD, house, &"walls") == RunState.LOCKED_TEXT, "later stages need their Tome page")
	run.apply_upgrade(_page(&"walls_page", {}, {}))
	run.perform_action(BUILD, house, &"walls")
	_check(run.config.house_max_hp == 250.0 and run.house_hp == 160.0, "a renovation can raise the house's max HP")
	# Each stage counts as an undead the armies see: two of orc bones, one with no bones at all.
	var pair: Array[StringName] = [&"humans", &"orcs"]
	run.next_wave_factions = pair
	run.start_wave()
	_check(is_equal_approx(run.current_wave.undead_seen[&"humans"], 6.0), "each Bone Renovation counts as a visible undead (Humans saw %.1f)" % run.current_wave.undead_seen[&"humans"])
	_check(is_equal_approx(run.current_wave.undead_seen[&"orcs"], 1.5), "the Orcs mind it least (saw %.1f)" % run.current_wave.undead_seen[&"orcs"])
	run.resolve_wave()


func _test_ghoul() -> void:
	var run := _make_m5_run()
	var ghoul := _undead_type(&"ghoul", {&"souls": 1}, &"", true)
	ghoul.tills_per_season = 0
	ghoul.harvests_per_season = 1
	run.undead_types[&"ghoul"] = ghoul
	run.souls = 1
	run.perform_action(SUMMON, Vector2i(0, 6), &"ghoul")
	var ripe := run.field.get_tile(Vector2i(1, 6))
	ripe.till(20.0)
	ripe.plant(run.crops[&"potato"])
	ripe.stage = 2
	ripe.state = T.MATURE
	run.drop_loot(Vector2i(0, 4), &"elf_bones", 2)
	var result := _pass_season(run)
	_check(result.gathered.size() == 1 and result.gathered[0] == Vector2i(1, 6), "a Ghoul Gatherer harvests the nearest ripe crop")
	_check(run.harvested.get(&"potato", 0) == 1 and ripe.state == T.TILLED, "the crop goes into Ned's stores and the soil stays tilled")
	result = _pass_season(run)
	_check(result.gathered.size() == 1 and run.materials.get(&"elf_bones", 0) == 2, "with nothing ripe it gathers loot instead")
	result = _pass_season(run)
	_check(result.gathered.is_empty(), "and with nothing to gather it rests")


func _test_tradesmen_and_citizens() -> void:
	var run := _make_world_run()
	for faction: FactionData in run.factions.values():
		faction.tradesman = _unit(StringName(String(faction.id) + "_trader"), 0.0)
		faction.citizen = _unit(StringName(String(faction.id) + "_citizen"), 0.0)
	run.config.tradesman_chance = 1.0
	run.config.second_tradesman_strength = 1000.0
	run.config.citizens_min = 2
	run.config.citizens_max = 2
	run.start_wave()  # Humans vs Orcs.
	var tradesmen: Array = run.current_wave.tradesmen
	_check(tradesmen.size() == 2, "each fighting faction sends a tradesman (got %d)" % tradesmen.size())
	for entry: Dictionary in tradesmen:
		_check(entry.home in [&"humans", &"orcs"] and entry.destination in [&"elves", &"dwarves"], "tradesmen head for a third faction's road (%s)" % [entry])
	_check(run.current_wave.citizens.size() == 2, "citizens cross the field too")
	for entry: Dictionary in run.current_wave.citizens:
		_check(entry.home != entry.destination, "citizens head for another faction's road")
	var l := run.ledger
	var humans_before: float = l.strength[&"humans"]
	var elves_before: float = l.strength[&"elves"]
	var rep_before := l.reputation(&"humans", &"elves")
	run.trade_arrived(&"humans", &"elves")
	_check(is_equal_approx(l.strength[&"humans"], humans_before + 6.0) and is_equal_approx(l.strength[&"elves"], elves_before + 6.0),
		"a tradesman who gets through adds strength to both towns")
	_check(is_equal_approx(l.reputation(&"humans", &"elves"), rep_before + 4.0) and is_equal_approx(l.reputation(&"elves", &"humans"), -6.0),
		"and the two towns like each other more")
	var ned_rep := l.reputation(&"elves", FactionLedger.NED)
	_check(run.civilian_died(&"elves", true, false) == 0.0 and l.reputation(&"elves", FactionLedger.NED) == ned_rep,
		"a bystander killed by the armies isn't held against Ned")
	_check(run.civilian_died(&"elves", true, true) == 15.0 and is_equal_approx(l.reputation(&"elves", FactionLedger.NED), ned_rep - 15.0),
		"Ned's side killing a tradesman costs a lot of reputation")
	run.civilian_died(&"elves", false, true)
	_check(is_equal_approx(l.reputation(&"elves", FactionLedger.NED), ned_rep - 27.0), "and so does a citizen")
	var goods := run.tradesman_goods(&"humans")
	var count := 0
	for item_id in goods:
		count += goods[item_id]
	_check(count == 2 and not goods.has(&"human_cloth"), "a weak town's tradesman carries 2 common materials")
	l.strength[&"humans"] = 95.0
	goods = run.tradesman_goods(&"humans")
	_check(goods.has(&"human_cloth"), "a strong town's tradesman carries its specialty, whatever Ned's reputation")
	for item_id in goods:
		_check(item_id in [&"metal", &"wood", &"human_cloth"], "tradesman goods come from his own town (%s)" % item_id)
	run.resolve_wave()
	var humans_now: float = l.strength[&"humans"]
	run.trade_arrived(&"humans", &"elves")
	_check(l.strength[&"humans"] == humans_now, "trade only happens during a wave")


func _test_smart_pairing() -> void:
	var run := _make_world_run()
	var l := run.ledger
	_check(is_equal_approx(l.pair_weight(&"humans", &"orcs"), 3.0), "rivals at -40 weigh 3 (1 + 40/20)")
	l.record_wave([&"humans", &"orcs"])
	_check(is_equal_approx(l.pair_weight(&"humans", &"orcs"), 3.0 * 0.4), "last wave's matchup is less likely to repeat")
	_check(is_equal_approx(l.pair_weight(&"humans", &"elves"), 1.5), "other pairs are untouched after one wave")
	l.record_wave([&"humans", &"elves"])
	_check(is_equal_approx(l.pair_weight(&"humans", &"dwarves"), 1.5 * 0.25), "a faction that fought two waves in a row gets a rest")
	_check(is_equal_approx(l.pair_weight(&"orcs", &"dwarves"), 1.5), "factions that sat out aren't tired")
	var ids: Array[StringName] = [&"humans", &"elves", &"orcs", &"dwarves"]
	for a in ids:
		for b in ids:
			if a != b and not (a in [&"humans", &"orcs"] and b in [&"humans", &"orcs"]):
				l.set_reputation(a, b, 60.0)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var only_war := true
	for i in 50:
		var pair := l.pick_wave_pair(rng)
		if not (&"humans" in pair and &"orcs" in pair):
			only_war = false
	_check(only_war, "factions at peace with each other don't get picked to fight")
	l.set_reputation(&"humans", &"orcs", 60.0)
	l.set_reputation(&"orcs", &"humans", 60.0)
	_check(l.pick_wave_pair(rng).size() == 2, "if everyone is at peace, some pair still meets")
	run.start_wave()
	_check(l.wave_history.size() == 3, "every wave's matchup goes into the history")


func _test_spells_core() -> void:
	var run := _make_m5_run()
	_check(run.check_spell(&"fear").contains("battle"), "spells are for waves only")
	run.start_wave()
	_check(run.check_spell(&"wither") == RunState.LOCKED_TEXT, "unknown spells can't be cast")
	_check(run.cast_spell(&"fear") == "" and run.mana == 15.0, "casting a spell spends its mana")
	_check(run.check_spell(&"bone_wall").contains("mana"), "not enough mana, no spell")
	_check(run.check_bone_wall(run.field.house_coords) != "", "no Bone Wall on the house")
	_check(run.check_bone_wall(Vector2i(3, 0)).contains("road"), "no Bone Wall where a road comes in")
	var c := Vector2i(2, 4)
	var crop_tile := run.field.get_tile(c)
	crop_tile.plant(run.crops[&"potato"])
	_check(run.raise_bone_wall(c) == "" and crop_tile.blocks_movement() and crop_tile.state == T.SOWN, "a Bone Wall blocks its tile and keeps the crop under it")
	_check(run.check_bone_wall(c) != "", "one wall per tile")
	run.drop_loot(Vector2i(1, 1), &"orc_bones", 2)
	_check(run.take_loot(Vector2i(1, 1), &"orc_bones", 5) == 2 and not run.field.get_tile(Vector2i(1, 1)).has_loot(),
		"a raised or exploded corpse takes its bones off the tile")
	run.resolve_wave()
	_check(not crop_tile.bone_wall and not crop_tile.blocks_movement(), "Bone Walls crumble when the wave ends")


func _test_shipped_m5_data() -> void:
	var spell_list := SpellData.load_all()
	_check(spell_list.size() == 5, "all 5 spells load (got %d)" % spell_list.size())
	var tome := UpgradeNode.load_all(UpgradeNode.TOME_DIRECTORY)
	var known := 0
	var orders := {}
	for spell in spell_list:
		_check(spell.mana_cost > 0 and spell.display_name != "" and spell.description != "", "spell %s has a cost and a description" % spell.id)
		_check(not orders.has(spell.order), "spell %s has its own place on the bar" % spell.id)
		orders[spell.order] = true
		if spell.unlock_id == &"":
			known += 1
	_check(known == 2, "Fear and Raise Corpse are known from the start")
	var unlocks := _content_unlock_ids()
	for unlock_id in unlocks:
		_check(tome.has(unlock_id), "%s is taught by a real Tome page (%s)" % [unlocks[unlock_id], unlock_id])
	for faction in FactionData.load_all():
		_check(faction.tradesman != null and faction.citizen != null, "%s have tradesmen and citizens" % faction.id)
		if faction.tradesman != null and faction.citizen != null:
			_check(faction.tradesman.bone_item == faction.kin_bones and faction.tradesman.max_hp > 0, "%s tradesmen leave their own race's bones" % faction.id)
			_check(faction.citizen.soul_value > faction.troop.soul_value, "%s citizens' souls are worth more (GDD §10.5)" % faction.id)
	var risen_found := false
	for undead_type in UndeadData.load_all():
		if undead_type.id == &"risen_corpse":
			risen_found = not undead_type.summonable
	_check(risen_found, "the Risen Corpse exists for its spell and can't be summoned")
	var base := load("res://data/game_config.tres") as GameConfig
	var no_pages: Dictionary[StringName, UpgradeNode] = {}
	var fresh := RunState.new(base.duplicate(true), CropDatabase.load_all(), FactionData.load_all(), 1,
		UndeadData.load_all(), BuildingData.load_all(), no_pages, spell_list)
	_check(fresh.known_spells().size() == 2, "a new Ned knows two spells")
	var full := base.duplicate(true) as GameConfig
	for page: UpgradeNode in tome.values():
		page.apply_to(full)
	var veteran := RunState.new(full, CropDatabase.load_all(), FactionData.load_all(), 1,
		UndeadData.load_all(), BuildingData.load_all(), no_pages, spell_list)
	_check(veteran.known_spells().size() == 5, "a full Tome teaches every spell")
	_check(base.unlocks.is_empty(), "writing pages never changes the shared config file")


## A run with the shipped content, as a new Ned would start it.
func _make_shipped_run() -> RunState:
	var base := load("res://data/game_config.tres") as GameConfig
	var no_pages: Dictionary[StringName, UpgradeNode] = {}
	return _must_exist(RunState.new(base.duplicate(true), CropDatabase.load_all(), FactionData.load_all(), 7,
		UndeadData.load_all(), BuildingData.load_all(), no_pages, SpellData.load_all()))


func _test_obstacles() -> void:
	var run := _make_shipped_run()
	var last := run.field.size - 1
	var boulders := 0
	var logs := 0
	for tile in run.field.all_tiles():
		if tile.state == T.STRUCTURE and tile.building.obstacle:
			if tile.building.id == &"boulder":
				boulders += 1
			elif tile.building.id == &"fallen_log":
				logs += 1
	_check(boulders == 4 and logs == 8, "a new field has a boulder in each corner and a log beside each (%d, %d)" % [boulders, logs])
	for corner in [Vector2i(0, 0), Vector2i(last, 0), Vector2i(0, last), Vector2i(last, last)]:
		_check(run.field.get_tile(corner).building.id == &"boulder", "boulder on corner %s" % corner)
	for side in [Vector2i(1, 0), Vector2i(0, 1), Vector2i(last - 1, 0), Vector2i(last, 1),
			Vector2i(0, last - 1), Vector2i(1, last), Vector2i(last - 1, last), Vector2i(last, last - 1)]:
		_check(run.field.get_tile(side).building.id == &"fallen_log", "log beside a corner at %s" % side)
	for mouth in run.field.road_mouths():
		_check(not run.field.get_tile(mouth).blocks_movement(), "road mouth %s stays open" % mouth)
	_check(run.field.get_tile(Vector2i(0, 0)).blocks_movement(), "a boulder blocks its tile like a building")
	var nav := FieldNav.new(run.field)
	_check(nav.is_tile_blocked(Vector2i(0, 0)) and nav.is_tile_blocked(Vector2i(1, 0)), "units walk around boulders and logs")
	_check(not nav.find_path(nav.ingress_point(Vector2i(0, -1)), nav.ingress_point(Vector2i(1, 0))).is_empty(),
		"the roads stay connected with every obstacle in place")

	# Obstacles are in the way, never on offer.
	var log_at := Vector2i(1, 0)
	_check(run.check_action(A.TILL, log_at) != "", "Ned can't till under a log")
	_check(run.check_action(A.BUILD, Vector2i(2, 2), &"boulder") != "", "boulders can't be built")
	_check(run.check_action(A.BUILD, Vector2i(2, 2), &"fallen_log") != "", "logs can't be built")
	_check(run.check_action(A.HARVEST, log_at) != "", "there's nothing to harvest from a log")

	# Clearing: the Repair action hacks at it. Only energy, no materials.
	run.materials.clear()
	var changes := [0]
	run.buildings_changed.connect(func() -> void: changes[0] += 1)
	var log_tile := run.field.get_tile(log_at)
	var log_hp := log_tile.max_hp
	_check(run.check_action(A.REPAIR, log_at) == "", "Ned can clear a log with no materials")
	_check(run.perform_action(A.REPAIR, log_at) == "" and log_tile.hp == log_hp - run.config.obstacle_clear_damage,
		"each Clear knocks %d HP off the log" % roundi(run.config.obstacle_clear_damage))
	_check(run.energy == run.max_energy - run.action_cost(A.REPAIR), "clearing costs the Repair action's energy")
	_check(log_tile.state == T.STRUCTURE and changes[0] == 0, "one Clear isn't enough for a log")
	_check(run.perform_action(A.REPAIR, log_at) == "", "a second Clear")
	_check(log_tile.state == T.WILD and log_tile.building == null and changes[0] == 1, "two Clears break a log and free the tile")
	_check(log_tile.loot.get(&"wood", 0) == 2, "a broken log leaves 2 wood on the tile")
	_pass_season(run)
	_check(run.perform_action(A.HARVEST, log_at) == "" and run.materials.get(&"wood", 0) == 2, "Ned harvests the wood")
	_check(run.check_action(A.TILL, log_at) == "", "the cleared tile can be tilled")

	# A boulder takes 4 Clears; a battle can break it too.
	var boulder_tile := run.field.get_tile(Vector2i(0, 0))
	var clears := ceili(boulder_tile.max_hp / run.config.obstacle_clear_damage)
	_check(clears == 4, "a boulder takes 4 Clears (got %d)" % clears)
	run.damage_structure(Vector2i(last, last), 9999.0)
	var smashed := run.field.get_tile(Vector2i(last, last))
	_check(smashed.state == T.WILD and smashed.loot.get(&"stone", 0) == 3, "a boulder broken in battle leaves 3 stone")
	_check(run.check_action(A.BUILD, Vector2i(last, last), &"fence") == "", "a cleared corner can be built on")

	# Nothing in the code depends on the shipped names: no obstacle data, no obstacles.
	_check(_make_world_run().field.get_tile(Vector2i(0, 0)).state == T.WILD, "a run without obstacle data has open corners")


func _test_troop_goods() -> void:
	var run := _make_world_run()
	var seen := {}
	var all_single := true
	var gold_amounts := {}
	var gold_drops := 0
	for i in 400:
		var goods := run.troop_goods(&"humans")
		all_single = all_single and goods.size() == 1
		for item_id in goods:
			seen[item_id] = true
			if item_id == RunState.GOLD_LOOT:
				gold_amounts[goods[item_id]] = true
				gold_drops += 1
			else:
				all_single = all_single and goods[item_id] == 1
	_check(all_single, "a troop drops exactly %d pick: one item, or one purse of gold" % run.config.troop_goods_drop)
	_check(seen.size() == 4 and seen.has(&"metal") and seen.has(&"wood") and seen.has(&"potato") and seen.has(RunState.GOLD_LOOT),
		"human troops drop their town's materials, seeds or gold (got %s)" % [seen.keys()])
	_check(gold_amounts.keys().all(func(n: int) -> bool: return n >= 1 and n <= 3) and gold_amounts.size() == 3,
		"a purse holds 1-3 gold (got %s)" % [gold_amounts.keys()])
	_check(gold_drops > 60 and gold_drops < 150, "gold is as likely as any one item: ~1 in 4 for humans (got %d of 400)" % gold_drops)
	_check(not seen.has(&"human_cloth"), "troops never drop the specialty")
	var orc_seen := {}
	for i in 100:
		for item_id in run.troop_goods(&"orcs"):
			orc_seen[item_id] = true
	_check(orc_seen.keys().all(func(id: StringName) -> bool: return id in [&"stone", &"thatch", RunState.GOLD_LOOT]),
		"a town that sells no seeds drops only materials or gold")
	run.config.troop_gold_max = 0
	var no_gold := true
	for i in 100:
		no_gold = no_gold and not run.troop_goods(&"humans").has(RunState.GOLD_LOOT)
	_check(no_gold, "troop_gold_max 0 turns gold drops off")
	run.config.troop_gold_max = 3
	_check(run.troop_goods(&"nobody").is_empty(), "unknown factions drop nothing")
	run.config.troop_goods_drop = 0
	_check(run.troop_goods(&"humans").is_empty(), "troop_goods_drop 0 turns drops off")

	# Seeds lying on a tile go into Ned's seed bag, not his materials.
	var at := Vector2i(1, 1)
	var potatoes: int = run.seeds.get(&"potato", 0)
	run.drop_loot(at, &"potato", 2)
	run.drop_loot(at, &"wood", 1)
	run.drop_loot(at, RunState.GOLD_LOOT, 3)
	var gold_before := run.gold
	_check(run.loot_name(&"potato") == "Potato seeds" and run.loot_name(&"wood") == "Wood" and run.loot_name(RunState.GOLD_LOOT) == "Gold",
		"loot names say which are seeds and gold")
	_check(run.perform_action(A.HARVEST, at) == "", "Ned harvests the dropped goods")
	_check(run.seeds.get(&"potato", 0) == potatoes + 2 and not run.materials.has(&"potato"), "dropped seeds go to the seed bag")
	_check(run.materials.get(&"wood", 0) == 1, "dropped materials go to materials")
	_check(run.gold == gold_before + 3 and not run.materials.has(RunState.GOLD_LOOT), "dropped gold goes into Ned's purse")


func _test_field_repair_cost() -> void:
	var run := _make_world_run()
	var field_at := Vector2i(2, 4)
	run.field.get_tile(field_at).till(40.0)
	run.field.get_tile(field_at).hp = 10.0
	var house := run.field.house_coords
	run.house_hp = 300.0
	run.materials[&"wood"] = 10
	run.field.get_tile(Vector2i(1, 1)).build(run.buildings[&"crypt"])
	_check(run.action_cost(A.REPAIR, field_at) == run.action_cost(A.TILL), "repairing a field costs the same as tilling")
	run.config.till_cost -= 5  # Quick Hoe.
	_check(run.action_cost(A.REPAIR, field_at) == 5, "cheaper tilling makes field repairs cheaper (got %d)" % run.action_cost(A.REPAIR, field_at))
	_check(run.action_cost(A.REPAIR, house) == 10 and run.action_cost(A.REPAIR, Vector2i(1, 1)) == 10,
		"house and building repairs keep the normal repair cost")
	_check(run.action_cost(A.REPAIR) == 10, "with no tile, Repair costs the normal amount")
	_check(run.perform_action(A.REPAIR, field_at) == "" and run.energy == run.max_energy - 5, "a field repair spends the cheaper cost")
	run.energy = 5
	_check(run.check_action(A.REPAIR, house) != "", "5 energy isn't enough to patch the house")
	run.field.get_tile(field_at).hp = 10.0
	_check(run.check_action(A.REPAIR, field_at) == "", "...but it is enough to repair a field")
	var hoe: UpgradeNode = load("res://data/almanac/quick_hoe.tres")
	_check(hoe.effects.has(&"till_cost") and hoe.effect_text.contains("repairing fields"), "Quick Hoe says it helps field repairs too")


func _test_build_site() -> void:
	var run := _make_world_run()
	run.materials.clear()
	var open := Vector2i(1, 1)
	_check(run.check_action(A.BUILD, open, &"crypt") != "", "Ned can't afford the Crypt")
	_check(run.check_build_site(open) == "", "the Build menu still opens on open ground so Ned can see the costs")
	_check(run.check_build_site(run.field.house_coords) == "", "the Build menu opens on the house (renovations)")
	run.energy = 0
	_check(run.check_build_site(open) == "", "even a tired Ned can look at the Build menu")
	run.energy = run.max_energy
	run.field.get_tile(Vector2i(2, 4)).till(40.0)
	_check(run.check_build_site(Vector2i(2, 4)) == "", "tilled but empty soil can be built on")
	run.field.get_tile(Vector2i(2, 4)).plant(run.crops[&"potato"])
	_check(run.check_build_site(Vector2i(2, 4)) != "", "not on a growing crop")
	run.field.get_tile(Vector2i(5, 5)).build(run.buildings[&"crypt"])
	_check(run.check_build_site(Vector2i(5, 5)) != "", "not on a building")
	_check(run.check_build_site(Vector2i(-1, 0)) != "", "not off the field")
	run.start_wave()
	_check(run.check_build_site(open) != "", "not during a wave")


func _test_house_thorns() -> void:
	var run := _make_shipped_run()
	_check(run.house_thorns() == 0.0, "a plain house has no thorns")
	var last := 0.0
	var expected: Array[float] = [2.0, 3.0, 4.0, 6.0]
	for stage in range(1, 5):
		run.renovation_stage = stage
		var thorns := run.house_thorns()
		_check(thorns == expected[stage - 1], "Bone Renovations stage %d: %d thorns damage (got %.1f)" % [stage, roundi(expected[stage - 1]), thorns])
		_check(thorns > last, "each renovation stage bites harder")
		_check(run.current_renovation().description.contains("Thorns"), "stage %d's description mentions its thorns" % stage)
		last = thorns
