extends Node3D
## Main scene controller. Wires the run state to the field view, Ned, the wave director and the HUD,
## turns player input into actions, and drives the loop:
## season (spend energy, visit towns) -> End Season -> wave (real-time battle) -> resolution -> next season.
## Runs while paused (process mode ALWAYS) so P / Tab / restart keep working; gameplay nodes are PAUSABLE.

const NO_TILE := Vector2i(-1, -1)
const CAMERA_POSITION := Vector3(-2.4, 38, 38)
## Aimed south-west of the house so the field clears the bottom and left HUD panels.
const CAMERA_TARGET := Vector3(-2.4, 0, 5.2)
const SPEEDS: Array[float] = [1.0, 2.0, 3.0]
const HURT_MESSAGE_COOLDOWN := 4.0

var _run: RunState
var _nav: FieldNav
var _selected := NO_TILE
## True while Ned is walking a mouse-ordered path. Blocks new actions and End Season.
var _busy := false
## Increments with every walk, so a cancelled walk's coroutine can tell it's been superseded.
var _walk_id := 0
var _speed_index := 0
var _last_ned_hp := 0.0
var _hurt_message_timer := 0.0
var _last_wave_summary := {}

@onready var _camera: Camera3D = $Camera3D
@onready var _field: FieldView = $Field
@onready var _ned: Ned = $Ned
@onready var _director: WaveDirector = $WaveDirector
@onready var _hud: Hud = $HUD


func _ready() -> void:
	Engine.time_scale = 1.0
	get_tree().paused = false
	_run = GameState.run
	_nav = FieldNav.new(_run.field)
	_field.setup(_run, _nav)
	_hud.setup(_run)
	_director.setup(_run, _nav, _ned)
	_hud.action_requested.connect(_on_action_requested)
	_hud.end_season_requested.connect(_end_season)
	_hud.restart_requested.connect(_restart)
	_hud.town_requested.connect(_open_town_picker)
	_hud.town_chosen.connect(_go_to_town)
	_director.wave_finished.connect(_on_wave_finished)
	_director.troops_changed.connect(_on_troops_changed)
	_run.ned_hp_changed.connect(_on_ned_hp_changed)
	_run.run_ended.connect(_on_run_ended)
	_run.ledger.faction_destroyed.connect(_on_faction_destroyed)
	_ned.position = _nav.tile_to_world(_run.config.ned_start_tile)
	_ned.position_constraint = _nav.constrain_to_field
	_last_ned_hp = _run.ned_hp
	_camera.look_at_from_position(CAMERA_POSITION, CAMERA_TARGET)
	_hud.show_banner(Seasons.display_name(_run.season), "Year %d. Ned's first season on the farm." % _run.year)
	_handle_debug_args()


func _process(delta: float) -> void:
	if get_tree().paused or _run.phase == RunState.Phase.GAME_OVER or _hud.is_modal_open():
		_ned.move_direction = Vector3.ZERO
		return
	_hurt_message_timer -= delta
	# WASD / arrows steer Ned directly and take over from any mouse-ordered walk.
	# The selection follows the tile he's standing on, so the player can walk onto a tile and press 1-4.
	var direction := InputActions.move_vector()
	if direction != Vector3.ZERO and _ned.is_walking():
		_ned.stop_walking()
	_ned.move_direction = direction
	if direction != Vector3.ZERO:
		var under_ned := _nav.world_to_tile(_ned.position)
		if under_ned != _selected and _run.field.in_bounds(under_ned):
			_select(under_ned)


