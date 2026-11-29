class_name EnemyAI
extends CharacterBody3D

## 6-state Enemy AI controller supporting Striker, Enforcer, and Marksman archetypes with procedural meshes,
## NavigationAgent3D pursuit (with direct steering fallback), readable attack telegraphs, and web immobilization.

signal defeated(enemy: EnemyAI)

enum State {
	PATROL,
	ALERT,
	PURSUIT,
	ATTACK,
	STAGGER,
	RETREAT,
}

enum AttackPhase {
	NONE,
	WINDUP,
	RECOVERY,
}

const STATE_NAMES: Dictionary = {
	State.PATROL: &"PATROL",
	State.ALERT: &"ALERT",
	State.PURSUIT: &"PURSUIT",
	State.ATTACK: &"ATTACK",
	State.STAGGER: &"STAGGER",
	State.RETREAT: &"RETREAT",
}

const AGGRO_RANGE: float = 26.0
const ALERT_DURATION: float = 0.35
const ATTACK_WINDUP_DURATION: float = 0.48
const WEB_HITS_TO_IMMOBILIZE: int = 3
const WEB_STUN_DURATION: float = 5.0
const WEB_HIT_DECAY_TIME: float = 7.5
const GRAVITY: float = 28.0

var events: GameEvents = null
var player: Node3D = null
var archetype_name: StringName = &"Striker"
var squad_id: String = ""

var current_state: State = State.PATROL
var health: float = 75.0
var max_health: float = 75.0
var move_speed: float = 5.8
var attack_range: float = 2.4
var attack_damage: float = 12.0
var attack_recovery_duration: float = 0.52
var knockback_resistance: float = 1.0
var visual_scale: float = 1.0

var is_webbed: bool = false
var web_hits: int = 0

var _spawn_anchor: Vector3 = Vector3.ZERO
var _has_spawn_anchor: bool = false
var _patrol_target: Vector3 = Vector3.ZERO
var _patrol_wait_timer: float = 0.0
var _alert_timer: float = 0.0
var _attack_phase: AttackPhase = AttackPhase.NONE
var _attack_timer: float = 0.0
var _stagger_timer: float = 0.0
var _retreat_timer: float = 0.0
var _retreat_cooldown: float = 0.0
var _recently_staggered: bool = false
var _web_decay_timer: float = 0.0
var _hit_flash_timer: float = 0.0
var _nav_repath_timer: float = 0.0
var _throttle_timer: float = 0.0
var _ai_throttled: bool = false
var _is_defeated: bool = false
var _ko_timer: float = 0.0
var is_wall_pinned: bool = false
var _weapon_arm: Node3D
var _support_arm: Node3D
var _weapon_light: StandardMaterial3D
var _leg_l: Node3D
var _leg_r: Node3D
var _stride: float = 0.0
var _facing_yaw: float = 0.0

var _nav_agent: NavigationAgent3D = null
var _collision_shape: CollisionShape3D = null
var _visual_root: Node3D = null
var _body_meshes: Array[MeshInstance3D] = []
var _armor_mat: StandardMaterial3D = null
var _accent_mat: StandardMaterial3D = null
var _telegraph_ring: MeshInstance3D = null
var _telegraph_mat: StandardMaterial3D = null
var _web_cocoon: Node3D = null
var _health_bar_root: Node3D = null
var _health_fill_mesh: MeshInstance3D = null
var _health_fill_mat: StandardMaterial3D = null
var _muzzle_anchor: Marker3D = null


