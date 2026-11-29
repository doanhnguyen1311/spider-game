class_name CityChunk
extends Node3D

## Deterministic city block chunk builder with streets, sidewalks, alleys, districts,
## rooftop props, skybridges, road overpasses, collision shapes, and navigation mesh.

const DISTRICT_DOWNTOWN: StringName = &"DOWNTOWN"
const DISTRICT_MIDTOWN: StringName = &"MIDTOWN"
const DISTRICT_PARK: StringName = &"PARK"

var chunk_coords: Vector2i = Vector2i.ZERO
var district_type: StringName = DISTRICT_MIDTOWN
var rooftop_points: Array[Vector3] = []
var street_points: Array[Vector3] = []
var alley_points: Array[Vector3] = []
var has_bridge: bool = false

var _ground_body: StaticBody3D = null
var _building_body: StaticBody3D = null
var _nav_region: NavigationRegion3D = null
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

var _architecture: Dictionary[Material, Array] = {}
var _occluder_verts: PackedVector3Array = []
var _occluder_indices: PackedInt32Array = []
var _detail_ranges: Dictionary[MultiMeshInstance3D, float] = {}
var _signs: Array[Transform3D] = []
var _beacons: Array[Transform3D] = []

func build(
	coords: Vector2i,
	city_seed: int,
	config: CityConfig,
	facade_materials: Array[ShaderMaterial] = [],
	shared_materials: Dictionary = {}
) -> void:
	chunk_coords = coords
	rooftop_points.clear()
	street_points.clear()
	alley_points.clear()
	has_bridge = false

	var cfg: CityConfig = config if config != null else CityConfig.new()
	var mats: Dictionary = shared_materials if not shared_materials.is_empty() else _create_fallback_materials()
	var facades: Array[ShaderMaterial] = facade_materials if not facade_materials.is_empty() else _create_fallback_facades()

	var chunk_size: float = cfg.chunk_size
	var half_chunk: float = chunk_size * 0.5
	# Offset by +0.5 * chunk_size so world origin (0, 0, 0) sits in the open 4-way road intersection
	# between chunks (-1,-1), (0,-1), (-1,0), and (0,0).
	position = Vector3((float(coords.x) + 0.5) * chunk_size, 0.0, (float(coords.y) + 0.5) * chunk_size)
	name = "Chunk_%d_%d" % [coords.x, coords.y]

	_rng.seed = _compute_chunk_seed(city_seed, coords.x, coords.y)
	district_type = _determine_district(coords, cfg)

	_ground_body = StaticBody3D.new()
	_ground_body.name = "GroundStaticBody"
	_ground_body.collision_layer = PhysicsLayers.MASK_GROUND_STATIC
	_ground_body.collision_mask = 0
	add_child(_ground_body)

	_building_body = StaticBody3D.new()
	_building_body.name = "BuildingStaticBody"
	_building_body.collision_layer = PhysicsLayers.MASK_BUILDING_STATIC
	_building_body.collision_mask = 0
	add_child(_building_body)

	_build_base_roads(cfg, half_chunk, mats)
	_populate_street_points(half_chunk)

	if district_type == DISTRICT_PARK:
		_build_park_block(cfg, half_chunk, mats)
	else:
		_build_urban_block(cfg, half_chunk, facades, mats)
	_build_street_life(cfg, half_chunk, mats)
	_flush_architecture(mats, cfg.detail_lod_distance)

	# Occasional elevated overpass spanning a road corridor (avoid origin intersection chunks)
	if absi(coords.x) + absi(coords.y) >= 2 and _rng.randf() < cfg.bridge_probability:
		_build_overpass_bridge(cfg, half_chunk, mats)
		has_bridge = true

	_build_navigation_mesh(cfg, half_chunk)
	if not _occluder_verts.is_empty():
		var occluder: ArrayOccluder3D = ArrayOccluder3D.new()
		occluder.set_arrays(_occluder_verts, _occluder_indices)
		var instance: OccluderInstance3D = OccluderInstance3D.new()
		instance.occluder = occluder
		add_child(instance)
		_occluder_verts.clear()
		_occluder_indices.clear()

func set_detail_scale(distance_scale: float) -> void:
	for batch: MultiMeshInstance3D in _detail_ranges:
		batch.visibility_range_end = _detail_ranges[batch] * distance_scale

func _compute_chunk_seed(city_seed: int, cx: int, cz: int) -> int:
	var h: int = city_seed * 73856093
	h = h ^ (cx * 19349663)
	h = h ^ (cz * 83492791)
	return absi(h) + 1

func _determine_district(coords: Vector2i, cfg: CityConfig) -> StringName:
	if coords == Vector2i.ZERO:
		return DISTRICT_DOWNTOWN
	var dist_chunks: float = Vector2(float(coords.x), float(coords.y)).length()
	if _rng.randf() < cfg.park_probability:
		return DISTRICT_PARK
	if dist_chunks <= 2.6:
		return DISTRICT_DOWNTOWN
	if dist_chunks <= 5.0 and _rng.randf() < 0.45:
		return DISTRICT_DOWNTOWN
	return DISTRICT_MIDTOWN

func _build_base_roads(cfg: CityConfig, half_chunk: float, mats: Dictionary) -> void:
	var chunk_size: float = cfg.chunk_size
	var road_mat: Material = mats.get("road") as Material
	var alley_mat: Material = mats.get("alley") as Material

	# Continuous 96x96 ground slab (top at y = 0.0) prevents any seam gaps on roads/alleys
	_add_box_with_collision(
		_ground_body,
		"RoadBase",
		Vector3(0.0, -0.25, 0.0),
		Vector3(chunk_size, 0.5, chunk_size),
		road_mat
	)

	if road_mat is ShaderMaterial:
		(road_mat as ShaderMaterial).set_shader_parameter("chunk_size", cfg.chunk_size)
		(road_mat as ShaderMaterial).set_shader_parameter("road_half_width", cfg.road_width * 0.5)
	var block_half: float = half_chunk - (cfg.road_width * 0.5) - cfg.sidewalk_width
	# Central alley pavement strip visuals for urban blocks
	if district_type != DISTRICT_PARK:
		var alley_span: float = block_half * 2.0
		_add_visual_box(
			self,
			Vector3(0.0, 0.012, 0.0),
			Vector3(cfg.alley_width, 0.02, alley_span),
			alley_mat
		)
		_add_visual_box(
			self,
			Vector3(0.0, 0.012, 0.0),
			Vector3(alley_span, 0.02, cfg.alley_width),
			alley_mat
		)

