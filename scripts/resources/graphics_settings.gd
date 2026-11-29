class_name GraphicsSettings
extends Resource

## Configurable visual quality, shadow, AA, FPS cap, and audio preferences.

enum QualityPreset { LOW = 0, MEDIUM = 1, HIGH = 2 }

@export var quality_preset: int = QualityPreset.MEDIUM
@export var shadow_quality: int = 2 ## 0=Off, 1=Low, 2=Medium, 3=High
@export var render_scale: float = 0.85
@export var msaa_mode: int = 0 ## 0=Off, 1=2x, 2=4x
@export var max_fps: int = 60 ## 0 = Unlimited
@export var weather_preset: String = "Golden Sunset"
@export var mouse_sensitivity: float = 1.0
@export var camera_shake_enabled: bool = true
@export var master_volume_db: float = 0.0
@export var sfx_volume_db: float = 0.0
@export var ambience_volume_db: float = -3.0

func apply_preset(preset_index: int) -> void:
	quality_preset = clampi(preset_index, 0, 2)
	match quality_preset:
		QualityPreset.LOW:
			shadow_quality = 0
			render_scale = 0.75
			msaa_mode = 0
			max_fps = 60
		QualityPreset.MEDIUM:
			shadow_quality = 2
			render_scale = 0.85
			msaa_mode = 0
			max_fps = 60
		QualityPreset.HIGH:
			shadow_quality = 3
			render_scale = 1.0
			msaa_mode = 1
			max_fps = 60

func apply_to_viewport(viewport: Viewport, directional_light: DirectionalLight3D = null) -> void:
	if Engine.is_editor_hint():
		return
	Engine.max_fps = max_fps
	if viewport != null and not DisplayServer.get_name().to_lower().contains("headless"):
		viewport.scaling_3d_scale = clampf(render_scale, 0.5, 1.0)
		match msaa_mode:
			0:
				viewport.msaa_3d = Viewport.MSAA_DISABLED
			1:
				viewport.msaa_3d = Viewport.MSAA_2X
			_:
				viewport.msaa_3d = Viewport.MSAA_4X
	if directional_light != null:
		directional_light.directional_shadow_max_distance = 76.0 if shadow_quality <= 2 else 140.0
		directional_light.shadow_enabled = shadow_quality > 0
		directional_light.shadow_blur = 0.65 + 0.21 * shadow_quality
		if DisplayServer.get_name() != "headless":
			var filter_quality: RenderingServer.ShadowQuality = RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM if shadow_quality >= 3 else RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW
			RenderingServer.directional_soft_shadow_filter_set_quality(filter_quality)
		match shadow_quality:
			1:
				directional_light.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
			2:
				directional_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
			3:
				directional_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS

func apply_to_environment(environment: Environment, weather_glow: float = 0.45) -> void:
	if environment == null:
		return
	var rendered: bool = DisplayServer.get_name() != "headless"
	environment.ssao_enabled = rendered and quality_preset > QualityPreset.LOW and RenderingServer.get_current_rendering_method() == "forward_plus"
	environment.ssao_radius = 1.7 if quality_preset == QualityPreset.MEDIUM else 2.4
	environment.ssao_intensity = 1.1 if quality_preset == QualityPreset.MEDIUM else 1.65
	environment.glow_enabled = rendered and quality_preset > QualityPreset.LOW
	environment.glow_intensity = weather_glow * (0.72 if quality_preset == QualityPreset.MEDIUM else 1.0)
