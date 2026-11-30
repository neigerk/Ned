class_name FieldView
extends Node3D
## Draws the field grid, Ned's house, the four faction roads, and tile highlights.
## Reads the RunState and redraws on its signals; it never changes game state.

const HOUSE_SCALE := 2.0

const WILD_COLORS := {
	Seasons.Season.SPRING: Color(0.45, 0.66, 0.32),
	Seasons.Season.SUMMER: Color(0.36, 0.56, 0.2),
	Seasons.Season.FALL: Color(0.62, 0.52, 0.26),
	Seasons.Season.WINTER: Color(0.84, 0.87, 0.9),
}

var _run: RunState
var _nav: FieldNav
var _tile_views: Dictionary[Vector2i, TileView] = {}
var _outer_material := StandardMaterial3D.new()
var _hover: Node3D
var _selection: Node3D
var _house: Node3D
var _house_tween: Tween
var _road_labels: Dictionary[StringName, Label3D] = {}
var _last_house_hp := 0.0


func setup(run: RunState, nav: FieldNav) -> void:
	_run = run
	_nav = nav
	_build_ground()
	_build_roads()
	_build_tiles()
	_build_house()
	_hover = _make_frame(Color(1, 1, 1, 0.35), 0.1)
	_selection = _make_frame(Color(1.0, 0.82, 0.25, 1.0), 0.18)
	_hover.visible = false
	_selection.visible = false
	_last_house_hp = run.house_hp
	run.tile_changed.connect(_refresh_tile)
	run.season_changed.connect(func(_season: Seasons.Season, _year: int) -> void: _refresh_all())
	run.house_hp_changed.connect(_on_house_hp_changed)
	run.buildings_changed.connect(_refresh_renovations)
	_refresh_all()
	_refresh_renovations()


## The house's node (Bone Renovations hang off it).
func house_node() -> Node3D:
	return _house


func set_hover(coords: Vector2i) -> void:
	_place_frame(_hover, coords)


func set_selected(coords: Vector2i) -> void:
	_place_frame(_selection, coords)


func _place_frame(frame: Node3D, coords: Vector2i) -> void:
	frame.visible = _run.field.in_bounds(coords)
	if frame.visible:
		frame.position = _nav.tile_to_world(coords)


func _refresh_all() -> void:
	var wild: Color = WILD_COLORS[_run.season]
	_outer_material.albedo_color = wild.darkened(0.3)
	for tile in _run.field.all_tiles():
		_tile_views[tile.coords].refresh(tile, wild)


func _refresh_tile(coords: Vector2i) -> void:
	_tile_views[coords].refresh(_run.field.get_tile(coords), WILD_COLORS[_run.season])


func _on_house_hp_changed(current: float, _maximum: float) -> void:
	if current < _last_house_hp:
		_shake_house()
	_last_house_hp = current
	# Patch the house up visually as it's repaired: it sags a little as it takes damage.
	if _house != null:
		_house.rotation.z = (1.0 - current / _run.config.house_max_hp) * 0.06


func _shake_house() -> void:
	if _house_tween and _house_tween.is_running():
		return
	var home := _nav.tile_to_world(_run.field.house_coords)
	_house_tween = create_tween()
	for offset in [0.12, -0.1, 0.06, 0.0]:
		_house_tween.tween_property(_house, "position:x", home.x + offset, 0.05)


func _build_ground() -> void:
	# Large plane under the field; the gaps between tiles show it as grid lines.
	_outer_material.roughness = 1.0
	var ground := _add_box(self, Vector3(200, 0.2, 200), Vector3(0, -0.3, 0), Color.WHITE)
	ground.material_override = _outer_material


func _build_roads() -> void:
	var tile_size := FieldNav.TILE_SIZE
	var half_extent := _nav.half_extent()
	var road_length := FieldNav.ROAD_LENGTH
	var road_color := Color(0.55, 0.45, 0.32)
	for faction: FactionData in _run.factions.values():
		var dir := faction.direction
		var dir3 := Vector3(dir.x, 0, dir.y)
		var along_x := dir.x != 0
		var road_size := Vector3(road_length, 0.2, tile_size) if along_x else Vector3(tile_size, 0.2, road_length)
		_add_box(self, road_size, dir3 * (half_extent + road_length / 2.0) + Vector3(0, -0.12, 0), road_color)

		# Banner post at the road's far end, off to one side.
		var side := Vector3(dir.y, 0, -dir.x) * (tile_size / 2.0 + 0.4)
		var post_at := dir3 * (half_extent + road_length - 1.0) + side
		_add_box(self, Vector3(0.12, 1.8, 0.12), post_at + Vector3(0, 0.9, 0), Color(0.4, 0.3, 0.2))
		_add_box(self, Vector3(0.7, 0.45, 0.05) if not along_x else Vector3(0.05, 0.45, 0.7),
			post_at + Vector3(0, 1.5, 0) + side.normalized() * 0.38, faction.color)

		var label := Label3D.new()
		label.text = faction.display_name.to_upper()
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.font_size = 64
		label.pixel_size = 0.024
		label.outline_size = 14
		label.modulate = faction.color.lightened(0.55)
		label.outline_modulate = faction.color.darkened(0.65)
		label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		label.position = dir3 * (half_extent + road_length + 0.6) + Vector3(0, 1.2, 0)
		add_child(label)
		_road_labels[faction.id] = label
		if not _run.ledger.is_alive(faction.id):
			mark_ruins(faction.id)


