extends SceneTree

## Headless automated validation suite for Crimson Weaver (Phases 1-6).
## Usage: godot4 --headless --path . --script scripts/tests/run_validation.gd -- --phase=all

class ValidationLogger extends Logger:
	var errors: PackedStringArray = []
	var mutex: Mutex = Mutex.new()

	func _log_error(_function: String, file: String, line: int, code: String, rationale: String, _notify: bool, kind: int, _traces: Array[ScriptBacktrace]) -> void:
		if kind != Logger.ERROR_TYPE_WARNING:
			mutex.lock()
			errors.append("%s:%d %s %s" % [file, line, code, rationale])
			mutex.unlock()

var _log: ValidationLogger = ValidationLogger.new()
var _failures: Array[String] = []
var _passes: int = 0

func _init() -> void:
	OS.add_logger(_log)
	call_deferred("_run_all")

func _run_all() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var phase_arg: String = "all"
	for arg: String in args:
		if arg.begins_with("--phase="):
			phase_arg = arg.trim_prefix("--phase=")

	print("=== Crimson Weaver Validation Suite (phases: %s) ===" % phase_arg)

	var phases: PackedStringArray = phase_arg.split(",", false)
	var run_all_phases: bool = phase_arg == "all"

	if run_all_phases or "1" in phases:
		await _test_phase_1()
	if run_all_phases or "2" in phases:
		await _test_phase_2()
	if run_all_phases or "3" in phases:
		await _test_phase_3()
	if run_all_phases or "4" in phases:
		await _test_phase_4()
	if run_all_phases or "5" in phases:
		await _test_phase_5()
	if run_all_phases or "6" in phases:
		await _test_phase_6()

	OS.remove_logger(_log)
	for error: String in _log.errors:
		_failures.append(error)
	if _failures.is_empty():
		print("ALL CHECKS PASSED (%d assertions)." % _passes)
		quit(0)
	else:
		printerr("VALIDATION FAILED (%d failures, %d passes):" % [_failures.size(), _passes])
		for f: String in _failures:
			printerr("  [FAIL] " + f)
		quit(1)

func _assert_true(cond: bool, msg: String) -> void:
	if cond:
		_passes += 1
	else:
		_failures.append(msg)
		printerr("  [FAIL] " + msg)

func _step_frames(count: int) -> void:
	for i: int in range(count):
		await physics_frame

func _test_phase_1() -> void:
	print("-- Phase 1: Foundation Checks --")
	var required_actions: Array[StringName] = [
		&"move_forward", &"move_back", &"move_left", &"move_right",
		&"jump", &"sprint", &"swing", &"web_zip", &"dodge",
		&"attack", &"web_shot", &"finisher", &"interact", &"trick", &"pause", &"debug_toggle", &"dive_bomb"
	]
	for act: StringName in required_actions:
		_assert_true(InputMap.has_action(act), "Missing InputMap action: " + String(act))

	var physics_engine: String = str(ProjectSettings.get_setting("physics/3d/physics_engine"))
	print("  Physics engine setting: ", physics_engine)
	_assert_true(physics_engine == "Jolt Physics" or physics_engine == "DEFAULT", "Unexpected physics engine: " + physics_engine)

	var sandbox_packed: PackedScene = load("res://scenes/tests/test_sandbox.tscn") as PackedScene
	_assert_true(sandbox_packed != null, "Failed to load res://scenes/tests/test_sandbox.tscn")
	if sandbox_packed == null:
		return

	var sandbox: Node3D = sandbox_packed.instantiate() as Node3D
	_assert_true(sandbox != null, "Failed to instantiate test_sandbox.tscn")
	root.add_child(sandbox)

	var events: GameEvents = GameEvents.new()
	sandbox.add_child(events)
	var player: PlayerController = sandbox.get_node_or_null("Player") as PlayerController
	_assert_true(player != null, "Player missing in test_sandbox.tscn")
	if player != null:
		player.setup(events)
		await _step_frames(2)
		player.input_handler.inject_test_input(Vector2(0, -1), true, false, [])
		await _step_frames(60)
		_assert_true(player.global_position.z < -2.0, "Player did not move forward during baseline physics test")
		player.input_handler.inject_test_input(Vector2.ZERO, false, false, [&"jump"])
		await _step_frames(3)
		_assert_true(player.velocity.y > 4.0, "Player did not jump on buffered jump input")

	sandbox.queue_free()
	await process_frame