func _build_sidewalk_ring(cfg: CityConfig, half_chunk: float, mats: Dictionary) -> float:
	var sidewalk_mat: Material = mats.get("sidewalk") as Material
	var road_half_edge: float = cfg.road_width * 0.5
	var sw_outer: float = half_chunk - road_half_edge # 40.0
	var sw_inner: float = sw_outer - cfg.sidewalk_width # 36.0
	var sw_mid: float = (sw_outer + sw_inner) * 0.5 # 38.0
	var sw_height: float = 0.16

	# North & South sidewalks span full [-40, 40] on X
	_add_box_with_collision(
		_ground_body,
		"SidewalkN",
		Vector3(0.0, sw_height * 0.5, -sw_mid),
		Vector3(sw_outer * 2.0, sw_height, cfg.sidewalk_width),
		sidewalk_mat
	)
	_add_box_with_collision(
		_ground_body,
		"SidewalkS",
		Vector3(0.0, sw_height * 0.5, sw_mid),
		Vector3(sw_outer * 2.0, sw_height, cfg.sidewalk_width),
		sidewalk_mat
	)
	# West & East sidewalks span [-36, 36] on Z
	_add_box_with_collision(
		_ground_body,
		"SidewalkW",
		Vector3(-sw_mid, sw_height * 0.5, 0.0),
		Vector3(cfg.sidewalk_width, sw_height, sw_inner * 2.0),
		sidewalk_mat
	)
	_add_box_with_collision(
		_ground_body,
		"SidewalkE",
		Vector3(sw_mid, sw_height * 0.5, 0.0),
		Vector3(cfg.sidewalk_width, sw_height, sw_inner * 2.0),
		sidewalk_mat
	)
	return sw_inner