## A fallen faction's road leads only to ruins now (GDD §7.3).
func mark_ruins(faction_id: StringName) -> void:
	var label: Label3D = _road_labels.get(faction_id)
	if label == null:
		return
	label.text = "%s (RUINS)" % _run.factions[faction_id].display_name.to_upper()
	label.modulate = Color(0.6, 0.6, 0.6)
	label.outline_modulate = Color(0.15, 0.15, 0.15)


func _build_tiles() -> void:
	for tile in _run.field.all_tiles():
		var view := TileView.new(FieldNav.TILE_SIZE)
		view.position = _nav.tile_to_world(tile.coords)
		add_child(view)
		_tile_views[tile.coords] = view


func _build_house() -> void:
	# A run-down grey-box farmhouse. Swap for the Blender model later.
	_house = Node3D.new()
	_house.position = _nav.tile_to_world(_run.field.house_coords)
	_house.scale = Vector3.ONE * HOUSE_SCALE
	add_child(_house)
	_add_box(_house, Vector3(1.5, 1.1, 1.3), Vector3(0, 0.55, 0), Color(0.72, 0.64, 0.5))
	var roof := MeshInstance3D.new()
	var prism := PrismMesh.new()
	prism.size = Vector3(1.55, 0.75, 1.8)
	roof.mesh = prism
	roof.position = Vector3(0, 1.47, 0)
	roof.rotation.y = PI / 2.0
	roof.material_override = TileView.material(Color(0.47, 0.27, 0.2))
	_house.add_child(roof)
	_add_box(_house, Vector3(0.36, 0.62, 0.04), Vector3(0.3, 0.31, 0.66), Color(0.3, 0.2, 0.12))
	_add_box(_house, Vector3(0.34, 0.3, 0.03), Vector3(-0.35, 0.66, 0.66), Color(0.12, 0.1, 0.1))
	for tilt in [0.6, -0.6]:
		var plank := _add_box(_house, Vector3(0.44, 0.06, 0.03), Vector3(-0.35, 0.66, 0.68), Color(0.62, 0.48, 0.3))
		plank.rotation.z = tilt
	var chimney := _add_box(_house, Vector3(0.22, 0.6, 0.22), Vector3(-0.45, 1.7, -0.25), Color(0.5, 0.5, 0.52))
	chimney.rotation.z = 0.15


## Bone Renovations (GDD §11.1) show on the house: rib beams, skull shingles, bone walls, and at
## last a faint glow as the bones knit themselves together. A peasant's shack turning into a bone manor.
func _refresh_renovations() -> void:
	if _house == null:
		return
	var old := _house.get_node_or_null("Renovations")
	if old != null:
		_house.remove_child(old)
		old.queue_free()
	var stage := _run.renovation_stage
	if stage <= 0:
		return
	var parts := Node3D.new()
	parts.name = "Renovations"
	_house.add_child(parts)
	var bone := TileView.BONE_COLOR
	# 1. Bone Beams: rib bones braced across the walls.
	for side in [-1.0, 1.0]:
		for tilt in [0.7, -0.7]:
			var rib := _add_box(parts, Vector3(0.05, 0.9, 0.05), Vector3(0.76 * side, 0.55, 0.0), bone)
			rib.rotation.x = tilt
	if stage >= 2:
		# 2. Skull Shingles along the ridge of the roof.
		for x in [-0.55, -0.2, 0.15, 0.5]:
			var skull := MeshInstance3D.new()
			var mesh := SphereMesh.new()
			mesh.radius = 0.09
			mesh.height = 0.16
			skull.mesh = mesh
			skull.position = Vector3(x, 1.82, 0.0)
			skull.material_override = TileView.material(bone)
			parts.add_child(skull)
	if stage >= 3:
		# 3. Ossuary Walls: stacked bones patch the front and back walls.
		for z in [0.66, -0.66]:
			for y in [0.2, 0.45, 0.7, 0.95]:
				_add_box(parts, Vector3(0.5, 0.08, 0.04), Vector3(-0.35 if z > 0 else 0.3, y, z), bone)
	if stage >= 4:
		# 4. Living Timbers: the whole thing glows faintly purple.
		var glow := MeshInstance3D.new()
		var orb := SphereMesh.new()
		orb.radius = 0.12
		orb.height = 0.24
		glow.mesh = orb
		glow.position = Vector3(-0.45, 2.1, -0.25)
		glow.material_override = TileView.glow_material(Color(0.65, 0.4, 1.0))
		parts.add_child(glow)
		_add_box(parts, Vector3(0.3, 0.26, 0.02), Vector3(-0.35, 0.66, 0.7), Color(0.6, 0.35, 0.9))


func _make_frame(color: Color, thickness: float) -> Node3D:
	var tile_size := FieldNav.TILE_SIZE
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if color.a < 1.0:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var frame := Node3D.new()
	add_child(frame)
	var edge := tile_size / 2.0 - thickness / 2.0
	for side in [Vector3(0, 0, edge), Vector3(0, 0, -edge), Vector3(edge, 0, 0), Vector3(-edge, 0, 0)]:
		var size := Vector3(tile_size, 0.06, thickness) if side.x == 0 else Vector3(thickness, 0.06, tile_size)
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
