class_name Ned
extends Node3D
## Ned on the field. He can be steered directly (WASD / arrow keys) or sent along a path (mouse).
## Walking between waves is free: it costs no energy.
## The grey-box body lives under $Visual so it can be swapped for the Blender model later.

## Emitted when a walk_path() walk ends: reached = true if Ned got there,
## false if the walk was cancelled (stop_walking) or replaced by a new path.
signal path_finished(reached: bool)

@export var walk_speed: float = 7.0
@export var turn_speed: float = 12.0
## Ned's footprint, used to keep him out of the house and inside the field.
@export var radius: float = 0.35

## Set every frame by the controller for direct steering. Ignored while following a path.
var move_direction := Vector3.ZERO
## Optional Callable(point: Vector3, radius: float) -> Vector3 that keeps steered movement on walkable ground.
var position_constraint: Callable

var _path := PackedVector3Array()
var _bob_time := 0.0
var _work_tween: Tween

@onready var _visual: Node3D = $Visual


func is_walking() -> bool:
	return not _path.is_empty()


## Walks through the given points in order, then emits path_finished(true).
## Replacing a walk in progress finishes the old one with path_finished(false).
func walk_path(points: PackedVector3Array) -> void:
	if not _path.is_empty():
		_path.clear()
		path_finished.emit(false)
	_path = points
	if _path.is_empty():
		path_finished.emit.call_deferred(true)


## Cancels the current walk, if any (e.g. the player took over with WASD).
func stop_walking() -> void:
	if _path.is_empty():
		return
	_path.clear()
	path_finished.emit(false)


## A quick hoe-swing animation, played after Ned finishes an action.
func play_work() -> void:
	if _work_tween:
		_work_tween.kill()
	_work_tween = create_tween()
	for i in 2:
		_work_tween.tween_property(_visual, "rotation:x", -0.45, 0.1)
		_work_tween.tween_property(_visual, "rotation:x", 0.0, 0.12)


## A quick squash when Ned takes damage.
func play_hurt() -> void:
	var hurt := create_tween()
	hurt.tween_property(_visual, "scale", Vector3(1.2, 0.8, 1.2), 0.06)
	hurt.tween_property(_visual, "scale", Vector3.ONE, 0.14)


## Ned keels over. Used on game over.
func play_death() -> void:
	stop_walking()
	move_direction = Vector3.ZERO
	set_process(false)
	if _work_tween:
		_work_tween.kill()
	var fall := create_tween()
	fall.tween_property(_visual, "rotation:z", PI / 2.0, 0.5).set_ease(Tween.EASE_IN)
	fall.parallel().tween_property(_visual, "position:y", 0.25, 0.5)


func _process(delta: float) -> void:
	if not _path.is_empty():
		_follow_path(delta)
	elif move_direction != Vector3.ZERO:
		_steer(delta)
	else:
		_visual.position.y = lerpf(_visual.position.y, 0.0, 10.0 * delta)


func _follow_path(delta: float) -> void:
	var target := _path[0]
	var to_target := Vector3(target.x - position.x, 0.0, target.z - position.z)
	var step := walk_speed * delta
	if to_target.length() <= step:
		position = Vector3(target.x, position.y, target.z)
		_path.remove_at(0)
		if _path.is_empty():
			path_finished.emit(true)
		return
	position += to_target.normalized() * step
	_face_and_bob(to_target, delta)


func _steer(delta: float) -> void:
	var direction := move_direction.limit_length(1.0)
	var next := position + direction * walk_speed * delta
	if position_constraint.is_valid():
		next = position_constraint.call(next, radius)
	position = next
	_face_and_bob(direction, delta)


func _face_and_bob(direction: Vector3, delta: float) -> void:
	rotation.y = lerp_angle(rotation.y, atan2(-direction.x, -direction.z), turn_speed * delta)
	_bob_time += delta
	_visual.position.y = absf(sin(_bob_time * 12.0)) * 0.08
