class_name PauseMenu
extends CanvasLayer

## Dark-glass tabbed AAA pause overlay: Upgrades, Settings, Controls, Respawn, New City Seed, and Save & Quit.

const SKILL_DEFINITIONS: Array[Dictionary] = [
	{
		"id": &"swing_momentum",
		"name": "Swing Momentum",
		"description": "Boosts pendulum acceleration and release launch velocity.",
	},
	{
		"id": &"web_capacity",
		"name": "Web Capacity",
		"description": "Expands web-shot reserves and speeds up cartridge recharge.",
	},
	{
		"id": &"combat_mastery",
		"name": "Combat Mastery",
		"description": "Increases melee combo damage, finisher reach, and stun impact.",
	},
	{
		"id": &"focus_surge",
		"name": "Focus Surge",
		"description": "Generates extra Focus from hits, air tricks, and perfect dodges.",
	},
	{
		"id": &"suit_armor",
		"name": "Suit Armor",
		"description": "Reinforces maximum suit health and passive out-of-combat regen.",
	},
]

const WEATHER_PRESETS: Array[String] = EnvironmentController.PRESET_NAMES

const FPS_VALUES: Array[int] = [30, 60, 120, 0]
const SETTINGS_CFG_PATH: String = "user://settings.cfg"

var _events: GameEvents = null
var _progression: Node = null
var _settings: GraphicsSettings = null
var _callbacks: Dictionary = {}

var _syncing_ui: bool = false
var _skill_points_label: Label = null
var _upgrade_rows: Dictionary = {} # StringName -> Dictionary

var _upgrades_view: Control = null
var _settings_view: Control = null
var _controls_view: Control = null
var _seed_modal: Control = null
var _seed_input: LineEdit = null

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

var _tab_buttons: Array[Button] = []


func _ready() -> void:
	layer = 30
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	if _settings == null:
		_settings = GraphicsSettings.new()

	_resolve_and_build_ui()
	_sync_settings_to_ui()
	_refresh_upgrades_ui()
	_select_tab(0)


func setup(
	game_events: GameEvents,
	progression: Node,
	settings: GraphicsSettings,
	callbacks: Dictionary = {}
) -> void:
	_events = game_events
	_progression = progression
	_settings = settings if settings != null else GraphicsSettings.new()
	_callbacks = callbacks.duplicate()

	if _events != null:
		_connect_unique(_events.skill_upgraded, _on_progression_changed)
		_connect_unique(_events.level_up, _on_level_up)
		_connect_unique(_events.xp_gained, _on_xp_gained)

	_sync_settings_to_ui()
	_refresh_upgrades_ui()


func toggle_pause() -> void:
	set_paused_open(not visible)


func set_paused_open(open: bool) -> void:
	visible = open
	if get_tree() != null:
		get_tree().paused = open
	if not DisplayServer.get_name().to_lower().contains("headless"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if open else Input.MOUSE_MODE_CAPTURED
	if open:
		_refresh_upgrades_ui()
		_sync_settings_to_ui()
	elif _seed_modal != null:
		_seed_modal.visible = false


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"pause"):
		if _seed_modal != null and _seed_modal.visible:
			_seed_modal.visible = false
		else:
			toggle_pause()
		if get_viewport() != null:
			get_viewport().set_input_as_handled()


