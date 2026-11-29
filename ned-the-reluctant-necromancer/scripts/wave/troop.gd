class_name Troop
extends Node3D
## One soldier during a wave (GDD §6.3). Marches toward the enemy faction's exit by the most direct
## route, fights any enemy that comes within aggression range, and leaves bones where it dies.
## Troops of a faction hostile to Ned (GDD §8.2) also go after Ned and raid his house on the way.
## Shared rules (who to fight, routing, damage, crops) live in WaveDirector; this is the unit itself.

enum State { MARCHING, FIGHTING, RAIDING, DEAD, EXITED }

const RETARGET_INTERVAL := 0.25
## How often a troop re-plans its route to a target it can't walk straight to.
const CHASE_REPLAN_INTERVAL := 0.5
## A waypoint counts as reached within this distance. Troops in a crowd shove each other around
## and may never land exactly on a point, so demanding precision can leave a squad stuck forever.
const WAYPOINT_TOLERANCE := 0.75

var data: UnitData
var faction: FactionData
## The faction this troop is marching against; its exit is at the end of their road.
var rival_faction: FactionData
var rival_direction: Vector2i
## Sideways offset across the road, so a squad doesn't walk in single file.
var lane: float
## Which way around the house this troop prefers when it's in the way: +1 or -1 (see WaveDirector).
var detour_side: int = 1
## Set at spawn from the faction's opinion of Ned.
var hostile_to_ned := false
var hp: float
var state: State = State.MARCHING

var _director: WaveDirector
var _path := PackedVector3Array()
var _needs_route := true
## An enemy Troop, or Ned.
var _target: Node3D
var _chase_path := PackedVector3Array()
var _chase_timer := 0.0
var _raid_path := PackedVector3Array()
var _raid_time := 0.0
var _raid_done := false
var _cooldown := 0.0
var _retarget_timer := 0.0
var _bob_time := 0.0
var _visual: Node3D
var _hp_bar: Node3D
var _hp_fill: MeshInstance3D
var _anim: Tween


func setup(director: WaveDirector, unit: UnitData, faction_data: FactionData, rival: FactionData,
		lane_offset: float, hostile: bool) -> void:
	_director = director
	data = unit
	faction = faction_data
	rival_faction = rival
	rival_direction = rival.direction
	lane = lane_offset
	hostile_to_ned = hostile
	hp = data.max_hp
	_cooldown = randf_range(0.0, data.attack_cooldown)  # Stagger the first swing.
	_build_visual()


func is_alive() -> bool:
	return state == State.MARCHING or state == State.FIGHTING or state == State.RAIDING


func radius() -> float:
	return data.radius * data.body_scale


func take_damage(amount: float, attacker: Troop) -> void:
	if not is_alive():
		return
	hp -= amount
	_hp_bar.visible = true
	_hp_fill.scale.x = maxf(hp / data.max_hp, 0.0)
	if hp <= 0.0:
		_die()
		return
	if not _has_target() and attacker != null and attacker.is_alive():
		_target = attacker  # Hit from behind? Turn and fight.
	_play_flinch()


func debug_description() -> String:
	var target_text := "none"
	if _has_target():
		target_text = "%s at (%.1f, %.1f)" % [_target.name, _target.position.x, _target.position.z]
	return "%s %s at (%.1f, %.1f) hp %.0f, target %s, path %s, chase %s, raid %s" % [
		faction.display_name, State.keys()[state], position.x, position.z, hp, target_text, _path, _chase_path, _raid_path]


func _process(delta: float) -> void:
	if not is_alive():
		return
	_cooldown -= delta
	_retarget_timer -= delta
	if not _has_target() and _retarget_timer <= 0.0:
		_retarget_timer = RETARGET_INTERVAL
		_target = _director.nearest_target(self, data.aggro_range)
	if _has_target():
		state = State.FIGHTING
		_needs_route = true  # The march route is stale after chasing someone.
		_fight(delta)
	else:
		_target = null
		if hostile_to_ned and not _raid_done:
			state = State.RAIDING
			_raid(delta)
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
		_chase(to_target, delta)
		return
	_chase_path.clear()
	_face(to_target, delta)
	if _cooldown <= 0.0:
		_cooldown = data.attack_cooldown
		_play_attack()
		_director.resolve_hit(self, _target)


## Closes in on the target: straight at it when the way is clear, otherwise along a route around
## the house (re-planned every so often, since the target keeps moving).
func _chase(to_target: Vector3, delta: float) -> void:
	if _director.has_clear_path(self, _target.position):
		_chase_path.clear()
		_step(to_target, delta)
		return
	_chase_timer -= delta
	if _chase_path.is_empty() or _chase_timer <= 0.0:
		_chase_timer = CHASE_REPLAN_INTERVAL
		_chase_path = _director.route_to_point(self, _target.position)
	_chase_path = _skip_reached_waypoints(_chase_path)
	if _chase_path.is_empty():
		_step(to_target, delta)  # No route (shouldn't happen); push on and let the wall slide us.
		return
	_step(_flat(_chase_path[0] - position), delta)