class EnemyEnergyBolt:
	extends Area3D

	var _dir: Vector3 = Vector3.FORWARD
	var _speed: float = 28.0
	var _damage: float = 11.0
	var _origin: Vector3 = Vector3.ZERO
	var _source: Node3D = null
	var _life: float = 2.2
	var _hit_done: bool = false

	func _init() -> void:
		collision_layer = 0
		collision_mask = PhysicsLayers.LAYER_WORLD | PhysicsLayers.LAYER_BUILDING | PhysicsLayers.LAYER_PLAYER
		monitoring = true
		monitorable = false

	func _ready() -> void:
		var col: CollisionShape3D = CollisionShape3D.new()
		var sph: SphereShape3D = SphereShape3D.new()
		sph.radius = 0.24
		col.shape = sph
		add_child(col)

		var mat: StandardMaterial3D = StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color(1.0, 0.35, 0.20, 1.0)
		mat.emission_enabled = true
		mat.emission = Color(1.0, 0.28, 0.12, 1.0)
		mat.emission_energy_multiplier = 2.6

		var mesh: CapsuleMesh = CapsuleMesh.new()
		mesh.radius = 0.08
		mesh.height = 0.55
		var inst: MeshInstance3D = MeshInstance3D.new()
		inst.mesh = mesh
		inst.material_override = mat
		inst.rotation = Vector3(PI * 0.5, 0.0, 0.0)
		inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(inst)

		body_entered.connect(_on_body_entered)

	func launch(start_pos: Vector3, dir: Vector3, dmg: float, source_node: Node3D) -> void:
		_dir = dir.normalized() if dir.length_squared() > 0.0001 else Vector3.FORWARD
		_damage = dmg
		_origin = start_pos
		_source = source_node
		if is_inside_tree():
			global_position = start_pos
		else:
			position = start_pos
		var z_axis: Vector3 = -_dir
		var up_ref: Vector3 = Vector3.UP if absf(z_axis.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
		var x_axis: Vector3 = up_ref.cross(z_axis).normalized()
		var y_axis: Vector3 = z_axis.cross(x_axis).normalized()
		transform.basis = Basis(x_axis, y_axis, z_axis)

	func _physics_process(delta: float) -> void:
		if _hit_done:
			return
		_life -= delta
		if _life <= 0.0:
			queue_free()
			return
		var step: Vector3 = _dir * _speed * delta
		if is_inside_tree():
			var world_3d: World3D = get_world_3d()
			if world_3d != null:
				var space_state: PhysicsDirectSpaceState3D = world_3d.direct_space_state
				if space_state != null:
					var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(global_position, global_position + step, collision_mask)
					if _source is CollisionObject3D:
						var src_col: CollisionObject3D = _source as CollisionObject3D
						q.exclude = [src_col.get_rid()]
					var res: Dictionary = space_state.intersect_ray(q)
					if not res.is_empty():
						var collider: Object = res.get("collider", null)
						_apply_impact(collider)
						return
			global_position += step

	func _on_body_entered(body: Node3D) -> void:
		if _hit_done or body == null or body == _source:
			return
		_apply_impact(body)

	func _apply_impact(target: Object) -> void:
		if _hit_done:
			return
		_hit_done = true
		set_deferred("monitoring", false)
		set_deferred("monitorable", false)
		if target != null and target != _source:
			var combat_node: Node = null
			if target is Node:
				var t_node: Node = target as Node
				combat_node = t_node.get_node_or_null("CombatController")
			if combat_node != null and combat_node.has_method("take_damage"):
				combat_node.call("take_damage", _damage, _origin)
			elif target.has_method("take_damage"):
				target.call("take_damage", _damage, _origin)
		queue_free()


func _init() -> void:
	collision_layer = PhysicsLayers.LAYER_ENEMY
	collision_mask = PhysicsLayers.MASK_ENEMY_COLLISION
	floor_max_angle = 0.872665


func _ready() -> void:
	add_to_group(&"enemies")
	collision_layer = PhysicsLayers.LAYER_ENEMY
	collision_mask = PhysicsLayers.MASK_ENEMY_COLLISION

	_ensure_base_nodes()
	if not _has_spawn_anchor:
		_spawn_anchor = global_position
		_has_spawn_anchor = true
	_pick_new_patrol_target()
	_configure_archetype(archetype_name)
	_build_procedural_visuals()
	_update_health_bar()


func setup(game_events: GameEvents, target_player: Node3D, archetype: StringName = &"Striker") -> void:
	events = game_events
	player = target_player
	archetype_name = archetype
	_is_defeated = false
	is_webbed = false
	web_hits = 0
	current_state = State.PATROL
	_attack_phase = AttackPhase.NONE
	_attack_timer = 0.0
	_stagger_timer = 0.0
	_retreat_timer = 0.0
	_recently_staggered = false
	if is_inside_tree():
		_spawn_anchor = global_position
		_has_spawn_anchor = true
		_pick_new_patrol_target()
	_configure_archetype(archetype_name)
	_ensure_base_nodes()
	_build_procedural_visuals()
	_update_health_bar()


func get_state_name() -> StringName:
	return STATE_NAMES.get(current_state, &"PATROL") as StringName


func is_defeated() -> bool:
	return _is_defeated


func set_ai_throttled(throttled: bool) -> void:
	_ai_throttled = throttled


func apply_hit(damage: float, knockback: Vector3, launch_up: float = 0.0) -> void:
	if _is_defeated:
		return

	health = maxf(0.0, health - maxf(0.0, damage))
	_hit_flash_timer = 0.14
	_update_health_flash(true)
	_update_health_bar()

	var kb_scale: float = 1.0 / maxf(0.5, knockback_resistance)
	velocity.x = knockback.x * kb_scale
	velocity.z = knockback.z * kb_scale
	if launch_up > 0.0:
		velocity.y = maxf(velocity.y, launch_up * kb_scale)

	if health <= 0.0:
		_trigger_defeat()
		return

	if not is_webbed:
		var stagger_dur: float = 0.55 if launch_up > 1.0 else 0.36
		_enter_stagger(stagger_dur, false)
	_recently_staggered = true


func apply_web_hit() -> void:
	if _is_defeated:
		return

	_hit_flash_timer = 0.10
	_update_health_flash(true)

	if is_webbed:
		_stagger_timer = maxf(_stagger_timer, WEB_STUN_DURATION * 0.5)
		return

	web_hits += 1
	_web_decay_timer = WEB_HIT_DECAY_TIME

	if web_hits >= WEB_HITS_TO_IMMOBILIZE:
		is_webbed = true
		_enter_stagger(WEB_STUN_DURATION, true)
	else:
		if current_state == State.PATROL:
			_enter_state(State.ALERT)
		elif current_state != State.STAGGER:
			_enter_stagger(0.24, false)


func apply_finisher_ko() -> void:
	if _is_defeated:
		return
	health = 0.0
	_update_health_bar()
	_trigger_defeat()


func _physics_process(delta: float) -> void:
	if _is_defeated:
		_process_ko_fade(delta)
		return

	if _hit_flash_timer > 0.0:
		_hit_flash_timer = maxf(0.0, _hit_flash_timer - delta)
		if _hit_flash_timer <= 0.0:
			_update_health_flash(false)

	if _retreat_cooldown > 0.0:
		_retreat_cooldown = maxf(0.0, _retreat_cooldown - delta)

	if not is_webbed and web_hits > 0:
		_web_decay_timer -= delta
		if _web_decay_timer <= 0.0:
			web_hits = 0

	if _ai_throttled and current_state == State.PATROL:
		_throttle_timer -= delta
		if _throttle_timer > 0.0:
			_apply_gravity(delta)
			move_and_slide()
			return
		_throttle_timer = 0.25

	_step_state_machine(delta)
	_apply_gravity(delta)
	move_and_slide()
	_update_telegraph_visual(delta)


func _step_state_machine(delta: float) -> void:
	var dist_to_player: float = _get_distance_to_player()

	match current_state:
		State.PATROL:
			if player != null and dist_to_player <= AGGRO_RANGE:
				_enter_state(State.ALERT)
				return
			_process_patrol(delta)

		State.ALERT:
			_alert_timer -= delta
			_damp_horizontal_velocity(delta, 18.0)
			if player != null:
				_face_point(player.global_position, delta, 12.0)
			if _alert_timer <= 0.0:
				_enter_state(State.PURSUIT)

		State.PURSUIT:
			if player == null:
				_enter_state(State.PATROL)
				return
			if dist_to_player <= attack_range:
				_enter_state(State.ATTACK)
				return
			_process_pursuit(delta)

		State.ATTACK:
			_process_attack(delta, dist_to_player)

		State.STAGGER:
			_stagger_timer -= delta
			_damp_horizontal_velocity(delta, 12.0 if is_webbed else 7.0)
			if _stagger_timer <= 0.0:
				is_webbed = false
				web_hits = 0
				if _web_cocoon != null:
					_web_cocoon.visible = false
				if player != null and health < max_health * 0.25 and _recently_staggered and _retreat_cooldown <= 0.0:
					_enter_state(State.RETREAT)
				elif player != null:
					_enter_state(State.PURSUIT)
				else:
					_enter_state(State.PATROL)

		State.RETREAT:
			_retreat_timer -= delta
			if player == null:
				_enter_state(State.PATROL)
				return
			var away_dir: Vector3 = global_position - player.global_position
			away_dir.y = 0.0
			if away_dir.length_squared() < 0.001:
				away_dir = Vector3.BACK
			else:
				away_dir = away_dir.normalized()
			var retreat_speed: float = move_speed * 0.85
			velocity.x = lerpf(velocity.x, away_dir.x * retreat_speed, clampf(delta * 10.0, 0.0, 1.0))
			velocity.z = lerpf(velocity.z, away_dir.z * retreat_speed, clampf(delta * 10.0, 0.0, 1.0))
			_face_point(player.global_position, delta, 10.0)
			if _retreat_timer <= 0.0:
				_enter_state(State.PURSUIT)


func _process_patrol(delta: float) -> void:
	if _patrol_wait_timer > 0.0:
		_patrol_wait_timer -= delta
		_damp_horizontal_velocity(delta, 14.0)
		return

	var to_patrol: Vector3 = _patrol_target - global_position
	to_patrol.y = 0.0
	if to_patrol.length() < 1.1:
		_patrol_wait_timer = 1.2
		_pick_new_patrol_target()
		return

	var dir: Vector3 = to_patrol.normalized()
	var patrol_speed: float = move_speed * 0.45
	velocity.x = lerpf(velocity.x, dir.x * patrol_speed, clampf(delta * 8.0, 0.0, 1.0))
	velocity.z = lerpf(velocity.z, dir.z * patrol_speed, clampf(delta * 8.0, 0.0, 1.0))
	_face_direction(dir, delta, 8.0)


func _process_pursuit(delta: float) -> void:
	var target_pos: Vector3 = player.global_position
	var desired_dir: Vector3 = _compute_pursuit_direction(target_pos, delta)

	# Marksman backs up slightly if player gets too close while trying to line up a shot
	if archetype_name == &"Marksman" and _get_distance_to_player() < 5.0:
		desired_dir = -desired_dir

	velocity.x = lerpf(velocity.x, desired_dir.x * move_speed, clampf(delta * 9.0, 0.0, 1.0))
	velocity.z = lerpf(velocity.z, desired_dir.z * move_speed, clampf(delta * 9.0, 0.0, 1.0))
	_face_direction(desired_dir, delta, 11.0)


func _compute_pursuit_direction(target_pos: Vector3, delta: float) -> Vector3:
	_nav_repath_timer -= delta
	if _nav_agent != null and _nav_agent.is_inside_tree():
		if _nav_repath_timer <= 0.0:
			_nav_repath_timer = 0.15
			_nav_agent.target_position = target_pos
		var nav_map: RID = _nav_agent.get_navigation_map()
		if nav_map.is_valid() and NavigationServer3D.map_get_iteration_id(nav_map) > 0:
			if not _nav_agent.is_navigation_finished():
				var next_point: Vector3 = _nav_agent.get_next_path_position()
				var nav_dir: Vector3 = Vector3(next_point.x - global_position.x, 0.0, next_point.z - global_position.z)
				if nav_dir.length_squared() > 0.01:
					return nav_dir.normalized()

	# Safe direct steering fallback when NavigationMesh is absent (e.g. test sandboxes)
	var direct: Vector3 = Vector3(target_pos.x - global_position.x, 0.0, target_pos.z - global_position.z)
	if direct.length_squared() > 0.001:
		return direct.normalized()
	return Vector3.FORWARD


func _process_attack(delta: float, dist_to_player: float) -> void:
	_damp_horizontal_velocity(delta, 16.0)
	if player != null:
		_face_point(player.global_position, delta, 14.0)

	_attack_timer -= delta
	if _attack_phase == AttackPhase.WINDUP:
		if _attack_timer <= 0.0:
			_execute_attack_strike()
			_attack_phase = AttackPhase.RECOVERY
			_attack_timer = attack_recovery_duration
			if _telegraph_ring != null:
				_telegraph_ring.visible = false
	elif _attack_phase == AttackPhase.RECOVERY:
		if _attack_timer <= 0.0:
			_attack_phase = AttackPhase.NONE
			if player == null:
				_enter_state(State.PATROL)
			elif dist_to_player <= attack_range * 1.1:
				_enter_state(State.ATTACK)
			else:
				_enter_state(State.PURSUIT)
	else:
		_enter_state(State.PURSUIT)


func _execute_attack_strike() -> void:
	if player == null or _is_defeated:
		return

	if archetype_name == &"Marksman":
		_fire_energy_bolt()
		return

	var dist: float = global_position.distance_to(player.global_position)
	var height_diff: float = absf(player.global_position.y - global_position.y)
	if dist <= attack_range + 0.95 and height_diff <= 2.4:
		var combat_ctrl: Node = _get_player_combat_controller()
		if combat_ctrl != null and combat_ctrl.has_method("take_damage"):
			combat_ctrl.call("take_damage", attack_damage, global_position)
		elif player.has_method("take_damage"):
			player.call("take_damage", attack_damage, global_position)


func _fire_energy_bolt() -> void:
	if player == null or not is_inside_tree():
		return
	var bolt: EnemyEnergyBolt = EnemyEnergyBolt.new()
	var spawn_parent: Node = get_parent() if get_parent() != null else self
	spawn_parent.add_child(bolt)
	var muzzle_pos: Vector3 = _muzzle_anchor.global_position if (_muzzle_anchor != null and _muzzle_anchor.is_inside_tree()) else (global_position + Vector3(0.0, 1.35, 0.0))
	var aim_pos: Vector3 = player.global_position + Vector3(0.0, 1.05, 0.0)
	var shot_dir: Vector3 = (aim_pos - muzzle_pos).normalized()
	bolt.launch(muzzle_pos, shot_dir, attack_damage, self)


func _enter_state(next_state: State) -> void:
	current_state = next_state
	if next_state != State.ATTACK:
		_attack_phase = AttackPhase.NONE
		if _telegraph_ring != null:
			_telegraph_ring.visible = false

	match next_state:
		State.ALERT:
			_alert_timer = ALERT_DURATION
		State.PURSUIT:
			_nav_repath_timer = 0.0
		State.ATTACK:
			_attack_phase = AttackPhase.WINDUP
			_attack_timer = ATTACK_WINDUP_DURATION
			if _telegraph_ring != null:
				_telegraph_ring.visible = true
			var combat_ctrl: Node = _get_player_combat_controller()
			if combat_ctrl != null and combat_ctrl.has_method("register_incoming_telegraph"):
				combat_ctrl.call("register_incoming_telegraph", self)
			if events != null and player != null:
				events.spider_sense_triggered.emit(global_position)
		State.RETREAT:
			_retreat_timer = 1.35
			_retreat_cooldown = 6.0
			_recently_staggered = false


func _enter_stagger(duration: float, webbed: bool) -> void:
	current_state = State.STAGGER
	_stagger_timer = maxf(0.15, duration)
	_attack_phase = AttackPhase.NONE
	if _telegraph_ring != null:
		_telegraph_ring.visible = false
	if webbed and _web_cocoon != null:
		_web_cocoon.visible = true


func _trigger_defeat() -> void:
	if _is_defeated:
		return
	_is_defeated = true
	_ko_timer = 3.0
	collision_layer = 0
	collision_mask = 0
	is_wall_pinned = is_webbed and _pin_to_nearby_wall()
	if not is_wall_pinned:
		_start_tumble()
	if _telegraph_ring != null:
		_telegraph_ring.visible = false
	if _health_bar_root != null:
		_health_bar_root.visible = false

	defeated.emit(self)
	if events != null:
		events.enemy_defeated.emit(archetype_name, global_position)


func _start_tumble() -> void:
	var body: RigidBody3D = RigidBody3D.new()
	body.name = "FallenBody"
	body.mass = 70.0 * visual_scale
	body.collision_layer = 0
	body.collision_mask = PhysicsLayers.MASK_WEB_ZIP
	body.continuous_cd = true
	add_child(body)
	body.position = Vector3.UP * 0.87 * visual_scale
	var shape: CollisionShape3D = CollisionShape3D.new()
	var capsule: CapsuleShape3D = CapsuleShape3D.new()
	capsule.radius = 0.28 * visual_scale
	capsule.height = 1.72 * visual_scale
	shape.shape = capsule
	body.add_child(shape)
	_visual_root.reparent(body, true)
	var push: Vector3 = Vector3(velocity.x, 0.0, velocity.z)
	if push.length_squared() < 0.5:
		push = _visual_root.global_basis.z.normalized() * 3.0
	body.linear_velocity = push.limit_length(17.0) + Vector3.UP * maxf(velocity.y, 1.8)
	body.angular_velocity = Vector3.UP.cross(push.normalized()) * clampf(push.length(), 3.5, 8.0)


func _pin_to_nearby_wall() -> bool:
	var origin: Vector3 = global_position + Vector3.UP * 1.0
	var closest: Dictionary = {}
	var reach: float = 1.8
	for direction: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3.FORWARD, Vector3.BACK]:
		var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(origin, origin + direction * reach, PhysicsLayers.LAYER_BUILDING)
		var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
		if not hit.is_empty() and absf(Vector3(hit["normal"]).y) < 0.35:
			closest = hit
			reach = origin.distance_to(hit["position"])
	if closest.is_empty():
		return false
	var normal: Vector3 = closest["normal"]
	var wall_pos: Vector3 = closest["position"]
	global_position = wall_pos - Vector3.UP * 0.82 + normal * 0.23
	_visual_root.global_basis = Basis.looking_at(normal, Vector3.UP).scaled(Vector3.ONE * visual_scale)
	_web_cocoon.visible = true
	var mat: Material = (_web_cocoon.get_child(0) as MeshInstance3D).material_override
	var tangent: Vector3 = Vector3.UP.cross(normal).normalized()
	for i: int in range(8):
		var angle: float = TAU * float(i) / 8.0
		var dir: Vector3 = tangent * cos(angle) + Vector3.UP * sin(angle)
		var end: Vector3 = wall_pos + dir * 0.91 + normal * 0.015
		var start: Vector3 = wall_pos + dir * 0.30 + normal * 0.47
		var silk: CylinderMesh = CylinderMesh.new()
		silk.top_radius = 0.012
		silk.bottom_radius = 0.023
		silk.height = start.distance_to(end)
		silk.radial_segments = 5
		var strand: MeshInstance3D = MeshInstance3D.new()
		strand.mesh = silk
		strand.material_override = mat
		add_child(strand)
		strand.global_position = (start + end) * 0.5
		strand.global_basis = Basis(Quaternion(Vector3.UP, start.direction_to(end)))
	return true