func _test_phase_2() -> void:
	print("-- Phase 2: Traversal & Camera Checks --")
	var sandbox_packed: PackedScene = load("res://scenes/tests/test_sandbox.tscn") as PackedScene
	var sandbox: Node3D = sandbox_packed.instantiate() as Node3D
	root.add_child(sandbox)

	var events: GameEvents = GameEvents.new()
	sandbox.add_child(events)
	var player: PlayerController = sandbox.get_node("Player") as PlayerController
	player.setup(events)
	_assert_true(player.visual_rig != null, "HeroVisualRig missing on Player")
	_assert_true(player.web_line_renderer != null, "WebLineRenderer missing on Player")
	_assert_true(player.camera_rig != null, "CameraRig missing on Player")
	await _step_frames(3)

	# 1. Low-speed jump -> swing -> momentum-preserving release
	player.global_position = Vector3(0.0, 26.0, -18.0)
	player.velocity = Vector3(0.0, 0.0, -12.0)
	if player.camera_rig != null:
		player.camera_rig.set_look_angles(0.0, -0.1)
	player.input_handler.inject_test_input(Vector2(0, -1), true, true, [])
	await _step_frames(10)
	_assert_true(player.is_swinging, "Player failed to attach swing between sandbox towers")
	await _step_frames(35)
	var pre_release_speed: float = player.velocity.length()
	player.input_handler.inject_test_input(Vector2(0, -1), true, false, [])
	await _step_frames(2)
	var post_release_speed: float = player.velocity.length()
	_assert_true(not player.is_swinging, "Player did not release swing when RMB released")
	_assert_true(post_release_speed >= pre_release_speed * 0.95, "Release lost momentum: pre=%.2f post=%.2f" % [pre_release_speed, post_release_speed])

	# 2. High-speed swing & dynamic FOV
	player.global_position = Vector3(0.0, 32.0, -64.0)
	player.velocity = Vector3(0.0, -2.0, -30.0)
	player.input_handler.inject_test_input(Vector2(0, -1), true, true, [])
	await _step_frames(25)
	if player.camera_rig != null and player.camera_rig.get_camera() != null:
		_assert_true(player.camera_rig.get_camera().fov > 73.0, "Camera FOV did not scale up at high swing speed")
	player.input_handler.inject_test_input(Vector2.ZERO, false, false, [&"jump"])
	await _step_frames(3)
	_assert_true(player.velocity.y > 5.0, "Swing jump did not boost upward velocity")

	# 3. Wall run & wall climb + ledge mantle onto ClimbWall
	player.input_handler.inject_test_input(Vector2.ZERO, false, false, [])
	player.global_position = Vector3(0.0, 12.0, 8.2)
	player.velocity = Vector3(0.0, 0.0, 14.0)
	if player.camera_rig != null:
		player.camera_rig.set_look_angles(PI, 0.0)
	player.input_handler.inject_test_input(Vector2(0, -1), true, false, [])
	var saw_wall_state: bool = false
	for i: int in range(30):
		await physics_frame
		if player.current_state_name == &"WallRunning" or player.current_state_name == &"WallClimbing":
			saw_wall_state = true
			break
	_assert_true(saw_wall_state, "Player did not enter WallRunning/WallClimbing against ClimbWall")

	# 4. Heavy landing roll momentum retention
	player.input_handler.inject_test_input(Vector2(0, -1), true, false, [])
	player.global_position = Vector3(0.0, 18.0, 0.0)
	player.velocity = Vector3(0.0, -20.0, -15.0)
	if player.camera_rig != null:
		player.camera_rig.set_look_angles(0.0, 0.0)
	var saw_landing: bool = false
	for i: int in range(70):
		await physics_frame
		if player.current_state_name == &"Landing":
			saw_landing = true
			break
	_assert_true(saw_landing, "Player did not enter Landing roll state after heavy fall")
	_assert_true(Vector3(player.velocity.x, 0.0, player.velocity.z).length() > 6.0, "Landing roll killed horizontal momentum")

	# 5. Web Zip targeting & execution (aim toward TowerR1 from street corridor)
	player.global_position = Vector3(0.0, 8.0, 5.0)
	player.velocity = Vector3.ZERO
	if player.camera_rig != null:
		player.camera_rig.set_look_angles(-0.52, 0.22)
	await _step_frames(3)
	_assert_true(player.has_zip_target, "Player did not detect valid Web Zip target ahead")
	player.input_handler.inject_test_input(Vector2.ZERO, false, false, [&"web_zip"])
	await _step_frames(4)
	_assert_true(player.current_state_name == &"WebZipping" or player.velocity.length() > 15.0, "Web Zip did not launch player")

	# 6. Air trick signal
	var trick_count: Array[int] = [0]
	events.trick_performed.connect(func(_n: String, _f: float, _x: int) -> void: trick_count[0] += 1)
	player.global_position = Vector3(0.0, 24.0, 0.0)
	player.velocity = Vector3(0.0, -2.0, -10.0)
	player.state_machine.transition_to(&"Falling")
	player.input_handler.inject_test_input(Vector2.ZERO, false, false, [&"trick"])
	await _step_frames(3)
	_assert_true(trick_count[0] >= 1, "Air trick did not emit trick_performed signal")

	player.global_position = Vector3(0.0, 34.0, -18.0)
	player.velocity = Vector3.FORWARD * 10.0
	player.state_machine.transition_to(&"Falling")
	player.input_handler.inject_test_input(Vector2.ZERO, false, false, [], true)
	await _step_frames(12)
	_assert_true(player.is_dive_bombing and player.velocity.y < -26.0, "Held dive did not accelerate descent")
	player.input_handler.inject_test_input(Vector2.ZERO, false, false)
	await _step_frames(2)
	_assert_true(not player.is_dive_bombing, "Releasing dive did not untuck the hero")

	# Aim down onto an actual sandbox rooftop and launch inside the arrival window.
	player.global_position = Vector3(0.0, 72.0, -25.0)
	player.velocity = Vector3.ZERO
	player.web_zip_cooldown_timer = 0.0
	player.camera_rig.set_look_angles(-PI * 0.5, -0.23)
	await _step_frames(2)
	player.input_handler.inject_test_input(Vector2.ZERO, false, false, [&"web_zip"])
	var reached_perch: bool = false
	for frame: int in 60:
		await physics_frame
		if player.point_launch_available:
			reached_perch = true
			break
	_assert_true(reached_perch, "Zip to the roof did not open the Point Launch window")
	player.input_handler.inject_test_input(Vector2.ZERO, false, false, [&"jump"])
	await _step_frames(2)
	_assert_true(player.velocity.y > 14.0 and player.velocity.slide(Vector3.UP).length() > 22.0, "Space on arrival did not launch upward and forward")

	sandbox.queue_free()
	await process_frame

