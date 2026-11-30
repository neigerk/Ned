class_name FieldUnit
extends Node3D
## Anything that moves on the field during a wave: faction troops, tradesmen and citizens, and Ned's
## undead. Holds the shared stats, body and movement helpers; subclasses decide what to do with them.

## A waypoint counts as reached within this distance. Units in a crowd shove each other around
## and may never land exactly on a point, so demanding precision can leave a squad stuck forever.
const WAYPOINT_TOLERANCE := 0.75
## How often a unit re-plans its route to a target it can't walk straight to.
const CHASE_REPLAN_INTERVAL := 0.5

var data: UnitData
var hp: float
## Whoever hit this unit last (for kill credit: GDD §8.3 undead kills cost reputation).
var last_attacker: FieldUnit
## True if the last hit came from Ned's side: his undead, his spells or his traps.
var last_hit_by_ned := false
var body: UnitVisual
## Units crossing the field between two roads (troops, tradesmen, citizens): where they came
## from and where they're headed, their sideways offset across the road, and which way around
## the house they prefer (+1 / -1, see WaveDirector).
var home_direction := Vector2i.ZERO
var exit_direction := Vector2i.ZERO
var lane := 0.0
var detour_side: int = 1
## Seconds left on the current trap's next tick (see WaveDirector.after_move).
var trap_time := 0.0

var _director: WaveDirector
var _chase_path := PackedVector3Array()
var _chase_timer := 0.0
var _slow_factor := 1.0
var _slow_time := 0.0


func is_alive() -> bool:
	return false


func is_undead() -> bool:
	return false


func radius() -> float:
	return data.radius * data.body_scale


## `by_ned` marks damage from Ned's spells or traps (hits from his undead count automatically).
func take_damage(_amount: float, _attacker: FieldUnit, _by_ned := false) -> void:
	pass


## Slowed (Wither) for a little while.
func slow(factor: float, seconds: float) -> void:
	_slow_factor = minf(factor, _slow_factor) if _slow_time > 0.0 else factor
	_slow_time = maxf(_slow_time, seconds)


## The field's obstacles changed (a wall rose or a building fell): plan routes again.
func replan() -> void:
	_chase_path.clear()


func _credit_hit(attacker: FieldUnit, by_ned: bool) -> void:
	last_attacker = attacker
	last_hit_by_ned = by_ned or (attacker != null and is_instance_valid(attacker) and attacker.is_undead())


func _tick_slow(delta: float) -> void:
	if _slow_time > 0.0:
		_slow_time -= delta
		if _slow_time <= 0.0:
			_slow_factor = 1.0


## Moves toward `target` (which may be a moving enemy): straight when the way is clear,
## otherwise along a route around obstacles, re-planned every so often.
func _approach(target: Vector3, delta: float) -> void:
	var to_target := _flat(target - position)
	if _director.has_clear_path(self, target):
		_chase_path.clear()
		_step(to_target, delta)
		return
	_chase_timer -= delta
	if _chase_path.is_empty() or _chase_timer <= 0.0:
		_chase_timer = CHASE_REPLAN_INTERVAL
		_chase_path = _director.route_to_point(self, target)
	_chase_path = _skip_reached_waypoints(_chase_path)
	if _chase_path.is_empty():
		_step(to_target, delta)  # No route (shouldn't happen); push on and let the wall slide us.
		return
	_step(_flat(_chase_path[0] - position), delta)


## Drops waypoints the unit is close enough to, or no longer needs because the next one is
## already in plain sight (e.g. the corner of the house it has just rounded). Returns the rest.
func _skip_reached_waypoints(path: PackedVector3Array) -> PackedVector3Array:
	while not path.is_empty():
		var close_enough := _flat(path[0] - position).length() <= WAYPOINT_TOLERANCE
		var next_visible := path.size() > 1 and _director.has_clear_path(self, path[1])
		if not close_enough and not next_visible:
			break
		path.remove_at(0)
	return path


func _step(direction: Vector3, delta: float, speed_factor := 1.0) -> void:
	if direction.length_squared() < 0.0001:
		return
	position += direction.normalized() * data.move_speed * speed_factor * _slow_factor * delta
	_face(direction, delta)
	body.bob(delta)


func _face(direction: Vector3, delta: float) -> void:
	if direction.length_squared() > 0.0001:
		rotation.y = lerp_angle(rotation.y, atan2(-direction.x, -direction.z), 10.0 * delta)


func _flat(vector: Vector3) -> Vector3:
	return Vector3(vector.x, 0.0, vector.z)
