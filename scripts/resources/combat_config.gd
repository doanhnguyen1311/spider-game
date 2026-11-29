class_name CombatConfig
extends Resource

## Tunable player melee combo, dodge, web-shot, finisher, and defense stats.

@export_group("Vitals & Focus")
@export var max_health: float = 100.0
@export var health_regen_per_sec: float = 4.0
@export var regen_delay: float = 5.0
@export var max_focus: float = 100.0
@export var finisher_focus_cost: float = 100.0
@export var focus_per_hit: float = 11.0
@export var focus_per_perfect_dodge: float = 28.0

@export_group("Melee Combo")
@export var combo_damages: PackedFloat32Array = PackedFloat32Array([14.0, 16.0, 20.0, 28.0])
@export var combo_step_duration: float = 0.28
@export var combo_reset_time: float = 0.75
@export var attack_buffer_time: float = 0.22
@export var web_strike_range: float = 19.0
@export var target_lock_range: float = 11.0
@export var strike_reach: float = 3.1
@export var attack_lunge_speed: float = 16.0
@export var aerial_launch_velocity: float = 9.5

@export_group("Dodge & Web Shot")
@export var dodge_speed: float = 20.0
@export var dodge_duration: float = 0.32
@export var dodge_iframe_duration: float = 0.35
@export var dodge_cooldown: float = 0.45
@export var max_web_charges: int = 5
@export var web_recharge_time: float = 2.4
@export var web_projectile_speed: float = 65.0
@export var web_hits_to_immobilize: int = 3
@export var web_stun_duration: float = 5.0

@export_group("Finisher")
@export var finisher_range: float = 12.5
@export var finisher_duration: float = 0.9
