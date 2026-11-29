class_name StateSwinging
extends MovementState

## Pendulum web-swinging state with swing jump, release boost, and corner collision handling.

func enter(_prev_state: StringName, _data: Dictionary = {}) -> void:
	if player != null:
		player.is_swinging = true
		player.coyote_timer = 0.0

func exit(_next_state: StringName) -> void:
	if player != null:
		player.is_swinging = false

func handle_input(_delta: float) -> StringName:
	if player == null or player.input_handler == null or player.swing_controller == null:
		return &""

	if player.input_handler.consume_buffered(&"jump"):
		player.swing_controller.perform_swing_jump(player)
		machine.set_next_data({ "from_swing": true })
		return MovementStateMachine.STATE_JUMPING

	if player.input_handler.is_dive_bomb_held and not player.input_handler.is_swing_held:
		player.swing_controller.end_swing(player.velocity)
		player.begin_dive_bomb()
		return MovementStateMachine.STATE_FALLING

	if player.input_handler.consume_buffered(&"web_zip") and player.can_web_zip() and player.has_zip_target:
		player.swing_controller.end_swing(player.velocity)
		machine.set_next_data({ "target": player.current_zip_target })
		return MovementStateMachine.STATE_WEB_ZIPPING

	if not player.input_handler.is_swing_held:
		player.swing_controller.release_swing(player)
		return MovementStateMachine.STATE_FALLING

	return &""

func physics_update(delta: float) -> StringName:
	if player == null or player.swing_controller == null:
		return MovementStateMachine.STATE_FALLING

	var pre_impact_fall: float = maxf(0.0, -player.velocity.y)
	player.swing_controller.step_swing_physics(player, delta)
	player.move_and_slide()

	var horiz: Vector3 = Vector3(player.velocity.x, 0.0, player.velocity.z)
	if horiz.length_squared() > 0.25:
		player.update_facing_direction(horiz, delta)

	if player.is_on_floor():
		player.end_dive_bomb()
		player.last_fall_speed = pre_impact_fall
		player.swing_controller.end_swing(player.velocity)
		machine.set_next_data({ "impact_speed": pre_impact_fall })
		return MovementStateMachine.STATE_LANDING

	if player.is_on_wall():
		var wall_normal: Vector3 = player.get_wall_normal()
		var flat_normal: Vector3 = Vector3(wall_normal.x, 0.0, wall_normal.z)
		if flat_normal.length_squared() > 0.001:
			flat_normal = flat_normal.normalized()
		var tangent_vel: Vector3 = player.velocity - wall_normal * player.velocity.dot(wall_normal)

		if player.wall_controller != null \
				and player.wall_controller.is_valid_wall_normal(wall_normal) \
				and player.wall_controller.can_attach() \
				and tangent_vel.length() >= player.wall_config.min_wall_run_speed:
			player.swing_controller.end_swing(player.velocity)
			machine.set_next_data({ "wall_normal": flat_normal })
			return MovementStateMachine.STATE_WALL_RUNNING
		else:
			# Detach cleanly off the corner without snagging.
			player.velocity += wall_normal * 4.5
			player.swing_controller.end_swing(player.velocity)
			return MovementStateMachine.STATE_FALLING

	return &""
