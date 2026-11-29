class_name ProgressionSystem
extends Node

## Tracks XP, player level, skill points, upgrade tiers, and applies stat scaling live.

const MAX_SKILL_TIER: int = 3

const SKILL_SWING_MOMENTUM: StringName = &"swing_momentum"
const SKILL_WEB_CAPACITY: StringName = &"web_capacity"
const SKILL_COMBAT_MASTERY: StringName = &"combat_mastery"
const SKILL_FOCUS_SURGE: StringName = &"focus_surge"
const SKILL_SUIT_ARMOR: StringName = &"suit_armor"

const _SKILL_ORDER: Array[StringName] = [
	SKILL_SWING_MOMENTUM,
	SKILL_WEB_CAPACITY,
	SKILL_COMBAT_MASTERY,
	SKILL_FOCUS_SURGE,
	SKILL_SUIT_ARMOR
]

const _SKILL_METADATA: Dictionary = {
	SKILL_SWING_MOMENTUM: {
		"name": "Swing Momentum",
		"description": "+12% swing pump acceleration & release boost per tier."
	},
	SKILL_WEB_CAPACITY: {
		"name": "Web Capacity",
		"description": "+1 max web charge & faster web recharge per tier."
	},
	SKILL_COMBAT_MASTERY: {
		"name": "Combat Mastery",
		"description": "+18% melee combo damage per tier."
	},
	SKILL_FOCUS_SURGE: {
		"name": "Focus Surge",
		"description": "+20% focus gain per hit & perfect dodge per tier."
	},
	SKILL_SUIT_ARMOR: {
		"name": "Suit Armor",
		"description": "+25 max health & faster health regeneration per tier."
	}
}

var xp: int = 0
var level: int = 1
var skill_points: int = 0
var completed_missions: int = 0
var total_defeated: int = 0

var _game_events: GameEvents = null
var _player: Node = null
var _combat: Node = null

var _skill_tiers: Dictionary = {
	SKILL_SWING_MOMENTUM: 0,
	SKILL_WEB_CAPACITY: 0,
	SKILL_COMBAT_MASTERY: 0,
	SKILL_FOCUS_SURGE: 0,
	SKILL_SUIT_ARMOR: 0
}

var _swing_base_captured: bool = false
var _base_pump_accel: float = 15.0
var _base_release_up_boost: float = 4.5
var _base_release_forward_boost: float = 2.5
var _base_swing_jump_forward_boost: float = 6.0

var _combat_base_captured: bool = false
var _base_max_web_charges: int = 5
var _base_web_recharge_time: float = 2.4
var _base_combo_damages: PackedFloat32Array = PackedFloat32Array([14.0, 16.0, 20.0, 28.0])
var _base_focus_per_hit: float = 11.0
var _base_focus_per_perfect_dodge: float = 28.0
var _base_max_health: float = 100.0
var _base_health_regen_per_sec: float = 4.0

func setup(game_events: GameEvents, player: Node, combat: Node) -> void:
	_game_events = game_events
	_player = player
	_combat = combat
	if _combat == null and _player != null:
		_combat = _player.get_node_or_null("CombatController")

	_capture_base_stats()

	if _game_events != null:
		if not _game_events.mission_completed.is_connected(_on_mission_completed):
			_game_events.mission_completed.connect(_on_mission_completed)
		if not _game_events.enemy_defeated.is_connected(_on_enemy_defeated):
			_game_events.enemy_defeated.connect(_on_enemy_defeated)
		if not _game_events.trick_performed.is_connected(_on_trick_performed):
			_game_events.trick_performed.connect(_on_trick_performed)

	apply_all_upgrades()

func add_xp(amount: int) -> void:
	if amount <= 0:
		return

	xp += amount
	while xp >= get_xp_required_for_level(level + 1):
		level += 1
		skill_points += 1
		if _game_events != null:
			_game_events.level_up.emit(level, skill_points)
			_game_events.toast_requested.emit(
				"Level Up!",
				"Level %d — +1 Skill Point" % level,
				Color(1.0, 0.85, 0.25)
			)

	if _game_events != null:
		_game_events.xp_gained.emit(amount, xp, level)

