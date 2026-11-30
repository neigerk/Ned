class_name WaveDirector
extends Node3D
## Runs the units on the field. During a wave (GDD §6) it spawns each side's mustered troops in
## batches, sends tradesmen and citizens across, answers the units' questions (who to fight, how to
## get somewhere), applies hits and collateral damage to Ned, the house, buildings, crops and
## bystanders, runs Ned's traps, scarecrows, lanterns and spells, drops bones and goods, harvests
## souls, reports escapes, trades and kills, and announces when every troop has died or left.
## It also keeps the bodies of Ned's undead in sync with the run's roster, between waves too.

signal wave_finished(summary: Dictionary)
## faction display name -> troops still to come or on the field.
signal troops_changed(alive_by_faction: Dictionary)

const NO_TILE := Vector2i(-1, -1)
## How often traps and Wither bite (their damage per second is dealt in chunks).
const TICK_SECONDS := 0.5

var _run: RunState
var _nav: FieldNav
var _ned: Ned
var _troops: Array[Troop] = []
var _civilians: Array[Civilian] = []
var _undead: Array[Undead] = []
var _sides: Array[FactionData] = []
## faction id -> troops not yet spawned.
var _to_spawn: Dictionary = {}
## The side of the house most units go around this wave (+1 / -1), so the armies actually meet.
var _wave_side := 1
var _spawning := false
var _active := false
var _summary := {}
var _rng := RandomNumberGenerator.new()
## Bodies from this wave that a spell can still use: [{position, coords, bones, count}].
var _corpses: Array[Dictionary] = []
## Bone Walls standing: coords -> seconds left.
var _walls: Dictionary[Vector2i, float] = {}
## Wither patches: [{position, radius, time, tick, dps, slow, node}].
var _zones: Array[Dictionary] = []
var _next_temporary_id := -1


func setup(run: RunState, nav: FieldNav, ned: Ned) -> void:
	_run = run
	_nav = nav
	_ned = ned
	_run.undead_changed.connect(sync_undead)
	_nav.obstacles_changed.connect(_on_obstacles_changed)
	sync_undead()


func is_active() -> bool:
	return _active


func troops() -> Array[Troop]:
	return _troops


func civilians() -> Array[Civilian]:
	return _civilians


func undead_units() -> Array[Undead]:
	return _undead


func corpses() -> Array[Dictionary]:
	return _corpses


## Starts the wave planned by RunState.start_wave(): {"factions": [a, b], "troops": {id: count},
## "tradesmen": [{home, destination}], "citizens": [{home, destination}]}. Each side marches on the
## other side's road.
func start_wave(plan: Dictionary) -> void:
	_sides.clear()
	_to_spawn.clear()
	_corpses.clear()
	_walls.clear()
	for faction_id in plan.get("factions", []):
		var faction: FactionData = _run.factions.get(faction_id)
		if faction != null and faction.troop != null:
			_sides.append(faction)
			_to_spawn[faction_id] = plan.get("troops", {}).get(faction_id, 0)
	_summary = {"killed": {}, "escaped": {}, "bones": 0, "spawned": 0, "souls": 0, "undead_lost": 0,
		"traded": 0, "civilians_killed": 0, "civilians": 0, "goods": 0, "gold": 0}
	_active = true
	_wave_side = 1 if _rng.randf() < 0.5 else -1
	_update_laborers()
	_emit_counts()
	if _sides.size() < 2:
		_check_finished.call_deferred()
		return
	_schedule_civilians(plan)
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


# --- Tradesmen and citizens (GDD §6.3) ---------------------------------------

## Civilians set off at random moments while the armies are still arriving.
func _schedule_civilians(plan: Dictionary) -> void:
	var batches := ceili(float(_remaining_to_spawn()) / maxf(1.0, _run.config.wave_batch_size * _sides.size()))
	var window := maxf(1.0, (batches - 1) * _run.config.wave_batch_interval * 0.8)
	for entry: Dictionary in plan.get("tradesmen", []):
		_spawn_civilian_later(entry, Civilian.Kind.TRADESMAN, _rng.randf_range(0.5, window))
	for entry: Dictionary in plan.get("citizens", []):
		_spawn_civilian_later(entry, Civilian.Kind.CITIZEN, _rng.randf_range(0.5, window))


