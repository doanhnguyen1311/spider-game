class_name CombatController
extends Node

## Player combat controller managing 4-hit melee combos, aerial juggling, dodge i-frames & Perfect Dodge,
## web-shot charges, Focus & cinematic finishers, health regeneration, and skill-tree tier upgrades.

@export var config: CombatConfig = preload("res://resources/default_combat_config.tres")

var player: PlayerController = null
var events: GameEvents = null

var health: float = 100.0
var max_health: float = 100.0
var focus: float = 0.0
var max_focus: float = 100.0
var web_charges: int = 5
var max_web_charges: int = 5
var web_recharge_ratio: float = 1.0
var combo_count: int = 0
var is_invulnerable: bool = false
var is_performing_finisher: bool = false
var locked_target: Node3D = null
var hitstop_active: bool = false
var web_strike_cooldown: float = 0.0
var impact_vfx_count: int = 0

var _combo_step: int = 0
var _combo_step_timer: float = 0.0
var _combo_reset_timer: float = 0.0
var _combo_count_timer: float = 0.0
var _attack_buffer_timer: float = 0.0

var _dodge_timer: float = 0.0
var _dodge_cooldown_timer: float = 0.0
var _iframe_timer: float = 0.0
var _finisher_timer: float = 0.0

var _incoming_telegraph_timer: float = 0.0
var _incoming_telegraph_source: Node3D = null
var _web_recharge_timer: float = 0.0
var _time_since_last_damage: float = 999.0
var _perfect_dodge_slowmo_timer: float = 0.0
var _hitstop_timer: float = 0.0
var _strike_target: EnemyAI
var _strike_time: float = 0.0
var _slam_armed: bool = false

var _damage_multiplier: float = 1.0
var _focus_gain_multiplier: float = 1.0
var _combat_tier: int = 0
var _web_tier: int = 0
var _focus_tier: int = 0
var _armor_tier: int = 0


func _ready() -> void:
	if config == null:
		config = CombatConfig.new()
	_sync_stats_from_config(true)


func _exit_tree() -> void:
	if Engine.time_scale != 1.0:
		Engine.time_scale = 1.0


func setup(p_player: PlayerController, p_events: GameEvents, p_config: CombatConfig = null) -> void:
	player = p_player
	events = p_events
	if p_config != null:
		config = p_config
	elif config == null:
		config = CombatConfig.new()

	_sync_stats_from_config(true)

	if events != null:
		if not events.player_landed.is_connected(_on_landed):
			events.player_landed.connect(_on_landed)
		if not events.trick_performed.is_connected(_on_trick_performed):
			events.trick_performed.connect(_on_trick_performed)
		events.player_health_changed.emit(health, max_health)
		events.player_focus_changed.emit(focus, max_focus)
		events.player_web_ammo_changed.emit(web_charges, max_web_charges, web_recharge_ratio)
		events.combo_updated.emit(combo_count)


func register_incoming_telegraph(source: Node3D) -> void:
	_incoming_telegraph_source = source
	_incoming_telegraph_timer = 0.55


func take_damage(amount: float, origin: Vector3 = Vector3.ZERO) -> void:
	if is_invulnerable or is_performing_finisher or health <= 0.0:
		return

	var dmg: float = maxf(0.0, amount)
	if dmg <= 0.0:
		return

	health = maxf(0.0, health - dmg)
	_time_since_last_damage = 0.0

	if combo_count > 0:
		combo_count = 0
		if events != null:
			events.combo_updated.emit(combo_count)

	if player != null and origin != Vector3.ZERO:
		var away: Vector3 = player.global_position - origin
		away.y = 0.0
		if away.length_squared() > 0.001:
			player.velocity += away.normalized() * 6.0

	if player != null and player.camera_rig != null:
		player.camera_rig.add_trauma(0.28)

	if events != null:
		events.player_damaged.emit(dmg, origin)
		events.player_health_changed.emit(health, max_health)

	if health <= 0.0 and events != null:
		events.player_ko.emit()


func heal_to_full() -> void:
	health = max_health
	_time_since_last_damage = config.regen_delay if config != null else 5.0
	if events != null:
		events.player_health_changed.emit(health, max_health)


