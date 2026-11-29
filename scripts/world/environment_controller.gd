class_name EnvironmentController
extends Node3D

## Manages WorldEnvironment, directional lighting, fog, glow, rain, and weather presets.

const PRESET_NAMES: Array[String] = [
	"Golden Sunset",
	"Bright Noon",
	"Overcast Dusk",
	"Neon Night",
	"Rainy Night"
]

var _game_events: GameEvents = null
var _city_generator: CityGenerator = null
var _world_env: WorldEnvironment = null
var _env: Environment = null
var _sky_material: ShaderMaterial = null
var _sun_light: DirectionalLight3D = null
var _current_preset: String = "Golden Sunset"
var _night_glow: float = 0.65
var _surface_wetness: float = 0.0
var _applying_preset: bool = false
var _rain_particles: GPUParticles3D = null
var _lightning_light: OmniLight3D = null
var _lightning_timer: float = 12.0
var _quality: GraphicsSettings = GraphicsSettings.new()
var _weather_glow: float = 0.45

func setup(game_events: GameEvents, city_gen: CityGenerator = null) -> void:
	_game_events = game_events
	if city_gen != null:
		_city_generator = city_gen

	_ensure_nodes()
	apply_weather_preset(_current_preset)

	if _game_events != null and not _game_events.weather_changed.is_connected(_on_external_weather_changed):
		_game_events.weather_changed.connect(_on_external_weather_changed)

func set_city_generator(city_gen: CityGenerator) -> void:
	_city_generator = city_gen
	if _city_generator != null:
		_city_generator.set_night_glow_strength(_night_glow)
		_city_generator.set_surface_wetness(_surface_wetness)