func _spawn_civilian_later(entry: Dictionary, kind: Civilian.Kind, delay: float) -> void:
	await get_tree().create_timer(delay, false).timeout
	if not _active:
		return
	var home: FactionData = _run.factions.get(entry.home)
	var destination: FactionData = _run.factions.get(entry.destination)
	if home == null or destination == null:
		return
	var lane := _rng.randf_range(-1.2, 1.2)
	spawn_civilian_at(home, destination, kind, _nav.ingress_point(home.direction, lane), lane)


## Spawns one tradesman or citizen of `home` heading for `destination`'s road. Also used by tests.
func spawn_civilian_at(home: FactionData, destination: FactionData, kind: Civilian.Kind, at: Vector3, lane := 0.0) -> Civilian:
	var unit: UnitData = home.tradesman if kind == Civilian.Kind.TRADESMAN else home.citizen
	if unit == null:
		return null
	var civilian := Civilian.new()
	add_child(civilian)
	civilian.setup(self, unit, home, destination, kind, lane)
	civilian.position = at
	civilian.rotation.y = atan2(home.direction.x, home.direction.y)
	civilian.detour_side = _wave_side
	_civilians.append(civilian)
	_summary["civilians"] = _summary.get("civilians", 0) + 1
	return civilian


## The nearest fight a civilian should run from (a troop swinging at someone, or an undead on the
## attack), or null.
func nearest_danger(civilian: Civilian) -> Variant:
	var radius := _run.config.civilian_flee_radius
	var best: Variant = null
	var best_distance := radius
	for troop in _troops:
		if troop.is_alive() and troop.is_violent():
			var distance := _flat_distance(troop.position, civilian.position)
			if distance < best_distance:
				best = troop.position
				best_distance = distance
	for unit in _undead:
		if unit.visible and unit.is_fighting():
			var distance := _flat_distance(unit.position, civilian.position)
			if distance < best_distance:
				best = unit.position
				best_distance = distance
	return best


func civilian_arrived(civilian: Civilian) -> void:
	_civilians.erase(civilian)
	if _active and civilian.is_tradesman():
		_run.trade_arrived(civilian.faction.id, civilian.destination.id)
		_summary.traded += 1


func civilian_died(civilian: Civilian) -> void:
	_civilians.erase(civilian)
	_summary.civilians_killed += 1
	var coords := _nav.world_to_tile(civilian.position)
	var on_field := _run.field.in_bounds(coords)
	if on_field:
		if civilian.data.bone_item != &"":
			_run.drop_loot(coords, civilian.data.bone_item, civilian.data.bone_count)
			_summary.bones += civilian.data.bone_count
			_add_corpse(civilian)
		if civilian.is_tradesman():
			var goods := _run.tradesman_goods(civilian.faction.id)
			for item_id in goods:
				_run.drop_loot(coords, item_id, goods[item_id])
				_summary.goods += goods[item_id]
	_run.civilian_died(civilian.faction.id, civilian.is_tradesman(), civilian.last_hit_by_ned)
	_harvest_souls(civilian.position, civilian.data.soul_value)


## The armies are gone: anyone still on the field hurries the rest of the way. Tradesmen still
## make their trade.
func _wave_civilians_through() -> void:
	for civilian in _civilians.duplicate():
		if civilian.is_alive() and civilian.is_tradesman():
			_run.trade_arrived(civilian.faction.id, civilian.destination.id)
			_summary.traded += 1
		civilian.wave_through()
	_civilians.clear()


# --- Ned's undead ----------------------------------------------------------

