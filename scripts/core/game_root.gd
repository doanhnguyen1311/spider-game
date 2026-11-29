class_name GameRoot
extends Node3D

## Central world & gameplay orchestrator composing modular subsystems without tight singletons.

@export var city_config: CityConfig = preload("res://resources/default_city_config.tres")

var graphics_settings: GraphicsSettings = GraphicsSettings.new()

@onready var events: GameEvents = $GameEvents
@onready var environment_controller: EnvironmentController = $EnvironmentController
@onready var city_generator: CityGenerator = $CityGenerator
@onready var traffic_sim: TrafficPedestrianSim = $TrafficPedestrianSim
@onready var audio_manager: AudioManager = $AudioManager
@onready var npc_controller: NPCController = $NPCController
@onready var mission_manager: MissionManager = $MissionManager
@onready var progression_system: ProgressionSystem = $ProgressionSystem
@onready var performance_monitor: PerformanceMonitor = $PerformanceMonitor
@onready var player: PlayerController = $Player
@onready var hud: GameHUD = $GameHUD
@onready var pause_menu: PauseMenu = $PauseMenu
@onready var debug_overlay: DebugOverlay = $DebugOverlay

func _ready() -> void:
	if city_config == null:
		city_config = CityConfig.new()
	else:
		city_config = city_config.duplicate() as CityConfig

	graphics_settings = SaveManager.load_settings()

	var load_save_on_start: bool = false
	if Engine.has_meta(&"load_save_on_start"):
		load_save_on_start = bool(Engine.get_meta(&"load_save_on_start"))
		Engine.remove_meta(&"load_save_on_start")

	var saved_data: Dictionary = {}
	if load_save_on_start and SaveManager.has_save():
		saved_data = SaveManager.load_progression()
		if saved_data.has("city_seed"):
			city_config.seed = int(saved_data["city_seed"])

	if Engine.has_meta(&"pending_city_seed"):
		city_config.seed = int(Engine.get_meta(&"pending_city_seed"))
		Engine.remove_meta(&"pending_city_seed")

	city_generator.setup(events, city_config)
	environment_controller.setup(events, city_generator)
	city_generator.force_build_around(player.global_position)
	traffic_sim.setup(city_generator, city_config, events)
	audio_manager.setup(events)
	player.setup(events)
	npc_controller.setup(events, player, city_generator)
	mission_manager.setup(events, city_generator, npc_controller, player)

	var combat_ctrl: Node = player.combat_controller
	progression_system.setup(events, player, combat_ctrl)
	if not saved_data.is_empty():
		var prog_dict: Variant = saved_data.get("progression", {})
		if prog_dict is Dictionary:
			progression_system.from_dict(prog_dict as Dictionary)
		if saved_data.has("completed_missions_mgr"):
			mission_manager.set_completed_count(int(saved_data["completed_missions_mgr"]))

	performance_monitor.setup(city_generator, npc_controller, traffic_sim)

	if hud != null:
		hud.setup(events, player, combat_ctrl, mission_manager, progression_system)
	if pause_menu != null:
		pause_menu.setup(events, progression_system, graphics_settings, {
			"on_save": _save_game,
			"on_respawn": _respawn_player_to_rooftop,
			"on_new_seed": _apply_new_city_seed,
			"on_quit_to_menu": _quit_to_main_menu,
		})
	if debug_overlay != null:
		debug_overlay.setup(player, performance_monitor, mission_manager, city_generator)

	_connect_events()
	_apply_graphics_settings(graphics_settings)

	if not DisplayServer.get_name().to_lower().contains("headless"):
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _process(delta: float) -> void:
	if player == null:
		return
	city_generator.update_streaming(player.global_position)
	traffic_sim.update_sim(delta, player.global_position)
	mission_manager.update_missions(delta)

	if not get_tree().paused and player.input_handler != null:
		var combat: CombatController = player.combat_controller as CombatController
		var busy_finisher: bool = combat != null and combat.is_performing_finisher
		if not busy_finisher and player.input_handler.consume_buffered(&"interact"):
			mission_manager.try_interact_nearest(player.global_position)

