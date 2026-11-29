class_name TrafficPedestrianSim
extends Node3D

## Pooled MultiMesh traffic and pedestrian simulator updating only within
## CityConfig.traffic_cull_distance along the deterministic city grid.

class VehicleAgent:
	var active: bool = false
	var pos: Vector3 = Vector3.ZERO
	var dir: Vector3 = Vector3.FORWARD
	var speed: float = 12.0
	var cruise_speed: float = 12.0
	var color: Color = Color.WHITE
	var turn_cooldown: float = 0.0
	var vehicle_type: int = 0
	var horn_cooldown: float = 0.0

class PedestrianAgent:
	var active: bool = false
	var pos: Vector3 = Vector3.ZERO
	var dir: Vector3 = Vector3.FORWARD
	var speed: float = 1.7
	var color: Color = Color.WHITE
	var phase: float = 0.0
	var turn_cooldown: float = 0.0

const MAX_VEHICLE_POOL: int = 128
const MAX_PEDESTRIAN_POOL: int = 256
const LANE_OFFSET: float = 3.6
const SIDEWALK_OFFSET: float = 10.0

var _city_gen: CityGenerator = null
var _config: CityConfig = null
var _vehicle_batches: Array[MultiMesh] = []
var _signal_lamps: Vector2 = Vector2(-1, -1)
var _beams: MultiMeshInstance3D
var _agent_material: ShaderMaterial
var _ped_mm_inst: MultiMeshInstance3D = null
var _vehicles: Array[VehicleAgent] = []
var _pedestrians: Array[PedestrianAgent] = []
var _active_vehicles: int = 0
var _active_pedestrians: int = 0
var _sim_time: float = 0.0
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _events: GameEvents = null

var _car_palette: Array[Color] = [
	Color(0.78, 0.18, 0.16),
	Color(0.18, 0.36, 0.68),
	Color(0.84, 0.66, 0.14),
	Color(0.78, 0.80, 0.84),
	Color(0.22, 0.24, 0.27),
	Color(0.20, 0.48, 0.38)
]

var _ped_palette: Array[Color] = [
	Color(0.75, 0.24, 0.24),
	Color(0.22, 0.40, 0.68),
	Color(0.28, 0.54, 0.34),
	Color(0.74, 0.56, 0.24),
	Color(0.46, 0.32, 0.58),
	Color(0.68, 0.68, 0.72),
	Color(0.26, 0.26, 0.30)
]

func setup(city_gen: CityGenerator, config: CityConfig, game_events: GameEvents = null) -> void:
	_city_gen = city_gen
	_config = config if config != null else CityConfig.new()
	_events = game_events
	_rng.seed = _config.seed ^ 982451

	_cleanup_nodes()
	_agent_material = ShaderMaterial.new()
	_agent_material.shader = preload("res://assets/shaders/city_agent.gdshader")
	for variant: int in 4:
		var batch: MultiMeshInstance3D = _make_batch(["Sedans", "SUVs", "Cabs", "Vans"][variant], _make_vehicle(variant), MAX_VEHICLE_POOL / 4)
		_vehicle_batches.append(batch.multimesh)
	_beams = _make_batch("HeadlightCones", _make_beams(), MAX_VEHICLE_POOL)
	_beams.visible = false
	if _events != null and not _events.weather_changed.is_connected(_on_weather_changed):
		_events.weather_changed.connect(_on_weather_changed)
	_build_pedestrian_multimesh()

	_vehicles.clear()
	for i: int in range(MAX_VEHICLE_POOL):
		var v: VehicleAgent = VehicleAgent.new()
		v.color = _car_palette[i % _car_palette.size()]
		v.cruise_speed = _rng.randf_range(10.0, 16.5)
		v.speed = v.cruise_speed
		v.vehicle_type = i % 4
		if v.vehicle_type == 2:
			v.color = Color(1.0, 0.57, 0.025)
		_vehicles.append(v)

	_pedestrians.clear()
	for j: int in range(MAX_PEDESTRIAN_POOL):
		var p: PedestrianAgent = PedestrianAgent.new()
		p.color = _ped_palette[j % _ped_palette.size()]
		p.speed = _rng.randf_range(1.35, 2.15)
		p.phase = _rng.randf_range(0.0, TAU)
		_pedestrians.append(p)

	_active_vehicles = 0
	_active_pedestrians = 0