## Makes the bodies on the field match the run's roster: raises bodies for new undead, removes
## ones that were destroyed or hidden in the Crypt, and updates posts. Temporary undead (Raise
## Corpse) aren't on the roster and are left alone.
func sync_undead() -> void:
	var wanted := {}
	for record in _run.undead:
		if not record.in_crypt:
			wanted[record.id] = record
	for unit in _undead.duplicate():
		if not unit.record.temporary and not wanted.has(unit.record.id):
			_undead.erase(unit)
			unit.queue_free()
	var existing := {}
	for unit in _undead:
		existing[unit.record.id] = unit
	var per_tile := {}
	for record_id in wanted:
		var record: UndeadRecord = wanted[record_id]
		var slot: int = per_tile.get(record.post, 0)
		per_tile[record.post] = slot + 1
		var at := _post_position(record.post, slot)
		if existing.has(record_id):
			existing[record_id].refresh_from_record(at)
		else:
			var unit := Undead.new()
			add_child(unit)
			unit.setup(self, record, at)
			_undead.append(unit)
	_update_laborers()


## Several undead on one tile stand side by side rather than on top of each other.
func _post_position(coords: Vector2i, slot: int) -> Vector3:
	var offsets := [Vector3.ZERO, Vector3(0.9, 0, 0.5), Vector3(-0.9, 0, 0.5), Vector3(0, 0, -0.9)]
	return _nav.tile_to_world(coords) + offsets[slot % offsets.size()]


## Laborers shelter in the house during waves (and so aren't on the field to be seen or hit).
func _update_laborers() -> void:
	for unit in _undead:
		if unit.record.is_laborer():
			unit.visible = not _active
			unit.process_mode = Node.PROCESS_MODE_DISABLED if _active else Node.PROCESS_MODE_INHERIT
			if not _active:
				unit.position = unit.post_position


func nearest_troop_for_undead(unit: Undead) -> Troop:
	var best: Troop = null
	var best_distance := INF
	for troop in _troops:
		if not troop.is_alive():
			continue
		if _flat_distance(troop.position, unit.post_position) > unit.record.data.guard_radius:
			continue
		var distance := _flat_distance(troop.position, unit.position)
		if distance < best_distance:
			best = troop
			best_distance = distance
	return best


func undead_died(unit: Undead) -> void:
	_undead.erase(unit)
	var coords := _nav.world_to_tile(unit.position)
	if not _run.field.in_bounds(coords):
		coords = unit.record.post
	if unit.record.temporary:
		_run.drop_loot(coords, unit.record.kin, unit.record.bone_count)  # Back to a pile of bones.
		return
	_summary["undead_lost"] = _summary.get("undead_lost", 0) + 1
	_run.undead_destroyed(unit.record.id, coords)


func after_undead_move(unit: Undead) -> void:
	unit.position = _nav.constrain_to_field(unit.position, unit.radius())


## Raise Corpse: a corpse gets up as a temporary zombie that fights for Ned until the wave ends.
func raise_corpse(corpse: Dictionary) -> Undead:
	var risen: UndeadData = _run.undead_types.get(&"risen_corpse")
	if risen == null:
		return null
	var bones: StringName = corpse.bones
	var taken := _run.take_loot(corpse.coords, bones, corpse.count)
	var record := UndeadRecord.new(_next_temporary_id, risen, corpse.coords, bones, _run.undead_max_hp(risen))
	_next_temporary_id -= 1
	record.temporary = true
	record.bone_count = maxi(taken, 1)
	var unit := Undead.new()
	add_child(unit)
	unit.setup(self, record, _nav.constrain_to_field(corpse.position, 0.4))
	_undead.append(unit)
	return unit


## The wave is over: temporary zombies fall back into bone piles where they stand.
func _collapse_temporary_undead() -> void:
	for unit in _undead.duplicate():
		if unit.record.temporary:
			_undead.erase(unit)
			var coords := _nav.world_to_tile(unit.position)
			_run.drop_loot(coords if _run.field.in_bounds(coords) else unit.record.post, unit.record.kin, unit.record.bone_count)
			unit.queue_free()


# --- Questions units ask -----------------------------------------------------

## The nearest thing this troop wants to fight within range: an enemy troop, or (if it's hostile
## to Ned, GDD §8.2) Ned or one of his undead. Tradesmen and citizens are never targets.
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
	if troop.hostile_to_ned:
		for unit in _undead:
			if unit.is_alive() and unit.visible:
				var distance := _flat_distance(troop.position, unit.position)
				if distance < best_distance:
					best = unit
					best_distance = distance
		if _ned_targetable() and _flat_distance(troop.position, _ned.position) < best_distance:
			best = _ned
	return best