func _unhandled_input(event: InputEvent) -> void:
	if _run.phase == RunState.Phase.GAME_OVER or _hud.is_modal_open():
		return
	var paused := get_tree().paused
	if event is InputEventMouseMotion:
		var hovered := _tile_under_mouse(event.position)
		_field.set_hover(hovered)
		_hud.set_hovered_tile(hovered, event.position)
	elif event is InputEventMouseButton and event.pressed:
		var coords := _tile_under_mouse(event.position)
		if event.button_index == MOUSE_BUTTON_LEFT:
			_select(coords if _run.field.in_bounds(coords) else NO_TILE)
		elif event.button_index == MOUSE_BUTTON_RIGHT and _run.field.in_bounds(coords) and not paused:
			# Walk to the exact clicked spot. This also redirects a walk already in progress.
			var point: Vector3 = _ground_point_under_mouse(event.position)
			_walk_to(coords, _nav.constrain_to_field(point, _ned.radius))
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_P:
				_toggle_pause()
			KEY_TAB:
				_cycle_speed()
			KEY_ESCAPE:
				_select(NO_TILE)
			KEY_F:
				_hud.toggle_factions_panel()
		if paused:
			return
		match event.keycode:
			KEY_1:
				_on_action_requested(RunState.Action.TILL, &"")
			KEY_2:
				_on_action_requested(RunState.Action.SOW, _hud.selected_option())
			KEY_3:
				_on_action_requested(RunState.Action.HARVEST, &"")
			KEY_4:
				_on_action_requested(RunState.Action.REPAIR, _hud.selected_option())
			KEY_T:
				_open_town_picker()
			KEY_ENTER, KEY_KP_ENTER:
				_end_season()


func _select(coords: Vector2i) -> void:
	_selected = coords
	_field.set_selected(coords)
	_hud.set_selected_tile(coords)


# --- Between-waves actions -------------------------------------------------

func _on_action_requested(action: RunState.Action, option: StringName) -> void:
	if _busy or get_tree().paused:
		return
	if _selected == NO_TILE:
		_hud.show_message("Select a tile first.", true)
		return
	var error := _run.check_action(action, _selected, option)
	if error != "":
		_hud.show_message(error, true)
		return
	var target := _selected
	var reached := true
	if _run.field.get_tile(target).state == TileModel.State.HOUSE:
		reached = await _walk_to_house_door()
	else:
		reached = await _walk_to(target)
	if not reached:
		return  # No path, or the player took over mid-walk. Either way, no action and no energy spent.
	var tile := _run.field.get_tile(target)
	var crop_before := tile.crop
	var state_before := tile.state
	var bones_before := tile.loot_total()
	var repair_material := _run.house_repair_material(option)
	error = _run.perform_action(action, target, option)
	if error != "":
		_hud.show_message(error, true)
		return
	_ned.play_work()
	match action:
		RunState.Action.TILL:
			_hud.show_message("Ned tills the soil.")
		RunState.Action.SOW:
			_hud.show_message("Ned plants %s seeds." % _run.crops[option].display_name.to_lower())
		RunState.Action.HARVEST:
			_hud.show_message(_describe_harvest(state_before, crop_before, bones_before))
		RunState.Action.REPAIR:
			if state_before == TileModel.State.HOUSE:
				_hud.show_message("Ned patches up the house with %s." % Items.display_name(repair_material).to_lower())
			else:
				_hud.show_message("Ned rakes the field back into shape.")


func _describe_harvest(state_before: TileModel.State, crop: CropData, bones: int) -> String:
	var bones_text := "%d bone%s" % [bones, "" if bones == 1 else "s"]
	if state_before == TileModel.State.MATURE:
		var crop_text := "the %s" % crop.display_name.to_lower()
		return "Ned harvests %s%s." % [crop_text, " and %s" % bones_text if bones > 0 else ""]
	return "Ned gathers %s. He tries not to think about whose they were." % bones_text


# --- Town trips ------------------------------------------------------------

func _open_town_picker() -> void:
	if _busy or get_tree().paused or _run.phase != RunState.Phase.SEASON or _run.town_faction != &"":
		return
	_hud.open_town_picker()


## Ned walks off down the chosen faction's road, then the market opens (GDD §5.4).
func _go_to_town(faction_id: StringName) -> void:
	var error := _run.can_visit_town(faction_id)
	if error != "":
		_hud.show_message(error, true)
		return
	_hud.close_town_screen()
	var direction := _run.factions[faction_id].direction
	var road_tile := _run.field.house_coords + direction * floori(_run.field.size / 2.0)
	var reached: bool = await _walk_to(road_tile, _nav.edge_point(direction))
	if not reached:
		return
	error = _run.visit_town(faction_id)
	if error != "":
		_hud.show_message(error, true)
		return
	_hud.open_town_market()


