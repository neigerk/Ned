extends Node
## Autoload "GameState". Owns the current run. Later milestones add the Tome (meta progress) and saving.

const CONFIG_PATH := "res://data/game_config.tres"

var run: RunState


func _ready() -> void:
	InputActions.register_defaults()
	start_new_run()


func start_new_run() -> void:
	var config := load(CONFIG_PATH) as GameConfig
	run = RunState.new(config, CropDatabase.load_all(), FactionData.load_all())