func is_target_alive(target: Node3D) -> bool:
	if target is FieldUnit:
		return (target as FieldUnit).is_alive()
	return target == _ned and _ned_targetable()


func target_radius(target: Node3D) -> float:
	if target is FieldUnit:
		return (target as FieldUnit).radius()
	return _ned.radius


## Route from the unit's current spot to its exit: across the field, around the house, then down
## the road it's heading for. Used by troops, tradesmen and citizens.
func route_to_exit(unit: FieldUnit) -> PackedVector3Array:
	var radius := unit.radius()
	var exit_edge := _nav.edge_point(unit.exit_direction, unit.lane)
	var path := PackedVector3Array()
	var start := unit.position
	# Still on its own road? March onto the field first. Neighbouring factions' roads meet at a
	# corner, and cutting straight across the open ground there would take units off the map.
	if not _nav.is_on_field(start):
		start = _nav.edge_point(unit.home_direction, unit.lane)
		path.append(start)
	if _nav.has_line_of_sight(start, exit_edge, radius):
		path.append(exit_edge)
	else:
		# Something is in the way. Around the house, both ways are equally short, and plain A* would
		# send the two armies around opposite sides (missing each other), so go via the chosen side.
		var via := _detour_point(unit)
		var around := PackedVector3Array()
		if not _nav.is_tile_blocked(_nav.world_to_tile(via)):
			around = _nav.find_path(start, via, radius)
			if not around.is_empty():
				around.append_array(_nav.find_path(via, exit_edge, radius))
		if around.is_empty():
			around = _nav.find_path(start, exit_edge, radius)
		path.append_array(around)
	path.append(_nav.ingress_point(unit.exit_direction, unit.lane))
	return path


## True if nothing blocks a straight walk from the unit to `point`.
func has_clear_path(unit: FieldUnit, point: Vector3) -> bool:
	return _nav.has_line_of_sight(unit.position, point, unit.radius())


## A route around obstacles to `point`, e.g. an enemy on the far side of the house.
func route_to_point(unit: FieldUnit, point: Vector3) -> PackedVector3Array:
	return _nav.find_path(unit.position, point, unit.radius())


func house_coords() -> Vector2i:
	return _run.field.house_coords


func house_position() -> Vector3:
	return _nav.tile_to_world(_run.field.house_coords)


func tile_position(coords: Vector2i) -> Vector3:
	return _nav.tile_to_world(coords)


## The spot on a blocked tile's edge closest to the unit: where it stands to hit it.
func tile_contact_point(unit: FieldUnit, coords: Vector2i) -> Vector3:
	var center := _nav.tile_to_world(coords)
	var reach := FieldNav.TILE_SIZE / 2.0 + unit.radius()
	return Vector3(clampf(unit.position.x, center.x - reach, center.x + reach), 0.0,
		clampf(unit.position.z, center.z - reach, center.z + reach))


func route_to_tile(unit: FieldUnit, coords: Vector2i) -> PackedVector3Array:
	return _nav.find_path(unit.position, tile_contact_point(unit, coords), unit.radius())


func is_touching_tile(unit: FieldUnit, coords: Vector2i) -> bool:
	return _nav.distance_to_tile(unit.position, coords) <= unit.radius() + unit.data.attack_range


## The house, or a building that's still standing.
func is_whackable(coords: Vector2i) -> bool:
	if coords == _run.field.house_coords:
		return true
	var tile := _run.field.get_tile(coords)
	return tile != null and tile.state == TileModel.State.STRUCTURE


func raid_seconds() -> float:
	return _run.config.hostile_raid_seconds


## The nearest active Scarecrow this troop passes close to and hasn't thrashed yet, or NO_TILE.
func decoy_for(troop: Troop, visited: Array[Vector2i]) -> Vector2i:
	var best := NO_TILE
	var best_distance := INF
	for tile in _run.field.all_tiles():
		if not tile.has_active_building() or tile.building.decoy_radius <= 0.0 or tile.coords in visited:
			continue
		var distance := _nav.distance_to_tile(troop.position, tile.coords)
		if distance <= tile.building.decoy_radius and distance < best_distance:
			best = tile.coords
			best_distance = distance
	return best


