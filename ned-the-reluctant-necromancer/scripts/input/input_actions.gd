class_name InputActions
extends RefCounted
## Registers the game's input actions with default keys. Done in code so the bindings live in one place;
## a key-rebinding menu can change them through InputMap later.

const MOVE_UP := &"move_up"
const MOVE_DOWN := &"move_down"
const MOVE_LEFT := &"move_left"
const MOVE_RIGHT := &"move_right"

const DEFAULTS := {
	MOVE_UP: [KEY_W, KEY_UP],
	MOVE_DOWN: [KEY_S, KEY_DOWN],
	MOVE_LEFT: [KEY_A, KEY_LEFT],
	MOVE_RIGHT: [KEY_D, KEY_RIGHT],
}


static func register_defaults() -> void:
	for action: StringName in DEFAULTS:
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action)
		for key: Key in DEFAULTS[action]:
			var event := InputEventKey.new()
			event.physical_keycode = key
			InputMap.action_add_event(action, event)


## Movement input as a direction on the ground plane (screen-up = north = -Z).
static func move_vector() -> Vector3:
	var input := Input.get_vector(MOVE_LEFT, MOVE_RIGHT, MOVE_UP, MOVE_DOWN)
	return Vector3(input.x, 0.0, input.y)
