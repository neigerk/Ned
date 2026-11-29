extends Node3D
## Milestone 0 scene controller. Wires the run state to the field view, Ned and the HUD,
## and turns player input into actions: Ned walks to the tile, then the action is applied.

const NO_TILE := Vector2i(-1, -1)
const CAMERA_POSITION := Vector3(-2.4, 38, 38)
## Aimed south-west of the house so the field clears the bottom and left HUD panels.
const CAMERA_TARGET := Vector3(-2.4, 0, 5.2)

var _run: RunState
var _selected := NO_TILE
var _astar := AStarGrid2D.new()
## True while Ned is walking a mouse-ordered path. Blocks new actions and End Season.
var _busy := false
## Increments with every walk, so a cancelled walk's coroutine can tell it's been superseded.
var _walk_id := 0

@onready var _camera: Camera3D = $Camera3D
@onready var _field: FieldView = $Field
@onready var _ned: Ned = $Ned
@onready var _hud: Hud = $HUD


func _ready() -> void:
	_run = GameState.run
	_field.setup(_run)
	_hud.setup(_run)
	_hud.action_requested.connect(_on_action_requested)
	_hud.end_season_requested.connect(_end_season)
	_setup_pathing()
	_ned.position = _field.tile_to_world(_run.config.ned_start_tile)
	_ned.position_constraint = _field.constrain_to_walkable
	_camera.look_at_from_position(CAMERA_POSITION, CAMERA_TARGET)
	_hud.show_banner(Seasons.display_name(_run.season), "Year %d. Ned's first season on the farm." % _run.year)
	_handle_debug_args()


func _process(_delta: float) -> void:
	# WASD / arrows steer Ned directly and take over from any mouse-ordered walk.
	# The selection follows the tile he's standing on, so the player can walk onto a tile and press 1/2/3.
	var direction := InputActions.move_vector()
	if direction != Vector3.ZERO and _ned.is_walking():
		_ned.stop_walking()
	_ned.move_direction = direction
	if direction != Vector3.ZERO:
		var under_ned := _field.world_to_tile(_ned.position)
		if under_ned != _selected and _run.field.in_bounds(under_ned):
			_select(under_ned)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_field.set_hover(_tile_under_mouse(event.position))
	elif event is InputEventMouseButton and event.pressed:
		var coords := _tile_under_mouse(event.position)
		if event.button_index == MOUSE_BUTTON_LEFT:
			_select(coords if _run.field.in_bounds(coords) else NO_TILE)
		elif event.button_index == MOUSE_BUTTON_RIGHT and _run.field.in_bounds(coords):
			# Walk to the exact clicked spot. This also redirects a walk already in progress.
			var point: Vector3 = _ground_point_under_mouse(event.position)
			_walk_to(coords, _field.constrain_to_walkable(point, _ned.radius))
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_1:
				_on_action_requested(RunState.Action.TILL, &"")
			KEY_2:
				_on_action_requested(RunState.Action.SOW, _hud.selected_seed())
			KEY_3:
				_on_action_requested(RunState.Action.HARVEST, &"")
			KEY_ENTER, KEY_KP_ENTER:
				_end_season()
			KEY_ESCAPE:
				_select(NO_TILE)


func _select(coords: Vector2i) -> void:
	_selected = coords
	_field.set_selected(coords)
	_hud.set_selected_tile(coords)


func _on_action_requested(action: RunState.Action, crop_id: StringName) -> void:
	if _busy:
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
	var was_ruined := tile.state == TileModel.State.DESTROYED
	var harvested_crop := tile.crop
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
			if was_ruined:
				_hud.show_message("Ned clears away the ruined crop.")
			else:
				_hud.show_message("Ned harvests the %s." % harvested_crop.display_name.to_lower())