# --- Waves -----------------------------------------------------------------

func _end_season() -> void:
	if _busy or get_tree().paused or _run.phase != RunState.Phase.SEASON or _hud.is_modal_open():
		return
	var error := _run.start_wave()
	if error != "":
		_hud.show_message(error, true)
		return
	var plan := _run.current_wave
	var names: PackedStringArray = []
	for faction_id in plan.factions:
		names.append(_run.factions[faction_id].display_name)
	if names.size() == 2:
		var subtitle := "%s clash on Ned's farm." % " and ".join(names)
		for faction_id in plan.factions:
			if plan.hostile.get(faction_id, false):
				subtitle += " The %s are coming for Ned!" % _run.factions[faction_id].display_name
		_hud.show_banner("Here they come!", subtitle)
	else:
		_hud.show_banner("A quiet season", "No armies march on Ned's farm.")
	_director.start_wave(plan)


func _on_troops_changed(alive_by_faction: Dictionary) -> void:
	var parts: PackedStringArray = []
	for faction_name in alive_by_faction:
		parts.append("%s %d" % [faction_name, alive_by_faction[faction_name]])
	_hud.set_wave_status(" · ".join(parts))


func _on_wave_finished(summary: Dictionary) -> void:
	_last_wave_summary = summary
	if _run.phase != RunState.Phase.WAVE:
		return
	var result := _run.resolve_wave()
	_hud.set_wave_status("")
	if _run.phase == RunState.Phase.GAME_OVER:
		return  # The resolution ended the run (diplomatic victory).
	_hud.show_banner(Seasons.display_name(_run.season), "Year %d. The armies have moved on... for now." % _run.year)
	var killed := _sum(summary.get("killed", {}))
	var escaped := _sum(summary.get("escaped", {}))
	var lines: PackedStringArray = ["%d fell, %d marched on." % [killed, escaped]]
	if result.destroyed > 0:
		lines.append("%d crop%s trampled." % [result.destroyed, "" if result.destroyed == 1 else "s"])
	if result.fields_lost > 0:
		lines.append("%d tilled field%s worn back to wild ground." % [result.fields_lost, "" if result.fields_lost == 1 else "s"])
	if result.grown > 0:
		lines.append("%d crop%s grew." % [result.grown, "" if result.grown == 1 else "s"])
	for faction_id in result.fallen:
		lines.append("The %s have fallen!" % _run.factions[faction_id].display_name)
	_hud.show_message(" ".join(lines))


func _on_faction_destroyed(faction_id: StringName) -> void:
	_field.mark_ruins(faction_id)


func _on_ned_hp_changed(current: float, _maximum: float) -> void:
	if current < _last_ned_hp:
		_ned.play_hurt()
		if _hurt_message_timer <= 0.0 and _run.phase != RunState.Phase.GAME_OVER:
			_hurt_message_timer = HURT_MESSAGE_COOLDOWN
			_hud.show_message("Ouch! Ned is too close to the fighting.", true)
	_last_ned_hp = current


func _on_run_ended(won: bool, reason: String) -> void:
	_director.stop()
	if not won and _run.ned_hp <= 0.0:
		_ned.play_death()
	_busy = false
	_hud.show_run_over(won, reason)


func _restart() -> void:
	Engine.time_scale = 1.0
	get_tree().paused = false
	GameState.start_new_run()
	get_tree().reload_current_scene()


func _toggle_pause() -> void:
	get_tree().paused = not get_tree().paused
	_update_speed_status()


func _cycle_speed() -> void:
	_speed_index = (_speed_index + 1) % SPEEDS.size()
	Engine.time_scale = SPEEDS[_speed_index]
	_update_speed_status()


func _update_speed_status() -> void:
	if get_tree().paused:
		_hud.set_speed_status("PAUSED")
	elif SPEEDS[_speed_index] != 1.0:
		_hud.set_speed_status("%d× speed" % int(SPEEDS[_speed_index]))
	else:
		_hud.set_speed_status("")


