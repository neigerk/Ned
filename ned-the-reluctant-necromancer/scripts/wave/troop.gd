class_name Troop
extends FieldUnit
## One soldier during a wave (GDD §6.3). Marches toward the enemy faction's exit by the most direct
## route, fights any enemy that comes within aggression range, and leaves bones where it dies.
## Troops of a faction hostile to Ned (GDD §8.2) also go after Ned, his undead, and his house.
## Neutral troops only fight undead that attack them first. A troop hurt by one of Ned's traps
## turns hostile for the rest of the wave. Marching troops stop to thrash a Scarecrow they pass.

enum State { MARCHING, FIGHTING, RAIDING, FLEEING, DEAD, EXITED, DISTRACTED }

const RETARGET_INTERVAL := 0.25
const NO_TILE := Vector2i(-1, -1)

var faction: FactionData
## The faction this troop is marching against; its exit is at the end of their road.
var rival_faction: FactionData
## Set at spawn from the faction's opinion of Ned (or later, by one of his traps).
var hostile_to_ned := false
var state: State = State.MARCHING

var _path := PackedVector3Array()
var _needs_route := true
## An enemy FieldUnit, or Ned.
var _target: Node3D
## What it's beating on: the house (a hostile raid) or a Scarecrow (a decoy), for a few seconds.
var _whack_tile := NO_TILE
var _whack_path := PackedVector3Array()
var _whack_time := 0.0
var _whack_seconds := 0.0
var _raid_done := false
var _decoys_visited: Array[Vector2i] = []
var _cooldown := 0.0
var _retarget_timer := 0.0
var _flee_from := Vector3.ZERO
var _flee_time := 0.0
var _taunt_time := 0.0


func setup(director: WaveDirector, unit: UnitData, faction_data: FactionData, rival: FactionData,
		lane_offset: float, hostile: bool) -> void:
	_director = director
	data = unit
	faction = faction_data
	rival_faction = rival
	home_direction = faction.direction
	exit_direction = rival.direction
	lane = lane_offset
	hostile_to_ned = hostile
	hp = data.max_hp
	_cooldown = randf_range(0.0, data.attack_cooldown)  # Stagger the first swing.
	body = UnitVisual.new()
	add_child(body)
	body.build(UnitVisual.Style.SOLDIER, faction.color, data.head_color, faction.color.darkened(0.35), data.body_scale, hostile)


func is_alive() -> bool:
	return state != State.DEAD and state != State.EXITED


## True while it's swinging at something (civilians steer clear).
func is_violent() -> bool:
	return state == State.FIGHTING or state == State.RAIDING or state == State.DISTRACTED


func take_damage(amount: float, attacker: FieldUnit, by_ned := false) -> void:
	if not is_alive():
		return
	hp -= amount
	_credit_hit(attacker, by_ned)
	body.set_hp_ratio(hp / data.max_hp)
	if hp <= 0.0:
		_die()
		return
	if not _has_target() and attacker != null and attacker.is_alive() and _flee_time <= 0.0:
		_target = attacker  # Hit from behind? Turn and fight.
	body.play_flinch()


## Hurt by one of Ned's traps (GDD §6.4): this troop treats Ned as hostile for the rest of the wave.
func provoke() -> void:
	if hostile_to_ned:
		return
	hostile_to_ned = true
	body.show_plume()


## Fear (GDD §10.5 spells): run away from `point` for a few seconds without fighting.
func frighten(point: Vector3, seconds: float) -> void:
	if not is_alive():
		return
	_flee_from = point
	_flee_time = seconds
	_target = null
	_chase_path.clear()


## Ned's Shout (GDD §6.6): turn on Ned for a few seconds, whatever the troop thinks of him.
func taunt(ned: Node3D, seconds: float) -> void:
	if not is_alive() or _flee_time > 0.0:
		return
	_target = ned
	_taunt_time = seconds


func replan() -> void:
	super.replan()
	_needs_route = true
	_whack_path.clear()


func debug_description() -> String:
	var target_text := "none"
	if _has_target():
		target_text = "%s at (%.1f, %.1f)" % [_target.name, _target.position.x, _target.position.z]
	return "%s %s at (%.1f, %.1f) hp %.0f, target %s, path %s, chase %s, whack %s %s" % [
		faction.display_name, State.keys()[state], position.x, position.z, hp, target_text, _path, _chase_path,
		_whack_tile, _whack_path]


