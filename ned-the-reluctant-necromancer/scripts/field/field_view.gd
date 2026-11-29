class_name FieldView
extends Node3D
## Draws the field grid, Ned's house, the four ingress roads, and tile highlights.
## Reads the RunState and redraws on its signals; it never changes game state.

## World size of one tile. Ned is about 1.4 units tall.
const TILE_SIZE := 4.0
const ROAD_LENGTH := 6.0
const HOUSE_SCALE := 2.0

const WILD_COLORS := {
	Seasons.Season.SPRING: Color(0.45, 0.66, 0.32),
	Seasons.Season.SUMMER: Color(0.36, 0.56, 0.2),
	Seasons.Season.FALL: Color(0.62, 0.52, 0.26),
	Seasons.Season.WINTER: Color(0.84, 0.87, 0.9),
}

## Placeholder until factions become data resources (Milestone 2). dir points away from the field.
const INGRESSES := [
	{"name": "HUMANS", "dir": Vector2i(0, -1), "color": Color(0.3, 0.45, 0.9)},
	{"name": "ELVES", "dir": Vector2i(1, 0), "color": Color(0.35, 0.8, 0.45)},
	{"name": "ORCS", "dir": Vector2i(0, 1), "color": Color(0.8, 0.6, 0.2)},
	{"name": "DWARVES", "dir": Vector2i(-1, 0), "color": Color(0.85, 0.3, 0.25)},
]

var _run: RunState
var _tile_views: Dictionary[Vector2i, TileView] = {}
var _outer_material := StandardMaterial3D.new()
var _hover: Node3D
var _selection: Node3D


func setup(run: RunState) -> void:
	_run = run
	_build_ground()
	_build_roads()
	_build_tiles()
	_build_house()
	_hover = _make_frame(Color(1, 1, 1, 0.35), 0.1)
	_selection = _make_frame(Color(1.0, 0.82, 0.25, 1.0), 0.18)
	_hover.visible = false
	_selection.visible = false
	run.tile_changed.connect(_refresh_tile)
	run.season_changed.connect(func(_season: Seasons.Season, _year: int) -> void: _refresh_all())
	_refresh_all()


func tile_to_world(coords: Vector2i) -> Vector3:
	var half := (_run.field.size - 1) / 2.0
	return Vector3((coords.x - half) * TILE_SIZE, 0.0, (coords.y - half) * TILE_SIZE)


func world_to_tile(point: Vector3) -> Vector2i:
	var half := _run.field.size / 2.0
	return Vector2i(floori(point.x / TILE_SIZE + half), floori(point.z / TILE_SIZE + half))


func set_hover(coords: Vector2i) -> void:
	_place_frame(_hover, coords)


func set_selected(coords: Vector2i) -> void:
	_place_frame(_selection, coords)


func _place_frame(frame: Node3D, coords: Vector2i) -> void:
	frame.visible = _run.field.in_bounds(coords)
	if frame.visible:
		frame.position = tile_to_world(coords)


## Keeps a point inside the field and outside the house tile, `radius` away from both.
## Used for Ned's free movement.
func constrain_to_walkable(point: Vector3, radius: float) -> Vector3:
	var limit := _run.field.size * TILE_SIZE / 2.0 - radius
	var result := Vector3(clampf(point.x, -limit, limit), point.y, clampf(point.z, -limit, limit))
	var house := tile_to_world(_run.field.house_coords)
	# Block the whole house tile so Ned never ends up standing "on" it.
	var block := TILE_SIZE / 2.0 + radius
	var dx := result.x - house.x
	var dz := result.z - house.z
	if absf(dx) < block and absf(dz) < block:
		# Push out along whichever axis needs the smaller correction.
		if block - absf(dx) < block - absf(dz):
			result.x = house.x + signf(dx if dx != 0.0 else 1.0) * block
		else:
			result.z = house.z + signf(dz if dz != 0.0 else 1.0) * block
	return result


func _refresh_all() -> void:
	var wild: Color = WILD_COLORS[_run.season]
	_outer_material.albedo_color = wild.darkened(0.3)
	for tile in _run.field.all_tiles():
		_tile_views[tile.coords].refresh(tile, wild)


func _refresh_tile(coords: Vector2i) -> void:
	_tile_views[coords].refresh(_run.field.get_tile(coords), WILD_COLORS[_run.season])


func _build_ground() -> void:
	# Large plane under the field; the gaps between tiles show it as grid lines.
	_outer_material.roughness = 1.0
	var ground := _add_box(self, Vector3(200, 0.2, 200), Vector3(0, -0.3, 0), Color.WHITE)
	ground.material_override = _outer_material


