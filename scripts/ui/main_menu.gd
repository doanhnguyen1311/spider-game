class_name MainMenu
extends Control

## Stylized Crimson Weaver title screen with procedural 3D skyline backdrop,
## Continue/Play, New City + optional seed, live Settings modal, Controls card, and Quit.

const MAIN_GAME_SCENE: String = "res://scenes/main.tscn"
const SETTINGS_CFG_PATH: String = "user://settings.cfg"
const SAVE_CANDIDATE_PATHS: Array[String] = [
	"user://savegame.json",
	"user://save_data.json",
	"user://crimson_weaver_save.json",
	"user://save.json",
]
const WEATHER_PRESETS: Array[String] = EnvironmentController.PRESET_NAMES
const FPS_VALUES: Array[int] = [30, 60, 120, 0]

var _settings: GraphicsSettings = GraphicsSettings.new()
var _syncing_ui: bool = false
var _orbit_time: float = 0.0

var _skyline_backdrop: Control = null
var _skyline_viewport: SubViewport = null
var _skyline_cam: Camera3D = null
var _skyline_env: Environment = null
var _skyline_sky: ProceduralSkyMaterial = null
var _skyline_sun: DirectionalLight3D = null

var _status_label: Label = null
var _continue_btn: Button = null
var _new_city_btn: Button = null
var _seed_input: LineEdit = null
var _settings_btn: Button = null
var _quit_btn: Button = null
var _settings_modal: Control = null

var _preset_option: OptionButton = null
var _shadows_option: OptionButton = null
var _render_scale_slider: HSlider = null
var _render_scale_label: Label = null
var _msaa_option: OptionButton = null
var _fps_option: OptionButton = null
var _weather_option: OptionButton = null
var _sens_slider: HSlider = null
var _sens_label: Label = null
var _shake_toggle: CheckButton = null
var _master_slider: HSlider = null
var _master_label: Label = null
var _sfx_slider: HSlider = null
var _sfx_label: Label = null
var _ambience_slider: HSlider = null
var _ambience_label: Label = null


