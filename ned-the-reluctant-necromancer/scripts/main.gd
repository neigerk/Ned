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
var _shout_cooldown := 0.0
var _last_wave_summary := {}
var _last_wave_result := {}
## Ned's walking speed before Almanac upgrades.
var _base_walk_speed := 0.0
## The spell waiting for a click on the field (&"" when none), and its ring under the cursor.
var _aiming: StringName = &""
var _paused_before_menu := false
var _aim_ring: MeshInstance3D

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
	_hud.setup_meta(GameState.meta, GameState.tome)
	_director.setup(_run, _nav, _ned)
	_hud.action_requested.connect(_on_action_requested)
	_hud.end_season_requested.connect(_end_season)
	_hud.restart_requested.connect(_restart)
	_hud.town_requested.connect(_open_town_picker)
	_hud.town_chosen.connect(_go_to_town)
	_hud.undead_post_requested.connect(_post_undead)
	_hud.undead_hide_requested.connect(_hide_undead)
	_hud.almanac_learn_requested.connect(_learn_almanac)
	_hud.tome_unlock_requested.connect(_write_tome)
	_hud.give_up_requested.connect(_give_up)
	_hud.spell_requested.connect(_aim_spell)
	_hud.resume_requested.connect(_close_pause_menu)
	_hud.main_menu_requested.connect(_go_to_main_menu)
	_hud.quit_requested.connect(func() -> void: get_tree().quit())
	_run.civilian_killed.connect(_on_civilian_killed)
	_run.almanac_changed.connect(_apply_ned_speed)
	_run.tile_changed.connect(_nav.sync_tile)  # Buildings going up or down change the paths.
	_director.wave_finished.connect(_on_wave_finished)
	_director.troops_changed.connect(_on_troops_changed)
	_run.ned_hp_changed.connect(_on_ned_hp_changed)
	_run.run_ended.connect(_on_run_ended)
	_run.ledger.faction_destroyed.connect(_on_faction_destroyed)
	_ned.position = _nav.tile_to_world(_run.config.ned_start_tile)
	_ned.position_constraint = _nav.constrain_to_field
	_base_walk_speed = _ned.walk_speed
	_apply_ned_speed()
	_last_ned_hp = _run.ned_hp
	_camera.look_at_from_position(CAMERA_POSITION, CAMERA_TARGET)
	if GameState.meta.runs_finished == 0:
		_hud.show_banner(Seasons.display_name(_run.season), "Year %d. Ned's first season on the farm." % _run.year)
	else:
		_hud.show_banner(Seasons.display_name(_run.season),
			"Year %d. Ned wakes up in the crumbling house. Again. (Life %d)" % [_run.year, GameState.meta.runs_finished + 1])
	_handle_debug_args()


func _process(delta: float) -> void:
	if get_tree().paused or _run.phase == RunState.Phase.GAME_OVER or _hud.is_modal_open():
		_ned.move_direction = Vector3.ZERO
		return
	_hurt_message_timer -= delta
	_shout_cooldown -= delta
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
	if event is InputEventKey and event.pressed and not event.echo and _hud.is_web_open():
		# L / K close the web they opened (Escape is handled by the screen itself).
		if (event.keycode == KEY_L and _hud.web_mode() == Hud.WebMode.ALMANAC) 				or (event.keycode == KEY_K and _hud.web_mode() == Hud.WebMode.TOME_READ):
			_hud.close_web()
		return
	if _run.phase == RunState.Phase.GAME_OVER or _hud.is_modal_open():
		return
	var paused := get_tree().paused
	if event is InputEventMouseMotion:
		var hovered := _tile_under_mouse(event.position)
		_field.set_hover(hovered)
		_hud.set_hovered_tile(hovered, event.position)
		_move_aim_ring(event.position)
	elif event is InputEventMouseButton and event.pressed:
		var coords := _tile_under_mouse(event.position)
		if _aiming != &"":
			# Aiming a spell: left-click casts it there, right-click calls it off.
			var spell_id := _aiming
			_aim_spell(&"")
			if event.button_index == MOUSE_BUTTON_LEFT and not paused:
				var point: Variant = _ground_point_under_mouse(event.position)
				if point != null:
					_cast_spell(spell_id, point)
			return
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
				if _aiming != &"":
					_aim_spell(&"")
				elif _selected != NO_TILE:
					_select(NO_TILE)
				else:
					_open_pause_menu()  # Nothing left to cancel: Resume / Main Menu / Quit.
			KEY_F:
				_hud.toggle_factions_panel()
			KEY_U:
				_hud.toggle_undead_panel()
			KEY_L:
				_hud.toggle_almanac()
			KEY_K:
				_hud.open_tome(false)
		if paused:
			return
		var number_keys := [KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6]
		if event.keycode in number_keys:
			var index := number_keys.find(event.keycode)
			if _run.phase == RunState.Phase.WAVE:
				_cast_spell_number(index)  # During a wave the number keys cast spells at the cursor...
			else:
				_hud.trigger_action(index as RunState.Action)  # ...between waves they're the six actions.
			return
		match event.keycode:
			KEY_T:
				_open_town_picker()
			KEY_SPACE:
				_shout()
			KEY_Q:
				var point: Variant = _ground_point_under_mouse(get_viewport().get_mouse_position())
				if point != null:
					_cast_fear(point)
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
	elif _nav.is_tile_blocked(target):
		reached = await _walk_next_to(target)  # A building, boulder or log: work it from beside it.
	else:
		reached = await _walk_to(target)
	if not reached:
		return  # No path, or the player took over mid-walk. Either way, no action and no energy spent.
	var tile := _run.field.get_tile(target)
	var crop_before := tile.crop
	var state_before := tile.state
	var building_before := tile.building
	var loot_before := tile.loot.duplicate()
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
			_hud.show_message(_describe_harvest(state_before, crop_before, loot_before))
		RunState.Action.REPAIR:
			if state_before == TileModel.State.HOUSE:
				_hud.show_message("Ned patches up the house with %s." % Items.display_name(repair_material).to_lower())
			elif state_before == TileModel.State.STRUCTURE and building_before != null and building_before.obstacle:
				if tile.state == TileModel.State.STRUCTURE:
					_hud.show_message("Ned hacks at the %s. It's going to take a while." % building_before.display_name.to_lower())
				else:
					_hud.show_message("The %s breaks apart! Harvest the tile to collect %s." % [
						building_before.display_name.to_lower(), building_before.cost_text(building_before.clear_drops, false).to_lower()])
			elif state_before == TileModel.State.STRUCTURE:
				_hud.show_message("Ned shores up the %s." % tile.state_name())
			else:
				_hud.show_message("Ned rakes the field back into shape.")
		RunState.Action.BUILD:
			var built := _run.buildings[option]
			if built.is_renovation():
				_hud.show_message("Ned bolts %s onto the house. The neighbours will talk." % built.display_name)
			else:
				_hud.show_message("Ned builds a %s. It looks suitably gloomy." % built.display_name)
		RunState.Action.SUMMON:
			var raised := _run.undead_types[option]
			_hud.show_message("Ned mumbles from the Tome. A %s claws its way up. He tries not to scream." % raised.display_name)


