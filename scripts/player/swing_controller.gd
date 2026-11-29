class_name SwingController
extends Node

## Smart web anchor finder, web-zip target finder, and pendulum physics solver.

@export var swing_config: SwingConfig = preload("res://resources/default_swing_config.tres")

var events: GameEvents
var is_swinging: bool = false
var current_anchor: Vector3 = Vector3.ZERO
var current_anchor_normal: Vector3 = Vector3.ZERO
var rope_length: float = 0.0
var hand_side: int = 1

var _last_hand_side: int = -1

func setup(p_config: SwingConfig, p_events: GameEvents) -> void:
	if p_config != null:
		swing_config = p_config
	events = p_events

func set_events(p_events: GameEvents) -> void:
	events = p_events

func find_anchor(
	origin: Vector3,
	forward_dir: Vector3,
	space_state: PhysicsDirectSpaceState3D,
	exclude_rids: Array[RID] = []
) -> Dictionary:
	if space_state == null or swing_config == null:
		return { "found": false }

	var forward_flat: Vector3 = Vector3(forward_dir.x, 0.0, forward_dir.z)
	if forward_flat.length_squared() < 0.0001:
		forward_flat = Vector3.FORWARD
	else:
		forward_flat = forward_flat.normalized()
	var right_flat: Vector3 = forward_flat.cross(Vector3.UP).normalized()

	var ray_count: int = maxi(swing_config.search_ray_count, 3)
	var spread_rad: float = deg_to_rad(swing_config.search_spread_angle_deg)
	var base_up_rad: float = deg_to_rad(swing_config.search_up_angle_deg)
	var pitch_offsets: Array[float] = [0.0, -0.18, 0.22]

	var best_score: float = -INF
	var best_result: Dictionary = { "found": false }
	var preferred_side: int = -_last_hand_side

	for i: int in range(ray_count):
		var t: float = 0.0
		if ray_count > 1:
			t = (float(i) / float(ray_count - 1)) * 2.0 - 1.0
		var yaw_offset: float = t * spread_rad
		var pitch_angle: float = clampf(base_up_rad + pitch_offsets[i % pitch_offsets.size()], 0.22, 1.15)

		var horiz_dir: Vector3 = forward_flat.rotated(Vector3.UP, yaw_offset)
		var ray_dir: Vector3 = (horiz_dir * cos(pitch_angle) + Vector3.UP * sin(pitch_angle)).normalized()
		var ray_end: Vector3 = origin + ray_dir * swing_config.max_anchor_distance

		var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
			origin,
			ray_end,
			PhysicsLayers.MASK_WEB_ATTACH,
			exclude_rids
		)
		var hit: Dictionary = space_state.intersect_ray(query)
		if hit.is_empty():
			continue

		var hit_pos: Vector3 = hit["position"]
		var hit_normal: Vector3 = hit["normal"]
		var to_anchor: Vector3 = hit_pos - origin
		var dist: float = to_anchor.length()

		if dist < swing_config.min_anchor_distance or dist > swing_config.max_anchor_distance:
			continue
		if hit_pos.y <= origin.y + swing_config.min_anchor_height_offset:
			continue

		var dir_to_anchor: Vector3 = to_anchor / dist
		var forward_dot: float = dir_to_anchor.dot(forward_flat)
		if forward_dot <= swing_config.min_forward_dot:
			continue

		var lateral_dot: float = dir_to_anchor.dot(right_flat)
		var side: int = 1 if lateral_dot >= 0.0 else -1
		if absf(lateral_dot) < 0.06:
			side = preferred_side

		var height_norm: float = clampf((hit_pos.y - origin.y) / maxf(swing_config.max_anchor_distance * 0.65, 1.0), 0.0, 1.0)
		var dist_mid: float = (swing_config.min_anchor_distance + swing_config.max_anchor_distance) * 0.45
		var dist_score: float = 1.0 - clampf(absf(dist - dist_mid) / swing_config.max_anchor_distance, 0.0, 1.0)
		var hand_bonus: float = 0.18 if side == preferred_side else 0.0
		var score: float = forward_dot * 1.45 + height_norm * 0.75 + dist_score * 0.4 + hand_bonus

		if score > best_score:
			best_score = score
			best_result = {
				"found": true,
				"position": hit_pos,
				"normal": hit_normal,
				"hand_side": side,
				"distance": dist,
			}

	return best_result