func _resolve_and_build_ui() -> void:
	var main_panel: PanelContainer = get_node_or_null("CenterWrap/MainPanel") as PanelContainer
	if main_panel != null:
		main_panel.add_theme_stylebox_override(
			"panel",
			_make_style(Color(0.06, 0.07, 0.11, 0.94), Color(0.82, 0.18, 0.25, 0.80), 14, 20.0)
		)
	var content_panel: PanelContainer = get_node_or_null("CenterWrap/MainPanel/RootVBox/BodyHBox/ContentPanel") as PanelContainer
	if content_panel != null:
		content_panel.add_theme_stylebox_override(
			"panel",
			_make_style(Color(0.04, 0.05, 0.08, 0.72), Color(0.24, 0.28, 0.36, 0.55), 10, 16.0)
		)

	_upgrades_view = get_node_or_null("CenterWrap/MainPanel/RootVBox/BodyHBox/ContentPanel/UpgradesView") as Control
	_settings_view = get_node_or_null("CenterWrap/MainPanel/RootVBox/BodyHBox/ContentPanel/SettingsView") as Control
	_controls_view = get_node_or_null("CenterWrap/MainPanel/RootVBox/BodyHBox/ContentPanel/ControlsView") as Control
	_seed_modal = get_node_or_null("SeedModal") as Control
	_seed_input = get_node_or_null("SeedModal/SeedPanel/VBox/SeedInput") as LineEdit

	var seed_panel: PanelContainer = get_node_or_null("SeedModal/SeedPanel") as PanelContainer
	if seed_panel != null:
		seed_panel.add_theme_stylebox_override(
			"panel",
			_make_style(Color(0.08, 0.09, 0.14, 0.98), Color(0.90, 0.22, 0.28, 0.90), 12, 20.0)
		)

	var resume_btn: Button = get_node_or_null("CenterWrap/MainPanel/RootVBox/HeaderBar/ResumeButton") as Button
	if resume_btn != null and not resume_btn.pressed.is_connected(_on_resume_pressed):
		resume_btn.pressed.connect(_on_resume_pressed)

	var upgrades_tab: Button = get_node_or_null("CenterWrap/MainPanel/RootVBox/BodyHBox/Sidebar/UpgradesTabBtn") as Button
	var settings_tab: Button = get_node_or_null("CenterWrap/MainPanel/RootVBox/BodyHBox/Sidebar/SettingsTabBtn") as Button
	var controls_tab: Button = get_node_or_null("CenterWrap/MainPanel/RootVBox/BodyHBox/Sidebar/ControlsTabBtn") as Button
	_tab_buttons = []
	if upgrades_tab != null:
		_tab_buttons.append(upgrades_tab)
		if not upgrades_tab.pressed.is_connected(_select_tab.bind(0)):
			upgrades_tab.pressed.connect(_select_tab.bind(0))
	if settings_tab != null:
		_tab_buttons.append(settings_tab)
		if not settings_tab.pressed.is_connected(_select_tab.bind(1)):
			settings_tab.pressed.connect(_select_tab.bind(1))
	if controls_tab != null:
		_tab_buttons.append(controls_tab)
		if not controls_tab.pressed.is_connected(_select_tab.bind(2)):
			controls_tab.pressed.connect(_select_tab.bind(2))

	var respawn_btn: Button = get_node_or_null("CenterWrap/MainPanel/RootVBox/BodyHBox/Sidebar/RespawnBtn") as Button
	if respawn_btn != null and not respawn_btn.pressed.is_connected(_on_respawn_pressed):
		respawn_btn.pressed.connect(_on_respawn_pressed)

	var new_seed_btn: Button = get_node_or_null("CenterWrap/MainPanel/RootVBox/BodyHBox/Sidebar/NewSeedBtn") as Button
	if new_seed_btn != null and not new_seed_btn.pressed.is_connected(_on_new_seed_modal_open):
		new_seed_btn.pressed.connect(_on_new_seed_modal_open)

	var quit_menu_btn: Button = get_node_or_null("CenterWrap/MainPanel/RootVBox/BodyHBox/Sidebar/QuitMenuBtn") as Button
	if quit_menu_btn != null and not quit_menu_btn.pressed.is_connected(_on_quit_to_menu_pressed):
		quit_menu_btn.pressed.connect(_on_quit_to_menu_pressed)

	var apply_seed_btn: Button = get_node_or_null("SeedModal/SeedPanel/VBox/BtnRow/ApplySeedBtn") as Button
	var random_seed_btn: Button = get_node_or_null("SeedModal/SeedPanel/VBox/BtnRow/RandomSeedBtn") as Button
	var cancel_seed_btn: Button = get_node_or_null("SeedModal/SeedPanel/VBox/BtnRow/CancelSeedBtn") as Button
	if apply_seed_btn != null and not apply_seed_btn.pressed.is_connected(_on_apply_seed_pressed):
		apply_seed_btn.pressed.connect(_on_apply_seed_pressed)
	if random_seed_btn != null and not random_seed_btn.pressed.is_connected(_on_random_seed_pressed):
		random_seed_btn.pressed.connect(_on_random_seed_pressed)
	if cancel_seed_btn != null and not cancel_seed_btn.pressed.is_connected(_on_cancel_seed_pressed):
		cancel_seed_btn.pressed.connect(_on_cancel_seed_pressed)

	_build_upgrades_tab()
	_build_settings_tab()
	_build_controls_tab()


