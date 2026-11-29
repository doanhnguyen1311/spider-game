class_name StateWallClimbing
extends MovementState

## Four-way wall climbing with smooth rooftop ledge mantling when head probe clears wall top.

var wall_normal: Vector3 = Vector3.FORWARD

var _is_mantling: bool = false
var _mantle_timer: float = 0.0
var _mantle_start: Vector3 = Vector3.ZERO
var _mantle_target: Vector3 = Vector3.ZERO

func enter(_prev_state: StringName, data: Dictionary = {}) -> void:
	_is_mantling = false
	_mantle_timer = 0.0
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
	player.velocity = Vector3.ZERO

	if bool(data.get("start_mantle", false)) and data.has("mantle_target"):
		_begin_mantle(data["mantle_target"])

func exit(_next_state: StringName) -> void:
	_is_mantling = false
	if player != null:
		player.current_wall_normal = Vector3.ZERO

func handle_input(_delta: float) -> StringName:
	if player == null or player.input_handler == null or _is_mantling:
		return &""

	if player.input_handler.consume_buffered(&"web_zip") and player.can_web_zip() and player.has_zip_target:
		if player.wall_controller != null:
			player.wall_controller.start_detach_cooldown()
		machine.set_next_data({ "target": player.current_zip_target })
		return MovementStateMachine.STATE_WEB_ZIPPING

	if player.input_handler.consume_buffered(&"jump"):
		if player.wall_controller != null:
			player.wall_controller.start_detach_cooldown()
		player.velocity = wall_normal * player.wall_config.wall_jump_normal_impulse \
			+ Vector3.UP * player.wall_config.wall_jump_up_impulse
		machine.set_next_data({ "from_wall": true })
		return MovementStateMachine.STATE_JUMPING

	if player.input_handler.is_swing_held and player.swing_controller != null:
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

	if _is_mantling:
		return _step_mantle(delta)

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

	var move_input: Vector2 = player.input_handler.move_input if player.input_handler != null else Vector2.ZERO
	var climb_up: float = -move_input.y
	var climb_right: float = move_input.x

	if climb_up > 0.1 and chest_hit and not head_hit:
		var mantle: Dictionary = player.wall_controller.check_ledge_mantle(
			player.global_position,
			wall_normal,
			space_state,
			[player.get_rid()]
		)
		if bool(mantle.get("can_mantle", false)):
			_begin_mantle(mantle["target_position"])
			return &""

	if not chest_hit and not head_hit and not feet_hit:
		player.wall_controller.start_detach_cooldown()
		return MovementStateMachine.STATE_FALLING

	var probed_normal: Vector3 = probe.get("normal", wall_normal)
	if probed_normal.length_squared() > 0.001:
		wall_normal = Vector3(probed_normal.x, 0.0, probed_normal.z).normalized()
		player.current_wall_normal = wall_normal

	if player.input_handler != null and player.input_handler.is_sprint_held and move_input.length_squared() > 0.05:
		machine.set_next_data({ "wall_normal": wall_normal })
		return MovementStateMachine.STATE_WALL_RUNNING

	var wall_right: Vector3 = Vector3.UP.cross(wall_normal).normalized()
	var climb_vel: Vector3 = Vector3.UP * (climb_up * player.wall_config.climb_speed) \
		+ wall_right * (climb_right * player.wall_config.climb_strafe_speed) \
		- wall_normal * 2.5

	player.velocity = climb_vel
	player.move_and_slide()
	player.update_facing_direction(-wall_normal, delta)

	if player.is_on_floor() and climb_up < -0.1:
		return MovementStateMachine.STATE_IDLE

	return &""

func _begin_mantle(target_pos: Vector3) -> void:
	_is_mantling = true
	_mantle_timer = 0.0
	_mantle_start = player.global_position
	_mantle_target = target_pos
	player.velocity = Vector3.ZERO

func _step_mantle(delta: float) -> StringName:
	var duration: float = maxf(player.wall_config.mantle_duration, 0.1)
	_mantle_timer += delta
	var t: float = clampf(_mantle_timer / duration, 0.0, 1.0)

	# Clear the rooftop lip vertically before advancing horizontally to avoid corner clipping.
	var vert_t: float = clampf(t * 1.45, 0.0, 1.0)
	var vert_smooth: float = 1.0 - pow(1.0 - vert_t, 2.0)
	var horiz_t: float = clampf((t - 0.22) / 0.78, 0.0, 1.0)
	var horiz_smooth: float = horiz_t * horiz_t * (3.0 - 2.0 * horiz_t)

	var next_pos: Vector3 = Vector3(
		lerpf(_mantle_start.x, _mantle_target.x, horiz_smooth),
		lerpf(_mantle_start.y, _mantle_target.y, vert_smooth),
		lerpf(_mantle_start.z, _mantle_target.z, horiz_smooth)
	)
	player.global_position = next_pos
	player.velocity = Vector3.ZERO
	player.update_facing_direction(-wall_normal, delta)

	if t >= 1.0:
		_is_mantling = false
		player.global_position = _mantle_target
		var into_roof: Vector3 = Vector3(-wall_normal.x, 0.0, -wall_normal.z).normalized()
		player.velocity = into_roof * (player.wall_config.mantle_forward_boost * 0.55)
		player.wall_controller.start_detach_cooldown()
		if player.input_handler != null and player.input_handler.move_input.length_squared() > 0.01:
			return MovementStateMachine.STATE_RUNNING
		return MovementStateMachine.STATE_IDLE

	return &""