func apply_upgrades(combat_tier: int, web_tier: int, focus_tier: int, armor_tier: int) -> void:
	_combat_tier = maxi(0, combat_tier)
	_web_tier = maxi(0, web_tier)
	_focus_tier = maxi(0, focus_tier)
	_armor_tier = maxi(0, armor_tier)

	_damage_multiplier = 1.0 + 0.18 * float(_combat_tier)
	_focus_gain_multiplier = 1.0 + 0.20 * float(_focus_tier)

	var old_max_hp: float = max_health
	var old_max_web: int = max_web_charges
	_sync_stats_from_config(false)

	if max_health > old_max_hp:
		health = minf(max_health, health + (max_health - old_max_hp))
	if max_web_charges > old_max_web:
		web_charges = mini(max_web_charges, web_charges + (max_web_charges - old_max_web))

	if events != null:
		events.player_health_changed.emit(health, max_health)
		events.player_web_ammo_changed.emit(web_charges, max_web_charges, web_recharge_ratio)


func _physics_process(delta: float) -> void:
	if config == null:
		config = CombatConfig.new()

	_update_timers(delta)
	_update_web_recharge(delta)
	_update_health_regen(delta)
	_update_locked_target()

	if player == null or player.controls_locked or health <= 0.0 or _strike_time > 0.0:
		return

	var input_node: PlayerInput = player.input_handler
	if input_node == null:
		return

	if input_node.consume_buffered(&"attack"):
		if player.is_dive_bombing:
			_slam_armed = true
			player.velocity.y = minf(player.velocity.y, -38.0)
			if player.visual_rig != null:
				player.visual_rig.play_combat_anim(&"attack_4")
		else:
			_attack_buffer_timer = config.attack_buffer_time

	if input_node.consume_buffered(&"dodge") and _dodge_cooldown_timer <= 0.0 and not is_performing_finisher:
		_perform_dodge(input_node)

	if _try_perform_finisher(input_node):
		return

	if input_node.consume_buffered(&"web_shot") and web_charges > 0 and not is_performing_finisher:
		_perform_web_shot()

	if input_node.consume_buffered(&"web_strike") and not is_performing_finisher:
		perform_web_strike()

	if _attack_buffer_timer > 0.0 and not is_performing_finisher and _dodge_timer <= 0.0 and _combo_step_timer <= 0.0:
		_attack_buffer_timer = 0.0
		if not perform_web_strike():
			_perform_melee_attack()


func _update_timers(delta: float) -> void:
	var real_dt: float = delta / maxf(Engine.time_scale, 0.05)
	var owns_time_scale: bool = hitstop_active or is_performing_finisher or _perfect_dodge_slowmo_timer > 0.0
	_hitstop_timer = maxf(0.0, _hitstop_timer - real_dt)
	hitstop_active = _hitstop_timer > 0.0
	_perfect_dodge_slowmo_timer = maxf(0.0, _perfect_dodge_slowmo_timer - real_dt)
	if is_performing_finisher:
		_finisher_timer = maxf(0.0, _finisher_timer - real_dt)
		if _finisher_timer <= 0.0:
			is_performing_finisher = false
			player.controls_locked = false
	if owns_time_scale:
		var time_scale: float = 1.0
		if hitstop_active:
			time_scale = 0.08
		elif is_performing_finisher:
			time_scale = lerpf(0.38, 1.0, smoothstep(0.15, 0.88, 1.0 - _finisher_timer / config.finisher_duration))
		elif _perfect_dodge_slowmo_timer > 0.0:
			time_scale = 0.45
		Engine.time_scale = time_scale

	if web_strike_cooldown > 0.0:
		web_strike_cooldown = maxf(0.0, web_strike_cooldown - delta)

	if _attack_buffer_timer > 0.0:
		_attack_buffer_timer = maxf(0.0, _attack_buffer_timer - delta)

	if _combo_step_timer > 0.0:
		_combo_step_timer = maxf(0.0, _combo_step_timer - delta)

	if _combo_reset_timer > 0.0:
		_combo_reset_timer = maxf(0.0, _combo_reset_timer - delta)
		if _combo_reset_timer <= 0.0 and _combo_step_timer <= 0.0:
			_combo_step = 0

	if _combo_count_timer > 0.0:
		_combo_count_timer = maxf(0.0, _combo_count_timer - delta)
		if _combo_count_timer <= 0.0 and combo_count > 0:
			combo_count = 0
			if events != null:
				events.combo_updated.emit(combo_count)

	if _dodge_timer > 0.0:
		_dodge_timer = maxf(0.0, _dodge_timer - delta)

	if _dodge_cooldown_timer > 0.0:
		_dodge_cooldown_timer = maxf(0.0, _dodge_cooldown_timer - delta)

	if _iframe_timer > 0.0:
		_iframe_timer = maxf(0.0, _iframe_timer - delta)
		is_invulnerable = _iframe_timer > 0.0 or is_performing_finisher
	else:
		is_invulnerable = is_performing_finisher

	if _incoming_telegraph_timer > 0.0:
		_incoming_telegraph_timer = maxf(0.0, _incoming_telegraph_timer - delta)
		if _incoming_telegraph_timer <= 0.0:
			_incoming_telegraph_source = null