func _build_roads() -> void:
	var half_extent := _run.field.size * TILE_SIZE / 2.0
	var road_color := Color(0.55, 0.45, 0.32)
	for ingress: Dictionary in INGRESSES:
		var dir: Vector2i = ingress.dir
		var dir3 := Vector3(dir.x, 0, dir.y)
		var along_x := dir.x != 0
		var road_size := Vector3(ROAD_LENGTH, 0.2, TILE_SIZE) if along_x else Vector3(TILE_SIZE, 0.2, ROAD_LENGTH)
		_add_box(self, road_size, dir3 * (half_extent + ROAD_LENGTH / 2.0) + Vector3(0, -0.12, 0), road_color)

		# Banner post at the road's far end, off to one side.
		var side := Vector3(dir.y, 0, -dir.x) * (TILE_SIZE / 2.0 + 0.4)
		var post_at := dir3 * (half_extent + ROAD_LENGTH - 1.0) + side
		_add_box(self, Vector3(0.12, 1.8, 0.12), post_at + Vector3(0, 0.9, 0), Color(0.4, 0.3, 0.2))
		_add_box(self, Vector3(0.7, 0.45, 0.05) if not along_x else Vector3(0.05, 0.45, 0.7),
			post_at + Vector3(0, 1.5, 0) + side.normalized() * 0.38, ingress.color)

		var label := Label3D.new()
		label.text = ingress.name
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.font_size = 64
		label.pixel_size = 0.024
		label.outline_size = 14
		label.modulate = (ingress.color as Color).lightened(0.55)
		label.outline_modulate = (ingress.color as Color).darkened(0.65)
		label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		label.position = dir3 * (half_extent + ROAD_LENGTH + 0.6) + Vector3(0, 1.2, 0)
		add_child(label)


func _build_tiles() -> void:
	for tile in _run.field.all_tiles():
		var view := TileView.new(TILE_SIZE)
		view.position = tile_to_world(tile.coords)
		add_child(view)
		_tile_views[tile.coords] = view


func _build_house() -> void:
	# A run-down grey-box farmhouse. Swap for the Blender model later.
	var house := Node3D.new()
	house.position = tile_to_world(_run.field.house_coords)
	house.scale = Vector3.ONE * HOUSE_SCALE
	add_child(house)
	_add_box(house, Vector3(1.5, 1.1, 1.3), Vector3(0, 0.55, 0), Color(0.72, 0.64, 0.5))
	var roof := MeshInstance3D.new()
	var prism := PrismMesh.new()
	prism.size = Vector3(1.55, 0.75, 1.8)
	roof.mesh = prism
	roof.position = Vector3(0, 1.47, 0)
	roof.rotation.y = PI / 2.0
	roof.material_override = TileView.material(Color(0.47, 0.27, 0.2))
	house.add_child(roof)
	_add_box(house, Vector3(0.36, 0.62, 0.04), Vector3(0.3, 0.31, 0.66), Color(0.3, 0.2, 0.12))
	_add_box(house, Vector3(0.34, 0.3, 0.03), Vector3(-0.35, 0.66, 0.66), Color(0.12, 0.1, 0.1))
	for tilt in [0.6, -0.6]:
		var plank := _add_box(house, Vector3(0.44, 0.06, 0.03), Vector3(-0.35, 0.66, 0.68), Color(0.62, 0.48, 0.3))
		plank.rotation.z = tilt
	var chimney := _add_box(house, Vector3(0.22, 0.6, 0.22), Vector3(-0.45, 1.7, -0.25), Color(0.5, 0.5, 0.52))
	chimney.rotation.z = 0.15


func _make_frame(color: Color, thickness: float) -> Node3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if color.a < 1.0:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var frame := Node3D.new()
	add_child(frame)
	var edge := TILE_SIZE / 2.0 - thickness / 2.0
	for side in [Vector3(0, 0, edge), Vector3(0, 0, -edge), Vector3(edge, 0, 0), Vector3(-edge, 0, 0)]:
		var size := Vector3(TILE_SIZE, 0.06, thickness) if side.x == 0 else Vector3(thickness, 0.06, TILE_SIZE)
		var bar := _add_box(frame, size, side + Vector3(0, 0.04, 0), Color.WHITE)
		bar.material_override = mat
		bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return frame


func _add_box(parent: Node, size: Vector3, at: Vector3, color: Color) -> MeshInstance3D:
	var box := BoxMesh.new()
	box.size = size
	var instance := MeshInstance3D.new()
	instance.mesh = box
	instance.position = at
	instance.material_override = TileView.material(color)
	parent.add_child(instance)
	return instance