func _build_urban_block(
	cfg: CityConfig,
	half_chunk: float,
	facades: Array[ShaderMaterial],
	mats: Dictionary
) -> void:
	var sw_inner: float = _build_sidewalk_ring(cfg, half_chunk, mats) # 36.0
	var alley_half: float = cfg.alley_width * 0.5 # 3.0
	var lot_span: float = sw_inner - alley_half # 33.0
	var lot_center_abs: float = alley_half + lot_span * 0.5 # 19.5

	var sidewalk_mat: Material = mats.get("sidewalk") as Material
	var concrete_mat: Material = mats.get("concrete") as Material
	var ac_mat: Material = mats.get("metal_prop") as Material
	var water_tower_mat: Material = mats.get("water_tower") as Material
	var helipad_mat: Material = mats.get("helipad") as Material
	var lamp_pole_mat: Material = mats.get("lamp_pole") as Material
	var lamp_glow_mat: Material = mats.get("lamp_glow") as Material

	# Record alley points in world space
	var world_base: Vector3 = position
	alley_points.append(world_base + Vector3(0.0, 0.05, 0.0))
	alley_points.append(world_base + Vector3(-lot_center_abs, 0.05, 0.0))
	alley_points.append(world_base + Vector3(lot_center_abs, 0.05, 0.0))
	alley_points.append(world_base + Vector3(0.0, 0.05, -lot_center_abs))
	alley_points.append(world_base + Vector3(0.0, 0.05, lot_center_abs))

	var ac_transforms: Array[Transform3D] = []
	var tower_transforms: Array[Transform3D] = []
	var helipad_transforms: Array[Transform3D] = []

	var lot_signs: Array[Vector2i] = [
		Vector2i(-1, -1),
		Vector2i(1, -1),
		Vector2i(-1, 1),
		Vector2i(1, 1)
	]
	var lot_heights: Array[float] = []
	var lot_centers: Array[Vector2] = []
	var lot_footprints: Array[Vector2] = []

	for idx: int in range(4):
		var sx: int = lot_signs[idx].x
		var sz: int = lot_signs[idx].y
		var lx: float = float(sx) * lot_center_abs
		var lz: float = float(sz) * lot_center_abs

		# Lot foundation pad (33x33m, strictly inside [-36,-3] / [3,36])
		_add_box_with_collision(
			_ground_body,
			"LotPad_%d" % idx,
			Vector3(lx, 0.08, lz),
			Vector3(lot_span, 0.16, lot_span),
			sidewalk_mat
		)

		var min_h: float = cfg.downtown_min_height if district_type == DISTRICT_DOWNTOWN else cfg.midtown_min_height
		var max_h: float = cfg.downtown_max_height if district_type == DISTRICT_DOWNTOWN else cfg.midtown_max_height
		var total_h: float = _rng.randf_range(min_h, max_h)

		# Footprint strictly bounded inside the 33x33 lot with >= 1.5m margin from sidewalk & alley
		var max_fp: float = lot_span - 3.0 # 30.0
		var min_fp: float = lot_span - 9.0 # 24.0
		var bw: float = _rng.randf_range(min_fp, max_fp)
		var bd: float = _rng.randf_range(min_fp, max_fp)

		var max_jitter_x: float = (lot_span - bw) * 0.5 - 1.0
		var max_jitter_z: float = (lot_span - bd) * 0.5 - 1.0
		var bx: float = lx + _rng.randf_range(-maxf(0.0, max_jitter_x), maxf(0.0, max_jitter_x))
		var bz: float = lz + _rng.randf_range(-maxf(0.0, max_jitter_z), maxf(0.0, max_jitter_z))

		var mat_idx: int = _rng.randi_range(0, facades.size() - 1)
		var b_mat: ShaderMaterial = facades[mat_idx]

		var roof_y: float = 0.16
		var top_w: float = bw
		var top_d: float = bd

		if district_type == DISTRICT_DOWNTOWN:
			var tier1_h: float = total_h * _rng.randf_range(0.55, 0.72)
			var tier2_h: float = total_h - tier1_h
			_add_box_with_collision(
				_building_body,
				"Tower_%d_Base" % idx,
				Vector3(bx, roof_y + tier1_h * 0.5, bz),
				Vector3(bw, tier1_h, bd),
				b_mat
			)
			roof_y += tier1_h

			var t2_scale: float = _rng.randf_range(0.72, 0.84)
			var t2_w: float = bw * t2_scale
			var t2_d: float = bd * t2_scale
			if tier2_h > 22.0 and _rng.randf() < 0.55:
				var mid_h: float = tier2_h * 0.62
				var crown_h: float = tier2_h - mid_h
				_add_box_with_collision(
					_building_body,
					"Tower_%d_Mid" % idx,
					Vector3(bx, roof_y + mid_h * 0.5, bz),
					Vector3(t2_w, mid_h, t2_d),
					b_mat
				)
				roof_y += mid_h
				var t3_w: float = t2_w * 0.74
				var t3_d: float = t2_d * 0.74
				_add_box_with_collision(
					_building_body,
					"Tower_%d_Crown" % idx,
					Vector3(bx, roof_y + crown_h * 0.5, bz),
					Vector3(t3_w, crown_h, t3_d),
					b_mat
				)
				roof_y += crown_h
				top_w = t3_w
				top_d = t3_d
			else:
				_add_box_with_collision(
					_building_body,
					"Tower_%d_Upper" % idx,
					Vector3(bx, roof_y + tier2_h * 0.5, bz),
					Vector3(t2_w, tier2_h, t2_d),
					b_mat
				)
				roof_y += tier2_h
				top_w = t2_w
				top_d = t2_d
		else:
			if _rng.randf() < 0.45 and total_h > 44.0:
				var base_h: float = total_h * 0.70
				var upper_h: float = total_h - base_h
				_add_box_with_collision(
					_building_body,
					"Midtown_%d_Base" % idx,
					Vector3(bx, roof_y + base_h * 0.5, bz),
					Vector3(bw, base_h, bd),
					b_mat
				)
				roof_y += base_h
				top_w = bw * 0.78
				top_d = bd * 0.78
				_add_box_with_collision(
					_building_body,
					"Midtown_%d_Top" % idx,
					Vector3(bx, roof_y + upper_h * 0.5, bz),
					Vector3(top_w, upper_h, top_d),
					b_mat
				)
				roof_y += upper_h
			else:
				_add_box_with_collision(
					_building_body,
					"Midtown_%d_Main" % idx,
					Vector3(bx, roof_y + total_h * 0.5, bz),
					Vector3(bw, total_h, bd),
					b_mat
				)
				roof_y += total_h

		# Rooftop parapet rim cap for crisp architectural silhouette
		_add_box_with_collision(
			_building_body,
			"RoofCap_%d" % idx,
			Vector3(bx, roof_y + 0.3, bz),
			Vector3(top_w + 0.4, 0.6, top_d + 0.4),
			concrete_mat
		)
		var final_roof_y: float = roof_y + 0.6
		rooftop_points.append(world_base + Vector3(bx, final_roof_y, bz))
		_dress_building(Vector2(bx, bz), Vector2(bw, bd), Vector3(bx, final_roof_y, bz), float(sz), idx, mats)

		lot_heights.append(final_roof_y)
		lot_centers.append(Vector2(bx, bz))
		lot_footprints.append(Vector2(bw, bd))

		# Populate MultiMesh rooftop details
		if district_type == DISTRICT_DOWNTOWN and total_h > 92.0 and _rng.randf() < 0.45:
			helipad_transforms.append(Transform3D(Basis.IDENTITY, Vector3(bx, final_roof_y + 0.12, bz)))
		else:
			var ac_count: int = _rng.randi_range(2, 4)
			for a: int in range(ac_count):
				var ax: float = bx + _rng.randf_range(-top_w * 0.30, top_w * 0.30)
				var az: float = bz + _rng.randf_range(-top_d * 0.30, top_d * 0.30)
				var rot_y: float = float(_rng.randi_range(0, 3)) * PI * 0.5
				var ac_basis: Basis = Basis(Vector3.UP, rot_y).scaled(Vector3(_rng.randf_range(0.85, 1.3), 1.0, _rng.randf_range(0.85, 1.3)))
				ac_transforms.append(Transform3D(ac_basis, Vector3(ax, final_roof_y + 0.65, az)))

			if _rng.randf() < 0.55:
				var wx: float = bx + _rng.randf_range(-top_w * 0.28, top_w * 0.28)
				var wz: float = bz + _rng.randf_range(-top_d * 0.28, top_d * 0.28)
				var tank: Vector3 = Vector3(wx, final_roof_y + 2.7, wz)
				tower_transforms.append(Transform3D(Basis.IDENTITY, tank))
				for dx: float in [-0.85, 0.85]:
					for dz: float in [-0.85, 0.85]:
						_architecture_box(ac_mat, tank + Vector3(dx, -2.05, dz), Vector3(0.11, 1.4, 0.11))

	# Optional skybridge connecting two adjacent towers across the central 6m alley
	if district_type == DISTRICT_DOWNTOWN and _rng.randf() < 0.42:
		var bridge_y: float = _rng.randf_range(22.0, 44.0)
		if bridge_y + 4.0 < minf(lot_heights[0], lot_heights[1]):
			var span_x: float = absf(lot_centers[1].x - lot_centers[0].x)
			var mid_x: float = (lot_centers[0].x + lot_centers[1].x) * 0.5
			var mid_z: float = (lot_centers[0].y + lot_centers[1].y) * 0.5
			_add_box_with_collision(
				_building_body,
				"Skybridge_NS",
				Vector3(mid_x, bridge_y, mid_z),
				Vector3(span_x, 3.6, 5.0),
				facades[0]
			)

	_create_detail_multimesh("RooftopACs", _make_box_mesh(Vector3(2.2, 1.3, 1.6), ac_mat), ac_transforms, cfg.detail_lod_distance)
	_create_detail_multimesh("RooftopWaterTowers", _make_water_tower_mesh(water_tower_mat), tower_transforms, cfg.detail_lod_distance)
	var hoops: Array[Transform3D] = []
	var lids: Array[Transform3D] = []
	for tank: Transform3D in tower_transforms:
		for y: float in [-1.15, -0.35, 0.45, 1.25]:
			hoops.append(Transform3D(Basis.IDENTITY, tank.origin + Vector3.UP * y))
		lids.append(Transform3D(Basis.IDENTITY, tank.origin + Vector3.UP * 1.94))
	_create_detail_multimesh("TankHoops", _make_cylinder_mesh(1.47, 1.47, 0.075, 16, ac_mat), hoops, cfg.detail_lod_distance)
	_create_detail_multimesh("TankRoofs", _make_cylinder_mesh(0.08, 1.65, 0.68, 16, ac_mat), lids, cfg.detail_lod_distance)
	_create_detail_multimesh("RooftopHelipads", _make_helipad_mesh(helipad_mat), helipad_transforms, cfg.detail_lod_distance)

	# Perimeter streetlamps along sidewalks (LOD culled)
	_build_perimeter_lamps(sw_inner + 0.8, 0.16, cfg.detail_lod_distance, lamp_pole_mat, lamp_glow_mat)

