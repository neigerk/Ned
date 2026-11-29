extends Node3D
## Main scene controller. Wires the run state to the field view, Ned, the wave director and the HUD,
## turns player input into actions, and drives the loop:
## season (spend energy) -> End Season -> wave (real-time battle) -> wave resolution -> next season.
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
	_director.wave_finished.connect(_on_wave_finished)
	_director.troops_changed.connect(_on_troops_changed)
	_run.ned_hp_changed.connect(_on_ned_hp_changed)
	_run.game_over.connect(_on_game_over)
	_ned.position = _nav.tile_to_world(_run.config.ned_start_tile)
	_ned.position_constraint = _nav.constrain_to_field
	_last_ned_hp = _run.ned_hp
	_camera.look_at_from_position(CAMERA_POSITION, CAMERA_TARGET)
	_hud.show_banner(Seasons.display_name(_run.season), "Year %d. Ned's first season on the farm." % _run.year)
	_handle_debug_args()


func _process(delta: float) -> void:
	if get_tree().paused or _run.phase == RunState.Phase.GAME_OVER:
		_ned.move_direction = Vector3.ZERO
		return
	_hurt_message_timer -= delta
	# WASD / arrows steer Ned directly and take over from any mouse-ordered walk.
	# The selection follows the tile he's standing on, so the player can walk onto a tile and press 1/2/3.
	var direction := InputActions.move_vector()
	if direction != Vector3.ZERO and _ned.is_walking():
		_ned.stop_walking()
	_ned.move_direction = direction
	if direction != Vector3.ZERO:
		var under_ned := _nav.world_to_tile(_ned.position)
		if under_ned != _selected and _run.field.in_bounds(under_ned):
			_select(under_ned)


func _unhandled_input(event: InputEvent) -> void:
	if _run.phase == RunState.Phase.GAME_OVER:
		return
	var paused := get_tree().paused
	if event is InputEventMouseMotion:
		_field.set_hover(_tile_under_mouse(event.position))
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
		if paused:
			return
		match event.keycode:
			KEY_1:
				_on_action_requested(RunState.Action.TILL, &"")
			KEY_2:
				_on_action_requested(RunState.Action.SOW, _hud.selected_seed())
			KEY_3:
				_on_action_requested(RunState.Action.HARVEST, &"")
			KEY_ENTER, KEY_KP_ENTER:
				_end_season()


func _select(coords: Vector2i) -> void:
	_selected = coords
	_field.set_selected(coords)
	_hud.set_selected_tile(coords)


# --- Between-waves actions -------------------------------------------------

func _on_action_requested(action: RunState.Action, crop_id: StringName) -> void:
	if _busy or get_tree().paused:
		return
	if _selected == NO_TILE:
		_hud.show_message("Select a tile first.", true)
		return
	var error := _run.check_action(action, _selected, crop_id)
	if error != "":
		_hud.show_message(error, true)
		return
	var target := _selected
	var reached: bool = await _walk_to(target)
	if not reached:
		return  # No path, or the player took over mid-walk. Either way, no action and no energy spent.
	var tile := _run.field.get_tile(target)
	var crop_before := tile.crop
	var state_before := tile.state
	var bones_before := tile.loot_total()
	error = _run.perform_action(action, target, crop_id)
	if error != "":
		_hud.show_message(error, true)
		return
	_ned.play_work()
	match action:
		RunState.Action.TILL:
			_hud.show_message("Ned tills the soil.")
		RunState.Action.SOW:
			_hud.show_message("Ned plants %s seeds." % _run.crops[crop_id].display_name.to_lower())
		RunState.Action.HARVEST:
			_hud.show_message(_describe_harvest(state_before, crop_before, bones_before))


func _describe_harvest(state_before: TileModel.State, crop: CropData, bones: int) -> String:
	var bones_text := "%d bone%s" % [bones, "" if bones == 1 else "s"]
	if state_before == TileModel.State.MATURE:
		var crop_text := "the %s" % crop.display_name.to_lower()
		return "Ned harvests %s%s." % [crop_text, " and %s" % bones_text if bones > 0 else ""]
	return "Ned gathers %s. He tries not to think about whose they were." % bones_text


# --- Waves -----------------------------------------------------------------

func _end_season() -> void:
	if _busy or get_tree().paused or _run.phase != RunState.Phase.SEASON:
		return
	var error := _run.start_wave()
	if error != "":
		_hud.show_message(error, true)
		return
	var names: PackedStringArray = []
	for faction_id in _run.config.wave_factions:
		var faction: FactionData = _run.factions.get(faction_id)
		names.append(faction.display_name if faction else String(faction_id))
	_hud.show_banner("Here they come!", "%s clash on Ned's farm." % " and ".join(names))
	_director.start_wave(_run.config.wave_factions)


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
	if summary.get("bones", 0) > 0:
		lines.append("Bones litter the field.")
	_hud.show_message(" ".join(lines))


