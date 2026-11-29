class_name MovementState
extends Node

## Base class for all player traversal states managed by MovementStateMachine.

var state_name: StringName = &""
var player: PlayerController
var machine: MovementStateMachine

func enter(_prev_state: StringName, _data: Dictionary = {}) -> void:
	pass

func exit(_next_state: StringName) -> void:
	pass

func physics_update(_delta: float) -> StringName:
	return &""

func handle_input(_delta: float) -> StringName:
	return &""