func find_zip_target(
	origin: Vector3,
	aim_dir: Vector3,
	space_state: PhysicsDirectSpaceState3D,
	exclude_rids: Array[RID] = []
) -> Dictionary:
	if space_state == null or swing_config == null:
		return { "found": false }

	var dir_norm: Vector3 = aim_dir.normalized()
	if dir_norm.length_squared() < 0.001:
		dir_norm = Vector3.FORWARD

	var cam_right: Vector3 = dir_norm.cross(Vector3.UP)
	if cam_right.length_squared() < 0.001:
		cam_right = Vector3.RIGHT
	else:
		cam_right = cam_right.normalized()
	var cam_up: Vector3 = cam_right.cross(dir_norm).normalized()

	var sample_offsets: Array[Vector2] = [
		Vector2(0.0, 0.0),
		Vector2(0.0, 0.10),
		Vector2(0.0, 0.20),
		Vector2(-0.12, 0.06),
		Vector2(0.12, 0.06),
		Vector2(-0.22, 0.14),
		Vector2(0.22, 0.14),
		Vector2(0.0, -0.08),
	]

	var best_score: float = -INF
	var best_result: Dictionary = { "found": false }

	for offset: Vector2 in sample_offsets:
		var sample_dir: Vector3 = (dir_norm + cam_right * offset.x + cam_up * offset.y).normalized()
		var ray_end: Vector3 = origin + sample_dir * swing_config.web_zip_range
		var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
			origin,
			ray_end,
			PhysicsLayers.MASK_WEB_ZIP,
			exclude_rids
		)
		var hit: Dictionary = space_state.intersect_ray(query)
		if hit.is_empty():
			continue

		var hit_pos: Vector3 = hit["position"]
		var hit_normal: Vector3 = hit["normal"]
		var to_hit: Vector3 = hit_pos - origin
		var dist: float = to_hit.length()
		if dist < 4.0 or dist > swing_config.web_zip_range:
			continue

		if hit_normal.y > 0.75 and hit_pos.y <= origin.y - 0.5 and dist < 14.0:
			continue

		var alignment: float = (to_hit / dist).dot(dir_norm)
		if alignment < 0.72:
			continue

		var final_pos: Vector3 = hit_pos + hit_normal * 0.65
		var is_ledge: bool = hit_normal.y > 0.70 and bool((hit["collider"] as CollisionObject3D).collision_layer & PhysicsLayers.LAYER_BUILDING)

		# Prefer snapping to a rooftop ledge just above a wall hit.
		if absf(hit_normal.y) < 0.45:
			var ledge_probe_start: Vector3 = hit_pos - hit_normal * 0.65 + Vector3.UP * 2.2
			var ledge_probe_end: Vector3 = ledge_probe_start + Vector3.DOWN * 2.6
			var ledge_query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
				ledge_probe_start,
				ledge_probe_end,
				PhysicsLayers.MASK_WEB_ZIP,
				exclude_rids
			)
			var ledge_hit: Dictionary = space_state.intersect_ray(ledge_query)
			if not ledge_hit.is_empty():
				var ledge_normal: Vector3 = ledge_hit["normal"]
				if ledge_normal.y > 0.65:
					var ledge_pos: Vector3 = ledge_hit["position"]
					final_pos = ledge_pos + Vector3.UP * 0.45
					is_ledge = true

		var ledge_bonus: float = 0.25 if is_ledge else 0.0
		var dist_factor: float = 1.0 - (dist / swing_config.web_zip_range) * 0.2
		var score: float = alignment * 1.5 + ledge_bonus + dist_factor * 0.3

		if score > best_score:
			best_score = score
			best_result = {
				"found": true,
				"position": final_pos,
				"normal": hit_normal,
				"is_ledge": is_ledge,
				"distance": dist,
			}

	return best_result

func begin_swing(player: PlayerController, anchor_data: Dictionary) -> void:
	is_swinging = true
	current_anchor = anchor_data["position"]
	current_anchor_normal = anchor_data.get("normal", Vector3.DOWN)
	hand_side = int(anchor_data.get("hand_side", 1))
	_last_hand_side = hand_side

	var player_center: Vector3 = player.global_position + Vector3(0.0, 1.0, 0.0)
	var dist: float = (player_center - current_anchor).length()
	rope_length = clampf(dist * 0.96, swing_config.min_rope_length, swing_config.max_anchor_distance)

	player.is_swinging = true
	player.swing_anchor = current_anchor
	player.swing_hand_side = hand_side
	if player.is_dive_bombing and player.velocity.y < -22.0:
		var street_probe: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(player_center, player_center + Vector3.DOWN * 16.0, PhysicsLayers.LAYER_WORLD, [player.get_rid()])
		if not player.get_world_3d().direct_space_state.intersect_ray(street_probe).is_empty():
			var horizontal: Vector3 = player.velocity.slide(Vector3.UP)
			var heading: Vector3 = horizontal.normalized() if horizontal.length_squared() > 1.0 else player.get_aim_forward_flat()
			var speed: float = minf(swing_config.max_swing_speed, horizontal.length() + absf(player.velocity.y) * 0.88)
			player.velocity = heading * speed + Vector3.UP * 3.5
			if player.camera_rig != null:
				player.camera_rig.add_trauma(0.22)
	player.end_dive_bomb()
	player.rope_length = rope_length

	if events != null:
		events.swing_started.emit(current_anchor, hand_side)