func _describe_harvest(state_before: TileModel.State, crop: CropData, loot: Dictionary) -> String:
	var parts: PackedStringArray = []
	var any_bones := false
	for item_id: StringName in loot:
		parts.append("%d %s" % [loot[item_id], _run.loot_name(item_id).to_lower()])
		any_bones = any_bones or Items.is_bones(item_id)
	var loot_text := ", ".join(parts)
	if state_before == TileModel.State.MATURE:
		var crop_text := "the %s" % crop.display_name.to_lower()
		return "Ned harvests %s%s." % [crop_text, " and picks up %s" % loot_text if not parts.is_empty() else ""]
	if any_bones:
		return "Ned gathers %s. He tries not to think about whose they were." % loot_text
	return "Ned gathers %s." % loot_text


# --- Necromancy ------------------------------------------------------------

func _post_undead(record_id: int) -> void:
	var record := _run.find_undead(record_id)
	var error := _run.post_undead(record_id, _selected)
	if error != "":
		_hud.show_message(error, true)
	elif record != null:
		_hud.show_message("The %s shambles over to its new post." % record.data.display_name)


func _hide_undead(record_id: int) -> void:
	var record := _run.find_undead(record_id)
	var error := _run.hide_in_crypt(record_id)
	if error != "":
		_hud.show_message(error, true)
	elif record != null:
		_hud.show_message("The %s lies down in the Crypt. Out of sight, out of mind." % record.data.display_name)


## Shout (Space): nearby troops turn on Ned for a few seconds, pulling them off his crops (GDD §6.6).
func _shout() -> void:
	if _run.phase != RunState.Phase.WAVE:
		return
	if _shout_cooldown > 0.0:
		_hud.show_message("Ned is still catching his breath (%ds)." % ceili(_shout_cooldown), true)
		return
	_shout_cooldown = _run.config.shout_cooldown
	var count := _director.taunt_from_ned()
	_ned.play_work()
	if count > 0:
		_hud.show_message("\"OI! OVER HERE!\" %d troop%s turn toward Ned." % [count, "" if count == 1 else "s"])
	else:
		_hud.show_message("Ned shouts at nobody in particular.")


## Fear (Q): troops near the cursor flee for a few seconds. Costs mana.
func _cast_fear(point: Vector3) -> void:
	_cast_spell(&"fear", point)


## Number key during a wave: casts that spell (in spell-bar order) at the cursor.
func _cast_spell_number(index: int) -> void:
	var spells := _run.known_spells()
	if index >= spells.size():
		return
	var point: Variant = _ground_point_under_mouse(get_viewport().get_mouse_position())
	if point != null:
		_aim_spell(&"")
		_cast_spell(spells[index].id, point)


## A spell button was clicked: the next left-click on the field casts it (&"" stops aiming).
func _aim_spell(spell_id: StringName) -> void:
	if spell_id != &"" and _run.check_spell(spell_id) != "":
		_hud.show_message(_run.check_spell(spell_id), true)
		spell_id = &""
	_aiming = spell_id
	_hud.set_aiming(spell_id)
	if _aim_ring == null:
		_aim_ring = MeshInstance3D.new()
		var mesh := TorusMesh.new()
		mesh.inner_radius = 0.95
		mesh.outer_radius = 1.0
		_aim_ring.mesh = mesh
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_aim_ring.material_override = mat
		_aim_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_aim_ring)
	_aim_ring.visible = spell_id != &""
	if spell_id != &"":
		var spell: SpellData = _run.spells[spell_id]
		var radius := FieldNav.TILE_SIZE / 2.0 if spell.target == SpellData.Target.TILE else spell.radius
		_aim_ring.scale = Vector3(radius, 1.0, radius)
		(_aim_ring.material_override as StandardMaterial3D).albedo_color = Color(spell.color, 0.7)
		_move_aim_ring(get_viewport().get_mouse_position())


func _move_aim_ring(screen_position: Vector2) -> void:
	if _aim_ring == null or not _aim_ring.visible:
		return
	var point: Variant = _ground_point_under_mouse(screen_position)
	if point != null:
		var at: Vector3 = point
		if _run.spells[_aiming].target == SpellData.Target.TILE:
			at = _nav.tile_to_world(_nav.world_to_tile(at))
		_aim_ring.position = Vector3(at.x, 0.2, at.z)


## Casts a spell at a spot on the field. Returns true if it worked.
func _cast_spell(spell_id: StringName, point: Vector3) -> bool:
	var result := _director.cast_spell(spell_id, point)
	if result.error != "":
		_hud.show_message(result.error, true)
		return false
	var count: int = result.count
	var plural := "" if count == 1 else "s"
	match spell_id:
		&"fear":
			_hud.show_message("Ned reads a line of the Tome. %d troop%s flee in terror." % [count, plural])
		&"raise_corpse":
			_hud.show_message("A corpse lurches back to its feet, on Ned's side this time. Until the wave ends.")
		&"bone_wall":
			_hud.show_message("Bones burst out of the soil and lock together into a wall.")
		&"wither":
			_hud.show_message("The ground blackens and curls. %d caught in the blight." % count)
		&"corpse_explosion":
			_hud.show_message("The corpse bursts. %d caught in the blast. Ned will need a bath." % count)
		_:
			_hud.show_message("Ned casts %s." % _run.spells[spell_id].display_name)
	_ned.play_work()
	return true