func _end_season() -> void:
	if _busy:
		return
	var summary := _run.end_season()
	# No waves yet (Milestone 1), so the armies never show up.
	_hud.show_banner(Seasons.display_name(_run.season), "Year %d. The armies stayed home this season." % _run.year)
	if summary.grown == 0:
		_hud.show_message("Nothing grew. Ned should plant something.")
	elif summary.matured > 0:
		_hud.show_message("%d crop(s) grew. %d ready to harvest!" % [summary.grown, summary.matured])
	else:
		_hud.show_message("%d crop(s) grew." % summary.grown)


# --- Movement --------------------------------------------------------------

func _setup_pathing() -> void:
	_astar.region = Rect2i(0, 0, _run.field.size, _run.field.size)
	_astar.cell_size = Vector2.ONE
	_astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	_astar.update()
	_astar.set_point_solid(_run.field.house_coords)


## Walks Ned to a tile, routing around the house. Ends at the tile's center, or at `end_point`
## if one is given (a Vector3 inside the target tile). Returns true if Ned got there; false if
## there's no path or the walk was cancelled or redirected.
func _walk_to(target: Vector2i, end_point: Variant = null) -> bool:
	var start := _field.world_to_tile(_ned.position)
	if not _astar.is_in_boundsv(start) or _astar.is_point_solid(start):
		start = _run.config.ned_start_tile
	var ids := _astar.get_id_path(start, target)
	if ids.is_empty():
		_hud.show_message("Ned can't reach that spot.", true)
		return false
	var points := PackedVector3Array()
	# Skip the center of the tile Ned is already on and head straight for the next one. Ned may be
	# anywhere in his tile after WASD movement, and walking back to its center first looks broken.
	# This can't clip the house: AStarGrid2D only allows diagonal steps when both side tiles are open.
	for i in ids.size():
		if i == 0 and ids.size() > 1:
			continue
		points.append(_field.tile_to_world(ids[i]))
	if end_point != null:
		points[points.size() - 1] = end_point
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
	return _field.world_to_tile(hit)


# --- Debug -----------------------------------------------------------------
# Pass after "--" on the command line, e.g.
#   Godot.exe --path . -- --demo-state --screenshot=C:/temp/shot.png

func _handle_debug_args() -> void:
	var args := OS.get_cmdline_user_args()
	if "--demo-state" in args:
		_apply_demo_state()
	if "--smoke-test" in args:
		_run_smoke_test()
	for arg in args:
		if arg.begins_with("--screenshot="):
			_capture_and_quit(arg.trim_prefix("--screenshot="))


## Puts one tile in each state so every visual can be checked at a glance.
func _apply_demo_state() -> void:
	var demo := [
		[Vector2i(1, 1), TileModel.State.TILLED, &""],
		[Vector2i(2, 1), TileModel.State.SOWN, &"potato"],
		[Vector2i(3, 1), TileModel.State.SOWN, &"wheat"],
		[Vector2i(4, 1), TileModel.State.MATURE, &"pumpkin"],
		[Vector2i(5, 1), TileModel.State.DESTROYED, &"carrot"],
		[Vector2i(4, 4), TileModel.State.MATURE, &"carrot"],
	]
	for entry in demo:
		var tile := _run.field.get_tile(entry[0])
		if entry[2] != &"":
			tile.plant(_run.crops[entry[2]])
		if entry[1] == TileModel.State.SOWN and entry[2] == &"wheat":
			tile.stage = 2
		if entry[1] == TileModel.State.MATURE:
			tile.stage = tile.crop.growth_stages
		tile.state = entry[1]
		_run.tile_changed.emit(tile.coords)
	_select(Vector2i(4, 1))