func _connect_events() -> void:
	if events == null:
		return
	if not events.player_ko.is_connected(_on_player_ko):
		events.player_ko.connect(_on_player_ko)
	if not events.graphics_settings_changed.is_connected(_on_graphics_settings_changed):
		events.graphics_settings_changed.connect(_on_graphics_settings_changed)
	if not events.mission_completed.is_connected(_on_auto_save_trigger):
		events.mission_completed.connect(_on_auto_save_trigger)
	if not events.skill_upgraded.is_connected(_on_skill_upgraded_save):
		events.skill_upgraded.connect(_on_skill_upgraded_save)

func _apply_graphics_settings(settings: GraphicsSettings) -> void:
	if settings == null:
		return
	graphics_settings = settings
	var sun: DirectionalLight3D = environment_controller.get_directional_light() if environment_controller != null else null
	graphics_settings.apply_to_viewport(get_viewport(), sun)
	if environment_controller != null:
		environment_controller.apply_weather_preset(graphics_settings.weather_preset)
		environment_controller.apply_graphics_settings(graphics_settings)
	if events != null:
		events.graphics_settings_changed.emit(graphics_settings)

func _on_graphics_settings_changed(settings: Resource) -> void:
	var gfx: GraphicsSettings = settings as GraphicsSettings
	if gfx == null:
		return
	graphics_settings = gfx
	city_generator.apply_quality(gfx)
	var sun: DirectionalLight3D = environment_controller.get_directional_light() if environment_controller != null else null
	gfx.apply_to_viewport(get_viewport(), sun)
	if environment_controller != null:
		environment_controller.apply_graphics_settings(gfx)
	SaveManager.save_settings(gfx)

func _on_player_ko() -> void:
	_respawn_player_to_rooftop()
	if events != null:
		events.toast_requested.emit("Suit Rebooted", "Respawned on nearby rooftop", Color(0.95, 0.35, 0.35))

func _respawn_player_to_rooftop() -> void:
	if player == null:
		return
	var spawn_pos: Vector3 = city_generator.get_nearest_rooftop(player.global_position) + Vector3(0.0, 1.0, 0.0)
	player.global_position = spawn_pos
	player.velocity = Vector3.ZERO
	player.is_swinging = false
	if player.state_machine != null:
		player.state_machine.transition_to(&"Idle")
	var combat: CombatController = player.combat_controller as CombatController
	if combat != null:
		combat.heal_to_full()
	if events != null:
		events.player_respawned.emit(spawn_pos)

func _apply_new_city_seed(new_seed: int) -> void:
	npc_controller.clear_all_enemies()
	city_generator.set_seed(new_seed)
	if events != null:
		events.city_seed_changed.emit(new_seed)
		events.toast_requested.emit("New City Generated", "Seed: %d" % new_seed, Color(0.35, 0.85, 1.0))
	_respawn_player_to_rooftop()

func _save_game() -> void:
	SaveManager.save_progression(progression_system, mission_manager, city_generator.get_city_seed())
	SaveManager.save_settings(graphics_settings)
	if events != null:
		events.toast_requested.emit("Progress Saved", "City Seed %d" % city_generator.get_city_seed(), Color(0.45, 0.95, 0.55))

func _on_auto_save_trigger(_id: String, _title: String, _xp: int) -> void:
	SaveManager.save_progression(progression_system, mission_manager, city_generator.get_city_seed())

func _on_skill_upgraded_save(_skill_id: StringName, _tier: int) -> void:
	SaveManager.save_progression(progression_system, mission_manager, city_generator.get_city_seed())

func _quit_to_main_menu() -> void:
	_save_game()
	get_tree().paused = false
	if not DisplayServer.get_name().to_lower().contains("headless"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().change_scene_to_file("res://scenes/ui/main_menu.tscn")