func _process_ko_fade(delta: float) -> void:
	_ko_timer -= delta
	if _ko_timer <= 0.0:
		queue_free()


func _apply_gravity(delta: float) -> void:
	if is_on_floor():
		if velocity.y < 0.0:
			velocity.y = -0.5
	else:
		velocity.y = maxf(velocity.y - GRAVITY * delta, -42.0)


func _damp_horizontal_velocity(delta: float, rate: float) -> void:
	velocity.x = lerpf(velocity.x, 0.0, clampf(rate * delta, 0.0, 1.0))
	velocity.z = lerpf(velocity.z, 0.0, clampf(rate * delta, 0.0, 1.0))


func _get_distance_to_player() -> float:
	if player == null or not is_instance_valid(player):
		return INF
	return global_position.distance_to(player.global_position)


func _get_player_combat_controller() -> Node:
	if player == null or not is_instance_valid(player):
		return null
	return player.get_node_or_null("CombatController")


func _face_point(target_pos: Vector3, delta: float, turn_rate: float) -> void:
	var dir: Vector3 = Vector3(target_pos.x - global_position.x, 0.0, target_pos.z - global_position.z)
	_face_direction(dir, delta, turn_rate)


func _face_direction(dir: Vector3, delta: float, turn_rate: float) -> void:
	var flat: Vector3 = Vector3(dir.x, 0.0, dir.z)
	if flat.length_squared() < 0.0005:
		return
	var target_yaw: float = atan2(-flat.x, -flat.z)
	_facing_yaw = lerp_angle(_facing_yaw, target_yaw, clampf(turn_rate * delta, 0.0, 1.0))
	if _visual_root != null:
		_visual_root.rotation.y = _facing_yaw


