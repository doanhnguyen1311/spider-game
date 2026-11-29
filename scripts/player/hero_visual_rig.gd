class_name HeroVisualRig
extends Node3D

## Stylized articulated "Crimson Weaver" superhero rig with AnimationTree state machine and procedural pose.

const ALL_STATES: Array[StringName] = [
	&"idle",
	&"run",
	&"sprint",
	&"jump",
	&"fall",
	&"swing",
	&"wall_run",
	&"wall_climb",
	&"web_zip",
	&"land",
	&"attack_1",
	&"attack_2",
	&"attack_3",
	&"attack_4",
	&"dodge",
	&"finisher",
	&"air_trick",
]

const COMBAT_ONE_SHOTS: Dictionary = {
	&"attack_1": 0.30,
	&"attack_2": 0.32,
	&"attack_3": 0.40,
	&"attack_4": 0.46,
	&"dodge": 0.32,
	&"finisher": 0.58,
	&"air_trick": 0.54,
	&"land": 0.22,
}

var _events: GameEvents

var _visual_root: Node3D
var _pelvis: Node3D
var _torso: Node3D
var _neck: Node3D
var _head: Node3D

var _left_shoulder: Node3D
var _left_elbow: Node3D
var _left_hand_anchor: Marker3D
var _right_shoulder: Node3D
var _right_elbow: Node3D
var _right_hand_anchor: Marker3D

var _left_hip: Node3D
var _left_knee: Node3D
var _left_foot: Node3D
var _right_hip: Node3D
var _right_knee: Node3D
var _right_foot: Node3D

var _speed_particles: CPUParticles3D
var _spider_sense_aura: Node3D
var _spider_sense_mat: StandardMaterial3D

var _anim_player: AnimationPlayer
var _anim_tree: AnimationTree
var _state_playback: AnimationNodeStateMachinePlayback

var _current_state: StringName = &"idle"
var _combat_lock_timer: float = 0.0
var _spider_sense_timer: float = 0.0

var _target_yaw: float = 0.0
var _current_yaw: float = 0.0
var _target_pitch: float = 0.0
var _current_pitch: float = 0.0
var _target_roll: float = 0.0
var _current_roll: float = 0.0
var _prev_move_dir: Vector3 = Vector3.FORWARD

var _swing_hand_side: int = 1
var _swing_anchor_world: Vector3 = Vector3.ZERO
var _aim_arm_active: bool = false
var _aim_both_arms: bool = false
var foot_ik_enabled: bool = true
var suit_wetness: float = 0.0
var _visor_left: Node3D
var _suit_materials: Array[ShaderMaterial] = []
var _visor_right: Node3D


func _init() -> void:
	process_priority = 10
	_build_character_hierarchy()
	_build_animations_and_tree()


func _process(delta: float) -> void:
	if _combat_lock_timer > 0.0:
		_combat_lock_timer = maxf(0.0, _combat_lock_timer - delta)

	if _spider_sense_timer > 0.0:
		_spider_sense_timer = maxf(0.0, _spider_sense_timer - delta)
		_update_spider_sense_visual()

	_apply_procedural_overrides()


func setup(game_events: GameEvents) -> void:
	_events = game_events
	if _events == null:
		return

	_connect_unique(_events.weather_changed, _on_weather_changed)
	_connect_unique(_events.swing_started, _on_swing_started)
	_connect_unique(_events.swing_ended, _on_swing_ended)
	_connect_unique(_events.web_zip_started, _on_web_zip_started)
	_connect_unique(_events.web_zip_ended, _on_web_zip_ended)
	_connect_unique(_events.spider_sense_triggered, _on_spider_sense_triggered)
	_connect_unique(_events.attack_performed, _on_attack_performed)
	_connect_unique(_events.dodge_performed, _on_dodge_performed)
	_connect_unique(_events.finisher_performed, _on_finisher_performed)
	_connect_unique(_events.trick_performed, _on_trick_performed)


func update_visuals(
	delta: float,
	state_name: StringName,
	velocity: Vector3,
	move_dir: Vector3,
	swing_anchor: Vector3,
	wall_normal: Vector3
) -> void:
	var dt: float = maxf(delta, 0.0001)
	var horiz_vel: Vector3 = Vector3(velocity.x, 0.0, velocity.z)
	var horiz_speed: float = horiz_vel.length()
	var total_speed: float = velocity.length()

	# Update AnimationTree state unless a combat/trick one-shot is currently locked
	match state_name:
		&"Running": state_name = &"sprint" if horiz_speed > 11.5 else &"run"
		&"Swinging": state_name = &"swing"
		&"WallRunning": state_name = &"wall_run"
		&"WallClimbing": state_name = &"wall_climb"
		&"WebZipping": state_name = &"web_zip"
		&"Landing": state_name = &"land"
		&"Falling": state_name = &"fall"
		&"Jumping": state_name = &"jump"
		&"Idle": state_name = &"idle"
	var body: PlayerController = get_parent() as PlayerController
	var target_state: StringName = state_name if state_name in ALL_STATES else &"idle"
	if _combat_lock_timer <= 0.0:
		if target_state != _current_state:
			_transition_to_state(target_state)

	# Speed trail particles
	if _speed_particles != null:
		_speed_particles.emitting = total_speed > 15.0

	# Compute target facing yaw and procedural pitch/roll lean
	var desired_dir: Vector3 = Vector3.ZERO
	var wall_horiz: Vector3 = Vector3(wall_normal.x, 0.0, wall_normal.z)

	if state_name == &"wall_climb" and wall_horiz.length_squared() > 0.01:
		desired_dir = -wall_horiz.normalized()
		_target_pitch = 0.08
		_target_roll = 0.0
	elif state_name == &"wall_run" and wall_horiz.length_squared() > 0.01:
		var wn: Vector3 = wall_horiz.normalized()
		var tangent: Vector3 = horiz_vel - wn * horiz_vel.dot(wn)
		if tangent.length_squared() > 0.05:
			desired_dir = tangent.normalized()
		else:
			desired_dir = _prev_move_dir
		# Lean away from wall normal for parkour angle
		var forward_vec: Vector3 = desired_dir
		var right_vec: Vector3 = forward_vec.cross(Vector3.UP).normalized()
		var side_sign: float = signf(wn.dot(right_vec))
		_target_roll = -side_sign * 0.34
		_target_pitch = -0.18
	elif state_name == &"swing":
		if horiz_vel.length_squared() > 0.25:
			desired_dir = horiz_vel.normalized()
		elif move_dir.length_squared() > 0.01:
			desired_dir = Vector3(move_dir.x, 0.0, move_dir.z).normalized()
		var climb_ratio: float = clampf(velocity.y / 28.0, -0.45, 0.45)
		_target_pitch = -0.22 + climb_ratio * 0.45
		var anchor_dir: Vector3 = (swing_anchor - global_position).normalized()
		var lateral_force: float = anchor_dir.dot(desired_dir.cross(Vector3.UP)) * clampf(total_speed / 43.0, 0.0, 1.0)
		_target_roll = clampf(_compute_turn_bank(desired_dir, dt) + lateral_force * 0.65, -0.85, 0.85)
	elif state_name == &"web_zip":
		if swing_anchor != Vector3.ZERO and is_inside_tree():
			var to_target: Vector3 = swing_anchor - global_position
			var to_horiz: Vector3 = Vector3(to_target.x, 0.0, to_target.z)
			if to_horiz.length_squared() > 0.05:
				desired_dir = to_horiz.normalized()
			_target_pitch = clampf(to_target.normalized().y * 0.55 - 0.25, -0.75, 0.45)
		elif horiz_vel.length_squared() > 0.25:
			desired_dir = horiz_vel.normalized()
			_target_pitch = -0.35
		_target_roll = 0.0
	else:
		if move_dir.length_squared() > 0.01:
			desired_dir = Vector3(move_dir.x, 0.0, move_dir.z).normalized()
		elif horiz_speed > 0.6:
			desired_dir = horiz_vel.normalized()

		if state_name == &"sprint":
			_target_pitch = -clampf(horiz_speed / 24.0, 0.0, 0.28)
		elif state_name == &"run":
			_target_pitch = -clampf(horiz_speed / 35.0, 0.0, 0.14)
		elif state_name == &"fall":
			_target_pitch = -2.65 if body != null and body.is_dive_bombing else clampf(-velocity.y / 45.0, -0.20, 0.25)
		else:
			_target_pitch = 0.0
		_target_roll = _compute_turn_bank(desired_dir, dt)

	if desired_dir.length_squared() > 0.01:
		_prev_move_dir = desired_dir
		_target_yaw = atan2(-desired_dir.x, -desired_dir.z)

	var yaw_rate: float = 14.0 if state_name != &"swing" else 10.0
	_current_yaw = lerp_angle(_current_yaw, _target_yaw, clampf(dt * yaw_rate, 0.0, 1.0))
	_current_pitch = lerpf(_current_pitch, _target_pitch, clampf(dt * 10.0, 0.0, 1.0))
	_current_roll = lerpf(_current_roll, _target_roll, clampf(dt * 10.0, 0.0, 1.0))

	# Procedural swing / zip arm aim state
	if state_name == &"swing" and swing_anchor != Vector3.ZERO:
		_aim_arm_active = true
		_aim_both_arms = false
		_swing_anchor_world = swing_anchor
		if is_inside_tree():
			var local_anchor: Vector3 = _visual_root.to_local(swing_anchor)
			if absf(local_anchor.x) > 0.35:
				_swing_hand_side = -1 if local_anchor.x < 0.0 else 1
	elif state_name == &"web_zip" and swing_anchor != Vector3.ZERO:
		_aim_arm_active = true
		_aim_both_arms = true
		_swing_anchor_world = swing_anchor
	else:
		_aim_arm_active = false
		_aim_both_arms = false

	_anim_tree.advance(dt)
	_apply_procedural_overrides()
	set_visor_expression(1.35 if _spider_sense_timer > 0.0 else 1.0, 0.35 if _combat_lock_timer > 0.0 else clampf(total_speed / 140.0, 0.0, 0.35))
	if body != null:
		_visual_root.position = Vector3.UP * maxf(0.0, 0.9 - cos(_current_pitch) * 0.9)
		var contact: Vector3 = wall_normal if state_name in [&"wall_run", &"wall_climb"] else body.get_floor_normal() if body.is_on_floor() else Vector3.ZERO
		_left_foot.rotation = Vector3.ZERO
		_right_foot.rotation = Vector3.ZERO
		if foot_ik_enabled and contact.length_squared() > 0.5 and _combat_lock_timer <= 0.0:
			_plant_foot(_left_hip, _left_knee, _left_foot, contact)
			_plant_foot(_right_hip, _right_knee, _right_foot, contact)


