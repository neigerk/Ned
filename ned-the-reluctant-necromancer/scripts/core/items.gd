class_name Items
extends RefCounted
## Lookup for item definitions (res://data/items/), loaded once on first use.

const ITEMS_DIR := "res://data/items/"

static var _by_id: Dictionary = {}


static func get_item(item_id: StringName) -> ItemData:
	_ensure_loaded()
	return _by_id.get(item_id)


static func display_name(item_id: StringName) -> String:
	var item := get_item(item_id)
	return item.display_name if item != null else String(item_id).capitalize()


static func base_price(item_id: StringName) -> int:
	var item := get_item(item_id)
	return item.base_price if item != null else 0


static func is_bones(item_id: StringName) -> bool:
	var item := get_item(item_id)
	return item != null and item.category == ItemData.Category.BONES


static func all_ids() -> Array:
	_ensure_loaded()
	return _by_id.keys()


static func _ensure_loaded() -> void:
	if not _by_id.is_empty():
		return
	for resource in ResourceDirectory.load_all(ITEMS_DIR):
		if resource is ItemData:
			_by_id[resource.id] = resource
