class_name GameHUD
extends CanvasLayer

## Full gameplay HUD: speed lines, damage & spider-sense feedback, dynamic reticle,
## screen-space zip lock, compass + mission beacons, vitals, telemetry, and combo/toast popups.

const SPEED_LINE_MIN: float = 18.0
const SPEED_LINE_MAX: float = 45.0
const SPEED_LINE_MAX_INTENSITY: float = 0.85
const COMPASS_FOV_DEG: float = 130.0
const BEACON_INTERACT_DISTANCE: float = 7.0

var _events: GameEvents = null
var _player: Node = null
var _combat: Node = null
var _missions: Node = null
var _progression: Node = null

var _speed_lines_rect: ColorRect = null
var _speed_lines_mat: ShaderMaterial = null
var _damage_vignette: TextureRect = null
var _reticle_canvas: Control = null
var _compass_canvas: Control = null

var _finisher_prompt: PanelContainer = null
var _finisher_label: Label = null
var _interact_prompt: PanelContainer = null
var _interact_label: Label = null

var _objective_panel: PanelContainer = null
var _mission_title_label: Label = null
var _objective_label: Label = null
var _progress_bar: ProgressBar = null
var _progress_count_label: Label = null
var _timer_label: Label = null

var _toast_banner: PanelContainer = null
var _toast_title_label: Label = null
var _toast_subtitle_label: Label = null

var _level_label: Label = null
var _xp_bar: ProgressBar = null
var _xp_label: Label = null
var _health_bar: ProgressBar = null
var _health_value_label: Label = null
var _focus_bar: ProgressBar = null
var _focus_value_label: Label = null
var _focus_fill_style: StyleBoxFlat = null
var _web_pips: Array[Panel] = []
var _web_recharge_bar: ProgressBar = null

var _speed_kmh_label: Label = null
var _speed_ms_label: Label = null
var _state_label: Label = null

var _combo_label: Label = null
var _trick_popup_label: Label = null
var _dodge_popup_label: Label = null

var _current_speed: float = 0.0
var _speed_line_intensity: float = 0.0
var _damage_flash: float = 0.0
var _spider_sense_timer: float = 0.0
var _spider_sense_duration: float = 1.1
var _spider_sense_origin: Vector3 = Vector3.ZERO

var _current_hp: float = 100.0
var _max_hp: float = 100.0
var _current_focus: float = 0.0
var _max_focus: float = 100.0
var _web_charges: int = 5
var _web_max_charges: int = 5
var _web_recharge_ratio: float = 0.0
var _level: int = 1
var _total_xp: int = 0
var _xp_into_level: int = 0
var _xp_for_next: int = 100

var _swing_ready: bool = false
var _swing_probe_timer: float = 0.0
var _has_zip_screen_pos: bool = false
var _zip_screen_pos: Vector2 = Vector2.ZERO
var _finisher_ready: bool = false

var _active_mission_id: String = ""
var _active_mission_title: String = ""
var _active_objective: String = ""
var _active_progress: int = 0
var _active_total: int = 0
var _active_time_left: float = -1.0

var _known_beacons: Dictionary = {} # mission_id -> { "title": String, "type": StringName, "position": Vector3 }
var _nearby_beacon_title: String = ""

var _combo_count: int = 0
var _combo_timer: float = 0.0
var _trick_timer: float = 0.0
var _dodge_timer: float = 0.0
var _toast_timer: float = 0.0
var _pulse_phase: float = 0.0


func _ready() -> void:
	layer = 10
	_resolve_nodes()
	_apply_styles()
	_refresh_vitals_ui()
	_refresh_objective_ui()


func setup(
	game_events: GameEvents,
	target_player: Node,
	combat_ctrl: Node,
	mission_mgr: Node,
	progression: Node
) -> void:
	_events = game_events
	_player = target_player
	_combat = combat_ctrl
	_missions = mission_mgr
	_progression = progression

	_resolve_nodes()
	_connect_events()
	_pull_initial_state()
	_refresh_vitals_ui()
	_refresh_objective_ui()


func _process(delta: float) -> void:
	_pulse_phase += delta

	_update_player_telemetry(delta)
	_update_speed_lines(delta)
	_update_feedback_timers(delta)
	_update_reticle_state(delta)
	_update_beacon_proximity()

	if _reticle_canvas != null:
		_reticle_canvas.queue_redraw()
	if _compass_canvas != null:
		_compass_canvas.queue_redraw()