func _build_park_block(cfg: CityConfig, half_chunk: float, mats: Dictionary) -> void:
	var sw_inner: float = _build_sidewalk_ring(cfg, half_chunk, mats) # 36.0
	var plaza_half: float = 3.0
	var lawn_span: float = sw_inner - plaza_half # 33.0
	var lawn_center_abs: float = plaza_half + lawn_span * 0.5 # 19.5

	var sidewalk_mat: Material = mats.get("sidewalk") as Material
	var lawn_mat: Material = mats.get("lawn") as Material
	var trunk_mat: Material = mats.get("trunk") as Material
	var foliage_mat: Material = mats.get("foliage") as Material
	var bench_mat: Material = mats.get("bench") as Material
	var lamp_pole_mat: Material = mats.get("lamp_pole") as Material
	var lamp_glow_mat: Material = mats.get("lamp_glow") as Material

	# Paved cross-paths and central plaza
	_add_box_with_collision(
		_ground_body,
		"ParkCrossPathX",
		Vector3(0.0, 0.08, 0.0),
		Vector3(sw_inner * 2.0, 0.16, plaza_half * 2.0),
		sidewalk_mat
	)
	_add_box_with_collision(
		_ground_body,
		"ParkCrossPathZ",
		Vector3(0.0, 0.08, 0.0),
		Vector3(plaza_half * 2.0, 0.16, sw_inner * 2.0),
		sidewalk_mat
	)
	_add_box_with_collision(
		_ground_body,
		"ParkCentralPlaza",
		Vector3(0.0, 0.09, 0.0),
		Vector3(14.0, 0.18, 14.0),
		sidewalk_mat
	)

	var world_base: Vector3 = position
	alley_points.append(world_base + Vector3(0.0, 0.18, 0.0))
	alley_points.append(world_base + Vector3(-lawn_center_abs, 0.16, 0.0))
	alley_points.append(world_base + Vector3(lawn_center_abs, 0.16, 0.0))
	alley_points.append(world_base + Vector3(0.0, 0.16, -lawn_center_abs))
	alley_points.append(world_base + Vector3(0.0, 0.16, lawn_center_abs))

	var trunk_transforms: Array[Transform3D] = []
	var canopy_transforms: Array[Transform3D] = []
	var bench_transforms: Array[Transform3D] = []
	var lamp_pole_transforms: Array[Transform3D] = []
	var lamp_glow_transforms: Array[Transform3D] = []

	var signs: Array[Vector2i] = [
		Vector2i(-1, -1),
		Vector2i(1, -1),
		Vector2i(-1, 1),
		Vector2i(1, 1)
	]

	for i: int in range(4):
		var lx: float = float(signs[i].x) * lawn_center_abs
		var lz: float = float(signs[i].y) * lawn_center_abs
		_add_box_with_collision(
			_ground_body,
			"ParkLawn_%d" % i,
			Vector3(lx, 0.075, lz),
			Vector3(lawn_span, 0.15, lawn_span),
			lawn_mat
		)

		# Scatter low-poly trees inside each lawn quadrant
		var tree_count: int = _rng.randi_range(4, 6)
		for t: int in range(tree_count):
			var tx: float = lx + _rng.randf_range(-lawn_span * 0.34, lawn_span * 0.34)
			var tz: float = lz + _rng.randf_range(-lawn_span * 0.34, lawn_span * 0.34)
			if absf(tx) < 8.5 and absf(tz) < 8.5:
				continue
			var s: float = _rng.randf_range(0.85, 1.35)
			var rot_y: float = _rng.randf_range(0.0, TAU)
			trunk_transforms.append(Transform3D(Basis(Vector3.UP, rot_y).scaled(Vector3(s, s, s)), Vector3(tx, 0.15 + 1.4 * s, tz)))
			canopy_transforms.append(Transform3D(Basis(Vector3.UP, rot_y).scaled(Vector3(s, s, s)), Vector3(tx, 0.15 + 3.9 * s, tz)))
			for branch: int in range(3):
				var azimuth: float = rot_y + TAU * branch / 3.0
				var offset: Vector3 = Vector3(cos(azimuth), 0.0, sin(azimuth)) * s * 1.2
				var crown: Vector3 = Vector3(tx, 3.8 * s + sin(azimuth) * 0.45, tz) + offset
				canopy_transforms.append(Transform3D(Basis(Vector3.UP, azimuth).scaled_local(Vector3(0.8, 0.73, 0.94) * s), crown))

		# Park benches facing the cross-paths
		bench_transforms.append(Transform3D(Basis.IDENTITY, Vector3(float(signs[i].x) * 14.0, 0.42, float(signs[i].y) * 4.5)))
		bench_transforms.append(Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(float(signs[i].x) * 4.5, 0.42, float(signs[i].y) * 14.0)))

		# Glowing park lamps near plaza corners and cross-paths
		var lamp_x: float = float(signs[i].x) * 6.5
		var lamp_z: float = float(signs[i].y) * 6.5
		lamp_pole_transforms.append(Transform3D(Basis.IDENTITY, Vector3(lamp_x, 0.16 + 2.1, lamp_z)))
		lamp_glow_transforms.append(Transform3D(Basis.IDENTITY, Vector3(lamp_x, 0.16 + 4.35, lamp_z)))

	_create_detail_multimesh("ParkTrunks", _make_cylinder_mesh(0.28, 0.42, 2.8, 6, trunk_mat), trunk_transforms, cfg.detail_lod_distance * 1.35)
	_create_detail_multimesh("ParkCanopies", _make_canopy_mesh(foliage_mat), canopy_transforms, cfg.detail_lod_distance * 1.35)
	_create_detail_multimesh("ParkBenches", _make_box_mesh(Vector3(2.4, 0.52, 0.75), bench_mat), bench_transforms, cfg.detail_lod_distance)
	_create_detail_multimesh("ParkLampPoles", _make_cylinder_mesh(0.09, 0.13, 4.2, 6, lamp_pole_mat), lamp_pole_transforms, cfg.detail_lod_distance)
	_create_detail_multimesh("ParkLampGlows", _make_sphere_mesh(0.32, lamp_glow_mat), lamp_glow_transforms, cfg.detail_lod_distance)

	_build_perimeter_lamps(sw_inner + 0.8, 0.16, cfg.detail_lod_distance, lamp_pole_mat, lamp_glow_mat)