func _sum(counts: Dictionary) -> int:
	var total := 0
	for key in counts:
		total += counts[key]
	return total


# --- Movement --------------------------------------------------------------

## Walks Ned to a tile, routing around the house. Ends at the tile's center, or at `end_point`
## if one is given. Returns true if Ned got there; false if there's no path or the walk was
## cancelled or redirected.
func _walk_to(target: Vector2i, end_point: Variant = null) -> bool:
	if not _run.field.in_bounds(target) or _nav.is_tile_blocked(target):
		_hud.show_message("Ned can't reach that spot.", true)
		return false
	var destination: Vector3 = end_point if end_point != null else _nav.tile_to_world(target)
	return await _walk_along(_nav.find_path(_ned.position, destination, _ned.radius))


## The house can't be walked into, so repairs happen from the front door (its south side).
func _walk_to_house_door() -> bool:
	var door := _nav.tile_to_world(_run.field.house_coords) + Vector3(0, 0, FieldNav.TILE_SIZE / 2.0 + _ned.radius + 0.1)
	return await _walk_along(_nav.find_path(_ned.position, door, _ned.radius))


func _walk_along(points: PackedVector3Array) -> bool:
	if points.is_empty():
		_hud.show_message("Ned can't reach that spot.", true)
		return false
	_walk_id += 1
	var walk_id := _walk_id
	_busy = true
	_ned.walk_path(points)
	var reached: bool = await _ned.path_finished
	if walk_id == _walk_id:
		_busy = false
	return reached


## Where the mouse ray hits the ground plane, or null if it misses.
func _ground_point_under_mouse(screen_position: Vector2) -> Variant:
	var origin := _camera.project_ray_origin(screen_position)
	var direction := _camera.project_ray_normal(screen_position)
	return Plane(Vector3.UP, 0.0).intersects_ray(origin, direction)


func _tile_under_mouse(screen_position: Vector2) -> Vector2i:
	var hit: Variant = _ground_point_under_mouse(screen_position)
	if hit == null:
		return NO_TILE
	return _nav.world_to_tile(hit)


# --- Debug -----------------------------------------------------------------
# Pass after "--" on the command line, e.g.
#   Godot.exe --path . -- --demo-state --screenshot=C:/temp/shot.png
#   Godot.exe --path . -- --demo-town --screenshot=C:/temp/town.png
#   Godot.exe --headless --path . -- --smoke-test

func _handle_debug_args() -> void:
	var args := OS.get_cmdline_user_args()
	if "--demo-state" in args:
		_apply_demo_state()
	if "--demo-town" in args:
		_apply_demo_state()
		_run.ledger.set_reputation(&"elves", FactionLedger.NED, 30.0)
		_run.ledger.strength[&"elves"] = 95.0
		_run.visit_town(&"elves")
		_hud.open_town_market()
	if "--demo-picker" in args:
		_apply_demo_state()
		_run.ledger.set_reputation(&"orcs", FactionLedger.NED, -62.0)
		_open_town_picker()
	if "--demo-factions" in args:
		_apply_demo_state()
		_run.ledger.set_reputation(&"orcs", FactionLedger.NED, -62.0)
		_run.ledger.set_reputation(&"elves", FactionLedger.NED, 31.0)
		_hud.toggle_factions_panel()
	if "--smoke-test" in args:
		_run_smoke_test()
	var wave_shot := ""
	var wave_frames := 600
	for arg in args:
		if arg.begins_with("--wave-screenshot="):
			wave_shot = arg.trim_prefix("--wave-screenshot=")
		elif arg.begins_with("--wave-frames="):
			wave_frames = int(arg.trim_prefix("--wave-frames="))
		elif arg.begins_with("--hover="):
			var parts := arg.trim_prefix("--hover=").split(",")
			var coords := Vector2i(int(parts[0]), int(parts[1]))
			_hud.set_hovered_tile(coords, _camera.unproject_position(_nav.tile_to_world(coords)))
		elif arg.begins_with("--screenshot="):
			_capture_and_quit(arg.trim_prefix("--screenshot="), 40)
	if wave_shot != "":
		_end_season()
		_capture_and_quit(wave_shot, wave_frames)


