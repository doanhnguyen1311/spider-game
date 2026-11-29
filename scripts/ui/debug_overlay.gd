class_name DebugOverlay
extends CanvasLayer

## F3-toggled monospace telemetry overlay displaying performance, physics, city, and mission metrics.

var _player: Node = null
var _perf_monitor: Node = null
var _mission_mgr: Node = null
var _city_gen: Node = null

var _panel: PanelContainer = null
var _info_label: Label = null
var _refresh_timer: float = 0.0
var _last_delta: float = 0.016


func _ready() -> void:
	layer = 40
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false

	_panel = get_node_or_null("Panel") as PanelContainer
	_info_label = get_node_or_null("Panel/InfoLabel") as Label

	if _panel != null:
		var sb: StyleBoxFlat = StyleBoxFlat.new()
		sb.bg_color = Color(0.04, 0.05, 0.08, 0.84)
		sb.border_color = Color(0.28, 0.82, 0.96, 0.65)
		sb.set_border_width_all(1)
		sb.set_corner_radius_all(8)
		sb.content_margin_left = 12.0
		sb.content_margin_right = 12.0
		sb.content_margin_top = 10.0
		sb.content_margin_bottom = 10.0
		_panel.add_theme_stylebox_override("panel", sb)

	if _info_label != null:
		var mono: SystemFont = SystemFont.new()
		mono.font_names = PackedStringArray(["JetBrains Mono", "Fira Code", "DejaVu Sans Mono", "Monospace"])
		_info_label.add_theme_font_override("font", mono)
		_info_label.add_theme_font_size_override("font_size", 12)
		_info_label.add_theme_color_override("font_color", Color(0.86, 0.96, 1.0))


func setup(target_player: Node, perf_monitor: Node, mission_mgr: Node, city_gen: Node) -> void:
	_player = target_player
	_perf_monitor = perf_monitor
	_mission_mgr = mission_mgr
	_city_gen = city_gen
	_update_text()


func toggle() -> void:
	set_debug_visible(not visible)


func set_debug_visible(show_overlay: bool) -> void:
	visible = show_overlay
	if visible:
		_update_text()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"debug_toggle"):
		toggle()
		if get_viewport() != null:
			get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	_last_delta = delta
	if not visible:
		return
	_refresh_timer -= delta
	if _refresh_timer <= 0.0:
		_refresh_timer = 0.1
		_update_text()


func _update_text() -> void:
	if _info_label == null:
		return

	var fps: int = Engine.get_frames_per_second()
	var frame_ms: float = Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
	if frame_ms <= 0.001:
		frame_ms = _last_delta * 1000.0
	var draw_calls: int = int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))

	var perf_data: Dictionary = _read_perf_monitor_metrics()
	if perf_data.has("fps"):
		fps = int(perf_data["fps"])
	if perf_data.has("frame_ms"):
		frame_ms = float(perf_data["frame_ms"])
	if perf_data.has("draw_calls"):
		draw_calls = int(perf_data["draw_calls"])

	var state_str: String = "N/A"
	var vel: Vector3 = Vector3.ZERO
	var speed: float = 0.0
	var is_swinging: bool = false
	var anchor: Vector3 = Vector3.ZERO
	var rope_len: float = 0.0
	var wall_normal: Vector3 = Vector3.ZERO

	if _player != null and is_instance_valid(_player):
		state_str = str(_safe_get(_player, &"current_state_name", "Idle"))
		var vel_var: Variant = _safe_get(_player, &"velocity", Vector3.ZERO)
		if vel_var is Vector3:
			vel = vel_var as Vector3
			speed = vel.length()
		is_swinging = bool(_safe_get(_player, &"is_swinging", false))
		var anchor_var: Variant = _safe_get(_player, &"swing_anchor", Vector3.ZERO)
		if anchor_var is Vector3:
			anchor = anchor_var as Vector3
		rope_len = float(_safe_get(_player, &"rope_length", 0.0))
		var wn_var: Variant = _safe_get(_player, &"current_wall_normal", Vector3.ZERO)
		if wn_var is Vector3:
			wall_normal = wn_var as Vector3

	var loaded_chunks: int = 0
	var city_seed: int = 0
	if _city_gen != null and is_instance_valid(_city_gen):
		if _city_gen.has_method("get_loaded_chunk_count"):
			loaded_chunks = int(_city_gen.call("get_loaded_chunk_count"))
		if _city_gen.has_method("get_city_seed"):
			city_seed = int(_city_gen.call("get_city_seed"))
		else:
			city_seed = int(_safe_get(_city_gen, &"_city_seed", 0))

	var active_enemies: int = _resolve_active_enemies(perf_data)
	var traffic_str: String = _resolve_active_traffic(perf_data)
	var mission_str: String = _resolve_active_mission()

	var lines: PackedStringArray = PackedStringArray([
		"CRIMSON WEAVER // DEBUG [F3]",
		"FPS: %d | Frame: %.2f ms | Draw Calls: %d" % [fps, frame_ms, draw_calls],
		"State: %s | Speed: %.1f m/s (%d km/h)" % [state_str, speed, roundi(speed * 3.6)],
		"Velocity: (%.1f, %.1f, %.1f)" % [vel.x, vel.y, vel.z],
		"Swing: %s | Anchor: (%.1f, %.1f, %.1f) | Rope: %.1fm" % [
			"ACTIVE" if is_swinging else "NONE",
			anchor.x, anchor.y, anchor.z,
			rope_len
		],
		"Wall Normal: (%.2f, %.2f, %.2f)" % [wall_normal.x, wall_normal.y, wall_normal.z],
		"Chunks Loaded: %d | City Seed: %d" % [loaded_chunks, city_seed],
		"Active Enemies: %d | Active Traffic: %s" % [active_enemies, traffic_str],
		"Active Mission: %s" % mission_str,
	])
	_info_label.text = "\n".join(lines)