## Ned's side killed a tradesman or citizen (GDD §8.3).
func _on_civilian_killed(faction_id: StringName, is_tradesman: bool, penalty: float) -> void:
	var faction := _run.factions[faction_id]
	_hud.show_message("Ned's side killed %s %s! The %s won't forget it (-%d)." % [
		"a tradesman of the" if is_tradesman else "a citizen of the", faction.display_name, faction.display_name,
		roundi(penalty)], true)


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
		var seen: PackedStringArray = []
		for faction_id in plan.get("undead_seen", {}):
			var penalty: float = plan.undead_seen[faction_id]
			if penalty > 0.0:
				seen.append("the %s (-%s)" % [_run.factions[faction_id].display_name, String.num(penalty, 1).trim_suffix(".0")])
		if not seen.is_empty():
			_hud.show_message("Ned's undead were seen by %s." % " and ".join(seen), true)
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
	_aim_spell(&"")
	if _run.phase != RunState.Phase.WAVE:
		return
	var result := _run.resolve_wave()
	_last_wave_result = result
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
	if summary.get("souls", 0) > 0:
		lines.append("Ned harvested %d soul%s." % [summary.souls, "" if summary.souls == 1 else "s"])
	if summary.get("bones", 0) > 0 or summary.get("goods", 0) > 0 or summary.get("gold", 0) > 0:
		var left := "The fallen left %d bones and %d goods" % [summary.get("bones", 0), summary.get("goods", 0)]
		if summary.get("gold", 0) > 0:
			left += ", and %d gold" % summary.gold
		lines.append(left + " on the field.")
	if summary.get("undead_lost", 0) > 0:
		lines.append("%d undead destroyed." % summary.undead_lost)
	var traded: int = summary.get("traded", 0)
	if traded > 0:
		lines.append("%d tradesm%sn got through." % [traded, "a" if traded == 1 else "e"])
	var bystanders: int = summary.get("civilians_killed", 0)
	if bystanders > 0:
		lines.append("%d bystander%s died." % [bystanders, "" if bystanders == 1 else "s"])
	var repair: Dictionary = result.get("house_repair", {})
	if repair.get("hp", 0.0) > 0.0:
		lines.append("The bones knit the house back together (+%d HP for %d soul%s)." % [
			roundi(repair.hp), repair.souls, "" if repair.souls == 1 else "s"])
	if not result.tilled.is_empty():
		lines.append("The zombies tilled %d tile%s." % [result.tilled.size(), "" if result.tilled.size() == 1 else "s"])
	var gathered: Array = result.get("gathered", [])
	if not gathered.is_empty():
		lines.append("The ghouls gathered %d tile%s." % [gathered.size(), "" if gathered.size() == 1 else "s"])
	var upkeep: Dictionary = result.get("upkeep", {})
	if upkeep.get("paid", 0) > 0:
		lines.append("Ned's buildings ate %d soul%s." % [upkeep.paid, "" if upkeep.paid == 1 else "s"])
	for building_name in upkeep.get("dormant", []):
		lines.append("The %s went dormant: no souls to feed it." % building_name)
	for building_name in upkeep.get("collapsed", []):
		lines.append("The neglected %s fell apart." % building_name)
	for faction_id in result.fallen:
		lines.append("The %s have fallen!" % _run.factions[faction_id].display_name)
	_hud.show_message(" ".join(lines), not upkeep.get("dormant", []).is_empty())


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
	var ink := GameState.finish_run()
	_hud.show_run_over(won, reason, ink)


# --- The run loop (GDD §13, §14.4) -------------------------------------------

func _learn_almanac(node_id: StringName) -> void:
	var error := _run.learn_almanac(node_id)
	if error != "":
		_hud.show_message(error, true)
		return
	_hud.show_message("Ned learned %s. %s" % [_run.almanac[node_id].display_name, _run.almanac[node_id].effect_text])


func _write_tome(node_id: StringName) -> void:
	var error := GameState.unlock_tome(node_id)
	if error != "":
		_hud.show_message(error, true)


func _give_up() -> void:
	if _busy:
		_ned.stop_walking()
	var error := _run.give_up()
	if error != "":
		_hud.show_message(error, true)


func _apply_ned_speed() -> void:
	_ned.walk_speed = _base_walk_speed * _run.config.ned_speed_multiplier


func _restart() -> void:
	Engine.time_scale = 1.0
	get_tree().paused = false
	GameState.start_new_run()
	get_tree().reload_current_scene()


## Esc with nothing to cancel. The game pauses underneath; Resume puts it back as it was.
func _open_pause_menu() -> void:
	_paused_before_menu = get_tree().paused
	get_tree().paused = true
	_hud.open_pause_menu()
	_update_speed_status()


func _close_pause_menu() -> void:
	_hud.close_pause_menu()
	get_tree().paused = _paused_before_menu
	_update_speed_status()


## Leaves this life (only the Tome is saved) for the main menu.
func _go_to_main_menu() -> void:
	Engine.time_scale = 1.0
	get_tree().paused = false
	get_tree().change_scene_to_file(GameState.MAIN_MENU_SCENE)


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