## Puts one tile in each state so every visual can be checked at a glance.
func _apply_demo_state() -> void:
	var demo := [
		[Vector2i(1, 1), TileModel.State.TILLED, &""],
		[Vector2i(2, 1), TileModel.State.SOWN, &"potato"],
		[Vector2i(3, 1), TileModel.State.SOWN, &"wheat"],
		[Vector2i(4, 1), TileModel.State.MATURE, &"pumpkin"],
		[Vector2i(5, 1), TileModel.State.TILLED, &""],
		[Vector2i(4, 4), TileModel.State.MATURE, &"carrot"],
		[Vector2i(2, 2), TileModel.State.SOWN, &"wheat"],
		[Vector2i(4, 2), TileModel.State.MATURE, &"potato"],
		[Vector2i(3, 5), TileModel.State.SOWN, &"carrot"],
	]
	for entry in demo:
		var tile := _run.field.get_tile(entry[0])
		tile.till(_run.config.tilled_soil_hp)
		if entry[2] != &"":
			tile.plant(_run.crops[entry[2]])
		if entry[1] == TileModel.State.SOWN and entry[2] == &"wheat":
			tile.stage = 2
		if entry[1] == TileModel.State.MATURE:
			tile.stage = tile.crop.growth_stages
		tile.state = entry[1]
		_run.tile_changed.emit(tile.coords)
	_run.drop_loot(Vector2i(1, 2), &"human_bones", 2)
	_run.drop_loot(Vector2i(1, 2), &"orc_bones", 4)
	_run.drop_loot(Vector2i(5, 1), &"orc_bones", 2)
	_run.damage_tile(Vector2i(4, 2), 35.0)  # A half-trampled potato patch.
	_run.damage_tile(Vector2i(5, 1), 25.0)  # Tilled soil, badly worn.
	_run.harvested[&"potato"] = 3
	_run.harvested[&"pumpkin"] = 1
	_run.materials[&"wood"] = 3
	_run.materials[&"orc_bones"] = 6
	_run.damage_house(140.0)
	_run.inventory_changed.emit()
	_select(Vector2i(4, 1))