func _ready() -> void:
	if not DisplayServer.get_name().to_lower().contains("headless"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = false

	_load_settings()
	_resolve_nodes()
	_build_skyline_backdrop()
	_apply_styles()
	_build_controls_card()
	_build_settings_modal_controls()
	_sync_settings_to_ui()
	_apply_settings_live()
	_update_save_status()


func _process(delta: float) -> void:
	if _skyline_cam != null and is_instance_valid(_skyline_cam):
		_orbit_time += delta * 0.14
		var radius: float = 46.0
		var cam_pos: Vector3 = Vector3(cos(_orbit_time) * radius, 22.0 + sin(_orbit_time * 0.7) * 3.0, sin(_orbit_time) * radius)
		_skyline_cam.look_at_from_position(cam_pos, Vector3(0.0, 14.0, 0.0), Vector3.UP)


func _resolve_nodes() -> void:
	_skyline_backdrop = get_node_or_null("SkylineBackdrop") as Control
	if _skyline_backdrop != null and not _skyline_backdrop.draw.is_connected(_on_skyline_backdrop_draw):
		_skyline_backdrop.draw.connect(_on_skyline_backdrop_draw)
	_status_label = get_node_or_null("LayoutMargin/Columns/LeftColumn/MenuCard/VBox/StatusLabel") as Label
	_continue_btn = get_node_or_null("LayoutMargin/Columns/LeftColumn/MenuCard/VBox/ContinuePlayButton") as Button
	_new_city_btn = get_node_or_null("LayoutMargin/Columns/LeftColumn/MenuCard/VBox/NewCityRow/NewCityButton") as Button
	_seed_input = get_node_or_null("LayoutMargin/Columns/LeftColumn/MenuCard/VBox/NewCityRow/SeedInput") as LineEdit
	_settings_btn = get_node_or_null("LayoutMargin/Columns/LeftColumn/MenuCard/VBox/SettingsButton") as Button
	_quit_btn = get_node_or_null("LayoutMargin/Columns/LeftColumn/MenuCard/VBox/QuitButton") as Button
	_settings_modal = get_node_or_null("SettingsModal") as Control

	if _continue_btn != null and not _continue_btn.pressed.is_connected(_on_continue_pressed):
		_continue_btn.pressed.connect(_on_continue_pressed)
	if _new_city_btn != null and not _new_city_btn.pressed.is_connected(_on_new_city_pressed):
		_new_city_btn.pressed.connect(_on_new_city_pressed)
	if _settings_btn != null and not _settings_btn.pressed.is_connected(_on_open_settings_pressed):
		_settings_btn.pressed.connect(_on_open_settings_pressed)
	if _quit_btn != null and not _quit_btn.pressed.is_connected(_on_quit_pressed):
		_quit_btn.pressed.connect(_on_quit_pressed)

	var close_settings_btn: Button = get_node_or_null("SettingsModal/SettingsPanel/VBox/Footer/CloseSettingsBtn") as Button
	if close_settings_btn != null and not close_settings_btn.pressed.is_connected(_on_close_settings_pressed):
		close_settings_btn.pressed.connect(_on_close_settings_pressed)

	var reset_btn: Button = get_node_or_null("SettingsModal/SettingsPanel/VBox/Footer/ResetSettingsBtn") as Button
	if reset_btn != null and not reset_btn.pressed.is_connected(_on_reset_settings_pressed):
		reset_btn.pressed.connect(_on_reset_settings_pressed)


func _build_skyline_backdrop() -> void:
	if _skyline_backdrop != null:
		_skyline_backdrop.queue_redraw()
	if DisplayServer.get_name().to_lower().contains("headless"):
		return
	if _skyline_backdrop == null:
		return

	var container: SubViewportContainer = SubViewportContainer.new()
	container.name = "SkylineContainer"
	container.set_anchors_preset(Control.PRESET_FULL_RECT)
	container.stretch = true
	container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_skyline_backdrop.add_child(container)

	_skyline_viewport = SubViewport.new()
	_skyline_viewport.name = "SkylineViewport"
	_skyline_viewport.own_world_3d = true
	_skyline_viewport.handle_input_locally = false
	_skyline_viewport.size = Vector2i(1280, 720)
	_skyline_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	container.add_child(_skyline_viewport)

	var world: Node3D = Node3D.new()
	world.name = "MenuSkylineWorld"
	_skyline_viewport.add_child(world)

	_skyline_sky = ProceduralSkyMaterial.new()
	var sky: Sky = Sky.new()
	sky.sky_material = _skyline_sky
	_skyline_env = Environment.new()
	_skyline_env.background_mode = Environment.BG_SKY
	_skyline_env.sky = sky
	_skyline_env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	_skyline_env.glow_enabled = true
	_skyline_env.glow_intensity = 0.65
	_skyline_env.fog_enabled = true
	_skyline_env.fog_density = 0.008

	var world_env: WorldEnvironment = WorldEnvironment.new()
	world_env.environment = _skyline_env
	world.add_child(world_env)

	_skyline_sun = DirectionalLight3D.new()
	_skyline_sun.rotation_degrees = Vector3(-18.0, 38.0, 0.0)
	_skyline_sun.shadow_enabled = false
	world.add_child(_skyline_sun)

	_skyline_cam = Camera3D.new()
	_skyline_cam.fov = 56.0
	_skyline_cam.current = true
	world.add_child(_skyline_cam)

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 42026

	var tower_mat: StandardMaterial3D = StandardMaterial3D.new()
	tower_mat.albedo_color = Color(0.08, 0.09, 0.14)
	tower_mat.roughness = 0.72
	tower_mat.metallic = 0.25

	var beacon_mat: StandardMaterial3D = StandardMaterial3D.new()
	beacon_mat.albedo_color = Color(0.95, 0.22, 0.28)
	beacon_mat.emission_enabled = true
	beacon_mat.emission = Color(0.96, 0.24, 0.30)
	beacon_mat.emission_energy_multiplier = 2.4

	var ground_mesh: BoxMesh = BoxMesh.new()
	ground_mesh.size = Vector3(140.0, 1.0, 140.0)
	var ground: MeshInstance3D = MeshInstance3D.new()
	ground.mesh = ground_mesh
	ground.material_override = tower_mat
	ground.position = Vector3(0.0, -0.5, 0.0)
	world.add_child(ground)

	for gx: int in range(-3, 4):
		for gz: int in range(-3, 4):
			if abs(gx) <= 0 and abs(gz) <= 0:
				continue
			var h: float = rng.randf_range(12.0, 42.0)
			var w: float = rng.randf_range(5.5, 9.5)
			var d: float = rng.randf_range(5.5, 9.5)
			var bx: float = float(gx) * 13.0 + rng.randf_range(-1.5, 1.5)
			var bz: float = float(gz) * 13.0 + rng.randf_range(-1.5, 1.5)

			var bmesh: BoxMesh = BoxMesh.new()
			bmesh.size = Vector3(w, h, d)
			var inst: MeshInstance3D = MeshInstance3D.new()
			inst.mesh = bmesh
			inst.material_override = tower_mat
			inst.position = Vector3(bx, h * 0.5, bz)
			world.add_child(inst)

			if h > 28.0:
				var crown: BoxMesh = BoxMesh.new()
				crown.size = Vector3(w * 0.75, 0.35, d * 0.75)
				var crown_inst: MeshInstance3D = MeshInstance3D.new()
				crown_inst.mesh = crown
				crown_inst.material_override = beacon_mat
				crown_inst.position = Vector3(bx, h + 0.18, bz)
				world.add_child(crown_inst)


func _apply_styles() -> void:
	var menu_card: PanelContainer = get_node_or_null("LayoutMargin/Columns/LeftColumn/MenuCard") as PanelContainer
	if menu_card != null:
		menu_card.add_theme_stylebox_override(
			"panel",
			_make_style(Color(0.06, 0.06, 0.10, 0.86), Color(0.86, 0.20, 0.26, 0.85), 14, 22.0)
		)

	var controls_card: PanelContainer = get_node_or_null("LayoutMargin/Columns/RightColumn/ControlsCard") as PanelContainer
	if controls_card != null:
		controls_card.add_theme_stylebox_override(
			"panel",
			_make_style(Color(0.06, 0.07, 0.11, 0.82), Color(0.32, 0.38, 0.50, 0.65), 14, 18.0)
		)

	var settings_panel: PanelContainer = get_node_or_null("SettingsModal/SettingsPanel") as PanelContainer
	if settings_panel != null:
		settings_panel.add_theme_stylebox_override(
			"panel",
			_make_style(Color(0.06, 0.07, 0.11, 0.96), Color(0.86, 0.20, 0.26, 0.85), 14, 20.0)
		)

	if _continue_btn != null:
		var primary_style: StyleBoxFlat = _make_style(Color(0.68, 0.12, 0.18, 0.95), Color(1.0, 0.42, 0.48, 0.95), 8, 10.0)
		var hover_style: StyleBoxFlat = _make_style(Color(0.82, 0.16, 0.22, 0.98), Color(1.0, 0.72, 0.75, 0.98), 8, 10.0)
		_continue_btn.add_theme_stylebox_override("normal", primary_style)
		_continue_btn.add_theme_stylebox_override("hover", hover_style)


func _build_controls_card() -> void:
	var grid: GridContainer = get_node_or_null("LayoutMargin/Columns/RightColumn/ControlsCard/VBox/ControlsGrid") as GridContainer
	if grid == null:
		return
	for child: Node in grid.get_children():
		child.queue_free()

	var rows: Array[Array] = [
		["WASD", "Move / Wall Run"],
		["Mouse", "Look & Aim"],
		["Space", "Jump / Point Launch"],
		["Shift", "Sprint / Airborne Dive"],
		["RMB", "Web Swing"],
		["E", "Web Zip"],
		["LMB", "Melee Combo"],
		["T", "Web Strike"],
		["Q", "Dodge"],
		["R / MMB", "Web Shot"],
		["X", "Finisher"],
		["C / Ctrl", "Air Trick"],
		["F", "Start Mission"],
		["Esc / F3", "Pause / Debug"],
	]
	for entry: Array in rows:
		var key_lbl: Label = Label.new()
		key_lbl.text = str(entry[0])
		key_lbl.add_theme_color_override("font_color", Color(1.0, 0.56, 0.58))
		key_lbl.add_theme_font_size_override("font_size", 13)
		key_lbl.custom_minimum_size = Vector2(96.0, 0.0)
		grid.add_child(key_lbl)

		var desc_lbl: Label = Label.new()
		desc_lbl.text = str(entry[1])
		desc_lbl.add_theme_color_override("font_color", Color(0.86, 0.89, 0.95))
		desc_lbl.add_theme_font_size_override("font_size", 13)
		grid.add_child(desc_lbl)


func _build_settings_modal_controls() -> void:
	var grid: GridContainer = get_node_or_null("SettingsModal/SettingsPanel/VBox/Scroll/SettingsGrid") as GridContainer
	if grid == null:
		return
	for child: Node in grid.get_children():
		child.queue_free()

	_preset_option = _add_option_row(grid, "Graphics Preset", ["Low", "Medium", "High"])
	_preset_option.item_selected.connect(_on_preset_selected)

	_shadows_option = _add_option_row(grid, "Shadows", ["Off", "Low", "Medium", "High"])
	_shadows_option.item_selected.connect(_on_shadow_selected)

	var scale_res: Dictionary = _add_slider_row(grid, "Render Scale", 0.5, 1.0, 0.05)
	_render_scale_slider = scale_res["slider"] as HSlider
	_render_scale_label = scale_res["label"] as Label
	_render_scale_slider.value_changed.connect(_on_render_scale_changed)

	_msaa_option = _add_option_row(grid, "Anti-Aliasing (MSAA)", ["Off", "2x", "4x"])
	_msaa_option.item_selected.connect(_on_msaa_selected)

	_fps_option = _add_option_row(grid, "FPS Limit", ["30", "60", "120", "Unlimited"])
	_fps_option.item_selected.connect(_on_fps_selected)

	_weather_option = _add_option_row(grid, "Weather / Time", WEATHER_PRESETS)
	_weather_option.item_selected.connect(_on_weather_selected)

	var sens_res: Dictionary = _add_slider_row(grid, "Mouse Sensitivity", 0.2, 2.5, 0.05)
	_sens_slider = sens_res["slider"] as HSlider
	_sens_label = sens_res["label"] as Label
	_sens_slider.value_changed.connect(_on_sens_changed)

	_shake_toggle = _add_toggle_row(grid, "Camera Shake")
	_shake_toggle.toggled.connect(_on_shake_toggled)

	var master_res: Dictionary = _add_slider_row(grid, "Master Volume (dB)", -40.0, 6.0, 1.0)
	_master_slider = master_res["slider"] as HSlider
	_master_label = master_res["label"] as Label
	_master_slider.value_changed.connect(_on_master_vol_changed)

	var sfx_res: Dictionary = _add_slider_row(grid, "SFX Volume (dB)", -40.0, 6.0, 1.0)
	_sfx_slider = sfx_res["slider"] as HSlider
	_sfx_label = sfx_res["label"] as Label
	_sfx_slider.value_changed.connect(_on_sfx_vol_changed)

	var amb_res: Dictionary = _add_slider_row(grid, "Ambience Volume (dB)", -40.0, 6.0, 1.0)
	_ambience_slider = amb_res["slider"] as HSlider
	_ambience_label = amb_res["label"] as Label
	_ambience_slider.value_changed.connect(_on_ambience_vol_changed)


func _add_option_row(grid: GridContainer, label_text: String, items: Array) -> OptionButton:
	var lbl: Label = Label.new()
	lbl.text = label_text
	lbl.add_theme_color_override("font_color", Color(0.88, 0.90, 0.96))
	grid.add_child(lbl)

	var opt: OptionButton = OptionButton.new()
	opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for item: Variant in items:
		opt.add_item(str(item))
	grid.add_child(opt)
	return opt


func _add_slider_row(grid: GridContainer, label_text: String, min_v: float, max_v: float, step_v: float) -> Dictionary:
	var lbl: Label = Label.new()
	lbl.text = label_text
	lbl.add_theme_color_override("font_color", Color(0.88, 0.90, 0.96))
	grid.add_child(lbl)

	var hbox: HBoxContainer = HBoxContainer.new()
	hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.add_theme_constant_override("separation", 10)
	grid.add_child(hbox)

	var slider: HSlider = HSlider.new()
	slider.min_value = min_v
	slider.max_value = max_v
	slider.step = step_v
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hbox.add_child(slider)

	var val_lbl: Label = Label.new()
	val_lbl.custom_minimum_size = Vector2(56.0, 0.0)
	val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	val_lbl.add_theme_color_override("font_color", Color(0.75, 0.88, 1.0))
	hbox.add_child(val_lbl)

	return { "slider": slider, "label": val_lbl }


func _add_toggle_row(grid: GridContainer, label_text: String) -> CheckButton:
	var lbl: Label = Label.new()
	lbl.text = label_text
	lbl.add_theme_color_override("font_color", Color(0.88, 0.90, 0.96))
	grid.add_child(lbl)

	var toggle: CheckButton = CheckButton.new()
	toggle.text = "Enabled"
	grid.add_child(toggle)
	return toggle


func _sync_settings_to_ui() -> void:
	_syncing_ui = true
	if _preset_option != null:
		_preset_option.selected = clampi(_settings.quality_preset, 0, 2)
	if _shadows_option != null:
		_shadows_option.selected = clampi(_settings.shadow_quality, 0, 3)
	if _render_scale_slider != null:
		_render_scale_slider.value = clampf(_settings.render_scale, 0.5, 1.0)
	if _render_scale_label != null:
		_render_scale_label.text = "%.2fx" % _settings.render_scale
	if _msaa_option != null:
		_msaa_option.selected = clampi(_settings.msaa_mode, 0, 2)
	if _fps_option != null:
		var fps_idx: int = FPS_VALUES.find(_settings.max_fps)
		_fps_option.selected = fps_idx if fps_idx >= 0 else 1
	if _weather_option != null:
		var w_idx: int = WEATHER_PRESETS.find(_settings.weather_preset)
		_weather_option.selected = w_idx if w_idx >= 0 else 0
	if _sens_slider != null:
		_sens_slider.value = _settings.mouse_sensitivity
	if _sens_label != null:
		_sens_label.text = "%.2f" % _settings.mouse_sensitivity
	if _shake_toggle != null:
		_shake_toggle.button_pressed = _settings.camera_shake_enabled
	if _master_slider != null:
		_master_slider.value = _settings.master_volume_db
	if _master_label != null:
		_master_label.text = "%d dB" % roundi(_settings.master_volume_db)
	if _sfx_slider != null:
		_sfx_slider.value = _settings.sfx_volume_db
	if _sfx_label != null:
		_sfx_label.text = "%d dB" % roundi(_settings.sfx_volume_db)
	if _ambience_slider != null:
		_ambience_slider.value = _settings.ambience_volume_db
	if _ambience_label != null:
		_ambience_label.text = "%d dB" % roundi(_settings.ambience_volume_db)
	_syncing_ui = false


func _apply_settings_live() -> void:
	if _skyline_viewport != null:
		_settings.apply_to_viewport(_skyline_viewport, _skyline_sun)
	elif get_viewport() != null:
		_settings.apply_to_viewport(get_viewport())

	if AudioServer.get_bus_count() > 0:
		AudioServer.set_bus_volume_db(0, clampf(_settings.master_volume_db, -80.0, 6.0))

	_apply_skyline_weather(_settings.weather_preset)
	_save_settings()


func _apply_skyline_weather(preset: String) -> void:
	if _skyline_sky == null or _skyline_env == null or _skyline_sun == null:
		return
	match preset:
		"Rainy Night":
			_skyline_sky.sky_top_color = Color(0.015, 0.025, 0.055)
			_skyline_sky.sky_horizon_color = Color(0.10, 0.15, 0.24)
			_skyline_sun.light_color = Color(0.50, 0.64, 0.87)
			_skyline_sun.light_energy = 0.38
			_skyline_env.fog_light_color = Color(0.09, 0.13, 0.20)
		"Bright Noon":
			_skyline_sky.sky_top_color = Color(0.18, 0.48, 0.88)
			_skyline_sky.sky_horizon_color = Color(0.64, 0.80, 0.94)
			_skyline_sun.light_color = Color(1.0, 0.97, 0.92)
			_skyline_sun.light_energy = 1.6
			_skyline_env.fog_light_color = Color(0.68, 0.80, 0.92)
		"Overcast Dusk":
			_skyline_sky.sky_top_color = Color(0.14, 0.18, 0.26)
			_skyline_sky.sky_horizon_color = Color(0.42, 0.46, 0.54)
			_skyline_sun.light_color = Color(0.74, 0.80, 0.92)
			_skyline_sun.light_energy = 0.85
			_skyline_env.fog_light_color = Color(0.40, 0.45, 0.54)
		"Neon Night":
			_skyline_sky.sky_top_color = Color(0.02, 0.03, 0.09)
			_skyline_sky.sky_horizon_color = Color(0.14, 0.08, 0.22)
			_skyline_sun.light_color = Color(0.45, 0.58, 0.92)
			_skyline_sun.light_energy = 0.5
			_skyline_env.fog_light_color = Color(0.12, 0.10, 0.24)
		_:
			_skyline_sky.sky_top_color = Color(0.18, 0.24, 0.48)
			_skyline_sky.sky_horizon_color = Color(0.92, 0.40, 0.28)
			_skyline_sun.light_color = Color(1.0, 0.68, 0.44)
			_skyline_sun.light_energy = 1.45
			_skyline_env.fog_light_color = Color(0.84, 0.44, 0.34)


func _load_settings() -> void:
	_settings = SaveManager.load_settings(SETTINGS_CFG_PATH)


func _save_settings() -> void:
	SaveManager.save_settings(_settings, SETTINGS_CFG_PATH)


func _has_existing_save() -> bool:
	for path: String in SAVE_CANDIDATE_PATHS:
		if FileAccess.file_exists(path):
			return true
	if ResourceLoader.exists("res://scripts/core/save_manager.gd"):
		var sm_script: Script = ResourceLoader.load("res://scripts/core/save_manager.gd") as Script
		if sm_script != null:
			var sm: Variant = sm_script.new()
			if sm is Object and (sm as Object).has_method("has_save"):
				var res: bool = bool((sm as Object).call("has_save"))
				if sm is Node:
					(sm as Node).queue_free()
				return res
			if sm is Node:
				(sm as Node).queue_free()
	return false


func _update_save_status() -> void:
	var has_save: bool = _has_existing_save()
	if _status_label != null:
		_status_label.text = "Patrol save found — ready to continue" if has_save else "No save found — launch fresh patrol"
	if _continue_btn != null:
		_continue_btn.text = "Continue / Play"


func _on_continue_pressed() -> void:
	_save_settings()
	Engine.set_meta(&"load_save_on_start", true)
	if _seed_input != null and _seed_input.text.strip_edges().is_valid_int():
		Engine.set_meta(&"pending_city_seed", int(_seed_input.text.strip_edges()))
	_launch_main_scene()


func _on_new_city_pressed() -> void:
	_save_settings()
	var chosen_seed: int = randi_range(10000, 999999)
	if _seed_input != null:
		var raw: String = _seed_input.text.strip_edges()
		if raw.is_valid_int():
			chosen_seed = int(raw)
	Engine.set_meta(&"pending_city_seed", chosen_seed)
	Engine.set_meta(&"load_save_on_start", false)
	_launch_main_scene()


func _launch_main_scene() -> void:
	if get_tree() != null:
		get_tree().change_scene_to_file(MAIN_GAME_SCENE)


func _on_open_settings_pressed() -> void:
	if _settings_modal != null:
		_sync_settings_to_ui()
		_settings_modal.visible = true


func _on_close_settings_pressed() -> void:
	if _settings_modal != null:
		_settings_modal.visible = false
	_save_settings()


func _on_reset_settings_pressed() -> void:
	_settings = GraphicsSettings.new()
	_sync_settings_to_ui()
	_apply_settings_live()


func _on_quit_pressed() -> void:
	_save_settings()
	if get_tree() != null:
		get_tree().quit()


func _on_preset_selected(index: int) -> void:
	if _syncing_ui:
		return
	_settings.apply_preset(index)
	_sync_settings_to_ui()
	_apply_settings_live()


func _on_shadow_selected(index: int) -> void:
	if _syncing_ui:
		return
	_settings.shadow_quality = clampi(index, 0, 3)
	_apply_settings_live()


func _on_render_scale_changed(value: float) -> void:
	if _syncing_ui:
		return
	_settings.render_scale = clampf(value, 0.5, 1.0)
	if _render_scale_label != null:
		_render_scale_label.text = "%.2fx" % _settings.render_scale
	_apply_settings_live()


func _on_msaa_selected(index: int) -> void:
	if _syncing_ui:
		return
	_settings.msaa_mode = clampi(index, 0, 2)
	_apply_settings_live()


func _on_fps_selected(index: int) -> void:
	if _syncing_ui:
		return
	_settings.max_fps = FPS_VALUES[clampi(index, 0, FPS_VALUES.size() - 1)]
	_apply_settings_live()


func _on_weather_selected(index: int) -> void:
	if _syncing_ui:
		return
	_settings.weather_preset = WEATHER_PRESETS[clampi(index, 0, WEATHER_PRESETS.size() - 1)]
	_apply_settings_live()


func _on_sens_changed(value: float) -> void:
	if _syncing_ui:
		return
	_settings.mouse_sensitivity = clampf(value, 0.2, 2.5)
	if _sens_label != null:
		_sens_label.text = "%.2f" % _settings.mouse_sensitivity
	_apply_settings_live()


func _on_shake_toggled(toggled_on: bool) -> void:
	if _syncing_ui:
		return
	_settings.camera_shake_enabled = toggled_on
	_apply_settings_live()


func _on_master_vol_changed(value: float) -> void:
	if _syncing_ui:
		return
	_settings.master_volume_db = value
	if _master_label != null:
		_master_label.text = "%d dB" % roundi(value)
	_apply_settings_live()


func _on_sfx_vol_changed(value: float) -> void:
	if _syncing_ui:
		return
	_settings.sfx_volume_db = value
	if _sfx_label != null:
		_sfx_label.text = "%d dB" % roundi(value)
	_apply_settings_live()


func _on_ambience_vol_changed(value: float) -> void:
	if _syncing_ui:
		return
	_settings.ambience_volume_db = value
	if _ambience_label != null:
		_ambience_label.text = "%d dB" % roundi(value)
	_apply_settings_live()


func _on_skyline_backdrop_draw() -> void:
	if _skyline_backdrop == null:
		return
	var s: Vector2 = _skyline_backdrop.size
	if s.x <= 1.0 or s.y <= 1.0:
		return
	_skyline_backdrop.draw_rect(Rect2(Vector2.ZERO, s), Color(0.05, 0.03, 0.06, 1.0))
	var horizon_y: float = s.y * 0.68
	_skyline_backdrop.draw_rect(Rect2(0.0, horizon_y, s.x, s.y - horizon_y), Color(0.14, 0.04, 0.07, 0.75))
	var heights: PackedFloat32Array = PackedFloat32Array([0.38, 0.52, 0.28, 0.64, 0.45, 0.72, 0.34, 0.58, 0.48, 0.68, 0.32, 0.55, 0.42, 0.60])
	var count: int = heights.size()
	var bar_w: float = s.x / float(count)
	for i: int in range(count):
		var h: float = s.y * heights[i]
		var x: float = float(i) * bar_w
		var y: float = s.y - h
		_skyline_backdrop.draw_rect(Rect2(x, y, bar_w + 1.0, h), Color(0.08, 0.07, 0.11, 0.92))
		_skyline_backdrop.draw_rect(Rect2(x + 2.0, y, bar_w - 4.0, 3.0), Color(0.92, 0.20, 0.28, 0.65))


func _make_style(bg: Color, border: Color, radius: int, padding: float) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = padding
	sb.content_margin_right = padding
	sb.content_margin_top = padding
	sb.content_margin_bottom = padding
	return sb