func _architecture_box(mat: Material, origin: Vector3, size: Vector3, basis: Basis = Basis.IDENTITY) -> void:
	if not _architecture.has(mat):
		var new_batch: Array[Transform3D] = []
		_architecture[mat] = new_batch
	var batch: Array[Transform3D] = _architecture[mat]
	batch.append(Transform3D(basis.scaled_local(size), origin))

func _dress_building(center: Vector2, footprint: Vector2, roof: Vector3, side: float, index: int, mats: Dictionary) -> void:
	var face: Vector3 = Vector3(center.x, 0.16, center.y + side * footprint.y * 0.5)
	var basis: Basis = Basis(Vector3.UP, PI if side < 0.0 else 0.0)
	var glass: Material = mats["shop_glass"]
	var steel: Material = mats["lamp_pole"]
	var canopy: Material = mats["awning"]
	# Recessed glazing, door stiles and a pitched canopy sit against the actual lot frontage.
	_architecture_box(glass, face + Vector3(0, 1.72, side * 0.14), Vector3(12.0, 3.4, 0.22))
	for bay: int in range(-3, 4):
		_architecture_box(steel, face + Vector3(bay * 1.96, 1.72, side * 0.29), Vector3(0.07, 3.42, 0.09))
	_architecture_box(steel, face + Vector3(0, 2.32, side * 0.29), Vector3(12.0, 0.08, 0.09))
	_architecture_box(canopy, face + Vector3(0, 3.30, side * 0.92), Vector3(12.5, 0.18, 1.9), basis * Basis(Vector3.RIGHT, 0.16))
	_architecture_box(steel, face + Vector3(0, 4.05, side * 0.16), Vector3(5.8, 1.27, 0.31))
	_signs.append(Transform3D(basis.scaled_local(Vector3(5.7, 1.17, 1.0)), face + Vector3(0, 4.05, side * 0.33)))

	var back: Vector3 = Vector3(center.x, 0.16, center.y - side * (footprint.y * 0.5 + 0.65))
	for floor_index: int in range(1, 6):
		var landing: Vector3 = back + Vector3.UP * (3.4 * floor_index)
		_architecture_box(steel, landing, Vector3(4.2, 0.10, 1.4))
		var rail: Vector3 = landing + Vector3(0.0, 0.98, -side * 0.65)
		_architecture_box(steel, rail, Vector3(4.2, 0.07, 0.07))
		for post: float in [-2.0, 0.0, 2.0]:
			_architecture_box(steel, rail + Vector3(post, -0.49, 0.0), Vector3(0.06, 0.98, 0.06))
		var stair: Vector3 = Vector3(2.8 if floor_index % 2 == 0 else -2.8, 3.4, 0.0)
		for tread: int in range(10):
			_architecture_box(steel, landing + stair * ((float(tread) + 0.5) / 10.0 - 1.0) + Vector3(stair.x * 0.5, 0, 0), Vector3(0.34, 0.08, 0.74))

	var metal: Material = mats["metal_prop"]
	_architecture_box(metal, roof + Vector3(2, 0.38, 1.6), Vector3(4.5, 0.65, 0.87))
	_architecture_box(metal, roof + Vector3(4.1, 0.74, 1.6), Vector3(0.82, 1.34, 0.87))
	if roof.y > 85.0:
		_architecture_box(steel, roof + Vector3.UP * 4.6, Vector3(0.14, 9.2, 0.14))
		_beacons.append(Transform3D(Basis.IDENTITY, roof + Vector3.UP * 9.28))
	if index == 1:
		for x: float in [-3.8, 3.8]:
			_architecture_box(steel, roof + Vector3(x, 2.6, 0), Vector3(0.20, 5.2, 0.20))
		_architecture_box(steel, roof + Vector3.UP * 4.7, Vector3(10.4, 3.2, 0.22))
		_signs.append(Transform3D(basis.scaled_local(Vector3(10.2, 3.0, 1.0)), roof + Vector3(0, 4.7, side * 0.13)))

func _flush_architecture(mats: Dictionary, distance: float) -> void:
	for mat: Material in _architecture:
		_create_detail_multimesh("Architecture", _make_box_mesh(Vector3.ONE, mat), _architecture[mat], distance * 0.72)
	_architecture.clear()
	var quad: QuadMesh = QuadMesh.new()
	quad.material = mats["sign_panel"]
	_create_detail_multimesh("IlluminatedSigns", quad, _signs, distance)
	_create_detail_multimesh("AviationLights", _make_sphere_mesh(0.29, mats["beacon"]), _beacons, distance * 2.0)
	_signs.clear()
	_beacons.clear()