func _resolve_nodes() -> void:
	_speed_lines_rect = get_node_or_null("SpeedLines") as ColorRect
	if _speed_lines_rect != null:
		_speed_lines_mat = _speed_lines_rect.material as ShaderMaterial
	_damage_vignette = get_node_or_null("DamageVignette") as TextureRect
	_reticle_canvas = get_node_or_null("ReticleCanvas") as Control
	if _reticle_canvas != null and not _reticle_canvas.draw.is_connected(_on_reticle_draw):
		_reticle_canvas.draw.connect(_on_reticle_draw)

	_compass_canvas = get_node_or_null("TopArea/CompassPanel/CompassCanvas") as Control
	if _compass_canvas != null and not _compass_canvas.draw.is_connected(_on_compass_draw):
		_compass_canvas.draw.connect(_on_compass_draw)

	_finisher_prompt = get_node_or_null("CenterPrompts/FinisherPrompt") as PanelContainer
	_finisher_label = get_node_or_null("CenterPrompts/FinisherPrompt/FinisherLabel") as Label
	_interact_prompt = get_node_or_null("CenterPrompts/InteractPrompt") as PanelContainer
	_interact_label = get_node_or_null("CenterPrompts/InteractPrompt/InteractLabel") as Label

	_objective_panel = get_node_or_null("TopArea/ObjectivePanel") as PanelContainer
	_mission_title_label = get_node_or_null("TopArea/ObjectivePanel/VBox/MissionTitleLabel") as Label
	_objective_label = get_node_or_null("TopArea/ObjectivePanel/VBox/ObjectiveLabel") as Label
	_progress_bar = get_node_or_null("TopArea/ObjectivePanel/VBox/ProgressRow/ProgressBar") as ProgressBar
	_progress_count_label = get_node_or_null("TopArea/ObjectivePanel/VBox/ProgressRow/ProgressCountLabel") as Label
	_timer_label = get_node_or_null("TopArea/ObjectivePanel/VBox/ProgressRow/TimerLabel") as Label

	_toast_banner = get_node_or_null("TopArea/ToastBanner") as PanelContainer
	_toast_title_label = get_node_or_null("TopArea/ToastBanner/VBox/ToastTitleLabel") as Label
	_toast_subtitle_label = get_node_or_null("TopArea/ToastBanner/VBox/ToastSubtitleLabel") as Label

	_level_label = get_node_or_null("VitalsPanel/VBox/LevelRow/LevelLabel") as Label
	_xp_bar = get_node_or_null("VitalsPanel/VBox/LevelRow/XpBar") as ProgressBar
	_xp_label = get_node_or_null("VitalsPanel/VBox/LevelRow/XpLabel") as Label
	_health_bar = get_node_or_null("VitalsPanel/VBox/HealthRow/HealthBar") as ProgressBar
	_health_value_label = get_node_or_null("VitalsPanel/VBox/HealthRow/HealthValueLabel") as Label
	_focus_bar = get_node_or_null("VitalsPanel/VBox/FocusRow/FocusBar") as ProgressBar
	_focus_value_label = get_node_or_null("VitalsPanel/VBox/FocusRow/FocusValueLabel") as Label
	_web_recharge_bar = get_node_or_null("VitalsPanel/VBox/WebRow/WebRechargeBar") as ProgressBar

	_web_pips.clear()
	for i: int in range(5):
		var pip: Panel = get_node_or_null("VitalsPanel/VBox/WebRow/PipsBox/WebPip%d" % i) as Panel
		if pip != null:
			_web_pips.append(pip)

	_speed_kmh_label = get_node_or_null("TelemetryPanel/VBox/SpeedRow/SpeedKmhLabel") as Label
	_speed_ms_label = get_node_or_null("TelemetryPanel/VBox/SpeedRow/SpeedMsLabel") as Label
	_state_label = get_node_or_null("TelemetryPanel/VBox/StateLabel") as Label

	_combo_label = get_node_or_null("StylePopupBox/ComboLabel") as Label
	_trick_popup_label = get_node_or_null("StylePopupBox/TrickPopupLabel") as Label
	_dodge_popup_label = get_node_or_null("StylePopupBox/DodgePopupLabel") as Label


func _apply_styles() -> void:
	if _damage_vignette != null:
		var grad: Gradient = Gradient.new()
		grad.colors = PackedColorArray([
			Color(0.95, 0.08, 0.14, 0.0),
			Color(0.95, 0.08, 0.14, 0.0),
			Color(0.90, 0.05, 0.10, 0.85),
		])
		grad.offsets = PackedFloat32Array([0.0, 0.56, 1.0])
		var radial: GradientTexture2D = GradientTexture2D.new()
		radial.gradient = grad
		radial.fill = GradientTexture2D.FILL_RADIAL
		radial.fill_from = Vector2(0.5, 0.5)
		radial.fill_to = Vector2(1.0, 1.0)
		radial.width = 256
		radial.height = 256
		_damage_vignette.texture = radial
		_damage_vignette.modulate = Color(1.0, 1.0, 1.0, 0.0)

	var glass_panel: StyleBoxFlat = _make_panel_style(Color(0.06, 0.07, 0.11, 0.78), Color(0.75, 0.16, 0.22, 0.65), 10)
	var compass_panel: PanelContainer = get_node_or_null("TopArea/CompassPanel") as PanelContainer
	if compass_panel != null:
		compass_panel.add_theme_stylebox_override("panel", glass_panel)
	if _objective_panel != null:
		_objective_panel.add_theme_stylebox_override("panel", glass_panel)
	if _toast_banner != null:
		var toast_style: StyleBoxFlat = _make_panel_style(Color(0.08, 0.08, 0.13, 0.90), Color(1.0, 0.78, 0.25, 0.85), 10)
		_toast_banner.add_theme_stylebox_override("panel", toast_style)
		_toast_banner.visible = false

	var vitals_panel: PanelContainer = get_node_or_null("VitalsPanel") as PanelContainer
	if vitals_panel != null:
		vitals_panel.add_theme_stylebox_override("panel", glass_panel)
	var telemetry_panel: PanelContainer = get_node_or_null("TelemetryPanel") as PanelContainer
	if telemetry_panel != null:
		telemetry_panel.add_theme_stylebox_override("panel", glass_panel)

	if _finisher_prompt != null:
		_finisher_prompt.add_theme_stylebox_override(
			"panel",
			_make_panel_style(Color(0.18, 0.05, 0.07, 0.88), Color(1.0, 0.80, 0.22, 0.95), 8)
		)
		_finisher_prompt.visible = false
	if _interact_prompt != null:
		_interact_prompt.add_theme_stylebox_override(
			"panel",
			_make_panel_style(Color(0.06, 0.10, 0.16, 0.86), Color(0.35, 0.84, 1.0, 0.90), 8)
		)
		_interact_prompt.visible = false

	_style_bar(_health_bar, Color(0.88, 0.16, 0.22), Color(0.14, 0.10, 0.13, 0.90))
	_focus_fill_style = _style_bar(_focus_bar, Color(0.24, 0.78, 0.96), Color(0.10, 0.12, 0.16, 0.90))
	_style_bar(_xp_bar, Color(0.65, 0.42, 0.96), Color(0.10, 0.10, 0.15, 0.90))
	_style_bar(_web_recharge_bar, Color(0.90, 0.94, 1.0), Color(0.12, 0.14, 0.18, 0.90))
	_style_bar(_progress_bar, Color(0.95, 0.30, 0.34), Color(0.12, 0.12, 0.16, 0.90))

	if _combo_label != null:
		_combo_label.visible = false
	if _trick_popup_label != null:
		_trick_popup_label.visible = false
	if _dodge_popup_label != null:
		_dodge_popup_label.visible = false


