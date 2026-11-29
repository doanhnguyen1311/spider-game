class_name SwingConfig
extends Resource

## Tunable pendulum web-swinging and web-zip physics parameters.

@export_group("Anchor Search")
@export var min_anchor_distance: float = 10.0
@export var max_anchor_distance: float = 75.0
@export var min_anchor_height_offset: float = 5.0
@export var min_forward_dot: float = 0.08
@export var search_ray_count: int = 17
@export var search_spread_angle_deg: float = 56.0
@export var search_up_angle_deg: float = 42.0

@export_group("Pendulum Physics")
@export var swing_gravity: float = 29.0
@export var pump_acceleration: float = 15.0
@export var lateral_steer_accel: float = 10.5
@export var max_swing_speed: float = 54.0
@export var rope_reel_rate: float = 14.0
@export var min_rope_length: float = 6.5
@export var ground_clearance: float = 3.2
@export var air_resistance: float = 0.015

@export_group("Release & Web Zip")
@export var release_up_boost: float = 4.5
@export var release_forward_boost: float = 2.5
@export var swing_jump_up_velocity: float = 15.5
@export var swing_jump_forward_boost: float = 6.0
@export var web_zip_range: float = 55.0
@export var web_zip_speed: float = 44.0
@export var web_zip_arc_lift: float = 5.5
@export var web_zip_arrival_dist: float = 2.6
@export var web_zip_cooldown: float = 0.55