func _build_upgrades_tab() -> void:
	if _upgrades_view == null:
		return
	_skill_points_label = get_node_or_null("CenterWrap/MainPanel/RootVBox/BodyHBox/ContentPanel/UpgradesView/HeaderRow/SkillPointsLabel") as Label
	var list_box: VBoxContainer = get_node_or_null("CenterWrap/MainPanel/RootVBox/BodyHBox/ContentPanel/UpgradesView/Scroll/UpgradesList") as VBoxContainer
	if list_box == null:
		return
	for child: Node in list_box.get_children():
		child.queue_free()
	_upgrade_rows.clear()

	for def: Dictionary in SKILL_DEFINITIONS:
		var skill_id: StringName = def["id"] as StringName
		var card: PanelContainer = PanelContainer.new()
		card.add_theme_stylebox_override(
			"panel",
			_make_style(Color(0.08, 0.10, 0.15, 0.88), Color(0.32, 0.36, 0.46, 0.65), 8, 12.0)
		)
		var hbox: HBoxContainer = HBoxContainer.new()
		hbox.add_theme_constant_override("separation", 12)
		card.add_child(hbox)

		var info_vbox: VBoxContainer = VBoxContainer.new()
		info_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hbox.add_child(info_vbox)

		var title_row: HBoxContainer = HBoxContainer.new()
		title_row.add_theme_constant_override("separation", 10)
		info_vbox.add_child(title_row)

		var name_lbl: Label = Label.new()
		name_lbl.text = str(def["name"])
		name_lbl.add_theme_font_size_override("font_size", 16)
		name_lbl.add_theme_color_override("font_color", Color(0.96, 0.96, 0.99))
		title_row.add_child(name_lbl)

		var tier_lbl: Label = Label.new()
		tier_lbl.text = "Tier 0 / 5"
		tier_lbl.add_theme_font_size_override("font_size", 13)
		tier_lbl.add_theme_color_override("font_color", Color(1.0, 0.82, 0.30))
		title_row.add_child(tier_lbl)

		var pips_row: HBoxContainer = HBoxContainer.new()
		pips_row.add_theme_constant_override("separation", 5)
		info_vbox.add_child(pips_row)
		var pips: Array[Panel] = []
		for i: int in range(5):
			var pip: Panel = Panel.new()
			pip.custom_minimum_size = Vector2(24.0, 7.0)
			pips_row.add_child(pip)
			pips.append(pip)

		var desc_lbl: Label = Label.new()
		desc_lbl.text = str(def["description"])
		desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc_lbl.add_theme_font_size_override("font_size", 12)
		desc_lbl.add_theme_color_override("font_color", Color(0.74, 0.78, 0.86))
		info_vbox.add_child(desc_lbl)

		var upgrade_btn: Button = Button.new()
		upgrade_btn.text = "Upgrade"
		upgrade_btn.custom_minimum_size = Vector2(110.0, 38.0)
		upgrade_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		upgrade_btn.pressed.connect(_on_upgrade_pressed.bind(skill_id))
		hbox.add_child(upgrade_btn)

		list_box.add_child(card)
		_upgrade_rows[skill_id] = {
			"tier_label": tier_lbl,
			"pips": pips,
			"button": upgrade_btn,
		}


func _build_settings_tab() -> void:
	if _settings_view == null:
		return
	var grid: GridContainer = get_node_or_null("CenterWrap/MainPanel/RootVBox/BodyHBox/ContentPanel/SettingsView/SettingsGrid") as GridContainer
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