func _on_ned_hp_changed(current: float, _maximum: float) -> void:
	if current < _last_ned_hp:
		_ned.play_hurt()
		if _hurt_message_timer <= 0.0 and _run.phase != RunState.Phase.GAME_OVER:
			_hurt_message_timer = HURT_MESSAGE_COOLDOWN
			_hud.show_message("Ouch! Ned is too close to the fighting.", true)
	_last_ned_hp = current


func _on_game_over(reason: String) -> void:
	_director.stop()
	if _run.ned_hp <= 0.0:
		_ned.play_death()
	_busy = false
	_hud.show_game_over(reason)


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
## if one is given (a Vector3 inside the target tile). Returns true if Ned got there; false if
## there's no path or the walk was cancelled or redirected.
func _walk_to(target: Vector2i, end_point: Variant = null) -> bool:
	if not _run.field.in_bounds(target) or _nav.is_tile_blocked(target):
		_hud.show_message("Ned can't reach that spot.", true)
		return false
	var destination: Vector3 = end_point if end_point != null else _nav.tile_to_world(target)
	# find_path starts from Ned's actual position (never his tile's center) and smooths the route.
	var points := _nav.find_path(_ned.position, destination, _ned.radius)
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
#   Godot.exe --headless --path . -- --smoke-test

func _handle_debug_args() -> void:
	var args := OS.get_cmdline_user_args()
	if "--demo-state" in args:
		_apply_demo_state()
	if "--smoke-test" in args:
		_run_smoke_test()
	var wave_shot := ""
	var wave_frames := 600
	for arg in args:
		if arg.begins_with("--wave-screenshot="):
			wave_shot = arg.trim_prefix("--wave-screenshot=")
		elif arg.begins_with("--wave-frames="):
			wave_frames = int(arg.trim_prefix("--wave-frames="))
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
	_select(Vector2i(4, 1))