func _update_web_recharge(delta: float) -> void:
	if web_charges >= max_web_charges:
		_web_recharge_timer = 0.0
		web_recharge_ratio = 1.0
		return

	var recharge_time: float = maxf(0.2, config.web_recharge_time)
	_web_recharge_timer += delta
	var prev_charges: int = web_charges
	while _web_recharge_timer >= recharge_time and web_charges < max_web_charges:
		_web_recharge_timer -= recharge_time
		web_charges += 1

	if web_charges >= max_web_charges:
		_web_recharge_timer = 0.0
		web_recharge_ratio = 1.0
	else:
		web_recharge_ratio = clampf(_web_recharge_timer / recharge_time, 0.0, 1.0)

	if events != null and (web_charges != prev_charges or web_charges < max_web_charges):
		events.player_web_ammo_changed.emit(web_charges, max_web_charges, web_recharge_ratio)


func _update_health_regen(delta: float) -> void:
	_time_since_last_damage += delta
	if health <= 0.0 or health >= max_health:
		return
	if _time_since_last_damage < config.regen_delay:
		return
	var prev_hp: float = health
	health = minf(max_health, health + config.health_regen_per_sec * delta)
	if events != null and absf(health - prev_hp) > 0.0005:
		events.player_health_changed.emit(health, max_health)


func _update_locked_target() -> void:
	if player == null or not is_inside_tree():
		locked_target = null
		return
	var max_range: float = maxf(config.web_strike_range, config.finisher_range)
	locked_target = _find_best_target(max_range)


func _find_best_target(max_range: float) -> Node3D:
	var tree: SceneTree = get_tree()
	if tree == null:
		return null

	var enemies: Array[Node] = tree.get_nodes_in_group(&"enemies")
	if enemies.is_empty():
		return null

	var aim_dir: Vector3 = player.get_aim_forward_flat()
	if player.input_handler != null:
		var move_dir: Vector3 = player.input_handler.get_world_move_direction()
		if move_dir.length_squared() > 0.01:
			aim_dir = move_dir.normalized()

	var best_enemy: Node3D = null
	var best_score: float = -INF

	for node: Node in enemies:
		var enemy_node: Node3D = node as Node3D
		if enemy_node == null or not is_instance_valid(enemy_node) or enemy_node.is_queued_for_deletion():
			continue
		if enemy_node.has_method("is_defeated") and bool(enemy_node.call("is_defeated")):
			continue

		var to_enemy: Vector3 = enemy_node.global_position - player.global_position
		var dist: float = to_enemy.length()
		if dist > max_range:
			continue

		var flat_to: Vector3 = Vector3(to_enemy.x, 0.0, to_enemy.z)
		var dot_val: float = 1.0
		if flat_to.length_squared() > 0.001:
			dot_val = aim_dir.dot(flat_to.normalized())

		if dot_val < -0.25 and dist > config.strike_reach * 1.1:
			continue

		var score: float = dot_val * 4.0 - dist * 0.45
		if score > best_score:
			best_score = score
			best_enemy = enemy_node

	return best_enemy


func _release_active_swing() -> void:
	if player != null and player.is_swinging and player.swing_controller != null:
		player.swing_controller.end_swing(player.velocity)
		if player.state_machine != null:
			player.state_machine.transition_to(MovementStateMachine.STATE_FALLING)