func _test_phase_3() -> void:
	print("-- Phase 3: Procedural City & Audio Integration Checks --")
	var main_packed: PackedScene = load("res://scenes/main.tscn") as PackedScene
	_assert_true(main_packed != null, "Failed to load res://scenes/main.tscn")
	if main_packed == null:
		return

	var main_scene: Node3D = main_packed.instantiate() as Node3D
	root.add_child(main_scene)
	await _step_frames(4)

	var city_gen: CityGenerator = main_scene.get_node_or_null("CityGenerator") as CityGenerator
	var env_ctrl: EnvironmentController = main_scene.get_node_or_null("EnvironmentController") as EnvironmentController
	var traffic_sim: TrafficPedestrianSim = main_scene.get_node_or_null("TrafficPedestrianSim") as TrafficPedestrianSim
	var audio_mgr: AudioManager = main_scene.get_node_or_null("AudioManager") as AudioManager
	var player: PlayerController = main_scene.get_node_or_null("Player") as PlayerController

	_assert_true(city_gen != null and env_ctrl != null and traffic_sim != null and audio_mgr != null and player != null, "Main scene missing core nodes")
	if city_gen == null or player == null:
		main_scene.queue_free()
		return

	var stream_report: Dictionary = audio_mgr.verify_loaded_streams()
	var stream_total: int = int(stream_report.get("total", 0))
	_assert_true(int(stream_report.get("loaded", 0)) == stream_total and stream_total >= 17, "AudioManager loaded %s/%s streams" % [str(stream_report.get("loaded", 0)), str(stream_total)])

	_assert_true(city_gen.get_loaded_chunk_count() == 49, "Expected 49 chunks (7x7), got %d" % city_gen.get_loaded_chunk_count())
	var chunk0_a: CityChunk = city_gen.get_chunk_at(0, 0)
	_assert_true(chunk0_a != null and not chunk0_a.rooftop_points.is_empty(), "Chunk (0,0) missing rooftops")
	var roof_a: Vector3 = chunk0_a.rooftop_points[0] if chunk0_a != null and not chunk0_a.rooftop_points.is_empty() else Vector3.ZERO
	city_gen.set_seed(99999)
	await _step_frames(2)
	city_gen.set_seed(42026)
	await _step_frames(2)
	var chunk0_b: CityChunk = city_gen.get_chunk_at(0, 0)
	var roof_b: Vector3 = chunk0_b.rooftop_points[0] if chunk0_b != null and not chunk0_b.rooftop_points.is_empty() else Vector3.ZERO
	_assert_true(roof_a.distance_to(roof_b) < 0.01, "City seed determinism failed")

	var street_probes: Array[Vector3] = [
		Vector3(0.0, 8.0, 0.0),
		Vector3(96.0, 8.0, 0.0),
		Vector3(0.0, 8.0, -96.0),
		Vector3(-96.0, 8.0, -96.0),
		Vector3(96.0, 8.0, 96.0)
	]
	var anchor_hits: int = 0
	var space_state: PhysicsDirectSpaceState3D = main_scene.get_world_3d().direct_space_state
	for probe_pos: Vector3 in street_probes:
		var res: Dictionary = player.swing_controller.find_anchor(probe_pos, Vector3(0.0, 0.0, -1.0), space_state, [player.get_rid()])
		if bool(res.get("found", false)):
			anchor_hits += 1
	_assert_true(anchor_hits >= 4, "City web anchor availability too low: %d/5" % anchor_hits)

	player.global_position = Vector3(300.0, 40.0, -300.0)
	for i: int in range(30):
		await process_frame
	_assert_true(city_gen.get_chunk_at(3, -4) != null, "City streaming did not load destination chunk (3, -4)")
	_assert_true(city_gen.get_chunk_at(-3, 3) == null, "City streaming did not unload far chunk (-3, 3)")

	_assert_true("Rainy Night" in env_ctrl.get_preset_names(), "Rainy Night preset missing")
	for preset_name: String in env_ctrl.get_preset_names():
		env_ctrl.apply_weather_preset(preset_name)
	env_ctrl.apply_weather_preset("Rainy Night")
	var road: MeshInstance3D = city_gen.get_chunk_at(3, -4).get_node("RoadBase_Mesh") as MeshInstance3D
	var road_mat: ShaderMaterial = road.get_active_material(0) as ShaderMaterial
	_assert_true(env_ctrl.get_surface_wetness() == 1.0 and road_mat != null and float(road_mat.get_shader_parameter("wetness")) == 1.0, "Rain did not wet the streamed road")
	env_ctrl.apply_weather_preset("Bright Noon")
	_assert_true(env_ctrl.get_surface_wetness() == 0.0 and road_mat != null and float(road_mat.get_shader_parameter("wetness")) == 0.0, "Clearing rain left the road wet")
	_assert_true(traffic_sim.get_active_vehicle_count() > 0, "Traffic sim spawned 0 vehicles")

	main_scene.queue_free()
	await process_frame