func _make_panel_style(bg: Color, border: Color, radius: int) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = 12.0
	sb.content_margin_right = 12.0
	sb.content_margin_top = 8.0
	sb.content_margin_bottom = 8.0
	return sb


func _style_bar(bar: ProgressBar, fill_color: Color, bg_color: Color) -> StyleBoxFlat:
	if bar == null:
		return null
	var bg: StyleBoxFlat = StyleBoxFlat.new()
	bg.bg_color = bg_color
	bg.set_corner_radius_all(4)
	var fill: StyleBoxFlat = StyleBoxFlat.new()
	fill.bg_color = fill_color
	fill.set_corner_radius_all(4)
	bar.add_theme_stylebox_override("background", bg)
	bar.add_theme_stylebox_override("fill", fill)
	return fill


func _connect_events() -> void:
	if _events == null:
		return
	_connect_unique(_events.movement_state_changed, _on_movement_state_changed)
	_connect_unique(_events.player_speed_updated, _on_player_speed_updated)
	_connect_unique(_events.trick_performed, _on_trick_performed)
	_connect_unique(_events.player_health_changed, _on_player_health_changed)
	_connect_unique(_events.player_focus_changed, _on_player_focus_changed)
	_connect_unique(_events.player_web_ammo_changed, _on_player_web_ammo_changed)
	_connect_unique(_events.player_damaged, _on_player_damaged)
	_connect_unique(_events.combo_updated, _on_combo_updated)
	_connect_unique(_events.dodge_performed, _on_dodge_performed)
	_connect_unique(_events.finisher_performed, _on_finisher_performed)
	_connect_unique(_events.spider_sense_triggered, _on_spider_sense_triggered)
	_connect_unique(_events.mission_available, _on_mission_available)
	_connect_unique(_events.mission_started, _on_mission_started)
	_connect_unique(_events.mission_progress, _on_mission_progress)
	_connect_unique(_events.mission_completed, _on_mission_completed)
	_connect_unique(_events.mission_failed, _on_mission_failed)
	_connect_unique(_events.xp_gained, _on_xp_gained)
	_connect_unique(_events.level_up, _on_level_up)
	_connect_unique(_events.toast_requested, _on_toast_requested)


func _connect_unique(sig: Signal, callable: Callable) -> void:
	if not sig.is_connected(callable):
		sig.connect(callable)


func _pull_initial_state() -> void:
	if _player != null:
		var state_val: Variant = _safe_get(_player, &"current_state_name", &"Idle")
		if _state_label != null:
			_state_label.text = String(state_val).to_upper()

	if _combat != null:
		_current_hp = float(_safe_get(_combat, &"current_health", _safe_get(_combat, &"health", _current_hp)))
		_max_hp = float(_safe_get(_combat, &"max_health", _max_hp))
		_current_focus = float(_safe_get(_combat, &"current_focus", _safe_get(_combat, &"focus", _current_focus)))
		_max_focus = float(_safe_get(_combat, &"max_focus", _max_focus))
		_web_charges = int(_safe_get(_combat, &"web_charges", _web_charges))
		_web_max_charges = int(_safe_get(_combat, &"max_web_charges", _web_max_charges))

	if _progression != null:
		_level = int(_safe_get(_progression, &"level", 1))
		_total_xp = int(_safe_get(_progression, &"total_xp", _safe_get(_progression, &"xp", 0)))
		if _progression.has_method("get_xp_progress_info"):
			var info_var: Variant = _progression.call("get_xp_progress_info")
			if info_var is Dictionary:
				var info: Dictionary = info_var
				_xp_into_level = int(info.get("current", 0))
				_xp_for_next = maxi(1, int(info.get("required", 100)))
		elif _progression.has_method("get_xp_to_next_level"):
			_xp_for_next = maxi(1, int(_progression.call("get_xp_to_next_level")))
			_xp_into_level = int(_safe_get(_progression, &"current_level_xp", _total_xp % _xp_for_next))

	if _missions != null:
		if _missions.has_method("get_available_missions"):
			var list_var: Variant = _missions.call("get_available_missions")
			if list_var is Array:
				for item: Variant in list_var:
					if item is Dictionary:
						var d: Dictionary = item
						var mid: String = str(d.get("id", d.get("mission_id", "")))
						var mpos: Variant = d.get("position", Vector3.ZERO)
						if not mid.is_empty() and mpos is Vector3:
							_known_beacons[mid] = {
								"title": str(d.get("title", "Mission")),
								"type": StringName(str(d.get("type", "patrol"))),
								"position": mpos as Vector3,
							}


