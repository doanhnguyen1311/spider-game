class_name CityGenerator
extends Node3D

## Deterministic streaming procedural city manager owning CityChunk instances
## and shared architectural materials.

const MAX_CHUNKS_PER_FRAME: int = 2

var _game_events: GameEvents = null
var _config: CityConfig = null
var _city_seed: int = 42026
var _chunks: Dictionary = {} # Vector2i -> CityChunk
var _facade_materials: Array[ShaderMaterial] = []
var _shared_materials: Dictionary = {}
var _detail_distance_scale: float = 1.0
var _stream_center: Vector2i = Vector2i.MAX
var _last_player_pos: Vector3 = Vector3.ZERO
var _night_glow_strength: float = 0.65

func setup(game_events: GameEvents, config: CityConfig) -> void:
	_game_events = game_events
	_config = config if config != null else CityConfig.new()
	_city_seed = _config.seed

	if _facade_materials.is_empty():
		_init_shared_materials()

	if _game_events != null and not _game_events.city_seed_changed.is_connected(set_seed):
		_game_events.city_seed_changed.connect(set_seed)

func set_seed(new_seed: int) -> void:
	_city_seed = new_seed
	if _config != null:
		_config.seed = new_seed
	_clear_all_chunks()
	force_build_around(_last_player_pos)

func update_streaming(player_pos: Vector3) -> void:
	if _config == null:
		setup(null, CityConfig.new())
	_last_player_pos = player_pos

	var center: Vector2i = get_chunk_coords(player_pos)
	var radius: int = maxi(0, _config.stream_radius)
	if center == _stream_center and _chunks.size() == (2 * radius + 1) ** 2:
		return
	_stream_center = center

	_unload_outside_radius(center, radius)

	var missing: Array[Vector2i] = []
	for cz: int in range(center.y - radius, center.y + radius + 1):
		for cx: int in range(center.x - radius, center.x + radius + 1):
			var key: Vector2i = Vector2i(cx, cz)
			if not _chunks.has(key):
				missing.append(key)

	if missing.is_empty():
		return

	missing.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		var da: int = (a.x - center.x) * (a.x - center.x) + (a.y - center.y) * (a.y - center.y)
		var db: int = (b.x - center.x) * (b.x - center.x) + (b.y - center.y) * (b.y - center.y)
		return da < db
	)

	var built_count: int = 0
	for coords: Vector2i in missing:
		if built_count >= MAX_CHUNKS_PER_FRAME:
			break
		_spawn_chunk(coords)
		built_count += 1

func force_build_around(player_pos: Vector3) -> void:
	if _config == null:
		setup(null, CityConfig.new())
	_last_player_pos = player_pos

	var center: Vector2i = get_chunk_coords(player_pos)
	var radius: int = maxi(0, _config.stream_radius)

	_unload_outside_radius(center, radius)

	for cz: int in range(center.y - radius, center.y + radius + 1):
		for cx: int in range(center.x - radius, center.x + radius + 1):
			var key: Vector2i = Vector2i(cx, cz)
			if not _chunks.has(key):
				_spawn_chunk(key)

func get_loaded_chunk_count() -> int:
	return _chunks.size()

func get_chunk_at(cx: int, cz: int) -> CityChunk:
	return _chunks.get(Vector2i(cx, cz), null) as CityChunk

func get_chunk_coords(world_pos: Vector3) -> Vector2i:
	var csize: float = _config.chunk_size if _config != null else 96.0
	return Vector2i(floori(world_pos.x / csize), floori(world_pos.z / csize))

func get_road_spawn_pos(cx: int, cz: int) -> Vector3:
	var chunk: CityChunk = get_chunk_at(cx, cz)
	if chunk != null and not chunk.street_points.is_empty():
		return chunk.street_points[0]
	var csize: float = _config.chunk_size if _config != null else 96.0
	return Vector3(float(cx) * csize, 0.5, float(cz) * csize)

func get_rooftop_spawn_pos(cx: int, cz: int) -> Vector3:
	var chunk: CityChunk = get_chunk_at(cx, cz)
	if chunk != null and not chunk.rooftop_points.is_empty():
		return chunk.rooftop_points[0] + Vector3(0.0, 0.35, 0.0)
	var csize: float = _config.chunk_size if _config != null else 96.0
	var approx_pos: Vector3 = Vector3((float(cx) + 0.5) * csize, 0.0, (float(cz) + 0.5) * csize)
	return get_nearest_rooftop(approx_pos)