func _read_perf_monitor_metrics() -> Dictionary:
	if _perf_monitor == null or not is_instance_valid(_perf_monitor):
		return {}
	for method_name: StringName in [&"get_metrics", &"get_snapshot", &"get_debug_info", &"get_stats"]:
		if _perf_monitor.has_method(method_name):
			var res: Variant = _perf_monitor.call(method_name)
			if res is Dictionary:
				return res as Dictionary
	return {}


func _resolve_active_enemies(perf_data: Dictionary) -> int:
	if perf_data.has("active_enemies"):
		return int(perf_data["active_enemies"])
	if _mission_mgr != null and is_instance_valid(_mission_mgr):
		if _mission_mgr.has_method("get_active_enemy_count"):
			return int(_mission_mgr.call("get_active_enemy_count"))
	if get_tree() != null:
		return get_tree().get_nodes_in_group(&"enemies").size()
	return 0


func _resolve_active_traffic(perf_data: Dictionary) -> String:
	if perf_data.has("active_vehicles") or perf_data.has("active_pedestrians"):
		var v: int = int(perf_data.get("active_vehicles", 0))
		var p: int = int(perf_data.get("active_pedestrians", 0))
		return "%d veh / %d ped" % [v, p]
	if perf_data.has("active_traffic"):
		return str(perf_data["active_traffic"])
	if get_tree() != null and get_tree().current_scene != null:
		var sim: Node = get_tree().current_scene.find_child("TrafficPedestrianSim", true, false)
		if sim != null:
			var veh: int = int(sim.call("get_active_vehicle_count")) if sim.has_method("get_active_vehicle_count") else 0
			var ped: int = int(sim.call("get_active_pedestrian_count")) if sim.has_method("get_active_pedestrian_count") else 0
			return "%d veh / %d ped" % [veh, ped]
	return "0"


func _resolve_active_mission() -> String:
	if _mission_mgr == null or not is_instance_valid(_mission_mgr):
		return "None"
	if _mission_mgr.has_method("get_active_mission_info"):
		var info_var: Variant = _mission_mgr.call("get_active_mission_info")
		if info_var is Dictionary and not (info_var as Dictionary).is_empty():
			var d: Dictionary = info_var as Dictionary
			return "%s (%d/%d)" % [str(d.get("title", "Active")), int(d.get("progress", 0)), int(d.get("total", 1))]
	if _mission_mgr.has_method("get_active_mission_title"):
		var t: String = str(_mission_mgr.call("get_active_mission_title"))
		return t if not t.is_empty() else "None"
	var active_var: Variant = _safe_get(_mission_mgr, &"active_mission", null)
	if active_var is Dictionary and not (active_var as Dictionary).is_empty():
		return str((active_var as Dictionary).get("title", "Active"))
	return "None"


func _safe_get(obj: Object, prop: StringName, fallback: Variant) -> Variant:
	if obj == null or not is_instance_valid(obj):
		return fallback
	for prop_dict: Dictionary in obj.get_property_list():
		if StringName(str(prop_dict.get("name", ""))) == prop:
			return obj.get(prop)
	return fallback
