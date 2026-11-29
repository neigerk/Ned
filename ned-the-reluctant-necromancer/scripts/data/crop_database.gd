class_name CropDatabase
extends RefCounted
## Loads every CropData resource in res://data/crops/. Adding a crop = adding a .tres file.

const CROPS_DIR := "res://data/crops/"


static func load_all() -> Array[CropData]:
	var result: Array[CropData] = []
	for file_name in ResourceLoader.list_directory(CROPS_DIR):
		if not file_name.ends_with(".tres"):
			continue
		var crop := load(CROPS_DIR + file_name) as CropData
		if crop == null:
			push_warning("CropDatabase: %s is not a CropData resource." % file_name)
			continue
		result.append(crop)
	result.sort_custom(func(a: CropData, b: CropData) -> bool:
		if a.plant_season != b.plant_season:
			return a.plant_season < b.plant_season
		return a.display_name < b.display_name)
	return result
