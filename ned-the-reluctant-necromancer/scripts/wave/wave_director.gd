class_name WaveDirector
extends Node3D
## Runs a wave (GDD §6): spawns each faction's troops in batches at its road, answers the troops'
## questions (nearest enemy, route to the exit), applies hits and collateral damage to Ned, the
## house and crops, drops bones, and reports when every troop has died or left the field.

signal wave_finished(summary: Dictionary)
## faction display name -> troops still on the field (including ones not yet spawned this batch).
signal troops_changed(alive_by_faction: Dictionary)

var _run: RunState
var _nav: FieldNav
var _ned: Node3D
var _troops: Array[Troop] = []
var _sides: Array[FactionData] = []
var _batches_left := 0
## The side of the house most troops go around this wave (+1 / -1), so the armies actually meet.
var _wave_side := 1
var _active := false
var _summary := {}
var _rng := RandomNumberGenerator.new()


func setup(run: RunState, nav: FieldNav, ned: Node3D) -> void:
	_run = run
	_nav = nav
	_ned = ned


func is_active() -> bool:
	return _active


func troops() -> Array[Troop]:
	return _troops


## Starts a wave between the given factions. Each one marches on the next one's exit
## (with two factions: straight at each other).
func start_wave(faction_ids: Array[StringName]) -> void:
	_sides.clear()
	for faction_id in faction_ids:
		var faction: FactionData = _run.factions.get(faction_id)
		if faction != null and faction.troop != null:
			_sides.append(faction)
	_summary = {"killed": {}, "escaped": {}, "bones": 0, "spawned": 0}
	if _sides.size() < 2:
		push_error("WaveDirector: a wave needs at least two factions with troops, got %s" % [faction_ids])
		wave_finished.emit.call_deferred(_summary)
		return
	_active = true
	_wave_side = 1 if _rng.randf() < 0.5 else -1
	_batches_left = _run.config.wave_batches
	_emit_counts()
	_spawn_batches()


## Stops spawning and ignores further results (used on game over).
func stop() -> void:
	_active = false


func _spawn_batches() -> void:
	for batch in _run.config.wave_batches:
		if batch > 0:
			# process_always = false: the timer stops while the game is paused.
			await get_tree().create_timer(_run.config.wave_batch_interval, false).timeout
		if not _active:
			return
		for i in _sides.size():
			var rival := _sides[(i + 1) % _sides.size()]
			for n in _run.config.wave_batch_size:
				_spawn(_sides[i], rival.direction, n)
		_batches_left -= 1
		_emit_counts()
	_check_finished()


func _spawn(faction: FactionData, rival_direction: Vector2i, index_in_batch: int) -> void:
	var troop := Troop.new()
	var lane := _rng.randf_range(-1.3, 1.3)
	add_child(troop)
	troop.setup(self, faction.troop, faction, rival_direction, lane)
	# Most troops share the wave's side of the house; a few stragglers take the other way.
	troop.detour_side = _wave_side if _rng.randf() < 0.75 else -_wave_side
	# Line the batch up along the road so they don't spawn on top of each other.
	var back := Vector3(faction.direction.x, 0, faction.direction.y) * (index_in_batch * 1.1)
	troop.position = _nav.ingress_point(faction.direction, lane) + back
	troop.rotation.y = atan2(faction.direction.x, faction.direction.y)
	_troops.append(troop)
	_summary.spawned += 1


# --- Questions troops ask --------------------------------------------------

func nearest_enemy(troop: Troop, max_range: float) -> Troop:
	var best: Troop = null
	var best_distance := max_range
	for other in _troops:
		if other.faction == troop.faction or not other.is_alive():
			continue
		var distance := _flat_distance(troop.position, other.position)
		if distance < best_distance:
			best = other
			best_distance = distance
	return best


## Route from the troop's current spot to its exit: across the field, around the house,
## then down the enemy's road.
func route_to_exit(troop: Troop) -> PackedVector3Array:
	var radius := troop.radius()
	var exit_edge := _nav.edge_point(troop.rival_direction, troop.lane)
	var path := PackedVector3Array()
	if _nav.has_line_of_sight(troop.position, exit_edge, radius):
		path.append(exit_edge)
	else:
		# The house is in the way. Both ways around are equally short, and plain A* would send the
		# two armies around opposite sides (missing each other), so go via the chosen side instead.
		var via := _detour_point(troop)
		path = _nav.find_path(troop.position, via, radius)
		path.append_array(_nav.find_path(via, exit_edge, radius))
		if path.is_empty():
			path = _nav.find_path(troop.position, exit_edge, radius)
	path.append(_nav.ingress_point(troop.rival_direction, troop.lane))
	return path