func update_sim(delta: float, player_pos: Vector3) -> void:
	if _config == null or _vehicle_batches.is_empty() or _ped_mm_inst == null:
		return

	_sim_time += delta
	var lamps: Vector2 = signal_lamps(_sim_time)
	if lamps != _signal_lamps:
		_signal_lamps = lamps
		if _city_gen != null:
			_city_gen.set_traffic_lights(lamps)
	var cull_dist: float = _config.traffic_cull_distance
	var cull_sq: float = cull_dist * cull_dist
	var csize: float = _config.chunk_size

	var nearby_chunks: int = _count_nearby_chunks(player_pos, cull_dist + csize * 0.5)
	var target_vehicles: int = mini(MAX_VEHICLE_POOL, maxi(0, nearby_chunks * _config.vehicles_per_chunk))
	var target_peds: int = mini(MAX_PEDESTRIAN_POOL, maxi(0, nearby_chunks * _config.pedestrians_per_chunk))

	_update_vehicles(delta, player_pos, cull_dist, cull_sq, csize, target_vehicles)
	_update_pedestrians(delta, player_pos, cull_dist, cull_sq, csize, target_peds)

func get_active_vehicle_count() -> int:
	return _active_vehicles

func get_active_pedestrian_count() -> int:
	return _active_pedestrians

func _update_vehicles(
	delta: float,
	player_pos: Vector3,
	cull_dist: float,
	cull_sq: float,
	csize: float,
	target_count: int
) -> void:
	var counts: PackedInt32Array = PackedInt32Array([0, 0, 0, 0])
	var vis_idx: int = 0

	for i: int in range(MAX_VEHICLE_POOL):
		var v: VehicleAgent = _vehicles[i]
		if i >= target_count:
			v.active = false
			continue

		if not v.active or _flat_dist_sq(v.pos, player_pos) > cull_sq:
			_respawn_vehicle(v, player_pos, cull_dist, csize)

		v.turn_cooldown = maxf(0.0, v.turn_cooldown - delta)
		v.horn_cooldown = maxf(0.0, v.horn_cooldown - delta)
		var clearance: float = INF
		var along_x: bool = absf(v.dir.x) > 0.5
		var lamp: float = _signal_lamps.x if along_x else _signal_lamps.y
		var approach: float = fposmod(-v.pos.dot(v.dir), csize)
		var stop_line: float = _config.road_width * 0.5 + 3.8
		if lamp < 2.0 and approach >= stop_line:
			clearance = approach - stop_line
		var offset: Vector3 = player_pos - v.pos
		var ahead: float = offset.dot(v.dir)
		var lateral: float = absf(offset.x * v.dir.z - offset.z * v.dir.x)
		if absf(offset.y) < 2.7 and ahead >= 0.0 and ahead < 15.0 and lateral < 1.75:
			clearance = minf(clearance, maxf(0.0, ahead - 3.3))
			if v.horn_cooldown <= 0.0 and _events != null:
				_events.sfx_requested.emit(&"city_horn", v.pos + Vector3.UP, true)
				v.horn_cooldown = 3.5
		var target_speed: float = minf(v.cruise_speed, sqrt(2.0 * 14.0 * clearance))
		v.speed = move_toward(v.speed, target_speed, delta * (16.0 if target_speed < v.speed else 3.2))
		var prev_pos: Vector3 = v.pos
		v.pos += v.dir * minf(clearance, v.speed * delta)

		# Check intersection crossing for occasional 90-degree turns along right-hand lanes
		if v.turn_cooldown <= 0.0:
			var crossed_x: bool = absf(v.dir.x) > 0.5 and floori(prev_pos.x / csize) != floori(v.pos.x / csize)
			var crossed_z: bool = absf(v.dir.z) > 0.5 and floori(prev_pos.z / csize) != floori(v.pos.z / csize)
			if crossed_x or crossed_z:
				if _rng.randf() < 0.30:
					_turn_vehicle_at_intersection(v, csize)
					v.turn_cooldown = 2.0

		if _flat_dist_sq(v.pos, player_pos) <= cull_sq:
			var yaw: float = atan2(-v.dir.x, -v.dir.z)
			var xform: Transform3D = Transform3D(Basis(Vector3.UP, yaw), v.pos)
			var batch: MultiMesh = _vehicle_batches[v.vehicle_type]
			var slot: int = counts[v.vehicle_type]
			batch.set_instance_transform(slot, xform)
			batch.set_instance_custom_data(slot, v.color)
			counts[v.vehicle_type] += 1
			if _beams.visible:
				_beams.multimesh.set_instance_transform(vis_idx, xform)
			vis_idx += 1

	for variant: int in 4:
		_vehicle_batches[variant].visible_instance_count = counts[variant]
	_beams.multimesh.visible_instance_count = vis_idx if _beams.visible else 0
	_active_vehicles = vis_idx