func _build_controls_tab() -> void:
	if _controls_view == null:
		return
	var grid: GridContainer = get_node_or_null("CenterWrap/MainPanel/RootVBox/BodyHBox/ContentPanel/ControlsView/ControlsGrid") as GridContainer
	if grid == null:
		return
	for child: Node in grid.get_children():
		child.queue_free()

	var bindings: Array[Array] = [
		["WASD", "Move / Wall Run"],
		["Mouse", "Orbit Camera & Aim"],
		["Space", "Jump / Release Swing Boost"],
		["Left Shift", "Sprint / Airborne Dive"],
		["Right Mouse (RMB)", "Web Swing"],
		["E", "Web Zip to Target"],
		["Left Mouse (LMB)", "Melee Attack Combo"],
		["Q", "Dodge / Perfect Dodge"],
		["R / Middle Mouse", "Web Shot"],
		["X", "Finisher (Full Focus)"],
		["C / Ctrl", "Air Trick (+Focus / +XP)"],
		["F", "Start Nearby Mission"],
		["Esc", "Pause Menu"],
		["F3", "Toggle Debug Overlay"],
	]

	for entry: Array in bindings:
		var key_panel: PanelContainer = PanelContainer.new()
		key_panel.add_theme_stylebox_override(
			"panel",
			_make_style(Color(0.14, 0.16, 0.24, 0.92), Color(0.86, 0.24, 0.30, 0.70), 6, 8.0)
		)
		var key_lbl: Label = Label.new()
		key_lbl.text = str(entry[0])
		key_lbl.add_theme_color_override("font_color", Color(0.98, 0.96, 0.98))
		key_lbl.add_theme_font_size_override("font_size", 13)
		key_panel.add_child(key_lbl)
		grid.add_child(key_panel)

		var desc_lbl: Label = Label.new()
		desc_lbl.text = str(entry[1])
		desc_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		desc_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		desc_lbl.add_theme_color_override("font_color", Color(0.82, 0.86, 0.94))
		desc_lbl.add_theme_font_size_override("font_size", 14)
		grid.add_child(desc_lbl)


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
	if _settings == null:
		return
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


func _emit_settings_changed() -> void:
	if _settings == null:
		return
	if get_viewport() != null:
		_settings.apply_to_viewport(get_viewport())
	_save_settings_cfg()
	if _events != null:
		_events.graphics_settings_changed.emit(_settings)


func _save_settings_cfg() -> void:
	if _settings == null:
		return
	SaveManager.save_settings(_settings, SETTINGS_CFG_PATH)


func _refresh_upgrades_ui() -> void:
	var points: int = _get_skill_points()
	if _skill_points_label != null:
		_skill_points_label.text = "Skill Points: %d" % points

	for def: Dictionary in SKILL_DEFINITIONS:
		var skill_id: StringName = def["id"] as StringName
		if not _upgrade_rows.has(skill_id):
			continue
		var row: Dictionary = _upgrade_rows[skill_id] as Dictionary
		var tier: int = _get_skill_tier(skill_id)
		var max_tier: int = _get_skill_max_tier(skill_id)
		var can_up: bool = _can_upgrade(skill_id, points, tier, max_tier)

		var tier_lbl: Label = row["tier_label"] as Label
		if tier_lbl != null:
			tier_lbl.text = "MAXED (%d/%d)" % [tier, max_tier] if tier >= max_tier else "Tier %d / %d" % [tier, max_tier]

		var pips: Array = row["pips"] as Array
		for i: int in range(pips.size()):
			var pip: Panel = pips[i] as Panel
			if pip == null:
				continue
			pip.visible = i < max_tier
			var sb: StyleBoxFlat = StyleBoxFlat.new()
			sb.set_corner_radius_all(3)
			if i < tier:
				sb.bg_color = Color(0.95, 0.28, 0.34)
				sb.border_color = Color(1.0, 0.78, 0.35)
			else:
				sb.bg_color = Color(0.16, 0.18, 0.24)
				sb.border_color = Color(0.30, 0.34, 0.44)
			sb.set_border_width_all(1)
			pip.add_theme_stylebox_override("panel", sb)

		var btn: Button = row["button"] as Button
		if btn != null:
			btn.disabled = not can_up
			btn.text = "Maxed" if tier >= max_tier else "Upgrade"


func _get_skill_points() -> int:
	if _progression == null or not is_instance_valid(_progression):
		return 0
	if _progression.has_method("get_skill_points"):
		return int(_progression.call("get_skill_points"))
	return int(_safe_get(_progression, &"skill_points", 0))


func _get_skill_tier(skill_id: StringName) -> int:
	if _progression == null or not is_instance_valid(_progression):
		return 0
	if _progression.has_method("get_skill_tier"):
		return int(_progression.call("get_skill_tier", skill_id))
	if _progression.has_method("get_tier"):
		return int(_progression.call("get_tier", skill_id))
	var skills_var: Variant = _safe_get(_progression, &"skills", _safe_get(_progression, &"skill_tiers", {}))
	if skills_var is Dictionary:
		var d: Dictionary = skills_var as Dictionary
		if d.has(skill_id):
			return int(d[skill_id])
		if d.has(String(skill_id)):
			return int(d[String(skill_id)])
	return 0


