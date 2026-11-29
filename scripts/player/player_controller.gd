class_name PlayerController
extends CharacterBody3D

## Full Phase 2 CharacterBody3D traversal controller integrating state machine, swinging, wall traversal, and camera.

@export var movement_config: MovementConfig = preload("res://resources/default_movement_config.tres")
@export var swing_config: SwingConfig = preload("res://resources/default_swing_config.tres")
@export var wall_config: WallConfig = preload("res://resources/default_wall_config.tres")
@export var camera_config: CameraConfig = preload("res://resources/default_camera_config.tres")

var events: GameEvents
var camera_yaw: float = 0.0
var current_state_name: StringName = &"Idle"
var is_swinging: bool = false
var swing_anchor: Vector3 = Vector3.ZERO
var swing_hand_side: int = 1
var has_zip_target: bool = false
var zip_target_is_perch: bool = false
var current_zip_target: Vector3 = Vector3.ZERO
var rope_length: float = 0.0
var current_wall_normal: Vector3 = Vector3.ZERO
var last_fall_speed: float = 0.0
var controls_locked: bool = false
var is_dive_bombing: bool = false
var dive_bomb_time: float = 0.0
var point_launch_available: bool = false
var point_launch_window: float = 0.0

var coyote_timer: float = 0.0
var web_zip_cooldown_timer: float = 0.0
var air_trick_cooldown_timer: float = 0.0
var facing_yaw: float = 0.0

var _trick_index: int = 0
const _TRICK_NAMES: Array[String] = ["Front Flip", "Web Spin", "Corkscrew", "Sky Dive Twist"]

@onready var input_handler: PlayerInput = $PlayerInput
@onready var state_machine: MovementStateMachine = $MovementStateMachine
@onready var swing_controller: SwingController = $SwingController
@onready var wall_controller: WallTraversalController = $WallTraversalController

var camera_rig: CameraController
var visual_rig: HeroVisualRig
var web_line_renderer: WebLineRenderer
var combat_controller: Node
var _placeholder_visual: Node3D
var _footstep_timer: float = 0.0

func _ready() -> void:
	collision_layer = PhysicsLayers.LAYER_PLAYER
	collision_mask = PhysicsLayers.MASK_PLAYER_COLLISION

	camera_rig = get_node_or_null("CameraRig") as CameraController
	visual_rig = get_node_or_null("HeroVisualRig") as HeroVisualRig
	web_line_renderer = get_node_or_null("WebLineRenderer") as WebLineRenderer
	combat_controller = get_node_or_null("CombatController")
	_placeholder_visual = get_node_or_null("VisualPlaceholder") as Node3D

	if visual_rig != null and _placeholder_visual != null:
		_placeholder_visual.visible = false
	if visual_rig != null:
		visual_rig.setup(events)
	if web_line_renderer != null:
		web_line_renderer.setup(events)

	if swing_controller != null:
		swing_controller.setup(swing_config, events)
	if wall_controller != null:
		wall_controller.setup(wall_config)
	if camera_rig != null:
		if camera_config != null:
			camera_rig.camera_config = camera_config
		camera_rig.setup(self, events)
		camera_yaw = camera_rig.yaw
	if state_machine != null:
		state_machine.setup(self, events)

func setup(game_events: GameEvents) -> void:
	events = game_events
	var effects: TraversalEffects = get_node_or_null("TraversalEffects") as TraversalEffects
	if effects != null and events != null:
		effects.setup(events)
	if state_machine != null:
		if state_machine.states.is_empty():
			state_machine.setup(self, events)
		else:
			state_machine.set_events(events)
	if swing_controller != null:
		swing_controller.set_events(events)
	if camera_rig != null:
		camera_rig.setup(self, events)
	if visual_rig != null:
		visual_rig.setup(events)
	if web_line_renderer != null:
		web_line_renderer.setup(events)
	if combat_controller != null and combat_controller.has_method("setup"):
		combat_controller.call("setup", self, events)