## Drives the real scene through a play session (farming, a town trip, repairs, a full wave,
## a hostile raid, and movement regressions) and exits with code 0 on success.
func _run_smoke_test() -> void:
	var failures: PackedStringArray = []
	var target := Vector2i(1, 5)
	_select(target)
	await _on_action_requested(RunState.Action.TILL, &"")
	if _run.field.get_tile(target).state != TileModel.State.TILLED:
		failures.append("tile was not tilled")
	if _nav.world_to_tile(_ned.position) != target:
		failures.append("Ned did not walk to the tile")
	await _on_action_requested(RunState.Action.SOW, &"potato")
	if _run.field.get_tile(target).state != TileModel.State.SOWN:
		failures.append("tile was not sown")

	# Hover popup: nothing for empty wild ground, a card for worked tiles.
	_hud.set_hovered_tile(Vector2i(0, 0), Vector2(400, 300))
	if _hud.is_popup_shown():
		failures.append("the hover popup should stay hidden over empty wild ground")
	_hud.set_hovered_tile(target, Vector2(400, 300))
	if not _hud.is_popup_shown():
		failures.append("the hover popup should show for a planted tile")
	_hud.set_hovered_tile(NO_TILE, Vector2.ZERO)

	# A town trip: pick the Humans, Ned walks to their road, the market opens; buy wood, leave.
	_run.gold = 30
	_open_town_picker()
	if not _hud.is_modal_open():
		failures.append("the town picker should open")
	await _go_to_town(&"humans")
	if _run.town_faction != &"humans" or not _hud.is_modal_open():
		failures.append("Ned should arrive at the Human market")
	if _run.energy != 0:
		failures.append("the trip should cost the last 10 energy (got %d)" % _run.energy)
	_run.buy(&"wood", 4)
	_run.hear_rumors()
	_hud.close_town_screen()
	_run.leave_town()
	if _run.materials.get(&"wood", 0) != 4 or not _run.rumor_known:
		failures.append("buying wood and hearing rumors should work in town")

	# A full wave, sped up. Ned waits in a corner, well away from the fighting.
	_ned.position = _nav.tile_to_world(Vector2i(0, 6))
	var planned := _run.next_wave_factions.duplicate()
	_end_season()
	if _run.phase != RunState.Phase.WAVE:
		failures.append("End Season should start a wave")
	if _hud.is_action_panel_shown():
		failures.append("the seasonal action panel should be hidden during a wave")
	if _run.current_wave.factions != planned:
		failures.append("the wave should be the rumored matchup")
	var expected_troops := _sum(_run.current_wave.troops)
	var summary := await _play_wave(failures)
	if summary.get("spawned", 0) != expected_troops:
		failures.append("expected %d troops, spawned %d" % [expected_troops, summary.get("spawned", 0)])
	var accounted := _sum(summary.get("killed", {})) + _sum(summary.get("escaped", {}))
	if accounted != expected_troops:
		failures.append("every troop should die or escape (%d of %d accounted for)" % [accounted, expected_troops])
	if _run.season != Seasons.Season.SUMMER or _run.energy != _run.max_energy:
		failures.append("the wave's end should advance the season and refill energy")
	if not _hud.is_action_panel_shown():
		failures.append("the seasonal action panel should come back after the wave")
	var bones_on_field := 0
	var bone_tile := NO_TILE
	for tile in _run.field.all_tiles():
		bones_on_field += tile.loot_total()
		if tile.has_loot() and bone_tile == NO_TILE:
			bone_tile = tile.coords
	if bones_on_field != summary.get("bones", -1):
		failures.append("bones on the field (%d) should match bones dropped (%d)" % [bones_on_field, summary.get("bones", -1)])
	print("Smoke wave 1: %s" % summary)

	# Harvesting bones.
	if bone_tile != NO_TILE:
		var bones_there := _run.field.get_tile(bone_tile).loot_total()
		var bones_before := _bones_owned()
		_select(bone_tile)
		await _on_action_requested(RunState.Action.HARVEST, &"")
		if _bones_owned() - bones_before != bones_there or _run.field.get_tile(bone_tile).has_loot():
			failures.append("harvest should collect the %d bones" % bones_there)

	# Repairing the house with wood bought in town.
	_run.house_hp = 300.0
	_run.house_hp_changed.emit(_run.house_hp, _run.config.house_max_hp)
	_select(_run.field.house_coords)
	await _on_action_requested(RunState.Action.REPAIR, &"wood")
	if _run.house_hp != 400.0 or _run.materials.get(&"wood", 0) != 2:
		failures.append("repairing the house should use 2 wood for +100 HP (hp %d, wood %d)" % [_run.house_hp, _run.materials.get(&"wood", 0)])

	# A hostile faction raids the house. Force a Humans vs Orcs wave with the Orcs hating Ned.
	_run.ledger.set_reputation(&"orcs", FactionLedger.NED, -80.0)
	var raid_pair: Array[StringName] = [&"humans", &"orcs"]
	_run.next_wave_factions = raid_pair
	_ned.position = _nav.tile_to_world(Vector2i(6, 0))
	var house_before := _run.house_hp
	_end_season()
	if not _run.current_wave.hostile.get(&"orcs", false):
		failures.append("the Orcs should be marked hostile")
	var saw_raid := {"value": false}
	summary = await _play_wave(failures, saw_raid)
	if not saw_raid.value:
		failures.append("hostile troops should raid the house")
	if _run.house_hp >= house_before and _run.phase != RunState.Phase.GAME_OVER:
		failures.append("the raid should damage the house")
	print("Smoke wave 2 (hostile Orcs): %s, house %d -> %d" % [summary, house_before, _run.house_hp])
	if _run.phase == RunState.Phase.GAME_OVER:
		failures.append("the raid unexpectedly ended the run")
		_finish_smoke(failures)
		return
	_run.ledger.set_reputation(&"orcs", FactionLedger.NED, 0.0)

	# Regression: troops marching to a neighbouring faction's road (which meets theirs at a corner)
	# must walk onto the field, not cut across the open ground outside it.
	var humans: FactionData = _run.factions[&"humans"]
	var orcs: FactionData = _run.factions[&"orcs"]
	# Check the planned routes themselves (the walkable-area clamp would hide a bad route on screen).
	var bad_legs := 0
	for faction: FactionData in _run.factions.values():
		for neighbour: FactionData in _run.factions.values():
			if neighbour == faction or neighbour.id == faction.rival:
				continue
			var corner_troop := _director.spawn_troop_at(faction, neighbour, _nav.ingress_point(faction.direction, 0.8))
			var leg_start := corner_troop.position
			for point in _director.route_to_exit(corner_troop):
				if not _leg_stays_walkable(leg_start, point):
					bad_legs += 1
				leg_start = point
	if bad_legs > 0:
		failures.append("%d route legs cut across the open ground outside the field" % bad_legs)
	var off_map := 0
	var corner_started := Time.get_ticks_msec()
	Engine.time_scale = 8.0
	while not _director.troops().is_empty() and Time.get_ticks_msec() - corner_started < 20000:
		for troop in _director.troops():
			if not _nav.is_walkable_point(troop.position, 0.1):
				off_map += 1
		await get_tree().process_frame
	Engine.time_scale = 1.0
	if off_map > 0:
		failures.append("troops left the field and roads (%d frames off the map)" % off_map)
	if not await _wait_for_field_to_clear(15000):
		failures.append("corner-test troops never cleared the field")

	# Regression: enemies on opposite sides of the house must path around it to reach each other.
	var north := _director.spawn_troop_at(humans, orcs, Vector3(0.5, 0, -2.6))
	var south := _director.spawn_troop_at(orcs, humans, Vector3(-0.5, 0, 2.6))
	Engine.time_scale = 4.0
	var chase_started := Time.get_ticks_msec()
	var met := false
	while Time.get_ticks_msec() - chase_started < 5000:
		if not is_instance_valid(north) or not is_instance_valid(south) \
				or north.hp < north.data.max_hp or south.hp < south.data.max_hp:
			met = true
			break
		await get_tree().process_frame
	Engine.time_scale = 1.0
	if not met:
		failures.append("troops on opposite sides of the house never reached each other")
	await _wait_for_field_to_clear(20000)

	# Regression: a squad funnelled through the same corner of the house must not jam.
	for offset in [Vector3(1.6, 0, 7.6), Vector3(2.4, 0, 7.8), Vector3(2.0, 0, 8.4), Vector3(1.4, 0, 8.6), Vector3(2.6, 0, 8.8)]:
		var orc := _director.spawn_troop_at(orcs, humans, offset)
		orc.detour_side = 1  # Everyone takes the east side, through the same point.
	if not await _wait_for_field_to_clear(15000):
		failures.append("a squad jammed on its way around the house (%d still stuck)" % _director.troops().size())
		for troop in _director.troops():
			printerr("  stuck troop: %s" % troop.debug_description())

	# WASD: steering moves Ned, the house blocks him, and the selection follows him.
	_ned.position = _nav.tile_to_world(Vector2i(3, 5))
	Input.action_press(InputActions.MOVE_UP)
	await get_tree().create_timer(1.0).timeout
	Input.action_release(InputActions.MOVE_UP)
	if _ned.position.z < _nav.tile_to_world(_run.field.house_coords).z + FieldNav.TILE_SIZE / 2.0:
		failures.append("Ned walked into the house (z=%.2f)" % _ned.position.z)
	if _selected != Vector2i(3, 4):
		failures.append("selection should follow Ned to (3, 4), got %s" % _selected)

	# Regression: from an off-center spot, a mouse walk must not backtrack to the tile center first.
	var start := _nav.tile_to_world(Vector2i(1, 5)) + Vector3(1.5, 0, 0)
	_ned.position = start
	_walk_to(Vector2i(2, 5))  # not awaited: sample Ned's position while he walks
	var min_x := start.x
	while _ned.is_walking():
		min_x = minf(min_x, _ned.position.x)
		await get_tree().process_frame
	if min_x < start.x - 0.01:
		failures.append("Ned backtracked %.2f units before walking east" % (start.x - min_x))

	# WASD cancels a walk to an action: the action doesn't happen and costs nothing.
	var far := Vector2i(6, 6)
	_select(far)
	var energy_before := _run.energy
	var far_state := _run.field.get_tile(far).state
	_on_action_requested(RunState.Action.TILL, &"")  # not awaited: interrupt it mid-walk
	await get_tree().create_timer(0.2).timeout
	Input.action_press(InputActions.MOVE_DOWN)
	await get_tree().process_frame
	await get_tree().process_frame
	Input.action_release(InputActions.MOVE_DOWN)
	await get_tree().process_frame
	if _ned.is_walking() or _busy:
		failures.append("WASD should cancel the walk and clear the busy state")
	if _run.field.get_tile(far).state != far_state or _run.energy != energy_before:
		failures.append("a cancelled action must not change the tile or spend energy")

	# Game over: Ned at 0 HP ends the run and shows the end screen.
	_run.damage_ned(9999.0)
	if _run.phase != RunState.Phase.GAME_OVER or not _hud.is_game_over_shown():
		failures.append("Ned dying should end the run and show the game-over screen")
	_finish_smoke(failures)