func _get_skill_max_tier(skill_id: StringName) -> int:
	if _progression != null and is_instance_valid(_progression):
		if _progression.has_method("get_max_tier"):
			return maxi(1, int(_progression.call("get_max_tier", skill_id)))
		var max_var: Variant = _safe_get(_progression, &"max_skill_tier", 5)
		return maxi(1, int(max_var))
	return 5


func _can_upgrade(skill_id: StringName, points: int, tier: int, max_tier: int) -> bool:
	if _progression == null or not is_instance_valid(_progression):
		return false
	if _progression.has_method("can_upgrade_skill"):
		return bool(_progression.call("can_upgrade_skill", skill_id))
	if _progression.has_method("can_upgrade"):
		return bool(_progression.call("can_upgrade", skill_id))
	return points > 0 and tier < max_tier


func _on_upgrade_pressed(skill_id: StringName) -> void:
	_play_ui_click()
	if _progression == null or not is_instance_valid(_progression):
		return
	if _progression.has_method("upgrade_skill"):
		_progression.call("upgrade_skill", skill_id)
	elif _progression.has_method("try_upgrade_skill"):
		_progression.call("try_upgrade_skill", skill_id)
	elif _progression.has_method("purchase_upgrade"):
		_progression.call("purchase_upgrade", skill_id)
	_refresh_upgrades_ui()


func _select_tab(idx: int) -> void:
	_play_ui_click()
	if _upgrades_view != null:
		_upgrades_view.visible = (idx == 0)
	if _settings_view != null:
		_settings_view.visible = (idx == 1)
	if _controls_view != null:
		_controls_view.visible = (idx == 2)
	for i: int in range(_tab_buttons.size()):
		var btn: Button = _tab_buttons[i]
		if btn != null:
			btn.disabled = (i == idx)
	if idx == 0:
		_refresh_upgrades_ui()


func _on_resume_pressed() -> void:
	_play_ui_click()
	set_paused_open(false)


func _on_respawn_pressed() -> void:
	_play_ui_click()
	_invoke_callback(&"on_respawn")
	set_paused_open(false)


func _on_new_seed_modal_open() -> void:
	_play_ui_click()
	if _seed_modal != null:
		_seed_modal.visible = true
		if _seed_input != null and _seed_input.text.strip_edges().is_empty():
			_seed_input.text = str(randi_range(10000, 999999))
	else:
		_apply_new_seed_value(randi_range(10000, 999999))


func _on_random_seed_pressed() -> void:
	_play_ui_click()
	if _seed_input != null:
		_seed_input.text = str(randi_range(10000, 999999))


func _on_cancel_seed_pressed() -> void:
	_play_ui_click()
	if _seed_modal != null:
		_seed_modal.visible = false


func _on_apply_seed_pressed() -> void:
	_play_ui_click()
	var chosen_seed: int = randi_range(10000, 999999)
	if _seed_input != null:
		var txt: String = _seed_input.text.strip_edges()
		if txt.is_valid_int():
			chosen_seed = int(txt)
	if _seed_modal != null:
		_seed_modal.visible = false
	_apply_new_seed_value(chosen_seed)


func _apply_new_seed_value(seed_value: int) -> void:
	var cb_var: Variant = _callbacks.get(&"on_new_seed", _callbacks.get("on_new_seed", Callable()))
	if cb_var is Callable:
		var cb: Callable = cb_var as Callable
		if cb.is_valid():
			if cb.get_argument_count() >= 1:
				cb.call(seed_value)
			else:
				cb.call()
	elif _events != null:
		_events.city_seed_changed.emit(seed_value)
	set_paused_open(false)


