class_name FieldModel
extends RefCounted
## The square grid of tiles (GDD §4.1). Row 0 is the north edge (Humans), column 0 the west edge (Dwarves).

var size: int
var house_coords: Vector2i
var _tiles: Array[TileModel] = []


func _init(field_size: int) -> void:
	size = field_size
	@warning_ignore("integer_division")
	var center := field_size / 2
	house_coords = Vector2i(center, center)
	for y in size:
		for x in size:
			_tiles.append(TileModel.new(Vector2i(x, y)))
	get_tile(house_coords).state = TileModel.State.HOUSE


func in_bounds(coords: Vector2i) -> bool:
	return coords.x >= 0 and coords.y >= 0 and coords.x < size and coords.y < size


## Returns null for coordinates outside the field.
func get_tile(coords: Vector2i) -> TileModel:
	if not in_bounds(coords):
		return null
	return _tiles[coords.y * size + coords.x]


func all_tiles() -> Array[TileModel]:
	return _tiles
