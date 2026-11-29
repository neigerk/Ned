class_name WaveDirector
extends Node3D
## Runs a wave (GDD §6): spawns each side's mustered troops in batches at its road, answers the
## troops' questions (who to fight, how to get somewhere), applies hits and collateral damage to
## Ned, the house and crops, drops bones, reports escapes to the faction ledger, and announces when
## every troop has died or left the field.

signal wave_finished(summary: Dictionary)
## faction display name -> troops still to come or on the field.
signal troops_changed(alive_by_faction: Dictionary)

var _run: RunState
var _nav: FieldNav
var _ned: Ned
var _troops: Array[Troop] = []
var _sides: Array[FactionData] = []
## faction id -> troops not yet spawned.
var _to_spawn: Dictionary = {}
## The side of the house most troops go around this wave (+1 / -1), so the armies actually meet.
var _wave_side := 1
var _spawning := false
var _active := false
var _summary := {}
var _rng := RandomNumberGenerator.new()


func setup(run: RunState, nav: FieldNav, ned: Ned) -> void:
	_run = run
	_nav = nav
	_ned = ned


func is_active() -> bool:
	return _active


func troops() -> Array[Troop]:
	return _troops


## Starts the wave planned by RunState.start_wave(): {"factions": [a, b], "troops": {id: count}}.
## Each side marches on the other side's road.
func start_wave(plan: Dictionary) -> void:
	_sides.clear()
	_to_spawn.clear()
	for faction_id in plan.get("factions", []):
		var faction: FactionData = _run.factions.get(faction_id)
		if faction != null and faction.troop != null:
			_sides.append(faction)
			_to_spawn[faction_id] = plan.get("troops", {}).get(faction_id, 0)
	_summary = {"killed": {}, "escaped": {}, "bones": 0, "spawned": 0}
	_active = true
	_wave_side = 1 if _rng.randf() < 0.5 else -1
	_emit_counts()
	if _sides.size() < 2:
		_check_finished.call_deferred()
		return
	_spawn_batches()


## Stops spawning and ignores further results (used when the run ends).
func stop() -> void:
	_active = false


func _spawn_batches() -> void:
	_spawning = true
	var first := true
	while _active and _remaining_to_spawn() > 0:
		if not first:
			# process_always = false: the timer stops while the game is paused.
			await get_tree().create_timer(_run.config.wave_batch_interval, false).timeout
			if not _active:
				break
		first = false
		for i in _sides.size():
			var faction := _sides[i]
			var rival := _sides[(i + 1) % _sides.size()]
			var batch := mini(_run.config.wave_batch_size, _to_spawn[faction.id])
			for n in batch:
				_spawn(faction, rival, n)
			_to_spawn[faction.id] -= batch
		_emit_counts()
	_spawning = false
	_check_finished()


func _remaining_to_spawn() -> int:
	var total := 0
	for faction_id in _to_spawn:
		total += _to_spawn[faction_id]
	return total


func _spawn(faction: FactionData, rival: FactionData, index_in_batch: int) -> void:
	var lane := _rng.randf_range(-1.3, 1.3)
	# Line the batch up along the road so they don't spawn on top of each other.
	var back := Vector3(faction.direction.x, 0, faction.direction.y) * (index_in_batch * 1.1)
	var troop := spawn_troop_at(faction, rival, _nav.ingress_point(faction.direction, lane) + back, lane)
	troop.rotation.y = atan2(faction.direction.x, faction.direction.y)
	# Most troops share the wave's side of the house; a few stragglers take the other way.
	troop.detour_side = _wave_side if _rng.randf() < 0.75 else -_wave_side
	_summary.spawned += 1


## Spawns a single troop of `faction` marching on `rival`. Also used by debug tools and tests.
func spawn_troop_at(faction: FactionData, rival: FactionData, at: Vector3, lane := 0.0) -> Troop:
	var troop := Troop.new()
	add_child(troop)
	troop.setup(self, faction.troop, faction, rival, lane, _run.ledger.is_hostile_to_ned(faction.id))
	troop.position = at
	_troops.append(troop)
	return troop


# --- Questions troops ask --------------------------------------------------

## The nearest thing this troop wants to fight within range: an enemy troop, or Ned if the
## troop's faction is hostile to him (GDD §8.2).
func nearest_target(troop: Troop, max_range: float) -> Node3D:
	var best: Node3D = null
	var best_distance := max_range
	for other in _troops:
		if other.faction == troop.faction or not other.is_alive():
			continue
		var distance := _flat_distance(troop.position, other.position)
		if distance < best_distance:
			best = other
			best_distance = distance
	if troop.hostile_to_ned and _ned_targetable():
		if _flat_distance(troop.position, _ned.position) < best_distance:
			best = _ned
	return best


func is_target_alive(target: Node3D) -> bool:
	if target is Troop:
		return (target as Troop).is_alive()
	return target == _ned and _ned_targetable()


func target_radius(target: Node3D) -> float:
	if target is Troop:
		return (target as Troop).radius()
	return _ned.radius


