class_name CameraController
extends Node3D

## Smooth third-person follow camera with SpringArm3D collision, speed FOV, banking, and trauma shake.

@export var camera_config: CameraConfig = preload("res://resources/default_camera_config.tres")

var yaw: float = 0.0
var pitch: float = deg_to_rad(-10.0)
var trauma: float = 0.0

var _target: Node3D
var _events: GameEvents
var _current_look_ahead: Vector3 = Vector3.ZERO
var _current_bank_rad: float = 0.0
var _shake_time: float = 0.0
var _initialized_position: bool = false
var _sensitivity_scale: float = 1.0

@onready var spring_arm: SpringArm3D = $SpringArm3D
@onready var camera: Camera3D = $SpringArm3D/Camera3D

func _ready() -> void:
	top_level = true
	if _target == null:
		_target = get_parent() as Node3D

	if spring_arm != null:
		spring_arm.collision_mask = PhysicsLayers.MASK_CAMERA_SPRING
		if camera_config != null:
			spring_arm.spring_length = camera_config.base_arm_length

	if camera != null and camera_config != null:
		camera.fov = camera_config.base_fov

	if _target != null and camera_config != null:
		global_position = _target.global_position + camera_config.pivot_offset
		_initialized_position = true

	_apply_pivot_rotation()

func setup(p_target: Node3D, p_events: GameEvents = null) -> void:
	_target = p_target
	_events = p_events
	if _target != null and camera_config != null:
		global_position = _target.global_position + camera_config.pivot_offset
		_initialized_position = true
	if _events != null:
		if not _events.player_landed.is_connected(_on_player_landed):
			_events.player_landed.connect(_on_player_landed)
		if not _events.web_zip_started.is_connected(_on_web_zip_started):
			_events.web_zip_started.connect(_on_web_zip_started)
		if not _events.graphics_settings_changed.is_connected(_on_graphics_settings_changed):
			_events.graphics_settings_changed.connect(_on_graphics_settings_changed)

func set_target(p_target: Node3D) -> void:
	_target = p_target
	if _target != null and camera_config != null and not _initialized_position:
		global_position = _target.global_position + camera_config.pivot_offset
		_initialized_position = true

func _unhandled_input(event: InputEvent) -> void:
	if camera_config == null:
		return
	var motion: InputEventMouseMotion = event as InputEventMouseMotion
	if motion != null and Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		var sens: float = camera_config.mouse_sensitivity * _sensitivity_scale
		yaw -= motion.relative.x * sens
		pitch -= motion.relative.y * sens
		pitch = clampf(
			pitch,
			deg_to_rad(camera_config.min_pitch_deg),
			deg_to_rad(camera_config.max_pitch_deg)
		)
		_apply_pivot_rotation()

func set_look_angles(yaw_rad: float, pitch_rad: float) -> void:
	yaw = yaw_rad
	if camera_config != null:
		pitch = clampf(
			pitch_rad,
			deg_to_rad(camera_config.min_pitch_deg),
			deg_to_rad(camera_config.max_pitch_deg)
		)
	else:
		pitch = clampf(pitch_rad, deg_to_rad(-72.0), deg_to_rad(68.0))
	_apply_pivot_rotation()

func get_aim_direction() -> Vector3:
	if camera != null and camera.is_inside_tree():
		return -camera.global_transform.basis.z.normalized()
	var basis: Basis = Basis.from_euler(Vector3(pitch, yaw, 0.0), EULER_ORDER_YXZ)
	return (-basis.z).normalized()

func add_trauma(amount: float) -> void:
	trauma = clampf(trauma + amount, 0.0, 1.0)