func _on_quit_to_menu_pressed() -> void:
	_play_ui_click()
	_save_settings_cfg()
	_invoke_callback(&"on_save")
	var cb_var: Variant = _callbacks.get(&"on_quit_to_menu", _callbacks.get("on_quit_to_menu", Callable()))
	if get_tree() != null:
		get_tree().paused = false
	if not DisplayServer.get_name().to_lower().contains("headless"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if cb_var is Callable and (cb_var as Callable).is_valid():
		(cb_var as Callable).call()
	elif get_tree() != null:
		get_tree().change_scene_to_file("res://scenes/ui/main_menu.tscn")


func _invoke_callback(key: StringName) -> void:
	var cb_var: Variant = _callbacks.get(key, _callbacks.get(String(key), Callable()))
	if cb_var is Callable:
		var cb: Callable = cb_var as Callable
		if cb.is_valid():
			cb.call()


func _on_preset_selected(index: int) -> void:
	if _syncing_ui or _settings == null:
		return
	_play_ui_click()
	_settings.apply_preset(index)
	_sync_settings_to_ui()
	_emit_settings_changed()


func _on_shadow_selected(index: int) -> void:
	if _syncing_ui or _settings == null:
		return
	_settings.shadow_quality = clampi(index, 0, 3)
	_emit_settings_changed()


func _on_render_scale_changed(value: float) -> void:
	if _syncing_ui or _settings == null:
		return
	_settings.render_scale = clampf(value, 0.5, 1.0)
	if _render_scale_label != null:
		_render_scale_label.text = "%.2fx" % _settings.render_scale
	_emit_settings_changed()


func _on_msaa_selected(index: int) -> void:
	if _syncing_ui or _settings == null:
		return
	_settings.msaa_mode = clampi(index, 0, 2)
	_emit_settings_changed()


func _on_fps_selected(index: int) -> void:
	if _syncing_ui or _settings == null:
		return
	_settings.max_fps = FPS_VALUES[clampi(index, 0, FPS_VALUES.size() - 1)]
	_emit_settings_changed()


func _on_weather_selected(index: int) -> void:
	if _syncing_ui or _settings == null:
		return
	var preset: String = WEATHER_PRESETS[clampi(index, 0, WEATHER_PRESETS.size() - 1)]
	_settings.weather_preset = preset
	if _events != null:
		_events.weather_changed.emit(preset)
	_emit_settings_changed()


func _on_sens_changed(value: float) -> void:
	if _syncing_ui or _settings == null:
		return
	_settings.mouse_sensitivity = clampf(value, 0.2, 2.5)
	if _sens_label != null:
		_sens_label.text = "%.2f" % _settings.mouse_sensitivity
	_emit_settings_changed()


func _on_shake_toggled(toggled_on: bool) -> void:
	if _syncing_ui or _settings == null:
		return
	_settings.camera_shake_enabled = toggled_on
	_emit_settings_changed()


func _on_master_vol_changed(value: float) -> void:
	if _syncing_ui or _settings == null:
		return
	_settings.master_volume_db = value
	if _master_label != null:
		_master_label.text = "%d dB" % roundi(value)
	_emit_settings_changed()


func _on_sfx_vol_changed(value: float) -> void:
	if _syncing_ui or _settings == null:
		return
	_settings.sfx_volume_db = value
	if _sfx_label != null:
		_sfx_label.text = "%d dB" % roundi(value)
	_emit_settings_changed()


func _on_ambience_vol_changed(value: float) -> void:
	if _syncing_ui or _settings == null:
		return
	_settings.ambience_volume_db = value
	if _ambience_label != null:
		_ambience_label.text = "%d dB" % roundi(value)
	_emit_settings_changed()


func _on_progression_changed(_skill_id: StringName, _new_tier: int) -> void:
	_refresh_upgrades_ui()


func _on_level_up(_new_level: int, _skill_points: int) -> void:
	_refresh_upgrades_ui()


func _on_xp_gained(_amount: int, _total_xp: int, _level: int) -> void:
	_refresh_upgrades_ui()


func _play_ui_click() -> void:
	if _events != null:
		_events.sfx_requested.emit(&"ui_click", Vector3.ZERO, false)


func _connect_unique(sig: Signal, callable: Callable) -> void:
	if not sig.is_connected(callable):
		sig.connect(callable)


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


func _safe_get(obj: Object, prop: StringName, fallback: Variant) -> Variant:
	if obj == null or not is_instance_valid(obj):
		return fallback
	for prop_dict: Dictionary in obj.get_property_list():
		if StringName(str(prop_dict.get("name", ""))) == prop:
			return obj.get(prop)
	return fallback
