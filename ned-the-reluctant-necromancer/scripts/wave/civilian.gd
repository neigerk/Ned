class_name Civilian
extends FieldUnit
## A non-combatant crossing the field during a wave (GDD §6.3): a tradesman carrying goods to a
## third faction's town, or a citizen on an errand. Walks from its own road to another road and
## runs from any fighting nearby. Nobody targets them on purpose, but stray blows land.
## A tradesman who makes it helps both towns; killing either kind costs Ned dearly if his side did it.

enum Kind { TRADESMAN, CITIZEN }
enum State { WALKING, FLEEING, DEAD, ARRIVED }

const DANGER_CHECK_INTERVAL := 0.3
const FLEE_SECONDS := 1.2

var kind: Kind = Kind.CITIZEN
var faction: FactionData
var destination: FactionData
var state: State = State.WALKING

var _path := PackedVector3Array()
var _needs_route := true
var _danger_timer := 0.0
var _flee_from := Vector3.ZERO
var _flee_time := 0.0


func setup(director: WaveDirector, unit: UnitData, home: FactionData, going_to: FactionData,
		civilian_kind: Kind, lane_offset: float) -> void:
	_director = director
	data = unit
	faction = home
	destination = going_to
	kind = civilian_kind
	home_direction = home.direction
	exit_direction = going_to.direction
	lane = lane_offset
	hp = data.max_hp
	body = UnitVisual.new()
	add_child(body)
	var style := UnitVisual.Style.TRADESMAN if kind == Kind.TRADESMAN else UnitVisual.Style.CITIZEN
	body.build(style, home.color.lerp(Color(0.85, 0.8, 0.7), 0.45), data.head_color, home.color.darkened(0.2), data.body_scale)


func is_alive() -> bool:
	return state != State.DEAD and state != State.ARRIVED


func is_tradesman() -> bool:
	return kind == Kind.TRADESMAN


func take_damage(amount: float, attacker: FieldUnit, by_ned := false) -> void:
	if not is_alive():
		return
	hp -= amount
	_credit_hit(attacker, by_ned)
	body.set_hp_ratio(hp / data.max_hp)
	if hp <= 0.0:
		state = State.DEAD
		_director.civilian_died(self)
		body.play_death(queue_free)
		return
	body.play_flinch()
	if attacker != null and is_instance_valid(attacker):
		_flee(attacker.position)


func replan() -> void:
	super.replan()
	_needs_route = true


## The wave ended with this one still on the field: it hurries the rest of the way unharmed.
func wave_through() -> void:
	if is_alive():
		state = State.ARRIVED
		queue_free()


func _process(delta: float) -> void:
	if not is_alive():
		return
	_tick_slow(delta)
	_danger_timer -= delta
	if _danger_timer <= 0.0:
		_danger_timer = DANGER_CHECK_INTERVAL
		var danger: Variant = _director.nearest_danger(self)
		if danger != null:
			_flee(danger)
	if _flee_time > 0.0:
		_flee_time -= delta
		state = State.FLEEING
		var away := _flat(position - _flee_from)
		_step(away if away.length_squared() > 0.01 else Vector3.BACK, delta, 1.25)
	else:
		state = State.WALKING
		if _needs_route:
			_path = _director.route_to_exit(self)
			_needs_route = false
		_path = _skip_reached_waypoints(_path)
		if _path.is_empty():
			state = State.ARRIVED
			_director.civilian_arrived(self)
			queue_free()
			return
		_step(_flat(_path[0] - position), delta)
	_director.after_move(self, delta)


func _flee(from: Vector3) -> void:
	_flee_from = from
	_flee_time = FLEE_SECONDS
	_needs_route = true
