class_name WallConfig
extends Resource

## Tunable wall-running, wall-climbing, and rooftop-mantle parameters.

@export_group("Detection")
@export var wall_probe_distance: float = 1.05
@export var max_wall_normal_y: float = 0.35
@export var min_wall_run_speed: float = 7.5
@export var wall_detach_cooldown: float = 0.22

@export_group("Wall Running")
@export var wall_run_speed: float = 18.0
@export var wall_run_up_speed: float = 11.5
@export var wall_run_gravity: float = 4.5
@export var wall_adhesion_force: float = 14.0
@export var wall_jump_normal_impulse: float = 12.5
@export var wall_jump_up_impulse: float = 14.5
@export var wall_jump_tangent_keep: float = 0.85

@export_group("Wall Climbing & Mantle")
@export var climb_speed: float = 9.0
@export var climb_strafe_speed: float = 6.5
@export var mantle_forward_boost: float = 7.5
@export var mantle_up_boost: float = 8.5
@export var mantle_duration: float = 0.26
