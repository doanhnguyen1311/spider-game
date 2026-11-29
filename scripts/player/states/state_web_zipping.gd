class_name StateWebZipping
extends MovementState

## High-speed targeted web-zip launch toward building walls and rooftop ledges.

var _perch: bool = false
var _target: Vector3 = Vector3.ZERO
var _zip_timer: float = 0.0
var _max_duration: float = 1.0

func enter(_prev_state: StringName, data: Dictionary = {}) -> void:
	if player == null:
		return

	_perch = player.zip_target_is_perch
	player.point_launch_window = 0.0
	player.point_launch_available = false
	_target = data.get("target", player.current_zip_target)
	_zip_timer = 0.0
	player.coyote_timer = 0.0
	player.start_web_zip_cooldown()

	var to_target: Vector3 = _target - player.global_position
	var dist: float = to_target.length()
	var dir: Vector3 = to_target.normalized() if dist > 0.01 else player.get_aim_forward_flat()

	_max_duration = clampf(dist / maxf(player.swing_config.web_zip_speed, 1.0), 0.12, 1.6) + 0.22
	player.velocity = dir * player.swing_config.web_zip_speed + Vector3.UP * player.swing_config.web_zip_arc_lift

	if player.events != null:
		player.events.web_zip_started.emit(_target)

func exit(_next_state: StringName) -> void:
	if player != null and player.events != null:
		player.events.web_zip_ended.emit()

func handle_input(_delta: float) -> StringName:
	if player == null or player.input_handler == null:
		return &""

	# Preserve the existing mid-zip jump cancel outside the perch approach.
	if _zip_timer > 0.1 and player.global_position.distance_to(_target) > 5.0 and player.input_handler.consume_buffered(&"jump"):
		player.velocity = player.get_aim_forward_flat() * (player.movement_config.sprint_speed + 4.0) + Vector3.UP * player.movement_config.jump_velocity
		machine.set_next_data({ "from_swing": true })
		return MovementStateMachine.STATE_JUMPING

	if _zip_timer > 0.12 and player.input_handler.is_swing_held and player.swing_controller != null:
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

	return &""

func physics_update(delta: float) -> StringName:
	if player == null:
		return MovementStateMachine.STATE_FALLING

	_zip_timer += delta
	var to_target: Vector3 = _target - player.global_position
	var dist: float = to_target.length()

	if dist <= player.swing_config.web_zip_arrival_dist or _zip_timer >= _max_duration:
		if _perch and dist <= player.swing_config.web_zip_arrival_dist:
			player.point_launch_window = 0.17
			player.point_launch_available = true
		var exit_dir: Vector3 = to_target.normalized() if dist > 0.05 else player.get_aim_forward_flat()
		var exit_horiz: Vector3 = Vector3(exit_dir.x, 0.0, exit_dir.z)
		if exit_horiz.length_squared() > 0.001:
			exit_horiz = exit_horiz.normalized()
		player.velocity = exit_horiz * minf(player.swing_config.web_zip_speed * 0.5, 20.0) + Vector3.UP * 5.0
		if player.is_on_floor():
			return MovementStateMachine.STATE_RUNNING if player.input_handler.move_input.length_squared() > 0.01 else MovementStateMachine.STATE_IDLE
		return MovementStateMachine.STATE_FALLING

	var desired_dir: Vector3 = to_target / dist
	var arc_lift: float = maxf(0.0, 1.0 - _zip_timer * 3.0) * player.swing_config.web_zip_arc_lift
	var desired_vel: Vector3 = desired_dir * player.swing_config.web_zip_speed + Vector3.UP * arc_lift
	player.velocity = player.velocity.move_toward(desired_vel, 180.0 * delta)

	player.update_facing_direction(Vector3(desired_dir.x, 0.0, desired_dir.z), delta)
	player.move_and_slide()

	if _zip_timer > 0.08 and player.is_on_wall() and player.wall_controller != null and player.wall_controller.can_attach():
		var wall_normal: Vector3 = player.get_wall_normal()
		if player.wall_controller.is_valid_wall_normal(wall_normal):
			var flat_normal: Vector3 = Vector3(wall_normal.x, 0.0, wall_normal.z).normalized()
			var space_state: PhysicsDirectSpaceState3D = player.get_world_3d().direct_space_state
			var mantle: Dictionary = player.wall_controller.check_ledge_mantle(
				player.global_position,
				flat_normal,
				space_state,
				[player.get_rid()]
			)
			if bool(mantle.get("can_mantle", false)):
				machine.set_next_data({
					"wall_normal": flat_normal,
					"start_mantle": true,
					"mantle_target": mantle["target_position"],
				})
				return MovementStateMachine.STATE_WALL_CLIMBING
			machine.set_next_data({ "wall_normal": flat_normal })
			return MovementStateMachine.STATE_WALL_CLIMBING

	if _zip_timer > 0.08 and player.is_on_floor():
		return MovementStateMachine.STATE_RUNNING if player.input_handler.move_input.length_squared() > 0.01 else MovementStateMachine.STATE_IDLE

	return &""