func _update_player_telemetry(delta: float) -> void:
	if _player == null or not is_instance_valid(_player):
		return
	var vel_var: Variant = _safe_get(_player, &"velocity", Vector3.ZERO)
	if vel_var is Vector3:
		_current_speed = (vel_var as Vector3).length()
	var state_var: Variant = _safe_get(_player, &"current_state_name", &"Idle")
	if _state_label != null:
		_state_label.text = _format_state_name(String(state_var))

	if _speed_kmh_label != null:
		var kmh: int = roundi(_current_speed * 3.6)
		_speed_kmh_label.text = "%d km/h" % kmh
	if _speed_ms_label != null:
		_speed_ms_label.text = "%.1f m/s" % _current_speed
	var _unused: float = delta


func _format_state_name(raw: String) -> String:
	match raw:
		"WallRunning":
			return "WALL RUN"
		"WallClimbing":
			return "WALL CLIMB"
		"WebZipping":
			return "WEB ZIP"
		_:
			return raw.to_upper()


func _update_speed_lines(delta: float) -> void:
	var target: float = 0.0
	if _current_speed > SPEED_LINE_MIN:
		var t: float = clampf(
			(_current_speed - SPEED_LINE_MIN) / (SPEED_LINE_MAX - SPEED_LINE_MIN),
			0.0,
			1.0
		)
		target = t * SPEED_LINE_MAX_INTENSITY
	_speed_line_intensity = lerpf(_speed_line_intensity, target, 1.0 - exp(-9.0 * delta))
	if _speed_lines_mat != null:
		_speed_lines_mat.set_shader_parameter("intensity", _speed_line_intensity)


func _update_feedback_timers(delta: float) -> void:
	if _damage_flash > 0.0:
		_damage_flash = maxf(0.0, _damage_flash - delta * 2.4)
		if _damage_vignette != null:
			_damage_vignette.modulate = Color(1.0, 1.0, 1.0, _damage_flash)

	if _spider_sense_timer > 0.0:
		_spider_sense_timer = maxf(0.0, _spider_sense_timer - delta)

	if _combo_timer > 0.0:
		_combo_timer = maxf(0.0, _combo_timer - delta)
		if _combo_timer <= 0.0 and _combo_label != null:
			_combo_label.visible = false
	elif _combo_label != null and _combo_label.visible and _combo_count <= 0:
		_combo_label.visible = false

	if _trick_timer > 0.0:
		_trick_timer = maxf(0.0, _trick_timer - delta)
		if _trick_popup_label != null:
			_trick_popup_label.modulate.a = clampf(_trick_timer * 2.0, 0.0, 1.0)
			if _trick_timer <= 0.0:
				_trick_popup_label.visible = false

	if _dodge_timer > 0.0:
		_dodge_timer = maxf(0.0, _dodge_timer - delta)
		if _dodge_popup_label != null:
			_dodge_popup_label.modulate.a = clampf(_dodge_timer * 2.2, 0.0, 1.0)
			if _dodge_timer <= 0.0:
				_dodge_popup_label.visible = false

	if _toast_timer > 0.0:
		_toast_timer = maxf(0.0, _toast_timer - delta)
		if _toast_banner != null:
			_toast_banner.modulate.a = clampf(_toast_timer * 1.8, 0.0, 1.0)
			if _toast_timer <= 0.0:
				_toast_banner.visible = false

	# Pulse Focus Bar glow when full
	if _focus_fill_style != null:
		if _max_focus > 0.0 and _current_focus >= _max_focus - 0.01:
			var pulse: float = 0.5 + 0.5 * sin(_pulse_phase * 7.5)
			_focus_fill_style.bg_color = Color(1.0, 0.80 + 0.14 * pulse, 0.18 + 0.18 * pulse)
		else:
			_focus_fill_style.bg_color = Color(0.24, 0.78, 0.96)


func _update_reticle_state(delta: float) -> void:
	_has_zip_screen_pos = false
	var cam: Camera3D = get_viewport().get_camera_3d() if get_viewport() != null else null

	if _player != null and is_instance_valid(_player):
		var is_swinging_val: bool = bool(_safe_get(_player, &"is_swinging", false))
		_swing_probe_timer -= delta
		if is_swinging_val:
			_swing_ready = true
		elif _swing_probe_timer <= 0.0:
			_swing_probe_timer = 0.1
			_swing_ready = _probe_swing_ready()

		var has_zip: bool = bool(_safe_get(_player, &"has_zip_target", false))
		if has_zip and cam != null:
			var zip_pos_var: Variant = _safe_get(_player, &"current_zip_target", Vector3.ZERO)
			if zip_pos_var is Vector3:
				var zip_world: Vector3 = zip_pos_var as Vector3
				if not cam.is_position_behind(zip_world):
					_zip_screen_pos = cam.unproject_position(zip_world)
					_has_zip_screen_pos = true

	_finisher_ready = _check_finisher_ready()
	if _finisher_prompt != null:
		_finisher_prompt.visible = _finisher_ready


