extends SceneTree
## Headless tests for the run logic (RunState, FieldModel, TileModel) and the shipped data files.
## Run from the workspace root:
##   Godot_v4.7.2-stable_win64_console.exe --headless --path ned-the-reluctant-necromancer --script res://tests/test_run_state.gd

const S := Seasons.Season
const A := RunState.Action
const T := TileModel.State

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
	config.starting_tilled.append(Vector2i(2, 4))
	config.starting_seeds[&"potato"] = 2
	config.starting_seeds[&"wheat"] = 1
	var crop_list: Array[CropData] = [_crop(&"potato", S.SPRING, 2), _crop(&"wheat", S.SUMMER, 3)]
	return RunState.new(config, crop_list)


func _test_new_run() -> void:
	var run := _make_run()
	_check(run.energy == 30 and run.max_energy == 30, "run starts with full energy")
	_check(run.season == S.SPRING and run.year == 1, "run starts in Spring, Year 1")
	_check(run.field.house_coords == Vector2i(3, 3), "house is on the center tile")
	_check(run.field.get_tile(Vector2i(3, 3)).state == T.HOUSE, "center tile is the house")
	_check(run.field.get_tile(Vector2i(2, 4)).state == T.TILLED, "starting tiles are pre-tilled")
	_check(run.field.get_tile(Vector2i(0, 0)).state == T.WILD, "other tiles start wild")
	_check(run.seeds[&"potato"] == 2, "starting seeds are copied from config")


func _test_till() -> void:
	var run := _make_run()
	var c := Vector2i(0, 0)
	_check(run.perform_action(A.TILL, c) == "", "can till wild ground")
	_check(run.field.get_tile(c).state == T.TILLED, "tilling makes the tile tilled")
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
	run.end_season()
	_check(run.energy == 30, "energy refills when the season ends")


func _test_growth_and_harvest() -> void:
	var run := _make_run()
	var c := Vector2i(2, 4)
	run.perform_action(A.SOW, c, &"potato")
	_check(run.check_action(A.HARVEST, c) != "", "can't harvest a growing crop")
	var summary := run.end_season()
	var tile := run.field.get_tile(c)
	_check(tile.state == T.SOWN and tile.stage == 1, "crop grows one stage per season")
	_check(summary.grown == 1 and summary.matured == 0, "summary counts growth")
	summary = run.end_season()
	_check(tile.state == T.MATURE and tile.stage == 2, "a 2-stage crop is ripe after 2 seasons")
	_check(summary.matured == 1, "summary counts crops that ripened")
	run.end_season()
	_check(tile.stage == 2 and tile.state == T.MATURE, "ripe crops don't keep growing")
	_check(run.perform_action(A.HARVEST, c) == "", "can harvest a ripe crop")
	_check(run.harvested.get(&"potato", 0) == 1, "harvest adds produce to inventory")
	_check(tile.state == T.TILLED and tile.crop == null, "harvested tile goes back to tilled soil")


func _test_destroyed_tile_clears() -> void:
	var run := _make_run()
	var c := Vector2i(2, 4)
	run.perform_action(A.SOW, c, &"potato")
	run.field.get_tile(c).state = T.DESTROYED
	_check(run.perform_action(A.HARVEST, c) == "", "harvest clears a ruined crop")
	_check(run.field.get_tile(c).state == T.TILLED, "a cleared tile is tilled soil")
	_check(run.harvested.get(&"potato", 0) == 0, "ruined crops give no produce")


func _test_season_cycle() -> void:
	var run := _make_run()
	var expected: Array[Seasons.Season] = [S.SUMMER, S.FALL, S.WINTER, S.SPRING]
	for season in expected:
		run.end_season()
		_check(run.season == season, "season advances to %s" % Seasons.display_name(season))
	_check(run.year == 2, "a new year starts in Spring")


func _test_house_and_bounds() -> void:
	var run := _make_run()
	for action: RunState.Action in [A.TILL, A.SOW, A.HARVEST]:
		_check(run.check_action(action, run.field.house_coords, &"potato") != "", "no actions on the house tile")
	_check(run.check_action(A.TILL, Vector2i(-1, 0)) != "", "no actions outside the field")
	_check(run.check_action(A.TILL, Vector2i(7, 7)) != "", "no actions past the far edge")
	_check(run.field.get_tile(Vector2i(7, 0)) == null, "out-of-bounds tiles are null")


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
	if config == null:
		return
	for crop_id in config.starting_seeds:
		_check(ids.has(crop_id), "starting seed %s is a real crop" % crop_id)
	var run := RunState.new(config, crop_list)
	for coords in config.starting_tilled:
		_check(run.field.get_tile(coords) != null, "starting tilled tile %s is on the field" % coords)
		_check(coords != run.field.house_coords, "starting tilled tile isn't the house")
	_check(run.field.in_bounds(config.ned_start_tile), "Ned starts on the field")
	_check(config.ned_start_tile != run.field.house_coords, "Ned doesn't start inside the house")