func _physics_process(delta: float) -> void:
	if _target == null or camera_config == null:
		return

	var player: PlayerController = _target as PlayerController
	var vel: Vector3 = Vector3.ZERO
	var speed: float = 0.0
	var swinging: bool = false
	var diving: bool = false
	var hand_side: int = 1

	if player != null:
		vel = player.velocity
		speed = vel.length()
		swinging = player.is_swinging
		diving = player.is_dive_bombing
		hand_side = player.swing_hand_side
		player.camera_yaw = yaw

	# Velocity look-ahead offset (bounded so extreme vertical dives stay framed).
	var desired_ahead: Vector3 = vel * camera_config.velocity_look_ahead
	if desired_ahead.length() > 2.4:
		desired_ahead = desired_ahead.normalized() * 2.4
	_current_look_ahead = _current_look_ahead.lerp(desired_ahead, 1.0 - exp(-8.0 * delta))

	var desired_pivot: Vector3 = _target.global_position + camera_config.pivot_offset + _current_look_ahead
	if not _initialized_position:
		global_position = desired_pivot
		_initialized_position = true
	else:
		global_position = global_position.lerp(desired_pivot, 1.0 - exp(-camera_config.follow_smooth * delta))

	_apply_pivot_rotation()

	# Smooth spring arm length.
	if spring_arm != null:
		var target_arm: float = camera_config.swing_arm_length if swinging else camera_config.base_arm_length
		spring_arm.spring_length = lerpf(
			spring_arm.spring_length,
			target_arm,
			1.0 - exp(-camera_config.arm_smooth * delta)
		)

	# Speed-dependent FOV and swing banking roll.
	if camera != null:
		var speed_range: float = maxf(camera_config.fov_max_speed - camera_config.fov_speed_threshold, 1.0)
		var speed_t: float = clampf((speed - camera_config.fov_speed_threshold) / speed_range, 0.0, 1.0)
		var target_fov: float = lerpf(camera_config.base_fov, camera_config.max_fov, speed_t)
		if diving:
			target_fov = minf(camera_config.max_fov + 5.0, target_fov + 8.0)
		camera.fov = lerpf(camera.fov, target_fov, 1.0 - exp(-camera_config.fov_smooth * delta))

		var target_bank_rad: float = 0.0
		if swinging:
			var cam_right: Vector3 = global_transform.basis.x.normalized()
			var lateral_ratio: float = clampf(vel.dot(cam_right) / 24.0, -1.0, 1.0)
			if absf(lateral_ratio) < 0.15:
				lateral_ratio = float(hand_side) * 0.45
			target_bank_rad = deg_to_rad(camera_config.swing_bank_angle_deg) * lateral_ratio
		_current_bank_rad = lerpf(_current_bank_rad, target_bank_rad, 1.0 - exp(-7.5 * delta))

		_update_camera_shake(delta)

func _apply_pivot_rotation() -> void:
	rotation = Vector3(pitch, yaw, 0.0)

func _update_camera_shake(delta: float) -> void:
	if camera == null or camera_config == null:
		return
	trauma = maxf(0.0, trauma - camera_config.shake_decay * delta)
	_shake_time += delta * 28.0

	var shake_roll: float = 0.0
	if camera_config.shake_enabled and trauma > 0.001:
		var shake_amt: float = trauma * trauma * camera_config.shake_intensity_scale
		var max_off: float = camera_config.shake_max_offset * shake_amt
		camera.h_offset = sin(_shake_time * 1.37) * max_off
		camera.v_offset = cos(_shake_time * 1.91) * max_off
		shake_roll = sin(_shake_time * 2.43) * 0.035 * shake_amt
	else:
		camera.h_offset = 0.0
		camera.v_offset = 0.0

	camera.rotation.z = _current_bank_rad + shake_roll

func _on_player_landed(impact_speed: float, rolled: bool) -> void:
	if camera_config == null:
		return
	if impact_speed >= 14.5:
		add_trauma(0.24 if rolled else 0.42)

func get_camera() -> Camera3D:
	return camera

func set_sensitivity_scale(scale: float) -> void:
	_sensitivity_scale = clampf(scale, 0.1, 4.0)

func set_shake_enabled(enabled: bool) -> void:
	if camera_config != null:
		camera_config.shake_enabled = enabled

func _on_graphics_settings_changed(settings: Resource) -> void:
	var gfx: GraphicsSettings = settings as GraphicsSettings
	if gfx == null:
		return
	set_sensitivity_scale(gfx.mouse_sensitivity)
	set_shake_enabled(gfx.camera_shake_enabled)

func _on_web_zip_started(_target_pos: Vector3) -> void:
	add_trauma(0.14)