func get_nearest_rooftop(world_pos: Vector3) -> Vector3:
	var best_pos: Vector3 = Vector3.ZERO
	var best_dist_sq: float = INF
	var found: bool = false

	for key_var: Variant in _chunks.keys():
		var chunk: CityChunk = _chunks[key_var] as CityChunk
		if chunk == null:
			continue
		for pt: Vector3 in chunk.rooftop_points:
			var dx: float = pt.x - world_pos.x
			var dz: float = pt.z - world_pos.z
			var dist_sq: float = dx * dx + dz * dz
			if dist_sq < best_dist_sq:
				best_dist_sq = dist_sq
				best_pos = pt + Vector3(0.0, 0.35, 0.0)
				found = true

	if found:
		return best_pos
	return get_nearest_street(world_pos)

func get_nearest_street(world_pos: Vector3) -> Vector3:
	var best_pos: Vector3 = Vector3.ZERO
	var best_dist_sq: float = INF
	var found: bool = false

	for key_var: Variant in _chunks.keys():
		var chunk: CityChunk = _chunks[key_var] as CityChunk
		if chunk == null:
			continue
		for pt: Vector3 in chunk.street_points:
			var dx: float = pt.x - world_pos.x
			var dz: float = pt.z - world_pos.z
			var dist_sq: float = dx * dx + dz * dz
			if dist_sq < best_dist_sq:
				best_dist_sq = dist_sq
				best_pos = pt
				found = true

	if found:
		return best_pos
	var csize: float = _config.chunk_size if _config != null else 96.0
	var gx: float = roundf(world_pos.x / csize) * csize
	var gz: float = roundf(world_pos.z / csize) * csize
	return Vector3(gx, 0.5, gz)

func get_corridor_anchors(center: Vector3, count: int) -> Array[Vector3]:
	var anchors: Array[Vector3] = []
	if count <= 0:
		return anchors
	var csize: float = _config.chunk_size if _config != null else 96.0
	var half_csize: float = csize * 0.5

	# Snap onto the closest open road corridor (lines x = k * chunk_size or z = m * chunk_size)
	var snap_x: float = roundf(center.x / csize) * csize
	var snap_z: float = roundf(center.z / csize) * csize
	var dist_x: float = absf(center.x - snap_x)
	var dist_z: float = absf(center.z - snap_z)

	var along_z: bool = dist_x <= dist_z
	var start_pos: Vector3 = Vector3(snap_x, 18.0, center.z) if along_z else Vector3(center.x, 18.0, snap_z)
	var dir: Vector3 = Vector3(0.0, 0.0, -1.0) if along_z else Vector3(1.0, 0.0, 0.0)

	# Align first anchor to half-chunk step along the corridor
	if along_z:
		start_pos.z = roundf(center.z / half_csize) * half_csize
	else:
		start_pos.x = roundf(center.x / half_csize) * half_csize

	for i: int in range(count):
		var anchor: Vector3 = start_pos + dir * (float(i) * half_csize)
		anchors.append(anchor)
	return anchors

func set_night_glow_strength(strength: float) -> void:
	_night_glow_strength = clampf(strength, 0.0, 3.0)
	for mat: ShaderMaterial in _facade_materials:
		if mat != null:
			mat.set_shader_parameter("night_glow_strength", _night_glow_strength)
	var lamp_glow: StandardMaterial3D = _shared_materials.get("lamp_glow") as StandardMaterial3D
	if lamp_glow != null:
		lamp_glow.emission_energy_multiplier = lerpf(0.25, 2.8, clampf(_night_glow_strength / 1.85, 0.0, 1.0))

func set_surface_wetness(wetness: float) -> void:
	var amount: float = clampf(wetness, 0.0, 1.0)
	for key: String in ["road", "sidewalk"]:
		var surface: ShaderMaterial = _shared_materials.get(key) as ShaderMaterial
		if surface != null:
			surface.set_shader_parameter("wetness", amount)
	for mat: ShaderMaterial in _facade_materials:
		if mat != null:
			mat.set_shader_parameter("weather_wetness", amount)

func set_traffic_lights(lamps: Vector2) -> void:
	var signals: ShaderMaterial = _shared_materials.get("signal") as ShaderMaterial
	if signals != null:
		signals.set_shader_parameter("active_lamps", lamps)