func _perform_melee_attack() -> void:
	_release_active_swing()

	_combo_step = (_combo_step % 4) + 1
	_combo_step_timer = config.combo_step_duration
	_combo_reset_timer = config.combo_reset_time
	var is_aerial: bool = not player.is_on_floor()

	var lunge_dir: Vector3 = player.get_aim_forward_flat()
	var melee_target: Node3D = null
	if is_instance_valid(locked_target) and player.global_position.distance_to(locked_target.global_position) <= config.target_lock_range:
		melee_target = locked_target
		var to_target: Vector3 = melee_target.global_position - player.global_position
		var flat_to: Vector3 = Vector3(to_target.x, 0.0, to_target.z)
		if flat_to.length_squared() > 0.001:
			lunge_dir = flat_to.normalized()
	elif player.input_handler != null:
		var move_dir: Vector3 = player.input_handler.get_world_move_direction()
		if move_dir.length_squared() > 0.01:
			lunge_dir = move_dir.normalized()

	player.update_facing_direction(lunge_dir, 1.0)

	var lunge_speed: float = config.attack_lunge_speed
	if melee_target != null:
		var dist_to_target: float = Vector3(
			melee_target.global_position.x - player.global_position.x,
			0.0,
			melee_target.global_position.z - player.global_position.z
		).length()
		if dist_to_target < 1.8:
			lunge_speed = minf(lunge_speed, dist_to_target * 3.0)

	player.velocity.x = lunge_dir.x * lunge_speed
	player.velocity.z = lunge_dir.z * lunge_speed
	if is_aerial:
		player.velocity.y = maxf(player.velocity.y, 3.2)

	if events != null:
		events.attack_performed.emit(_combo_step, is_aerial)

	var step_idx: int = clampi(_combo_step - 1, 0, maxi(0, config.combo_damages.size() - 1))
	var base_dmg: float = config.combo_damages[step_idx] if config.combo_damages.size() > 0 else 15.0
	var final_dmg: float = base_dmg * _damage_multiplier
	var is_critical: bool = _combo_step == 4
	var launch_up: float = config.aerial_launch_velocity if (is_aerial or _combo_step >= 3) else 0.0
	var knockback: Vector3 = lunge_dir * (10.5 if _combo_step == 4 else 5.0)

	var hit_targets: Array[Node3D] = _gather_melee_hits(lunge_dir, melee_target)
	for target_node: Node3D in hit_targets:
		if target_node.has_method("apply_hit"):
			target_node.call("apply_hit", final_dmg, knockback, launch_up)
		combo_count += 1
		_combo_count_timer = 4.0
		_add_focus(config.focus_per_hit * _focus_gain_multiplier)
		if events != null:
			events.hit_landed.emit(target_node, final_dmg, is_critical)
			events.combo_updated.emit(combo_count)
		spawn_impact_vfx(target_node.global_position + Vector3.UP * 0.9, knockback.normalized(), &"finisher_hit" if is_critical else &"melee_hit")

	if not hit_targets.is_empty() and (is_critical or (is_aerial and _combo_step >= 3)):
		_start_hitstop(0.050 if is_critical else 0.038)

	if is_critical and not hit_targets.is_empty() and player.camera_rig != null:
		player.camera_rig.add_trauma(0.18)


func _gather_melee_hits(forward_dir: Vector3, primary_target: Node3D) -> Array[Node3D]:
	var hits: Array[Node3D] = []
	var tree: SceneTree = get_tree()
	if tree == null:
		return hits

	var strike_center: Vector3 = player.global_position + forward_dir * 1.35 + Vector3(0.0, 1.0, 0.0)
	var enemies: Array[Node] = tree.get_nodes_in_group(&"enemies")

	for node: Node in enemies:
		var enemy_node: Node3D = node as Node3D
		if enemy_node == null or not is_instance_valid(enemy_node) or enemy_node.is_queued_for_deletion():
			continue
		if enemy_node.has_method("is_defeated") and bool(enemy_node.call("is_defeated")):
			continue

		var to_enemy: Vector3 = enemy_node.global_position - player.global_position
		var dist_from_player: float = to_enemy.length()
		var dist_from_strike: float = (enemy_node.global_position + Vector3(0.0, 1.0, 0.0)).distance_to(strike_center)
		var is_primary: bool = enemy_node == primary_target and dist_from_player <= config.strike_reach + 1.2
		if dist_from_player <= config.strike_reach or dist_from_strike <= 1.85 or is_primary:
			hits.append(enemy_node)

	return hits


