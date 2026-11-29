class_name CropDatabase
extends RefCounted
## Loads every CropData resource in res://data/crops/, sorted by planting season then name.

const CROPS_DIR := "res://data/crops/"


static func load_all() -> Array[CropData]:
	var result: Array[CropData] = []
	for resource in ResourceDirectory.load_all(CROPS_DIR):
		if resource is CropData:
			result.append(resource)
		else:
			push_warning("CropDatabase: %s is not a CropData resource." % resource.resource_path)
	result.sort_custom(func(a: CropData, b: CropData) -> bool:
		if a.plant_season != b.plant_season:
			return a.plant_season < b.plant_season
		return a.display_name < b.display_name)
	return result
