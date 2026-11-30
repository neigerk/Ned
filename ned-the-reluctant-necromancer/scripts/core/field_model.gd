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


## The four tiles where the faction roads meet the field (the middle of each edge).
func road_mouths() -> Array[Vector2i]:
	@warning_ignore("integer_division")
	var mid := size / 2
	var mouths: Array[Vector2i] = [Vector2i(mid, 0), Vector2i(size - 1, mid), Vector2i(mid, size - 1), Vector2i(0, mid)]
	return mouths


func is_road_mouth(coords: Vector2i) -> bool:
	return coords in road_mouths()


## True if the armies could still march from every road to every other road with `extra`
## blocked as well. Ned may never wall the roads off from each other: the troops would be stuck.
func roads_stay_connected(extra: Vector2i) -> bool:
	var start := road_mouths()[0]
	if start == extra or get_tile(start).blocks_movement():
		return false
	var seen := {start: true}
	var queue: Array[Vector2i] = [start]
	while not queue.is_empty():
		var current: Vector2i = queue.pop_back()
		for step in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var next: Vector2i = current + step
			if seen.has(next) or not in_bounds(next) or next == extra or get_tile(next).blocks_movement():
				continue
			seen[next] = true
			queue.append(next)
	for mouth in road_mouths():
		if not seen.has(mouth):
			return false
	return true
