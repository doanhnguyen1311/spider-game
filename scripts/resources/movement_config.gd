class_name MovementConfig
extends Resource

## Tunable ground, jump, air, and landing parameters for the hero controller.

@export_group("Ground Movement")
@export var walk_speed: float = 8.5
@export var sprint_speed: float = 16.5
@export var ground_accel: float = 48.0
@export var ground_decel: float = 42.0
@export var turn_speed: float = 14.0

@export_group("Jumping & Air")
@export var jump_velocity: float = 13.5
@export var sprint_jump_forward_boost: float = 4.0
@export var gravity: float = 30.0
@export var air_accel: float = 20.0
@export var air_drag: float = 0.04
@export var max_fall_speed: float = 62.0
@export var coyote_time: float = 0.14
@export var jump_buffer_time: float = 0.15

@export_group("Landing & Parkour")
@export var heavy_landing_speed: float = 14.5
@export var roll_duration: float = 0.34
@export var roll_momentum_keep: float = 0.92
@export var hard_landing_duration: float = 0.24
@export var air_trick_cooldown: float = 0.45