## Drives the real scene through a short play session (select, walk, till, sow, end season)
## and exits with code 0 on success. Run headless with: -- --smoke-test
func _run_smoke_test() -> void:
	var failures: PackedStringArray = []
	var target := Vector2i(1, 5)
	_select(target)
	await _on_action_requested(RunState.Action.TILL, &"")
	if _run.field.get_tile(target).state != TileModel.State.TILLED:
		failures.append("tile was not tilled")
	if _field.world_to_tile(_ned.position) != target:
		failures.append("Ned did not walk to the tile")
	await _on_action_requested(RunState.Action.SOW, &"potato")
	if _run.field.get_tile(target).state != TileModel.State.SOWN:
		failures.append("tile was not sown")
	if _run.energy != 10:
		failures.append("expected 10 energy left, got %d" % _run.energy)
	_select(_run.field.house_coords)
	if _hud.selected_seed() != &"carrot" and _hud.selected_seed() != &"potato":
		failures.append("seed picker should offer a Spring seed")
	_end_season()
	if _run.season != Seasons.Season.SUMMER or _run.energy != _run.max_energy:
		failures.append("season did not advance and refill energy")
	if _run.field.get_tile(target).stage != 1:
		failures.append("crop did not grow")

	# WASD: steering moves Ned, the house blocks him, and the selection follows him.
	_ned.position = _field.tile_to_world(Vector2i(3, 5))
	Input.action_press(InputActions.MOVE_UP)
	await get_tree().create_timer(1.0).timeout
	Input.action_release(InputActions.MOVE_UP)
	var house_z := _field.tile_to_world(_run.field.house_coords).z
	if _ned.position.z < house_z + FieldView.TILE_SIZE / 2.0:
		failures.append("Ned walked into the house (z=%.2f)" % _ned.position.z)
	if _selected != Vector2i(3, 4):
		failures.append("selection should follow Ned to (3, 4), got %s" % _selected)
	Input.action_press(InputActions.MOVE_LEFT)
	await get_tree().create_timer(3.0).timeout
	Input.action_release(InputActions.MOVE_LEFT)
	if not _run.field.in_bounds(_field.world_to_tile(_ned.position)):
		failures.append("Ned walked off the field")
	if _selected != Vector2i(0, 4):
		failures.append("expected Ned at the west edge (0, 4), got %s" % _selected)

	# Regression: from an off-center spot, a mouse walk must not backtrack to the tile center first.
	var start := _field.tile_to_world(Vector2i(1, 5)) + Vector3(1.5, 0, 0)
	_ned.position = start
	_walk_to(Vector2i(2, 5))  # not awaited: sample Ned's position while he walks
	var min_x := start.x
	while _ned.is_walking():
		min_x = minf(min_x, _ned.position.x)
		await get_tree().process_frame
	if min_x < start.x - 0.01:
		failures.append("Ned backtracked %.2f units before walking east" % (start.x - min_x))

	# Right-click walks to the exact point, not the tile center.
	var spot := _field.tile_to_world(Vector2i(4, 5)) + Vector3(-1.2, 0, 0.8)
	var reached: bool = await _walk_to(Vector2i(4, 5), spot)
	if not reached or _ned.position.distance_to(spot) > 0.01:
		failures.append("right-click walk should end at the clicked point")

	# WASD cancels a walk to an action: the action doesn't happen and costs nothing.
	var far := Vector2i(6, 0)
	_select(far)
	var energy_before := _run.energy
	_on_action_requested(RunState.Action.TILL, &"")  # not awaited: interrupt it mid-walk
	await get_tree().create_timer(0.2).timeout
	Input.action_press(InputActions.MOVE_DOWN)
	await get_tree().process_frame
	await get_tree().process_frame
	Input.action_release(InputActions.MOVE_DOWN)
	await get_tree().process_frame
	if _ned.is_walking() or _busy:
		failures.append("WASD should cancel the walk and clear the busy state")
	if _run.field.get_tile(far).state != TileModel.State.WILD or _run.energy != energy_before:
		failures.append("a cancelled action must not change the tile or spend energy")

	if failures.is_empty():
		print("SMOKE TEST PASSED")
		get_tree().quit(0)
	else:
		printerr("SMOKE TEST FAILED: " + "; ".join(failures))
		get_tree().quit(1)


func _capture_and_quit(path: String) -> void:
	for i in 40:
		await get_tree().process_frame
	var error := get_viewport().get_texture().get_image().save_png(path)
	if error == OK:
		print("Screenshot saved to ", path)
	else:
		printerr("Screenshot failed (%s): %s" % [error_string(error), path])
	get_tree().quit()