func decoy_seconds(coords: Vector2i) -> float:
	var tile := _run.field.get_tile(coords)
	return tile.building.decoy_seconds if tile != null and tile.building != null else 0.0


## The open tile beside the house on the unit's chosen side, across its line of march.
func _detour_point(unit: FieldUnit) -> Vector3:
	var house := house_position()
	var across := Vector3(absf(unit.exit_direction.y), 0, absf(unit.exit_direction.x))
	# Already clearly on one side (e.g. re-routing after a fight)? Keep to it rather than doubling back.
	var offset := (unit.position - house).dot(across)
	var side := signf(offset) if absf(offset) > FieldNav.TILE_SIZE * 0.5 else float(unit.detour_side)
	return house + across * FieldNav.TILE_SIZE * side


## Called by troops and civilians after they move: stay out of obstacles and on the map, trample
## crops, and (troops only) step on Ned's traps.
func after_move(unit: FieldUnit, delta: float) -> void:
	unit.position = _nav.constrain_to_walkable_area(_nav.push_out_of_obstacles(unit.position, unit.radius()))
	var coords := _nav.world_to_tile(unit.position)
	if not _run.field.in_bounds(coords):
		return
	_run.damage_tile(coords, unit.data.trample_dps * delta)
	if unit is Troop and _active:
		var tile := _run.field.get_tile(coords)
		if tile.has_active_building() and tile.building.trap_dps > 0.0:
			unit.trap_time += delta
			_run.damage_structure(coords, tile.building.trap_wear_per_second * delta)
			if unit.trap_time >= TICK_SECONDS:
				unit.trap_time -= TICK_SECONDS
				var troop := unit as Troop
				troop.take_damage(tile.building.trap_dps * TICK_SECONDS, null, true)
				if troop.is_alive():
					troop.provoke()


func _on_obstacles_changed() -> void:
	for troop in _troops:
		troop.replan()
	for civilian in _civilians:
		civilian.replan()
	for unit in _undead:
		unit.replan()


# --- Damage ----------------------------------------------------------------

func resolve_hit(attacker: FieldUnit, target: Node3D) -> void:
	if not is_target_alive(target):
		return
	var damage := attacker.data.damage
	var point := target.position
	if attacker.data.ranged:
		_spawn_arrow(attacker.position, point)
	if target is FieldUnit:
		(target as FieldUnit).take_damage(damage, attacker)
	elif target == _ned:
		_run.damage_ned(damage)  # A hostile or shouted-at troop hitting Ned on purpose.
	# Collateral (GDD §6.4-6.5): the fight churns up the ground underfoot and splashes onto anything close.
	var coords := _nav.world_to_tile(point)
	if _run.field.in_bounds(coords):
		_run.damage_tile(coords, attacker.data.combat_crop_damage)
	var radius := _run.config.collateral_radius
	var splash := damage * _run.config.collateral_fraction
	if target != _ned and _flat_distance(_ned.position, point) <= radius:
		_run.damage_ned(splash)
	for civilian in _civilians.duplicate():
		if civilian != target and civilian.is_alive() and _flat_distance(civilian.position, point) <= radius:
			civilian.take_damage(splash, attacker)  # Wrong place, wrong time.
	for blocked in _nav.blocked_tiles().duplicate():
		if _nav.distance_to_tile(point, blocked) > radius:
			continue
		if blocked == _run.field.house_coords:
			_run.damage_house(splash)
		else:
			_run.damage_structure(blocked, splash)


## A troop strikes the house (a hostile raid, GDD §8.2) or a building (a Scarecrow) directly.
func hit_tile(attacker: Troop, coords: Vector2i) -> void:
	if coords == _run.field.house_coords:
		_run.damage_house(attacker.data.damage)
		var thorns := _run.house_thorns()
		if thorns > 0.0 and attacker.is_alive():
			attacker.take_damage(thorns, null, true)  # The bones bite back. Ned's house, Ned's kill (GDD §8.3).
	else:
		_run.damage_structure(coords, attacker.data.damage)