func get_xp_required_for_level(target_level: int) -> int:
	if target_level <= 1:
		return 0
	var total_needed: int = 0
	for lvl: int in range(1, target_level):
		total_needed += 200 + (lvl - 1) * 100
	return total_needed

func purchase_upgrade(skill_id: StringName) -> bool:
	if not _skill_tiers.has(skill_id):
		return false
	if skill_points <= 0:
		return false
	var current_tier: int = int(_skill_tiers[skill_id])
	if current_tier >= MAX_SKILL_TIER:
		return false

	skill_points -= 1
	var new_tier: int = current_tier + 1
	_skill_tiers[skill_id] = new_tier
	apply_all_upgrades()

	if _game_events != null:
		_game_events.skill_upgraded.emit(skill_id, new_tier)
		_game_events.sfx_requested.emit(&"skill_upgrade", Vector3.ZERO, false)
	return true

func apply_all_upgrades() -> void:
	_capture_base_stats()

	var swing_tier: int = get_skill_tier(SKILL_SWING_MOMENTUM)
	var web_tier: int = get_skill_tier(SKILL_WEB_CAPACITY)
	var combat_tier: int = get_skill_tier(SKILL_COMBAT_MASTERY)
	var focus_tier: int = get_skill_tier(SKILL_FOCUS_SURGE)
	var armor_tier: int = get_skill_tier(SKILL_SUIT_ARMOR)

	var swing_cfg: SwingConfig = _resolve_swing_config()
	if swing_cfg != null:
		var swing_mult: float = 1.0 + 0.12 * float(swing_tier)
		swing_cfg.pump_acceleration = _base_pump_accel * swing_mult
		swing_cfg.release_up_boost = _base_release_up_boost * swing_mult
		swing_cfg.release_forward_boost = _base_release_forward_boost * swing_mult
		swing_cfg.swing_jump_forward_boost = _base_swing_jump_forward_boost * swing_mult

	var combat_cfg: CombatConfig = _resolve_combat_config()
	if combat_cfg != null:
		combat_cfg.max_web_charges = _base_max_web_charges + web_tier
		combat_cfg.web_recharge_time = _base_web_recharge_time / (1.0 + 0.15 * float(web_tier))

		var dmg_mult: float = 1.0 + 0.18 * float(combat_tier)
		var scaled_damages: PackedFloat32Array = PackedFloat32Array()
		for base_dmg: float in _base_combo_damages:
			scaled_damages.append(base_dmg * dmg_mult)
		combat_cfg.combo_damages = scaled_damages

		var focus_mult: float = 1.0 + 0.20 * float(focus_tier)
		combat_cfg.focus_per_hit = _base_focus_per_hit * focus_mult
		combat_cfg.focus_per_perfect_dodge = _base_focus_per_perfect_dodge * focus_mult

		var new_max_hp: float = _base_max_health + 25.0 * float(armor_tier)
		combat_cfg.max_health = new_max_hp
		combat_cfg.health_regen_per_sec = _base_health_regen_per_sec * (1.0 + 0.20 * float(armor_tier))

	if _combat != null:
		if _combat.has_method("apply_progression_stats"):
			_combat.call("apply_progression_stats", combat_cfg)
		elif _combat.has_method("refresh_stats_from_config"):
			_combat.call("refresh_stats_from_config")
		else:
			if combat_cfg != null:
				if _combat.get("max_health") != null:
					_combat.set("max_health", combat_cfg.max_health)
				if _combat.get("max_web_charges") != null:
					_combat.set("max_web_charges", combat_cfg.max_web_charges)
				if _combat.get("current_health") != null and _combat.get("max_health") != null:
					var cur_hp: float = float(_combat.get("current_health"))
					_combat.set("current_health", minf(cur_hp, combat_cfg.max_health))

func get_skill_tier(skill_id: StringName) -> int:
	if not _skill_tiers.has(skill_id):
		return 0
	return clampi(int(_skill_tiers[skill_id]), 0, MAX_SKILL_TIER)

func get_all_skills() -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	for sid: StringName in _SKILL_ORDER:
		var meta: Dictionary = _SKILL_METADATA.get(sid, {}) as Dictionary
		list.append({
			"id": sid,
			"name": str(meta.get("name", String(sid))),
			"description": str(meta.get("description", "")),
			"tier": get_skill_tier(sid),
			"max_tier": MAX_SKILL_TIER,
			"cost": 1
		})
	return list

