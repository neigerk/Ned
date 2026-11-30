class_name Undead
extends FieldUnit
## The body of one of Ned's undead (GDD §10). Between waves it stands at its post. During a wave
## a combat undead attacks any troop that comes within its guard radius, chases it a little way,
## then returns to its post. Laborers shelter in the house during waves.

const RETARGET_INTERVAL := 0.25
## How far past its guard radius an undead will chase before giving up and going home.
const LEASH_FACTOR := 1.6

var record: UndeadRecord
var post_position := Vector3.ZERO

var _target: FieldUnit
var _cooldown := 0.0
var _retarget_timer := 0.0
var _dead := false


func setup(director: WaveDirector, undead_record: UndeadRecord, at: Vector3) -> void:
	_director = director
	record = undead_record
	data = record.data
	hp = record.hp
	post_position = at
	position = at
	body = UnitVisual.new()
	add_child(body)
	var undead_data := record.data
	var styles := {
		UndeadData.Look.SKELETON: UnitVisual.Style.SKELETON,
		UndeadData.Look.ZOMBIE: UnitVisual.Style.ZOMBIE,
		UndeadData.Look.ARCHER: UnitVisual.Style.ARCHER,
		UndeadData.Look.GHOUL: UnitVisual.Style.GHOUL,
	}
	var style: UnitVisual.Style = styles.get(undead_data.look, UnitVisual.Style.SKELETON)
	body.build(style, undead_data.body_color, undead_data.head_color, Color(0.35, 0.22, 0.45), undead_data.body_scale)
	body.set_hp_color(Color(0.6, 0.3, 0.85))
	body.set_hp_ratio(hp / record.max_hp)


func is_alive() -> bool:
	return not _dead


func is_undead() -> bool:
	return true


## True while it's going after a troop (civilians steer clear).
func is_fighting() -> bool:
	return not _dead and _target != null and is_instance_valid(_target) and _target.is_alive()


## Called between waves when the undead is healed or re-posted.
func refresh_from_record(at: Vector3) -> void:
	hp = record.hp
	post_position = at
	body.set_hp_ratio(hp / record.max_hp)


func take_damage(amount: float, attacker: FieldUnit, by_ned := false) -> void:
	if _dead:
		return
	hp -= amount
	record.hp = hp
	_credit_hit(attacker, by_ned)
	body.set_hp_ratio(hp / record.max_hp)
	if hp <= 0.0:
		_dead = true
		_director.undead_died(self)
		body.play_death(queue_free)
		return
	if _target == null and attacker != null and attacker.is_alive():
		_target = attacker
	body.play_flinch()


func _process(delta: float) -> void:
	if _dead:
		return
	if not _director.is_active() or record.is_laborer():
		_go_home(delta)
		return
	_cooldown -= delta
	_retarget_timer -= delta
	if _target != null and (not is_instance_valid(_target) or not _target.is_alive() \
			or _flat(_target.position - post_position).length() > record.data.guard_radius * LEASH_FACTOR):
		_target = null
	if _target == null and _retarget_timer <= 0.0:
		_retarget_timer = RETARGET_INTERVAL
		_target = _director.nearest_troop_for_undead(self)
	if _target == null:
		_go_home(delta)
	else:
		var to_target := _flat(_target.position - position)
		var reach := data.attack_range + radius() + _target.radius()
		if to_target.length() > reach:
			_approach(_target.position, delta)
		else:
			_chase_path.clear()
			_face(to_target, delta)
			if _cooldown <= 0.0:
				_cooldown = data.attack_cooldown
				body.play_attack()
				_director.resolve_hit(self, _target)
	_director.after_undead_move(self)


func _go_home(delta: float) -> void:
	if _flat(post_position - position).length() > 0.3:
		_approach(post_position, delta)
	else:
		body.settle(delta)
