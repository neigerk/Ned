class_name MetaProgress
extends RefCounted
## What survives Ned's death (GDD §13.2, §14.4): Soul Ink, the Tome pages he's written, and a few
## lifetime statistics. Pure logic; GameState saves it to user:// as JSON.

signal changed

const SAVE_VERSION := 1

var soul_ink: int = 0
## Tome node ids, in the order they were bought.
var unlocked: Array[StringName] = []
var runs_finished: int = 0
var best_waves: int = 0
var total_ink_earned: int = 0


## "" if this Tome node can be written now, otherwise why not.
func check_unlock(node: UpgradeNode) -> String:
	if node == null:
		return "There's no such page."
	if node.id in unlocked:
		return "Already written in the Tome."
	if not node.is_available(unlocked):
		return "Write a neighbouring page first."
	var price: int = node.cost.get(UpgradeNode.SOUL_INK, 0)
	if soul_ink < price:
		return "Needs %d more Soul Ink." % (price - soul_ink)
	return ""


func unlock(node: UpgradeNode) -> String:
	var error := check_unlock(node)
	if error != "":
		return error
	soul_ink -= node.cost.get(UpgradeNode.SOUL_INK, 0)
	unlocked.append(node.id)
	changed.emit()
	return ""


## Banks a finished run: its Soul Ink and its record.
func record_run(ink: int, waves: int) -> void:
	soul_ink += ink
	total_ink_earned += ink
	runs_finished += 1
	best_waves = maxi(best_waves, waves)
	changed.emit()


## A copy of the base config with every Tome page applied: the starting point of a new run.
func build_run_config(base: GameConfig, tome: Dictionary[StringName, UpgradeNode]) -> GameConfig:
	var config := base.duplicate(true) as GameConfig
	for node_id in unlocked:
		if tome.has(node_id):
			tome[node_id].apply_to(config)
	return config


func to_dict() -> Dictionary:
	var ids: Array[String] = []
	for node_id in unlocked:
		ids.append(String(node_id))
	return {"version": SAVE_VERSION, "soul_ink": soul_ink, "unlocked": ids, "runs_finished": runs_finished,
		"best_waves": best_waves, "total_ink_earned": total_ink_earned}


static func from_dict(data: Dictionary) -> MetaProgress:
	var meta := MetaProgress.new()
	meta.soul_ink = int(data.get("soul_ink", 0))
	meta.runs_finished = int(data.get("runs_finished", 0))
	meta.best_waves = int(data.get("best_waves", 0))
	meta.total_ink_earned = int(data.get("total_ink_earned", 0))
	var ids: Variant = data.get("unlocked", [])
	if ids is Array:
		for node_id in ids:
			meta.unlocked.append(StringName(str(node_id)))
	return meta