func _perform_dodge(input_node: PlayerInput) -> void:
	_release_active_swing()

	_dodge_timer = config.dodge_duration
	_dodge_cooldown_timer = config.dodge_cooldown
	_iframe_timer = maxf(_iframe_timer, config.dodge_iframe_duration)
	is_invulnerable = true

	var dodge_dir: Vector3 = input_node.get_world_move_direction()
	if dodge_dir.length_squared() < 0.01:
		dodge_dir = -player.get_aim_forward_flat()
	else:
		dodge_dir = dodge_dir.normalized()

	player.update_facing_direction(dodge_dir, 1.0)
	player.velocity.x = dodge_dir.x * config.dodge_speed
	player.velocity.z = dodge_dir.z * config.dodge_speed
	if not player.is_on_floor():
		player.velocity.y = maxf(player.velocity.y, 2.8)

	var is_perfect: bool = _incoming_telegraph_timer > 0.0
	if is_perfect:
		_incoming_telegraph_timer = 0.0
		_incoming_telegraph_source = null
		_combo_count_timer = 4.0
		_add_focus(config.focus_per_perfect_dodge * _focus_gain_multiplier)
		if player.camera_rig != null:
			player.camera_rig.add_trauma(0.20)
		Engine.time_scale = 0.45
		_perfect_dodge_slowmo_timer = 0.14

	if events != null:
		events.dodge_performed.emit(is_perfect)


func _perform_web_shot() -> void:
	web_charges = maxi(0, web_charges - 1)
	var recharge_time: float = maxf(0.2, config.web_recharge_time)
	web_recharge_ratio = clampf(_web_recharge_timer / recharge_time, 0.0, 1.0)

	if events != null:
		events.player_web_ammo_changed.emit(web_charges, max_web_charges, web_recharge_ratio)
		events.sfx_requested.emit(&"web_shoot", player.global_position, false)

	var spawn_origin: Vector3 = player.global_position + Vector3(0.0, 1.35, 0.0)
	if player.visual_rig != null:
		spawn_origin = player.visual_rig.get_hand_world_pos(1)

	var aim_dir: Vector3 = player.get_aim_direction()
	if is_instance_valid(locked_target):
		var target_center: Vector3 = locked_target.global_position + Vector3(0.0, 1.0, 0.0)
		var to_target: Vector3 = target_center - spawn_origin
		if to_target.length_squared() > 0.001:
			aim_dir = to_target.normalized()
			player.update_facing_direction(Vector3(aim_dir.x, 0.0, aim_dir.z), 1.0)

	var proj: WebProjectile = WebProjectile.new()
	var spawn_parent: Node = player.get_parent()
	if spawn_parent == null:
		spawn_parent = get_tree().current_scene if get_tree() != null else self
	spawn_parent.add_child(proj)
	proj.launch(spawn_origin, aim_dir, config.web_projectile_speed, player)

func perform_web_strike() -> bool:
	var target: EnemyAI = locked_target as EnemyAI
	if not is_instance_valid(target) or target.is_defeated() or web_strike_cooldown > 0.0 or player == null:
		return false
	var distance: float = player.global_position.distance_to(target.global_position)
	if distance < config.strike_reach + 2.5 or distance > config.web_strike_range or not _clear_path(target):
		return false
	_release_active_swing()
	player.end_dive_bomb()
	_strike_target = target
	_strike_time = 0.65
	web_strike_cooldown = 0.65
	player.velocity = Vector3.ZERO
	if player.web_line_renderer != null:
		player.web_line_renderer.start_zip_web(target.global_position + Vector3.UP)
	if events != null:
		events.web_strike_performed.emit(target)
		events.sfx_requested.emit(&"web_strike", player.global_position, false)
	return true


func _clear_path(target: Node3D) -> bool:
	var ray: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(player.global_position + Vector3.UP, target.global_position + Vector3.UP, PhysicsLayers.MASK_WEB_ZIP)
	return player.get_world_3d().direct_space_state.intersect_ray(ray).is_empty()


