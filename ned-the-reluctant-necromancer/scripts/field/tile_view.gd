class_name TileView
extends Node3D
## Grey-box visuals for one tile: ground, furrows, a square patch of plants, a bone pile, a building
## and a Bone Wall.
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
## Built the first time a structure stands on this tile.
var _structure: Node3D
var _structure_id: StringName
## Built the first time a Bone Wall rises here.
var _wall: Node3D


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
		TileModel.State.HOUSE, TileModel.State.STRUCTURE:
			_ground.material_override = material(YARD_COLOR)
		_:
			_ground.material_override = material(SOIL_COLOR.lerp(wild_color, wear))
	_refresh_structure(tile)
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


func _refresh_structure(tile: TileModel) -> void:
	var building := tile.building if tile.state == TileModel.State.STRUCTURE else null
	if building == null:
		if _structure != null:
			_structure.visible = false
	else:
		if _structure == null or _structure_id != building.id:
			if _structure != null:
				_structure.queue_free()
			_structure = _build_structure(building)
			_structure_id = building.id
			add_child(_structure)
		_structure.visible = true
		# Battered buildings lean a little; dormant ones sag and go dark.
		_structure.rotation.z = (1.0 - tile.health()) * 0.12 + (0.08 if tile.dormant else 0.0)
		var glow := _structure.get_node_or_null("Glow") as MeshInstance3D
		if glow != null:
			glow.visible = not tile.dormant
		var asleep := _structure.get_node_or_null("Dormant") as Label3D
		if asleep != null:
			asleep.visible = tile.dormant
	if tile.bone_wall and _wall == null:
		_wall = _build_bone_wall()
		add_child(_wall)
	if _wall != null:
		_wall.visible = tile.bone_wall


