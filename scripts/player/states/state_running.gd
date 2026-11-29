class_name StateRunning
extends MovementState

## Grounded walk/sprint state with sprint-into-wall-run transitions.

func enter(_prev_state: StringName, _data: Dictionary = {}) -> void:
	if player != null and player.is_on_floor():
		player.coyote_timer = player.movement_config.coyote_time

func handle_input(_delta: float) -> StringName:
	if player == null or player.input_handler == null:
		return &""

	if player.input_handler.consume_buffered(&"web_zip") and player.can_web_zip() and player.has_zip_target:
		machine.set_next_data({ "target": player.current_zip_target })
		return MovementStateMachine.STATE_WEB_ZIPPING

	if player.input_handler.consume_buffered(&"jump") and (player.is_on_floor() or player.coyote_timer > 0.0):
		machine.set_next_data({ "from_sprint": player.input_handler.is_sprint_held })
		return MovementStateMachine.STATE_JUMPING

	return &""

func physics_update(delta: float) -> StringName:
	if player == null or player.input_handler == null:
		return &""

	var move_dir: Vector3 = player.input_handler.get_world_move_direction()
	var target_speed: float = player.movement_config.sprint_speed if player.input_handler.is_sprint_held else player.movement_config.walk_speed
	var horiz: Vector3 = Vector3(player.velocity.x, 0.0, player.velocity.z)

	if move_dir.length_squared() > 0.001:
		horiz = horiz.move_toward(move_dir * target_speed, player.movement_config.ground_accel * delta)
		player.update_facing_direction(horiz, delta)
	else:
		horiz = horiz.move_toward(Vector3.ZERO, player.movement_config.ground_decel * delta)

	player.velocity.x = horiz.x
	player.velocity.z = horiz.z

	if player.is_on_floor():
		player.coyote_timer = player.movement_config.coyote_time
		player.velocity.y = maxf(player.velocity.y, -2.0)
	else:
		player.velocity.y = maxf(player.velocity.y - player.movement_config.gravity * delta, -player.movement_config.max_fall_speed)

	player.move_and_slide()

	if player.is_on_wall() and player.wall_controller != null and player.wall_controller.can_attach():
		var wall_normal: Vector3 = player.get_wall_normal()
		if player.wall_controller.is_valid_wall_normal(wall_normal):
			var flat_normal: Vector3 = Vector3(wall_normal.x, 0.0, wall_normal.z).normalized()
			if move_dir.dot(-flat_normal) > 0.45 and player.input_handler.is_sprint_held:
				machine.set_next_data({ "wall_normal": flat_normal })
				return MovementStateMachine.STATE_WALL_RUNNING

	if not player.is_on_floor():
		return MovementStateMachine.STATE_FALLING

	if move_dir.length_squared() < 0.001 and Vector3(player.velocity.x, 0.0, player.velocity.z).length() < 0.25:
		return MovementStateMachine.STATE_IDLE

	return &""