func _process(delta: float) -> void:
	if not is_alive():
		return
	_tick_slow(delta)
	_cooldown -= delta
	_retarget_timer -= delta
	if _flee_time > 0.0:
		_flee_time -= delta
		state = State.FLEEING
		_needs_route = true
		var away := _flat(position - _flee_from)
		_step(away if away.length_squared() > 0.01 else Vector3.FORWARD, delta, 1.3)
		_director.after_move(self, delta)
		return
	if _taunt_time > 0.0:
		_taunt_time -= delta
		if _taunt_time <= 0.0 and not hostile_to_ned and not (_target is FieldUnit):
			_target = null  # The shout wore off; back to the war.
	var looked_around := false
	if not _has_target() and _retarget_timer <= 0.0:
		_retarget_timer = RETARGET_INTERVAL
		looked_around = true
		_target = _director.nearest_target(self, data.aggro_range)
	if _has_target():
		state = State.FIGHTING
		_needs_route = true  # The march route is stale after chasing someone.
		_fight(delta)
	else:
		_target = null
		if _whack_tile == NO_TILE:
			if hostile_to_ned and not _raid_done:
				_start_whack(_director.house_coords(), _director.raid_seconds())
			elif looked_around:
				var decoy := _director.decoy_for(self, _decoys_visited)
				if decoy != NO_TILE:
					_decoys_visited.append(decoy)
					_start_whack(decoy, _director.decoy_seconds(decoy))
		if _whack_tile != NO_TILE:
			_whack(delta)
		else:
			state = State.MARCHING
			_march(delta)
	if is_alive():
		_director.after_move(self, delta)


func _has_target() -> bool:
	return _target != null and is_instance_valid(_target) and _director.is_target_alive(_target)


func _fight(delta: float) -> void:
	var to_target := _flat(_target.position - position)
	var reach := data.attack_range + radius() + _director.target_radius(_target)
	if to_target.length() > reach:
		_approach(_target.position, delta)
		return
	_chase_path.clear()
	_face(to_target, delta)
	if _cooldown <= 0.0:
		_cooldown = data.attack_cooldown
		body.play_attack()
		_director.resolve_hit(self, _target)


func _start_whack(coords: Vector2i, seconds: float) -> void:
	_whack_tile = coords
	_whack_seconds = seconds
	_whack_time = 0.0
	_whack_path.clear()


## Beats on the house (a hostile raid, GDD §8.2) or a Scarecrow for a while, then marches on.
func _whack(delta: float) -> void:
	var is_house := _whack_tile == _director.house_coords()
	state = State.RAIDING if is_house else State.DISTRACTED
	if not _director.is_whackable(_whack_tile):
		_stop_whacking(is_house)  # The scarecrow was knocked down already.
		return
	if _director.is_touching_tile(self, _whack_tile):
		_whack_path.clear()
		_face(_flat(_director.tile_position(_whack_tile) - position), delta)
		_whack_time += delta
		if _cooldown <= 0.0:
			_cooldown = data.attack_cooldown
			body.play_attack()
			_director.hit_tile(self, _whack_tile)
		if _whack_time >= _whack_seconds:
			_stop_whacking(is_house)
		return
	if _whack_path.is_empty():
		_whack_path = _director.route_to_tile(self, _whack_tile)
	_whack_path = _skip_reached_waypoints(_whack_path)
	var goal := _whack_path[0] if not _whack_path.is_empty() else _director.tile_contact_point(self, _whack_tile)
	_step(_flat(goal - position), delta)


func _stop_whacking(was_house: bool) -> void:
	if was_house:
		_raid_done = true
	_whack_tile = NO_TILE
	_whack_path.clear()
	_needs_route = true


func _march(delta: float) -> void:
	if _needs_route:
		_path = _director.route_to_exit(self)
		_needs_route = false
	_path = _skip_reached_waypoints(_path)
	if _path.is_empty():
		_leave()  # Reached the exit at the end of the enemy's road.
		return
	_step(_flat(_path[0] - position), delta)


func _die() -> void:
	state = State.DEAD
	_director.troop_died(self)
	body.play_death(queue_free)


func _leave() -> void:
	state = State.EXITED
	_director.troop_exited(self)
	queue_free()