func _pick_new_patrol_target() -> void:
	var angle: float = randf_range(0.0, TAU)
	var radius: float = randf_range(2.5, 6.5)
	_patrol_target = _spawn_anchor + Vector3(cos(angle) * radius, 0.0, sin(angle) * radius)


func _configure_archetype(arch: StringName) -> void:
	match arch:
		&"Enforcer":
			max_health = 130.0
			health = max_health
			move_speed = 4.3
			attack_range = 2.65
			attack_damage = 20.0
			attack_recovery_duration = 0.68
			knockback_resistance = 1.45
			visual_scale = 1.24
		&"Marksman":
			max_health = 60.0
			health = max_health
			move_speed = 5.4
			attack_range = 18.0
			attack_damage = 11.0
			attack_recovery_duration = 0.72
			knockback_resistance = 0.90
			visual_scale = 0.96
		_:
			archetype_name = &"Striker"
			max_health = 75.0
			health = max_health
			move_speed = 6.2
			attack_range = 2.4
			attack_damage = 12.0
			attack_recovery_duration = 0.50
			knockback_resistance = 1.0
			visual_scale = 1.0


func _ensure_base_nodes() -> void:
	_collision_shape = get_node_or_null("CollisionShape3D") as CollisionShape3D
	if _collision_shape == null:
		_collision_shape = CollisionShape3D.new()
		_collision_shape.name = "CollisionShape3D"
		var cap: CapsuleShape3D = CapsuleShape3D.new()
		cap.radius = 0.42
		cap.height = 1.8
		_collision_shape.shape = cap
		_collision_shape.position = Vector3(0.0, 0.9, 0.0)
		add_child(_collision_shape)

	_nav_agent = get_node_or_null("NavigationAgent3D") as NavigationAgent3D
	if _nav_agent == null:
		_nav_agent = NavigationAgent3D.new()
		_nav_agent.name = "NavigationAgent3D"
		_nav_agent.path_desired_distance = 0.8
		_nav_agent.target_desired_distance = 1.6
		add_child(_nav_agent)