func _probe_swing_ready() -> bool:
	if _player == null or not (_player is Node3D):
		return false
	var p3d: Node3D = _player as Node3D
	var swing_ctrl: Node = _safe_get(_player, &"swing_controller", null) as Node
	if swing_ctrl == null or not swing_ctrl.has_method("find_anchor"):
		return false
	var world_3d: World3D = p3d.get_world_3d()
	if world_3d == null or world_3d.direct_space_state == null:
		return false
	var aim: Vector3 = Vector3.FORWARD
	if _player.has_method("get_aim_forward_flat"):
		var aim_var: Variant = _player.call("get_aim_forward_flat")
		if aim_var is Vector3:
			aim = aim_var as Vector3
	var exclude: Array[RID] = []
	if _player is CollisionObject3D:
		exclude.append((_player as CollisionObject3D).get_rid())
	var res_var: Variant = swing_ctrl.call(
		"find_anchor",
		p3d.global_position + Vector3(0.0, 1.2, 0.0),
		aim,
		world_3d.direct_space_state,
		exclude
	)
	if res_var is Dictionary:
		return bool((res_var as Dictionary).get("found", false))
	return false


func _check_finisher_ready() -> bool:
	var focus_full: bool = _max_focus > 0.0 and _current_focus >= _max_focus - 0.5
	if _combat == null or not is_instance_valid(_combat):
		return false
	if _combat.has_method("can_perform_finisher"):
		return bool(_combat.call("can_perform_finisher"))
	if _combat.has_method("can_finisher"):
		return bool(_combat.call("can_finisher"))
	if _combat.has_method("is_finisher_ready"):
		return bool(_combat.call("is_finisher_ready"))

	var target: Variant = null
	if _combat.has_method("get_finisher_target"):
		target = _combat.call("get_finisher_target")
	elif _combat.has_method("get_locked_target"):
		target = _combat.call("get_locked_target")
	else:
		target = _safe_get(_combat, &"locked_target", _safe_get(_combat, &"current_target", null))
	return focus_full and target != null and is_instance_valid(target as Object)


func _update_beacon_proximity() -> void:
	_nearby_beacon_title = ""
	if _missions != null and is_instance_valid(_missions):
		if _missions.has_method("get_nearby_beacon"):
			var nearby_var: Variant = _missions.call("get_nearby_beacon")
			if nearby_var is Dictionary and not (nearby_var as Dictionary).is_empty():
				_nearby_beacon_title = str((nearby_var as Dictionary).get("title", "Mission"))

	if _nearby_beacon_title.is_empty() and _active_mission_id.is_empty() and _player is Node3D:
		var p_pos: Vector3 = (_player as Node3D).global_position
		var best_dist: float = BEACON_INTERACT_DISTANCE
		for key_var: Variant in _known_beacons.keys():
			var entry: Dictionary = _known_beacons[key_var] as Dictionary
			var b_pos: Vector3 = entry.get("position", Vector3.ZERO) as Vector3
			var d: float = p_pos.distance_to(b_pos)
			if d <= best_dist:
				best_dist = d
				_nearby_beacon_title = str(entry.get("title", "Mission"))

	if _interact_prompt != null:
		var show_interact: bool = not _nearby_beacon_title.is_empty() and _active_mission_id.is_empty()
		_interact_prompt.visible = show_interact
		if show_interact and _interact_label != null:
			_interact_label.text = "[F] Start Mission: %s" % _nearby_beacon_title


