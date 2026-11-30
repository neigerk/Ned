class_name UnitVisual
extends Node3D
## Grey-box body shared by troops and undead: a few primitive meshes, an HP bar, and simple
## attack / flinch / death animations. Swap for Blender models later.

enum Style { SOLDIER, SKELETON, ZOMBIE, ARCHER, GHOUL, TRADESMAN, CITIZEN }

const BONE_COLOR := Color(0.93, 0.91, 0.84)
const EYE_COLOR := Color(0.55, 0.2, 0.75)

var _body: Node3D
var _hp_bar: Node3D
var _hp_fill: MeshInstance3D
var _anim: Tween
var _bob_time := 0.0
var _scale := 1.0
var _plume: MeshInstance3D


func build(style: Style, body_color: Color, head_color: Color, accent: Color, body_scale: float, plume := false) -> void:
	_scale = body_scale
	_body = Node3D.new()
	_body.scale = Vector3.ONE * body_scale
	add_child(_body)
	match style:
		Style.SOLDIER:
			_part(_capsule(0.26, 0.95), Vector3(0, 0.475, 0), body_color)
			_part(_sphere(0.17), Vector3(0, 1.08, 0), head_color)
			_part(_box(Vector3(0.06, 0.06, 0.75)), Vector3(0.3, 0.6, -0.25), Color(0.55, 0.55, 0.58))
			_part(_box(Vector3(0.06, 0.4, 0.32)), Vector3(-0.3, 0.55, -0.05), accent)
		Style.SKELETON, Style.ARCHER:
			_part(_capsule(0.16, 0.9), Vector3(0, 0.45, 0), body_color)
			for y in [0.55, 0.68, 0.81]:
				_part(_box(Vector3(0.42, 0.04, 0.2)), Vector3(0, y, 0), body_color.lightened(0.15))
			_part(_sphere(0.18), Vector3(0, 1.08, 0), head_color)
			for x in [-0.07, 0.07]:
				_part(_box(Vector3(0.06, 0.05, 0.03)), Vector3(x, 1.1, -0.16), EYE_COLOR)  # Glowing eyes.
			if style == Style.ARCHER:
				# A tall bow held out front, and a quiver on the back.
				var bow := _part(_torus(0.42, 0.04), Vector3(0.3, 0.75, -0.2), Color(0.45, 0.32, 0.2))
				bow.rotation = Vector3(0, PI / 2.0, PI / 2.0)
				bow.scale = Vector3(1.0, 1.0, 0.45)
				_part(_box(Vector3(0.16, 0.5, 0.14)), Vector3(-0.08, 0.75, 0.2), accent)
			else:
				_part(_box(Vector3(0.06, 0.06, 0.75)), Vector3(0.28, 0.6, -0.25), Color(0.45, 0.42, 0.4))
				_part(_box(Vector3(0.06, 0.42, 0.34)), Vector3(-0.28, 0.55, -0.05), accent)
		Style.ZOMBIE:
			var hunch := _part(_capsule(0.25, 0.85), Vector3(0, 0.45, 0.05), body_color)
			hunch.rotation.x = -0.3
			_part(_sphere(0.17), Vector3(0, 0.95, -0.2), head_color)
			for x in [-0.22, 0.22]:
				_part(_box(Vector3(0.08, 0.08, 0.45)), Vector3(x, 0.7, -0.3), head_color)  # Arms reaching forward.
		Style.GHOUL:
			# Low, hunched and long-armed, with a sack for what it gathers.
			var crouch := _part(_capsule(0.24, 0.75), Vector3(0, 0.42, 0.0), body_color)
			crouch.rotation.x = -0.6
			_part(_sphere(0.16), Vector3(0, 0.78, -0.32), head_color)
			for x in [-0.08, 0.08]:
				_part(_box(Vector3(0.05, 0.04, 0.03)), Vector3(x, 0.8, -0.47), EYE_COLOR)
			for x in [-0.24, 0.24]:
				var arm := _part(_box(Vector3(0.07, 0.07, 0.6)), Vector3(x, 0.4, -0.3), head_color)
				arm.rotation.x = 0.5
			_part(_sphere(0.22), Vector3(0, 0.6, 0.32), Color(0.55, 0.45, 0.3))
		Style.TRADESMAN:
			# A fat pack on his back and a wide-brimmed hat: no weapon.
			_part(_capsule(0.27, 0.9), Vector3(0, 0.45, 0), body_color)
			_part(_sphere(0.16), Vector3(0, 1.03, 0), head_color)
			_part(_cylinder(0.3, 0.04), Vector3(0, 1.15, 0), accent)
			_part(_cylinder(0.14, 0.14), Vector3(0, 1.24, 0), accent)
			_part(_box(Vector3(0.5, 0.55, 0.32)), Vector3(0, 0.7, 0.32), Color(0.55, 0.38, 0.22))
			_part(_box(Vector3(0.52, 0.08, 0.34)), Vector3(0, 0.5, 0.32), accent)
		Style.CITIZEN:
			# Smaller and plainer, with a little cap.
			_part(_capsule(0.22, 0.8), Vector3(0, 0.4, 0), body_color)
			_part(_sphere(0.15), Vector3(0, 0.92, 0), head_color)
			_part(_cylinder(0.15, 0.08), Vector3(0, 1.06, 0), accent)
	if plume:
		show_plume()
	_hp_bar = Node3D.new()
	_hp_bar.position.y = 1.65 * body_scale
	_hp_bar.visible = false
	add_child(_hp_bar)
	_bar_quad(Color(0.1, 0.08, 0.06), 0)
	_hp_fill = _bar_quad(Color(0.85, 0.2, 0.15), 1)