func to_dict() -> Dictionary:
	var skills_out: Dictionary = {}
	for sid: StringName in _SKILL_ORDER:
		skills_out[String(sid)] = get_skill_tier(sid)
	return {
		"xp": xp,
		"level": level,
		"skill_points": skill_points,
		"completed_missions": completed_missions,
		"total_defeated": total_defeated,
		"skills": skills_out
	}

func from_dict(data: Dictionary) -> void:
	if data.is_empty():
		return

	xp = maxi(0, int(data.get("xp", 0)))
	level = maxi(1, int(data.get("level", 1)))
	skill_points = maxi(0, int(data.get("skill_points", 0)))
	completed_missions = maxi(0, int(data.get("completed_missions", 0)))
	total_defeated = maxi(0, int(data.get("total_defeated", 0)))

	var skills_val: Variant = data.get("skills", {})
	if skills_val is Dictionary:
		var skills_dict: Dictionary = skills_val as Dictionary
		for sid: StringName in _SKILL_ORDER:
			var key: String = String(sid)
			if skills_dict.has(key):
				_skill_tiers[sid] = clampi(int(skills_dict[key]), 0, MAX_SKILL_TIER)
			elif skills_dict.has(sid):
				_skill_tiers[sid] = clampi(int(skills_dict[sid]), 0, MAX_SKILL_TIER)
			else:
				_skill_tiers[sid] = 0

	apply_all_upgrades()

func _capture_base_stats() -> void:
	if not _swing_base_captured:
		var swing_cfg: SwingConfig = _resolve_swing_config()
		if swing_cfg != null:
			_base_pump_accel = swing_cfg.pump_acceleration
			_base_release_up_boost = swing_cfg.release_up_boost
			_base_release_forward_boost = swing_cfg.release_forward_boost
			_base_swing_jump_forward_boost = swing_cfg.swing_jump_forward_boost
			_swing_base_captured = true

	if not _combat_base_captured:
		var combat_cfg: CombatConfig = _resolve_combat_config()
		if combat_cfg != null:
			_base_max_web_charges = combat_cfg.max_web_charges
			_base_web_recharge_time = combat_cfg.web_recharge_time
			_base_combo_damages = combat_cfg.combo_damages.duplicate()
			_base_focus_per_hit = combat_cfg.focus_per_hit
			_base_focus_per_perfect_dodge = combat_cfg.focus_per_perfect_dodge
			_base_max_health = combat_cfg.max_health
			_base_health_regen_per_sec = combat_cfg.health_regen_per_sec
			_combat_base_captured = true

func _resolve_swing_config() -> SwingConfig:
	if _player == null:
		return null
	var cfg_var: Variant = _player.get("swing_config")
	if cfg_var is SwingConfig:
		return cfg_var as SwingConfig
	var swing_ctrl: Node = _player.get_node_or_null("SwingController")
	if swing_ctrl != null:
		var ctrl_cfg: Variant = swing_ctrl.get("swing_config")
		if ctrl_cfg is SwingConfig:
			return ctrl_cfg as SwingConfig
	return null

func _resolve_combat_config() -> CombatConfig:
	if _combat != null:
		var cfg_var: Variant = _combat.get("combat_config")
		if cfg_var is CombatConfig:
			return cfg_var as CombatConfig
		var alt_var: Variant = _combat.get("config")
		if alt_var is CombatConfig:
			return alt_var as CombatConfig
	if _player != null:
		var p_cfg: Variant = _player.get("combat_config")
		if p_cfg is CombatConfig:
			return p_cfg as CombatConfig
	return null

func _on_mission_completed(_mission_id: String, _title: String, reward_xp: int) -> void:
	completed_missions += 1
	add_xp(reward_xp)

func _on_enemy_defeated(_enemy_type: StringName, _world_pos: Vector3) -> void:
	total_defeated += 1
	add_xp(25)

func _on_trick_performed(_trick_name: String, _bonus_focus: float, bonus_xp: int) -> void:
	if bonus_xp > 0:
		add_xp(bonus_xp)
