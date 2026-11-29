class_name StateLanding
extends MovementState

## Landing recovery state with momentum-preserving parkour roll on heavy impacts.

var _is_roll: bool = false
var _timer: float = 0.0
var _roll_velocity: Vector3 = Vector3.ZERO

func enter(_prev_state: StringName, data: Dictionary = {}) -> void:
	if player == null:
		return

	var impact_speed: float = float(data.get("impact_speed", player.last_fall_speed))
	_is_roll = impact_speed >= player.movement_config.heavy_landing_speed
	player.coyote_timer = player.movement_config.coyote_time

	if _is_roll:
		var severity: float = smoothstep(player.movement_config.heavy_landing_speed, player.movement_config.max_fall_speed, impact_speed)
		_timer = player.movement_config.roll_duration * lerpf(0.85, 1.55, severity)
		var horiz: Vector3 = Vector3(player.velocity.x, 0.0, player.velocity.z)
		var kept_horiz: Vector3 = horiz * player.movement_config.roll_momentum_keep
		if kept_horiz.length() < player.movement_config.walk_speed and player.input_handler != null and player.input_handler.move_input.length_squared() > 0.01:
			kept_horiz = player.input_handler.get_world_move_direction() * player.movement_config.walk_speed
		_roll_velocity = kept_horiz
		player.velocity.x = kept_horiz.x
		player.velocity.z = kept_horiz.z
	else:
		_roll_velocity = Vector3(player.velocity.x, 0.0, player.velocity.z)
		if player.input_handler != null and player.input_handler.move_input.length_squared() > 0.01:
			_timer = 0.04
		else:
			_timer = player.movement_config.hard_landing_duration * 0.45

	if player.events != null:
		player.events.player_landed.emit(impact_speed, _is_roll)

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
	if player == null:
		return MovementStateMachine.STATE_IDLE

	_timer -= delta
	var move_dir: Vector3 = player.input_handler.get_world_move_direction() if player.input_handler != null else Vector3.ZERO

	if _is_roll:
		if move_dir.length_squared() > 0.01 and _roll_velocity.length_squared() > 0.1:
			var roll_speed: float = _roll_velocity.length()
			var steered: Vector3 = _roll_velocity.normalized().slerp(move_dir.normalized(), clampf(4.0 * delta, 0.0, 1.0))
			_roll_velocity = steered * roll_speed
		player.velocity.x = _roll_velocity.x
		player.velocity.z = _roll_velocity.z
		if _roll_velocity.length_squared() > 0.1:
			player.update_facing_direction(_roll_velocity, delta)
	else:
		var horiz: Vector3 = Vector3(player.velocity.x, 0.0, player.velocity.z)
		if move_dir.length_squared() > 0.001:
			var target_speed: float = player.movement_config.sprint_speed if player.input_handler.is_sprint_held else player.movement_config.walk_speed
			horiz = horiz.move_toward(move_dir * target_speed, player.movement_config.ground_accel * delta)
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

	if not player.is_on_floor():
		return MovementStateMachine.STATE_FALLING

	if _timer <= 0.0:
		if move_dir.length_squared() > 0.001:
			return MovementStateMachine.STATE_RUNNING
		return MovementStateMachine.STATE_IDLE

	return &""
