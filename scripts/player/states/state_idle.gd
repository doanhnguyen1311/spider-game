class_name StateIdle
extends MovementState

## Grounded standing state with smooth deceleration and transition into movement, jump, or zip.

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
		machine.set_next_data({ "from_sprint": false })
		return MovementStateMachine.STATE_JUMPING

	var move_dir: Vector3 = player.input_handler.get_world_move_direction()
	if move_dir.length_squared() > 0.001:
		return MovementStateMachine.STATE_RUNNING

	return &""

func physics_update(delta: float) -> StringName:
	if player == null:
		return &""

	var horiz: Vector3 = Vector3(player.velocity.x, 0.0, player.velocity.z)
	horiz = horiz.move_toward(Vector3.ZERO, player.movement_config.ground_decel * delta)
	player.velocity.x = horiz.x
	player.velocity.z = horiz.z

	if player.is_on_floor():
		player.coyote_timer = player.movement_config.coyote_time
		player.velocity.y = maxf(player.velocity.y, -2.0)
	else:
		player.velocity.y = maxf(player.velocity.y - player.movement_config.gravity * delta, -player.movement_config.max_fall_speed)

	player.move_and_slide()

	if not player.is_on_floor():
		return MovementStateMachine.STATE_FALLING

	return &""