func _on_reticle_draw() -> void:
	if _reticle_canvas == null:
		return
	var center: Vector2 = _reticle_canvas.size * 0.5
	var is_swinging_val: bool = _player != null and bool(_safe_get(_player, &"is_swinging", false))

	# Center reticle dot
	_reticle_canvas.draw_circle(center, 4.2, Color(0.05, 0.05, 0.08, 0.55))
	_reticle_canvas.draw_circle(center, 2.3, Color(1.0, 1.0, 1.0, 0.95))

	# Swing Ready / Active arc
	if is_swinging_val:
		var active_col: Color = Color(0.96, 0.24, 0.30, 0.92)
		_reticle_canvas.draw_arc(center, 15.0, -PI * 0.85, -PI * 0.15, 16, active_col, 2.4, true)
		_reticle_canvas.draw_arc(center, 15.0, PI * 0.15, PI * 0.85, 16, active_col, 2.4, true)
	elif _swing_ready:
		var ready_col: Color = Color(0.88, 0.95, 1.0, 0.68)
		_reticle_canvas.draw_arc(center, 14.0, -PI * 0.72, -PI * 0.28, 12, ready_col, 1.8, true)
		_reticle_canvas.draw_arc(center, 14.0, PI * 0.28, PI * 0.72, 12, ready_col, 1.8, true)

	# Spider-Sense golden pulse ring
	if _spider_sense_timer > 0.0:
		var progress: float = 1.0 - (_spider_sense_timer / _spider_sense_duration)
		var alpha: float = clampf(1.0 - progress, 0.0, 1.0)
		var ring_r: float = lerpf(24.0, 96.0, progress)
		var gold: Color = Color(1.0, 0.84, 0.20, alpha * 0.95)
		_reticle_canvas.draw_arc(center, ring_r, 0.0, TAU, 48, gold, 3.2, true)
		_reticle_canvas.draw_arc(center, ring_r * 0.65, 0.0, TAU, 36, Color(1.0, 0.94, 0.55, alpha * 0.65), 1.8, true)

		# Directional danger spike if origin known
		var cam: Camera3D = get_viewport().get_camera_3d() if get_viewport() != null else null
		if cam != null and _spider_sense_origin != Vector3.ZERO:
			var to_danger: Vector3 = _spider_sense_origin - cam.global_position
			var cam_fwd: Vector3 = -cam.global_transform.basis.z
			var cam_right: Vector3 = cam.global_transform.basis.x
			var dir_2d: Vector2 = Vector2(to_danger.dot(cam_right), -to_danger.dot(cam_fwd))
			if dir_2d.length_squared() > 0.01:
				var ang: float = dir_2d.angle()
				_reticle_canvas.draw_arc(center, 42.0, ang - 0.35, ang + 0.35, 12, Color(1.0, 0.35, 0.15, alpha), 4.0, true)

	# Projected Web Zip Lock bracket
	if _has_zip_screen_pos:
		var zp: Vector2 = _zip_screen_pos
		var pulse_off: float = sin(_pulse_phase * 10.0) * 1.5
		var half: float = 14.0 + pulse_off
		var arm: float = 6.0
		var zip_col: Color = Color(0.28, 0.90, 1.0, 0.95)
		# Top-left
		_reticle_canvas.draw_line(zp + Vector2(-half, -half + arm), zp + Vector2(-half, -half), zip_col, 2.2)
		_reticle_canvas.draw_line(zp + Vector2(-half, -half), zp + Vector2(-half + arm, -half), zip_col, 2.2)
		# Top-right
		_reticle_canvas.draw_line(zp + Vector2(half - arm, -half), zp + Vector2(half, -half), zip_col, 2.2)
		_reticle_canvas.draw_line(zp + Vector2(half, -half), zp + Vector2(half, -half + arm), zip_col, 2.2)
		# Bottom-left
		_reticle_canvas.draw_line(zp + Vector2(-half, half - arm), zp + Vector2(-half, half), zip_col, 2.2)
		_reticle_canvas.draw_line(zp + Vector2(-half, half), zp + Vector2(-half + arm, half), zip_col, 2.2)
		# Bottom-right
		_reticle_canvas.draw_line(zp + Vector2(half - arm, half), zp + Vector2(half, half), zip_col, 2.2)
		_reticle_canvas.draw_line(zp + Vector2(half, half), zp + Vector2(half, half - arm), zip_col, 2.2)
		# Center lock dot
		_reticle_canvas.draw_circle(zp, 2.5, Color(1.0, 1.0, 1.0, 0.95))


func _on_compass_draw() -> void:
	if _compass_canvas == null:
		return
	var w: float = _compass_canvas.size.x
	var h: float = _compass_canvas.size.y
	var cx: float = w * 0.5
	var fov_rad: float = deg_to_rad(COMPASS_FOV_DEG)

	var cam_yaw: float = 0.0
	if _player != null:
		cam_yaw = float(_safe_get(_player, &"camera_yaw", 0.0))

	# Convert camera yaw (0 = -Z North, positive = CCW) to compass heading in radians (0 = North, + = East)
	var heading: float = wrapf(-cam_yaw, -PI, PI)

	var font: Font = ThemeDB.fallback_font
	var cardinals: Array[Dictionary] = [
		{ "label": "N", "angle": 0.0, "major": true },
		{ "label": "NE", "angle": PI * 0.25, "major": false },
		{ "label": "E", "angle": PI * 0.5, "major": true },
		{ "label": "SE", "angle": PI * 0.75, "major": false },
		{ "label": "S", "angle": PI, "major": true },
		{ "label": "SW", "angle": -PI * 0.75, "major": false },
		{ "label": "W", "angle": -PI * 0.5, "major": true },
		{ "label": "NW", "angle": -PI * 0.25, "major": false },
	]

	# Draw minor ticks every 15 degrees
	for deg_step: int in range(0, 360, 15):
		var tick_ang: float = deg_to_rad(float(deg_step))
		var diff: float = wrapf(tick_ang - heading, -PI, PI)
		if absf(diff) <= fov_rad * 0.5:
			var x: float = cx + (diff / (fov_rad * 0.5)) * (w * 0.46)
			_compass_canvas.draw_line(Vector2(x, 2.0), Vector2(x, 8.0), Color(0.70, 0.74, 0.82, 0.45), 1.0)

	# Draw cardinal labels
	for item: Dictionary in cardinals:
		var ang: float = float(item["angle"])
		var diff: float = wrapf(ang - heading, -PI, PI)
		if absf(diff) <= fov_rad * 0.5:
			var x: float = cx + (diff / (fov_rad * 0.5)) * (w * 0.46)
			var is_major: bool = bool(item["major"])
			var col: Color = Color(0.98, 0.35, 0.40, 0.95) if item["label"] == "N" else Color(0.90, 0.92, 0.96, 0.85 if is_major else 0.55)
			var fsize: int = 13 if is_major else 10
			_compass_canvas.draw_string(font, Vector2(x - 7.0, 21.0), str(item["label"]), HORIZONTAL_ALIGNMENT_CENTER, 16.0, fsize, col)

	# Center indicator caret
	_compass_canvas.draw_line(Vector2(cx, 0.0), Vector2(cx, 6.0), Color(1.0, 0.30, 0.36, 0.95), 2.0)

	# Draw mission beacons
	var player_pos: Vector3 = Vector3.ZERO
	if _player is Node3D:
		player_pos = (_player as Node3D).global_position

	for key_var: Variant in _known_beacons.keys():
		var entry: Dictionary = _known_beacons[key_var] as Dictionary
		var b_pos: Vector3 = entry.get("position", Vector3.ZERO) as Vector3
		var to_b: Vector3 = b_pos - player_pos
		var horiz: Vector2 = Vector2(to_b.x, -to_b.z)
		if horiz.length_squared() < 0.01:
			continue
		var b_angle: float = atan2(to_b.x, -to_b.z)
		var diff: float = wrapf(b_angle - heading, -PI, PI)
		var clamped_diff: float = clampf(diff, -fov_rad * 0.48, fov_rad * 0.48)
		var x: float = cx + (clamped_diff / (fov_rad * 0.5)) * (w * 0.46)
		var dist_m: int = roundi(Vector2(to_b.x, to_b.z).length())
		var marker_col: Color = Color(1.0, 0.82, 0.24, 0.95)
		_compass_canvas.draw_circle(Vector2(x, h - 11.0), 6.5, Color(0.14, 0.10, 0.05, 0.85))
		_compass_canvas.draw_arc(Vector2(x, h - 11.0), 6.5, 0.0, TAU, 16, marker_col, 1.5)
		_compass_canvas.draw_string(font, Vector2(x - 5.0, h - 7.0), "M", HORIZONTAL_ALIGNMENT_CENTER, 12.0, 10, marker_col)
		_compass_canvas.draw_string(font, Vector2(x + 9.0, h - 7.0), "%dm" % dist_m, HORIZONTAL_ALIGNMENT_LEFT, 48.0, 10, Color(0.95, 0.92, 0.82, 0.90))