func _build_procedural_visuals() -> void:
	var old_visual: Node = get_node_or_null("VisualRoot")
	if old_visual != null:
		old_visual.name = "VisualRoot_Old"
		old_visual.queue_free()

	_body_meshes.clear()
	_visual_root = Node3D.new()
	_visual_root.name = "VisualRoot"
	_visual_root.scale = Vector3.ONE * visual_scale
	add_child(_visual_root)

	var primary_color: Color = Color(0.75, 0.18, 0.22)
	var accent_color: Color = Color(0.18, 0.20, 0.26)
	var visor_color: Color = Color(1.0, 0.35, 0.20)
	if archetype_name == &"Enforcer":
		primary_color = Color(0.82, 0.52, 0.12)
		accent_color = Color(0.20, 0.21, 0.24)
		visor_color = Color(1.0, 0.72, 0.16)
	elif archetype_name == &"Marksman":
		primary_color = Color(0.14, 0.58, 0.66)
		accent_color = Color(0.15, 0.18, 0.22)
		visor_color = Color(0.32, 0.96, 1.0)

	_armor_mat = StandardMaterial3D.new()
	_armor_mat.albedo_color = primary_color
	_armor_mat.roughness = 0.45
	_armor_mat.metallic = 0.32

	_accent_mat = StandardMaterial3D.new()
	_accent_mat.albedo_color = accent_color
	_accent_mat.roughness = 0.55
	_accent_mat.metallic = 0.22

	var visor_mat: StandardMaterial3D = StandardMaterial3D.new()
	visor_mat.albedo_color = visor_color
	visor_mat.emission_enabled = true
	visor_mat.emission = visor_color
	visor_mat.emission_energy_multiplier = 2.0

	# Torso & Legs
	_add_mesh_part("Torso", SphereMesh.new(), Vector3(0.48, 0.58, 0.28), Vector3(0.0, 1.15, 0.0), _armor_mat)
	_add_mesh_part("Pelvis", SphereMesh.new(), Vector3(0.40, 0.22, 0.24), Vector3(0.0, 0.78, 0.0), _accent_mat)
	_add_mesh_part("LegL", CapsuleMesh.new(), Vector3(0.18, 0.72, 0.18), Vector3(-0.13, 0.38, 0.0), _accent_mat)
	_add_mesh_part("LegR", CapsuleMesh.new(), Vector3(0.18, 0.72, 0.18), Vector3(0.13, 0.38, 0.0), _accent_mat)

	# Head & Glowing Optic Visor facing -Z
	_add_mesh_part("Head", SphereMesh.new(), Vector3(0.26, 0.28, 0.26), Vector3(0.0, 1.62, 0.0), _accent_mat)
	_add_mesh_part("Visor", BoxMesh.new(), Vector3(0.20, 0.07, 0.08), Vector3(0.0, 1.63, -0.12), visor_mat)

	# Arms & Archetype Shoulder Armor / Weapons
	var shoulder_size: Vector3 = Vector3(0.24, 0.22, 0.24) if archetype_name == &"Enforcer" else Vector3(0.16, 0.16, 0.16)
	_add_mesh_part("ShoulderL", SphereMesh.new(), shoulder_size, Vector3(-0.34, 1.36, 0.0), _armor_mat)
	_add_mesh_part("ShoulderR", SphereMesh.new(), shoulder_size, Vector3(0.34, 1.36, 0.0), _armor_mat)
	_add_mesh_part("ArmL", CapsuleMesh.new(), Vector3(0.14, 0.52, 0.14), Vector3(-0.34, 1.06, -0.06), _accent_mat)
	_add_mesh_part("ArmR", CapsuleMesh.new(), Vector3(0.14, 0.52, 0.14), Vector3(0.34, 1.06, -0.06), _accent_mat)

	_muzzle_anchor = Marker3D.new()
	_muzzle_anchor.name = "MuzzleAnchor"
	_muzzle_anchor.position = Vector3(0.28, 1.18, -0.68)
	_visual_root.add_child(_muzzle_anchor)

	var weapon_mat: StandardMaterial3D = StandardMaterial3D.new()
	weapon_mat.albedo_color = Color(0.75, 0.78, 0.84)
	weapon_mat.metallic = 0.75
	weapon_mat.roughness = 0.28

	if archetype_name == &"Enforcer":
		_add_mesh_part("MaulShaft", BoxMesh.new(), Vector3(0.07, 0.07, 0.92), Vector3(0.36, 0.96, -0.32), weapon_mat)
		_add_mesh_part("MaulHead", BoxMesh.new(), Vector3(0.26, 0.28, 0.34), Vector3(0.36, 0.96, -0.78), visor_mat)
	elif archetype_name == &"Marksman":
		_add_mesh_part("RifleBody", BoxMesh.new(), Vector3(0.09, 0.14, 0.78), Vector3(0.26, 1.16, -0.36), weapon_mat)
		_add_mesh_part("RifleCore", BoxMesh.new(), Vector3(0.05, 0.05, 0.45), Vector3(0.26, 1.20, -0.45), visor_mat)
	else:
		_add_mesh_part("GauntletBladeL", BoxMesh.new(), Vector3(0.05, 0.08, 0.42), Vector3(-0.34, 0.94, -0.26), visor_mat)
		_add_mesh_part("GauntletBladeR", BoxMesh.new(), Vector3(0.05, 0.08, 0.42), Vector3(0.34, 0.94, -0.26), visor_mat)

	_weapon_light = visor_mat
	_weapon_arm = Node3D.new()
	_weapon_arm.position = Vector3(0.34, 1.38, 0.0)
	_visual_root.add_child(_weapon_arm)
	_support_arm = Node3D.new()
	_support_arm.position = Vector3(-0.34, 1.38, 0.0)
	_visual_root.add_child(_support_arm)
	for part: MeshInstance3D in _body_meshes:
		if part.name == &"ArmL" or part.name == &"GauntletBladeL":
			part.reparent(_support_arm, true)
		elif part.name == &"ArmR" or String(part.name).begins_with("Maul") or String(part.name).begins_with("Rifle") or part.name == &"GauntletBladeR":
			part.reparent(_weapon_arm, true)
	_muzzle_anchor.reparent(_weapon_arm, true)
	_leg_l = _visual_root.get_node("LegL") as Node3D
	_leg_r = _visual_root.get_node("LegR") as Node3D
	_add_mesh_part("RaisedCollar", CapsuleMesh.new(), Vector3(0.27, 0.16, 0.22), Vector3(0.0, 1.49, 0.02), _armor_mat)
	for side: float in [-1.0, 1.0]:
		_add_mesh_part("UtilityPouch", BoxMesh.new(), Vector3(0.10, 0.13, 0.08), Vector3(side * 0.16, 0.83, -0.12), _accent_mat)
		_add_mesh_part("Boot", SphereMesh.new(), Vector3(0.17, 0.15, 0.29), Vector3(side * 0.13, 0.08, -0.055), _armor_mat)
		_add_mesh_part("ChestLamella", SphereMesh.new(), Vector3(0.25, 0.26, 0.11), Vector3(side * 0.115, 1.28, -0.13), _armor_mat)
	if archetype_name == &"Enforcer":
		_add_mesh_part("BallisticApron", SphereMesh.new(), Vector3(0.40, 0.36, 0.15), Vector3(0.0, 0.99, -0.16), _armor_mat)
	elif archetype_name == &"Marksman":
		_add_mesh_part("Rangefinder", SphereMesh.new(), Vector3(0.12, 0.10, 0.16), Vector3(0.09, 1.66, -0.14), visor_mat)
	else:
		_add_mesh_part("Harness", BoxMesh.new(), Vector3(0.065, 0.51, 0.05), Vector3(0.05, 1.12, -0.16), weapon_mat)
		(_visual_root.get_node("Harness") as Node3D).rotation.z = -0.49

	# Glowing Attack Telegraph Ring
	_telegraph_mat = StandardMaterial3D.new()
	_telegraph_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_telegraph_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_telegraph_mat.albedo_color = Color(1.0, 0.22, 0.14, 0.92)
	_telegraph_mat.emission_enabled = true
	_telegraph_mat.emission = Color(1.0, 0.24, 0.12, 1.0)
	_telegraph_mat.emission_energy_multiplier = 2.8
	_telegraph_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var ring_mesh: TorusMesh = TorusMesh.new()
	ring_mesh.inner_radius = 0.56
	ring_mesh.outer_radius = 0.66
	ring_mesh.rings = 20
	ring_mesh.ring_segments = 10
	_telegraph_ring = MeshInstance3D.new()
	_telegraph_ring.name = "TelegraphRing"
	_telegraph_ring.mesh = ring_mesh
	_telegraph_ring.material_override = _telegraph_mat
	_telegraph_ring.position = Vector3(0.0, 1.28, -0.15)
	_telegraph_ring.rotation = Vector3(PI * 0.5, 0.0, 0.0)
	_telegraph_ring.visible = false
	_telegraph_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_visual_root.add_child(_telegraph_ring)

	# Visible White Web Cocoon Mesh (shown when immobilized)
	_web_cocoon = Node3D.new()
	_web_cocoon.name = "WebCocoon"
	_web_cocoon.visible = is_webbed
	_visual_root.add_child(_web_cocoon)

	var web_mat: StandardMaterial3D = StandardMaterial3D.new()
	web_mat.albedo_color = Color(0.95, 0.97, 1.0, 0.90)
	web_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	web_mat.roughness = 0.35
	web_mat.emission_enabled = true
	web_mat.emission = Color(0.84, 0.92, 1.0, 1.0)
	web_mat.emission_energy_multiplier = 0.85

	var cocoon_cap: CapsuleMesh = CapsuleMesh.new()
	cocoon_cap.radius = 0.44
	cocoon_cap.height = 1.45
	cocoon_cap.radial_segments = 12
	cocoon_cap.rings = 4
	var cocoon_inst: MeshInstance3D = MeshInstance3D.new()
	cocoon_inst.name = "CocoonShell"
	cocoon_inst.mesh = cocoon_cap
	cocoon_inst.material_override = web_mat
	cocoon_inst.position = Vector3(0.0, 0.95, 0.0)
	_web_cocoon.add_child(cocoon_inst)

	for band_idx: int in range(3):
		var band_ring: TorusMesh = TorusMesh.new()
		band_ring.inner_radius = 0.38
		band_ring.outer_radius = 0.47
		band_ring.rings = 16
		band_ring.ring_segments = 8
		var band_inst: MeshInstance3D = MeshInstance3D.new()
		band_inst.name = "WebBand_%d" % band_idx
		band_inst.mesh = band_ring
		band_inst.material_override = web_mat
		band_inst.position = Vector3(0.0, 0.60 + float(band_idx) * 0.34, 0.0)
		band_inst.rotation = Vector3(0.28 if band_idx % 2 == 0 else -0.28, 0.0, 0.18)
		_web_cocoon.add_child(band_inst)

	# Floating 3D Health Bar
	_health_bar_root = Node3D.new()
	_health_bar_root.name = "HealthBar3D"
	_health_bar_root.position = Vector3(0.0, 2.08, 0.0)
	_visual_root.add_child(_health_bar_root)

	var bg_mat: StandardMaterial3D = StandardMaterial3D.new()
	bg_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bg_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	bg_mat.albedo_color = Color(0.08, 0.09, 0.12, 0.85)
	bg_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var bg_quad: QuadMesh = QuadMesh.new()
	bg_quad.size = Vector2(0.92, 0.11)
	var bg_inst: MeshInstance3D = MeshInstance3D.new()
	bg_inst.name = "HealthBg"
	bg_inst.mesh = bg_quad
	bg_inst.material_override = bg_mat
	bg_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_health_bar_root.add_child(bg_inst)

	_health_fill_mat = StandardMaterial3D.new()
	_health_fill_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_health_fill_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	_health_fill_mat.albedo_color = Color(0.94, 0.22, 0.22, 0.95)
	_health_fill_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var fill_quad: QuadMesh = QuadMesh.new()
	fill_quad.size = Vector2(0.86, 0.07)
	_health_fill_mesh = MeshInstance3D.new()
	_health_fill_mesh.name = "HealthFill"
	_health_fill_mesh.mesh = fill_quad
	_health_fill_mesh.material_override = _health_fill_mat
	_health_fill_mesh.position = Vector3(0.0, 0.0, 0.01)
	_health_fill_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_health_bar_root.add_child(_health_fill_mesh)


