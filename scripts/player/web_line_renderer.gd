class_name WebLineRenderer
extends Node3D

## Renders glowing 3D tapered web strands with shoot-out animation, catenary sag, and attach bursts.

const SHOOT_DURATION: float = 0.05
const TENSION_SETTLE_DURATION: float = 0.115
const STRAND_SEGMENTS: int = 16
const TUBE_SIDES: int = 5
const BASE_RADIUS_HAND: float = 0.020
const BASE_RADIUS_ANCHOR: float = 0.011

var _swing_mesh_instance: MeshInstance3D
var _swing_mesh: ImmediateMesh
var _zip_mesh_instance: MeshInstance3D
var _zip_mesh: ImmediateMesh
var _attach_burst: CPUParticles3D
var _web_material: StandardMaterial3D
var _web_splat_mesh: ImmediateMesh
var _swing_normal: Vector3 = Vector3.UP
var _last_wrist: Vector3 = Vector3.ZERO
var _web_splat_count: int = 0

var _swing_active: bool = false
var _swing_anchor: Vector3 = Vector3.ZERO
var _swing_hand_side: int = 1
var _swing_elapsed: float = 0.0

var _zip_active: bool = false
var _zip_target: Vector3 = Vector3.ZERO
var _zip_elapsed: float = 0.0


func _ready() -> void:
	_build_resources()


func setup(game_events: GameEvents) -> void:
	if game_events == null:
		return
	if not game_events.swing_started.is_connected(start_swing_web):
		game_events.swing_started.connect(start_swing_web)
	if not game_events.swing_ended.is_connected(_on_swing_ended):
		game_events.swing_ended.connect(_on_swing_ended)
	if not game_events.web_zip_started.is_connected(start_zip_web):
		game_events.web_zip_started.connect(start_zip_web)
	if not game_events.web_zip_ended.is_connected(end_zip_web):
		game_events.web_zip_ended.connect(end_zip_web)


func start_swing_web(anchor: Vector3, hand_side: int) -> void:
	_build_resources()
	_swing_active = true
	_swing_anchor = anchor
	_swing_hand_side = hand_side
	_swing_elapsed = 0.0
	if _swing_mesh_instance != null:
		_swing_mesh_instance.visible = true
	var player: PlayerController = get_parent() as PlayerController
	_swing_normal = player.swing_controller.current_anchor_normal if player != null else Vector3.UP


func end_swing_web() -> void:
	_swing_active = false
	if _swing_mesh != null:
		_swing_mesh.clear_surfaces()
	if _swing_mesh_instance != null:
		_swing_mesh_instance.visible = false


func start_zip_web(target: Vector3) -> void:
	_build_resources()
	_zip_active = true
	_zip_target = target
	_zip_elapsed = 0.0
	if _zip_mesh_instance != null:
		_zip_mesh_instance.visible = true
	

func spawn_web_splat(anchor: Vector3, surface_normal: Vector3 = Vector3.UP) -> Node3D:
	_build_resources()
	var splat: MeshInstance3D = MeshInstance3D.new()
	splat.name = "WebSplatAnchor_%d" % (_web_splat_count + 1)
	splat.mesh = _web_splat_mesh
	splat.material_override = _web_material
	var normal: Vector3 = surface_normal.normalized()
	if normal.length_squared() < 0.01:
		normal = Vector3.UP
	splat.top_level = true
	add_child(splat)
	splat.global_position = anchor + normal * 0.018
	splat.basis = Basis(Quaternion(Vector3.UP, normal))
	splat.rotate_object_local(Vector3.UP, float(_web_splat_count) * 2.4)
	_web_splat_count += 1
	var cleanup: SceneTreeTimer = get_tree().create_timer(1.6)
	cleanup.timeout.connect(_free_web_splat.bind(splat))
	return splat


func update_zip_endpoint(target: Vector3) -> void:
	_zip_target = target


func end_zip_web() -> void:
	_zip_active = false
	if _zip_mesh != null:
		_zip_mesh.clear_surfaces()
	if _zip_mesh_instance != null:
		_zip_mesh_instance.visible = false


