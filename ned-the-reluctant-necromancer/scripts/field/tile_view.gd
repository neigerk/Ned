class_name TileView
extends Node3D
## Grey-box visuals for one tile: ground, furrows, a square patch of plants, and a bone pile.
## Redrawn from a TileModel. The plant patch scales with the tile size; plant heights stay in Ned's scale.

## Gap between neighbouring tiles; the ground underneath shows through as grid lines.
const TILE_GAP := 0.1
const PLANT_SPACING := 0.65
const SOIL_COLOR := Color(0.42, 0.29, 0.18)
const FURROW_COLOR := Color(0.33, 0.22, 0.13)
const YARD_COLOR := Color(0.55, 0.47, 0.36)
const STEM_COLOR := Color(0.3, 0.6, 0.22)
const DEAD_COLOR := Color(0.36, 0.31, 0.22)
const BONE_COLOR := Color(0.93, 0.91, 0.84)
const RIPE_HEIGHT := 0.6
const MAX_BONES_SHOWN := 8

static var _materials: Dictionary = {}

var _ground: MeshInstance3D
var _furrows: Node3D
var _furrow_meshes: Array[MeshInstance3D] = []
var _stems: Array[MeshInstance3D] = []
var _fruits: Array[MeshInstance3D] = []
var _bones: Array[Node3D] = []


static func material(color: Color) -> StandardMaterial3D:
	if not _materials.has(color):
		var mat := StandardMaterial3D.new()
		mat.albedo_color = color
		mat.roughness = 0.9
		_materials[color] = mat
	return _materials[color]


func _init(tile_size: float) -> void:
	var ground_size := tile_size - TILE_GAP
	_ground = _mesh(self, _box(Vector3(ground_size, 0.2, ground_size)), Vector3(0, -0.1, 0))

	var rows := maxi(2, floori(tile_size * 0.85 / PLANT_SPACING))
	var spots: Array[float] = []
	for i in rows:
		spots.append((i - (rows - 1) / 2.0) * PLANT_SPACING)

	_furrows = Node3D.new()
	add_child(_furrows)
	for z in spots:
		_furrow_meshes.append(_mesh(_furrows, _box(Vector3(tile_size * 0.85, 0.08, 0.3)), Vector3(0, 0.04, z)))

	var stem_mesh := CylinderMesh.new()
	stem_mesh.top_radius = 0.04
	stem_mesh.bottom_radius = 0.06
	stem_mesh.height = 1.0
	stem_mesh.radial_segments = 6
	stem_mesh.rings = 1
	var fruit_mesh := SphereMesh.new()
	fruit_mesh.radius = 0.15
	fruit_mesh.height = 0.3
	fruit_mesh.radial_segments = 10
	fruit_mesh.rings = 5
	for z in spots:
		for x in spots:
			var plant := Node3D.new()
			plant.position = Vector3(x, 0.08, z)
			plant.rotation.y = randf() * TAU
			add_child(plant)
			_stems.append(_mesh(plant, stem_mesh, Vector3.ZERO))
			_fruits.append(_mesh(plant, fruit_mesh, Vector3.ZERO))

	_build_bones(tile_size)


func refresh(tile: TileModel, wild_color: Color) -> void:
	var state := tile.state
	# Snapped to quarters so redraws (and new materials) stay rare.
	var health := ceilf(tile.health() * 4.0) / 4.0
	# Worn soil fades back toward the grass it will revert to.
	var wear := (1.0 - health) * 0.6
	match state:
		TileModel.State.WILD:
			_ground.material_override = material(wild_color)
		TileModel.State.HOUSE:
			_ground.material_override = material(YARD_COLOR)
		_:
			_ground.material_override = material(SOIL_COLOR.lerp(wild_color, wear))
	_furrows.visible = tile.is_worked()
	if _furrows.visible:
		var furrow_material := material(FURROW_COLOR.lerp(wild_color, wear))
		for furrow in _furrow_meshes:
			furrow.material_override = furrow_material
			furrow.scale.y = 1.0 - wear  # Ridges flatten as they're trampled.

	var has_plants := tile.has_crop_growing()
	# Damaged crops wilt: browner and leaning over.
	var stem_color := DEAD_COLOR.lerp(STEM_COLOR, health)
	var wilt := (1.0 - health) * 0.7
	for i in _stems.size():
		var stem := _stems[i]
		var fruit := _fruits[i]
		stem.get_parent_node_3d().visible = has_plants
		if not has_plants:
			continue
		var jitter := 0.9 + 0.2 * float((i * 37) % 10) / 10.0
		match state:
			TileModel.State.SOWN:
				var growth := float(tile.stage + 1) / float(tile.crop.growth_stages + 1)
				_set_stem(stem, (0.1 + 0.45 * growth) * jitter, stem_color, wilt)
				fruit.visible = false
			TileModel.State.MATURE:
				var height := RIPE_HEIGHT * jitter
				_set_stem(stem, height, stem_color, wilt)
				fruit.visible = true
				fruit.position = Vector3(-sin(wilt) * height, cos(wilt) * height, 0)
				fruit.material_override = material(tile.crop.color)

	var bones_shown := mini(tile.loot_total(), MAX_BONES_SHOWN)
	for i in _bones.size():
		_bones[i].visible = i < bones_shown


func _set_stem(stem: MeshInstance3D, height: float, color: Color, tilt: float) -> void:
	stem.scale = Vector3(1, height, 1)
	stem.rotation.z = tilt
	# Rotate around the stem's base: offset its center along the tilted axis.
	stem.position = Vector3(-sin(tilt) * height * 0.5, cos(tilt) * height * 0.5, 0)
	stem.material_override = material(color)


func _build_bones(tile_size: float) -> void:
	var bone_mesh := CylinderMesh.new()
	bone_mesh.top_radius = 0.05
	bone_mesh.bottom_radius = 0.05
	bone_mesh.height = 0.5
	bone_mesh.radial_segments = 5
	bone_mesh.rings = 1
	var knob_mesh := SphereMesh.new()
	knob_mesh.radius = 0.08
	knob_mesh.height = 0.16
	knob_mesh.radial_segments = 6
	knob_mesh.rings = 3
	var skull_mesh := SphereMesh.new()
	skull_mesh.radius = 0.16
	skull_mesh.height = 0.28
	var spread := tile_size * 0.3
	for i in MAX_BONES_SHOWN:
		var bone := Node3D.new()
		bone.position = Vector3(randf_range(-spread, spread), 0.14, randf_range(-spread, spread))
		bone.rotation.y = randf() * TAU
		add_child(bone)
		if i % 4 == 0:
			_mesh(bone, skull_mesh, Vector3.ZERO).material_override = material(BONE_COLOR)
		else:
			var shaft := _mesh(bone, bone_mesh, Vector3.ZERO)
			shaft.rotation.z = PI / 2.0
			shaft.material_override = material(BONE_COLOR)
			for end in [-0.25, 0.25]:
				_mesh(bone, knob_mesh, Vector3(end, 0, 0)).material_override = material(BONE_COLOR)
		bone.visible = false
		_bones.append(bone)


func _mesh(parent: Node, mesh: Mesh, at: Vector3) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = at
	parent.add_child(instance)
	return instance


func _box(size: Vector3) -> BoxMesh:
	var box := BoxMesh.new()
	box.size = size
	return box