func play_combat_anim(anim_name: StringName) -> void:
	if anim_name not in ALL_STATES:
		return
	_aim_arm_active = false
	_aim_both_arms = false
	_transition_to_state(anim_name, true)
	var lock_time: float = float(COMBAT_ONE_SHOTS.get(anim_name, 0.32))
	_combat_lock_timer = lock_time


func trigger_spider_sense() -> void:
	_spider_sense_timer = 0.72
	_update_spider_sense_visual()


func get_hand_world_pos(hand_side: int) -> Vector3:
	var marker: Marker3D = _left_hand_anchor if hand_side <= 0 else _right_hand_anchor
	if marker == null:
		return global_position if is_inside_tree() else Vector3.ZERO
	if marker.is_inside_tree():
		return marker.global_position
	return marker.position


func get_current_anim_state() -> StringName:
	if _combat_lock_timer > 0.0:
		return _current_state
	if _state_playback != null:
		var node_name: StringName = _state_playback.get_current_node()
		if node_name != &"":
			return node_name
	return _current_state


func get_animation_names() -> PackedStringArray:
	if _anim_player != null:
		return _anim_player.get_animation_list()
	return PackedStringArray()

func set_suit_wetness(value: float) -> void:
	suit_wetness = clampf(value, 0.0, 1.0)
	for mat: ShaderMaterial in _suit_materials:
		mat.set_shader_parameter("wetness", suit_wetness)

func set_visor_expression(alertness: float, squint: float = 0.0) -> void:
	var open: float = clampf(alertness, 0.75, 1.3)
	var narrow: float = clampf(squint, 0.0, 0.45)
	if _visor_left != null:
		_visor_left.scale.y = open * (1.0 - narrow)
	if _visor_right != null:
		_visor_right.scale.y = open * (1.0 - narrow)

func _on_weather_changed(preset: String) -> void:
	set_suit_wetness(1.0 if preset == "Rainy Night" else 0.0)


func _plant_foot(hip: Node3D, knee: Node3D, foot: Node3D, surface: Vector3) -> void:
	# Probe from the animated ankle. Preserve feet lifted during the swing phase of a stride.
	var ankle: Vector3 = foot.global_position
	var probe: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(ankle + surface * 0.25, ankle - surface * 0.65, PhysicsLayers.MASK_WEB_ZIP)
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(probe)
	if hit.is_empty():
		return
	var normal: Vector3 = hit["normal"]
	var contact: Vector3 = hit["position"]
	if normal.dot(surface) < 0.55 or (surface.y > 0.5 and ankle.distance_to(contact) > 0.24):
		return
	# Analytic two-link solve with a forward knee pole and fixed bone lengths.
	var reach: Vector3 = contact + normal * 0.060 - hip.global_position
	var axis: Vector3 = reach.normalized()
	var distance: float = clampf(reach.length(), 0.05, 0.829)
	var along: float = (0.42 * 0.42 - 0.41 * 0.41 + distance * distance) / (2.0 * distance)
	var pole: Vector3 = (-_visual_root.global_basis.z).slide(axis)
	if pole.length_squared() < 0.0001:
		pole = _visual_root.global_basis.y.slide(axis)
	var new_knee: Vector3 = hip.global_position + axis * along + pole.normalized() * sqrt(maxf(0.0, 0.42 * 0.42 - along * along))
	var knee_dir: Vector3 = (knee.global_position - hip.global_position).normalized()
	hip.global_basis = Basis(Quaternion(knee_dir, hip.global_position.direction_to(new_knee))) * hip.global_basis
	var ankle_dir: Vector3 = knee.global_position.direction_to(foot.global_position)
	knee.global_basis = Basis(Quaternion(ankle_dir, knee.global_position.direction_to(hip.global_position + axis * distance))) * knee.global_basis
	var toe: Vector3 = (-_visual_root.global_basis.z).slide(normal)
	if toe.length_squared() < 0.01:
		toe = Vector3.UP.slide(normal)
	if toe.length_squared() > 0.01:
		foot.global_basis = Basis.looking_at(toe.normalized(), normal)


func _transition_to_state(target_state: StringName, immediate: bool = false) -> void:
	_current_state = target_state
	if _state_playback == null:
		return
	if immediate:
		_state_playback.start(target_state)
	else:
		_state_playback.travel(target_state)
	if _anim_tree != null:
		_anim_tree.advance(0.0)


func _compute_turn_bank(desired_dir: Vector3, dt: float) -> float:
	if desired_dir.length_squared() < 0.01:
		return 0.0
	var desired_yaw: float = atan2(-desired_dir.x, -desired_dir.z)
	var yaw_diff: float = wrapf(desired_yaw - _current_yaw, -PI, PI)
	var bank_rate: float = clampf(yaw_diff / maxf(dt, 0.016), -4.0, 4.0)
	return clampf(bank_rate * 0.08, -0.32, 0.32)


func _apply_procedural_overrides() -> void:
	if _visual_root != null:
		_visual_root.rotation = Vector3(_current_pitch, _current_yaw, _current_roll)

	if _aim_arm_active and is_inside_tree() and _torso != null:
		if _aim_both_arms:
			_aim_shoulder_at_world(_left_shoulder, _left_elbow, _swing_anchor_world)
			_aim_shoulder_at_world(_right_shoulder, _right_elbow, _swing_anchor_world)
		elif _swing_hand_side <= 0:
			_aim_shoulder_at_world(_left_shoulder, _left_elbow, _swing_anchor_world)
		else:
			_aim_shoulder_at_world(_right_shoulder, _right_elbow, _swing_anchor_world)