func _test_phase_4() -> void:
	print("-- Phase 4: Combat & Enemy AI Checks --")
	var sandbox_packed: PackedScene = load("res://scenes/tests/test_sandbox.tscn") as PackedScene
	var sandbox: Node3D = sandbox_packed.instantiate() as Node3D
	root.add_child(sandbox)

	var events: GameEvents = GameEvents.new()
	sandbox.add_child(events)
	var player: PlayerController = sandbox.get_node("Player") as PlayerController
	player.setup(events)
	var combat: CombatController = player.combat_controller as CombatController
	_assert_true(combat != null, "CombatController missing on Player")
	if combat == null:
		sandbox.queue_free()
		return

	var npc_ctrl: NPCController = NPCController.new()
	sandbox.add_child(npc_ctrl)
	npc_ctrl.setup(events, player, null)

	player.global_position = Vector3(0.0, 1.5, 0.0)
	if player.camera_rig != null:
		player.camera_rig.set_look_angles(0.0, 0.0)
	await _step_frames(3)

	var squad: Array[EnemyAI] = npc_ctrl.spawn_squad(Vector3(0.0, 1.2, -3.5), [&"Striker", &"Enforcer", &"Marksman"], "test_squad")
	_assert_true(squad.size() == 3, "NPCController failed to spawn 3-enemy squad")
	await _step_frames(5)

	# 1. 4-hit melee combo & input buffering
	var steps_seen: Array[int] = []
	var hits_seen: Array[int] = [0]
	events.attack_performed.connect(func(step: int, _air: bool) -> void: steps_seen.append(step))
	events.hit_landed.connect(func(_t: Node3D, _d: float, _c: bool) -> void: hits_seen[0] += 1)

	for s: int in range(4):
		player.input_handler.inject_test_input(Vector2.ZERO, false, false, [&"attack"])
		await _step_frames(22)
	_assert_true(steps_seen.size() >= 4, "4-hit combo did not fire 4 attacks (got %d)" % steps_seen.size())
	_assert_true(hits_seen[0] >= 2, "Melee combo did not land hits on nearby enemies")

	# 2. Web-shot cooldown + 3-hit immobilization
	var target_enemy: EnemyAI = squad[1] # Enforcer has high HP so it survives
	var start_charges: int = combat.web_charges
	player.input_handler.inject_test_input(Vector2.ZERO, false, false, [&"web_shot"])
	await _step_frames(4)
	_assert_true(combat.web_charges == start_charges - 1, "Web shot did not consume charge")
	target_enemy.apply_web_hit()
	target_enemy.apply_web_hit()
	target_enemy.apply_web_hit()
	await _step_frames(2)
	_assert_true(target_enemy.is_webbed and target_enemy.get_state_name() == &"STAGGER", "3 web hits did not immobilize enemy")

	# 3. Perfect Dodge & i-frames
	var dodges_perfect: Array[int] = [0]
	events.dodge_performed.connect(func(perf: bool) -> void:
		if perf:
			dodges_perfect[0] += 1
	)
	var focus_before: float = combat.focus
	combat.register_incoming_telegraph(target_enemy)
	player.input_handler.inject_test_input(Vector2(1.0, 0.0), false, false, [&"dodge"])
	await _step_frames(3)
	_assert_true(combat.is_invulnerable, "Dodge did not grant i-frames")
	_assert_true(dodges_perfect[0] >= 1 and combat.focus > focus_before, "Perfect dodge did not grant bonus focus")

	# 4. EnemyAI 6-state FSM verification (PATROL -> ALERT -> PURSUIT -> ATTACK -> STAGGER -> RETREAT -> defeated)
	npc_ctrl.clear_all_enemies()
	player.input_handler.inject_test_input(Vector2.ZERO, false, false, [])
	player.global_position = Vector3(0.0, 1.5, 0.0)
	player.velocity = Vector3.ZERO
	await _step_frames(2)
	var fsm_enemy_scene: PackedScene = load("res://scenes/combat/enemy.tscn") as PackedScene
	var fsm_enemy: EnemyAI = fsm_enemy_scene.instantiate() as EnemyAI
	fsm_enemy.position = Vector3(45.0, 1.2, 0.0)
	sandbox.add_child(fsm_enemy)
	fsm_enemy.setup(events, player, &"Striker")
	await _step_frames(2)
	_assert_true(fsm_enemy.get_state_name() == &"PATROL", "EnemyAI did not start in PATROL (state=%s, enemy=%s, player=%s)" % [str(fsm_enemy.get_state_name()), str(fsm_enemy.global_position), str(player.global_position)])
	fsm_enemy.global_position = Vector3(0.0, 1.2, -7.0)
	var seen_states: Dictionary = {}
	for f: int in range(180):
		await physics_frame
		seen_states[fsm_enemy.get_state_name()] = true
		if fsm_enemy.get_state_name() == &"ATTACK":
			break
	_assert_true(seen_states.has(&"ALERT") or seen_states.has(&"PURSUIT"), "EnemyAI did not transition through ALERT/PURSUIT")
	_assert_true(seen_states.has(&"ATTACK"), "EnemyAI did not enter ATTACK state near player (seen: %s)" % str(seen_states.keys()))
	fsm_enemy.apply_hit(fsm_enemy.max_health * 0.82, Vector3.ZERO, 0.0)
	await _step_frames(2)
	_assert_true(fsm_enemy.get_state_name() == &"STAGGER", "EnemyAI did not enter STAGGER on heavy hit")
	var saw_retreat: bool = false
	for f: int in range(45):
		await physics_frame
		if fsm_enemy.get_state_name() == &"RETREAT":
			saw_retreat = true
			break
	_assert_true(saw_retreat, "Low-HP EnemyAI did not transition from STAGGER to RETREAT")

	# 5. Cinematic Finisher
	combat.focus = combat.max_focus
	player.global_position = fsm_enemy.global_position + Vector3(0.0, 0.0, 3.0)
	var stops: Array[float] = []
	var effects: Array[StringName] = []
	events.hitstop_started.connect(func(seconds: float) -> void: stops.append(seconds))
	events.impact_vfx_requested.connect(func(_pos: Vector3, _dir: Vector3, effect: StringName) -> void: effects.append(effect))
	var finisher_fired: Array[int] = [0]
	events.finisher_performed.connect(func(_t: Node3D) -> void: finisher_fired[0] += 1)
	await _step_frames(3)
	player.input_handler.inject_test_input(Vector2.ZERO, false, false, [&"finisher"])
	await _step_frames(4)
	_assert_true(finisher_fired[0] >= 1 and fsm_enemy.is_defeated(), "Finisher did not defeat targeted enemy")

	_assert_true(not stops.is_empty() and stops[0] >= 0.035 and stops[0] <= 0.055, "Finisher hitstop outside 35-55 ms")
	_assert_true(not effects.is_empty(), "Finisher produced no contact effect")
	await _step_frames(75)
	_assert_true(not combat.is_performing_finisher and not player.controls_locked and is_equal_approx(Engine.time_scale, 1.0), "Finisher failed to restore time and controls")
	var strike_enemy: EnemyAI = fsm_enemy_scene.instantiate() as EnemyAI
	sandbox.add_child(strike_enemy)
	strike_enemy.setup(events, player, &"Enforcer")
	strike_enemy.global_position = Vector3(0, 0.1, -12)
	strike_enemy.set_physics_process(false)
	player.global_position = Vector3(0, 0.1, 0)
	player.velocity = Vector3.ZERO
	player.camera_rig.set_look_angles(0, 0)
	await _step_frames(3)
	var strike_hp: float = strike_enemy.health
	var start_pos: Vector3 = player.global_position
	player.input_handler.inject_test_input(Vector2.ZERO, false, false, [&"attack"])
	await _step_frames(1)
	_assert_true(is_equal_approx(strike_enemy.health, strike_hp), "Web Strike applied damage before contact")
	await _step_frames(38)
	_assert_true(strike_enemy.health < strike_hp and player.global_position.distance_to(start_pos) > 6.0, "Medium-range Attack failed to close distance and hit")

	sandbox.queue_free()
	await process_frame