func update_web(delta: float, left_hand_pos: Vector3, right_hand_pos: Vector3) -> void:
	_build_resources()
	if not is_inside_tree():
		return

	if _swing_active and _swing_mesh != null:
		var previous_elapsed: float = _swing_elapsed
		_swing_elapsed += maxf(0.0, delta)
		if previous_elapsed < SHOOT_DURATION and _swing_elapsed >= SHOOT_DURATION:
			_trigger_attach_burst(_swing_anchor)
			spawn_web_splat(_swing_anchor, _swing_normal)
		var origin_world: Vector3 = left_hand_pos if _swing_hand_side <= 0 else right_hand_pos
		_last_wrist = origin_world
		var shoot_t: float = clampf(_swing_elapsed / SHOOT_DURATION, 0.0, 1.0)
		var tip_world: Vector3 = origin_world.lerp(_swing_anchor, shoot_t)

		# Sag begins slightly slack right after shoot-out and tightens rapidly under tension
		var tension_t: float = clampf((_swing_elapsed - SHOOT_DURATION) / TENSION_SETTLE_DURATION, 0.0, 1.0)
		var dist: float = origin_world.distance_to(tip_world)
		var sag_amount: float = minf(dist * 0.045, lerpf(0.42, 0.035, tension_t)) * shoot_t

		_swing_mesh.clear_surfaces()
		if dist > 0.05:
			_swing_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES, _web_material)
			_append_strand(
				_swing_mesh,
				to_local(origin_world),
				to_local(tip_world),
				sag_amount,
				BASE_RADIUS_HAND,
				BASE_RADIUS_ANCHOR,
				(1.0 - tension_t) * minf(dist * 0.03, 0.85),
				_swing_elapsed * 48.0
			)
			_swing_mesh.surface_end()

	if _zip_active and _zip_mesh != null:
		_zip_elapsed += maxf(0.0, delta)
		var zip_t: float = clampf(_zip_elapsed / SHOOT_DURATION, 0.0, 1.0)
		var tip_l: Vector3 = left_hand_pos.lerp(_zip_target, zip_t)
		var tip_r: Vector3 = right_hand_pos.lerp(_zip_target, zip_t)
		var zip_sag: float = lerpf(0.18, 0.01, clampf(_zip_elapsed / 0.14, 0.0, 1.0)) * zip_t

		_zip_mesh.clear_surfaces()
		var drew_any: bool = false
		if left_hand_pos.distance_to(tip_l) > 0.05 or right_hand_pos.distance_to(tip_r) > 0.05:
			_zip_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES, _web_material)
			if left_hand_pos.distance_to(tip_l) > 0.05:
				_append_strand(_zip_mesh, to_local(left_hand_pos), to_local(tip_l), zip_sag, BASE_RADIUS_HAND * 0.9, BASE_RADIUS_ANCHOR * 0.9)
				drew_any = true
			if right_hand_pos.distance_to(tip_r) > 0.05:
				_append_strand(_zip_mesh, to_local(right_hand_pos), to_local(tip_r), zip_sag, BASE_RADIUS_HAND * 0.9, BASE_RADIUS_ANCHOR * 0.9)
				drew_any = true
			if drew_any:
				_zip_mesh.surface_end()


func _build_resources() -> void:
	if _web_material == null:
		_web_material = StandardMaterial3D.new()
		_web_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_web_material.albedo_color = Color(0.95, 0.97, 1.0, 1.0)
		_web_material.emission_enabled = true
		_web_material.emission = Color(0.84, 0.91, 1.0, 1.0)
		_web_material.emission_energy_multiplier = 1.65
		_web_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	if _web_splat_mesh == null:
		_web_splat_mesh = ImmediateMesh.new()
		_web_splat_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES, _web_material)
		for i: int in range(9):
			var angle: float = float(i) * TAU / 9.0
			var radial: Vector3 = Vector3(cos(angle), 0.0, sin(angle))
			var side: Vector3 = radial.cross(Vector3.UP)
			var reach: float = 0.24 + 0.07 * sin(float(i) * 16.3)
			_web_splat_mesh.surface_add_vertex(side * 0.046)
			_web_splat_mesh.surface_add_vertex(radial * reach)
			_web_splat_mesh.surface_add_vertex(-side * 0.046)
			_web_splat_mesh.surface_add_vertex(radial * 0.16)
			_web_splat_mesh.surface_add_vertex(radial * 0.12 + side * 0.13)
			_web_splat_mesh.surface_add_vertex(radial * 0.145)
		_web_splat_mesh.surface_end()

	if _swing_mesh_instance == null:
		_swing_mesh = ImmediateMesh.new()
		_swing_mesh_instance = MeshInstance3D.new()
		_swing_mesh_instance.name = "SwingWebStrand"
		_swing_mesh_instance.mesh = _swing_mesh
		_swing_mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_swing_mesh_instance.visible = false
		add_child(_swing_mesh_instance)

	if _zip_mesh_instance == null:
		_zip_mesh = ImmediateMesh.new()
		_zip_mesh_instance = MeshInstance3D.new()
		_zip_mesh_instance.name = "ZipWebStrands"
		_zip_mesh_instance.mesh = _zip_mesh
		_zip_mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_zip_mesh_instance.visible = false
		add_child(_zip_mesh_instance)

	if _attach_burst == null:
		_attach_burst = CPUParticles3D.new()
		_attach_burst.top_level = true
		_attach_burst.name = "WebAttachBurst"
		_attach_burst.one_shot = true
		_attach_burst.emitting = false
		_attach_burst.amount = 14
		_attach_burst.lifetime = 0.24
		_attach_burst.explosiveness = 0.92
		_attach_burst.direction = Vector3.ZERO
		_attach_burst.spread = 180.0
		_attach_burst.initial_velocity_min = 1.8
		_attach_burst.initial_velocity_max = 4.6
		_attach_burst.gravity = Vector3(0.0, -3.5, 0.0)
		_attach_burst.scale_amount_min = 0.03
		_attach_burst.scale_amount_max = 0.07

		var burst_mesh: SphereMesh = SphereMesh.new()
		burst_mesh.radius = 0.5
		burst_mesh.height = 1.0
		burst_mesh.radial_segments = 6
		burst_mesh.rings = 4
		burst_mesh.material = _web_material
		_attach_burst.mesh = burst_mesh
		add_child(_attach_burst)