## Drives the real scene through a short play session, including a full wave, and exits with
## code 0 on success.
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
	if _run.energy != 10:
		failures.append("expected 10 energy left, got %d" % _run.energy)

	# A full wave, sped up. Ned waits in a corner, well away from the fighting.
	_ned.position = _nav.tile_to_world(Vector2i(0, 6))
	_end_season()
	if _run.phase != RunState.Phase.WAVE:
		failures.append("End Season should start a wave")
	if _run.check_action(RunState.Action.TILL, Vector2i(0, 0)) == "":
		failures.append("farming actions should be blocked during a wave")
	if _hud.is_action_panel_shown():
		failures.append("the seasonal action panel should be hidden during a wave")
	Engine.time_scale = 8.0
	var started := Time.get_ticks_msec()
	var most_troops := 0
	var troop_in_house := false
	while _run.phase == RunState.Phase.WAVE and Time.get_ticks_msec() - started < 90000:
		most_troops = maxi(most_troops, _director.troops().size())
		for troop in _director.troops():
			if _nav.distance_to_obstacle(troop.position) < troop.radius() - 0.05:
				troop_in_house = true
		await get_tree().process_frame
	Engine.time_scale = 1.0
	if _run.phase == RunState.Phase.WAVE:
		for troop in _director.troops():
			printerr("  stuck troop: %s" % troop.debug_description())
	var expected_troops := _run.config.wave_batches * _run.config.wave_batch_size * _run.config.wave_factions.size()
	if _run.phase != RunState.Phase.SEASON:
		failures.append("the wave did not finish (phase %d)" % _run.phase)
	if most_troops == 0:
		failures.append("no troops ever appeared")
	if troop_in_house:
		failures.append("a troop walked into the house")
	if _last_wave_summary.get("spawned", 0) != expected_troops:
		failures.append("expected %d troops, spawned %d" % [expected_troops, _last_wave_summary.get("spawned", 0)])
	var accounted := _sum(_last_wave_summary.get("killed", {})) + _sum(_last_wave_summary.get("escaped", {}))
	if accounted != expected_troops:
		failures.append("every troop should die or escape (%d of %d accounted for)" % [accounted, expected_troops])
	if _run.season != Seasons.Season.SUMMER or _run.energy != _run.max_energy:
		failures.append("the wave's end should advance the season and refill energy")
	if not _hud.is_action_panel_shown():
		failures.append("the seasonal action panel should come back after the wave")
	var potato := _run.field.get_tile(target)
	if potato.state == TileModel.State.SOWN and potato.stage != 1:
		failures.append("a surviving crop should grow one stage")
	var bones_on_field := 0
	var bone_tile := NO_TILE
	for tile in _run.field.all_tiles():
		bones_on_field += tile.loot_total()
		if tile.has_loot() and bone_tile == NO_TILE:
			bone_tile = tile.coords
	if bones_on_field != _last_wave_summary.get("bones", -1):
		failures.append("bones on the field (%d) should match bones dropped (%d)" % [bones_on_field, _last_wave_summary.get("bones", -1)])
	if _sum(_last_wave_summary.get("killed", {})) > 0 and bones_on_field == 0:
		failures.append("troops died but no bones landed on the field")
	print("Smoke wave: %s" % _last_wave_summary)

	# Harvesting bones.
	if bone_tile != NO_TILE:
		var bones_there := _run.field.get_tile(bone_tile).loot_total()
		_select(bone_tile)
		await _on_action_requested(RunState.Action.HARVEST, &"")
		var collected := _sum(_run.materials)
		if collected != bones_there or _run.field.get_tile(bone_tile).has_loot():
			failures.append("harvest should collect the %d bones (got %d)" % [bones_there, collected])

	# Regression: enemies on opposite sides of the house must path around it to reach each other,
	# not push against the wall. They start 5.3 apart (inside aggro range) with the house between.
	var humans: FactionData = _run.factions[&"humans"]
	var orcs: FactionData = _run.factions[&"orcs"]
	var north := _director.spawn_troop_at(humans, orcs.direction, Vector3(0.5, 0, -2.6))
	var south := _director.spawn_troop_at(orcs, humans.direction, Vector3(-0.5, 0, 2.6))
	Engine.time_scale = 4.0
	var chase_started := Time.get_ticks_msec()
	var met := false
	while Time.get_ticks_msec() - chase_started < 5000:
		if not is_instance_valid(north) or not is_instance_valid(south):
			met = true
			break
		if north.hp < north.data.max_hp or south.hp < south.data.max_hp:
			met = true
			break
		await get_tree().process_frame
	Engine.time_scale = 1.0
	if not met:
		failures.append("troops on opposite sides of the house never reached each other")
	# Let the survivor march off before the next check.
	while not _director.troops().is_empty() and Time.get_ticks_msec() - chase_started < 20000:
		Engine.time_scale = 8.0
		await get_tree().process_frame
	Engine.time_scale = 1.0

	# Regression: a squad funnelled through the same corner of the house must not jam on the
	# waypoint there (they used to shove each other off it forever and the wave never ended).
	var squad: Array[Troop] = []
	for offset in [Vector3(1.6, 0, 7.6), Vector3(2.4, 0, 7.8), Vector3(2.0, 0, 8.4), Vector3(1.4, 0, 8.6), Vector3(2.6, 0, 8.8)]:
		var orc := _director.spawn_troop_at(orcs, humans.direction, offset)
		orc.detour_side = 1  # Everyone takes the east side, through the same point.
		squad.append(orc)
	var squad_started := Time.get_ticks_msec()
	Engine.time_scale = 8.0
	while not _director.troops().is_empty() and Time.get_ticks_msec() - squad_started < 15000:
		await get_tree().process_frame
	Engine.time_scale = 1.0
	if not _director.troops().is_empty():
		failures.append("a squad jammed on its way around the house (%d still stuck)" % _director.troops().size())
		for troop in _director.troops():
			printerr("  stuck troop: %s" % troop.debug_description())

	# WASD: steering moves Ned, the house blocks him, and the selection follows him.
	_ned.position = _nav.tile_to_world(Vector2i(3, 5))
	Input.action_press(InputActions.MOVE_UP)
	await get_tree().create_timer(1.0).timeout
	Input.action_release(InputActions.MOVE_UP)
	var house_z := _nav.tile_to_world(_run.field.house_coords).z
	if _ned.position.z < house_z + FieldNav.TILE_SIZE / 2.0:
		failures.append("Ned walked into the house (z=%.2f)" % _ned.position.z)
	if _selected != Vector2i(3, 4):
		failures.append("selection should follow Ned to (3, 4), got %s" % _selected)
	Input.action_press(InputActions.MOVE_LEFT)
	await get_tree().create_timer(3.0).timeout
	Input.action_release(InputActions.MOVE_LEFT)
	if not _run.field.in_bounds(_nav.world_to_tile(_ned.position)):
		failures.append("Ned walked off the field")
	if _selected != Vector2i(0, 4):
		failures.append("expected Ned at the west edge (0, 4), got %s" % _selected)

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

	# Right-click walks to the exact point, not the tile center.
	var spot := _nav.tile_to_world(Vector2i(4, 5)) + Vector3(-1.2, 0, 0.8)
	var reached: bool = await _walk_to(Vector2i(4, 5), spot)
	if not reached or _ned.position.distance_to(spot) > 0.01:
		failures.append("right-click walk should end at the clicked point")

	# Mouse walk around the house: from south of it to north of it, never entering it.
	_ned.position = _nav.tile_to_world(Vector2i(3, 5))
	_walk_to(Vector2i(3, 1))
	var ned_in_house := false
	while _ned.is_walking():
		if _nav.distance_to_obstacle(_ned.position) < _ned.radius - 0.05:
			ned_in_house = true
		await get_tree().process_frame
	if ned_in_house or _nav.world_to_tile(_ned.position) != Vector2i(3, 1):
		failures.append("Ned should walk around the house to (3, 1)")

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

	# Game over: Ned at 0 HP ends the run and shows the game-over screen.
	_run.damage_ned(9999.0)
	if _run.phase != RunState.Phase.GAME_OVER or not _hud.is_game_over_shown():
		failures.append("Ned dying should end the run and show the game-over screen")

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