# --- Ned's abilities and spells (GDD §6.6, §10.5) ------------------------------

## Casts one of Ned's spells at `point`. Checks the aim, pays the mana and makes it happen.
## Returns {"error": "" or why not, "count": units affected}.
func cast_spell(spell_id: StringName, point: Vector3) -> Dictionary:
	var spell: SpellData = _run.spells.get(spell_id)
	var error := _run.check_spell(spell_id)
	if error != "":
		return {"error": error, "count": 0}
	var corpse := {}
	var coords := _nav.world_to_tile(point)
	match spell.target:
		SpellData.Target.CORPSE:
			corpse = nearest_corpse(point, spell.radius)
			if corpse.is_empty():
				return {"error": "There's no fresh corpse there. %s needs one." % spell.display_name, "count": 0}
		SpellData.Target.TILE:
			error = _run.check_bone_wall(coords)
			if error != "":
				return {"error": error, "count": 0}
	_run.cast_spell(spell_id)
	var count := 0
	match spell_id:
		&"fear":
			count = apply_fear(point, spell.radius, spell.seconds)
		&"raise_corpse":
			_corpses.erase(corpse)
			count = 1 if raise_corpse(corpse) != null else 0
		&"bone_wall":
			_run.raise_bone_wall(coords)
			_walls[coords] = spell.seconds
			count = 1
		&"wither":
			_add_wither(point, spell)
			count = _units_near(point, spell.radius).size()
		&"corpse_explosion":
			_corpses.erase(corpse)
			count = _explode_corpse(corpse, spell)
		_:
			push_warning("WaveDirector: spell %s has no effect coded" % spell_id)
	return {"error": "", "count": count}


## Fear: troops near `point` flee for a few seconds. Returns how many were affected.
func apply_fear(point: Vector3, radius: float, seconds: float) -> int:
	var count := 0
	for troop in _troops:
		if troop.is_alive() and _flat_distance(troop.position, point) <= radius:
			troop.frighten(point, seconds)
			count += 1
	_spawn_ring(point, radius, Color(0.6, 0.25, 0.9, 0.55))
	return count


## Shout: troops near Ned turn on him for a few seconds. Returns how many took the bait.
func taunt_from_ned() -> int:
	var count := 0
	for troop in _troops:
		if troop.is_alive() and _flat_distance(troop.position, _ned.position) <= _run.config.shout_radius:
			troop.taunt(_ned, _run.config.shout_seconds)
			count += 1
	_spawn_ring(_ned.position, _run.config.shout_radius, Color(1.0, 0.85, 0.3, 0.45))
	return count


## The closest unused corpse from this wave within `radius` of `point`, or {}.
func nearest_corpse(point: Vector3, radius: float) -> Dictionary:
	var best := {}
	var best_distance := radius
	for corpse in _corpses:
		var distance := _flat_distance(corpse.position, point)
		if distance <= best_distance:
			best = corpse
			best_distance = distance
	return best


## Troops and civilians (everyone living, not undead) within `radius` of `point`.
func _units_near(point: Vector3, radius: float) -> Array[FieldUnit]:
	var result: Array[FieldUnit] = []
	for troop in _troops:
		if troop.is_alive() and _flat_distance(troop.position, point) <= radius:
			result.append(troop)
	for civilian in _civilians:
		if civilian.is_alive() and _flat_distance(civilian.position, point) <= radius:
			result.append(civilian)
	return result


func _explode_corpse(corpse: Dictionary, spell: SpellData) -> int:
	_run.take_loot(corpse.coords, corpse.bones, corpse.count)  # Blown to bits.
	var victims := _units_near(corpse.position, spell.radius)
	for unit in victims:
		unit.take_damage(spell.damage, null, true)
	if _run.field.in_bounds(corpse.coords):
		_run.damage_tile(corpse.coords, spell.damage * 0.5)
	_spawn_ring(corpse.position, spell.radius, Color(spell.color, 0.7))
	return victims.size()


