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
	run.game_over.connect(func(reason: String) -> void: reasons.append(reason))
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


func _test_nav_constraints() -> void:
	var nav := FieldNav.new(_make_run().field)
	var pushed := nav.push_out_of_obstacles(Vector3(0.5, 0, 1.5), 0.35)
	_check(nav.distance_to_obstacle(pushed) >= 0.35 - 0.001, "movers are pushed out of the house")
	_check(is_equal_approx(pushed.x, 0.5), "the push takes the shortest way out")
	var clamped := nav.constrain_to_field(Vector3(-100, 0, 100), 0.35)
	_check(is_equal_approx(clamped.x, -nav.half_extent() + 0.35) and is_equal_approx(clamped.z, nav.half_extent() - 0.35), "Ned is kept on the field")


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
	if config == null:
		return
	for crop_id in config.starting_seeds:
		_check(ids.has(crop_id), "starting seed %s is a real crop" % crop_id)
	for faction_id in config.wave_factions:
		_check(faction_ids.has(faction_id), "wave faction %s exists" % faction_id)
		if faction_ids.has(faction_id):
			var troop: UnitData = faction_ids[faction_id].troop
			_check(troop != null and troop.max_hp > 0 and troop.bone_item != &"", "wave faction %s has a usable troop" % faction_id)
	var run := RunState.new(config, crop_list, faction_list)
	for coords in config.starting_tilled:
		_check(run.field.get_tile(coords) != null, "starting tilled tile %s is on the field" % coords)
		_check(coords != run.field.house_coords, "starting tilled tile isn't the house")
	_check(run.field.in_bounds(config.ned_start_tile), "Ned starts on the field")
	_check(config.ned_start_tile != run.field.house_coords, "Ned doesn't start inside the house")