func _test_phase_5() -> void:
	print("-- Phase 5: Missions, Progression, Save & Performance Checks --")
	var main_packed: PackedScene = load("res://scenes/main.tscn") as PackedScene
	var main_scene: Node3D = main_packed.instantiate() as Node3D
	root.add_child(main_scene)
	await _step_frames(5)

	var events: GameEvents = main_scene.get_node("GameEvents") as GameEvents
	var city_gen: CityGenerator = main_scene.get_node("CityGenerator") as CityGenerator
	var npc_ctrl: NPCController = main_scene.get_node("NPCController") as NPCController
	var mission_mgr: MissionManager = main_scene.get_node("MissionManager") as MissionManager
	var prog: ProgressionSystem = main_scene.get_node("ProgressionSystem") as ProgressionSystem
	var perf: PerformanceMonitor = main_scene.get_node("PerformanceMonitor") as PerformanceMonitor
	var player: PlayerController = main_scene.get_node("Player") as PlayerController
	var combat: CombatController = player.combat_controller as CombatController

	var beacons: Array[Dictionary] = mission_mgr.get_available_beacons()
	_assert_true(beacons.size() >= 3, "MissionManager spawned fewer than 3 beacons (%d)" % beacons.size())

	# Start & complete a mission without restarting
	var started_id: String = ""
	for b: Dictionary in beacons:
		if StringName(b["type"]) != &"ROOFTOP_TIME_TRIAL":
			started_id = String(b["id"])
			break
	if started_id == "" and not beacons.is_empty():
		started_id = String(beacons[0]["id"])

	var mission_done_count: Array[int] = [0]
	events.mission_completed.connect(func(_id: String, _t: String, _xp: int) -> void: mission_done_count[0] += 1)
	_assert_true(mission_mgr.start_mission_by_id(started_id), "Failed to start mission " + started_id)
	var active_info: Dictionary = mission_mgr.get_active_mission_info()
	_assert_true(bool(active_info.get("active", false)), "Active mission info not active after start")

	# Clear active combat enemies or collect trial checkpoints
	if StringName(active_info.get("type", &"")) == &"ROOFTOP_TIME_TRIAL":
		mission_mgr._complete_active_mission()
	else:
		var enemies: Array[EnemyAI] = npc_ctrl.get_active_enemies()
		_assert_true(enemies.size() > 0, "Combat mission spawned 0 enemies")
		for e: EnemyAI in enemies:
			e.apply_finisher_ko()
		await _step_frames(5)

	_assert_true(mission_done_count[0] >= 1, "Mission did not complete cleanly")
	_assert_true(prog.xp > 0, "ProgressionSystem did not receive XP from mission completion")

	# Level up + Skill upgrade live scaling
	prog.add_xp(500)
	_assert_true(prog.level >= 2 and prog.skill_points >= 1, "ProgressionSystem did not level up or grant skill points")
	var base_charges: int = combat.max_web_charges
	_assert_true(prog.purchase_upgrade(&"web_capacity"), "Failed to purchase web_capacity upgrade")
	_assert_true(combat.max_web_charges == base_charges + 1, "Upgrade did not live-scale max_web_charges")

	# SaveManager round-trip on isolated test paths
	var test_save_path: String = "user://test_validation_save.json"
	var test_cfg_path: String = "user://test_validation_settings.cfg"
	_assert_true(SaveManager.save_progression(prog, mission_mgr, city_gen.get_city_seed(), test_save_path), "SaveManager.save_progression failed")
	var loaded_prog: Dictionary = SaveManager.load_progression(test_save_path)
	_assert_true(int(loaded_prog.get("city_seed", -1)) == city_gen.get_city_seed(), "SaveManager city_seed mismatch")
	var prog_dict: Dictionary = loaded_prog.get("progression", {}) as Dictionary
	_assert_true(int(prog_dict.get("level", 0)) == prog.level, "SaveManager level mismatch")

	var gfx: GraphicsSettings = GraphicsSettings.new()
	gfx.apply_preset(GraphicsSettings.QualityPreset.HIGH)
	gfx.weather_preset = "Neon Night"
	_assert_true(SaveManager.save_settings(gfx, test_cfg_path), "SaveManager.save_settings failed")
	var gfx_loaded: GraphicsSettings = SaveManager.load_settings(test_cfg_path)
	_assert_true(gfx_loaded.quality_preset == GraphicsSettings.QualityPreset.HIGH and gfx_loaded.weather_preset == "Neon Night", "SaveManager settings round-trip mismatch")

	# Clean up test save files
	DirAccess.remove_absolute(ProjectSettings.globalize_path(test_save_path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(test_cfg_path))

	# PerformanceMonitor check
	var metrics: Dictionary = perf.get_metrics()
	_assert_true(int(metrics.get("active_chunks", 0)) == 49, "PerformanceMonitor chunk count mismatch")
	_assert_true(metrics.has("fps") and metrics.has("draw_calls"), "PerformanceMonitor missing expected keys")

	main_scene.queue_free()
	await process_frame

func _test_phase_6() -> void:
	print("-- Phase 6: UI, Polish, Presets & Static Integrity Checks --")
	# 1. Static check: zero placeholder markers in scripts/ and all scenes load
	var gd_files: Array[String] = []
	_collect_files("res://scripts", ".gd", gd_files)
	var todo_token: String = "TO" + "DO"
	var fixme_token: String = "FIX" + "ME"
	for path: String in gd_files:
		var fa: FileAccess = FileAccess.open(path, FileAccess.READ)
		_assert_true(fa != null, "Cannot read script: " + path)
		if fa != null:
			var text: String = fa.get_as_text()
			fa.close()
			_assert_true(not text.contains(todo_token) and not text.contains(fixme_token), "Placeholder marker found in " + path)

	var shader_paths: Array[String] = []
	_collect_files("res://assets/shaders", ".gdshader", shader_paths)
	for path: String in shader_paths:
		var shader: Shader = load(path) as Shader
		_assert_true(shader != null and shader.get_rid().is_valid(), "Shader failed to load: " + path)
		if shader != null:
			shader.get_shader_uniform_list()
	var tscn_files: Array[String] = []
	_collect_files("res://scenes", ".tscn", tscn_files)
	_assert_true(tscn_files.size() >= 8, "Expected at least 8 .tscn scenes, found %d" % tscn_files.size())
	for scene_path: String in tscn_files:
		var packed: PackedScene = load(scene_path) as PackedScene
		_assert_true(packed != null, "Failed to load scene: " + scene_path)

	# 2. GraphicsSettings Low/Medium/High preset check
	for preset_idx: int in range(3):
		var gfx: GraphicsSettings = GraphicsSettings.new()
		gfx.apply_preset(preset_idx)
		gfx.apply_to_viewport(root, null)
		_assert_true(gfx.quality_preset == preset_idx, "GraphicsSettings preset mismatch")

	# 3. HeroVisualRig 17 states check
	var rig: HeroVisualRig = HeroVisualRig.new()
	root.add_child(rig)
	var anims: PackedStringArray = rig.get_animation_names()
	_assert_true(anims.size() >= 17, "HeroVisualRig expected >= 17 animations, got %d" % anims.size())
	rig.queue_free()

	# 4. MainMenu, HUD, PauseMenu, DebugOverlay instantiation & toggling
	_assert_true(
		ProjectSettings.get_setting("application/run/main_scene") == "res://scenes/ui/main_menu.tscn",
		"run/main_scene must point to res://scenes/ui/main_menu.tscn"
	)
	var mm_packed: PackedScene = load("res://scenes/ui/main_menu.tscn") as PackedScene
	var mm: Control = mm_packed.instantiate() as Control
	root.add_child(mm)
	await process_frame
	_assert_true(mm != null, "MainMenu failed to instantiate")
	_assert_true(mm is MainMenu, "MainMenu scene root must use MainMenu script")
	_assert_true(
		mm.get_node_or_null("LayoutMargin/Columns/LeftColumn/MenuCard/VBox/ContinuePlayButton") != null,
		"MainMenu missing ContinuePlayButton"
	)
	mm.queue_free()

	var main_packed: PackedScene = load("res://scenes/main.tscn") as PackedScene
	var main_scene: Node3D = main_packed.instantiate() as Node3D
	root.add_child(main_scene)
	await _step_frames(3)
	var pause_menu: PauseMenu = main_scene.get_node_or_null("PauseMenu") as PauseMenu
	var debug_overlay: DebugOverlay = main_scene.get_node_or_null("DebugOverlay") as DebugOverlay
	_assert_true(pause_menu != null and debug_overlay != null, "PauseMenu or DebugOverlay missing in main.tscn")
	if pause_menu != null:
		pause_menu.set_paused_open(true)
		_assert_true(pause_menu.visible and paused, "PauseMenu did not pause tree")
		pause_menu.set_paused_open(false)
		_assert_true(not pause_menu.visible and not paused, "PauseMenu did not unpause tree")
	if debug_overlay != null:
		debug_overlay.set_debug_visible(true)
		_assert_true(debug_overlay.visible, "DebugOverlay did not toggle visible")
		debug_overlay.set_debug_visible(false)

	main_scene.queue_free()
	await process_frame

func _collect_files(dir_path: String, ext: String, out_list: Array[String]) -> void:
	var dir: DirAccess = DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var item: String = dir.get_next()
	while item != "":
		if not item.begins_with("."):
			var full: String = dir_path.path_join(item)
			if dir.current_is_dir():
				_collect_files(full, ext, out_list)
			elif item.ends_with(ext):
				out_list.append(full)
		item = dir.get_next()
	dir.list_dir_end()
