class_name FieldNav
extends RefCounted
## Field geometry and navigation, shared by Ned and the troops:
## tile <-> world conversion, faction road points, A* routes around blocked tiles (smoothed into
## straight lines wherever there's a clear line of sight), and keeping movers out of obstacles.
## Pure math on the FieldModel, no nodes, so it's testable headless.

## World size of one tile. Ned is about 1.4 units tall.
const TILE_SIZE := 4.0
## Length of each faction's road beyond the field edge.
const ROAD_LENGTH := 6.0
## Shrinks obstacles slightly for line-of-sight checks, so a mover pressed against a wall
## (pushed out to exactly the boundary) can still see along it.
const LOS_EPSILON := 0.05

## Something started or stopped blocking movement (a building, a Bone Wall): routes are stale.
signal obstacles_changed

var field: FieldModel
var _astar := AStarGrid2D.new()
var _blocked: Array[Vector2i] = []


func _init(field_model: FieldModel) -> void:
	field = field_model
	_astar.region = Rect2i(0, 0, field.size, field.size)
	_astar.cell_size = Vector2.ONE
	_astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	_astar.update()
	refresh_obstacles()


## Re-reads which tiles block movement (the house and any buildings). Call after building or
## losing a structure; `sync_tile` does it only when needed.
func refresh_obstacles() -> void:
	_blocked.clear()
	for tile in field.all_tiles():
		var blocked := tile.blocks_movement()
		_astar.set_point_solid(tile.coords, blocked)
		if blocked:
			_blocked.append(tile.coords)
	obstacles_changed.emit()


## Call when a tile changes; refreshes obstacles if it started or stopped blocking movement.
func sync_tile(coords: Vector2i) -> void:
	var tile := field.get_tile(coords)
	if tile != null and tile.blocks_movement() != (coords in _blocked):
		refresh_obstacles()


# --- Geometry --------------------------------------------------------------

func half_extent() -> float:
	return field.size * TILE_SIZE / 2.0


func tile_to_world(coords: Vector2i) -> Vector3:
	var half := (field.size - 1) / 2.0
	return Vector3((coords.x - half) * TILE_SIZE, 0.0, (coords.y - half) * TILE_SIZE)


func world_to_tile(point: Vector3) -> Vector2i:
	var half := field.size / 2.0
	return Vector2i(floori(point.x / TILE_SIZE + half), floori(point.z / TILE_SIZE + half))


func is_tile_blocked(coords: Vector2i) -> bool:
	return coords in _blocked


## Far end of a faction's road, where its units enter and enemy units leave.
## `lateral` shifts sideways across the road (the road is one tile wide).
func ingress_point(direction: Vector2i, lateral := 0.0) -> Vector3:
	return _dir3(direction) * (half_extent() + ROAD_LENGTH - 0.5) + _side(direction) * lateral


## Just inside the field edge where a faction's road meets it.
func edge_point(direction: Vector2i, lateral := 0.0) -> Vector3:
	return _dir3(direction) * (half_extent() - 0.6) + _side(direction) * lateral


func is_on_field(point: Vector3) -> bool:
	var half := half_extent()
	return absf(point.x) <= half and absf(point.z) <= half


## True if a unit may stand here: on the field or on one of the four roads (not the open
## ground beyond the field's corners).
func is_walkable_point(point: Vector3, tolerance := 0.05) -> bool:
	var half := half_extent() + tolerance
	if absf(point.x) <= half and absf(point.z) <= half:
		return true
	var road_half_width := TILE_SIZE / 2.0 + tolerance
	var road_end := half_extent() + ROAD_LENGTH + tolerance
	# The roads run along the middle column (north/south) and the middle row (east/west).
	if absf(point.x) <= road_half_width and absf(point.z) <= road_end:
		return true
	return absf(point.z) <= road_half_width and absf(point.x) <= road_end


## Moves a point that has strayed off the walkable area back to the nearest walkable spot.
func constrain_to_walkable_area(point: Vector3) -> Vector3:
	if is_walkable_point(point):
		return point
	var half := half_extent()
	var road_half_width := TILE_SIZE / 2.0
	var road_end := half + ROAD_LENGTH
	var candidates: Array[Vector3] = [
		Vector3(clampf(point.x, -half, half), point.y, clampf(point.z, -half, half)),
		Vector3(clampf(point.x, -road_half_width, road_half_width), point.y, clampf(point.z, -road_end, road_end)),
		Vector3(clampf(point.x, -road_end, road_end), point.y, clampf(point.z, -road_half_width, road_half_width)),
	]
	var best := candidates[0]
	for candidate in candidates:
		if candidate.distance_squared_to(point) < best.distance_squared_to(point):
			best = candidate
	return best


## Distance from a point to the nearest blocked tile's footprint (0 if inside one).
func distance_to_obstacle(point: Vector3) -> float:
	var best := INF
	for coords in _blocked:
		best = minf(best, distance_to_tile(point, coords))
	return best