func _update_pedestrians(
	delta: float,
	player_pos: Vector3,
	cull_dist: float,
	cull_sq: float,
	csize: float,
	target_count: int
) -> void:
	var mm: MultiMesh = _ped_mm_inst.multimesh
	var vis_idx: int = 0

	for i: int in range(MAX_PEDESTRIAN_POOL):
		var p: PedestrianAgent = _pedestrians[i]
		if i >= target_count:
			p.active = false
			continue

		if not p.active or _flat_dist_sq(p.pos, player_pos) > cull_sq:
			_respawn_pedestrian(p, player_pos, cull_dist, csize)

		p.turn_cooldown = maxf(0.0, p.turn_cooldown - delta)
		p.pos += p.dir * (p.speed * delta)
		var player_offset: Vector3 = player_pos - p.pos
		var reacts: bool = player_offset.length_squared() < 8.5 * 8.5 and player_offset.y < 7.0

		# Keep pedestrians on sidewalk corridors around blocks
		if p.turn_cooldown <= 0.0:
			var mod_x: float = absf(fposmod(p.pos.x + csize * 0.5, csize) - csize * 0.5)
			var mod_z: float = absf(fposmod(p.pos.z + csize * 0.5, csize) - csize * 0.5)
			if mod_x < SIDEWALK_OFFSET + 0.5 and mod_z < SIDEWALK_OFFSET + 0.5 and _rng.randf() < 0.35:
				var turn_sign: float = 1.0 if _rng.randf() < 0.5 else -1.0
				p.dir = Vector3(-p.dir.z * turn_sign, 0.0, p.dir.x * turn_sign).normalized()
				p.turn_cooldown = 4.0

		if _flat_dist_sq(p.pos, player_pos) <= cull_sq:
			var side: Vector3 = Vector3(-p.dir.z, 0, p.dir.x)
			var avoidance: float = clampf((5.0 - player_offset.length()) * 0.3, 0.0, 0.9) if reacts else 0.0
			var facing: Vector3 = p.dir
			if reacts and player_offset.y > 1.5:
				facing = p.dir.lerp(Vector3(player_offset.x, 0, player_offset.z).normalized(), 0.7).normalized()
			var yaw: float = atan2(-facing.x, -facing.z)
			var root_pos: Vector3 = p.pos - side * signf(player_offset.dot(side)) * avoidance
			mm.set_instance_transform(vis_idx, Transform3D(Basis(Vector3.UP, yaw), root_pos))
			mm.set_instance_custom_data(vis_idx, Color(p.color.r, p.color.g, p.color.b, p.phase / TAU))
			vis_idx += 1

	mm.visible_instance_count = vis_idx
	_active_pedestrians = vis_idx

func _respawn_vehicle(v: VehicleAgent, player_pos: Vector3, cull_dist: float, csize: float) -> void:
	v.active = true
	var r_chunks: int = maxi(1, floori(cull_dist / csize))
	var base_cx: int = floori(player_pos.x / csize)
	var base_cz: int = floori(player_pos.z / csize)
	var gx: int = base_cx + _rng.randi_range(-r_chunks, r_chunks)
	var gz: int = base_cz + _rng.randi_range(-r_chunks, r_chunks)

	var axis_z: bool = _rng.randf() < 0.5
	var dir_sign: float = 1.0 if _rng.randf() < 0.5 else -1.0
	if axis_z:
		v.dir = Vector3(0.0, 0.0, dir_sign)
		var lane_x: float = float(gx) * csize + (-LANE_OFFSET if dir_sign > 0.0 else LANE_OFFSET)
		var z_pos: float = float(gz) * csize + _rng.randf_range(-csize * 0.45, csize * 0.45)
		v.pos = Vector3(lane_x, 0.0, z_pos)
	else:
		v.dir = Vector3(dir_sign, 0.0, 0.0)
		var lane_z: float = float(gz) * csize + (LANE_OFFSET if dir_sign > 0.0 else -LANE_OFFSET)
		var x_pos: float = float(gx) * csize + _rng.randf_range(-csize * 0.45, csize * 0.45)
		v.pos = Vector3(x_pos, 0.0, lane_z)

	# Clamp inside cull radius if random pick landed outside
	var offset: Vector2 = Vector2(v.pos.x - player_pos.x, v.pos.z - player_pos.z)
	if offset.length_squared() > cull_dist * cull_dist:
		v.pos.x = float(base_cx) * csize + (-LANE_OFFSET if axis_z else _rng.randf_range(-32.0, 32.0))
		v.pos.z = float(base_cz) * csize + (_rng.randf_range(-32.0, 32.0) if axis_z else LANE_OFFSET)
		v.dir = Vector3(0.0, 0.0, 1.0) if axis_z else Vector3(1.0, 0.0, 0.0)
	v.speed = v.cruise_speed

