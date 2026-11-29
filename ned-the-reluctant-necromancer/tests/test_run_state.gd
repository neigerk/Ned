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
	_test_shipped_data()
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
	return RunState.new(config, crop_list)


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
	return faction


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
	return RunState.new(config, crop_list, faction_list, 1234)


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
	var run := RunState.new(config, crop_list, faction_list)
	for coords in config.starting_tilled:
		_check(run.field.get_tile(coords) != null, "starting tilled tile %s is on the field" % coords)
		_check(coords != run.field.house_coords, "starting tilled tile isn't the house")
	_check(run.field.in_bounds(config.ned_start_tile), "Ned starts on the field")
	_check(config.ned_start_tile != run.field.house_coords, "Ned doesn't start inside the house")