## Ned can't stand on a tile that blocks movement (a building, a boulder, a log), so he works it
## from beside it: the open neighbouring tile (diagonals too) with the shortest walk, at the edge
## facing the target.
func _walk_next_to(target: Vector2i) -> bool:
	var center := _nav.tile_to_world(target)
	var reach := FieldNav.TILE_SIZE / 2.0 + _ned.radius + 0.1
	var best := PackedVector3Array()
	var best_length := INF
	for side: Vector2i in [Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 0), Vector2i(-1, 0),
			Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]:
		var next := target + side
		if not _run.field.in_bounds(next) or _nav.is_tile_blocked(next):
			continue
		var spot := center + Vector3(side.x * reach, 0.0, side.y * reach)
		var path := _nav.find_path(_ned.position, spot, _ned.radius)
		if path.is_empty():
			continue
		var length := 0.0
		var from := _ned.position
		for point in path:
			length += from.distance_to(point)
			from = point
		if length < best_length:
			best_length = length
			best = path
	return await _walk_along(best)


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
	if "--demo-necro" in args:
		_apply_demo_state()
		_run.field.get_tile(Vector2i(1, 5)).build(_run.buildings[&"crypt"])
		_run.tile_changed.emit(Vector2i(1, 5))
		var posts := {&"skeleton_footman": Vector2i(2, 3), &"skeleton_brute": Vector2i(4, 3), &"zombie_tiller": Vector2i(5, 5)}
		for undead_id in posts:
			var undead_type: UndeadData = _run.undead_types[undead_id]
			_run.undead.append(UndeadRecord.new(_run.undead.size() + 100, undead_type, posts[undead_id], undead_type.kin_bones))
		_run.souls = 4
		_run.undead_changed.emit()
		_select(Vector2i(2, 3))
		_hud.toggle_undead_panel()
	if "--demo-picker" in args:
		_apply_demo_state()
		_run.ledger.set_reputation(&"orcs", FactionLedger.NED, -62.0)
		_open_town_picker()
	if "--demo-factions" in args:
		_apply_demo_state()
		_run.ledger.set_reputation(&"orcs", FactionLedger.NED, -62.0)
		_run.ledger.set_reputation(&"elves", FactionLedger.NED, 31.0)
		_hud.toggle_factions_panel()
	if "--demo-almanac" in args:
		_apply_demo_state()
		_run.harvested[&"potato"] = 3
		_run.harvested[&"carrot"] = 3
		_run.harvested[&"wheat"] = 2
		for page in [&"deep_furrows", &"haggler"]:
			_run.harvested[&"potato"] += 2
			_run.learn_almanac(page)
		_hud.toggle_almanac()
		_hud._web_screen.select(&"market_gardener")
	if "--demo-runover" in args or "--demo-tome" in args:
		_apply_demo_state()
		_run.waves_survived = 6
		_run.year = 2
		_run.souls_harvested_total = 5
		_run.undead_raised_total = 1
		_run.damage_ned(9999.0)
		if "--demo-tome" in args:
			GameState.meta.soul_ink += 6
			GameState.unlock_tome(&"stubborn_heart")
			GameState.unlock_tome(&"deep_well")
			_hud.open_tome(true)
			_hud._web_screen.select(&"wider_dominion")
	if "--demo-slice" in args:
		_apply_slice_demo()
	if "--smoke-test" in args:
		var carry := GameState.debug_carry
		GameState.debug_carry = {}
		if carry.get("smoke", "") == "after_reset":
			_smoke_after_reset(carry)
		else:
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
		elif arg.begins_with("--build-menu="):
			# Selects a tile and opens its Build menu, e.g. --build-menu=3,3 for the house's renovations.
			var parts := arg.trim_prefix("--build-menu=").split(",")
			_select(Vector2i(int(parts[0]), int(parts[1])))
			_hud.trigger_action(RunState.Action.BUILD)
			for choice in _hud._building_choices():  # Popups don't show in screenshots; print them too.
				print("Build menu: %s%s" % [choice[0], "  [%s]" % choice[2] if choice[2] != "" else ""])
		elif arg.begins_with("--zoom="):
			# Zooms the (orthographic) camera in by this share, centered on the field (close-up screenshots).
			var zoom := clampf(float(arg.trim_prefix("--zoom=")), 0.0, 0.9)
			_camera.size *= 1.0 - zoom
			_camera.look_at_from_position(CAMERA_POSITION + Vector3(2.4, 0, 0), CAMERA_TARGET + Vector3(2.4, 0, -3.0))
		elif arg == "--pause-menu":
			_open_pause_menu.call_deferred()
		elif arg.begins_with("--screenshot="):
			_capture_and_quit(arg.trim_prefix("--screenshot="), 40)
	if wave_shot != "":
		_end_season()
		if "--demo-spells" in args:
			_demo_spells()
		_capture_and_quit(wave_shot, wave_frames)


## Milestone 5 at a glance: every new building, a fully renovated house, the new undead, and
## every Tome page written (so all spells are on the bar).
func _apply_slice_demo() -> void:
	_apply_demo_state()
	for page: UpgradeNode in GameState.tome.values():
		_run.apply_upgrade(page)
	var builds := {Vector2i(1, 1): &"scarecrow", Vector2i(5, 1): &"crypt", Vector2i(0, 5): &"fence", Vector2i(0, 6): &"fence",
		Vector2i(3, 1): &"bone_spike_trap", Vector2i(6, 2): &"spirit_lantern", Vector2i(5, 5): &"ossuary"}
	for coords: Vector2i in builds:
		_run.field.get_tile(coords).build(_run.buildings[builds[coords]])
		_run.tile_changed.emit(coords)
	_run.field.get_tile(Vector2i(5, 5)).dormant = true
	_run.tile_changed.emit(Vector2i(5, 5))
	_run.renovation_stage = 4
	_run.buildings_changed.emit()
	var posts := {&"skeleton_archer": Vector2i(2, 3), &"skeleton_footman": Vector2i(4, 3), &"ghoul_gatherer": Vector2i(1, 4)}
	for undead_id in posts:
		var undead_type: UndeadData = _run.undead_types[undead_id]
		_run.undead.append(UndeadRecord.new(_run.undead.size() + 100, undead_type, posts[undead_id], undead_type.kin_bones))
	_run.undead_changed.emit()
	_run.souls = 6
	_run.souls_changed.emit(_run.souls)


