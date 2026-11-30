extends Node
## Autoload "GameState". Owns the current run and the Tome (meta progress, GDD §13.2), which is
## saved to user:// and survives both Ned's death and closing the game.
##
## The loop: start_new_run() builds a run from the base config plus every Tome page; when the run
## ends, finish_run() banks its Soul Ink; the player writes Tome pages; then a new run starts.
## Only the Tome is saved, not a run in progress. The main menu starts a new game (wiping the Tome)
## or loads the saved Tome and starts a fresh life with it.

const CONFIG_PATH := "res://data/game_config.tres"
const DEFAULT_SAVE_PATH := "user://tome.json"
## Debug runs (smoke test, demos, screenshots) start from a blank Tome in a throwaway file.
const DEBUG_SAVE_PATH := "user://debug_tome.json"
const MAIN_MENU_SCENE := "res://scenes/main_menu.tscn"
const GAME_SCENE := "res://scenes/main.tscn"

var run: RunState
var meta := MetaProgress.new()
## Every Tome page and every Almanac page that exists (loaded from data/).
var tome: Dictionary[StringName, UpgradeNode] = {}
var almanac: Dictionary[StringName, UpgradeNode] = {}
## Where the Tome is saved. Tests point this somewhere else so they never touch the real save.
var save_path := DEFAULT_SAVE_PATH
## True once the current run's Soul Ink has been banked.
var run_banked := false
## Lets a debug script (the smoke test) carry on after the scene reloads for a new run.
var debug_carry: Dictionary = {}


func _ready() -> void:
	InputActions.register_defaults()
	tome = UpgradeNode.load_all(UpgradeNode.TOME_DIRECTORY)
	almanac = UpgradeNode.load_all(UpgradeNode.ALMANAC_DIRECTORY)
	if OS.get_cmdline_user_args().is_empty():
		load_meta()
	else:
		use_save_file(DEBUG_SAVE_PATH, true)
	start_new_run()


func start_new_run() -> void:
	var base := load(CONFIG_PATH) as GameConfig
	var config := meta.build_run_config(base, tome)
	run = RunState.new(config, CropDatabase.load_all(), FactionData.load_all(), -1,
		UndeadData.load_all(), BuildingData.load_all(), almanac, SpellData.load_all())
	run_banked = false


## True if there's a saved Tome to lose (written after Ned's first death or first Tome page).
func has_save() -> bool:
	return FileAccess.file_exists(save_path)


## Main menu "New Game": throws away the saved Tome and starts the first life over.
func new_game() -> void:
	if has_save():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))
	meta = MetaProgress.new()
	start_new_run()


## Main menu "Load Game": reads the saved Tome and starts a fresh life with its pages.
func load_game() -> void:
	load_meta()
	start_new_run()


## Banks the finished run's Soul Ink in the Tome and saves. Safe to call more than once.
func finish_run() -> int:
	if run_banked or run == null or run.phase != RunState.Phase.GAME_OVER:
		return 0
	var ink := run.soul_ink_earned()
	meta.record_run(ink, run.waves_survived)
	run_banked = true
	save_meta()
	return ink


## Writes a Tome page (between runs). Returns "" on success, otherwise why not.
func unlock_tome(node_id: StringName) -> String:
	var error := meta.unlock(tome.get(node_id))
	if error == "":
		save_meta()
	return error


func load_meta() -> void:
	meta = MetaProgress.new()
	if not FileAccess.file_exists(save_path):
		return
	var file := FileAccess.open(save_path, FileAccess.READ)
	if file == null:
		push_warning("GameState: couldn't open %s" % save_path)
		return
	var data: Variant = JSON.parse_string(file.get_as_text())
	if data is Dictionary:
		meta = MetaProgress.from_dict(data)
	else:
		push_warning("GameState: %s isn't a valid Tome save; starting a fresh Tome." % save_path)


func save_meta() -> void:
	var file := FileAccess.open(save_path, FileAccess.WRITE)
	if file == null:
		push_warning("GameState: couldn't save the Tome to %s" % save_path)
		return
	file.store_string(JSON.stringify(meta.to_dict(), "\t"))


## Switches to another save file (tests and demos), optionally wiping it first.
func use_save_file(path: String, wipe: bool) -> void:
	save_path = path
	if wipe and FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	load_meta()
