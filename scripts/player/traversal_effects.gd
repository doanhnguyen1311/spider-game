class_name TraversalEffects
extends Node3D

var _player: PlayerController
var _wet: bool = false
var _dust: CPUParticles3D
var _splash: CPUParticles3D
var _ring: MeshInstance3D
var _ring_time: float = 0.0
var _ring_radius: float = 1.0
var _trails: ImmediateMesh = ImmediateMesh.new()
var _trail_material: StandardMaterial3D
var _limbs: Array[Node3D] = []
var _history: Array[PackedVector3Array] = []

func _ready() -> void:
	_player = get_parent() as PlayerController
	if _player == null:
		return
	top_level = true
	global_transform = Transform3D.IDENTITY
	_dust = _burst(Color(0.51, 0.45, 0.39, 0.42), 0.18, 0.47, 24)
	_splash = _burst(Color(0.70, 0.83, 0.95, 0.72), 0.067, 0.36, 28)
	_trail_material = StandardMaterial3D.new()
	_trail_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_trail_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_trail_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_trail_material.vertex_color_use_as_albedo = true
	var trails: MeshInstance3D = MeshInstance3D.new()
	trails.mesh = _trails
	trails.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(trails)
	var rim: TorusMesh = TorusMesh.new()
	rim.inner_radius = 0.93
	rim.outer_radius = 1.0
	rim.rings = 32
	rim.ring_segments = 4
	var ring_material: StandardMaterial3D = _trail_material.duplicate() as StandardMaterial3D
	ring_material.vertex_color_use_as_albedo = false
	ring_material.albedo_color = Color(0.74, 0.82, 0.86, 0.28)
	rim.material = ring_material
	_ring = MeshInstance3D.new()
	_ring.mesh = rim
	_ring.top_level = true
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring.visible = false
	add_child(_ring)
	var rig: Node3D = _player.get_node("HeroVisualRig") as Node3D
	for marker: String in ["LeftHandAnchor", "RightHandAnchor", "LeftFoot", "RightFoot"]:
		_limbs.append(rig.find_child(marker, true, false) as Node3D)
		_history.append(PackedVector3Array())

func setup(events: GameEvents) -> void:
	if not events.player_landed.is_connected(_landed):
		events.player_landed.connect(_landed)
		events.sfx_requested.connect(_on_action)
		events.weather_changed.connect(_on_weather)

func _on_weather(preset: String) -> void:
	_wet = preset == "Rainy Night"

func _on_action(action: StringName, pos: Vector3, _spatial: bool) -> void:
	if action == &"footstep" and _wet:
		_splash.global_position = pos + Vector3.UP * 0.08
		_splash.amount = 8
		_splash.restart()
	elif action == &"point_launch":
		_pulse(pos, 3.2)

func _landed(impact: float, rolled: bool) -> void:
	if _wet or rolled:
		var particles: CPUParticles3D = _splash if _wet else _dust
		particles.global_position = _player.global_position + Vector3.UP * 0.10
		particles.amount = clampi(int(impact), 8, 36)
		particles.restart()
	if rolled:
		_pulse(_player.global_position, clampf(impact * 0.11, 1.8, 5.0))

func _pulse(pos: Vector3, radius: float) -> void:
	_ring.global_position = pos + Vector3.UP * 0.06
	_ring.scale = Vector3(0.15, 0.12, 0.15)
	_ring_radius = radius
	_ring_time = 0.27
	_ring.show()

func _burst(tint: Color, radius: float, duration: float, count: int) -> CPUParticles3D:
	var p: CPUParticles3D = CPUParticles3D.new()
	p.emitting = false
	p.one_shot = true
	p.local_coords = false
	p.amount = count
	p.lifetime = duration
	p.explosiveness = 0.96
	p.direction = Vector3.UP
	p.spread = 74.0
	p.gravity = Vector3.DOWN * 10.5
	p.initial_velocity_min = 2.4
	p.initial_velocity_max = 6.4
	p.scale_amount_min = 0.3
	p.scale_amount_max = 1.0
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	var fade: Gradient = Gradient.new()
	fade.colors = PackedColorArray([tint, Color(tint, 0)])
	p.color_ramp = fade
	var mesh: SphereMesh = SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 1.45
	mesh.radial_segments = 6
	mesh.rings = 3
	mesh.material = mat
	p.mesh = mesh
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)
	return p

func _physics_process(delta: float) -> void:
	if _player == null or not is_instance_valid(_player):
		return
	if _ring_time > 0.0:
		_ring_time = maxf(0.0, _ring_time - delta)
		var t: float = 1.0 - _ring_time / 0.27
		var size: float = lerpf(0.15, _ring_radius, 1.0 - pow(1.0 - t, 2.0))
		_ring.scale = Vector3(size, 0.12, size)
		var mat: StandardMaterial3D = _ring.mesh.surface_get_material(0) as StandardMaterial3D
		mat.albedo_color.a = 0.32 * (1.0 - t)
		_ring.visible = _ring_time > 0.0
	_trails.clear_surfaces()
	if _player.velocity.length_squared() < 26.0 * 26.0 or _player.is_on_floor():
		if not _history[0].is_empty():
			for i: int in range(_history.size()):
				_history[i].clear()
		return
	var camera: Camera3D = get_viewport().get_camera_3d()
	if camera == null:
		return
	global_position = _player.global_position
	for i: int in range(_limbs.size()):
		if _limbs[i] == null or not is_instance_valid(_limbs[i]):
			continue
		var points: PackedVector3Array = _history[i]
		var point: Vector3 = _limbs[i].global_position
		if not points.is_empty() and points[-1].distance_squared_to(point) > 100.0:
			points.clear()
		points.append(point)
		if points.size() > 9:
			points.remove_at(0)
		_history[i] = points
		if points.size() < 2:
			continue
		_trails.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP, _trail_material)
		for j: int in range(points.size()):
			var tangent: Vector3 = points[mini(j + 1, points.size() - 1)] - points[maxi(j - 1, 0)]
			var t: float = float(j) / float(points.size() - 1)
			var width: Vector3 = tangent.cross(camera.global_position - points[j]).normalized() * (0.025 * t)
			_trails.surface_set_color(Color(0.77, 0.87, 1.0, t * 0.34))
			_trails.surface_add_vertex(points[j] - global_position - width)
			_trails.surface_set_color(Color(0.77, 0.87, 1.0, t * 0.34))
			_trails.surface_add_vertex(points[j] - global_position + width)
		_trails.surface_end()