func step_combat_motion(delta: float) -> bool:
	if is_performing_finisher:
		return true
	if _strike_time <= 0.0:
		return false
	_strike_time = maxf(0.0, _strike_time - delta)
	if not is_instance_valid(_strike_target) or _strike_target.is_defeated() or player.controls_locked or _strike_time <= 0.0:
		_finish_strike()
		return true
	var target: EnemyAI = _strike_target
	var offset: Vector3 = target.global_position - player.global_position
	var direction: Vector3 = offset.normalized()
	player.update_facing_direction(direction, delta)
	var travel: float = minf(maxf(offset.length() - 1.15, 0.0), delta * 40.0)
	if player.web_line_renderer != null:
		player.web_line_renderer.update_zip_endpoint(target.global_position + Vector3.UP)
	var collision: KinematicCollision3D = player.move_and_collide(direction * travel) if travel > 0.001 else null
	if collision != null and collision.get_collider() != target:
		_finish_strike()
		return true
	if collision != null or player.global_position.distance_to(target.global_position) <= 1.45:
		_finish_strike()
		locked_target = target
		_perform_melee_attack()
		if events != null:
			events.sfx_requested.emit(&"punch", target.global_position, true)
		spawn_impact_vfx(target.global_position + Vector3.UP * 0.95, direction, &"web_strike")
		_start_hitstop(0.042)
	return true


func _finish_strike() -> void:
	_strike_time = 0.0
	_strike_target = null
	player.velocity = Vector3.ZERO
	if player.web_line_renderer != null:
		player.web_line_renderer.end_zip_web()


func _on_landed(impact_speed: float, _rolled: bool) -> void:
	if not _slam_armed:
		return
	_slam_armed = false
	if impact_speed < 18.0:
		return
	for node: Node in get_tree().get_nodes_in_group(&"enemies"):
		var enemy: EnemyAI = node as EnemyAI
		if enemy == null or enemy.is_defeated() or enemy.global_position.distance_to(player.global_position) > 4.5 or not _clear_path(enemy):
			continue
		var away: Vector3 = player.global_position.direction_to(enemy.global_position)
		var damage: float = 28.0 * _damage_multiplier
		enemy.apply_hit(damage, away * 13.5, 8.0)
		if events != null:
			events.hit_landed.emit(enemy, damage, true)
	spawn_impact_vfx(player.global_position + Vector3.UP * 0.18, Vector3.UP, &"aerial_slam")
	_start_hitstop(0.045)


func _try_perform_finisher(input_node: PlayerInput) -> bool:
	var pressed_finisher: bool = input_node.consume_buffered(&"finisher")
	var wants_interact_finisher: bool = input_node.has_buffered(&"interact") and focus >= config.finisher_focus_cost

	if not pressed_finisher and not wants_interact_finisher:
		return false
	if is_performing_finisher or focus < config.finisher_focus_cost:
		return false

	var target: Node3D = null
	if is_instance_valid(locked_target) and player.global_position.distance_to(locked_target.global_position) <= config.finisher_range:
		target = locked_target
	else:
		target = _find_best_target(config.finisher_range)

	if target == null or not _clear_path(target):
		return false

	if wants_interact_finisher:
		input_node.consume_buffered(&"interact")

	_release_active_swing()

	focus = maxf(0.0, focus - config.finisher_focus_cost)
	is_performing_finisher = true
	player.controls_locked = true
	_finisher_timer = config.finisher_duration
	_iframe_timer = maxf(_iframe_timer, config.finisher_duration + 0.15)
	is_invulnerable = true

	var to_target: Vector3 = target.global_position - player.global_position
	var flat_to: Vector3 = Vector3(to_target.x, 0.0, to_target.z)
	if flat_to.length_squared() > 0.001:
		var dir: Vector3 = flat_to.normalized()
		player.update_facing_direction(dir, 1.0)
		var dash_pos: Vector3 = target.global_position - dir * 1.35
		dash_pos.y = maxf(player.global_position.y, target.global_position.y)
		player.move_and_collide(dash_pos - player.global_position)
		player.velocity = Vector3.ZERO

	spawn_impact_vfx(target.global_position + Vector3.UP, player.global_position.direction_to(target.global_position), &"finisher_hit")
	if target.has_method("apply_finisher_ko"):
		target.call("apply_finisher_ko")

	combo_count += 2
	_combo_count_timer = 4.0

	if player.camera_rig != null:
		player.camera_rig.add_trauma(0.35)
	_start_hitstop(0.050)

	if events != null:
		events.player_focus_changed.emit(focus, max_focus)
		events.combo_updated.emit(combo_count)
		events.finisher_performed.emit(target)
		events.finisher_camera_requested.emit(target, config.finisher_duration)

	return true

