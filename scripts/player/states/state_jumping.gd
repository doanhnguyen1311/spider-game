class_name StateJumping
extends MovementState

## Ascending airborne state supporting standard, sprint, wall, and swing jumps.

var _air_time: float = 0.0

func enter(_prev_state: StringName, data: Dictionary = {}) -> void:
	_air_time = 0.0
	if player == null:
		return

	player.coyote_timer = 0.0
	var from_swing: bool = bool(data.get("from_swing", false))
	var from_wall: bool = bool(data.get("from_wall", false))

	if not from_swing and not from_wall:
		player.velocity.y = player.movement_config.jump_velocity
		if bool(data.get("from_sprint", false)) and player.input_handler != null:
			var move_dir: Vector3 = player.input_handler.get_world_move_direction()
			if move_dir.length_squared() > 0.001:
				var horiz: Vector3 = Vector3(player.velocity.x, 0.0, player.velocity.z)
				horiz += move_dir.normalized() * player.movement_config.sprint_jump_forward_boost
				var max_horiz: float = player.movement_config.sprint_speed + player.movement_config.sprint_jump_forward_boost
				if horiz.length() > max_horiz:
					horiz = horiz.normalized() * max_horiz
				player.velocity.x = horiz.x
				player.velocity.z = horiz.z

func handle_input(_delta: float) -> StringName:
	if player == null or player.input_handler == null:
		return &""

	if player.input_handler.is_dive_bomb_held:
		player.begin_dive_bomb()

	if player.input_handler.consume_buffered(&"web_zip") and player.can_web_zip() and player.has_zip_target:
		machine.set_next_data({ "target": player.current_zip_target })
		return MovementStateMachine.STATE_WEB_ZIPPING

	if player.input_handler.is_swing_held and _air_time > 0.1 and player.swing_controller != null:
		var space_state: PhysicsDirectSpaceState3D = player.get_world_3d().direct_space_state
		var anchor_data: Dictionary = player.swing_controller.find_anchor(
			player.global_position + Vector3(0.0, 1.2, 0.0),
			player.get_aim_forward_flat(),
			space_state,
			[player.get_rid()]
		)
		if bool(anchor_data.get("found", false)):
			player.swing_controller.begin_swing(player, anchor_data)
			return MovementStateMachine.STATE_SWINGING

	if player.input_handler.consume_buffered(&"trick") and player.can_perform_trick():
		player.perform_air_trick()

	return &""

func physics_update(delta: float) -> StringName:
	if player == null:
		return &""

	_air_time += delta
	player.step_dive_bomb(delta)
	var move_dir: Vector3 = player.input_handler.get_world_move_direction() if player.input_handler != null else Vector3.ZERO
	var horiz: Vector3 = Vector3(player.velocity.x, 0.0, player.velocity.z)

	if move_dir.length_squared() > 0.001:
		var target_speed: float = maxf(horiz.length(), player.movement_config.sprint_speed)
		horiz = horiz.move_toward(move_dir * target_speed, player.movement_config.air_accel * delta)
		player.update_facing_direction(horiz, delta)
	else:
		horiz *= maxf(0.0, 1.0 - player.movement_config.air_drag * delta)

	player.velocity.x = horiz.x
	player.velocity.z = horiz.z
	player.velocity.y = maxf(player.velocity.y - player.movement_config.gravity * delta, -player.movement_config.max_fall_speed)

	var pre_impact_fall: float = maxf(0.0, -player.velocity.y)
	player.move_and_slide()

	if _air_time > 0.1 and player.wall_controller != null and player.wall_controller.can_attach():
		var wall_normal: Vector3 = _check_wall_attach(move_dir)
		if wall_normal != Vector3.ZERO:
			var tangent_vel: Vector3 = player.velocity - wall_normal * player.velocity.dot(wall_normal)
			if player.input_handler != null and (player.input_handler.is_sprint_held or tangent_vel.length() >= player.wall_config.min_wall_run_speed):
				machine.set_next_data({ "wall_normal": wall_normal })
				return MovementStateMachine.STATE_WALL_RUNNING
			elif move_dir.dot(-wall_normal) > 0.35:
				machine.set_next_data({ "wall_normal": wall_normal })
				return MovementStateMachine.STATE_WALL_CLIMBING

	if _air_time > 0.06 and player.is_on_floor():
		player.end_dive_bomb()
		player.last_fall_speed = pre_impact_fall
		machine.set_next_data({ "impact_speed": pre_impact_fall })
		return MovementStateMachine.STATE_LANDING

	if player.velocity.y <= 0.0:
		return MovementStateMachine.STATE_FALLING

	return &""

func _check_wall_attach(move_dir: Vector3) -> Vector3:
	if player.is_on_wall():
		var n: Vector3 = player.get_wall_normal()
		if player.wall_controller.is_valid_wall_normal(n):
			var flat_n: Vector3 = Vector3(n.x, 0.0, n.z).normalized()
			if move_dir.length_squared() > 0.01 and move_dir.dot(-flat_n) > 0.25:
				return flat_n
			var horiz: Vector3 = Vector3(player.velocity.x, 0.0, player.velocity.z)
			if horiz.length() >= player.wall_config.min_wall_run_speed:
				return flat_n
	return Vector3.ZERO