func _turn_vehicle_at_intersection(v: VehicleAgent, csize: float) -> void:
	var ix: float = roundf(v.pos.x / csize) * csize
	var iz: float = roundf(v.pos.z / csize) * csize
	var right_turn: bool = _rng.randf() < 0.5
	if absf(v.dir.z) > 0.5:
		var new_dx: float = (-v.dir.z) if right_turn else v.dir.z
		v.dir = Vector3(new_dx, 0.0, 0.0)
		v.pos.x = ix
		v.pos.z = iz + (LANE_OFFSET if new_dx > 0.0 else -LANE_OFFSET)
	else:
		var new_dz: float = v.dir.x if right_turn else (-v.dir.x)
		v.dir = Vector3(0.0, 0.0, new_dz)
		v.pos.z = iz
		v.pos.x = ix + (-LANE_OFFSET if new_dz > 0.0 else LANE_OFFSET)

static func signal_lamps(seconds: float) -> Vector2:
	# 0 red, 1 amber, 2 green; clearance interval between opposing greens.
	var t: float = fposmod(seconds, 16.0)
	if t < 6.0:
		return Vector2(2, 0)
	if t < 7.4:
		return Vector2(1, 0)
	if t >= 8.0 and t < 14.0:
		return Vector2(0, 2)
	if t >= 14.0 and t < 15.4:
		return Vector2(0, 1)
	return Vector2.ZERO

func _on_weather_changed(preset: String) -> void:
	_beams.visible = preset.ends_with("Night")

func _respawn_pedestrian(p: PedestrianAgent, player_pos: Vector3, cull_dist: float, csize: float) -> void:
	p.active = true
	var r_chunks: int = maxi(1, floori(cull_dist / csize))
	var base_cx: int = floori(player_pos.x / csize)
	var base_cz: int = floori(player_pos.z / csize)
	var gx: int = base_cx + _rng.randi_range(-r_chunks, r_chunks)
	var gz: int = base_cz + _rng.randi_range(-r_chunks, r_chunks)
	var side: float = SIDEWALK_OFFSET if _rng.randf() < 0.5 else -SIDEWALK_OFFSET
	var along_z: bool = _rng.randf() < 0.5
	var dir_sign: float = 1.0 if _rng.randf() < 0.5 else -1.0

	if along_z:
		p.dir = Vector3(0.0, 0.0, dir_sign)
		p.pos = Vector3(float(gx) * csize + side, 0.16, float(gz) * csize + _rng.randf_range(-36.0, 36.0))
	else:
		p.dir = Vector3(dir_sign, 0.0, 0.0)
		p.pos = Vector3(float(gx) * csize + _rng.randf_range(-36.0, 36.0), 0.16, float(gz) * csize + side)

	var offset: Vector2 = Vector2(p.pos.x - player_pos.x, p.pos.z - player_pos.z)
	if offset.length_squared() > cull_dist * cull_dist:
		p.pos = Vector3(float(base_cx) * csize + side, 0.16, float(base_cz) * csize + 16.0)
		p.dir = Vector3(0.0, 0.0, 1.0)

func _count_nearby_chunks(player_pos: Vector3, max_dist: float) -> int:
	if _city_gen == null:
		return 9
	var csize: float = _config.chunk_size
	var r: int = ceili(max_dist / csize)
	var center: Vector2i = _city_gen.get_chunk_coords(player_pos)
	var count: int = 0
	var max_sq: float = max_dist * max_dist
	for cz: int in range(center.y - r, center.y + r + 1):
		for cx: int in range(center.x - r, center.x + r + 1):
			var chunk: CityChunk = _city_gen.get_chunk_at(cx, cz)
			if chunk != null and _flat_dist_sq(chunk.position, player_pos) <= max_sq:
				count += 1
	return count

