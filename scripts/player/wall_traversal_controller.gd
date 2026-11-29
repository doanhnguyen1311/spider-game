class_name WallTraversalController
extends Node

## Multi-ray wall detection, attach cooldown, and rooftop ledge mantle solver.

@export var wall_config: WallConfig = preload("res://resources/default_wall_config.tres")

var detach_cooldown_timer: float = 0.0

func setup(p_config: WallConfig) -> void:
	if p_config != null:
		wall_config = p_config

func tick(delta: float) -> void:
	if detach_cooldown_timer > 0.0:
		detach_cooldown_timer = maxf(0.0, detach_cooldown_timer - delta)

func start_detach_cooldown() -> void:
	if wall_config != null:
		detach_cooldown_timer = wall_config.wall_detach_cooldown
	else:
		detach_cooldown_timer = 0.22

func can_attach() -> bool:
	return detach_cooldown_timer <= 0.0

func is_valid_wall_normal(normal: Vector3) -> bool:
	if normal.length_squared() < 0.001:
		return false
	return absf(normal.y) < wall_config.max_wall_normal_y

func detect_wall(
	origin: Vector3,
	forward_dir: Vector3,
	right_dir: Vector3,
	space_state: PhysicsDirectSpaceState3D,
	exclude_rids: Array[RID] = []
) -> Dictionary:
	if space_state == null or wall_config == null:
		return { "hit": false }

	var fwd: Vector3 = Vector3(forward_dir.x, 0.0, forward_dir.z).normalized()
	if fwd.length_squared() < 0.001:
		fwd = Vector3.FORWARD
	var right: Vector3 = Vector3(right_dir.x, 0.0, right_dir.z).normalized()
	if right.length_squared() < 0.001:
		right = Vector3.RIGHT

	var probes: Array[Dictionary] = [
		{ "offset": Vector3(0.0, 1.05, 0.0), "dir": fwd, "side": &"front" },
		{ "offset": Vector3(0.0, 0.35, 0.0), "dir": fwd, "side": &"front" },
		{ "offset": Vector3(0.0, 1.65, 0.0), "dir": fwd, "side": &"front" },
		{ "offset": Vector3(0.0, 1.05, 0.0), "dir": -right, "side": &"left" },
		{ "offset": Vector3(0.0, 1.05, 0.0), "dir": right, "side": &"right" },
	]

	for probe: Dictionary in probes:
		var start_pos: Vector3 = origin + (probe["offset"] as Vector3)
		var dir: Vector3 = probe["dir"] as Vector3
		var end_pos: Vector3 = start_pos + dir * wall_config.wall_probe_distance
		var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
			start_pos,
			end_pos,
			PhysicsLayers.MASK_WEB_ATTACH,
			exclude_rids
		)
		var hit: Dictionary = space_state.intersect_ray(query)
		if hit.is_empty():
			continue
		var normal: Vector3 = hit["normal"]
		if is_valid_wall_normal(normal):
			return {
				"hit": true,
				"normal": Vector3(normal.x, 0.0, normal.z).normalized(),
				"position": hit["position"],
				"side": probe["side"],
			}

	return { "hit": false }

func probe_wall_along_normal(
	origin: Vector3,
	wall_normal: Vector3,
	space_state: PhysicsDirectSpaceState3D,
	exclude_rids: Array[RID] = []
) -> Dictionary:
	var result: Dictionary = {
		"feet_hit": false,
		"chest_hit": false,
		"head_hit": false,
		"normal": wall_normal,
		"chest_pos": Vector3.ZERO,
	}
	if space_state == null or wall_config == null:
		return result

	var into_wall: Vector3 = Vector3(-wall_normal.x, 0.0, -wall_normal.z).normalized()
	if into_wall.length_squared() < 0.001:
		return result

	var ray_len: float = wall_config.wall_probe_distance + 0.35
	var feet_hit: Dictionary = _cast_wall_ray(origin + Vector3(0.0, 0.28, 0.0), into_wall, ray_len, space_state, exclude_rids)
	var chest_hit: Dictionary = _cast_wall_ray(origin + Vector3(0.0, 1.05, 0.0), into_wall, ray_len, space_state, exclude_rids)
	var head_hit: Dictionary = _cast_wall_ray(origin + Vector3(0.0, 1.82, 0.0), into_wall, ray_len + 0.15, space_state, exclude_rids)

	result["feet_hit"] = not feet_hit.is_empty()
	result["chest_hit"] = not chest_hit.is_empty()
	result["head_hit"] = not head_hit.is_empty()

	if not chest_hit.is_empty():
		var n: Vector3 = chest_hit["normal"]
		if is_valid_wall_normal(n):
			result["normal"] = Vector3(n.x, 0.0, n.z).normalized()
		result["chest_pos"] = chest_hit["position"]
	elif not feet_hit.is_empty():
		var n: Vector3 = feet_hit["normal"]
		if is_valid_wall_normal(n):
			result["normal"] = Vector3(n.x, 0.0, n.z).normalized()

	return result

func check_ledge_mantle(
	origin: Vector3,
	wall_normal: Vector3,
	space_state: PhysicsDirectSpaceState3D,
	exclude_rids: Array[RID] = []
) -> Dictionary:
	if space_state == null or wall_config == null:
		return { "can_mantle": false }

	var into_wall: Vector3 = Vector3(-wall_normal.x, 0.0, -wall_normal.z).normalized()
	if into_wall.length_squared() < 0.001:
		return { "can_mantle": false }

	var ray_len: float = wall_config.wall_probe_distance + 0.4
	var chest_hit: Dictionary = _cast_wall_ray(origin + Vector3(0.0, 1.05, 0.0), into_wall, ray_len, space_state, exclude_rids)
	if chest_hit.is_empty():
		return { "can_mantle": false }

	var head_hit: Dictionary = _cast_wall_ray(origin + Vector3(0.0, 1.85, 0.0), into_wall, ray_len + 0.25, space_state, exclude_rids)
	if not head_hit.is_empty():
		return { "can_mantle": false }

	var chest_pos: Vector3 = chest_hit["position"]
	var top_probe_xz: Vector3 = Vector3(chest_pos.x, origin.y + 2.35, chest_pos.z) + into_wall * 0.65
	var top_query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		top_probe_xz,
		top_probe_xz + Vector3.DOWN * 1.9,
		PhysicsLayers.MASK_WEB_ATTACH | PhysicsLayers.LAYER_WORLD,
		exclude_rids
	)
	var roof_hit: Dictionary = space_state.intersect_ray(top_query)
	if roof_hit.is_empty():
		return { "can_mantle": false }

	var roof_normal: Vector3 = roof_hit["normal"]
	if roof_normal.y < 0.65:
		return { "can_mantle": false }

	var roof_pos: Vector3 = roof_hit["position"]
	if roof_pos.y <= origin.y + 0.35 or roof_pos.y > origin.y + 2.15:
		return { "can_mantle": false }

	return {
		"can_mantle": true,
		"target_position": roof_pos + Vector3(0.0, 0.06, 0.0),
		"wall_normal": wall_normal,
	}

func _cast_wall_ray(
	start_pos: Vector3,
	dir: Vector3,
	length: float,
	space_state: PhysicsDirectSpaceState3D,
	exclude_rids: Array[RID]
) -> Dictionary:
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		start_pos,
		start_pos + dir * length,
		PhysicsLayers.MASK_WEB_ATTACH,
		exclude_rids
	)
	return space_state.intersect_ray(query)
