class_name CameraConfig
extends Resource

## Tunable third-person follow, FOV scaling, and shake parameters.

@export_group("Follow & Orbit")
@export var pivot_offset: Vector3 = Vector3(0.0, 1.55, 0.0)
@export var base_arm_length: float = 4.6
@export var swing_arm_length: float = 5.8
@export var combat_arm_length: float = 4.2
@export var follow_smooth: float = 16.0
@export var arm_smooth: float = 6.5
@export var mouse_sensitivity: float = 0.0024
@export var min_pitch_deg: float = -72.0
@export var max_pitch_deg: float = 68.0

@export_group("Dynamic FOV & Banking")
@export var base_fov: float = 72.0
@export var max_fov: float = 94.0
@export var fov_speed_threshold: float = 12.0
@export var fov_max_speed: float = 44.0
@export var fov_smooth: float = 7.0
@export var velocity_look_ahead: float = 0.055
@export var swing_bank_angle_deg: float = 7.5

@export_group("Feedback")
@export var shake_decay: float = 3.2
@export var shake_max_offset: float = 0.35
@export var shake_enabled: bool = true
@export var shake_intensity_scale: float = 1.0
