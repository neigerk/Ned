class_name MainMenu
extends Control
## The title screen: New Game, Load Game, Quit. Only the Tome is saved (GameState), so Load starts a
## fresh life with the saved Tome's pages, and New Game wipes the Tome after a warning.
##
## Debug runs (any command-line user arg) go straight to the game, except these menu flags:
##   --menu            show the menu (with --screenshot=path to capture it)
##   --menu-warning    show the New Game warning over a pretend save
##   --menu-test       click through the menu and print "MENU TEST PASSED" or what went wrong

## The menu test clicks the buttons without actually leaving for the game.
var _stay_for_test := false
## The scene the last button would have gone to (for the menu test).
var _left_for := ""

@onready var _new_button: Button = %NewGameButton
@onready var _load_button: Button = %LoadGameButton
@onready var _quit_button: Button = %QuitButton
@onready var _save_label: Label = %SaveLabel
@onready var _warning: Control = %Warning
@onready var _warning_text: Label = %WarningText
@onready var _confirm_button: Button = %ConfirmNewButton
@onready var _cancel_button: Button = %CancelNewButton


func _ready() -> void:
	Engine.time_scale = 1.0
	get_tree().paused = false
	var args := OS.get_cmdline_user_args()
	var menu_args := Array(args).filter(func(arg: String) -> bool: return arg.begins_with("--menu"))
	if not args.is_empty() and menu_args.is_empty():
		get_tree().change_scene_to_file.call_deferred(GameState.GAME_SCENE)  # Smoke test, demos.
		return
	_new_button.pressed.connect(_on_new_game)
	_load_button.pressed.connect(_load_game)
	_quit_button.pressed.connect(func() -> void: get_tree().quit())
	_confirm_button.pressed.connect(_start_new_game)
	_cancel_button.pressed.connect(func() -> void: _warning.visible = false)
	_warning.visible = false
	refresh()
	_run_debug_args(args)


## Load is only offered when there's a saved Tome; the line under the buttons says what's in it.
func refresh() -> void:
	var saved := GameState.has_save()
	_load_button.disabled = not saved
	_load_button.tooltip_text = "" if saved else "No saved Tome yet. It's written the first time Ned dies or writes a page."
	_save_label.text = save_summary() if saved else "No saved game yet."


func save_summary() -> String:
	var meta := GameState.meta
	return "Saved Tome: %d page%s written · %d Soul Ink · %d li%s lived" % [
		meta.unlocked.size(), "" if meta.unlocked.size() == 1 else "s", meta.soul_ink,
		meta.runs_finished, "fe" if meta.runs_finished == 1 else "ves"]


func is_warning_shown() -> bool:
	return _warning.visible


func _on_new_game() -> void:
	if not GameState.has_save():
		_start_new_game()
		return
	_warning_text.text = ("Starting a new game erases your saved progress for good:\n%s.\n\n"
		+ "Ned will remember nothing. This can't be undone.") % save_summary().trim_prefix("Saved Tome: ")
	_warning.visible = true


func _start_new_game() -> void:
	_warning.visible = false
	GameState.new_game()
	_leave_for(GameState.GAME_SCENE)


func _load_game() -> void:
	if not GameState.has_save():
		return
	GameState.load_game()
	_leave_for(GameState.GAME_SCENE)


func _leave_for(scene: String) -> void:
	_left_for = scene
	if not _stay_for_test:
		get_tree().change_scene_to_file(scene)


func _unhandled_key_input(event: InputEvent) -> void:
	if _warning.visible and event.is_pressed() and event is InputEventKey and (event as InputEventKey).keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		_warning.visible = false


# --- Debug -------------------------------------------------------------------

func _run_debug_args(args: PackedStringArray) -> void:
	for arg in args:
		if arg == "--menu-warning":
			_pretend_save()
			refresh()
			_on_new_game()
		elif arg == "--menu-test":
			_menu_test.call_deferred()
			return
	for arg in args:
		if arg.begins_with("--screenshot="):
			for i in 30:
				await get_tree().process_frame
			get_viewport().get_texture().get_image().save_png(arg.trim_prefix("--screenshot="))
			print("Screenshot saved to ", arg.trim_prefix("--screenshot="))
			get_tree().quit()


## A save with something in it (debug runs use their own throwaway save file).
func _pretend_save() -> void:
	GameState.meta.soul_ink = 12
	GameState.meta.runs_finished = 3
	GameState.meta.unlocked.append(&"stubborn_heart")
	GameState.save_meta()


func _menu_test() -> void:
	_stay_for_test = true
	var failures: PackedStringArray = []
	if GameState.save_path == GameState.DEFAULT_SAVE_PATH:
		failures.append("debug runs must never use the real save")
	if GameState.has_save() or not _load_button.disabled:
		failures.append("with no save, Load Game should be unavailable")
	# No save: New Game starts straight away (checked without leaving the scene).
	_new_button.pressed.emit()
	if _warning.visible or _left_for != GameState.GAME_SCENE:
		failures.append("with no save, New Game should start straight away without a warning")
	_left_for = ""
	_pretend_save()
	refresh()
	if _load_button.disabled or not _save_label.text.contains("12 Soul Ink"):
		failures.append("with a save, Load Game should be offered and the save described (%s)" % _save_label.text)
	_new_button.pressed.emit()
	if not _warning.visible or not _warning_text.text.contains("12 Soul Ink"):
		failures.append("with a save, New Game should warn about losing it")
	_cancel_button.pressed.emit()
	if _warning.visible or not GameState.has_save() or _left_for != "":
		failures.append("Cancel should close the warning and keep the save")
	_new_button.pressed.emit()
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	_unhandled_key_input(escape)
	if _warning.visible:
		failures.append("Escape should close the warning")
	# Load keeps the Tome.
	GameState.meta = MetaProgress.new()
	_load_button.pressed.emit()
	if _left_for != GameState.GAME_SCENE:
		failures.append("Load Game should go to the game")
	if GameState.meta.soul_ink != 12 or not GameState.meta.unlocked.has(&"stubborn_heart"):
		failures.append("Load Game should bring back the saved Tome")
	if GameState.run == null or GameState.run.waves_survived != 0:
		failures.append("Load Game should start a fresh life")
	# Confirming wipes it.
	_new_button.pressed.emit()
	_confirm_button.pressed.emit()
	if GameState.has_save() or GameState.meta.soul_ink != 0 or not GameState.meta.unlocked.is_empty():
		failures.append("a confirmed New Game should erase the saved Tome")
	refresh()
	if not _load_button.disabled:
		failures.append("after a New Game wipes the save, Load Game should be unavailable again")
	if failures.is_empty():
		print("MENU TEST PASSED")
	else:
		print("MENU TEST FAILED: " + "; ".join(failures))
	get_tree().quit(0 if failures.is_empty() else 1)