func set_camera_rig(cam: CameraController) -> void:
	camera_rig = cam
	if camera_rig != null:
		if camera_config != null:
			camera_rig.camera_config = camera_config
		camera_rig.setup(self, events)
		camera_yaw = camera_rig.yaw

func apply_external_impulse(impulse: Vector3) -> void:
	velocity += impulse
	if impulse.y > 1.0 and state_machine != null:
		if current_state_name == MovementStateMachine.STATE_IDLE \
				or current_state_name == MovementStateMachine.STATE_RUNNING \
				or current_state_name == MovementStateMachine.STATE_LANDING:
			state_machine.transition_to(MovementStateMachine.STATE_FALLING)

func get_debug_info() -> Dictionary:
	var horiz: Vector3 = Vector3(velocity.x, 0.0, velocity.z)
	return {
		"state": String(current_state_name),
		"prev_state": String(state_machine.previous_state_name) if state_machine != null else "",
		"speed": velocity.length(),
		"horiz_speed": horiz.length(),
		"velocity": velocity,
		"position": global_position,
		"on_floor": is_on_floor(),
		"on_wall": is_on_wall(),
		"is_swinging": is_swinging,
		"swing_anchor": swing_anchor,
		"rope_length": rope_length,
		"has_zip_target": has_zip_target,
		"zip_target": current_zip_target,
		"wall_normal": current_wall_normal,
		"last_fall_speed": last_fall_speed,
		"coyote_timer": coyote_timer,
		"camera_yaw": camera_yaw,
		"is_dive_bombing": is_dive_bombing,
		"point_launch_available": point_launch_available,
	}

func get_aim_forward_flat() -> Vector3:
	return Vector3(-sin(camera_yaw), 0.0, -cos(camera_yaw)).normalized()

func get_aim_direction() -> Vector3:
	if camera_rig != null:
		return camera_rig.get_aim_direction()
	return get_aim_forward_flat()

func can_web_zip() -> bool:
	return web_zip_cooldown_timer <= 0.0

func begin_dive_bomb() -> void:
	if is_on_floor() or is_dive_bombing:
		return
	is_dive_bombing = true
	dive_bomb_time = 0.0
	point_launch_available = false
	velocity.y = minf(velocity.y, -18.0)
	if events != null:
		events.sfx_requested.emit(&"dive_bomb", global_position, false)

func step_dive_bomb(delta: float) -> void:
	if not is_dive_bombing:
		return
	dive_bomb_time += maxf(delta, 0.0)
	velocity.y = move_toward(velocity.y, -movement_config.max_fall_speed, 72.0 * delta)
	if camera_rig != null:
		camera_rig.add_trauma(minf(dive_bomb_time, 1.0) * delta * 0.9)

func end_dive_bomb() -> void:
	is_dive_bombing = false
	dive_bomb_time = 0.0

func perform_point_launch() -> void:
	if not point_launch_available:
		return
	point_launch_available = false
	point_launch_window = 0.0
	end_dive_bomb()
	var forward: Vector3 = get_aim_forward_flat()
	velocity = forward * maxf(movement_config.sprint_speed + 12.0, 24.0) + Vector3.UP * 18.0
	if camera_rig != null:
		camera_rig.add_trauma(0.18)
	if events != null:
		events.sfx_requested.emit(&"point_launch", global_position, false)

func start_web_zip_cooldown() -> void:
	if swing_config != null:
		web_zip_cooldown_timer = swing_config.web_zip_cooldown
	else:
		web_zip_cooldown_timer = 0.55

func can_perform_trick() -> bool:
	return air_trick_cooldown_timer <= 0.0

func perform_air_trick() -> void:
	air_trick_cooldown_timer = movement_config.air_trick_cooldown if movement_config != null else 0.45
	var trick_name: String = _TRICK_NAMES[_trick_index % _TRICK_NAMES.size()]
	_trick_index += 1
	if events != null:
		events.trick_performed.emit(trick_name, 12.0, 25)