func _build_street_life(cfg: CityConfig, half_chunk: float, mats: Dictionary) -> void:
	var pole_mat: Material = mats.get("lamp_pole") as Material
	var hydrant_mat: Material = mats.get("hydrant") as Material
	var bin_mat: Material = mats.get("bin") as Material
	var frontage: float = half_chunk - cfg.road_width * 0.5 - cfg.sidewalk_width - 0.6
	var hydrants: Array[Transform3D] = []
	var bins: Array[Transform3D] = []
	for side: float in [-1.0, 1.0]:
		for offset: float in [-24.0, 0.0, 24.0]:
			bins.append(Transform3D(Basis.IDENTITY, Vector3(offset + 3.0, 0.66, side * (frontage + 1.8))))
	for side: float in [-1.0, 1.0]:
		for offset: float in [-24.0, 24.0]:
			hydrants.append(Transform3D(Basis.IDENTITY, Vector3(offset, 0.48, side * (frontage + 2.3))))
	for side: float in [-1.0, 1.0]:
		var seat: Vector3 = Vector3(17.0, 0.64, side * (frontage + 2.2))
		for slat: int in 3:
			_architecture_box(mats["bench"], seat + Vector3(0.0, 0.0, side * (slat - 1) * 0.2), Vector3(2.2, 0.095, 0.17))
		_architecture_box(mats["bench"], seat + Vector3(0.0, 0.38, side * -0.29), Vector3(2.2, 0.36, 0.09))
		for leg: float in [-0.75, 0.75]:
			_architecture_box(pole_mat, seat + Vector3(leg, -0.23, 0), Vector3(0.12, 0.46, 0.48))
	_create_detail_multimesh("StreetHydrants", _make_cylinder_mesh(0.16, 0.20, 0.72, 8, hydrant_mat), hydrants, cfg.detail_lod_distance)
	_create_detail_multimesh("StreetBins", _make_box_mesh(Vector3(0.72, 1.18, 0.72), bin_mat), bins, cfg.detail_lod_distance)

	# Each block contributes one signal to each adjacent intersection.
	var poles: Array[Transform3D] = []
	var housings: Array[Transform3D] = []
	var lenses: Array[Transform3D] = []
	var lens_codes: PackedColorArray = PackedColorArray()
	var curb: float = half_chunk - cfg.road_width * 0.5 - 0.5
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			var faces_z: bool = sx == sz
			var facing: Vector3 = Vector3(0, 0, -sz) if faces_z else Vector3(-sx, 0, 0)
			var frame: Basis = Basis.looking_at(facing)
			var mount: Vector3 = Vector3(sx * curb, 4.5, sz * curb)
			poles.append(Transform3D(frame, mount - Vector3.UP * 2.15))
			housings.append(Transform3D(frame, mount))
			for lens: int in 3:
				var center: Vector3 = mount + facing * 0.19 + Vector3.UP * (0.32 - 0.32 * lens)
				lenses.append(Transform3D(frame, center))
				lens_codes.append(Color(lens * 0.5, float(faces_z), 0, 1))
	_create_detail_multimesh("TrafficSignalPoles", _make_cylinder_mesh(0.07, 0.11, 4.4, 8, pole_mat), poles, cfg.detail_lod_distance)
	_create_detail_multimesh("TrafficSignalHousings", _make_box_mesh(Vector3(0.42, 1.12, 0.38), mats.get("lamp_pole")), housings, cfg.detail_lod_distance)
	_create_detail_multimesh("TrafficSignalLenses", _make_sphere_mesh(0.135, mats.get("signal")), lenses, cfg.detail_lod_distance, lens_codes)

func _build_overpass_bridge(cfg: CityConfig, half_chunk: float, mats: Dictionary) -> void:
	var concrete_mat: Material = mats.get("concrete") as Material
	var road_mat: Material = mats.get("road") as Material
	var deck_y: float = 11.5
	var deck_thick: float = 1.2
	var bridge_w: float = 7.6
	# Spans across the -X road corridor (x in [-58, -38]) from neighbor sidewalk to this sidewalk
	var span_len: float = cfg.road_width + 4.0 # 20.0m
	var cx: float = -half_chunk # -48.0
	var cz: float = _rng.randf_range(-18.0, 18.0)

	_add_box_with_collision(
		_building_body,
		"OverpassDeck",
		Vector3(cx, deck_y, cz),
		Vector3(span_len, deck_thick, bridge_w),
		road_mat
	)
	# Railings
	_add_box_with_collision(
		_building_body,
		"OverpassRailN",
		Vector3(cx, deck_y + deck_thick * 0.5 + 0.55, cz - bridge_w * 0.5 + 0.2),
		Vector3(span_len, 1.1, 0.4),
		concrete_mat
	)
	_add_box_with_collision(
		_building_body,
		"OverpassRailS",
		Vector3(cx, deck_y + deck_thick * 0.5 + 0.55, cz + bridge_w * 0.5 - 0.2),
		Vector3(span_len, 1.1, 0.4),
		concrete_mat
	)
	# Support piers sitting strictly on the two opposing sidewalks (x = -57.2 and x = -38.8)
	var pier_h: float = deck_y - deck_thick * 0.5 - 0.16
	_add_box_with_collision(
		_building_body,
		"OverpassPierW",
		Vector3(cx - (cfg.road_width * 0.5 + 1.2), 0.16 + pier_h * 0.5, cz),
		Vector3(1.6, pier_h, bridge_w * 0.65),
		concrete_mat
	)
	_add_box_with_collision(
		_building_body,
		"OverpassPierE",
		Vector3(cx + (cfg.road_width * 0.5 + 1.2), 0.16 + pier_h * 0.5, cz),
		Vector3(1.6, pier_h, bridge_w * 0.65),
		concrete_mat
	)

func _build_perimeter_lamps(
	ring_coord: float,
	base_y: float,
	lod_dist: float,
	pole_mat: Material,
	glow_mat: Material
) -> void:
	var pole_xforms: Array[Transform3D] = []
	var glow_xforms: Array[Transform3D] = []
	var offsets: Array[float] = [-24.0, 0.0, 24.0]
	for off: float in offsets:
		var spots: Array[Vector2] = [
			Vector2(-ring_coord, off),
			Vector2(ring_coord, off),
			Vector2(off, -ring_coord),
			Vector2(off, ring_coord)
		]
		for pt: Vector2 in spots:
			pole_xforms.append(Transform3D(Basis.IDENTITY, Vector3(pt.x, base_y + 2.4, pt.y)))
			glow_xforms.append(Transform3D(Basis.IDENTITY, Vector3(pt.x, base_y + 4.9, pt.y)))
	_create_detail_multimesh("StreetLampPoles", _make_cylinder_mesh(0.08, 0.12, 4.8, 6, pole_mat), pole_xforms, lod_dist)
	_create_detail_multimesh("StreetLampGlows", _make_sphere_mesh(0.28, glow_mat), glow_xforms, lod_dist)

func _populate_street_points(half_chunk: float) -> void:
	var world_base: Vector3 = position
	# Primary 4-way road intersection at the (-48, -48) corner of this chunk -> (0, 0.5, 0) for chunk (0,0)
	street_points.append(world_base + Vector3(-half_chunk, 0.5, -half_chunk))
	street_points.append(world_base + Vector3(-half_chunk, 0.5, 0.0))
	street_points.append(world_base + Vector3(half_chunk, 0.5, 0.0))
	street_points.append(world_base + Vector3(0.0, 0.5, -half_chunk))
	street_points.append(world_base + Vector3(0.0, 0.5, half_chunk))