func _flat_dist_sq(a: Vector3, b: Vector3) -> float:
	var dx: float = a.x - b.x
	var dz: float = a.z - b.z
	return dx * dx + dz * dz

func _make_batch(label: String, mesh: Mesh, capacity: int) -> MultiMeshInstance3D:
	var batch: MultiMeshInstance3D = MultiMeshInstance3D.new()
	batch.name = label
	batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = capacity
	mm.visible_instance_count = 0
	batch.multimesh = mm
	add_child(batch)
	return batch

func _build_pedestrian_multimesh() -> void:
	var body: SurfaceTool = SurfaceTool.new()
	body.begin(Mesh.PRIMITIVE_TRIANGLES)
	var oval: SphereMesh = SphereMesh.new()
	oval.radius = 0.5
	oval.height = 1.0
	oval.radial_segments = 10
	oval.rings = 5
	var skin: Color = Color(0.72, 0.49, 0.36)
	_part(body, oval, Vector3(0, 1.17, 0), Vector3(0.47, 0.65, 0.32), Color.WHITE, 6)
	_part(body, oval, Vector3(0, 0.87, 0), Vector3(0.36, 0.24, 0.3), Color(0.12, 0.14, 0.19))
	_part(body, oval, Vector3(0, 1.62, 0), Vector3(0.27, 0.35, 0.28), skin)
	_part(body, oval, Vector3(0, 1.72, 0.02), Vector3(0.28, 0.18, 0.29), Color(0.12, 0.085, 0.06))
	for side: float in [-1.0, 1.0]:
		_part(body, oval, Vector3(side*0.11, 0.5, 0), Vector3(0.19, 0.85, 0.21), Color(0.12, 0.14, 0.19), 0, side)
		_part(body, oval, Vector3(side*0.11, 0.09, -0.06), Vector3(0.19, 0.14, 0.31), Color(0.065, 0.055, 0.055), 0, side)
		_part(body, oval, Vector3(side*0.245, 1.24, 0), Vector3(0.145, 0.39, 0.17), Color.WHITE, 6, side*2)
		_part(body, oval, Vector3(side*0.26, 0.99, -0.03), Vector3(0.12, 0.30, 0.13), skin, 0, side*2)
	body.set_material(_agent_material)
	body.index()
	_ped_mm_inst = _make_batch("PedestriansMultiMesh", body.commit(), MAX_PEDESTRIAN_POOL)