func _trigger_attach_burst(world_pos: Vector3) -> void:
	if _attach_burst == null or not is_inside_tree():
		return
	_attach_burst.global_position = world_pos
	_attach_burst.restart()
	_attach_burst.emitting = true


func _append_strand(
	mesh: ImmediateMesh,
	start_local: Vector3,
	end_local: Vector3,
	sag_amount: float,
	radius_start: float,
	radius_end: float,
	wave: float = 0.0,
	phase: float = 0.0
) -> void:
	var chord: Vector3 = end_local - start_local
	var chord_len: float = chord.length()
	if chord_len < 0.001:
		return

	var forward: Vector3 = chord / chord_len
	var ref_up: Vector3 = Vector3.UP if absf(forward.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	var side: Vector3 = forward.cross(ref_up).normalized()
	var up: Vector3 = side.cross(forward).normalized()
	var local_down: Vector3 = to_local(global_position + Vector3.DOWN)

	var rings: Array[PackedVector3Array] = []
	for i: int in range(STRAND_SEGMENTS + 1):
		var t: float = float(i) / float(STRAND_SEGMENTS)
		var sag_curve: float = 4.0 * t * (1.0 - t)
		var center: Vector3 = start_local.lerp(end_local, t) + local_down * (sag_amount * sag_curve)
		center += side * sin(t * TAU * 1.5 - phase) * sag_curve * wave
		var radius: float = lerpf(radius_start, radius_end, t)

		var ring: PackedVector3Array = PackedVector3Array()
		for s: int in range(TUBE_SIDES):
			var angle: float = TAU * float(s) / float(TUBE_SIDES)
			var offset: Vector3 = (side * cos(angle) + up * sin(angle)) * radius
			ring.append(center + offset)
		rings.append(ring)

	for i: int in range(STRAND_SEGMENTS):
		var r0: PackedVector3Array = rings[i]
		var r1: PackedVector3Array = rings[i + 1]
		for s: int in range(TUBE_SIDES):
			var next_s: int = (s + 1) % TUBE_SIDES
			var a: Vector3 = r0[s]
			var b: Vector3 = r0[next_s]
			var c: Vector3 = r1[next_s]
			var d: Vector3 = r1[s]

			mesh.surface_add_vertex(a)
			mesh.surface_add_vertex(b)
			mesh.surface_add_vertex(c)

			mesh.surface_add_vertex(a)
			mesh.surface_add_vertex(c)
			mesh.surface_add_vertex(d)


func _on_swing_ended(release_velocity: Vector3) -> void:
	if _swing_active and _swing_elapsed >= SHOOT_DURATION:
		var wisp: MeshInstance3D = MeshInstance3D.new()
		var filament: ImmediateMesh = ImmediateMesh.new()
		filament.surface_begin(Mesh.PRIMITIVE_TRIANGLES, _web_material)
		var end: Vector3 = _last_wrist.direction_to(_swing_anchor) * 2.6
		_append_strand(filament, Vector3.ZERO, end, 0.16, 0.014, 0.004, 0.12)
		filament.surface_end()
		wisp.mesh = filament
		wisp.top_level = true
		add_child(wisp)
		wisp.global_position = _last_wrist
		var drift: Tween = wisp.create_tween().set_parallel(true)
		drift.tween_property(wisp, "position", _last_wrist + release_velocity * 0.08 + Vector3.DOWN * 0.4, 0.26)
		drift.tween_property(wisp, "scale", Vector3.ONE * 0.03, 0.26)
		drift.chain().tween_callback(wisp.queue_free)
	end_swing_web()

func _free_web_splat(splat: Node3D) -> void:
	if is_instance_valid(splat):
		splat.queue_free()