func _build_navigation_mesh(cfg: CityConfig, half_chunk: float) -> void:
	_nav_region = NavigationRegion3D.new()
	_nav_region.name = "ChunkNavRegion"

	var road_half_edge: float = cfg.road_width * 0.5 # 8.0
	var sw_outer: float = half_chunk - road_half_edge # 40.0
	var sw_inner: float = sw_outer - cfg.sidewalk_width # 36.0
	var alley_half: float = cfg.alley_width * 0.5 # 3.0

	# 8 grid lines forming 7x7 cells; boundary lines at ±48 align vertex-for-vertex across chunks
	var coords: Array[float] = [
		-half_chunk,
		-sw_outer,
		-sw_inner,
		-alley_half,
		alley_half,
		sw_inner,
		sw_outer,
		half_chunk
	]

	var verts: PackedVector3Array = PackedVector3Array()
	var n: int = coords.size() # 8
	for iz: int in range(n):
		for ix: int in range(n):
			verts.append(Vector3(coords[ix], 0.08, coords[iz]))

	var nav_mesh: NavigationMesh = NavigationMesh.new()
	nav_mesh.set_vertices(verts)

	var is_park: bool = (district_type == DISTRICT_PARK)
	for cz_cell: int in range(n - 1):
		for cx_cell: int in range(n - 1):
			# Building lot cells are (2,2), (4,2), (2,4), (4,4)
			var is_building_lot: bool = (cx_cell == 2 or cx_cell == 4) and (cz_cell == 2 or cz_cell == 4)
			if is_building_lot and not is_park:
				continue
			var i00: int = cz_cell * n + cx_cell
			var i01: int = (cz_cell + 1) * n + cx_cell
			var i11: int = (cz_cell + 1) * n + (cx_cell + 1)
			var i10: int = cz_cell * n + (cx_cell + 1)
			nav_mesh.add_polygon(PackedInt32Array([i00, i01, i11, i10]))

	_nav_region.navigation_mesh = nav_mesh
	add_child(_nav_region)

func _add_box_with_collision(
	parent_body: StaticBody3D,
	node_name: String,
	local_pos: Vector3,
	box_size: Vector3,
	mat: Material
) -> void:
	var mesh_inst: MeshInstance3D = MeshInstance3D.new()
	mesh_inst.name = node_name + "_Mesh"
	var box_mesh: BoxMesh = BoxMesh.new()
	box_mesh.size = box_size
	box_mesh.material = mat
	mesh_inst.mesh = box_mesh
	mesh_inst.position = local_pos
	add_child(mesh_inst)

	if parent_body == _ground_body:
		mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	elif box_size.y > 7.0 and box_size.x > 6.0 and box_size.z > 6.0:
		# Slight inset keeps the building's own skin visible from all sides.
		var first: int = _occluder_verts.size()
		var half_size: Vector3 = box_size * 0.5 - Vector3.ONE * 0.12
		for y: float in [-1.0, 1.0]:
			for z: float in [-1.0, 1.0]:
				for x: float in [-1.0, 1.0]:
					_occluder_verts.append(local_pos + half_size * Vector3(x, y, z))
		for index: int in [0, 2, 3, 0, 3, 1, 4, 5, 7, 4, 7, 6, 0, 1, 5, 0, 5, 4, 2, 6, 7, 2, 7, 3, 0, 4, 6, 0, 6, 2, 1, 3, 7, 1, 7, 5]:
			_occluder_indices.append(first + index)

	var col_shape: CollisionShape3D = CollisionShape3D.new()
	col_shape.name = node_name + "_Col"
	var box_shape: BoxShape3D = BoxShape3D.new()
	box_shape.size = box_size
	col_shape.shape = box_shape
	col_shape.position = local_pos
	parent_body.add_child(col_shape)

func _add_visual_box(
	parent_node: Node3D,
	local_pos: Vector3,
	box_size: Vector3,
	mat: Material
) -> void:
	var mesh_inst: MeshInstance3D = MeshInstance3D.new()
	var box_mesh: BoxMesh = BoxMesh.new()
	box_mesh.size = box_size
	box_mesh.material = mat
	mesh_inst.mesh = box_mesh
	mesh_inst.position = local_pos
	mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent_node.add_child(mesh_inst)

func _create_detail_multimesh(
	node_name: String,
	mesh_res: Mesh,
	transforms: Array[Transform3D],
	lod_dist: float,
	custom_data: PackedColorArray = PackedColorArray()
) -> void:
	if transforms.is_empty():
		return
	var mm_inst: MultiMeshInstance3D = MultiMeshInstance3D.new()
	mm_inst.name = node_name
	_detail_ranges[mm_inst] = lod_dist
	mm_inst.visibility_range_end = lod_dist
	mm_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mm_inst.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED

	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh_res
	mm.use_custom_data = not custom_data.is_empty()
	mm.instance_count = transforms.size()
	for i: int in range(transforms.size()):
		mm.set_instance_transform(i, transforms[i])
		if mm.use_custom_data:
			mm.set_instance_custom_data(i, custom_data[i])
	mm_inst.multimesh = mm
	add_child(mm_inst)

func _make_box_mesh(box_size: Vector3, mat: Material) -> BoxMesh:
	var m: BoxMesh = BoxMesh.new()
	m.size = box_size
	m.material = mat
	return m

func _make_cylinder_mesh(top_r: float, bot_r: float, h: float, segs: int, mat: Material) -> CylinderMesh:
	var m: CylinderMesh = CylinderMesh.new()
	m.top_radius = top_r
	m.bottom_radius = bot_r
	m.height = h
	m.radial_segments = segs
	m.rings = 1
	m.material = mat
	return m

func _make_sphere_mesh(radius: float, mat: Material) -> SphereMesh:
	var m: SphereMesh = SphereMesh.new()
	m.radius = radius
	m.height = radius * 2.0
	m.radial_segments = 8
	m.rings = 4
	m.material = mat
	return m

func _make_water_tower_mesh(mat: Material) -> CylinderMesh:
	var m: CylinderMesh = CylinderMesh.new()
	m.top_radius = 1.35
	m.bottom_radius = 1.45
	m.height = 3.2
	m.radial_segments = 16
	m.rings = 1
	m.material = mat
	return m