# Preserve primitive normals, adding finish and limb attributes before merging into one surface.
func _part(st: SurfaceTool, primitive: PrimitiveMesh, origin: Vector3, size: Vector3, tint: Color, finish: float = 0.0, limb: float = 0.0, rotation: Basis = Basis.IDENTITY) -> void:
	var geometry: Array = primitive.get_mesh_arrays()
	var vertices: PackedVector3Array = geometry[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = geometry[Mesh.ARRAY_NORMAL]
	var indices: PackedInt32Array = geometry[Mesh.ARRAY_INDEX]
	for i: int in indices:
		st.set_color(tint)
		st.set_uv(Vector2(finish, limb))
		st.set_normal((rotation * (normals[i] / size)).normalized())
		st.add_vertex(origin + rotation * (vertices[i] * size))

func _shell(st: SurfaceTool, lower: Vector3, upper: Vector3, bottom: Vector2, top: Vector2, tint: Color, finish: float) -> void:
	# Octagonal plan and inset roof form raked glass and a softly chamfered hood.
	var plan: PackedVector2Array = PackedVector2Array([Vector2(-0.83,-1),Vector2(0.83,-1),Vector2(1,-0.87),Vector2(1,0.87),Vector2(0.83,1),Vector2(-0.83,1),Vector2(-1,0.87),Vector2(-1,-0.87)])
	for i: int in 8:
		var u: Vector2 = plan[i]
		var v: Vector2 = plan[(i+1)%8]
		var a: Vector3 = lower + Vector3(u.x*bottom.x, 0, u.y*bottom.y)
		var b: Vector3 = lower + Vector3(v.x*bottom.x, 0, v.y*bottom.y)
		var c: Vector3 = upper + Vector3(v.x*top.x, 0, v.y*top.y)
		var d: Vector3 = upper + Vector3(u.x*top.x, 0, u.y*top.y)
		st.set_color(tint)
		st.set_uv(Vector2(finish, 0))
		st.set_normal((c-a).cross(b-a).normalized())
		for pt: Vector3 in [a,b,c,a,c,d]:
			st.add_vertex(pt)
		st.set_normal(Vector3.UP)
		for pt: Vector3 in [upper,d,c]:
			st.add_vertex(pt)

func _make_vehicle(variant: int) -> ArrayMesh:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var cube: BoxMesh = BoxMesh.new()
	cube.size = Vector3.ONE
	var rubber: Color = Color(0.025,0.027,0.03)
	var chrome: Color = Color(0.55,0.6,0.65)
	var glass: Color = Color(0.10,0.17,0.23)
	var van: bool = variant == 3
	var tall: bool = van or variant == 1
	var length: float = 2.65 if van else (2.4 if tall else 2.18)
	var roof: float = 2.28 if van else (1.86 if tall else 1.46)
	var belt: float = 1.08 if tall else 0.92
	_shell(st, Vector3(0,0.33,0), Vector3(0,belt,0), Vector2(0.88,length-0.1), Vector2(0.98,length), Color.WHITE, 1)
	_shell(st, Vector3(0,belt,0.1), Vector3(0,roof,0.25), Vector2(0.94,length*(0.86 if tall else 0.68)), Vector2(0.78,length*(0.72 if tall else 0.43)), glass, 2)
	_part(st,cube,Vector3(0,roof,0.25),Vector3(1.50,0.055,length*(1.44 if tall else 0.86)),Color.WHITE,1)
	if van:
		_part(st,cube,Vector3(0,(roof+belt)*0.5,0.9),Vector3(1.91,roof-belt,2.8),Color.WHITE,1)
	if variant == 2:
		_part(st,cube,Vector3(0,roof+0.14,0.1),Vector3(0.6,0.25,0.45),Color(1.0,0.76,0.22),3)
	var wheel: CylinderMesh = CylinderMesh.new()
	wheel.radial_segments = 14
	wheel.rings = 0
	wheel.height = 1.0
	wheel.top_radius = 0.5
	wheel.bottom_radius = 0.5
	for side: float in [-1.0,1.0]:
		_part(st,cube,Vector3(side*0.92,belt+0.19,0.1),Vector3(0.09,0.52,0.12),rubber)
		_part(st,cube,Vector3(side*1.06,belt+0.12,-0.7),Vector3(0.24,0.15,0.24),Color.WHITE,1)
		_part(st,cube,Vector3(side*0.67,belt-0.14,-length),Vector3(0.46,0.15,0.07),Color(1,0.88,0.65),3)
		_part(st,cube,Vector3(side*0.68,belt-0.13,length),Vector3(0.44,0.16,0.07),Color(0.85,0.025,0.015),3)
		for axle: float in [-1.0,1.0]:
			var center: Vector3 = Vector3(side*0.91,0.365,axle*length*0.64)
			var wheel_basis: Basis = Basis(Vector3.BACK,PI*0.5)
			_part(st,wheel,center,Vector3(0.73,0.25,0.73),rubber,0,0,wheel_basis)
			_part(st,wheel,center+Vector3(side*0.135,0,0),Vector3(0.45,0.028,0.45),chrome,2,0,wheel_basis)
	for end: float in [-1.0,1.0]:
		_part(st,cube,Vector3(0,0.48,end*length),Vector3(1.67,0.12,0.11),chrome,2)
	st.set_material(_agent_material)
	st.index()
	return st.commit()

func _make_beams() -> ArrayMesh:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.vertex_color_use_as_albedo = true
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side: float in [-1.0,1.0]:
		var source: Vector3 = Vector3(0.68*side,0.68,-2.2)
		for i: int in 8:
			var v: float = float(i)/8.0
			var w: float = float(i+1)/8.0
			st.set_color(Color(1,0.91,0.68,0.16))
			st.add_vertex(source)
			for angle: float in [v*TAU,w*TAU]:
				st.set_color(Color(1,0.84,0.55,0.0))
				st.add_vertex(source + Vector3(cos(angle)*1.8,-0.17+sin(angle)*0.48,-8.0))
	st.set_material(mat)
	return st.commit()

func _cleanup_nodes() -> void:
	for existing: Node in get_children():
		existing.queue_free()
	_vehicle_batches.clear()