func _add_wither(point: Vector3, spell: SpellData) -> void:
	var disc := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = spell.radius
	mesh.bottom_radius = spell.radius
	mesh.height = 0.06
	disc.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(spell.color, 0.45)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	disc.material_override = mat
	disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	disc.position = Vector3(point.x, 0.12, point.z)
	add_child(disc)
	_zones.append({"position": point, "radius": spell.radius, "time": spell.seconds, "tick": 0.0,
		"dps": spell.damage_per_second, "slow": spell.slow_factor, "node": disc})


func _process_zones(delta: float) -> void:
	for zone in _zones.duplicate():
		zone.time -= delta
		zone.tick += delta
		var victims := _units_near(zone.position, zone.radius)
		for unit in victims:
			unit.slow(zone.slow, 0.3)
		if zone.tick >= TICK_SECONDS:
			zone.tick -= TICK_SECONDS
			for unit in victims:
				unit.take_damage(zone.dps * TICK_SECONDS, null, true)
		if zone.time <= 0.0:
			_remove_zone(zone)


func _remove_zone(zone: Dictionary) -> void:
	_zones.erase(zone)
	var node: Node3D = zone.node
	if is_instance_valid(node):
		node.queue_free()


func _process_walls(delta: float) -> void:
	for coords in _walls.keys():
		_walls[coords] -= delta
		if _walls[coords] <= 0.0:
			_walls.erase(coords)
			_run.lower_bone_wall(coords)


# --- Units reporting back ----------------------------------------------------

func troop_died(troop: Troop) -> void:
	_troops.erase(troop)
	_tally(&"killed", troop)
	var coords := _nav.world_to_tile(troop.position)
	if _run.field.in_bounds(coords) and troop.data.bone_item != &"":
		_run.drop_loot(coords, troop.data.bone_item, troop.data.bone_count)
		_summary.bones += troop.data.bone_count
		_add_corpse(troop)
	if _run.field.in_bounds(coords):
		var goods := _run.troop_goods(troop.faction.id)  # A pack of their town's goods (GDD §6.3).
		for item_id in goods:
			_run.drop_loot(coords, item_id, goods[item_id])
			if item_id == RunState.GOLD_LOOT:
				_summary.gold += goods[item_id]
			else:
				_summary.goods += goods[item_id]
	if troop.last_hit_by_ned:
		_run.undead_killed_troop(troop.faction.id)  # Undead, spells and traps all count (GDD §8.3).
	_harvest_souls(troop.position, troop.data.soul_value)
	_emit_counts()
	_check_finished()


func troop_exited(troop: Troop) -> void:
	_troops.erase(troop)
	_tally(&"escaped", troop)
	if _active:
		_run.troop_escaped(troop.faction.id, troop.rival_faction.id, troop.data.strength_cost)
	_emit_counts()
	_check_finished()


func _add_corpse(unit: FieldUnit) -> void:
	var coords := _nav.world_to_tile(unit.position)
	_corpses.append({"position": unit.position, "coords": coords, "bones": unit.data.bone_item,
		"count": unit.data.bone_count})


## Souls of those who die near Ned are his (GDD §10.5); failing that, a Spirit Lantern nearby takes them.
func _harvest_souls(at: Vector3, amount: int) -> void:
	if amount <= 0 or _run.phase != RunState.Phase.WAVE:
		return
	var to := Vector3.INF
	if _ned_targetable() and _flat_distance(at, _ned.position) <= _run.config.soul_harvest_radius:
		to = _ned.position
	else:
		for lantern in _run.soul_lanterns():
			var lantern_at := _nav.tile_to_world(lantern.coords)
			if _flat_distance(at, lantern_at) <= lantern.radius:
				to = lantern_at
				break
	if to == Vector3.INF:
		return
	_run.harvest_soul(amount)
	_summary.souls += amount
	_spawn_soul_wisp(at, to)


func _tally(kind: StringName, troop: Troop) -> void:
	var counts: Dictionary = _summary[kind]
	counts[troop.faction.display_name] = counts.get(troop.faction.display_name, 0) + 1