func step_swing_physics(player: PlayerController, delta: float) -> void:
	if not is_swinging or player == null or swing_config == null:
		return

	var vel: Vector3 = player.velocity
	vel.y -= swing_config.swing_gravity * delta
	vel *= maxf(0.0, 1.0 - swing_config.air_resistance * delta)

	var anchor_origin: Vector3 = player.global_position + Vector3(0.0, 1.0, 0.0)
	var to_player: Vector3 = anchor_origin - current_anchor
	var dist: float = to_player.length()
	var radial_dir: Vector3 = to_player / maxf(dist, 0.001)

	# Ground-skim reel-in assist to avoid scraping the street at the arc nadir.
	var space_state: PhysicsDirectSpaceState3D = player.get_world_3d().direct_space_state
	if space_state != null:
		var ground_end: Vector3 = player.global_position + Vector3.DOWN * (swing_config.ground_clearance + 1.0)
		var ground_query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
			player.global_position + Vector3(0.0, 0.2, 0.0),
			ground_end,
			PhysicsLayers.MASK_PLAYER_COLLISION,
			[player.get_rid()]
		)
		var ground_hit: Dictionary = space_state.intersect_ray(ground_query)
		if not ground_hit.is_empty():
			var hit_pos: Vector3 = ground_hit["position"]
			var clearance: float = player.global_position.y - hit_pos.y
			if clearance < swing_config.ground_clearance:
				rope_length = maxf(swing_config.min_rope_length, rope_length - swing_config.rope_reel_rate * delta)
				if vel.y < 1.5:
					vel.y += (swing_config.ground_clearance - clearance) * 14.0 * delta

	# Tangential pumping and lateral steering from WASD.
	var move_dir: Vector3 = player.input_handler.get_world_move_direction()
	if move_dir.length_squared() > 0.001:
		var yaw: float = player.camera_yaw
		var forward_flat: Vector3 = Vector3(-sin(yaw), 0.0, -cos(yaw)).normalized()
		var right_flat: Vector3 = Vector3(cos(yaw), 0.0, -sin(yaw)).normalized()

		var forward_amount: float = move_dir.dot(forward_flat)
		var side_amount: float = move_dir.dot(right_flat)

		var forward_tangent: Vector3 = forward_flat - radial_dir * forward_flat.dot(radial_dir)
		if forward_tangent.length_squared() > 0.0001:
			forward_tangent = forward_tangent.normalized()
			vel += forward_tangent * (forward_amount * swing_config.pump_acceleration * delta)

		var side_tangent: Vector3 = right_flat - radial_dir * right_flat.dot(radial_dir)
		if side_tangent.length_squared() > 0.0001:
			side_tangent = side_tangent.normalized()
			vel += side_tangent * (side_amount * swing_config.lateral_steer_accel * delta)

	# Rope constraint: cancel outward radial velocity while keeping 100% tangential momentum.
	if dist >= rope_length:
		var v_rad: float = vel.dot(radial_dir)
		if v_rad > 0.0:
			vel -= radial_dir * v_rad
		var stretch: float = dist - rope_length
		if stretch > 0.02:
			vel -= radial_dir * minf(stretch * 8.0, 12.0)

	var speed: float = vel.length()
	if speed > swing_config.max_swing_speed:
		vel = (vel / speed) * swing_config.max_swing_speed

	player.velocity = vel
	player.rope_length = rope_length

func release_swing(player: PlayerController) -> void:
	if player == null:
		return
	var vel: Vector3 = player.velocity
	var horiz: Vector3 = Vector3(vel.x, 0.0, vel.z)
	var forward_dir: Vector3 = horiz.normalized() if horiz.length_squared() > 0.1 else Vector3(-sin(player.camera_yaw), 0.0, -cos(player.camera_yaw)).normalized()

	if vel.y >= -2.5:
		vel.y += swing_config.release_up_boost
	vel += forward_dir * swing_config.release_forward_boost

	player.velocity = vel
	end_swing(vel)

func perform_swing_jump(player: PlayerController) -> void:
	if player == null:
		return
	var vel: Vector3 = player.velocity
	var horiz: Vector3 = Vector3(vel.x, 0.0, vel.z)
	var forward_dir: Vector3 = horiz.normalized() if horiz.length_squared() > 0.1 else Vector3(-sin(player.camera_yaw), 0.0, -cos(player.camera_yaw)).normalized()

	vel.y = maxf(vel.y + swing_config.swing_jump_up_velocity * 0.5, swing_config.swing_jump_up_velocity)
	vel += forward_dir * swing_config.swing_jump_forward_boost

	player.velocity = vel
	end_swing(vel)

func end_swing(release_velocity: Vector3) -> void:
	if not is_swinging:
		return
	is_swinging = false
	var parent_player: PlayerController = get_parent() as PlayerController
	if parent_player != null:
		parent_player.is_swinging = false
	if events != null:
		events.swing_ended.emit(release_velocity)