## Partway into the demo wave: a Bone Wall, a patch of Wither and a raised corpse.
func _demo_spells() -> void:
	for i in 300:
		await get_tree().process_frame
	_run.mana = 999.0
	_cast_spell(&"bone_wall", _nav.tile_to_world(Vector2i(2, 2)))
	if not _director.troops().is_empty():
		_cast_spell(&"wither", _director.troops()[0].position)
	for corpse in _director.corpses().duplicate():
		_cast_spell(&"raise_corpse", corpse.position)
		break
	_aim_spell(&"wither")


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
	await _smoke_obstacles(failures)
	# The Build menu opens even when Ned can't afford anything yet, so the player can plan.
	_select(Vector2i(2, 2))
	if _sum(_run.materials) > 0 or not _hud.is_action_enabled(RunState.Action.BUILD):
		failures.append("the Build button should open with no materials (materials %s)" % _run.materials)
	_select(NO_TILE)
	# Escape: first it clears the selection, then (with nothing left to cancel) opens the pause menu.
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	_select(Vector2i(2, 2))
	_unhandled_input(escape)
	if _selected != NO_TILE or _hud.is_pause_menu_open():
		failures.append("Escape should clear the selection before opening the pause menu")
	_unhandled_input(escape)
	if not _hud.is_pause_menu_open() or not get_tree().paused or not _hud.is_modal_open():
		failures.append("Escape with nothing selected should open the pause menu and pause the game")
	_hud._unhandled_key_input(escape)
	if _hud.is_pause_menu_open() or get_tree().paused:
		failures.append("Escape again should close the pause menu and unpause")
	_toggle_pause()
	_open_pause_menu()
	_hud.resume_requested.emit()
	if not get_tree().paused:
		failures.append("Resume should leave a game paused with P still paused")
	_toggle_pause()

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
	var goods_on_field := 0
	var bone_tile := NO_TILE
	for tile in _run.field.all_tiles():
		for item_id in tile.loot:
			if Items.is_bones(item_id):
				bones_on_field += tile.loot[item_id]
			else:
				goods_on_field += tile.loot[item_id]
		if tile.has_loot() and bone_tile == NO_TILE:
			bone_tile = tile.coords
	if bones_on_field != summary.get("bones", -1):
		failures.append("bones on the field (%d) should match bones dropped (%d)" % [bones_on_field, summary.get("bones", -1)])
	if goods_on_field != summary.get("goods", -1) + summary.get("gold", -1):
		failures.append("goods and gold on the field (%d) should match what was dropped (%d + %d gold)" % [
			goods_on_field, summary.get("goods", -1), summary.get("gold", -1)])
	var troop_goods := _sum(summary.get("killed", {})) * _run.config.troop_goods_drop
	if summary.get("goods", 0) + summary.get("gold", 0) < troop_goods:
		failures.append("every fallen troop should drop %d goods (%d fell, %d goods)" % [
			_run.config.troop_goods_drop, _sum(summary.get("killed", {})), summary.get("goods", 0)])
	print("Smoke wave 1: %s" % summary)

	# Harvesting bones.
	if bone_tile != NO_TILE:
		var loot_there := _run.field.get_tile(bone_tile).loot_total()
		var owned_before := _bones_owned() + _goods_owned()
		_select(bone_tile)
		await _on_action_requested(RunState.Action.HARVEST, &"")
		if _bones_owned() + _goods_owned() - owned_before != loot_there or _run.field.get_tile(bone_tile).has_loot():
			failures.append("harvest should collect all %d bones and goods" % loot_there)

	# Repairing the house with wood bought in town.
	_run.house_hp = 300.0
	_run.house_hp_changed.emit(_run.house_hp, _run.config.house_max_hp)
	_select(_run.field.house_coords)
	var wood_before: int = _run.materials.get(&"wood", 0)
	await _on_action_requested(RunState.Action.REPAIR, &"wood")
	if _run.house_hp != 400.0 or _run.materials.get(&"wood", 0) != wood_before - 2:
		failures.append("repairing the house should use 2 wood for +100 HP (hp %d, wood %d)" % [_run.house_hp, _run.materials.get(&"wood", 0)])

	# --- Necromancy: summon, build a Crypt, hide and re-post, then a wave with undead on the field.
	_run.energy = 30
	_run.souls = 2
	_run.materials[&"human_bones"] = 3
	_run.materials[&"orc_bones"] = _run.materials.get(&"orc_bones", 0) + 2
	_run.materials[&"stone"] = 4
	_run.materials[&"wood"] = _run.materials.get(&"wood", 0) + 2
	_run.inventory_changed.emit()
	var guard_post := Vector2i(1, 3)
	var tiller_post := Vector2i(6, 5)
	var crypt_tile := Vector2i(5, 1)
	_select(guard_post)
	await _on_action_requested(RunState.Action.SUMMON, &"skeleton_footman")
	_select(tiller_post)
	await _on_action_requested(RunState.Action.SUMMON, &"zombie_tiller")
	_select(crypt_tile)
	await _on_action_requested(RunState.Action.BUILD, &"crypt")
	if _run.undead.size() != 2 or _director.undead_units().size() != 2:
		failures.append("two undead should be raised and standing on the field (records %d, bodies %d)" % [_run.undead.size(), _director.undead_units().size()])
	if _run.field.get_tile(crypt_tile).state != TileModel.State.STRUCTURE or not _nav.is_tile_blocked(crypt_tile):
		failures.append("the Crypt should stand and block movement")
	var footman := _run.undead[0] if not _run.undead.is_empty() else null
	if footman != null:
		_run.hide_in_crypt(footman.id)
		if _director.undead_units().size() != 1:
			failures.append("an undead hidden in the Crypt should leave the field")
		_select(guard_post)
		_post_undead(footman.id)
		if _director.undead_units().size() != 2 or footman.in_crypt:
			failures.append("posting a hidden undead should bring it back out")
	var guard_unit: Undead = null
	for unit in _director.undead_units():
		if not unit.record.is_laborer():
			guard_unit = unit

	_ned.position = _nav.tile_to_world(Vector2i(4, 5))
	var plan_pair := _run.next_wave_factions.duplicate()
	_end_season()
	var seen_total := 0.0
	for faction_id in _run.current_wave.get("undead_seen", {}):
		seen_total += _run.current_wave.undead_seen[faction_id]
	if seen_total <= 0.0:
		failures.append("the arriving factions should have seen the Skeleton Footman")
	if _run.mana != _run.config.max_mana:
		failures.append("mana should be full when the wave starts")
	for unit in _director.undead_units():
		if unit.record.is_laborer() and unit.visible:
			failures.append("laborers should shelter in the house during waves")
	var a_faction: FactionData = _run.factions[plan_pair[0]]
	var b_faction: FactionData = _run.factions[plan_pair[1]]
	# A troop dying next to Ned gives him its soul.
	var souls_before := _run.souls
	var doomed := _director.spawn_troop_at(a_faction, b_faction, _ned.position + Vector3(1.0, 0, 0))
	doomed.take_damage(9999.0, null)
	if _run.souls != souls_before + 1:
		failures.append("a troop dying near Ned should give him a soul")
	# Undead kills cost reputation with the victim's faction.
	if guard_unit != null:
		var rep_before := _run.ledger.reputation(b_faction.id, FactionLedger.NED)
		var victim := _director.spawn_troop_at(b_faction, a_faction, guard_unit.position + Vector3(1.0, 0, 0))
		victim.take_damage(9999.0, guard_unit)
		if not is_equal_approx(_run.ledger.reputation(b_faction.id, FactionLedger.NED), rep_before - _run.config.undead_kill_reputation_penalty):
			failures.append("an undead kill should cost reputation with the victim's faction")
	# Fear: troops near the target flee, and it costs mana.
	var scared := _director.spawn_troop_at(a_faction, b_faction, _ned.position + Vector3(-4.0, 0, 0))
	_cast_fear(scared.position)
	# process_frame fires before units update, so wait two frames for the troop to react.
	await get_tree().process_frame
	await get_tree().process_frame
	if scared.state != Troop.State.FLEEING or _run.mana >= _run.config.max_mana:
		failures.append("Fear should make troops flee and spend mana (state %s, alive %s, mana %.1f, phase %d)" % [
			Troop.State.keys()[scared.state], scared.is_alive(), _run.mana, _run.phase])
	# Shout: nearby troops turn on Ned.
	var shouted := _director.spawn_troop_at(b_faction, a_faction, _ned.position + Vector3(3.0, 0, 2.0))
	_shout_cooldown = 0.0
	_shout()
	await get_tree().process_frame
	await get_tree().process_frame
	if shouted.state != Troop.State.FIGHTING:
		failures.append("Shout should make nearby troops turn on Ned (state %s)" % Troop.State.keys()[shouted.state])
	_ned.position = _nav.tile_to_world(Vector2i(0, 6))  # Run for it.
	var necro_summary := await _play_wave(failures)
	print("Smoke wave (undead on the field): %s" % necro_summary)
	if _run.field.get_tile(tiller_post).state != TileModel.State.TILLED:
		failures.append("the Zombie Tiller should till its tile after the wave")
	if _run.control_used() != _director.undead_units().size():
		failures.append("undead bodies should match the roster after the wave")

	# The guard may have fallen in that wave; then the citizen check below finds a new one.
	await _smoke_vertical_slice(failures, guard_unit if is_instance_valid(guard_unit) else null)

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

	# Ned's Almanac: pay crops for pages; they apply to this run at once.
	_run.harvested[&"potato"] = 3
	_run.harvested[&"carrot"] = 1
	_hud.toggle_almanac()
	if not _hud.is_web_open() or _hud.web_mode() != Hud.WebMode.ALMANAC or not _hud.is_modal_open():
		failures.append("L should open the Almanac as a modal window")
	var soil_before := _run.config.tilled_soil_hp
	var ned_max_before := _run.config.ned_max_hp
	var ned_hp_before := _run.ned_hp
	_learn_almanac(&"fleet_foot")
	if &"fleet_foot" in _run.almanac_owned:
		failures.append("a page can't be learned before a neighbouring one")
	_learn_almanac(&"deep_furrows")
	_learn_almanac(&"tough_hide")
	var expected_pages: Array[StringName] = [&"deep_furrows", &"tough_hide"]
	if _run.almanac_owned != expected_pages:
		failures.append("Deep Furrows and Tough Hide should be learned (got %s)" % [_run.almanac_owned])
	if _run.config.tilled_soil_hp != soil_before + 20.0 or _run.harvested[&"potato"] != 0 or _run.harvested[&"carrot"] != 0:
		failures.append("the Almanac should take its crops and toughen new soil")
	if _run.config.ned_max_hp != ned_max_before + 25.0 or not is_equal_approx(_run.ned_hp, ned_hp_before + 25.0):
		failures.append("Tough Hide should raise Ned's max HP and heal him by the same amount")
	_hud.close_web()
	_hud.open_tome(false)
	if _hud.web_mode() != Hud.WebMode.TOME_READ:
		failures.append("K should open the Tome for reading during a run")
	_hud.close_web()

	# Game over: Ned at 0 HP ends the run, banks its Soul Ink and shows the end screen.
	var ink_due := _run.soul_ink_earned()
	_run.damage_ned(9999.0)
	if _run.phase != RunState.Phase.GAME_OVER or not _hud.is_game_over_shown():
		failures.append("Ned dying should end the run and show the game-over screen")
	if GameState.meta.soul_ink != ink_due or GameState.meta.runs_finished != 1 or ink_due <= 0:
		failures.append("the run's Soul Ink (%d) should be banked once (Tome has %d)" % [ink_due, GameState.meta.soul_ink])
	if not FileAccess.file_exists(GameState.save_path):
		failures.append("the Tome should be saved when the run ends")
	_hud.open_tome(true)
	if _hud.web_mode() != Hud.WebMode.TOME_WRITE or _hud.is_game_over_shown():
		failures.append("Open the Tome should replace the game-over screen with the Tome")
	GameState.meta.soul_ink = maxi(GameState.meta.soul_ink, 4)
	_write_tome(&"stubborn_heart")
	if &"stubborn_heart" not in GameState.meta.unlocked:
		failures.append("writing Stubborn Heart in the Tome should work")
	if not failures.is_empty():
		_finish_smoke(failures)
		return
	# Wake Up: the scene reloads for a new life; _smoke_after_reset() picks up from there.
	GameState.debug_carry = {"smoke": "after_reset", "ned_max_hp": ned_max_before, "soil": soil_before}
	_restart()