func apply_quality(settings: GraphicsSettings) -> void:
	_detail_distance_scale = lerpf(0.33, 0.88, settings.quality_preset * 0.5)
	for chunk: CityChunk in _chunks.values():
		chunk.set_detail_scale(_detail_distance_scale)

func get_config() -> CityConfig:
	return _config

func get_city_seed() -> int:
	return _city_seed

func _spawn_chunk(coords: Vector2i) -> void:
	var chunk: CityChunk = CityChunk.new()
	add_child(chunk)
	chunk.build(coords, _city_seed, _config, _facade_materials, _shared_materials)
	chunk.set_detail_scale(_detail_distance_scale)
	_chunks[coords] = chunk

func _unload_outside_radius(center: Vector2i, radius: int) -> void:
	var to_remove: Array[Vector2i] = []
	for key_var: Variant in _chunks.keys():
		var coords: Vector2i = key_var as Vector2i
		if absi(coords.x - center.x) > radius or absi(coords.y - center.y) > radius:
			to_remove.append(coords)
	for coords: Vector2i in to_remove:
		var chunk: CityChunk = _chunks[coords] as CityChunk
		_chunks.erase(coords)
		if chunk != null:
			chunk.queue_free()

func _clear_all_chunks() -> void:
	for key_var: Variant in _chunks.keys():
		var chunk: CityChunk = _chunks[key_var] as CityChunk
		if chunk != null:
			chunk.queue_free()
	_chunks.clear()

func _init_shared_materials() -> void:
	var facade_shader: Shader = load("res://assets/shaders/building_facade.gdshader") as Shader
	var palette_specs: Array[Dictionary] = [
		{
			"base": Color(0.14, 0.17, 0.22),
			"trim": Color(0.28, 0.32, 0.38),
			"win": Color(0.05, 0.11, 0.19),
			"lit": Color(1.0, 0.85, 0.56),
			"floors": 0.30,
			"cols": 0.45,
			"seed": 1.7
		},
		{
			"base": Color(0.22, 0.23, 0.26),
			"trim": Color(0.38, 0.39, 0.42),
			"win": Color(0.07, 0.13, 0.21),
			"lit": Color(0.98, 0.88, 0.68),
			"floors": 0.28,
			"cols": 0.42,
			"seed": 4.3
		},
		{
			"base": Color(0.27, 0.24, 0.21),
			"trim": Color(0.45, 0.41, 0.36),
			"win": Color(0.08, 0.11, 0.16),
			"lit": Color(1.0, 0.78, 0.46),
			"floors": 0.32,
			"cols": 0.48,
			"seed": 7.9
		},
		{
			"base": Color(0.11, 0.15, 0.20),
			"trim": Color(0.24, 0.31, 0.39),
			"win": Color(0.04, 0.14, 0.24),
			"lit": Color(0.86, 0.93, 1.0),
			"floors": 0.29,
			"cols": 0.50,
			"seed": 12.1
		},
		{
			"base": Color(0.24, 0.20, 0.19),
			"trim": Color(0.39, 0.33, 0.31),
			"win": Color(0.07, 0.10, 0.15),
			"lit": Color(1.0, 0.82, 0.52),
			"floors": 0.31,
			"cols": 0.44,
			"seed": 16.5
		},
		{
			"base": Color(0.18, 0.20, 0.23),
			"trim": Color(0.34, 0.37, 0.41),
			"win": Color(0.06, 0.12, 0.18),
			"lit": Color(1.0, 0.86, 0.60),
			"floors": 0.27,
			"cols": 0.46,
			"seed": 21.8
		}
	]

	_facade_materials.clear()
	for spec: Dictionary in palette_specs:
		var mat: ShaderMaterial = ShaderMaterial.new()
		mat.shader = facade_shader
		mat.set_shader_parameter("base_color", spec["base"])
		mat.set_shader_parameter("trim_color", spec["trim"])
		mat.set_shader_parameter("window_color", spec["win"])
		mat.set_shader_parameter("window_lit_color", spec["lit"])
		mat.set_shader_parameter("night_glow_strength", _night_glow_strength)
		mat.set_shader_parameter("floors_per_meter", spec["floors"])
		mat.set_shader_parameter("cols_per_meter", spec["cols"])
		mat.set_shader_parameter("seed_offset", spec["seed"])
		_facade_materials.append(mat)

	var helper_chunk: CityChunk = CityChunk.new()
	_shared_materials = helper_chunk._create_fallback_materials()
	helper_chunk.free()