## Hostile troops go and beat on Ned's house for a while before marching on (GDD §8.2).
func _raid(delta: float) -> void:
	if _director.is_touching_house(self):
		_raid_path.clear()
		_face(_flat(_director.house_position() - position), delta)
		_raid_time += delta
		if _cooldown <= 0.0:
			_cooldown = data.attack_cooldown
			_play_attack()
			_director.hit_house(self)
		if _raid_time >= _director.raid_seconds():
			_raid_done = true
			_needs_route = true
		return
	if _raid_path.is_empty():
		_raid_path = _director.route_to_house(self)
	_raid_path = _skip_reached_waypoints(_raid_path)
	var goal := _raid_path[0] if not _raid_path.is_empty() else _director.house_contact_point(self)
	_step(_flat(goal - position), delta)


func _march(delta: float) -> void:
	if _needs_route:
		_path = _director.route_to_exit(self)
		_needs_route = false
	_path = _skip_reached_waypoints(_path)
	if _path.is_empty():
		_leave()  # Reached the exit at the end of the enemy's road.
		return
	_step(_flat(_path[0] - position), delta)


## Drops waypoints the troop is close enough to, or no longer needs because the next one is
## already in plain sight (e.g. the corner of the house it has just rounded). Returns the rest.
func _skip_reached_waypoints(path: PackedVector3Array) -> PackedVector3Array:
	while not path.is_empty():
		var close_enough := _flat(path[0] - position).length() <= WAYPOINT_TOLERANCE
		var next_visible := path.size() > 1 and _director.has_clear_path(self, path[1])
		if not close_enough and not next_visible:
			break
		path.remove_at(0)
	return path


func _step(direction: Vector3, delta: float) -> void:
	if direction.length_squared() < 0.0001:
		return
	position += direction.normalized() * data.move_speed * delta
	_face(direction, delta)
	_bob_time += delta
	_visual.position.y = absf(sin(_bob_time * 11.0)) * 0.07


func _face(direction: Vector3, delta: float) -> void:
	if direction.length_squared() > 0.0001:
		rotation.y = lerp_angle(rotation.y, atan2(-direction.x, -direction.z), 10.0 * delta)


func _die() -> void:
	state = State.DEAD
	_hp_bar.visible = false
	_director.troop_died(self)
	if _anim:
		_anim.kill()
	_anim = create_tween()
	_anim.tween_property(_visual, "rotation:x", PI / 2.0, 0.35).set_ease(Tween.EASE_IN)
	_anim.tween_interval(0.6)
	_anim.tween_property(_visual, "position:y", -0.8, 0.6)
	_anim.tween_callback(queue_free)


func _leave() -> void:
	state = State.EXITED
	_director.troop_exited(self)
	queue_free()


func _play_attack() -> void:
	if _anim and _anim.is_running():
		_anim.kill()
	_visual.position.z = 0.0
	_anim = create_tween()
	_anim.tween_property(_visual, "position:z", -0.35, 0.08)
	_anim.tween_property(_visual, "position:z", 0.0, 0.15)


func _play_flinch() -> void:
	var flinch := create_tween()
	flinch.tween_property(_visual, "scale", Vector3.ONE * data.body_scale * 0.88, 0.05)
	flinch.tween_property(_visual, "scale", Vector3.ONE * data.body_scale, 0.1)


func _flat(vector: Vector3) -> Vector3:
	return Vector3(vector.x, 0.0, vector.z)


# --- Grey-box body ---------------------------------------------------------

func _build_visual() -> void:
	_visual = Node3D.new()
	_visual.scale = Vector3.ONE * data.body_scale
	add_child(_visual)
	var body := CapsuleMesh.new()
	body.radius = 0.26
	body.height = 0.95
	_part(body, Vector3(0, 0.475, 0), faction.color)
	var head := SphereMesh.new()
	head.radius = 0.17
	head.height = 0.34
	_part(head, Vector3(0, 1.08, 0), data.head_color)
	var weapon := BoxMesh.new()
	weapon.size = Vector3(0.06, 0.06, 0.75)
	_part(weapon, Vector3(0.3, 0.6, -0.25), Color(0.55, 0.55, 0.58))
	var shield := BoxMesh.new()
	shield.size = Vector3(0.06, 0.4, 0.32)
	_part(shield, Vector3(-0.3, 0.55, -0.05), faction.color.darkened(0.35))
	if hostile_to_ned:
		# A red plume marks troops that are out for Ned's blood.
		var plume := BoxMesh.new()
		plume.size = Vector3(0.08, 0.22, 0.24)
		_part(plume, Vector3(0, 1.3, 0.02), Color(0.85, 0.1, 0.1))

	# HP bar: two billboard quads, shown once the troop gets hurt.
	_hp_bar = Node3D.new()
	_hp_bar.position.y = 1.65 * data.body_scale
	_hp_bar.visible = false
	add_child(_hp_bar)
	_bar_quad(Color(0.1, 0.08, 0.06), 0)
	_hp_fill = _bar_quad(Color(0.85, 0.2, 0.15), 1)


func _part(mesh: Mesh, at: Vector3, color: Color) -> void:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = at
	instance.material_override = TileView.material(color)
	_visual.add_child(instance)


func _bar_quad(color: Color, priority: int) -> MeshInstance3D:
	var quad := QuadMesh.new()
	quad.size = Vector2(0.8, 0.1)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.billboard_keep_scale = true
	mat.no_depth_test = true
	mat.render_priority = priority
	var instance := MeshInstance3D.new()
	instance.mesh = quad
	instance.material_override = mat
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_hp_bar.add_child(instance)
	return instance