func _add_mesh_part(
	part_name: String,
	mesh_res: PrimitiveMesh,
	target_size: Vector3,
	pos: Vector3,
	mat: Material
) -> void:
	if mesh_res is BoxMesh:
		var b: BoxMesh = mesh_res as BoxMesh
		b.size = target_size
	elif mesh_res is CapsuleMesh:
		var c: CapsuleMesh = mesh_res as CapsuleMesh
		c.radius = target_size.x * 0.5
		c.height = target_size.y
		c.radial_segments = 8
		c.rings = 3
	elif mesh_res is SphereMesh:
		var s: SphereMesh = mesh_res as SphereMesh
		s.radius = target_size.x * 0.5
		s.height = target_size.y
		s.radial_segments = 10
		s.rings = 5

	var inst: MeshInstance3D = MeshInstance3D.new()
	inst.name = part_name
	inst.mesh = mesh_res
	inst.material_override = mat
	inst.position = pos
	if mesh_res is SphereMesh:
		inst.scale.z = target_size.z / target_size.x
	_visual_root.add_child(inst)
	_body_meshes.append(inst)


func _update_health_bar() -> void:
	if _health_fill_mesh == null:
		return
	var ratio: float = clampf(health / maxf(1.0, max_health), 0.0, 1.0)
	_health_fill_mesh.scale.x = maxf(0.001, ratio)
	_health_fill_mesh.position.x = -0.43 * (1.0 - ratio)
	if _health_fill_mat != null:
		if is_webbed:
			_health_fill_mat.albedo_color = Color(0.82, 0.94, 1.0, 0.95)
		elif ratio < 0.25:
			_health_fill_mat.albedo_color = Color(1.0, 0.65, 0.16, 0.95)
		else:
			_health_fill_mat.albedo_color = Color(0.94, 0.22, 0.22, 0.95)