func apply_weather_preset(preset_name: String) -> void:
	_ensure_nodes()
	var resolved: String = preset_name if preset_name in PRESET_NAMES else "Golden Sunset"
	_current_preset = resolved

	match resolved:
		"Golden Sunset":
			_surface_wetness = 0.0
			_sky_material.set_shader_parameter("sky_top", Color(0.18, 0.30, 0.56))
			_sky_material.set_shader_parameter("sky_horizon", Color(0.96, 0.56, 0.32))

			_sun_light.rotation_degrees = Vector3(-16.0, 42.0, 0.0)
			_sun_light.light_color = Color(1.0, 0.72, 0.45)
			_sun_light.light_energy = 1.55

			_env.ambient_light_color = Color(0.85, 0.68, 0.58)
			_env.ambient_light_energy = 0.48
			_env.ambient_light_sky_contribution = 0.75

			_env.fog_enabled = true
			_env.fog_light_color = Color(0.88, 0.56, 0.38)
			_env.fog_light_energy = 0.75
			_env.fog_density = 0.0014
			_env.fog_aerial_perspective = 0.65
			_env.fog_sky_affect = 0.45

			_weather_glow = 0.45
			_env.glow_bloom = 0.14
			_env.glow_hdr_threshold = 0.92
			_night_glow = 0.60

		"Bright Noon":
			_surface_wetness = 0.0
			_sky_material.set_shader_parameter("sky_top", Color(0.18, 0.48, 0.88))
			_sky_material.set_shader_parameter("sky_horizon", Color(0.64, 0.80, 0.94))

			_sun_light.rotation_degrees = Vector3(-62.0, 28.0, 0.0)
			_sun_light.light_color = Color(1.0, 0.97, 0.92)
			_sun_light.light_energy = 1.85

			_env.ambient_light_color = Color(0.75, 0.86, 0.98)
			_env.ambient_light_energy = 0.58
			_env.ambient_light_sky_contribution = 0.85

			_env.fog_enabled = true
			_env.fog_light_color = Color(0.68, 0.80, 0.92)
			_env.fog_light_energy = 0.65
			_env.fog_density = 0.0009
			_env.fog_aerial_perspective = 0.55
			_env.fog_sky_affect = 0.30

			_weather_glow = 0.25
			_env.glow_bloom = 0.06
			_env.glow_hdr_threshold = 1.05
			_night_glow = 0.06

		"Overcast Dusk":
			_surface_wetness = 0.08
			_sky_material.set_shader_parameter("sky_top", Color(0.14, 0.18, 0.26))
			_sky_material.set_shader_parameter("sky_horizon", Color(0.42, 0.46, 0.54))

			_sun_light.rotation_degrees = Vector3(-24.0, -35.0, 0.0)
			_sun_light.light_color = Color(0.74, 0.80, 0.92)
			_sun_light.light_energy = 0.78

			_env.ambient_light_color = Color(0.56, 0.62, 0.72)
			_env.ambient_light_energy = 0.55
			_env.ambient_light_sky_contribution = 0.70

			_env.fog_enabled = true
			_env.fog_light_color = Color(0.40, 0.45, 0.54)
			_env.fog_light_energy = 0.65
			_env.fog_density = 0.0022
			_env.fog_aerial_perspective = 0.75
			_env.fog_sky_affect = 0.55

			_weather_glow = 0.52
			_env.glow_bloom = 0.16
			_env.glow_hdr_threshold = 0.88
			_night_glow = 1.05

		"Neon Night":
			_surface_wetness = 0.22
			_sky_material.set_shader_parameter("sky_top", Color(0.12, 0.17, 0.29))
			_sky_material.set_shader_parameter("sky_horizon", Color(0.36, 0.29, 0.41))

			_sun_light.rotation_degrees = Vector3(-38.0, 145.0, 0.0)
			_sun_light.light_color = Color(0.45, 0.58, 0.92)
			_sun_light.light_energy = 0.42

			_env.ambient_light_color = Color(0.60, 0.64, 0.84)
			_env.ambient_light_energy = 0.84
			_env.ambient_light_sky_contribution = 0.25

			_env.fog_enabled = true
			_env.fog_light_color = Color(0.29, 0.29, 0.41)
			_env.fog_light_energy = 0.55
			_env.fog_density = 0.0018
			_env.fog_aerial_perspective = 0.60
			_env.fog_sky_affect = 0.50

			_weather_glow = 0.78
			_env.glow_bloom = 0.24
			_env.glow_hdr_threshold = 0.78
			_night_glow = 1.95

		"Rainy Night":
			_surface_wetness = 1.0
			_sky_material.set_shader_parameter("sky_top", Color(0.17, 0.22, 0.32))
			_sky_material.set_shader_parameter("sky_horizon", Color(0.34, 0.39, 0.49))

			_sun_light.rotation_degrees = Vector3(-40.0, 148.0, 0.0)
			_sun_light.light_color = Color(0.34, 0.46, 0.82)
			_sun_light.light_energy = 0.80
			_env.ambient_light_color = Color(0.57, 0.66, 0.85)
			_env.ambient_light_energy = 0.95
			_env.ambient_light_sky_contribution = 0.22
			_env.fog_enabled = true
			_env.fog_light_color = Color(0.30, 0.36, 0.49)
			_env.fog_light_energy = 0.72
			_env.fog_density = 0.0025
			_env.fog_aerial_perspective = 0.82
			_env.fog_sky_affect = 0.66
			_weather_glow = 0.92
			_env.glow_bloom = 0.30
			_env.glow_hdr_threshold = 0.70
			_night_glow = 2.25

	var rainy: bool = resolved == "Rainy Night"
	var cloudy: bool = rainy or resolved == "Overcast Dusk"
	_sky_material.set_shader_parameter("cloud_density", 0.85 if cloudy else 0.38)
	_sky_material.set_shader_parameter("cloud_color", _env.fog_light_color.lightened(0.06 if rainy else 0.12))
	_sky_material.set_shader_parameter("disc_direction", _sun_light.transform.basis.z)
	_sky_material.set_shader_parameter("disc_color", _sun_light.light_color)
	_sky_material.set_shader_parameter("disc_energy", _sun_light.light_energy * (0.36 if cloudy else 2.3))
	_rain_particles.emitting = rainy
	_rain_particles.visible = rainy
	_lightning_light.visible = false
	_lightning_timer = 12.0
	set_process(rainy)
	apply_graphics_settings(_quality)
	if _city_generator != null:
		_city_generator.set_night_glow_strength(_night_glow)
		_city_generator.set_surface_wetness(_surface_wetness)

	if _game_events != null and not _applying_preset:
		_applying_preset = true
		_game_events.weather_changed.emit(resolved)
		_applying_preset = false

func get_directional_light() -> DirectionalLight3D:
	_ensure_nodes()
	return _sun_light

func get_environment() -> Environment:
	_ensure_nodes()
	return _env

func get_preset_names() -> PackedStringArray:
	return PackedStringArray(PRESET_NAMES)

func get_night_glow() -> float:
	return _night_glow

func get_current_preset() -> String:
	return _current_preset

func get_surface_wetness() -> float:
	return _surface_wetness

