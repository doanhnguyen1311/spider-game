class_name MissionBeacon
extends Node3D

## Skyline-visible mission beacon pillar and rooftop time-trial checkpoint ring.

signal player_entered(node: Node3D)
signal player_exited(node: Node3D)

var mission_id: String = ""
var is_checkpoint_ring: bool = false

var _accent_color: Color = Color(0.2, 0.85, 1.0, 0.85)
var _highlighted: bool = false
var _anim_time: float = 0.0

var _pillar_mesh: MeshInstance3D = null
var _ring_mesh: MeshInstance3D = null
var _disc_mesh: MeshInstance3D = null
var _area: Area3D = null
var _collision_shape: CollisionShape3D = null

var _pillar_mat: StandardMaterial3D = null
var _ring_mat: StandardMaterial3D = null
var _disc_mat: StandardMaterial3D = null

func _init() -> void:
	_build_nodes()

func configure_beacon(p_mission_id: String, color: Color) -> void:
	mission_id = p_mission_id
	is_checkpoint_ring = false
	_accent_color = color
	_highlighted = false
	_apply_beacon_geometry()
	_refresh_materials()

func configure_checkpoint(
	p_mission_id: String,
	color: Color,
	look_target: Vector3 = Vector3.ZERO,
	has_look_target: bool = false
) -> void:
	mission_id = p_mission_id
	is_checkpoint_ring = true
	_accent_color = color
	_highlighted = true
	_apply_checkpoint_geometry(look_target, has_look_target)
	_refresh_materials()

func set_active_visual(is_highlighted: bool) -> void:
	_highlighted = is_highlighted
	_refresh_materials()

func _process(delta: float) -> void:
	_anim_time += delta
	var pulse: float = 0.5 + 0.5 * sin(_anim_time * 3.6)

	if is_checkpoint_ring:
		if _ring_mesh != null:
			var s: float = (1.06 if _highlighted else 0.88) + pulse * 0.05
			_ring_mesh.scale = Vector3(s, s, s)
		if _ring_mat != null:
			var alpha: float = (0.78 if _highlighted else 0.34) + pulse * 0.14
			_ring_mat.albedo_color = Color(_accent_color.r, _accent_color.g, _accent_color.b, alpha)
	else:
		if _ring_mesh != null:
			_ring_mesh.rotation.y += delta * 1.4
			var rs: float = (1.08 if _highlighted else 0.96) + pulse * 0.08
			_ring_mesh.scale = Vector3(rs, 1.0, rs)
		if _pillar_mat != null:
			var base_a: float = 0.34 if _highlighted else 0.20
			_pillar_mat.albedo_color = Color(_accent_color.r, _accent_color.g, _accent_color.b, base_a + pulse * 0.08)
		if _ring_mat != null:
			var ring_a: float = 0.88 if _highlighted else 0.65
			_ring_mat.albedo_color = Color(_accent_color.r, _accent_color.g, _accent_color.b, ring_a)

func _build_nodes() -> void:
	_pillar_mat = StandardMaterial3D.new()
	_pillar_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_pillar_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_pillar_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_pillar_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_pillar_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED

	_ring_mat = StandardMaterial3D.new()
	_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ring_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_ring_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_ring_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED

	_disc_mat = StandardMaterial3D.new()
	_disc_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_disc_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_disc_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_disc_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_disc_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED

	_pillar_mesh = MeshInstance3D.new()
	_pillar_mesh.name = "SkylinePillar"
	_pillar_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_pillar_mesh.material_override = _pillar_mat
	add_child(_pillar_mesh)

	_ring_mesh = MeshInstance3D.new()
	_ring_mesh.name = "TriggerRing"
	_ring_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring_mesh.material_override = _ring_mat
	add_child(_ring_mesh)

	_disc_mesh = MeshInstance3D.new()
	_disc_mesh.name = "InnerDisc"
	_disc_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_disc_mesh.material_override = _disc_mat
	add_child(_disc_mesh)

	_area = Area3D.new()
	_area.name = "TriggerArea"
	_area.collision_layer = PhysicsLayers.LAYER_INTERACTABLE
	_area.collision_mask = PhysicsLayers.LAYER_PLAYER
	_area.monitoring = true
	_area.monitorable = true
	add_child(_area)

	_collision_shape = CollisionShape3D.new()
	_collision_shape.name = "TriggerShape"
	_area.add_child(_collision_shape)

	_area.body_entered.connect(_on_body_entered)
	_area.body_exited.connect(_on_body_exited)