## Milestone 5 in the real scene: new buildings and a Bone Renovation, then a wave with traps, a
## scarecrow, a Spirit Lantern, every spell, and tradesmen and citizens caught in the middle.
func _smoke_vertical_slice(failures: PackedStringArray, guard_unit: Undead) -> void:
	# Teach this life the Tome's spells and buildings (as if those pages were written).
	for page_id in [&"lantern_of_souls", &"withering_word", &"bone_mason", &"grave_gas"]:
		_run.apply_upgrade(GameState.tome[page_id])
	_run.energy = 100
	_run.souls = 4
	for item_id in [&"wood", &"thatch", &"metal"]:
		_run.materials[item_id] = _run.materials.get(item_id, 0) + 6
	_run.materials[&"orc_bones"] = _run.materials.get(&"orc_bones", 0) + 10
	_run.inventory_changed.emit()
	var builds := {Vector2i(3, 1): &"bone_spike_trap", Vector2i(1, 1): &"scarecrow", Vector2i(0, 6): &"fence",
		Vector2i(0, 1): &"spirit_lantern"}
	for coords: Vector2i in builds:
		_select(coords)
		await _on_action_requested(RunState.Action.BUILD, builds[coords])
		var built := _run.field.get_tile(coords)
		if built.state != TileModel.State.STRUCTURE or built.building.id != builds[coords]:
			failures.append("the %s should stand at %s" % [builds[coords], coords])
	if _nav.is_tile_blocked(Vector2i(3, 1)) or not _nav.is_tile_blocked(Vector2i(0, 6)):
		failures.append("troops walk over a trap, but not through a fence")
	_select(_run.field.house_coords)
	await _on_action_requested(RunState.Action.BUILD, &"bone_beams")
	if _run.renovation_stage != 1 or _field.house_node().get_node_or_null("Renovations") == null:
		failures.append("Bone Beams should go onto the house (stage %d)" % _run.renovation_stage)

	_ned.position = _nav.tile_to_world(Vector2i(6, 6))
	var pair := _run.next_wave_factions.duplicate()
	_end_season()
	if not _hud.is_spell_panel_shown() or _hud.is_action_panel_shown():
		failures.append("the spell bar should replace the action bar during a wave")
	var a_faction: FactionData = _run.factions[pair[0]]
	var b_faction: FactionData = _run.factions[pair[1]]
	# A troop on the trap gets hurt and turns on Ned.
	var trapped := _director.spawn_troop_at(a_faction, b_faction, _nav.tile_to_world(Vector2i(3, 1)))
	trapped.hostile_to_ned = false
	await get_tree().create_timer(0.7).timeout
	if is_instance_valid(trapped) and trapped.is_alive() and (trapped.hp >= trapped.data.max_hp or not trapped.hostile_to_ned):
		failures.append("the spike trap should hurt a troop and provoke it (hp %.0f, hostile %s)" % [trapped.hp, trapped.hostile_to_ned])
	# The Bone Beams' thorns hurt a troop that strikes the house.
	var raider := _director.spawn_troop_at(a_faction, b_faction, _nav.tile_to_world(Vector2i(3, 4)))
	var house_before := _run.house_hp
	_director.hit_tile(raider, _run.field.house_coords)
	if raider.hp != raider.data.max_hp - _run.house_thorns() or _run.house_thorns() <= 0.0 or _run.house_hp >= house_before:
		failures.append("striking a renovated house should cost the troop %d HP (hp %.1f of %.1f)" % [
			roundi(_run.house_thorns()), raider.hp, raider.data.max_hp])
	if not raider.last_hit_by_ned:
		failures.append("a troop hurt by the house's thorns counts as hurt by Ned")
	_run.house_hp = house_before
	_run.house_hp_changed.emit(_run.house_hp, _run.config.house_max_hp)
	# A troop marching past the scarecrow stops to thrash it.
	var passer := _director.spawn_troop_at(a_faction, b_faction, _nav.tile_to_world(Vector2i(1, 2)) + Vector3(1.5, 0, 0))
	passer.hostile_to_ned = false
	var distracted := false
	for i in 40:
		await get_tree().process_frame
		if is_instance_valid(passer) and passer.state == Troop.State.DISTRACTED:
			distracted = true
			break
	if not distracted:
		failures.append("a troop passing the scarecrow should stop to thrash it")
	# The Spirit Lantern takes the soul of a troop that dies near it, far from Ned.
	var souls_before := _run.souls
	var lit := _director.spawn_troop_at(a_faction, b_faction, _nav.tile_to_world(Vector2i(0, 2)))
	lit.take_damage(9999.0, null)
	if _run.souls != souls_before + 1:
		failures.append("the Spirit Lantern should harvest a soul (%d -> %d)" % [souls_before, _run.souls])
	# Raise Corpse: that body gets up and fights for Ned until the wave ends.
	var corpse_at := _nav.tile_to_world(Vector2i(0, 2))
	var roster_before := _run.undead.size()
	_run.mana = _run.config.max_mana
	if not _cast_spell(&"raise_corpse", corpse_at):
		failures.append("Raise Corpse should work on a fresh corpse")
	var temporary := 0
	for unit in _director.undead_units():
		if unit.record.temporary:
			temporary += 1
	if temporary != 1 or _run.undead.size() != roster_before:
		failures.append("Raise Corpse should add one temporary undead, not a roster one (temp %d, roster %d -> %d)" % [
			temporary, roster_before, _run.undead.size()])
	if _cast_spell(&"raise_corpse", Vector3(8, 0, 8)):
		failures.append("Raise Corpse needs a corpse")
	# Bone Wall: the tile blocks movement while it stands.
	var wall_tile := Vector2i(2, 5)
	_run.mana = _run.config.max_mana
	if not _cast_spell(&"bone_wall", _nav.tile_to_world(wall_tile)) or not _nav.is_tile_blocked(wall_tile):
		failures.append("Bone Wall should block its tile")
	# Wither and Corpse Explosion hurt everyone living nearby.
	var withered := _director.spawn_troop_at(b_faction, a_faction, _nav.tile_to_world(Vector2i(5, 5)))
	_run.mana = _run.config.max_mana
	_cast_spell(&"wither", withered.position)
	await get_tree().create_timer(0.7).timeout
	if is_instance_valid(withered) and withered.is_alive() and withered.hp >= withered.data.max_hp:
		failures.append("Wither should hurt troops in it")
	var bomb := _director.spawn_troop_at(b_faction, a_faction, _nav.tile_to_world(Vector2i(4, 6)))
	bomb.take_damage(9999.0, null)
	var victim := _director.spawn_troop_at(a_faction, b_faction, _nav.tile_to_world(Vector2i(4, 6)) + Vector3(1.0, 0, 0))
	_run.mana = _run.config.max_mana
	_cast_spell(&"corpse_explosion", _nav.tile_to_world(Vector2i(4, 6)))
	if is_instance_valid(victim) and victim.is_alive() and victim.hp >= victim.data.max_hp:
		failures.append("Corpse Explosion should hurt troops near the corpse")
	# Civilians: Ned's undead killing a citizen costs a lot; a tradesman dying drops his goods.
	if guard_unit == null or not is_instance_valid(guard_unit) or not guard_unit.is_alive():
		guard_unit = null
		for unit in _director.undead_units():
			if unit.is_alive() and unit.visible:
				guard_unit = unit  # The Risen Corpse will do.
	if guard_unit == null:
		failures.append("there should be an undead on the field to test civilian kills")
	else:
		var bystander := _director.spawn_civilian_at(b_faction, a_faction, Civilian.Kind.CITIZEN, guard_unit.position + Vector3(1, 0, 0))
		var rep_before := _run.ledger.reputation(b_faction.id, FactionLedger.NED)
		bystander.take_damage(9999.0, guard_unit)
		var lost := rep_before - _run.ledger.reputation(b_faction.id, FactionLedger.NED)
		if not is_equal_approx(lost, _run.config.citizen_kill_reputation_penalty):
			failures.append("an undead killing a citizen should cost %d reputation (lost %.1f)" % [_run.config.citizen_kill_reputation_penalty, lost])
	var trader_tile := Vector2i(6, 2)
	var trader := _director.spawn_civilian_at(a_faction, b_faction, Civilian.Kind.TRADESMAN, _nav.tile_to_world(trader_tile))
	var rep_trader := _run.ledger.reputation(a_faction.id, FactionLedger.NED)
	var loot_before := _run.field.get_tile(trader_tile).loot_total()
	trader.take_damage(9999.0, null)
	if _run.field.get_tile(trader_tile).loot_total() < loot_before + trader.data.bone_count + _run.config.tradesman_goods:
		failures.append("a dead tradesman should leave his bones and goods")
	if _run.ledger.reputation(a_faction.id, FactionLedger.NED) != rep_trader:
		failures.append("a tradesman killed by no one in particular isn't Ned's fault")
	_ned.position = _nav.tile_to_world(Vector2i(6, 6))
	var slice_summary := await _play_wave(failures)
	print("Smoke wave (vertical slice): %s" % slice_summary)
	for unit in _director.undead_units():
		if unit.record.temporary:
			failures.append("temporary undead should fall back into bones when the wave ends")
	if _run.field.get_tile(wall_tile).bone_wall or _nav.is_tile_blocked(wall_tile):
		failures.append("the Bone Wall should crumble when the wave ends")
	if _hud.is_spell_panel_shown():
		failures.append("the spell bar should hide between waves")
	if _last_wave_result.get("upkeep", {}).get("paid", 0) + _last_wave_result.get("upkeep", {}).get("dormant", []).size() < 1:
		failures.append("the Spirit Lantern should take its upkeep (or go dormant) at the start of the season")
	# Tidy up for the rest of the test: the trap on the main road provokes every troop that crosses
	# it (they then raid the house), which the later checks don't expect.
	_run.damage_structure(Vector2i(3, 1), 9999.0)
	_run.house_hp = _run.config.house_max_hp
	_run.house_hp_changed.emit(_run.house_hp, _run.config.house_max_hp)