func _update_health_flash(flashing: bool) -> void:
	if _armor_mat == null:
		return
	if flashing:
		_armor_mat.emission_enabled = true
		_armor_mat.emission = Color(1.0, 0.92, 0.82, 1.0)
		_armor_mat.emission_energy_multiplier = 2.2
	else:
		_armor_mat.emission_enabled = false


func _update_telegraph_visual(delta: float) -> void:
	var pace: float = Vector2(velocity.x, velocity.z).length()
	_stride += pace * delta * 3.3
	var stride: float = sin(_stride) * minf(pace / 6.0, 1.0)
	_leg_l.rotation.x = stride * 0.48
	_leg_r.rotation.x = -stride * 0.48
	var target_pose: Vector3 = Vector3(-stride * 0.24, 0.0, 0.0)
	if _attack_phase == AttackPhase.WINDUP:
		match archetype_name:
			&"Enforcer": target_pose = Vector3(-2.45, -0.26, -0.35)
			&"Marksman": target_pose = Vector3(-0.32, 0.22, 0.0)
			_: target_pose = Vector3(0.66, -0.7, -0.5)
	elif _attack_phase == AttackPhase.RECOVERY:
		target_pose = Vector3(-1.05, 0.25, -0.06) if archetype_name != &"Marksman" else Vector3(-0.52, 0.06, 0.0)
	_weapon_arm.rotation = _weapon_arm.rotation.lerp(target_pose, 1.0 - exp(-delta * 18.0))
	_support_arm.rotation.x = lerpf(_support_arm.rotation.x, -0.68 if current_state == State.ATTACK else stride * 0.24, 1.0 - exp(-delta * 11.0))
	_weapon_light.emission_energy_multiplier = 2.0
	if _telegraph_ring == null or not _telegraph_ring.visible:
		return
	var t: float = 1.0 - clampf(_attack_timer / ATTACK_WINDUP_DURATION, 0.0, 1.0)
	_weapon_light.emission_energy_multiplier = 2.0 + 6.0 * t
	var pulse: float = 1.0 + 0.28 * sin(t * TAU * 2.5)
	_telegraph_ring.scale = Vector3.ONE * lerpf(0.75, 1.25, t) * pulse
	_telegraph_ring.rotate_z(delta * 6.0)