## Distance from a point to one tile's footprint (0 if inside it).
func distance_to_tile(point: Vector3, coords: Vector2i) -> float:
	var half := TILE_SIZE / 2.0
	var center := tile_to_world(coords)
	var dx := maxf(absf(point.x - center.x) - half, 0.0)
	var dz := maxf(absf(point.z - center.z) - half, 0.0)
	return sqrt(dx * dx + dz * dz)


func blocked_tiles() -> Array[Vector2i]:
	return _blocked


# --- Pathfinding -----------------------------------------------------------

## A walkable route from `from` to `to` (world points), around blocked tiles and smoothed into
## straight segments. Excludes `from` itself, so a mover never backtracks to its own tile center.
## Points outside the field (on the roads) work too. Returns [] if `to` is unreachable.
func find_path(from: Vector3, to: Vector3, radius := 0.4) -> PackedVector3Array:
	var start := _clamp_tile(world_to_tile(from))
	var goal := _clamp_tile(world_to_tile(to))
	if _astar.is_point_solid(goal):
		return PackedVector3Array()
	if _astar.is_point_solid(start):
		start = _nearest_open(start)
	var ids := _astar.get_id_path(start, goal)
	if ids.is_empty():
		return PackedVector3Array()
	var raw: Array[Vector3] = [from]
	for i in range(1, ids.size() - 1):
		raw.append(tile_to_world(ids[i]))
	raw.append(to)
	# String-pulling: from each point, jump to the farthest later point in plain sight.
	var result := PackedVector3Array()
	var i := 0
	while i < raw.size() - 1:
		var j := raw.size() - 1
		while j > i + 1 and not has_line_of_sight(raw[i], raw[j], radius):
			j -= 1
		result.append(raw[j])
		i = j
	return result


## True if a mover of `radius` can travel in a straight line from a to b without touching an
## obstacle or leaving the walkable area (e.g. cutting across the open corner between two roads).
func has_line_of_sight(a: Vector3, b: Vector3, radius := 0.4) -> bool:
	if not _segment_stays_walkable(a, b):
		return false
	var half := TILE_SIZE / 2.0 + radius - LOS_EPSILON
	for coords in _blocked:
		var center := tile_to_world(coords)
		if _segment_hits_square(Vector2(a.x, a.z), Vector2(b.x, b.z), Vector2(center.x, center.z), half):
			return false
	return true


# --- Keeping movers in valid places ---------------------------------------

## Pushes a mover of `radius` out of any blocked tile it overlaps (along the shortest way out).
func push_out_of_obstacles(point: Vector3, radius: float) -> Vector3:
	var result := point
	var block := TILE_SIZE / 2.0 + radius
	for coords in _blocked:
		var center := tile_to_world(coords)
		var dx := result.x - center.x
		var dz := result.z - center.z
		if absf(dx) < block and absf(dz) < block:
			if block - absf(dx) < block - absf(dz):
				result.x = center.x + signf(dx if dx != 0.0 else 1.0) * block
			else:
				result.z = center.z + signf(dz if dz != 0.0 else 1.0) * block
	return result


## Keeps a mover inside the field and out of obstacles. Used for Ned's free movement.
func constrain_to_field(point: Vector3, radius: float) -> Vector3:
	var limit := half_extent() - radius
	var clamped := Vector3(clampf(point.x, -limit, limit), point.y, clampf(point.z, -limit, limit))
	return push_out_of_obstacles(clamped, radius)


# --- Internals -------------------------------------------------------------

## Samples the segment every half unit; the walkable area is a plus shape, so this is plenty.
func _segment_stays_walkable(a: Vector3, b: Vector3) -> bool:
	var steps := maxi(1, ceili(a.distance_to(b) / 0.5))
	for i in steps + 1:
		if not is_walkable_point(a.lerp(b, float(i) / steps)):
			return false
	return true


func _clamp_tile(coords: Vector2i) -> Vector2i:
	return Vector2i(clampi(coords.x, 0, field.size - 1), clampi(coords.y, 0, field.size - 1))


func _nearest_open(coords: Vector2i) -> Vector2i:
	for offset in [Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 0), Vector2i(-1, 0),
			Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]:
		var candidate: Vector2i = coords + offset
		if field.in_bounds(candidate) and not _astar.is_point_solid(candidate):
			return candidate
	return coords


func _dir3(direction: Vector2i) -> Vector3:
	return Vector3(direction.x, 0.0, direction.y)


func _side(direction: Vector2i) -> Vector3:
	return Vector3(direction.y, 0.0, -direction.x)


## Slab test: does segment p0-p1 pass through the axis-aligned square centered at `center`?
static func _segment_hits_square(p0: Vector2, p1: Vector2, center: Vector2, half: float) -> bool:
	var delta := p1 - p0
	var t_min := 0.0
	var t_max := 1.0
	for axis in 2:
		var low := center[axis] - half
		var high := center[axis] + half
		if absf(delta[axis]) < 0.000001:
			if p0[axis] < low or p0[axis] > high:
				return false
			continue
		var t1 := (low - p0[axis]) / delta[axis]
		var t2 := (high - p0[axis]) / delta[axis]
		t_min = maxf(t_min, minf(t1, t2))
		t_max = minf(t_max, maxf(t1, t2))
		if t_min > t_max:
			return false
	return true
