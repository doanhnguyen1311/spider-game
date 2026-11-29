class_name WebProjectile
extends Area3D

## High-speed glowing web bolt that immobilizes enemies on repeated hits and despawns on impact or timeout.

const MAX_LIFETIME: float = 2.0
const HIT_RADIUS: float = 0.28

var _direction: Vector3 = Vector3.FORWARD
var _speed: float = 65.0
var _owner_player: Node3D = null
var _lifetime: float = MAX_LIFETIME
var _launched: bool = false
var _despawned: bool = false

var _visual_root: Node3D = null
var _collision_shape: CollisionShape3D = null


func _init() -> void:
	collision_layer = 0
	collision_mask = PhysicsLayers.LAYER_WORLD | PhysicsLayers.LAYER_BUILDING | PhysicsLayers.LAYER_ENEMY
	monitoring = true
	monitorable = false


func _ready() -> void:
	_ensure_nodes_built()
	if not body_entered.is_connected(_on_body_entered):
		body_entered.connect(_on_body_entered)
	if not area_entered.is_connected(_on_area_entered):
		area_entered.connect(_on_area_entered)
	_orient_to_direction()


func launch(origin: Vector3, direction: Vector3, speed: float, owner_player: Node3D) -> void:
	_ensure_nodes_built()
	if direction.length_squared() > 0.0001:
		_direction = direction.normalized()
	else:
		_direction = Vector3.FORWARD
	_speed = maxf(1.0, speed)
	_owner_player = owner_player
	_lifetime = MAX_LIFETIME
	_despawned = false
	_launched = true
	monitoring = true

	if is_inside_tree():
		global_position = origin
	else:
		position = origin
	_orient_to_direction()


func _physics_process(delta: float) -> void:
	if _despawned or not _launched:
		return

	_lifetime -= delta
	if _lifetime <= 0.0:
		_despawn()
		return

	var step: Vector3 = _direction * _speed * delta
	if is_inside_tree():
		var world_3d: World3D = get_world_3d()
		if world_3d != null:
			var space_state: PhysicsDirectSpaceState3D = world_3d.direct_space_state
			if space_state != null:
				var from_pos: Vector3 = global_position
				var to_pos: Vector3 = from_pos + step
				var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from_pos, to_pos, collision_mask)
				query.collide_with_bodies = true
				query.collide_with_areas = true
				if _owner_player is CollisionObject3D:
					var owner_col: CollisionObject3D = _owner_player as CollisionObject3D
					query.exclude = [owner_col.get_rid()]
				var result: Dictionary = space_state.intersect_ray(query)
				if not result.is_empty():
					var hit_pos: Vector3 = result.get("position", to_pos) as Vector3
					global_position = hit_pos
					var collider: Object = result.get("collider", null)
					_handle_hit(collider)
					return

		global_position += step
	else:
		position += step


func _on_body_entered(body: Node3D) -> void:
	if _despawned or body == null or body == _owner_player:
		return
	_handle_hit(body)


func _on_area_entered(area: Area3D) -> void:
	if _despawned or area == null or area == _owner_player:
		return
	if area.has_method("apply_web_hit"):
		_handle_hit(area)


func _handle_hit(target: Object) -> void:
	if _despawned:
		return
	if target == _owner_player:
		return
	if target != null and target.has_method("apply_web_hit"):
		target.call("apply_web_hit")
	var hero: PlayerController = _owner_player as PlayerController
	if is_instance_valid(hero):
		var combat: CombatController = hero.combat_controller as CombatController
		if combat != null:
			combat.spawn_impact_vfx(global_position, -_direction, &"web_shot")
	_despawn()


func _despawn() -> void:
	if _despawned:
		return
	_despawned = true
	set_deferred("monitoring", false)
	set_deferred("monitorable", false)
	set_physics_process(false)
	queue_free()


func _orient_to_direction() -> void:
	if _direction.length_squared() < 0.0001:
		return
	var z_axis: Vector3 = -_direction.normalized()
	var up_ref: Vector3 = Vector3.UP if absf(z_axis.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	var x_axis: Vector3 = up_ref.cross(z_axis).normalized()
	var y_axis: Vector3 = z_axis.cross(x_axis).normalized()
	transform.basis = Basis(x_axis, y_axis, z_axis)


func _ensure_nodes_built() -> void:
	if _collision_shape == null:
		_collision_shape = CollisionShape3D.new()
		_collision_shape.name = "CollisionShape3D"
		var sphere_shape: SphereShape3D = SphereShape3D.new()
		sphere_shape.radius = HIT_RADIUS
		_collision_shape.shape = sphere_shape
		add_child(_collision_shape)

	if _visual_root == null:
		_visual_root = Node3D.new()
		_visual_root.name = "VisualRoot"
		add_child(_visual_root)

		var core_mat: StandardMaterial3D = StandardMaterial3D.new()
		core_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		core_mat.albedo_color = Color(0.96, 0.99, 1.0, 1.0)
		core_mat.emission_enabled = true
		core_mat.emission = Color(0.86, 0.95, 1.0, 1.0)
		core_mat.emission_energy_multiplier = 2.4

		var halo_mat: StandardMaterial3D = StandardMaterial3D.new()
		halo_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		halo_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		halo_mat.albedo_color = Color(0.80, 0.92, 1.0, 0.42)
		halo_mat.emission_enabled = true
		halo_mat.emission = Color(0.75, 0.90, 1.0, 1.0)
		halo_mat.emission_energy_multiplier = 1.6

		var bolt_mesh: CapsuleMesh = CapsuleMesh.new()
		bolt_mesh.radius = 0.09
		bolt_mesh.height = 0.56
		bolt_mesh.radial_segments = 8
		bolt_mesh.rings = 3
		var bolt_inst: MeshInstance3D = MeshInstance3D.new()
		bolt_inst.name = "WebBoltMesh"
		bolt_inst.mesh = bolt_mesh
		bolt_inst.material_override = core_mat
		bolt_inst.rotation = Vector3(PI * 0.5, 0.0, 0.0)
		bolt_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_visual_root.add_child(bolt_inst)

		var tail_mesh: CapsuleMesh = CapsuleMesh.new()
		tail_mesh.radius = 0.14
		tail_mesh.height = 0.90
		tail_mesh.radial_segments = 8
		tail_mesh.rings = 2
		var tail_inst: MeshInstance3D = MeshInstance3D.new()
		tail_inst.name = "WebBoltGlow"
		tail_inst.mesh = tail_mesh
		tail_inst.material_override = halo_mat
		tail_inst.position = Vector3(0.0, 0.0, 0.18)
		tail_inst.rotation = Vector3(PI * 0.5, 0.0, 0.0)
		tail_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_visual_root.add_child(tail_inst)