func update_facing_direction(direction: Vector3, delta: float) -> void:
	var flat: Vector3 = Vector3(direction.x, 0.0, direction.z)
	if flat.length_squared() < 0.001:
		return
	var target_yaw: float = atan2(-flat.x, -flat.z)
	var turn_rate: float = movement_config.turn_speed if movement_config != null else 14.0
	facing_yaw = lerp_angle(facing_yaw, target_yaw, clampf(turn_rate * delta, 0.0, 1.0))
	if visual_rig == null and _placeholder_visual != null:
		_placeholder_visual.rotation.y = facing_yaw

func _physics_process(delta: float) -> void:
	if camera_rig != null:
		camera_yaw = camera_rig.yaw

	if coyote_timer > 0.0 and not is_on_floor():
		coyote_timer = maxf(0.0, coyote_timer - delta)
	if web_zip_cooldown_timer > 0.0:
		web_zip_cooldown_timer = maxf(0.0, web_zip_cooldown_timer - delta)
	if air_trick_cooldown_timer > 0.0:
		air_trick_cooldown_timer = maxf(0.0, air_trick_cooldown_timer - delta)
	if wall_controller != null:
		wall_controller.tick(delta)

	if input_handler != null:
		input_handler.update_input(delta, camera_yaw)

	_update_zip_target_scan()

	if state_machine != null:
		if point_launch_available and not controls_locked and input_handler.consume_buffered(&"jump"):
			perform_point_launch()
			state_machine.transition_to(&"Jumping", { "from_swing": true })
		state_machine.step(delta)
		if is_dive_bombing and (not input_handler.is_dive_bomb_held or current_state_name not in [&"Jumping", &"Falling"]):
			end_dive_bomb()
		point_launch_window = maxf(0.0, point_launch_window - delta)
		point_launch_available = point_launch_window > 0.0

	_update_visual_and_audio_step(delta)

	if events != null:
		events.player_speed_updated.emit(velocity.length(), velocity)

func _update_visual_and_audio_step(delta: float) -> void:
	var move_dir: Vector3 = input_handler.get_world_move_direction() if input_handler != null else Vector3.ZERO
	if visual_rig != null:
		visual_rig.update_visuals(delta, current_state_name, velocity, move_dir, swing_anchor, current_wall_normal)
		if web_line_renderer != null:
			web_line_renderer.update_web(
				delta,
				visual_rig.get_hand_world_pos(-1),
				visual_rig.get_hand_world_pos(1)
			)
	elif web_line_renderer != null:
		var l_hand: Vector3 = global_position + Vector3(-0.35, 1.35, 0.0)
		var r_hand: Vector3 = global_position + Vector3(0.35, 1.35, 0.0)
		web_line_renderer.update_web(delta, l_hand, r_hand)

	var horiz_speed: float = Vector3(velocity.x, 0.0, velocity.z).length()
	if (current_state_name == &"Running" or current_state_name == &"WallRunning") and horiz_speed > 2.5:
		var cadence: float = 0.24 if horiz_speed > 12.0 else 0.36
		_footstep_timer -= delta
		if _footstep_timer <= 0.0:
			_footstep_timer = cadence
			if events != null:
				events.sfx_requested.emit(&"footstep", global_position, false)
	else:
		_footstep_timer = 0.08

func _update_zip_target_scan() -> void:
	if swing_controller == null:
		has_zip_target = false
		return
	var space_state: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space_state == null:
		has_zip_target = false
		return
	var zip_data: Dictionary = swing_controller.find_zip_target(
		global_position + Vector3(0.0, 1.4, 0.0),
		get_aim_direction(),
		space_state,
		[get_rid()]
	)
	has_zip_target = bool(zip_data.get("found", false))
	zip_target_is_perch = bool(zip_data.get("is_ledge", false))
	if has_zip_target:
		current_zip_target = zip_data["position"]
	else:
		current_zip_target = Vector3.ZERO