func _aim_shoulder_at_world(shoulder: Node3D, elbow: Node3D, world_target: Vector3) -> void:
	if shoulder == null or not shoulder.is_inside_tree() or _torso == null:
		return
	var to_target_world: Vector3 = world_target - shoulder.global_position
	if to_target_world.length_squared() < 0.001:
		return
	var dir_local: Vector3 = (_torso.global_transform.basis.inverse() * to_target_world).normalized()
	var y_axis: Vector3 = -dir_local
	var ref_axis: Vector3 = Vector3.FORWARD if absf(y_axis.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT
	var x_axis: Vector3 = y_axis.cross(ref_axis).normalized()
	var z_axis: Vector3 = x_axis.cross(y_axis).normalized()
	shoulder.transform.basis = Basis(x_axis, y_axis, z_axis)
	if elbow != null:
		elbow.rotation = Vector3(0.06, 0.0, 0.0)


func _update_spider_sense_visual() -> void:
	if _spider_sense_aura == null:
		return
	if _spider_sense_timer <= 0.0:
		_spider_sense_aura.visible = false
		return

	_spider_sense_aura.visible = true
	var t: float = 1.0 - (_spider_sense_timer / 0.72)
	var pulse: float = 1.0 + 0.35 * sin(t * TAU * 4.0) * (1.0 - t)
	_spider_sense_aura.scale = Vector3.ONE * (0.9 + 0.45 * t) * pulse
	_spider_sense_aura.rotation.y = t * TAU * 1.5
	if _spider_sense_mat != null:
		var alpha: float = clampf((1.0 - t) * 1.15, 0.0, 0.95)
		_spider_sense_mat.albedo_color = Color(1.0, 0.86, 0.18, alpha)


func _build_character_hierarchy() -> void:
	var mat_crimson: Material = _make_suit_material(Color(0.84, 0.11, 0.16), 0.38, 0.12)
	var mat_navy: Material = _make_suit_material(Color(0.09, 0.12, 0.22), 0.52, 0.08)
	var mat_silver: Material = _make_suit_material(Color(0.82, 0.86, 0.92), 0.25, 0.65)
	var mat_visor: StandardMaterial3D = StandardMaterial3D.new()
	mat_visor.albedo_color = Color(0.96, 0.98, 1.0)
	mat_visor.emission_enabled = true
	mat_visor.emission = Color(0.88, 0.95, 1.0)
	mat_visor.emission_energy_multiplier = 1.8
	mat_visor.roughness = 0.15

	var mat_visor_rim: Material = _make_suit_material(Color(0.04, 0.04, 0.06), 0.3, 0.2)

	_visual_root = Node3D.new()
	_visual_root.name = "VisualRoot"
	add_child(_visual_root)

	_pelvis = Node3D.new()
	_pelvis.name = "Pelvis"
	_pelvis.position = Vector3(0.0, 0.90, 0.0)
	_visual_root.add_child(_pelvis)

	# Pelvis / Hips
	_add_capsule(_pelvis, "PelvisMesh", 0.13, 0.26, Vector3(0.0, 0.02, 0.0), Vector3(0.0, 0.0, PI * 0.5), mat_navy, Vector3(1.0, 1.0, 0.85))

	_torso = Node3D.new()
	_torso.name = "Torso"
	_torso.position = Vector3(0.0, 0.08, 0.0)
	_pelvis.add_child(_torso)

	# Abdomen & Chest
	_add_capsule(_torso, "AbdomenMesh", 0.135, 0.30, Vector3(0.0, 0.12, 0.0), Vector3.ZERO, mat_navy, Vector3(1.05, 1.0, 0.78))
	_add_box(_torso, "BeltTrimMesh", Vector3(0.28, 0.045, 0.21), Vector3(0.0, 0.04, 0.0), Vector3.ZERO, mat_crimson)
	_add_box(_torso, "BeltBuckleMesh", Vector3(0.07, 0.048, 0.22), Vector3(0.0, 0.04, 0.0), Vector3.ZERO, mat_silver)
	_add_capsule(_torso, "ChestMesh", 0.17, 0.46, Vector3(0.0, 0.30, 0.0), Vector3(0.0, 0.0, PI * 0.5), mat_crimson, Vector3(0.95, 1.05, 0.80))
	for side: float in [-1.0, 1.0]:
		_add_capsule(_torso, "Pectoral", 0.095, 0.24, Vector3(side * 0.10, 0.32, -0.072), Vector3(0.0, 0.0, side * 1.28), mat_crimson, Vector3(0.85, 1.0, 0.68))
		_add_capsule(_torso, "Oblique", 0.055, 0.20, Vector3(side * 0.116, 0.18, -0.018), Vector3(0.0, 0.0, -side * 0.24), mat_navy, Vector3.ONE)

	# Stylized Spider Emblem (front and back)
	_build_spider_emblem(_torso, Vector3(0.0, 0.30, -0.124), 0.0, mat_silver)
	_build_spider_emblem(_torso, Vector3(0.0, 0.30, 0.114), PI, mat_silver)

	# Speed / Wind Trail Particles attached to torso
	_speed_particles = CPUParticles3D.new()
	_speed_particles.name = "SpeedTrailParticles"
	_speed_particles.position = Vector3(0.0, 0.26, 0.14)
	_speed_particles.emitting = false
	_speed_particles.amount = 28
	_speed_particles.lifetime = 0.28
	_speed_particles.local_coords = false
	_speed_particles.direction = Vector3(0.0, 0.0, 1.0)
	_speed_particles.spread = 22.0
	_speed_particles.initial_velocity_min = 1.0
	_speed_particles.initial_velocity_max = 3.0
	_speed_particles.gravity = Vector3.ZERO
	_speed_particles.scale_amount_min = 0.03
	_speed_particles.scale_amount_max = 0.07

	var trail_mat: StandardMaterial3D = StandardMaterial3D.new()
	trail_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	trail_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	trail_mat.albedo_color = Color(0.9, 0.95, 1.0, 0.45)
	var trail_mesh: BoxMesh = BoxMesh.new()
	trail_mesh.size = Vector3(0.04, 0.04, 0.45)
	trail_mesh.material = trail_mat
	_speed_particles.mesh = trail_mesh
	_torso.add_child(_speed_particles)

	# Neck & Head
	_neck = Node3D.new()
	_neck.name = "Neck"
	_neck.position = Vector3(0.0, 0.44, 0.0)
	_torso.add_child(_neck)
	_add_capsule(_neck, "NeckMesh", 0.055, 0.14, Vector3(0.0, 0.04, 0.0), Vector3.ZERO, mat_crimson, Vector3.ONE)

	_head = Node3D.new()
	_head.name = "Head"
	_head.position = Vector3(0.0, 0.11, 0.0)
	_neck.add_child(_head)
	_add_capsule(_head, "HeadMesh", 0.115, 0.27, Vector3(0.0, 0.09, -0.01), Vector3.ZERO, mat_crimson, Vector3(0.95, 1.0, 1.06))

	# Expressive glowing white visor eyes facing -Z
	_add_box(_head, "VisorRimLeft", Vector3(0.078, 0.044, 0.025), Vector3(-0.048, 0.10, -0.112), Vector3(0.0, 0.22, -0.24), mat_visor_rim)
	_add_box(_head, "VisorRimRight", Vector3(0.078, 0.044, 0.025), Vector3(0.048, 0.10, -0.112), Vector3(0.0, -0.22, 0.24), mat_visor_rim)
	_add_box(_head, "VisorLeft", Vector3(0.062, 0.028, 0.022), Vector3(-0.048, 0.10, -0.118), Vector3(0.0, 0.22, -0.24), mat_visor)
	_add_box(_head, "VisorRight", Vector3(0.062, 0.028, 0.022), Vector3(0.048, 0.10, -0.118), Vector3(0.0, -0.22, 0.24), mat_visor)
	_visor_left = _head.get_node_or_null("VisorLeft") as Node3D
	_visor_right = _head.get_node_or_null("VisorRight") as Node3D

	# Spider-Sense golden ring aura
	_spider_sense_aura = Node3D.new()
	_spider_sense_aura.name = "SpiderSenseAura"
	_spider_sense_aura.position = Vector3(0.0, 0.11, 0.0)
	_spider_sense_aura.visible = false
	_head.add_child(_spider_sense_aura)

	_spider_sense_mat = StandardMaterial3D.new()
	_spider_sense_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_spider_sense_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_spider_sense_mat.albedo_color = Color(1.0, 0.86, 0.18, 0.9)
	_spider_sense_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var aura_ring: TorusMesh = TorusMesh.new()
	aura_ring.inner_radius = 0.20
	aura_ring.outer_radius = 0.24
	aura_ring.rings = 24
	aura_ring.ring_segments = 12
	var aura_inst: MeshInstance3D = MeshInstance3D.new()
	aura_inst.name = "SpiderSenseRing"
	aura_inst.mesh = aura_ring
	aura_inst.material_override = _spider_sense_mat
	aura_inst.rotation = Vector3(PI * 0.35, 0.0, 0.0)
	aura_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_spider_sense_aura.add_child(aura_inst)

	# Arms
	var left_arm_refs: Dictionary = _build_arm(_torso, "Left", -1.0, mat_crimson, mat_navy, mat_silver)
	_left_shoulder = left_arm_refs["shoulder"] as Node3D
	_left_elbow = left_arm_refs["elbow"] as Node3D
	_left_hand_anchor = left_arm_refs["anchor"] as Marker3D

	var right_arm_refs: Dictionary = _build_arm(_torso, "Right", 1.0, mat_crimson, mat_navy, mat_silver)
	_right_shoulder = right_arm_refs["shoulder"] as Node3D
	_right_elbow = right_arm_refs["elbow"] as Node3D
	_right_hand_anchor = right_arm_refs["anchor"] as Marker3D

	# Legs
	var left_leg_refs: Dictionary = _build_leg(_pelvis, "Left", -1.0, mat_crimson, mat_navy, mat_silver)
	_left_hip = left_leg_refs["hip"] as Node3D
	_left_knee = left_leg_refs["knee"] as Node3D
	_left_foot = left_leg_refs["foot"] as Node3D

	var right_leg_refs: Dictionary = _build_leg(_pelvis, "Right", 1.0, mat_crimson, mat_navy, mat_silver)
	_right_hip = right_leg_refs["hip"] as Node3D
	_right_knee = right_leg_refs["knee"] as Node3D
	_right_foot = right_leg_refs["foot"] as Node3D


func _build_arm(
	parent_torso: Node3D,
	side_label: String,
	side_sign: float,
	mat_crimson: Material,
	mat_navy: Material,
	mat_silver: Material
) -> Dictionary:
	var shoulder: Node3D = Node3D.new()
	shoulder.name = side_label + "Shoulder"
	shoulder.position = Vector3(side_sign * 0.245, 0.38, 0.0)
	parent_torso.add_child(shoulder)

	_add_sphere(shoulder, side_label + "ShoulderCap", 0.078, Vector3.ZERO, mat_crimson)
	_add_capsule(shoulder, side_label + "UpperArmMesh", 0.056, 0.25, Vector3(0.0, -0.13, 0.0), Vector3.ZERO, mat_navy, Vector3.ONE)

	var elbow: Node3D = Node3D.new()
	elbow.name = side_label + "Elbow"
	elbow.position = Vector3(0.0, -0.26, 0.0)
	shoulder.add_child(elbow)

	_add_capsule(elbow, side_label + "ForearmMesh", 0.048, 0.23, Vector3(0.0, -0.11, 0.0), Vector3.ZERO, mat_crimson, Vector3.ONE)
	_add_capsule(elbow, side_label + "Brachioradialis", 0.041, 0.15, Vector3(side_sign * 0.025, -0.079, -0.015), Vector3(0.08, 0.0, 0.0), mat_navy, Vector3.ONE)
	_add_capsule(elbow, side_label + "Spinneret", 0.022, 0.080, Vector3(0.0, -0.19, -0.043), Vector3.ZERO, mat_silver, Vector3.ONE)
	_add_box(elbow, side_label + "WebShooterCuff", Vector3(0.09, 0.045, 0.09), Vector3(0.0, -0.19, 0.0), Vector3.ZERO, mat_silver)
	_add_sphere(elbow, side_label + "HandMesh", 0.048, Vector3(0.0, -0.24, 0.0), mat_crimson)

	var anchor: Marker3D = Marker3D.new()
	anchor.name = side_label + "HandAnchor"
	anchor.position = Vector3(0.0, -0.25, -0.02)
	elbow.add_child(anchor)

	return {
		"shoulder": shoulder,
		"elbow": elbow,
		"anchor": anchor,
	}


func _build_leg(
	parent_pelvis: Node3D,
	side_label: String,
	side_sign: float,
	mat_crimson: Material,
	mat_navy: Material,
	mat_silver: Material
) -> Dictionary:
	var hip: Node3D = Node3D.new()
	hip.name = side_label + "Hip"
	hip.position = Vector3(side_sign * 0.11, -0.02, 0.0)
	parent_pelvis.add_child(hip)

	_add_capsule(hip, side_label + "ThighMesh", 0.072, 0.42, Vector3(0.0, -0.21, 0.0), Vector3.ZERO, mat_navy, Vector3.ONE)

	var knee: Node3D = Node3D.new()
	knee.name = side_label + "Knee"
	knee.position = Vector3(0.0, -0.42, 0.0)
	hip.add_child(knee)

	_add_box(knee, side_label + "KneeTrim", Vector3(0.09, 0.06, 0.09), Vector3(0.0, 0.0, -0.02), Vector3.ZERO, mat_silver)
	_add_capsule(knee, side_label + "ShinMesh", 0.056, 0.40, Vector3(0.0, -0.20, 0.0), Vector3.ZERO, mat_crimson, Vector3.ONE)

	_add_capsule(knee, side_label + "Calf", 0.056, 0.24, Vector3(0.0, -0.14, 0.033), Vector3(0.10, 0.0, 0.0), mat_navy, Vector3.ONE)
	var foot: Node3D = Node3D.new()
	foot.name = side_label + "Foot"
	foot.position = Vector3(0.0, -0.41, 0.0)
	knee.add_child(foot)

	_add_box(foot, side_label + "BootMesh", Vector3(0.095, 0.085, 0.21), Vector3(0.0, -0.015, -0.045), Vector3.ZERO, mat_crimson)

	return {
		"hip": hip,
		"knee": knee,
		"foot": foot,
	}


func _build_spider_emblem(parent_torso: Node3D, offset: Vector3, yaw_rot: float, mat_silver: Material) -> void:
	var emblem: Node3D = Node3D.new()
	emblem.name = "SpiderEmblem"
	emblem.position = offset
	emblem.rotation = Vector3(0.0, yaw_rot, 0.0)
	parent_torso.add_child(emblem)

	_add_box(emblem, "EmblemBody", Vector3(0.036, 0.072, 0.014), Vector3.ZERO, Vector3.ZERO, mat_silver)
	var leg_angles: Array[float] = [0.55, 0.22, -0.22, -0.55]
	for idx: int in range(leg_angles.size()):
		var ang: float = leg_angles[idx]
		var y_off: float = (1.5 - float(idx)) * 0.022
		_add_box(emblem, "LegL_%d" % idx, Vector3(0.065, 0.012, 0.012), Vector3(-0.042, y_off, 0.0), Vector3(0.0, 0.0, ang), mat_silver)
		_add_box(emblem, "LegR_%d" % idx, Vector3(0.065, 0.012, 0.012), Vector3(0.042, y_off, 0.0), Vector3(0.0, 0.0, -ang), mat_silver)


func _make_suit_material(color: Color, roughness_val: float, metallic_val: float) -> ShaderMaterial:
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = preload("res://assets/shaders/hero_suit.gdshader")
	mat.set_shader_parameter("suit_color", color)
	mat.set_shader_parameter("roughness", roughness_val)
	mat.set_shader_parameter("metallic", metallic_val)
	_suit_materials.append(mat)
	return mat


func _add_capsule(
	parent_node: Node3D,
	node_name: String,
	radius: float,
	height: float,
	pos: Vector3,
	rot: Vector3,
	mat: Material,
	mesh_scale: Vector3
) -> void:
	var mesh: CapsuleMesh = CapsuleMesh.new()
	mesh.radius = radius
	mesh.height = height
	mesh.radial_segments = 12
	mesh.rings = 4
	var inst: MeshInstance3D = MeshInstance3D.new()
	inst.name = node_name
	inst.mesh = mesh
	inst.material_override = mat
	inst.position = pos
	inst.rotation = rot
	inst.scale = mesh_scale
	parent_node.add_child(inst)


func _add_box(
	parent_node: Node3D,
	node_name: String,
	size: Vector3,
	pos: Vector3,
	rot: Vector3,
	mat: Material
) -> void:
	var mesh: BoxMesh = BoxMesh.new()
	mesh.size = size
	var inst: MeshInstance3D = MeshInstance3D.new()
	inst.name = node_name
	inst.mesh = mesh
	inst.material_override = mat
	inst.position = pos
	inst.rotation = rot
	parent_node.add_child(inst)


func _add_sphere(
	parent_node: Node3D,
	node_name: String,
	radius: float,
	pos: Vector3,
	mat: Material
) -> void:
	var mesh: SphereMesh = SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 12
	mesh.rings = 6
	var inst: MeshInstance3D = MeshInstance3D.new()
	inst.name = node_name
	inst.mesh = mesh
	inst.material_override = mat
	inst.position = pos
	parent_node.add_child(inst)


func _build_animations_and_tree() -> void:
	_anim_player = AnimationPlayer.new()
	_anim_player.name = "AnimationPlayer"
	add_child(_anim_player)
	_anim_player.root_node = NodePath("..")

	var lib: AnimationLibrary = AnimationLibrary.new()
	var anim_map: Dictionary = {
		&"idle": _create_idle_anim(),
		&"run": _create_run_anim(0.64, 1.0),
		&"sprint": _create_run_anim(0.46, 1.38),
		&"jump": _create_jump_anim(),
		&"fall": _create_fall_anim(),
		&"swing": _create_swing_anim(),
		&"wall_run": _create_wall_run_anim(),
		&"wall_climb": _create_wall_climb_anim(),
		&"web_zip": _create_web_zip_anim(),
		&"land": _create_land_anim(),
		&"attack_1": _create_attack_1_anim(),
		&"attack_2": _create_attack_2_anim(),
		&"attack_3": _create_attack_3_anim(),
		&"attack_4": _create_attack_4_anim(),
		&"dodge": _create_dodge_anim(),
		&"finisher": _create_finisher_anim(),
		&"air_trick": _create_air_trick_anim(),
	}
	for anim_key: Variant in anim_map.keys():
		var anim_name: StringName = anim_key as StringName
		var anim_res: Animation = anim_map[anim_key] as Animation
		_ensure_default_tracks(anim_res)
		lib.add_animation(anim_name, anim_res)

	_anim_player.add_animation_library("", lib)

	_anim_tree = AnimationTree.new()
	_anim_tree.name = "AnimationTree"
	add_child(_anim_tree)

	var sm: AnimationNodeStateMachine = AnimationNodeStateMachine.new()
	for state_name: StringName in ALL_STATES:
		var anim_node: AnimationNodeAnimation = AnimationNodeAnimation.new()
		anim_node.animation = state_name
		sm.add_node(state_name, anim_node)

	var start_tr: AnimationNodeStateMachineTransition = AnimationNodeStateMachineTransition.new()
	start_tr.advance_mode = AnimationNodeStateMachineTransition.ADVANCE_MODE_AUTO
	sm.add_transition(&"Start", &"idle", start_tr)

	# Connect all state pairs so travel() transitions smoothly between any movement/combat state
	for from_state: StringName in ALL_STATES:
		for to_state: StringName in ALL_STATES:
			if from_state == to_state:
				continue
			var tr: AnimationNodeStateMachineTransition = AnimationNodeStateMachineTransition.new()
			tr.xfade_time = 0.06 if to_state in COMBAT_ONE_SHOTS else 0.12
			sm.add_transition(from_state, to_state, tr)

	_anim_tree.tree_root = sm
	_anim_tree.anim_player = NodePath("../AnimationPlayer")
	_anim_tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	_anim_tree.active = true
	_state_playback = _anim_tree.get("parameters/playback") as AnimationNodeStateMachinePlayback
	if _state_playback != null:
		_state_playback.start(&"idle")


func _add_rot_track(anim: Animation, node_path: String, keyframes: Array) -> void:
	var track: int = anim.add_track(Animation.TYPE_VALUE)
	anim.track_set_path(track, NodePath(node_path + ":rotation"))
	anim.track_set_interpolation_type(track, Animation.INTERPOLATION_LINEAR)
	for kf: Array in keyframes:
		anim.track_insert_key(track, float(kf[0]), kf[1] as Vector3)


func _add_pos_track(anim: Animation, node_path: String, keyframes: Array) -> void:
	var track: int = anim.add_track(Animation.TYPE_VALUE)
	anim.track_set_path(track, NodePath(node_path + ":position"))
	anim.track_set_interpolation_type(track, Animation.INTERPOLATION_LINEAR)
	for kf: Array in keyframes:
		anim.track_insert_key(track, float(kf[0]), kf[1] as Vector3)


func _new_anim(duration: float, looping: bool) -> Animation:
	var anim: Animation = Animation.new()
	anim.length = duration
	anim.loop_mode = Animation.LOOP_LINEAR if looping else Animation.LOOP_NONE
	return anim


func _ensure_default_tracks(anim: Animation) -> void:
	var defaults: Dictionary = {
		"VisualRoot/Pelvis:position": Vector3(0.0, 0.90, 0.0),
		"VisualRoot/Pelvis:rotation": Vector3.ZERO,
		"VisualRoot/Pelvis/Torso:rotation": Vector3(-0.04, 0.0, 0.0),
		"VisualRoot/Pelvis/Torso/Neck/Head:rotation": Vector3.ZERO,
		"VisualRoot/Pelvis/Torso/LeftShoulder:rotation": Vector3(0.10, 0.0, -0.14),
		"VisualRoot/Pelvis/Torso/LeftShoulder/LeftElbow:rotation": Vector3(0.42, 0.0, 0.0),
		"VisualRoot/Pelvis/Torso/RightShoulder:rotation": Vector3(0.10, 0.0, 0.14),
		"VisualRoot/Pelvis/Torso/RightShoulder/RightElbow:rotation": Vector3(0.42, 0.0, 0.0),
		"VisualRoot/Pelvis/LeftHip:rotation": Vector3(0.06, 0.0, -0.04),
		"VisualRoot/Pelvis/LeftHip/LeftKnee:rotation": Vector3(-0.14, 0.0, 0.0),
		"VisualRoot/Pelvis/RightHip:rotation": Vector3(-0.04, 0.0, 0.04),
		"VisualRoot/Pelvis/RightHip/RightKnee:rotation": Vector3(-0.12, 0.0, 0.0),
	}
	var existing: Dictionary = {}
	for i: int in range(anim.get_track_count()):
		existing[String(anim.track_get_path(i))] = true
	for path_key: Variant in defaults.keys():
		var path_str: String = str(path_key)
		if existing.has(path_str):
			continue
		var track: int = anim.add_track(Animation.TYPE_VALUE)
		anim.track_set_path(track, NodePath(path_str))
		anim.track_set_interpolation_type(track, Animation.INTERPOLATION_LINEAR)
		var val: Vector3 = defaults[path_key] as Vector3
		anim.track_insert_key(track, 0.0, val)
		anim.track_insert_key(track, anim.length, val)


func _create_idle_anim() -> Animation:
	var anim: Animation = _new_anim(2.0, true)
	_add_pos_track(anim, "VisualRoot/Pelvis", [
		[0.0, Vector3(0.0, 0.89, 0.0)],
		[1.0, Vector3(0.0, 0.91, 0.0)],
		[2.0, Vector3(0.0, 0.89, 0.0)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis", [[0.0, Vector3.ZERO], [2.0, Vector3.ZERO]])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso", [
		[0.0, Vector3(-0.04, 0.08, 0.0)],
		[1.0, Vector3(-0.07, 0.08, 0.0)],
		[2.0, Vector3(-0.04, 0.08, 0.0)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso/Neck/Head", [
		[0.0, Vector3(0.03, -0.06, 0.0)],
		[1.0, Vector3(0.06, -0.06, 0.0)],
		[2.0, Vector3(0.03, -0.06, 0.0)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso/LeftShoulder", [
		[0.0, Vector3(0.12, 0.0, -0.14)],
		[1.0, Vector3(0.16, 0.0, -0.17)],
		[2.0, Vector3(0.12, 0.0, -0.14)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso/LeftShoulder/LeftElbow", [[0.0, Vector3(0.42, 0.0, 0.0)], [2.0, Vector3(0.42, 0.0, 0.0)]])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso/RightShoulder", [
		[0.0, Vector3(0.08, 0.0, 0.14)],
		[1.0, Vector3(0.12, 0.0, 0.17)],
		[2.0, Vector3(0.08, 0.0, 0.14)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso/RightShoulder/RightElbow", [[0.0, Vector3(0.48, 0.0, 0.0)], [2.0, Vector3(0.48, 0.0, 0.0)]])
	_add_rot_track(anim, "VisualRoot/Pelvis/LeftHip", [[0.0, Vector3(0.08, 0.0, -0.04)], [2.0, Vector3(0.08, 0.0, -0.04)]])
	_add_rot_track(anim, "VisualRoot/Pelvis/LeftHip/LeftKnee", [[0.0, Vector3(-0.14, 0.0, 0.0)], [2.0, Vector3(-0.14, 0.0, 0.0)]])
	_add_rot_track(anim, "VisualRoot/Pelvis/RightHip", [[0.0, Vector3(-0.04, 0.0, 0.04)], [2.0, Vector3(-0.04, 0.0, 0.04)]])
	_add_rot_track(anim, "VisualRoot/Pelvis/RightHip/RightKnee", [[0.0, Vector3(-0.12, 0.0, 0.0)], [2.0, Vector3(-0.12, 0.0, 0.0)]])
	return anim


func _create_run_anim(duration: float, amp: float) -> Animation:
	var anim: Animation = _new_anim(duration, true)
	var h: float = duration * 0.5
	var q: float = duration * 0.25
	var tq: float = duration * 0.75

	_add_pos_track(anim, "VisualRoot/Pelvis", [
		[0.0, Vector3(0.0, 0.87, 0.0)],
		[q, Vector3(0.0, 0.93, 0.0)],
		[h, Vector3(0.0, 0.87, 0.0)],
		[tq, Vector3(0.0, 0.93, 0.0)],
		[duration, Vector3(0.0, 0.87, 0.0)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis", [
		[0.0, Vector3(0.0, 0.12 * amp, 0.0)],
		[h, Vector3(0.0, -0.12 * amp, 0.0)],
		[duration, Vector3(0.0, 0.12 * amp, 0.0)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso", [
		[0.0, Vector3(-0.18 * amp, -0.14 * amp, 0.0)],
		[h, Vector3(-0.18 * amp, 0.14 * amp, 0.0)],
		[duration, Vector3(-0.18 * amp, -0.14 * amp, 0.0)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso/Neck/Head", [
		[0.0, Vector3(0.14 * amp, 0.0, 0.0)],
		[duration, Vector3(0.14 * amp, 0.0, 0.0)],
	])

	var arm_swing: float = 0.78 * amp
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso/LeftShoulder", [
		[0.0, Vector3(arm_swing, 0.0, -0.12)],
		[h, Vector3(-arm_swing, 0.0, -0.12)],
		[duration, Vector3(arm_swing, 0.0, -0.12)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso/LeftShoulder/LeftElbow", [[0.0, Vector3(1.15, 0.0, 0.0)], [duration, Vector3(1.15, 0.0, 0.0)]])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso/RightShoulder", [
		[0.0, Vector3(-arm_swing, 0.0, 0.12)],
		[h, Vector3(arm_swing, 0.0, 0.12)],
		[duration, Vector3(-arm_swing, 0.0, 0.12)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso/RightShoulder/RightElbow", [[0.0, Vector3(1.15, 0.0, 0.0)], [duration, Vector3(1.15, 0.0, 0.0)]])

	var leg_swing: float = 0.72 * amp
	_add_rot_track(anim, "VisualRoot/Pelvis/LeftHip", [
		[0.0, Vector3(-leg_swing, 0.0, 0.0)],
		[h, Vector3(leg_swing, 0.0, 0.0)],
		[duration, Vector3(-leg_swing, 0.0, 0.0)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis/LeftHip/LeftKnee", [
		[0.0, Vector3(-0.35, 0.0, 0.0)],
		[q, Vector3(-1.15, 0.0, 0.0)],
		[h, Vector3(-0.25, 0.0, 0.0)],
		[tq, Vector3(-0.75, 0.0, 0.0)],
		[duration, Vector3(-0.35, 0.0, 0.0)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis/RightHip", [
		[0.0, Vector3(leg_swing, 0.0, 0.0)],
		[h, Vector3(-leg_swing, 0.0, 0.0)],
		[duration, Vector3(leg_swing, 0.0, 0.0)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis/RightHip/RightKnee", [
		[0.0, Vector3(-0.25, 0.0, 0.0)],
		[q, Vector3(-0.75, 0.0, 0.0)],
		[h, Vector3(-0.35, 0.0, 0.0)],
		[tq, Vector3(-1.15, 0.0, 0.0)],
		[duration, Vector3(-0.25, 0.0, 0.0)],
	])
	return anim


func _create_jump_anim() -> Animation:
	var anim: Animation = _new_anim(0.36, false)
	_add_pos_track(anim, "VisualRoot/Pelvis", [
		[0.0, Vector3(0.0, 0.78, 0.0)],
		[0.18, Vector3(0.0, 0.94, 0.0)],
		[0.36, Vector3(0.0, 0.92, 0.0)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis", [[0.0, Vector3.ZERO], [0.36, Vector3(-0.08, 0.0, 0.0)]])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso", [
		[0.0, Vector3(-0.25, 0.0, 0.0)],
		[0.36, Vector3(-0.14, 0.0, 0.0)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso/LeftShoulder", [
		[0.0, Vector3(-0.4, 0.0, -0.3)],
		[0.36, Vector3(2.2, 0.0, -0.45)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso/LeftShoulder/LeftElbow", [[0.0, Vector3(0.6, 0.0, 0.0)], [0.36, Vector3(0.45, 0.0, 0.0)]])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso/RightShoulder", [
		[0.0, Vector3(-0.4, 0.0, 0.3)],
		[0.36, Vector3(1.6, 0.0, 0.48)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso/RightShoulder/RightElbow", [[0.0, Vector3(0.6, 0.0, 0.0)], [0.36, Vector3(0.75, 0.0, 0.0)]])
	_add_rot_track(anim, "VisualRoot/Pelvis/LeftHip", [[0.0, Vector3(0.3, 0.0, 0.0)], [0.36, Vector3(1.15, 0.0, -0.08)]])
	_add_rot_track(anim, "VisualRoot/Pelvis/LeftHip/LeftKnee", [[0.0, Vector3(-0.6, 0.0, 0.0)], [0.36, Vector3(-1.45, 0.0, 0.0)]])
	_add_rot_track(anim, "VisualRoot/Pelvis/RightHip", [[0.0, Vector3(-0.2, 0.0, 0.0)], [0.36, Vector3(-0.35, 0.0, 0.08)]])
	_add_rot_track(anim, "VisualRoot/Pelvis/RightHip/RightKnee", [[0.0, Vector3(-0.4, 0.0, 0.0)], [0.36, Vector3(-0.45, 0.0, 0.0)]])
	return anim


func _create_fall_anim() -> Animation:
	var anim: Animation = _new_anim(0.80, true)
	_add_pos_track(anim, "VisualRoot/Pelvis", [[0.0, Vector3(0.0, 0.90, 0.0)], [0.80, Vector3(0.0, 0.90, 0.0)]])
	_add_rot_track(anim, "VisualRoot/Pelvis", [[0.0, Vector3(-0.10, 0.0, 0.0)], [0.80, Vector3(-0.10, 0.0, 0.0)]])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso", [
		[0.0, Vector3(-0.22, 0.0, 0.0)],
		[0.40, Vector3(-0.28, 0.0, 0.0)],
		[0.80, Vector3(-0.22, 0.0, 0.0)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso/LeftShoulder", [
		[0.0, Vector3(0.85, 0.0, -0.78)],
		[0.40, Vector3(0.95, 0.0, -0.88)],
		[0.80, Vector3(0.85, 0.0, -0.78)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso/LeftShoulder/LeftElbow", [[0.0, Vector3(0.85, 0.0, 0.0)], [0.80, Vector3(0.85, 0.0, 0.0)]])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso/RightShoulder", [
		[0.0, Vector3(0.85, 0.0, 0.78)],
		[0.40, Vector3(0.95, 0.0, 0.88)],
		[0.80, Vector3(0.85, 0.0, 0.78)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso/RightShoulder/RightElbow", [[0.0, Vector3(0.85, 0.0, 0.0)], [0.80, Vector3(0.85, 0.0, 0.0)]])
	_add_rot_track(anim, "VisualRoot/Pelvis/LeftHip", [[0.0, Vector3(0.68, 0.0, -0.14)], [0.80, Vector3(0.68, 0.0, -0.14)]])
	_add_rot_track(anim, "VisualRoot/Pelvis/LeftHip/LeftKnee", [[0.0, Vector3(-1.05, 0.0, 0.0)], [0.80, Vector3(-1.05, 0.0, 0.0)]])
	_add_rot_track(anim, "VisualRoot/Pelvis/RightHip", [[0.0, Vector3(0.45, 0.0, 0.14)], [0.80, Vector3(0.45, 0.0, 0.14)]])
	_add_rot_track(anim, "VisualRoot/Pelvis/RightHip/RightKnee", [[0.0, Vector3(-0.75, 0.0, 0.0)], [0.80, Vector3(-0.75, 0.0, 0.0)]])
	return anim


func _create_swing_anim() -> Animation:
	var anim: Animation = _new_anim(0.90, true)
	_add_pos_track(anim, "VisualRoot/Pelvis", [[0.0, Vector3(0.0, 0.90, 0.0)], [0.90, Vector3(0.0, 0.90, 0.0)]])
	_add_rot_track(anim, "VisualRoot/Pelvis", [
		[0.0, Vector3(-0.18, 0.0, 0.0)],
		[0.45, Vector3(-0.24, 0.0, 0.0)],
		[0.90, Vector3(-0.18, 0.0, 0.0)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso", [[0.0, Vector3(-0.20, 0.0, 0.0)], [0.90, Vector3(-0.20, 0.0, 0.0)]])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso/LeftShoulder", [[0.0, Vector3(-0.45, 0.0, -0.55)], [0.90, Vector3(-0.45, 0.0, -0.55)]])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso/LeftShoulder/LeftElbow", [[0.0, Vector3(0.55, 0.0, 0.0)], [0.90, Vector3(0.55, 0.0, 0.0)]])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso/RightShoulder", [[0.0, Vector3(-0.45, 0.0, 0.55)], [0.90, Vector3(-0.45, 0.0, 0.55)]])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso/RightShoulder/RightElbow", [[0.0, Vector3(0.55, 0.0, 0.0)], [0.90, Vector3(0.55, 0.0, 0.0)]])
	_add_rot_track(anim, "VisualRoot/Pelvis/LeftHip", [
		[0.0, Vector3(0.75, 0.0, -0.10)],
		[0.45, Vector3(0.95, 0.0, -0.10)],
		[0.90, Vector3(0.75, 0.0, -0.10)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis/LeftHip/LeftKnee", [[0.0, Vector3(-1.15, 0.0, 0.0)], [0.90, Vector3(-1.15, 0.0, 0.0)]])
	_add_rot_track(anim, "VisualRoot/Pelvis/RightHip", [
		[0.0, Vector3(-0.15, 0.0, 0.10)],
		[0.45, Vector3(0.10, 0.0, 0.10)],
		[0.90, Vector3(-0.15, 0.0, 0.10)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis/RightHip/RightKnee", [[0.0, Vector3(-0.70, 0.0, 0.0)], [0.90, Vector3(-0.70, 0.0, 0.0)]])
	return anim


func _create_wall_run_anim() -> Animation:
	var anim: Animation = _create_run_anim(0.46, 1.25)
	return anim


func _create_wall_climb_anim() -> Animation:
	var anim: Animation = _new_anim(0.60, true)
	var h: float = 0.30
	_add_pos_track(anim, "VisualRoot/Pelvis", [
		[0.0, Vector3(0.0, 0.88, 0.08)],
		[h, Vector3(0.0, 0.92, 0.08)],
		[0.60, Vector3(0.0, 0.88, 0.08)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso", [[0.0, Vector3(-0.10, 0.0, 0.0)], [0.60, Vector3(-0.10, 0.0, 0.0)]])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso/LeftShoulder", [
		[0.0, Vector3(2.35, 0.0, -0.22)],
		[h, Vector3(1.15, 0.0, -0.22)],
		[0.60, Vector3(2.35, 0.0, -0.22)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso/LeftShoulder/LeftElbow", [[0.0, Vector3(0.65, 0.0, 0.0)], [0.60, Vector3(0.65, 0.0, 0.0)]])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso/RightShoulder", [
		[0.0, Vector3(1.15, 0.0, 0.22)],
		[h, Vector3(2.35, 0.0, 0.22)],
		[0.60, Vector3(1.15, 0.0, 0.22)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso/RightShoulder/RightElbow", [[0.0, Vector3(0.65, 0.0, 0.0)], [0.60, Vector3(0.65, 0.0, 0.0)]])
	_add_rot_track(anim, "VisualRoot/Pelvis/LeftHip", [
		[0.0, Vector3(0.25, 0.0, -0.10)],
		[h, Vector3(1.15, 0.0, -0.10)],
		[0.60, Vector3(0.25, 0.0, -0.10)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis/LeftHip/LeftKnee", [
		[0.0, Vector3(-0.45, 0.0, 0.0)],
		[h, Vector3(-1.35, 0.0, 0.0)],
		[0.60, Vector3(-0.45, 0.0, 0.0)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis/RightHip", [
		[0.0, Vector3(1.15, 0.0, 0.10)],
		[h, Vector3(0.25, 0.0, 0.10)],
		[0.60, Vector3(1.15, 0.0, 0.10)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis/RightHip/RightKnee", [
		[0.0, Vector3(-1.35, 0.0, 0.0)],
		[h, Vector3(-0.45, 0.0, 0.0)],
		[0.60, Vector3(-1.35, 0.0, 0.0)],
	])
	return anim


func _create_web_zip_anim() -> Animation:
	var anim: Animation = _new_anim(0.40, false)
	_add_pos_track(anim, "VisualRoot/Pelvis", [[0.0, Vector3(0.0, 0.90, 0.0)], [0.40, Vector3(0.0, 0.90, 0.0)]])
	_add_rot_track(anim, "VisualRoot/Pelvis", [[0.0, Vector3(-0.35, 0.0, 0.0)], [0.40, Vector3(-0.45, 0.0, 0.0)]])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso", [[0.0, Vector3(-0.25, 0.0, 0.0)], [0.40, Vector3(-0.25, 0.0, 0.0)]])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso/LeftShoulder", [[0.0, Vector3(1.45, 0.0, -0.10)], [0.40, Vector3(1.55, 0.0, -0.05)]])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso/LeftShoulder/LeftElbow", [[0.0, Vector3(0.15, 0.0, 0.0)], [0.40, Vector3(0.08, 0.0, 0.0)]])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso/RightShoulder", [[0.0, Vector3(1.45, 0.0, 0.10)], [0.40, Vector3(1.55, 0.0, 0.05)]])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso/RightShoulder/RightElbow", [[0.0, Vector3(0.15, 0.0, 0.0)], [0.40, Vector3(0.08, 0.0, 0.0)]])
	_add_rot_track(anim, "VisualRoot/Pelvis/LeftHip", [[0.0, Vector3(-0.35, 0.0, 0.0)], [0.40, Vector3(-0.45, 0.0, 0.0)]])
	_add_rot_track(anim, "VisualRoot/Pelvis/LeftHip/LeftKnee", [[0.0, Vector3(-0.50, 0.0, 0.0)], [0.40, Vector3(-0.35, 0.0, 0.0)]])
	_add_rot_track(anim, "VisualRoot/Pelvis/RightHip", [[0.0, Vector3(0.25, 0.0, 0.0)], [0.40, Vector3(-0.30, 0.0, 0.0)]])
	_add_rot_track(anim, "VisualRoot/Pelvis/RightHip/RightKnee", [[0.0, Vector3(-0.75, 0.0, 0.0)], [0.40, Vector3(-0.40, 0.0, 0.0)]])
	return anim


func _create_land_anim() -> Animation:
	var anim: Animation = _new_anim(0.28, false)
	_add_pos_track(anim, "VisualRoot/Pelvis", [
		[0.0, Vector3(0.0, 0.85, 0.0)],
		[0.08, Vector3(0.0, 0.58, 0.0)],
		[0.28, Vector3(0.0, 0.88, 0.0)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso", [
		[0.0, Vector3(-0.15, 0.0, 0.0)],
		[0.08, Vector3(-0.55, 0.0, 0.0)],
		[0.28, Vector3(-0.08, 0.0, 0.0)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso/LeftShoulder", [
		[0.0, Vector3(0.4, 0.0, -0.5)],
		[0.08, Vector3(-0.5, 0.0, -0.75)],
		[0.28, Vector3(0.12, 0.0, -0.15)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso/RightShoulder", [
		[0.0, Vector3(0.4, 0.0, 0.5)],
		[0.08, Vector3(0.85, 0.0, 0.25)],
		[0.28, Vector3(0.10, 0.0, 0.15)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis/LeftHip", [
		[0.0, Vector3(0.4, 0.0, 0.0)],
		[0.08, Vector3(1.15, 0.0, -0.15)],
		[0.28, Vector3(0.10, 0.0, -0.04)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis/LeftHip/LeftKnee", [
		[0.0, Vector3(-0.6, 0.0, 0.0)],
		[0.08, Vector3(-1.70, 0.0, 0.0)],
		[0.28, Vector3(-0.15, 0.0, 0.0)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis/RightHip", [
		[0.0, Vector3(0.3, 0.0, 0.0)],
		[0.08, Vector3(0.95, 0.0, 0.15)],
		[0.28, Vector3(-0.04, 0.0, 0.04)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis/RightHip/RightKnee", [
		[0.0, Vector3(-0.5, 0.0, 0.0)],
		[0.08, Vector3(-1.55, 0.0, 0.0)],
		[0.28, Vector3(-0.12, 0.0, 0.0)],
	])
	return anim


func _create_attack_1_anim() -> Animation:
	var anim: Animation = _new_anim(0.30, false)
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso", [
		[0.0, Vector3(-0.08, -0.25, 0.0)],
		[0.10, Vector3(-0.22, 0.58, 0.0)],
		[0.30, Vector3(-0.08, 0.15, 0.0)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso/RightShoulder", [
		[0.0, Vector3(-0.2, 0.0, 0.3)],
		[0.10, Vector3(1.55, 0.2, 0.08)],
		[0.30, Vector3(0.3, 0.0, 0.2)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso/RightShoulder/RightElbow", [
		[0.0, Vector3(1.4, 0.0, 0.0)],
		[0.10, Vector3(0.08, 0.0, 0.0)],
		[0.30, Vector3(0.65, 0.0, 0.0)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso/LeftShoulder", [[0.0, Vector3(0.6, 0.0, -0.2)], [0.30, Vector3(0.6, 0.0, -0.2)]])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso/LeftShoulder/LeftElbow", [[0.0, Vector3(1.3, 0.0, 0.0)], [0.30, Vector3(1.3, 0.0, 0.0)]])
	return anim


func _create_attack_2_anim() -> Animation:
	var anim: Animation = _new_anim(0.32, false)
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso", [
		[0.0, Vector3(-0.10, 0.35, 0.0)],
		[0.12, Vector3(-0.25, -0.62, 0.0)],
		[0.32, Vector3(-0.08, -0.10, 0.0)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso/LeftShoulder", [
		[0.0, Vector3(-0.2, 0.0, -0.4)],
		[0.12, Vector3(1.75, -0.25, -0.12)],
		[0.32, Vector3(0.35, 0.0, -0.2)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso/LeftShoulder/LeftElbow", [
		[0.0, Vector3(1.3, 0.0, 0.0)],
		[0.12, Vector3(0.25, 0.0, 0.0)],
		[0.32, Vector3(0.70, 0.0, 0.0)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso/RightShoulder", [[0.0, Vector3(0.5, 0.0, 0.25)], [0.32, Vector3(0.5, 0.0, 0.25)]])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso/RightShoulder/RightElbow", [[0.0, Vector3(1.2, 0.0, 0.0)], [0.32, Vector3(1.2, 0.0, 0.0)]])
	return anim


func _create_attack_3_anim() -> Animation:
	var anim: Animation = _new_anim(0.40, false)
	_add_pos_track(anim, "VisualRoot/Pelvis", [
		[0.0, Vector3(0.0, 0.88, 0.0)],
		[0.18, Vector3(0.0, 1.05, 0.0)],
		[0.40, Vector3(0.0, 0.88, 0.0)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis", [
		[0.0, Vector3(0.0, 0.0, 0.0)],
		[0.20, Vector3(0.15, PI, -0.25)],
		[0.40, Vector3(0.0, TAU, 0.0)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis/RightHip", [
		[0.0, Vector3(0.1, 0.0, 0.0)],
		[0.18, Vector3(1.45, 0.0, 0.55)],
		[0.40, Vector3(0.0, 0.0, 0.0)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis/RightHip/RightKnee", [
		[0.0, Vector3(-0.3, 0.0, 0.0)],
		[0.18, Vector3(-0.08, 0.0, 0.0)],
		[0.40, Vector3(-0.15, 0.0, 0.0)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso/LeftShoulder", [[0.0, Vector3(0.5, 0.0, -0.6)], [0.40, Vector3(0.2, 0.0, -0.2)]])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso/RightShoulder", [[0.0, Vector3(0.5, 0.0, 0.6)], [0.40, Vector3(0.2, 0.0, 0.2)]])
	return anim


func _create_attack_4_anim() -> Animation:
	var anim: Animation = _new_anim(0.46, false)
	_add_pos_track(anim, "VisualRoot/Pelvis", [
		[0.0, Vector3(0.0, 0.90, 0.0)],
		[0.16, Vector3(0.0, 1.12, 0.0)],
		[0.32, Vector3(0.0, 0.72, 0.0)],
		[0.46, Vector3(0.0, 0.88, 0.0)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso", [
		[0.0, Vector3(0.18, 0.0, 0.0)],
		[0.16, Vector3(0.25, 0.0, 0.0)],
		[0.32, Vector3(-0.62, 0.0, 0.0)],
		[0.46, Vector3(-0.12, 0.0, 0.0)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso/LeftShoulder", [
		[0.0, Vector3(2.4, 0.0, -0.25)],
		[0.16, Vector3(2.8, 0.0, -0.15)],
		[0.32, Vector3(0.45, 0.0, -0.20)],
		[0.46, Vector3(0.15, 0.0, -0.15)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso/RightShoulder", [
		[0.0, Vector3(2.4, 0.0, 0.25)],
		[0.16, Vector3(2.8, 0.0, 0.15)],
		[0.32, Vector3(0.45, 0.0, 0.20)],
		[0.46, Vector3(0.15, 0.0, 0.15)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis/LeftHip", [[0.0, Vector3(0.2, 0.0, 0.0)], [0.32, Vector3(0.9, 0.0, 0.0)], [0.46, Vector3(0.1, 0.0, 0.0)]])
	_add_rot_track(anim, "VisualRoot/Pelvis/LeftHip/LeftKnee", [[0.0, Vector3(-0.4, 0.0, 0.0)], [0.32, Vector3(-1.3, 0.0, 0.0)], [0.46, Vector3(-0.2, 0.0, 0.0)]])
	return anim


func _create_dodge_anim() -> Animation:
	var anim: Animation = _new_anim(0.32, false)
	_add_pos_track(anim, "VisualRoot/Pelvis", [
		[0.0, Vector3(0.0, 0.88, 0.0)],
		[0.12, Vector3(0.0, 0.64, 0.0)],
		[0.32, Vector3(0.0, 0.88, 0.0)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis", [
		[0.0, Vector3(0.0, 0.0, 0.0)],
		[0.14, Vector3(-0.42, 0.35, 0.22)],
		[0.32, Vector3(0.0, 0.0, 0.0)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso", [
		[0.0, Vector3(-0.2, 0.0, 0.0)],
		[0.14, Vector3(-0.55, 0.0, 0.0)],
		[0.32, Vector3(-0.1, 0.0, 0.0)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis/LeftHip", [[0.0, Vector3(0.2, 0.0, 0.0)], [0.14, Vector3(1.1, 0.0, 0.0)], [0.32, Vector3(0.1, 0.0, 0.0)]])
	_add_rot_track(anim, "VisualRoot/Pelvis/LeftHip/LeftKnee", [[0.0, Vector3(-0.4, 0.0, 0.0)], [0.14, Vector3(-1.5, 0.0, 0.0)], [0.32, Vector3(-0.2, 0.0, 0.0)]])
	return anim


func _create_finisher_anim() -> Animation:
	var anim: Animation = _new_anim(0.58, false)
	_add_pos_track(anim, "VisualRoot/Pelvis", [
		[0.0, Vector3(0.0, 0.78, 0.0)],
		[0.18, Vector3(0.0, 1.25, 0.0)],
		[0.36, Vector3(0.0, 0.82, 0.0)],
		[0.58, Vector3(0.0, 0.90, 0.0)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis", [
		[0.0, Vector3(-0.2, 0.0, 0.0)],
		[0.18, Vector3(-0.4, 0.6, 0.0)],
		[0.36, Vector3(-0.25, -0.5, 0.0)],
		[0.58, Vector3(0.0, 0.0, 0.0)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso/RightShoulder", [
		[0.0, Vector3(-0.5, 0.0, 0.5)],
		[0.24, Vector3(2.2, 0.0, 0.2)],
		[0.36, Vector3(1.5, 0.0, 0.05)],
		[0.58, Vector3(0.2, 0.0, 0.15)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso/LeftShoulder", [
		[0.0, Vector3(1.4, 0.0, -0.2)],
		[0.36, Vector3(-0.6, 0.0, -0.7)],
		[0.58, Vector3(0.2, 0.0, -0.15)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis/LeftHip", [[0.0, Vector3(0.8, 0.0, 0.0)], [0.36, Vector3(1.2, 0.0, 0.0)], [0.58, Vector3(0.1, 0.0, 0.0)]])
	_add_rot_track(anim, "VisualRoot/Pelvis/LeftHip/LeftKnee", [[0.0, Vector3(-1.3, 0.0, 0.0)], [0.36, Vector3(-1.4, 0.0, 0.0)], [0.58, Vector3(-0.15, 0.0, 0.0)]])
	return anim


func _create_air_trick_anim() -> Animation:
	var anim: Animation = _new_anim(0.54, false)
	_add_pos_track(anim, "VisualRoot/Pelvis", [
		[0.0, Vector3(0.0, 0.90, 0.0)],
		[0.27, Vector3(0.0, 1.05, 0.0)],
		[0.54, Vector3(0.0, 0.90, 0.0)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis", [
		[0.0, Vector3(0.0, 0.0, 0.0)],
		[0.27, Vector3(-PI, 0.4, 0.0)],
		[0.54, Vector3(-TAU, 0.0, 0.0)],
	])
	_add_rot_track(anim, "VisualRoot/Pelvis/LeftHip", [[0.0, Vector3(1.35, 0.0, -0.12)], [0.54, Vector3(0.65, 0.0, -0.12)]])
	_add_rot_track(anim, "VisualRoot/Pelvis/LeftHip/LeftKnee", [[0.0, Vector3(-1.75, 0.0, 0.0)], [0.54, Vector3(-0.95, 0.0, 0.0)]])
	_add_rot_track(anim, "VisualRoot/Pelvis/RightHip", [[0.0, Vector3(1.35, 0.0, 0.12)], [0.54, Vector3(0.55, 0.0, 0.12)]])
	_add_rot_track(anim, "VisualRoot/Pelvis/RightHip/RightKnee", [[0.0, Vector3(-1.75, 0.0, 0.0)], [0.54, Vector3(-0.85, 0.0, 0.0)]])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso/LeftShoulder", [[0.0, Vector3(1.1, 0.0, -0.6)], [0.54, Vector3(0.8, 0.0, -0.7)]])
	_add_rot_track(anim, "VisualRoot/Pelvis/Torso/RightShoulder", [[0.0, Vector3(1.1, 0.0, 0.6)], [0.54, Vector3(0.8, 0.0, 0.7)]])
	return anim


func _connect_unique(sig: Signal, callable_target: Callable) -> void:
	if not sig.is_connected(callable_target):
		sig.connect(callable_target)


func _on_swing_started(anchor: Vector3, hand_side: int) -> void:
	_swing_hand_side = hand_side
	_swing_anchor_world = anchor
	_aim_arm_active = true
	_aim_both_arms = false


func _on_swing_ended(_release_velocity: Vector3) -> void:
	_aim_arm_active = false
	_aim_both_arms = false


func _on_web_zip_started(target: Vector3) -> void:
	_swing_anchor_world = target
	_aim_arm_active = true
	_aim_both_arms = true


func _on_web_zip_ended() -> void:
	_aim_arm_active = false
	_aim_both_arms = false


func _on_spider_sense_triggered(_danger_origin: Vector3) -> void:
	trigger_spider_sense()


func _on_attack_performed(combo_step: int, _is_aerial: bool) -> void:
	var step: int = clampi(combo_step, 1, 4)
	play_combat_anim(StringName("attack_%d" % step))


func _on_dodge_performed(_is_perfect: bool) -> void:
	play_combat_anim(&"dodge")


func _on_finisher_performed(_target: Node3D) -> void:
	play_combat_anim(&"finisher")


func _on_trick_performed(_trick_name: String, _bonus_focus: float, _bonus_xp: int) -> void:
	play_combat_anim(&"air_trick")