func can_perform_finisher() -> bool:
	return not is_performing_finisher and focus >= config.finisher_focus_cost and is_instance_valid(locked_target) and player.global_position.distance_to(locked_target.global_position) <= config.finisher_range

func is_finisher_ready() -> bool:
	return can_perform_finisher()

func get_finisher_target() -> Node3D:
	return locked_target

func _start_hitstop(duration: float) -> void:
	var clamped_duration: float = clampf(duration, 0.035, 0.055)
	_hitstop_timer = maxf(_hitstop_timer, clamped_duration)
	hitstop_active = true
	Engine.time_scale = 0.08
	if events != null:
		events.hitstop_started.emit(clamped_duration)

func spawn_impact_vfx(world_pos: Vector3, impact_dir: Vector3, effect_name: StringName) -> void:
	impact_vfx_count += 1
	if events != null:
		events.impact_vfx_requested.emit(world_pos, impact_dir, effect_name)
	if player == null or player.get_parent() == null or DisplayServer.get_name().to_lower().contains("headless"):
		return
	var burst: CPUParticles3D = CPUParticles3D.new()
	burst.name = "ImpactVFX_%d" % impact_vfx_count
	burst.amount = 12 if effect_name != &"finisher_hit" else 22
	burst.one_shot = true
	burst.explosiveness = 0.95
	burst.lifetime = 0.24
	burst.initial_velocity_min = 4.0
	burst.initial_velocity_max = 10.0
	burst.spread = 55.0
	burst.direction = impact_dir if impact_dir.length_squared() > 0.01 else Vector3.UP
	burst.gravity = Vector3(0.0, -8.0, 0.0)
	var spark: SphereMesh = SphereMesh.new()
	spark.radius = 0.035
	spark.height = 0.12
	spark.radial_segments = 5
	spark.rings = 3
	var spark_mat: StandardMaterial3D = StandardMaterial3D.new()
	spark_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	spark_mat.albedo_color = Color(0.75, 0.9, 1.0) if effect_name == &"web_shot" else Color(1.0, 0.57, 0.20)
	spark_mat.emission_enabled = true
	spark_mat.emission = spark_mat.albedo_color
	spark_mat.emission_energy_multiplier = 6.0
	spark.material = spark_mat
	burst.mesh = spark
	player.get_parent().add_child(burst)
	burst.global_position = world_pos
	burst.emitting = true
	if effect_name in [&"finisher_hit", &"aerial_slam", &"web_strike"]:
		var rim: TorusMesh = TorusMesh.new()
		rim.inner_radius = 0.43
		rim.outer_radius = 0.46
		rim.rings = 24
		rim.ring_segments = 4
		rim.material = spark_mat
		var ring: MeshInstance3D = MeshInstance3D.new()
		ring.mesh = rim
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		burst.add_child(ring)
		ring.basis = Basis(Quaternion(Vector3.UP, burst.direction.normalized()))
		ring.scale = Vector3.ONE * 0.15
		var expansion: Tween = ring.create_tween()
		expansion.tween_property(ring, "scale", Vector3.ONE * 2.25, 0.13)
		expansion.tween_callback(ring.queue_free)
	burst.finished.connect(burst.queue_free)


func _add_focus(amount: float) -> void:
	var prev_focus: float = focus
	focus = clampf(focus + maxf(0.0, amount), 0.0, max_focus)
	if events != null and absf(focus - prev_focus) > 0.0005:
		events.player_focus_changed.emit(focus, max_focus)


func _on_trick_performed(_trick_name: String, bonus_focus: float, _bonus_xp: int) -> void:
	_add_focus(bonus_focus * _focus_gain_multiplier)


func _sync_stats_from_config(reset_current: bool) -> void:
	var base_hp: float = config.max_health if config != null else 100.0
	var base_focus: float = config.max_focus if config != null else 100.0
	var base_web: int = config.max_web_charges if config != null else 5

	max_health = base_hp + 25.0 * float(_armor_tier)
	max_focus = base_focus
	max_web_charges = base_web + _web_tier

	if reset_current:
		health = max_health
		focus = 0.0
		web_charges = max_web_charges
		web_recharge_ratio = 1.0
		_web_recharge_timer = 0.0
		_time_since_last_damage = config.regen_delay if config != null else 5.0