func _make_helipad_mesh(mat: Material) -> CylinderMesh:
	var m: CylinderMesh = CylinderMesh.new()
	m.top_radius = 5.2
	m.bottom_radius = 5.4
	m.height = 0.24
	m.radial_segments = 12
	m.rings = 1
	m.material = mat
	return m

func _make_canopy_mesh(mat: Material) -> SphereMesh:
	var m: SphereMesh = SphereMesh.new()
	m.radius = 2.1
	m.height = 3.4
	m.radial_segments = 10
	m.rings = 5
	m.material = mat
	return m

func _create_fallback_facades() -> Array[ShaderMaterial]:
	var shader: Shader = load("res://assets/shaders/building_facade.gdshader") as Shader
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = shader
	return [mat]

func _create_fallback_materials() -> Dictionary:
	var glazing: StandardMaterial3D = StandardMaterial3D.new()
	glazing.albedo_color = Color(0.19, 0.31, 0.33)
	glazing.roughness = 0.13
	glazing.metallic = 0.38
	var panel: ShaderMaterial = ShaderMaterial.new()
	panel.shader = preload("res://assets/shaders/city_sign.gdshader")
	panel.set_shader_parameter("panels", preload("res://assets/textures/city_signs.png"))
	var beacon: ShaderMaterial = ShaderMaterial.new()
	beacon.shader = preload("res://assets/shaders/aviation_light.gdshader")

	var road_mat: ShaderMaterial = ShaderMaterial.new()
	road_mat.shader = load("res://assets/shaders/road_surface.gdshader") as Shader
	road_mat.set_shader_parameter("wetness", 0.0)

	var sidewalk_mat: ShaderMaterial = ShaderMaterial.new()
	sidewalk_mat.shader = road_mat.shader
	sidewalk_mat.set_shader_parameter("sidewalk", true)

	var alley_mat: StandardMaterial3D = StandardMaterial3D.new()
	alley_mat.albedo_color = Color(0.16, 0.17, 0.19)
	alley_mat.roughness = 0.94

	var concrete_mat: StandardMaterial3D = StandardMaterial3D.new()
	concrete_mat.albedo_color = Color(0.28, 0.30, 0.34)
	concrete_mat.roughness = 0.85

	var lane_yellow: StandardMaterial3D = StandardMaterial3D.new()
	lane_yellow.albedo_color = Color(0.88, 0.68, 0.18)
	lane_yellow.roughness = 0.7

	var lane_white: StandardMaterial3D = StandardMaterial3D.new()
	lane_white.albedo_color = Color(0.86, 0.86, 0.88)
	lane_white.roughness = 0.7

	var lawn_mat: StandardMaterial3D = StandardMaterial3D.new()
	lawn_mat.albedo_color = Color(0.16, 0.42, 0.18)
	lawn_mat.roughness = 0.95

	var trunk_mat: StandardMaterial3D = StandardMaterial3D.new()
	trunk_mat.albedo_color = Color(0.32, 0.21, 0.14)
	trunk_mat.roughness = 0.9

	var foliage_mat: StandardMaterial3D = StandardMaterial3D.new()
	foliage_mat.albedo_color = Color(0.14, 0.48, 0.22)
	foliage_mat.roughness = 0.85

	var bench_mat: StandardMaterial3D = StandardMaterial3D.new()
	bench_mat.albedo_color = Color(0.40, 0.26, 0.16)
	bench_mat.roughness = 0.8

	var metal_prop: StandardMaterial3D = StandardMaterial3D.new()
	metal_prop.albedo_color = Color(0.45, 0.48, 0.52)
	metal_prop.metallic = 0.65
	metal_prop.roughness = 0.45

	var water_tower: StandardMaterial3D = StandardMaterial3D.new()
	water_tower.albedo_color = Color(0.46, 0.32, 0.22)
	water_tower.roughness = 0.82

	var helipad: StandardMaterial3D = StandardMaterial3D.new()
	helipad.albedo_color = Color(0.22, 0.25, 0.30)
	helipad.emission_enabled = true
	helipad.emission = Color(0.95, 0.72, 0.22)
	helipad.emission_energy_multiplier = 0.25

	var lamp_pole: StandardMaterial3D = StandardMaterial3D.new()
	lamp_pole.albedo_color = Color(0.15, 0.16, 0.18)
	lamp_pole.metallic = 0.75
	lamp_pole.roughness = 0.38

	var lamp_glow: StandardMaterial3D = StandardMaterial3D.new()
	lamp_glow.albedo_color = Color(1.0, 0.88, 0.62)
	lamp_glow.emission_enabled = true
	lamp_glow.emission = Color(1.0, 0.84, 0.52)
	lamp_glow.emission_energy_multiplier = 2.0

	var awning: StandardMaterial3D = StandardMaterial3D.new()
	awning.albedo_color = Color(0.28, 0.08, 0.06)
	awning.roughness = 0.62

	var neon: StandardMaterial3D = StandardMaterial3D.new()
	neon.albedo_color = Color(0.05, 0.35, 0.42)
	neon.emission_enabled = true
	neon.emission = Color(0.05, 0.88, 1.0)
	neon.emission_energy_multiplier = 3.8

	var signal_material: ShaderMaterial = ShaderMaterial.new()
	signal_material.shader = preload("res://assets/shaders/traffic_signal.gdshader")

	var hydrant: StandardMaterial3D = StandardMaterial3D.new()
	hydrant.albedo_color = Color(0.62, 0.07, 0.045)
	hydrant.metallic = 0.6
	hydrant.roughness = 0.38

	var bin: StandardMaterial3D = StandardMaterial3D.new()
	bin.albedo_color = Color(0.08, 0.10, 0.11)
	bin.roughness = 0.78

	return {
		"road": road_mat,
		"sidewalk": sidewalk_mat,
		"alley": alley_mat,
		"concrete": concrete_mat,
		"lane_yellow": lane_yellow,
		"lane_white": lane_white,
		"lawn": lawn_mat,
		"trunk": trunk_mat,
		"foliage": foliage_mat,
		"bench": bench_mat,
		"metal_prop": metal_prop,
		"water_tower": water_tower,
		"helipad": helipad,
		"lamp_pole": lamp_pole,
		"lamp_glow": lamp_glow,
		"awning": awning,
		"shop_glass": glazing,
		"sign_panel": panel,
		"beacon": beacon,
		"neon": neon,
		"signal": signal_material,
		"hydrant": hydrant,
		"bin": bin,
	}
