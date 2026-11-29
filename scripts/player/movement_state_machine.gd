class_name MovementStateMachine
extends Node

## Manages the 9 traversal states and emits movement_state_changed transitions.

const STATE_IDLE: StringName = &"Idle"
const STATE_RUNNING: StringName = &"Running"
const STATE_JUMPING: StringName = &"Jumping"
const STATE_FALLING: StringName = &"Falling"
const STATE_SWINGING: StringName = &"Swinging"
const STATE_WALL_RUNNING: StringName = &"WallRunning"
const STATE_WALL_CLIMBING: StringName = &"WallClimbing"
const STATE_WEB_ZIPPING: StringName = &"WebZipping"
const STATE_LANDING: StringName = &"Landing"

var current_state_name: StringName = &""
var previous_state_name: StringName = &""
var current_state: MovementState
var states: Dictionary = {}
var player: PlayerController
var events: GameEvents

var _pending_data: Dictionary = {}
var _initialized: bool = false

func setup(p_player: PlayerController, p_events: GameEvents) -> void:
	player = p_player
	events = p_events
	if _initialized:
		return

	_register_child_states()
	_ensure_required_states()
	_initialized = true

	if states.has(STATE_IDLE):
		current_state_name = STATE_IDLE
		previous_state_name = &""
		current_state = states[STATE_IDLE]
		if player != null:
			player.current_state_name = current_state_name
		current_state.enter(&"", {})

func set_events(p_events: GameEvents) -> void:
	events = p_events

func set_next_data(data: Dictionary) -> void:
	_pending_data = data

func transition_to(next_state: StringName, data: Dictionary = {}) -> void:
	if next_state == &"" or not states.has(next_state):
		return
	if next_state == current_state_name and not bool(data.get("allow_reenter", false)):
		return

	var prev_name: StringName = current_state_name
	if current_state != null:
		current_state.exit(next_state)

	previous_state_name = prev_name
	current_state_name = next_state
	current_state = states[next_state]
	if player != null:
		player.current_state_name = current_state_name

	current_state.enter(previous_state_name, data)
	if events != null:
		events.movement_state_changed.emit(previous_state_name, current_state_name)

func step(delta: float) -> void:
	if not _initialized or current_state == null:
		return

	var combat: CombatController = player.combat_controller as CombatController if player != null else null
	if combat != null and combat.step_combat_motion(delta):
		return
	if player != null and not player.controls_locked:
		var input_next: StringName = current_state.handle_input(delta)
		if input_next != &"":
			transition_to(input_next, _consume_pending_data())

	if current_state == null:
		return

	var physics_next: StringName = current_state.physics_update(delta)
	if physics_next != &"":
		transition_to(physics_next, _consume_pending_data())

func _consume_pending_data() -> Dictionary:
	if _pending_data.is_empty():
		return {}
	var copy: Dictionary = _pending_data.duplicate()
	_pending_data.clear()
	return copy

func _register_child_states() -> void:
	states.clear()
	for child: Node in get_children():
		var state: MovementState = child as MovementState
		if state != null:
			var s_name: StringName = StringName(child.name)
			state.state_name = s_name
			state.player = player
			state.machine = self
			states[s_name] = state

func _ensure_required_states() -> void:
	var fallback_scripts: Dictionary = {
		STATE_IDLE: "res://scripts/player/states/state_idle.gd",
		STATE_RUNNING: "res://scripts/player/states/state_running.gd",
		STATE_JUMPING: "res://scripts/player/states/state_jumping.gd",
		STATE_FALLING: "res://scripts/player/states/state_falling.gd",
		STATE_SWINGING: "res://scripts/player/states/state_swinging.gd",
		STATE_WALL_RUNNING: "res://scripts/player/states/state_wall_running.gd",
		STATE_WALL_CLIMBING: "res://scripts/player/states/state_wall_climbing.gd",
		STATE_WEB_ZIPPING: "res://scripts/player/states/state_web_zipping.gd",
		STATE_LANDING: "res://scripts/player/states/state_landing.gd",
	}
	for s_name: StringName in fallback_scripts.keys():
		if not states.has(s_name):
			var script_res: GDScript = load(String(fallback_scripts[s_name])) as GDScript
			if script_res != null:
				var node: MovementState = script_res.new() as MovementState
				if node != null:
					node.name = String(s_name)
					node.state_name = s_name
					node.player = player
					node.machine = self
					add_child(node)
					states[s_name] = node