## The open tile beside the house on the troop's chosen side, across its line of march.
func _detour_point(troop: Troop) -> Vector3:
	var house := _nav.tile_to_world(_run.field.house_coords)
	var across := Vector3(absf(troop.rival_direction.y), 0, absf(troop.rival_direction.x))
	# Already clearly on one side (e.g. re-routing after a fight)? Keep to it rather than doubling back.
	var offset := (troop.position - house).dot(across)
	var side := signf(offset) if absf(offset) > FieldNav.TILE_SIZE * 0.5 else float(troop.detour_side)
	return house + across * FieldNav.TILE_SIZE * side


## True if nothing blocks a straight walk from the troop to `point`.
func has_clear_path(troop: Troop, point: Vector3) -> bool:
	return _nav.has_line_of_sight(troop.position, point, troop.radius())


## A route around obstacles to `point`, e.g. an enemy on the far side of the house.
func route_to_point(troop: Troop, point: Vector3) -> PackedVector3Array:
	return _nav.find_path(troop.position, point, troop.radius())


## Spawns a single troop at a given spot. Used by debug tools and tests.
func spawn_troop_at(faction: FactionData, rival_direction: Vector2i, at: Vector3) -> Troop:
	var troop := Troop.new()
	add_child(troop)
	troop.setup(self, faction.troop, faction, rival_direction, 0.0)
	troop.position = at
	_troops.append(troop)
	return troop


## Called by a troop after it moves: stay out of the house, and trample whatever's underfoot.
func after_move(troop: Troop, delta: float) -> void:
	troop.position = _nav.push_out_of_obstacles(troop.position, troop.radius())
	var coords := _nav.world_to_tile(troop.position)
	if _run.field.in_bounds(coords):
		_run.damage_tile(coords, troop.data.trample_dps * delta)


func resolve_hit(attacker: Troop, target: Troop) -> void:
	if not target.is_alive():
		return
	var damage := attacker.data.damage
	var point := target.position
	target.take_damage(damage, attacker)
	# Collateral (GDD §6.4-6.5): the fight churns up the crop underfoot and splashes onto anything close.
	var coords := _nav.world_to_tile(point)
	if _run.field.in_bounds(coords):
		_run.damage_tile(coords, attacker.data.combat_crop_damage)
	var splash := damage * _run.config.collateral_fraction
	if _flat_distance(_ned.position, point) <= _run.config.collateral_radius:
		_run.damage_ned(splash)
	if _nav.distance_to_obstacle(point) <= _run.config.collateral_radius:
		_run.damage_house(splash)


# --- Troops reporting back -------------------------------------------------

func troop_died(troop: Troop) -> void:
	_troops.erase(troop)
	_tally(&"killed", troop)
	var coords := _nav.world_to_tile(troop.position)
	if _run.field.in_bounds(coords) and troop.data.bone_item != &"":
		_run.drop_loot(coords, troop.data.bone_item, troop.data.bone_count)
		_summary.bones += troop.data.bone_count
	_emit_counts()
	_check_finished()


func troop_exited(troop: Troop) -> void:
	_troops.erase(troop)
	_tally(&"escaped", troop)
	_emit_counts()
	_check_finished()


func _tally(kind: StringName, troop: Troop) -> void:
	var counts: Dictionary = _summary[kind]
	counts[troop.faction.display_name] = counts.get(troop.faction.display_name, 0) + 1


func _check_finished() -> void:
	if _active and _batches_left == 0 and _troops.is_empty():
		_active = false
		wave_finished.emit(_summary)


func _emit_counts() -> void:
	var counts := {}
	for faction in _sides:
		counts[faction.display_name] = _batches_left * _run.config.wave_batch_size
	for troop in _troops:
		counts[troop.faction.display_name] = counts.get(troop.faction.display_name, 0) + 1
	troops_changed.emit(counts)


# --- Crowd separation ------------------------------------------------------

func _process(_delta: float) -> void:
	# Push overlapping troops apart so they spread out instead of stacking.
	for i in _troops.size():
		var a := _troops[i]
		for j in range(i + 1, _troops.size()):
			var b := _troops[j]
			var offset := Vector3(b.position.x - a.position.x, 0, b.position.z - a.position.z)
			var distance := offset.length()
			var min_distance := a.radius() + b.radius()
			if distance < min_distance and distance > 0.0001:
				var push := offset / distance * (min_distance - distance) * 0.5
				a.position -= push
				b.position += push
	for troop in _troops:
		troop.position = _nav.push_out_of_obstacles(troop.position, troop.radius())


func _flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()
