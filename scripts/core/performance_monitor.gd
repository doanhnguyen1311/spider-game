class_name PerformanceMonitor
extends Node

## Samples engine frame timings, RenderingServer draw stats, and active world counts.

var _city_gen: CityGenerator = null
var _npc_ctrl: Node = null
var _traffic_sim: Node = null

func setup(city_gen: CityGenerator, npc_ctrl: Node, traffic_sim: Node) -> void:
	_city_gen = city_gen
	_npc_ctrl = npc_ctrl
	_traffic_sim = traffic_sim

func get_metrics() -> Dictionary:
	var fps: float = Engine.get_frames_per_second()
	var frame_time_ms: float = Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
	var physics_time_ms: float = Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
	var draw_calls: int = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	var primitives: int = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
	var objects_in_frame: int = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME)
	var memory_static_mb: float = Performance.get_monitor(Performance.MEMORY_STATIC) / (1024.0 * 1024.0)

	var active_chunks: int = 0
	if _city_gen != null:
		active_chunks = _city_gen.get_loaded_chunk_count()

	var active_enemies: int = 0
	if _npc_ctrl != null and _npc_ctrl.has_method("get_active_enemy_count"):
		active_enemies = int(_npc_ctrl.call("get_active_enemy_count"))

	var active_vehicles: int = 0
	var active_pedestrians: int = 0
	if _traffic_sim != null:
		if _traffic_sim.has_method("get_active_vehicle_count"):
			active_vehicles = int(_traffic_sim.call("get_active_vehicle_count"))
		if _traffic_sim.has_method("get_active_pedestrian_count"):
			active_pedestrians = int(_traffic_sim.call("get_active_pedestrian_count"))

	return {
		"fps": fps,
		"frame_time_ms": frame_time_ms,
		"physics_time_ms": physics_time_ms,
		"draw_calls": draw_calls,
		"primitives": primitives,
		"objects_in_frame": objects_in_frame,
		"active_chunks": active_chunks,
		"active_enemies": active_enemies,
		"active_vehicles": active_vehicles,
		"active_pedestrians": active_pedestrians,
		"active_traffic": active_vehicles + active_pedestrians,
		"memory_static_mb": memory_static_mb
	}