## Route from the troop's current spot to its exit: across the field, around the house,
## then down the enemy's road.
func route_to_exit(troop: Troop) -> PackedVector3Array:
	var radius := troop.radius()
	var exit_edge := _nav.edge_point(troop.rival_direction, troop.lane)
	var path := PackedVector3Array()
	var start := troop.position
	# Still on its own road? March onto the field first. Neighbouring factions' roads meet at a
	# corner, and cutting straight across the open ground there would take troops off the map.
	if not _nav.is_on_field(start):
		start = _nav.edge_point(troop.faction.direction, troop.lane)
		path.append(start)
	if _nav.has_line_of_sight(start, exit_edge, radius):
		path.append(exit_edge)
	else:
		# The house is in the way. Both ways around are equally short, and plain A* would send the
		# two armies around opposite sides (missing each other), so go via the chosen side instead.
		var via := _detour_point(troop)
		var around := _nav.find_path(start, via, radius)
		around.append_array(_nav.find_path(via, exit_edge, radius))
		if around.is_empty():
			around = _nav.find_path(start, exit_edge, radius)
		path.append_array(around)
	path.append(_nav.ingress_point(troop.rival_direction, troop.lane))
	return path


## True if nothing blocks a straight walk from the troop to `point`.
func has_clear_path(troop: Troop, point: Vector3) -> bool:
	return _nav.has_line_of_sight(troop.position, point, troop.radius())


## A route around obstacles to `point`, e.g. an enemy on the far side of the house.
func route_to_point(troop: Troop, point: Vector3) -> PackedVector3Array:
	return _nav.find_path(troop.position, point, troop.radius())


## The spot on the house's edge closest to the troop: where a raider stands to attack it.
func house_contact_point(troop: Troop) -> Vector3:
	var house := _nav.tile_to_world(_run.field.house_coords)
	var reach := FieldNav.TILE_SIZE / 2.0 + troop.radius()
	return Vector3(clampf(troop.position.x, house.x - reach, house.x + reach), 0.0,
		clampf(troop.position.z, house.z - reach, house.z + reach))


func route_to_house(troop: Troop) -> PackedVector3Array:
	return _nav.find_path(troop.position, house_contact_point(troop), troop.radius())


func is_touching_house(troop: Troop) -> bool:
	return _nav.distance_to_obstacle(troop.position) <= troop.radius() + troop.data.attack_range


func raid_seconds() -> float:
	return _run.config.hostile_raid_seconds


func house_position() -> Vector3:
	return _nav.tile_to_world(_run.field.house_coords)


## The open tile beside the house on the troop's chosen side, across its line of march.
func _detour_point(troop: Troop) -> Vector3:
	var house := house_position()
	var across := Vector3(absf(troop.rival_direction.y), 0, absf(troop.rival_direction.x))
	# Already clearly on one side (e.g. re-routing after a fight)? Keep to it rather than doubling back.
	var offset := (troop.position - house).dot(across)
	var side := signf(offset) if absf(offset) > FieldNav.TILE_SIZE * 0.5 else float(troop.detour_side)
	return house + across * FieldNav.TILE_SIZE * side


## Called by a troop after it moves: stay out of the house, and trample whatever's underfoot.
func after_move(troop: Troop, delta: float) -> void:
	troop.position = _nav.constrain_to_walkable_area(_nav.push_out_of_obstacles(troop.position, troop.radius()))
	var coords := _nav.world_to_tile(troop.position)
	if _run.field.in_bounds(coords):
		_run.damage_tile(coords, troop.data.trample_dps * delta)


# --- Damage ----------------------------------------------------------------

func resolve_hit(attacker: Troop, target: Node3D) -> void:
	if not is_target_alive(target):
		return
	var damage := attacker.data.damage
	var point := target.position
	if target is Troop:
		(target as Troop).take_damage(damage, attacker)
	elif target == _ned:
		_run.damage_ned(damage)  # A hostile troop hitting Ned on purpose (GDD §8.2).
	# Collateral (GDD §6.4-6.5): the fight churns up the ground underfoot and splashes onto anything close.
	var coords := _nav.world_to_tile(point)
	if _run.field.in_bounds(coords):
		_run.damage_tile(coords, attacker.data.combat_crop_damage)
	var splash := damage * _run.config.collateral_fraction
	if target != _ned and _flat_distance(_ned.position, point) <= _run.config.collateral_radius:
		_run.damage_ned(splash)
	if _nav.distance_to_obstacle(point) <= _run.config.collateral_radius:
		_run.damage_house(splash)


## A hostile raider strikes the house directly (GDD §8.2).
func hit_house(attacker: Troop) -> void:
	_run.damage_house(attacker.data.damage)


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
	if _active:
		_run.troop_escaped(troop.faction.id, troop.rival_faction.id, troop.data.strength_cost)
	_emit_counts()
	_check_finished()


func _tally(kind: StringName, troop: Troop) -> void:
	var counts: Dictionary = _summary[kind]
	counts[troop.faction.display_name] = counts.get(troop.faction.display_name, 0) + 1


func _check_finished() -> void:
	if _active and not _spawning and _remaining_to_spawn() == 0 and _troops.is_empty():
		_active = false
		wave_finished.emit(_summary)


func _emit_counts() -> void:
	var counts := {}
	for faction in _sides:
		counts[faction.display_name] = _to_spawn.get(faction.id, 0)
	for troop in _troops:
		counts[troop.faction.display_name] = counts.get(troop.faction.display_name, 0) + 1
	troops_changed.emit(counts)


func _ned_targetable() -> bool:
	return _run.phase == RunState.Phase.WAVE and _run.ned_hp > 0.0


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
		troop.position = _nav.constrain_to_walkable_area(_nav.push_out_of_obstacles(troop.position, troop.radius()))


func _flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()