## Boulders and logs (GDD §4.5) through the real controls: Ned walks up beside a log, clears it in
## two goes, harvests the wood, and hacks at a boulder he can only reach diagonally. Then the rest
## are cleared away, because the later steps were laid out on an open field. Energy and wood are
## put back so the steps after this see what they expect.
func _smoke_obstacles(failures: PackedStringArray) -> void:
	var obstacles: Array[Vector2i] = []
	for tile in _run.field.all_tiles():
		if tile.state == TileModel.State.STRUCTURE and tile.building.obstacle:
			obstacles.append(tile.coords)
	if obstacles.size() != 12:
		failures.append("a new field should start with 4 boulders and 8 logs (found %d)" % obstacles.size())
	var energy_before := _run.energy
	var wood_before: int = _run.materials.get(&"wood", 0)
	_run.energy = 100
	var log_at := Vector2i(0, 5)
	var log_tile := _run.field.get_tile(log_at)
	_select(log_at)
	if not _hud.is_action_enabled(RunState.Action.REPAIR) or _hud.action_text(RunState.Action.REPAIR).find("Clear") < 0:
		failures.append("the Repair button should read Clear on a log, and be usable")
	await _on_action_requested(RunState.Action.REPAIR, &"")
	if log_tile.state != TileModel.State.STRUCTURE or log_tile.hp >= log_tile.max_hp:
		failures.append("one Clear should damage the log without breaking it")
	if _nav.distance_to_tile(_ned.position, log_at) > _ned.radius + 0.5:
		failures.append("Ned should walk up beside the log to clear it")
	await _on_action_requested(RunState.Action.REPAIR, &"")
	if log_tile.state != TileModel.State.WILD or log_tile.loot.get(&"wood", 0) != 2:
		failures.append("two Clears should break the log and leave 2 wood")
	if _nav.is_tile_blocked(log_at):
		failures.append("a cleared log should stop blocking its tile")
	await _on_action_requested(RunState.Action.HARVEST, &"")
	if _run.materials.get(&"wood", 0) != wood_before + 2:
		failures.append("harvesting a cleared log should give 2 wood")
	# (6, 6) has logs on both sides: Ned has to reach it from the diagonal tile.
	var boulder := _run.field.get_tile(Vector2i(6, 6))
	_select(boulder.coords)
	await _on_action_requested(RunState.Action.REPAIR, &"")
	if boulder.hp != boulder.max_hp - _run.config.obstacle_clear_damage:
		failures.append("Ned should reach a boulder boxed in by logs from the diagonal and hack at it")
	for coords in obstacles:
		_run.damage_structure(coords, 9999.0)
		_run.field.get_tile(coords).loot.clear()
		_run.tile_changed.emit(coords)
	_run.materials[&"wood"] = wood_before
	_run.energy = energy_before
	_run.energy_changed.emit(_run.energy, _run.max_energy)
	_run.inventory_changed.emit()
	_select(NO_TILE)
	print("Smoke: obstacles cleared")