func _refresh_vitals_ui() -> void:
	if _health_bar != null:
		_health_bar.max_value = maxf(1.0, _max_hp)
		_health_bar.value = clampf(_current_hp, 0.0, _max_hp)
	if _health_value_label != null:
		_health_value_label.text = "%d / %d" % [roundi(_current_hp), roundi(_max_hp)]

	if _focus_bar != null:
		_focus_bar.max_value = maxf(1.0, _max_focus)
		_focus_bar.value = clampf(_current_focus, 0.0, _max_focus)
	if _focus_value_label != null:
		var pct: int = roundi((_current_focus / maxf(1.0, _max_focus)) * 100.0)
		_focus_value_label.text = "FINISHER READY" if pct >= 100 else "%d%%" % pct

	for i: int in range(_web_pips.size()):
		var pip: Panel = _web_pips[i]
		var active: bool = i < _web_charges
		var valid_slot: bool = i < _web_max_charges
		pip.visible = valid_slot
		var sb: StyleBoxFlat = StyleBoxFlat.new()
		sb.set_corner_radius_all(3)
		if active:
			sb.bg_color = Color(0.90, 0.95, 1.0, 0.95)
			sb.border_color = Color(0.42, 0.84, 1.0, 0.90)
		else:
			sb.bg_color = Color(0.16, 0.18, 0.24, 0.70)
			sb.border_color = Color(0.30, 0.34, 0.42, 0.60)
		sb.set_border_width_all(1)
		pip.add_theme_stylebox_override("panel", sb)

	if _web_recharge_bar != null:
		_web_recharge_bar.max_value = 1.0
		_web_recharge_bar.value = 1.0 if _web_charges >= _web_max_charges else clampf(_web_recharge_ratio, 0.0, 1.0)

	if _level_label != null:
		_level_label.text = "LVL %d" % _level
	if _xp_bar != null:
		_xp_bar.max_value = float(maxi(1, _xp_for_next))
		_xp_bar.value = clampf(float(_xp_into_level), 0.0, float(maxi(1, _xp_for_next)))
	if _xp_label != null:
		_xp_label.text = "%d XP" % _total_xp


func _refresh_objective_ui() -> void:
	if _objective_panel == null:
		return
	var has_mission: bool = not _active_mission_id.is_empty()
	_objective_panel.visible = has_mission
	if not has_mission:
		return
	if _mission_title_label != null:
		_mission_title_label.text = _active_mission_title.to_upper()
	if _objective_label != null:
		_objective_label.text = _active_objective
	if _progress_bar != null:
		var tot: int = maxi(1, _active_total)
		_progress_bar.max_value = float(tot)
		_progress_bar.value = float(clampi(_active_progress, 0, tot))
	if _progress_count_label != null:
		_progress_count_label.text = "%d / %d" % [_active_progress, maxi(1, _active_total)]
	if _timer_label != null:
		if _active_time_left >= 0.0:
			_timer_label.visible = true
			var secs: int = maxi(0, ceili(_active_time_left))
			var mins: int = secs / 60
			var rem: int = secs % 60
			_timer_label.text = "%02d:%02d" % [mins, rem]
		else:
			_timer_label.visible = false


func _show_toast(title: String, subtitle: String, accent: Color) -> void:
	if _toast_banner == null:
		return
	var sb: StyleBoxFlat = _make_panel_style(Color(0.08, 0.08, 0.13, 0.92), accent, 10)
	_toast_banner.add_theme_stylebox_override("panel", sb)
	if _toast_title_label != null:
		_toast_title_label.text = title
		_toast_title_label.add_theme_color_override("font_color", accent)
	if _toast_subtitle_label != null:
		_toast_subtitle_label.text = subtitle
	_toast_banner.visible = true
	_toast_banner.modulate.a = 1.0
	_toast_timer = 3.2


func _on_movement_state_changed(_previous_state: StringName, new_state: StringName) -> void:
	if _state_label != null:
		_state_label.text = _format_state_name(String(new_state))


