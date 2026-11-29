class_name PlayerInput
extends Node

## Reads player actions, computes camera-relative movement, and buffers timed inputs.

@export var buffer_window: float = 0.15

var move_input: Vector2 = Vector2.ZERO
var camera_yaw: float = 0.0
var is_sprint_held: bool = false
var is_swing_held: bool = false
var is_dive_bomb_held: bool = false

var _buffers: Dictionary = {}
var _simulated_mode: bool = false
var _sim_move: Vector2 = Vector2.ZERO
var _sim_sprint: bool = false
var _sim_swing: bool = false
var _sim_dive_bomb: bool = false

func _unhandled_input(event: InputEvent) -> void:
	if _simulated_mode:
		return
	for action: StringName in [&"jump", &"web_zip", &"dodge", &"attack", &"web_shot", &"finisher", &"interact", &"trick", &"web_strike"]:
		if event.is_action_pressed(action):
			_buffers[action] = buffer_window

func update_input(delta: float, yaw_rad: float) -> void:
	camera_yaw = yaw_rad
	for action: Variant in _buffers.keys():
		var t: float = float(_buffers[action]) - delta
		if t <= 0.0:
			_buffers.erase(action)
		else:
			_buffers[action] = t

	if _simulated_mode:
		move_input = _sim_move
		is_sprint_held = _sim_sprint
		is_swing_held = _sim_swing
		is_dive_bomb_held = _sim_dive_bomb
		return

	move_input = Input.get_vector(&"move_left", &"move_right", &"move_forward", &"move_back")
	is_sprint_held = Input.is_action_pressed(&"sprint")
	is_swing_held = Input.is_action_pressed(&"swing")
	is_dive_bomb_held = Input.is_action_pressed(&"dive_bomb")

func get_world_move_direction() -> Vector3:
	if move_input.length_squared() < 0.001:
		return Vector3.ZERO
	var forward: Vector3 = Vector3(-sin(camera_yaw), 0.0, -cos(camera_yaw)).normalized()
	var right: Vector3 = Vector3(cos(camera_yaw), 0.0, -sin(camera_yaw)).normalized()
	var dir: Vector3 = (right * move_input.x) + (forward * -move_input.y)
	if dir.length_squared() > 1.0:
		dir = dir.normalized()
	return dir

func consume_buffered(action: StringName) -> bool:
	if _buffers.has(action):
		_buffers.erase(action)
		return true
	return false

func has_buffered(action: StringName) -> bool:
	return _buffers.has(action)

func inject_test_input(move: Vector2, sprint: bool, swing: bool, pressed_actions: Array[StringName] = [], dive_bomb: bool = false) -> void:
	_simulated_mode = true
	_sim_move = move
	_sim_sprint = sprint
	_sim_swing = swing
	_sim_dive_bomb = dive_bomb
	for action: StringName in pressed_actions:
		_buffers[action] = buffer_window

func clear_test_input() -> void:
	_simulated_mode = false
	_sim_move = Vector2.ZERO
	_sim_sprint = false
	_sim_swing = false
	_sim_dive_bomb = false
	_buffers.clear()