func _check_finished() -> void:
	if _active and not _spawning and _remaining_to_spawn() == 0 and _troops.is_empty():
		_wave_civilians_through()
		_collapse_temporary_undead()
		for zone in _zones.duplicate():
			_remove_zone(zone)
		_walls.clear()
		_active = false
		_update_laborers()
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


# --- Effects -----------------------------------------------------------------

## A glowing wisp drifts from the body to Ned (or a Spirit Lantern).
func _spawn_soul_wisp(from: Vector3, to: Vector3) -> void:
	var mesh := SphereMesh.new()
	mesh.radius = 0.18
	mesh.height = 0.36
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.75, 0.55, 1.0)
	mat.emission_enabled = true
	mat.emission = Color(0.6, 0.35, 1.0)
	mat.emission_energy_multiplier = 3.0
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var wisp := MeshInstance3D.new()
	wisp.mesh = mesh
	wisp.material_override = mat
	wisp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	wisp.position = from + Vector3(0, 1.0, 0)
	add_child(wisp)
	var tween := wisp.create_tween()
	tween.tween_property(wisp, "position", to + Vector3(0, 1.2, 0), 0.6).set_trans(Tween.TRANS_SINE)
	tween.tween_callback(wisp.queue_free)


## A bone-white arrow streaks from an archer to its target.
func _spawn_arrow(from: Vector3, to: Vector3) -> void:
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.05, 0.05, 0.6)
	var arrow := MeshInstance3D.new()
	arrow.mesh = mesh
	arrow.material_override = TileView.material(Color(0.93, 0.91, 0.84))
	arrow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	arrow.position = from + Vector3(0, 0.9, 0)
	add_child(arrow)
	arrow.look_at_from_position(arrow.position, to + Vector3(0, 0.7, 0), Vector3.UP)
	var tween := arrow.create_tween()
	tween.tween_property(arrow, "position", to + Vector3(0, 0.7, 0), 0.15)
	tween.tween_callback(arrow.queue_free)


## An expanding ring on the ground, for Fear, Shout and explosions.
func _spawn_ring(at: Vector3, radius: float, color: Color) -> void:
	var mesh := TorusMesh.new()
	mesh.inner_radius = 0.92
	mesh.outer_radius = 1.0
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var ring := MeshInstance3D.new()
	ring.mesh = mesh
	ring.material_override = mat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.position = Vector3(at.x, 0.15, at.z)
	ring.scale = Vector3.ONE * 0.3
	add_child(ring)
	var tween := ring.create_tween()
	tween.tween_property(ring, "scale", Vector3(radius, 1.0, radius), 0.35).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(mat, "albedo_color:a", 0.0, 0.6)
	tween.tween_callback(ring.queue_free)


# --- Crowd separation, spells over time and mana -------------------------------

func _process(delta: float) -> void:
	if _active:
		_run.regen_mana(_run.config.mana_regen_per_second * delta)
		_process_zones(delta)
		_process_walls(delta)
	# Push overlapping units apart so they spread out instead of stacking.
	var units: Array[FieldUnit] = []
	for troop in _troops:
		units.append(troop)
	for civilian in _civilians:
		units.append(civilian)
	for unit in _undead:
		if unit.visible:
			units.append(unit)
	for i in units.size():
		var a := units[i]
		for j in range(i + 1, units.size()):
			var b := units[j]
			var offset := Vector3(b.position.x - a.position.x, 0, b.position.z - a.position.z)
			var distance := offset.length()
			var min_distance := a.radius() + b.radius()
			if distance < min_distance and distance > 0.0001:
				var push := offset / distance * (min_distance - distance) * 0.5
				a.position -= push
				b.position += push
	for troop in _troops:
		troop.position = _nav.constrain_to_walkable_area(_nav.push_out_of_obstacles(troop.position, troop.radius()))
	for civilian in _civilians:
		civilian.position = _nav.constrain_to_walkable_area(_nav.push_out_of_obstacles(civilian.position, civilian.radius()))
	for unit in _undead:
		unit.position = _nav.constrain_to_field(unit.position, unit.radius())


func _flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()