## Grey-box buildings, one look per building id (the Crypt's mausoleum for anything unknown).
func _build_structure(building: BuildingData) -> Node3D:
	var root := Node3D.new()
	var main := material(building.color)
	var dark := material(building.color.darkened(0.5))
	match building.id:
		&"fence":
			for x in [-1.6, -0.55, 0.55, 1.6]:
				_add(root, _box(Vector3(0.2, 1.1, 0.2)), Vector3(x, 0.55, 0), main)
			for y in [0.4, 0.85]:
				_add(root, _box(Vector3(3.6, 0.14, 0.08)), Vector3(0, y, 0), dark)
		&"scarecrow":
			_add(root, _box(Vector3(0.14, 2.2, 0.14)), Vector3(0, 1.1, 0), material(Color(0.45, 0.32, 0.2)))
			_add(root, _box(Vector3(1.6, 0.12, 0.12)), Vector3(0, 1.55, 0), material(Color(0.45, 0.32, 0.2)))
			_add(root, _box(Vector3(0.7, 0.8, 0.35)), Vector3(0, 1.35, 0), material(Color(0.5, 0.35, 0.55)))
			_add(root, _sphere(0.26), Vector3(0, 2.0, 0), main)
			_add(root, _cylinder(0.42, 0.05), Vector3(0, 2.22, 0), material(Color(0.3, 0.22, 0.15)))
			_add(root, _cylinder(0.2, 0.3), Vector3(0, 2.38, 0), material(Color(0.3, 0.22, 0.15)))
		&"bone_spike_trap":
			_add(root, _box(Vector3(2.8, 0.08, 2.8)), Vector3(0, 0.04, 0), material(Color(0.35, 0.3, 0.28)))
			for x in [-1.0, 0.0, 1.0]:
				for z in [-1.0, 0.0, 1.0]:
					var spike := CylinderMesh.new()
					spike.top_radius = 0.0
					spike.bottom_radius = 0.12
					spike.height = 0.5
					spike.radial_segments = 5
					_add(root, spike, Vector3(x, 0.3, z), main)
		&"spirit_lantern":
			_add(root, _box(Vector3(0.3, 0.2, 0.3)), Vector3(0, 0.1, 0), dark)
			_add(root, _box(Vector3(0.16, 2.0, 0.16)), Vector3(0, 1.0, 0), material(Color(0.25, 0.22, 0.25)))
			_add(root, _box(Vector3(0.8, 0.1, 0.1)), Vector3(0.3, 1.95, 0), material(Color(0.25, 0.22, 0.25)))
			_add(root, _box(Vector3(0.45, 0.55, 0.45)), Vector3(0.6, 1.55, 0), main)
			var glow := _add(root, _sphere(0.18), Vector3(0.6, 1.55, 0), glow_material(Color(0.65, 0.4, 1.0)))
			glow.name = "Glow"
		&"ossuary":
			_add(root, _box(Vector3(2.6, 1.1, 2.4)), Vector3(0, 0.55, 0), main)
			_add(root, _box(Vector3(2.8, 0.2, 2.6)), Vector3(0, 1.2, 0), dark)
			for x in [-0.9, -0.3, 0.3, 0.9]:
				for y in [0.35, 0.75]:
					_add(root, _sphere(0.2), Vector3(x, y, 1.2), material(BONE_COLOR))  # A wall of skulls.
			_add(root, _box(Vector3(0.5, 0.5, 2.0)), Vector3(0, 1.5, 0), material(BONE_COLOR))
			var ember := _add(root, _sphere(0.12), Vector3(0, 1.85, 0), glow_material(Color(0.6, 0.35, 0.9)))
			ember.name = "Glow"
		&"boulder":
			var big := _add(root, _sphere(1.55), Vector3(-0.2, 0.75, 0.1), main)
			big.scale = Vector3(1.0, 0.7, 0.9)
			var small := _add(root, _sphere(0.8), Vector3(1.0, 0.4, -0.8), dark)
			small.scale = Vector3(1.0, 0.65, 1.0)
			_add(root, _sphere(0.45), Vector3(-1.2, 0.2, 1.1), main)
		&"fallen_log":
			var trunk := _add(root, _cylinder(0.55, 3.4), Vector3(0, 0.5, 0), main)
			trunk.rotation = Vector3(0, 0.35, PI / 2.0)
			var stump := _add(root, _cylinder(0.12, 0.8), Vector3(0.4, 0.95, 0.15), dark)
			stump.rotation = Vector3(0.6, 0, 0.3)  # A broken-off branch.
			_add(root, _sphere(0.35), Vector3(-1.0, 0.25, 0.9), material(Color(0.3, 0.45, 0.22)))  # Moss.
		_:
			_add(root, _box(Vector3(2.6, 1.3, 2.2)), Vector3(0, 0.65, 0), main)
			_add(root, _box(Vector3(2.9, 0.25, 2.5)), Vector3(0, 1.42, 0), dark)
			_add(root, _box(Vector3(1.6, 0.35, 1.3)), Vector3(0, 1.7, 0), main)
			_add(root, _box(Vector3(0.8, 1.0, 0.06)), Vector3(0, 0.5, 1.11), material(Color(0.12, 0.1, 0.12)))
			_add(root, _sphere(0.2), Vector3(0, 1.15, 1.15), material(BONE_COLOR))
	var label := Label3D.new()
	label.name = "Dormant"
	label.text = "dormant"
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 40
	label.pixel_size = 0.02
	label.outline_size = 10
	label.modulate = Color(0.75, 0.7, 0.85)
	label.position = Vector3(0, 2.7, 0)
	label.visible = false
	root.add_child(label)
	return root


## A jagged wall of ribs and skulls across the middle of the tile (the Bone Wall spell).
func _build_bone_wall() -> Node3D:
	var root := Node3D.new()
	var bone := material(BONE_COLOR)
	for i in 7:
		var x := -1.65 + i * 0.55
		var rib := _add(root, _box(Vector3(0.22, 1.6 + 0.35 * float(i % 3), 0.22)), Vector3(x, 0.8, 0.0), bone)
		rib.rotation.z = 0.12 * float((i % 3) - 1)
	for x in [-1.1, 0.0, 1.1]:
		_add(root, _sphere(0.26), Vector3(x, 1.95, 0.0), bone)
	_add(root, _box(Vector3(3.6, 0.3, 0.6)), Vector3(0, 0.15, 0), material(BONE_COLOR.darkened(0.25)))
	return root


func _add(parent: Node3D, mesh: Mesh, at: Vector3, mat: Material) -> MeshInstance3D:
	var instance := _mesh(parent, mesh, at)
	instance.material_override = mat
	return instance


func _sphere(radius: float) -> SphereMesh:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	return mesh


func _cylinder(radius: float, height: float) -> CylinderMesh:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	return mesh


static func glow_material(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 2.5
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return mat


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