func _on_player_speed_updated(speed: float, _velocity: Vector3) -> void:
	_current_speed = speed


func _on_trick_performed(trick_name: String, bonus_focus: float, _bonus_xp: int) -> void:
	if _trick_popup_label != null:
		_trick_popup_label.text = "%s  +%d FOCUS" % [trick_name.to_upper(), roundi(bonus_focus)]
		_trick_popup_label.visible = true
		_trick_popup_label.modulate.a = 1.0
		_trick_timer = 1.6


func _on_player_health_changed(current_hp: float, max_hp: float) -> void:
	_current_hp = current_hp
	_max_hp = max_hp
	_refresh_vitals_ui()


func _on_player_focus_changed(current_focus: float, max_focus: float) -> void:
	_current_focus = current_focus
	_max_focus = max_focus
	_refresh_vitals_ui()


func _on_player_web_ammo_changed(charges: int, max_charges: int, recharge_ratio: float) -> void:
	_web_charges = charges
	_web_max_charges = max_charges
	_web_recharge_ratio = recharge_ratio
	_refresh_vitals_ui()


func _on_player_damaged(_amount: float, _source_position: Vector3) -> void:
	_damage_flash = 0.85


func _on_combo_updated(combo_count: int) -> void:
	_combo_count = combo_count
	if _combo_label == null:
		return
	if combo_count > 1:
		_combo_label.text = "x%d COMBO" % combo_count
		_combo_label.visible = true
		_combo_timer = 3.0
	else:
		_combo_label.visible = false
		_combo_timer = 0.0


func _on_dodge_performed(is_perfect: bool) -> void:
	if is_perfect and _dodge_popup_label != null:
		_dodge_popup_label.text = "PERFECT DODGE"
		_dodge_popup_label.visible = true
		_dodge_popup_label.modulate.a = 1.0
		_dodge_timer = 1.5


func _on_finisher_performed(_target: Node3D) -> void:
	if _dodge_popup_label != null:
		_dodge_popup_label.text = "CRIMSON FINISHER"
		_dodge_popup_label.visible = true
		_dodge_popup_label.modulate.a = 1.0
		_dodge_timer = 1.6


func _on_spider_sense_triggered(danger_origin: Vector3) -> void:
	_spider_sense_origin = danger_origin
	_spider_sense_timer = _spider_sense_duration


func _on_mission_available(mission_id: String, title: String, mission_type: StringName, position: Vector3) -> void:
	_known_beacons[mission_id] = {
		"title": title,
		"type": mission_type,
		"position": position,
	}


func _on_mission_started(mission_id: String, title: String, objective_text: String) -> void:
	_known_beacons.erase(mission_id)
	_active_mission_id = mission_id
	_active_mission_title = title
	_active_objective = objective_text
	_active_progress = 0
	_active_total = 1
	_active_time_left = -1.0
	_refresh_objective_ui()


func _on_mission_progress(mission_id: String, objective_text: String, progress: int, total: int, time_left: float) -> void:
	_active_mission_id = mission_id
	if not objective_text.is_empty():
		_active_objective = objective_text
	_active_progress = progress
	_active_total = total
	_active_time_left = time_left
	_refresh_objective_ui()


func _on_mission_completed(mission_id: String, title: String, reward_xp: int) -> void:
	_known_beacons.erase(mission_id)
	if _active_mission_id == mission_id:
		_active_mission_id = ""
		_refresh_objective_ui()
	_show_toast("MISSION COMPLETE", "%s  (+%d XP)" % [title, reward_xp], Color(1.0, 0.82, 0.25))


func _on_mission_failed(mission_id: String, title: String, reason: String) -> void:
	if _active_mission_id == mission_id:
		_active_mission_id = ""
		_refresh_objective_ui()
	_show_toast("MISSION FAILED", "%s — %s" % [title, reason], Color(0.95, 0.28, 0.30))


func _on_xp_gained(_amount: int, total_xp: int, level: int) -> void:
	_total_xp = total_xp
	_level = level
	if _progression != null and _progression.has_method("get_xp_progress_info"):
		var info_var: Variant = _progression.call("get_xp_progress_info")
		if info_var is Dictionary:
			var info: Dictionary = info_var
			_xp_into_level = int(info.get("current", 0))
			_xp_for_next = maxi(1, int(info.get("required", 100)))
	elif _progression != null and _progression.has_method("get_xp_to_next_level"):
		_xp_for_next = maxi(1, int(_progression.call("get_xp_to_next_level")))
		_xp_into_level = int(_safe_get(_progression, &"current_level_xp", total_xp % _xp_for_next))
	else:
		_xp_for_next = maxi(100, _level * 150)
		_xp_into_level = total_xp % _xp_for_next
	_refresh_vitals_ui()


func _on_level_up(new_level: int, skill_points: int) -> void:
	_level = new_level
	_refresh_vitals_ui()
	_show_toast("LEVEL UP! LEVEL %d" % new_level, "%d Skill Point(s) available in Pause -> Upgrades" % skill_points, Color(0.45, 0.90, 1.0))


func _on_toast_requested(title: String, subtitle: String, color: Color) -> void:
	_show_toast(title, subtitle, color)


func _safe_get(obj: Object, prop: StringName, fallback: Variant) -> Variant:
	if obj == null or not is_instance_valid(obj):
		return fallback
	for prop_dict: Dictionary in obj.get_property_list():
		if StringName(str(prop_dict.get("name", ""))) == prop:
			return obj.get(prop)
	return fallback