func _apply_beacon_geometry() -> void:
	var pillar: CylinderMesh = CylinderMesh.new()
	pillar.top_radius = 1.25
	pillar.bottom_radius = 1.85
	pillar.height = 140.0
	pillar.radial_segments = 16
	pillar.rings = 1
	pillar.cap_top = false
	pillar.cap_bottom = false
	_pillar_mesh.mesh = pillar
	_pillar_mesh.position = Vector3(0.0, 70.0, 0.0)
	_pillar_mesh.visible = true

	var torus: TorusMesh = TorusMesh.new()
	torus.inner_radius = 2.4
	torus.outer_radius = 3.0
	torus.rings = 24
	torus.ring_segments = 12
	_ring_mesh.mesh = torus
	_ring_mesh.position = Vector3(0.0, 0.25, 0.0)
	_ring_mesh.rotation = Vector3.ZERO
	_ring_mesh.scale = Vector3.ONE

	var disc: CylinderMesh = CylinderMesh.new()
	disc.top_radius = 2.4
	disc.bottom_radius = 2.4
	disc.height = 0.08
	disc.radial_segments = 24
	_disc_mesh.mesh = disc
	_disc_mesh.position = Vector3(0.0, 0.08, 0.0)
	_disc_mesh.rotation = Vector3.ZERO

	var shape: CylinderShape3D = CylinderShape3D.new()
	shape.radius = 4.5
	shape.height = 5.5
	_collision_shape.shape = shape
	_collision_shape.position = Vector3(0.0, 2.5, 0.0)

func _apply_checkpoint_geometry(look_target: Vector3, has_look_target: bool) -> void:
	_pillar_mesh.visible = false

	var torus: TorusMesh = TorusMesh.new()
	torus.inner_radius = 3.2
	torus.outer_radius = 4.0
	torus.rings = 28
	torus.ring_segments = 12
	_ring_mesh.mesh = torus
	_ring_mesh.position = Vector3.ZERO
	_ring_mesh.scale = Vector3.ONE

	var disc: CylinderMesh = CylinderMesh.new()
	disc.top_radius = 3.15
	disc.bottom_radius = 3.15
	disc.height = 0.12
	disc.radial_segments = 24
	_disc_mesh.mesh = disc
	_disc_mesh.position = Vector3.ZERO

	# Orient vertical hoop to face the travel vector (or default along Z).
	var hoop_basis: Basis = Basis.IDENTITY
	if has_look_target:
		var flat_dir: Vector3 = Vector3(look_target.x - global_position.x, 0.0, look_target.z - global_position.z)
		if flat_dir.length_squared() > 0.01:
			var forward: Vector3 = flat_dir.normalized()
			var right: Vector3 = Vector3.UP.cross(forward).normalized()
			hoop_basis = Basis(right, Vector3.UP, forward)

	var tilt_x: Basis = Basis(Vector3.RIGHT, PI * 0.5)
	_ring_mesh.basis = hoop_basis * tilt_x
	_disc_mesh.basis = hoop_basis * tilt_x

	var sphere: SphereShape3D = SphereShape3D.new()
	sphere.radius = 5.5
	_collision_shape.shape = sphere
	_collision_shape.position = Vector3.ZERO

func _refresh_materials() -> void:
	if is_checkpoint_ring:
		var ring_alpha: float = 0.85 if _highlighted else 0.35
		var disc_alpha: float = 0.22 if _highlighted else 0.08
		_ring_mat.albedo_color = Color(_accent_color.r, _accent_color.g, _accent_color.b, ring_alpha)
		_disc_mat.albedo_color = Color(_accent_color.r, _accent_color.g, _accent_color.b, disc_alpha)
	else:
		var pillar_alpha: float = 0.36 if _highlighted else 0.22
		var ring_alpha: float = 0.90 if _highlighted else 0.65
		var disc_alpha: float = 0.28 if _highlighted else 0.14
		_pillar_mat.albedo_color = Color(_accent_color.r, _accent_color.g, _accent_color.b, pillar_alpha)
		_ring_mat.albedo_color = Color(_accent_color.r, _accent_color.g, _accent_color.b, ring_alpha)
		_disc_mat.albedo_color = Color(_accent_color.r, _accent_color.g, _accent_color.b, disc_alpha)

func _on_body_entered(body: Node3D) -> void:
	if body != null:
		player_entered.emit(body)

func _on_body_exited(body: Node3D) -> void:
	if body != null:
		player_exited.emit(body)