## A red plume marks troops that are out for Ned's blood.
func show_plume() -> void:
	if _plume == null:
		_plume = _part(_box(Vector3(0.08, 0.22, 0.24)), Vector3(0, 1.3, 0.02), Color(0.85, 0.1, 0.1))


func set_hp_ratio(ratio: float) -> void:
	_hp_bar.visible = ratio < 0.999
	_hp_fill.scale.x = clampf(ratio, 0.0, 1.0)


func set_hp_color(color: Color) -> void:
	(_hp_fill.material_override as StandardMaterial3D).albedo_color = color


func bob(delta: float) -> void:
	_bob_time += delta
	_body.position.y = absf(sin(_bob_time * 11.0)) * 0.07


func settle(delta: float) -> void:
	_body.position.y = lerpf(_body.position.y, 0.0, 10.0 * delta)


func play_attack() -> void:
	if _anim and _anim.is_running():
		_anim.kill()
	_body.position.z = 0.0
	_anim = create_tween()
	_anim.tween_property(_body, "position:z", -0.35, 0.08)
	_anim.tween_property(_body, "position:z", 0.0, 0.15)


func play_flinch() -> void:
	var flinch := create_tween()
	flinch.tween_property(_body, "scale", Vector3.ONE * _scale * 0.88, 0.05)
	flinch.tween_property(_body, "scale", Vector3.ONE * _scale, 0.1)


## Falls over, sinks into the ground, then calls `on_done`.
func play_death(on_done: Callable) -> void:
	_hp_bar.visible = false
	if _anim:
		_anim.kill()
	_anim = create_tween()
	_anim.tween_property(_body, "rotation:x", PI / 2.0, 0.35).set_ease(Tween.EASE_IN)
	_anim.tween_interval(0.6)
	_anim.tween_property(_body, "position:y", -0.8, 0.6)
	_anim.tween_callback(on_done)


func _part(mesh: Mesh, at: Vector3, color: Color) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = at
	instance.material_override = TileView.material(color)
	_body.add_child(instance)
	return instance


func _capsule(radius: float, height: float) -> CapsuleMesh:
	var mesh := CapsuleMesh.new()
	mesh.radius = radius
	mesh.height = height
	return mesh


func _sphere(radius: float) -> SphereMesh:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	return mesh


func _box(size: Vector3) -> BoxMesh:
	var mesh := BoxMesh.new()
	mesh.size = size
	return mesh


func _cylinder(radius: float, height: float) -> CylinderMesh:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = 12
	return mesh


func _torus(radius: float, thickness: float) -> TorusMesh:
	var mesh := TorusMesh.new()
	mesh.inner_radius = radius - thickness
	mesh.outer_radius = radius
	return mesh


func _bar_quad(color: Color, priority: int) -> MeshInstance3D:
	var quad := QuadMesh.new()
	quad.size = Vector2(0.8, 0.1)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.billboard_keep_scale = true
	mat.no_depth_test = true
	mat.render_priority = priority
	var instance := MeshInstance3D.new()
	instance.mesh = quad
	instance.material_override = mat
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_hp_bar.add_child(instance)
	return instance