## Plays the current wave at 8x speed until it ends. Checks no troop ever enters the house.
## If `saw_raid` is given, sets saw_raid.value when any troop is seen raiding.
func _play_wave(failures: PackedStringArray, saw_raid: Dictionary = {}) -> Dictionary:
	Engine.time_scale = 8.0
	var started := Time.get_ticks_msec()
	var troop_in_house := false
	while _run.phase == RunState.Phase.WAVE and Time.get_ticks_msec() - started < 90000:
		for troop in _director.troops():
			if _nav.distance_to_obstacle(troop.position) < troop.radius() - 0.05:
				troop_in_house = true
			if troop.state == Troop.State.RAIDING:
				saw_raid["value"] = true
		await get_tree().process_frame
	Engine.time_scale = 1.0
	if _run.phase == RunState.Phase.WAVE:
		failures.append("the wave did not finish")
		for troop in _director.troops():
			printerr("  stuck troop: %s" % troop.debug_description())
	if troop_in_house:
		failures.append("a troop walked into the house")
	return _last_wave_summary


## Waits (at 8x speed) until no troops are left. Returns false on timeout.
func _wait_for_field_to_clear(timeout_ms: int) -> bool:
	var started := Time.get_ticks_msec()
	Engine.time_scale = 8.0
	while not _director.troops().is_empty() and Time.get_ticks_msec() - started < timeout_ms:
		await get_tree().process_frame
	Engine.time_scale = 1.0
	return _director.troops().is_empty()


## Independent of FieldNav's own line-of-sight code, so it can catch bugs there.
func _leg_stays_walkable(a: Vector3, b: Vector3) -> bool:
	var steps := maxi(1, ceili(a.distance_to(b) / 0.25))
	for i in steps + 1:
		if not _nav.is_walkable_point(a.lerp(b, float(i) / steps), 0.1):
			return false
	return true


func _bones_owned() -> int:
	var total := 0
	for item_id in _run.materials:
		if Items.is_bones(item_id):
			total += _run.materials[item_id]
	return total


func _finish_smoke(failures: PackedStringArray) -> void:
	if failures.is_empty():
		print("SMOKE TEST PASSED")
		get_tree().quit(0)
	else:
		printerr("SMOKE TEST FAILED: " + "; ".join(failures))
		get_tree().quit(1)


func _capture_and_quit(path: String, frames: int) -> void:
	for i in frames:
		await get_tree().process_frame
	var error := get_viewport().get_texture().get_image().save_png(path)
	if error == OK:
		print("Screenshot saved to ", path)
	else:
		printerr("Screenshot failed (%s): %s" % [error_string(error), path])
	get_tree().quit()
