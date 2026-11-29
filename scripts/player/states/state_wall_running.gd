class_name StateWallRunning
extends MovementState

## High-speed horizontal and vertical wall-running with wall jumps and rooftop transitions.

var wall_normal: Vector3 = Vector3.FORWARD
var _wall_time: float = 0.0

func enter(prev_state: StringName, data: Dictionary = {}) -> void:
	_wall_time = 0.0
	if player == null:
		return

	var raw_normal: Vector3 = data.get("wall_normal", Vector3.ZERO)
	if raw_normal.length_squared() < 0.001 and player.is_on_wall():
		raw_normal = player.get_wall_normal()
	wall_normal = Vector3(raw_normal.x, 0.0, raw_normal.z).normalized()
	if wall_normal.length_squared() < 0.001:
		wall_normal = Vector3.FORWARD

	player.current_wall_normal = wall_normal
	player.coyote_timer = 0.0

	var move_dir: Vector3 = player.input_handler.get_world_move_direction() if player.input_handler != null else Vector3.ZERO
	if prev_state == MovementStateMachine.STATE_RUNNING or move_dir.dot(-wall_normal) > 0.45:
		player.velocity.y = maxf(player.velocity.y, player.wall_config.wall_run_up_speed * 0.78)

func exit(_next_state: StringName) -> void:
	if player != null:
		player.current_wall_normal = Vector3.ZERO

func handle_input(_delta: float) -> StringName:
	if player == null or player.input_handler == null:
		return &""

	if player.input_handler.consume_buffered(&"web_zip") and player.can_web_zip() and player.has_zip_target:
		if player.wall_controller != null:
			player.wall_controller.start_detach_cooldown()
		machine.set_next_data({ "target": player.current_zip_target })
		return MovementStateMachine.STATE_WEB_ZIPPING

	if player.input_handler.consume_buffered(&"jump"):
		if player.wall_controller != null:
			player.wall_controller.start_detach_cooldown()
		var tangent_vel: Vector3 = player.velocity - wall_normal * player.velocity.dot(wall_normal)
		player.velocity = tangent_vel * player.wall_config.wall_jump_tangent_keep \
			+ wall_normal * player.wall_config.wall_jump_normal_impulse \
			+ Vector3.UP * player.wall_config.wall_jump_up_impulse
		machine.set_next_data({ "from_wall": true })
		return MovementStateMachine.STATE_JUMPING

	if player.input_handler.is_swing_held and _wall_time > 0.1 and player.swing_controller != null:
		var space_state: PhysicsDirectSpaceState3D = player.get_world_3d().direct_space_state
		var anchor_data: Dictionary = player.swing_controller.find_anchor(
			player.global_position + Vector3(0.0, 1.2, 0.0),
			player.get_aim_forward_flat(),
			space_state,
			[player.get_rid()]
		)
		if bool(anchor_data.get("found", false)):
			if player.wall_controller != null:
				player.wall_controller.start_detach_cooldown()
			player.swing_controller.begin_swing(player, anchor_data)
			return MovementStateMachine.STATE_SWINGING

	return &""

func physics_update(delta: float) -> StringName:
	if player == null or player.wall_controller == null:
		return MovementStateMachine.STATE_FALLING

	_wall_time += delta
	var space_state: PhysicsDirectSpaceState3D = player.get_world_3d().direct_space_state
	var probe: Dictionary = player.wall_controller.probe_wall_along_normal(
		player.global_position,
		wall_normal,
		space_state,
		[player.get_rid()]
	)

	var chest_hit: bool = bool(probe.get("chest_hit", false))
	var head_hit: bool = bool(probe.get("head_hit", false))
	var feet_hit: bool = bool(probe.get("feet_hit", false))

	if chest_hit and not head_hit and player.velocity.y > 0.5:
		var mantle: Dictionary = player.wall_controller.check_ledge_mantle(
			player.global_position,
			wall_normal,
			space_state,
			[player.get_rid()]
		)
		if bool(mantle.get("can_mantle", false)):
			machine.set_next_data({
				"wall_normal": wall_normal,
				"start_mantle": true,
				"mantle_target": mantle["target_position"],
			})
			return MovementStateMachine.STATE_WALL_CLIMBING

	if not chest_hit and not head_hit and not feet_hit:
		player.wall_controller.start_detach_cooldown()
		return MovementStateMachine.STATE_FALLING

	var probed_normal: Vector3 = probe.get("normal", wall_normal)
	if probed_normal.length_squared() > 0.001:
		wall_normal = Vector3(probed_normal.x, 0.0, probed_normal.z).normalized()
		player.current_wall_normal = wall_normal

	var wall_right: Vector3 = Vector3.UP.cross(wall_normal).normalized()
	var move_dir: Vector3 = player.input_handler.get_world_move_direction() if player.input_handler != null else Vector3.ZERO
	var side_amount: float = move_dir.dot(wall_right)
	var into_wall_amount: float = move_dir.dot(-wall_normal)

	var tangent_vel: Vector3 = player.velocity - wall_normal * player.velocity.dot(wall_normal)
	var horiz_along_wall: float = tangent_vel.dot(wall_right)

	if absf(side_amount) > 0.05:
		horiz_along_wall = move_toward(horiz_along_wall, side_amount * player.wall_config.wall_run_speed, 28.0 * delta)
	elif absf(horiz_along_wall) > 0.5:
		horiz_along_wall = move_toward(horiz_along_wall, signf(horiz_along_wall) * player.wall_config.wall_run_speed * 0.75, 10.0 * delta)

	var vertical_vel: float = tangent_vel.y
	if into_wall_amount > 0.25 and player.input_handler != null and player.input_handler.is_sprint_held:
		vertical_vel = move_toward(vertical_vel, into_wall_amount * player.wall_config.wall_run_up_speed, 32.0 * delta)
	else:
		vertical_vel = maxf(vertical_vel - player.wall_config.wall_run_gravity * delta, -6.5)

	var new_vel: Vector3 = wall_right * horiz_along_wall + Vector3.UP * vertical_vel
	new_vel += -wall_normal * (player.wall_config.wall_adhesion_force * 0.25)
	player.velocity = new_vel

	player.move_and_slide()

	var face_dir: Vector3 = wall_right * horiz_along_wall - wall_normal * 0.35
	if face_dir.length_squared() > 0.01:
		player.update_facing_direction(face_dir, delta)

	if player.is_on_floor() and _wall_time > 0.1 and player.velocity.y <= 0.1:
		return MovementStateMachine.STATE_RUNNING if move_dir.length_squared() > 0.001 else MovementStateMachine.STATE_IDLE

	var current_tangent_speed: float = (wall_right * horiz_along_wall + Vector3.UP * vertical_vel).length()
	if current_tangent_speed < player.wall_config.min_wall_run_speed * 0.45 and _wall_time > 0.2:
		if into_wall_amount > 0.25:
			machine.set_next_data({ "wall_normal": wall_normal })
			return MovementStateMachine.STATE_WALL_CLIMBING
		player.wall_controller.start_detach_cooldown()
		return MovementStateMachine.STATE_FALLING

	return &""