## The second half of the smoke test, in Ned's second life.
func _smoke_after_reset(carry: Dictionary) -> void:
	var failures: PackedStringArray = []
	await get_tree().process_frame
	print("Smoke: second life started (Tome: %s, %d Soul Ink left)" % [GameState.meta.unlocked, GameState.meta.soul_ink])
	if _run.waves_survived != 0 or _run.season != Seasons.Season.SPRING or _run.year != 1:
		failures.append("a new life should start in the first spring")
	if not _run.almanac_owned.is_empty() or _run.config.tilled_soil_hp != carry.soil:
		failures.append("the Almanac should be forgotten in a new life")
	if _run.config.ned_max_hp != carry.ned_max_hp + 25.0 or _run.ned_hp != _run.config.ned_max_hp:
		failures.append("Stubborn Heart should give Ned +25 max HP in every new life (got %d)" % _run.config.ned_max_hp)
	var base := load(GameState.CONFIG_PATH) as GameConfig
	if base.ned_max_hp != carry.ned_max_hp or base.tilled_soil_hp != carry.soil:
		failures.append("upgrades must never change the shared config file")
	if _hud.is_game_over_shown() or _hud.is_web_open():
		failures.append("the new life should start on the farm, not in a menu")
	# "Let the Tome take me" ends the run and still banks it.
	_hud.open_tome(false)
	_give_up()
	if _run.phase != RunState.Phase.GAME_OVER or not _run.gave_up or GameState.meta.runs_finished != 2:
		failures.append("giving up should end the run and bank it")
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


## Seeds plus non-bone materials: what a harvest of dropped goods adds to.
func _goods_owned() -> int:
	var total := _sum(_run.seeds) + _run.gold
	for item_id in _run.materials:
		if not Items.is_bones(item_id):
			total += _run.materials[item_id]
	return total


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