func apply_graphics_settings(settings: GraphicsSettings) -> void:
	_quality = settings
	if _env == null:
		return
	settings.apply_to_environment(_env, _weather_glow)
	var density: float = 0.35 + 0.325 * settings.quality_preset
	_rain_particles.amount_ratio = density

func _process(delta: float) -> void:
	var camera: Camera3D = get_viewport().get_camera_3d()
	if camera != null:
		_rain_particles.global_position = camera.global_position + Vector3.UP * 22.0
		_lightning_light.global_position = camera.global_position + Vector3(-65.0, 82.0, -78.0)
	_lightning_timer -= delta
	if _lightning_timer <= 0.0:
		_lightning_timer = randf_range(8.0, 20.0)
		_lightning_light.light_energy = randf_range(5.0, 12.0)
		_lightning_light.visible = true
	elif _lightning_light.visible:
		_lightning_light.light_energy = move_toward(_lightning_light.light_energy, 0.0, delta * 35.0)
		if _lightning_light.light_energy <= 0.01:
			_lightning_light.visible = false

func _on_external_weather_changed(preset_name: String) -> void:
	if _applying_preset:
		return
	if preset_name != _current_preset:
		_applying_preset = true
		apply_weather_preset(preset_name)
		_applying_preset = false

func _ensure_nodes() -> void:
	if _world_env == null:
		_world_env = WorldEnvironment.new()
		_world_env.name = "WorldEnvironment"
		_sky_material = ShaderMaterial.new()
		_sky_material.shader = preload("res://assets/shaders/atmosphere_sky.gdshader")
		var sky: Sky = Sky.new()
		sky.radiance_size = Sky.RADIANCE_SIZE_32
		sky.sky_material = _sky_material
		_env = Environment.new()
		_env.background_mode = Environment.BG_SKY
		_env.sky = sky
		_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		_env.tonemap_mode = Environment.TONE_MAPPER_ACES
		_env.tonemap_exposure = 1.08
		_env.tonemap_white = 3.2
		_env.adjustment_enabled = true
		_env.adjustment_brightness = 1.0
		_env.adjustment_contrast = 0.97
		_env.adjustment_saturation = 1.06
		_env.ssao_power = 1.35
		_world_env.environment = _env
		add_child(_world_env)

	if _sun_light == null:
		_sun_light = DirectionalLight3D.new()
		_sun_light.name = "SunDirectionalLight"
		_sun_light.shadow_enabled = true
		_sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		_sun_light.directional_shadow_max_distance = 220.0
		add_child(_sun_light)

	if _rain_particles == null:
		_rain_particles = _create_rain_particles()
		add_child(_rain_particles)
	if _lightning_light == null:
		_lightning_light = OmniLight3D.new()
		_lightning_light.name = "DistantLightning"
		_lightning_light.omni_range = 180.0
		_lightning_light.light_color = Color(0.58, 0.72, 1.0)
		_lightning_light.light_energy = 0.0
		_lightning_light.visible = false
		_lightning_light.position = Vector3(0.0, 80.0, -70.0)
		add_child(_lightning_light)

func _create_rain_particles() -> GPUParticles3D:
	var particles: GPUParticles3D = GPUParticles3D.new()
	particles.name = "RainParticles"
	particles.amount = 900
	particles.lifetime = 0.9
	particles.preprocess = 0.9
	particles.local_coords = false
	particles.visibility_aabb = AABB(Vector3(-54, -58, -54), Vector3(108, 64, 108))
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var process_material: ParticleProcessMaterial = ParticleProcessMaterial.new()
	process_material.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	process_material.emission_box_extents = Vector3(46.0, 2.0, 46.0)
	process_material.direction = Vector3(0.0, -1.0, 0.0)
	process_material.spread = 5.0
	process_material.initial_velocity_min = 34.0
	process_material.initial_velocity_max = 48.0
	process_material.gravity = Vector3(0.0, -18.0, 0.0)
	process_material.scale_min = 0.55
	process_material.scale_max = 1.1
	particles.process_material = process_material
	var streak: QuadMesh = QuadMesh.new()
	streak.size = Vector2(0.035, 1.7)
	var streak_material: StandardMaterial3D = StandardMaterial3D.new()
	streak_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	streak_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	streak_material.albedo_color = Color(0.52, 0.70, 1.0, 0.42)
	streak_material.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
	streak.material = streak_material
	particles.draw_pass_1 = streak
	particles.emitting = false
	return particles
