class_name MissionManager
extends Node3D

## Dynamic city mission spawner, beacon manager, time-trial runner, and combat encounter coordinator.

const TARGET_AVAILABLE_MISSIONS: int = 4
const DESPAWN_DISTANCE: float = 380.0
const MIN_SPAWN_DISTANCE: float = 85.0
const MAX_SPAWN_DISTANCE: float = 290.0
const MIN_BEACON_SEPARATION: float = 75.0
const INTERACT_RANGE: float = 14.0
const CHECKPOINT_COLLECT_RADIUS: float = 6.5

const _STREET_TITLES: Array[String] = [
	"Street Ambush",
	"Alleyway Shakedown",
	"Crosswalk Hold-Up",
	"Transit Blockade"
]
const _TRIAL_TITLES: Array[String] = [
	"Skyline Sprint",
	"Rooftop Blitz",
	"Aerial Circuit",
	"High-Rise Dash"
]
const _STRONGHOLD_TITLES: Array[String] = [
	"Rooftop Stronghold",
	"Helipad Siege",
	"Penthouse Outpost",
	"Skyline Watch"
]

var _game_events: GameEvents = null
var _city_gen: CityGenerator = null
var _npc_ctrl: Node = null
var _player: Node3D = null

var _available_missions: Dictionary = {} # String -> MissionData
var _beacons: Dictionary = {} # String -> MissionBeacon
var _active_mission: MissionData = null
var _checkpoint_beacons: Array[MissionBeacon] = []
var _active_enemy_nodes: Array[Node3D] = []
var _active_kills_counted: int = 0
var _completed_count: int = 0
var _mission_serial: int = 0
var _prompted_beacon_id: String = ""
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

func setup(
	game_events: GameEvents,
	city_gen: CityGenerator,
	npc_ctrl: Node,
	target_player: Node3D
) -> void:
	_game_events = game_events
	_city_gen = city_gen
	_npc_ctrl = npc_ctrl
	_player = target_player

	if _city_gen != null:
		_rng.seed = _city_gen.get_city_seed() ^ 61337
	else:
		_rng.seed = 61337

	if _game_events != null and not _game_events.enemy_defeated.is_connected(_on_enemy_defeated):
		_game_events.enemy_defeated.connect(_on_enemy_defeated)
	if _game_events != null and not _game_events.city_seed_changed.is_connected(_on_city_seed_changed):
		_game_events.city_seed_changed.connect(_on_city_seed_changed)

	_clear_all_missions()
	if _player != null:
		_replenish_missions(_player.global_position)

func update_missions(delta: float) -> void:
	if _player == null:
		return

	var player_pos: Vector3 = _player.global_position

	if _active_mission != null:
		_update_active_mission(delta, player_pos)
	else:
		_cull_distant_missions(player_pos)
		_replenish_missions(player_pos)
		_update_proximity_prompt(player_pos)

func start_mission_by_id(mission_id: String) -> bool:
	if _active_mission != null:
		return false
	if not _available_missions.has(mission_id):
		return false

	var mission: MissionData = _available_missions[mission_id] as MissionData
	if mission == null:
		return false

	_available_missions.erase(mission_id)
	_remove_beacon(mission_id)
	_prompted_beacon_id = ""

	mission.state = MissionData.STATE_ACTIVE
	_active_mission = mission
	_active_enemy_nodes.clear()
	_active_kills_counted = 0

	if mission.is_time_trial():
		_begin_time_trial(mission)
	else:
		_begin_combat_mission(mission)

	if _game_events != null:
		_game_events.mission_started.emit(mission.id, mission.title, mission.objective_text)
		_game_events.mission_progress.emit(
			mission.id,
			mission.objective_text,
			mission.progress,
			mission.total,
			mission.time_left
		)
	return true

func try_interact_nearest(player_pos: Vector3) -> bool:
	if _active_mission != null:
		return false

	var best_id: String = ""
	var best_dist_sq: float = INTERACT_RANGE * INTERACT_RANGE

	for id_var: Variant in _available_missions.keys():
		var mid: String = id_var as String
		var mission: MissionData = _available_missions[mid] as MissionData
		if mission == null:
			continue
		var d_sq: float = player_pos.distance_squared_to(mission.origin)
		if d_sq <= best_dist_sq:
			best_dist_sq = d_sq
			best_id = mid

	if best_id.is_empty():
		return false
	return start_mission_by_id(best_id)

func get_available_beacons() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for id_var: Variant in _available_missions.keys():
		var mid: String = id_var as String
		var mission: MissionData = _available_missions[mid] as MissionData
		if mission == null:
			continue
		result.append({
			"id": mission.id,
			"title": mission.title,
			"type": mission.mission_type,
			"position": mission.origin
		})
	return result

func get_active_mission_info() -> Dictionary:
	if _active_mission == null:
		return {
			"active": false,
			"id": "",
			"title": "",
			"type": &"",
			"objective": "",
			"progress": 0,
			"total": 0,
			"time_left": 0.0
		}
	return {
		"active": true,
		"id": _active_mission.id,
		"title": _active_mission.title,
		"type": _active_mission.mission_type,
		"objective": _active_mission.objective_text,
		"progress": _active_mission.progress,
		"total": _active_mission.total,
		"time_left": _active_mission.time_left
	}

func get_completed_count() -> int:
	return _completed_count

func set_completed_count(count: int) -> void:
	_completed_count = maxi(0, count)

func _update_active_mission(delta: float, player_pos: Vector3) -> void:
	if _active_mission == null:
		return

	if _active_mission.is_time_trial():
		_active_mission.time_left -= delta
		if _active_mission.time_left <= 0.0:
			_active_mission.time_left = 0.0
			_fail_active_mission("Time expired")
			return

		var idx: int = _active_mission.progress
		if idx >= 0 and idx < _active_mission.waypoints.size():
			var target_wp: Vector3 = _active_mission.waypoints[idx]
			if player_pos.distance_to(target_wp) <= CHECKPOINT_COLLECT_RADIUS:
				_advance_time_trial_checkpoint()
				return

		if _game_events != null:
			_game_events.mission_progress.emit(
				_active_mission.id,
				_active_mission.objective_text,
				_active_mission.progress,
				_active_mission.total,
				_active_mission.time_left
			)
	else:
		_sync_combat_progress()

func _begin_time_trial(mission: MissionData) -> void:
	mission.progress = 0
	mission.total = mission.waypoints.size()
	mission.time_left = mission.time_limit
	mission.objective_text = "Swing through checkpoints (0/%d)" % mission.total

	_clear_checkpoint_beacons()
	var color: Color = mission.get_accent_color()
	for i: int in range(mission.waypoints.size()):
		var wp: Vector3 = mission.waypoints[i]
		var beacon: MissionBeacon = MissionBeacon.new()
		beacon.name = "Checkpoint_%s_%d" % [mission.id, i]
		add_child(beacon)
		beacon.global_position = wp

		var has_next: bool = i + 1 < mission.waypoints.size()
		var next_wp: Vector3 = mission.waypoints[i + 1] if has_next else Vector3.ZERO
		beacon.configure_checkpoint(mission.id, color, next_wp, has_next)
		beacon.set_active_visual(i == 0)
		beacon.visible = (i <= 1)
		beacon.player_entered.connect(_on_checkpoint_entered.bind(i))
		_checkpoint_beacons.append(beacon)

func _advance_time_trial_checkpoint() -> void:
	if _active_mission == null or not _active_mission.is_time_trial():
		return

	var collected_idx: int = _active_mission.progress
	if collected_idx >= 0 and collected_idx < _checkpoint_beacons.size():
		var old_beacon: MissionBeacon = _checkpoint_beacons[collected_idx]
		if old_beacon != null:
			old_beacon.visible = false

	_active_mission.progress += 1
	if _game_events != null:
		_game_events.sfx_requested.emit(&"checkpoint_collect", _player.global_position if _player != null else Vector3.ZERO, false)

	if _active_mission.progress >= _active_mission.total:
		_complete_active_mission()
		return

	var next_idx: int = _active_mission.progress
	if next_idx < _checkpoint_beacons.size():
		var cur_beacon: MissionBeacon = _checkpoint_beacons[next_idx]
		if cur_beacon != null:
			cur_beacon.visible = true
			cur_beacon.set_active_visual(true)
	if next_idx + 1 < _checkpoint_beacons.size():
		var preview_beacon: MissionBeacon = _checkpoint_beacons[next_idx + 1]
		if preview_beacon != null:
			preview_beacon.visible = true
			preview_beacon.set_active_visual(false)

	_active_mission.objective_text = "Swing through checkpoints (%d/%d)" % [_active_mission.progress, _active_mission.total]
	if _game_events != null:
		_game_events.mission_progress.emit(
			_active_mission.id,
			_active_mission.objective_text,
			_active_mission.progress,
			_active_mission.total,
			_active_mission.time_left
		)

func _begin_combat_mission(mission: MissionData) -> void:
	mission.progress = 0
	mission.total = maxi(1, mission.enemy_archetypes.size())
	mission.time_left = 0.0
	var verb: String = "Clear the rooftop stronghold" if mission.mission_type == MissionData.TYPE_ROOFTOP_STRONGHOLD else "Defeat the street gang"
	mission.objective_text = "%s (0/%d)" % [verb, mission.total]

	_spawn_mission_enemies(mission)

func _spawn_mission_enemies(mission: MissionData) -> void:
	_active_enemy_nodes.clear()
	if _npc_ctrl == null:
		return

	var count: int = mission.enemy_archetypes.size()
	var spawn_positions: Array[Vector3] = []
	for i: int in range(count):
		var angle: float = (float(i) / float(maxi(1, count))) * TAU + _rng.randf_range(-0.25, 0.25)
		var radius: float = _rng.randf_range(3.5, 8.0)
		spawn_positions.append(mission.origin + Vector3(cos(angle) * radius, 0.2, sin(angle) * radius))

	# Probe NPCController dynamically so MissionManager compiles cleanly alongside concurrent B1 edits.
	var squad_argc: int = _get_method_arg_count(_npc_ctrl, &"spawn_squad")
	if squad_argc >= 0:
		var ret: Variant = null
		if squad_argc == 2:
			ret = _npc_ctrl.call("spawn_squad", mission.origin, mission.enemy_archetypes)
		elif squad_argc == 3:
			ret = _npc_ctrl.call("spawn_squad", mission.origin, mission.enemy_archetypes, mission.id)
		elif squad_argc == 1:
			ret = _npc_ctrl.call("spawn_squad", spawn_positions)
		_collect_spawned_enemy_nodes(ret)
		return

	var enemy_sig: Dictionary = _get_method_signature(_npc_ctrl, &"spawn_enemy")
	if not enemy_sig.is_empty():
		var args: Array = enemy_sig.get("args", []) as Array
		var argc: int = args.size()
		for i: int in range(count):
			var arch: StringName = mission.enemy_archetypes[i]
			var pos: Vector3 = spawn_positions[i]
			var spawned: Variant = null
			if argc == 2:
				var first_arg: Dictionary = args[0] as Dictionary
				var first_type: int = int(first_arg.get("type", TYPE_NIL))
				if first_type == TYPE_VECTOR3:
					spawned = _npc_ctrl.call("spawn_enemy", pos, arch)
				else:
					spawned = _npc_ctrl.call("spawn_enemy", arch, pos)
			elif argc == 3:
				var first_arg3: Dictionary = args[0] as Dictionary
				var first_type3: int = int(first_arg3.get("type", TYPE_NIL))
				if first_type3 == TYPE_VECTOR3:
					spawned = _npc_ctrl.call("spawn_enemy", pos, arch, mission.id)
				else:
					spawned = _npc_ctrl.call("spawn_enemy", arch, pos, mission.id)
			elif argc == 1:
				spawned = _npc_ctrl.call("spawn_enemy", pos)
			_collect_spawned_enemy_nodes(spawned)

func _collect_spawned_enemy_nodes(spawn_result: Variant) -> void:
	if spawn_result is Node3D:
		_active_enemy_nodes.append(spawn_result as Node3D)
	elif spawn_result is Array:
		var arr: Array = spawn_result as Array
		for item: Variant in arr:
			if item is Node3D:
				_active_enemy_nodes.append(item as Node3D)

func _sync_combat_progress() -> void:
	if _active_mission == null or _active_mission.is_time_trial():
		return

	var defeated: int = _active_kills_counted
	if not _active_enemy_nodes.is_empty():
		var alive_count: int = 0
		for enemy: Node3D in _active_enemy_nodes:
			if is_instance_valid(enemy) and not enemy.is_queued_for_deletion():
				var is_dead_val: Variant = enemy.get("is_dead")
				var dead_flag: bool = bool(is_dead_val) if is_dead_val != null else false
				var hp_val: Variant = enemy.get("current_hp")
				var zero_hp: bool = (float(hp_val) <= 0.0) if hp_val != null else false
				if not dead_flag and not zero_hp:
					alive_count += 1
		defeated = maxi(defeated, _active_mission.total - alive_count)

	defeated = clampi(defeated, 0, _active_mission.total)
	if defeated != _active_mission.progress:
		_active_mission.progress = defeated
		var verb: String = "Clear the rooftop stronghold" if _active_mission.mission_type == MissionData.TYPE_ROOFTOP_STRONGHOLD else "Defeat the street gang"
		_active_mission.objective_text = "%s (%d/%d)" % [verb, _active_mission.progress, _active_mission.total]
		if _game_events != null:
			_game_events.mission_progress.emit(
				_active_mission.id,
				_active_mission.objective_text,
				_active_mission.progress,
				_active_mission.total,
				_active_mission.time_left
			)

	if _active_mission.progress >= _active_mission.total:
		_complete_active_mission()

func _complete_active_mission() -> void:
	if _active_mission == null:
		return

	var finished: MissionData = _active_mission
	finished.state = MissionData.STATE_COMPLETED
	_active_mission = null
	_active_enemy_nodes.clear()
	_active_kills_counted = 0
	_clear_checkpoint_beacons()
	_completed_count += 1

	if _game_events != null:
		var has_progression: bool = false
		for conn: Dictionary in _game_events.mission_completed.get_connections():
			var c: Callable = conn.get("callable", Callable()) as Callable
			var obj: Object = c.get_object()
			if obj != null and obj.has_method("add_xp"):
				has_progression = true
				break

		_game_events.mission_completed.emit(finished.id, finished.title, finished.reward_xp)
		if not has_progression:
			_game_events.xp_gained.emit(finished.reward_xp, finished.reward_xp, 1)
		_game_events.toast_requested.emit(
			"Mission Complete: %s" % finished.title,
			"+%d XP" % finished.reward_xp,
			Color(0.26, 0.94, 0.56)
		)

	if _player != null:
		_replenish_missions(_player.global_position)

func _fail_active_mission(reason: String) -> void:
	if _active_mission == null:
		return

	var failed: MissionData = _active_mission
	failed.state = MissionData.STATE_FAILED
	_active_mission = null
	_active_enemy_nodes.clear()
	_active_kills_counted = 0
	_clear_checkpoint_beacons()

	if _game_events != null:
		_game_events.mission_failed.emit(failed.id, failed.title, reason)
		_game_events.toast_requested.emit(
			"Mission Failed: %s" % failed.title,
			reason,
			Color(1.0, 0.32, 0.28)
		)

	if _player != null:
		_replenish_missions(_player.global_position)

func _cull_distant_missions(player_pos: Vector3) -> void:
	var to_remove: Array[String] = []
	for id_var: Variant in _available_missions.keys():
		var mid: String = id_var as String
		var mission: MissionData = _available_missions[mid] as MissionData
		if mission == null:
			to_remove.append(mid)
			continue
		if mission.origin.distance_to(player_pos) > DESPAWN_DISTANCE:
			to_remove.append(mid)

	for mid: String in to_remove:
		_available_missions.erase(mid)
		_remove_beacon(mid)
		if _prompted_beacon_id == mid:
			_prompted_beacon_id = ""

func _replenish_missions(player_pos: Vector3) -> void:
	if _city_gen == null:
		return

	var attempts: int = 0
	var max_attempts: int = 24
	while _available_missions.size() < TARGET_AVAILABLE_MISSIONS and attempts < max_attempts:
		attempts += 1
		var mission: MissionData = _generate_mission_near(player_pos)
		if mission == null:
			continue
		_available_missions[mission.id] = mission
		_spawn_beacon_for_mission(mission)
		if _game_events != null:
			_game_events.mission_available.emit(mission.id, mission.title, mission.mission_type, mission.origin)

func _generate_mission_near(player_pos: Vector3) -> MissionData:
	var type_roll: int = (_mission_serial + _rng.randi_range(0, 2)) % 3
	var mtype: StringName = MissionData.TYPE_STREET_AMBUSH
	if type_roll == 1:
		mtype = MissionData.TYPE_ROOFTOP_TIME_TRIAL
	elif type_roll == 2:
		mtype = MissionData.TYPE_ROOFTOP_STRONGHOLD

	var angle: float = _rng.randf_range(0.0, TAU)
	var dist: float = _rng.randf_range(MIN_SPAWN_DISTANCE, MAX_SPAWN_DISTANCE)
	var probe_pos: Vector3 = player_pos + Vector3(cos(angle) * dist, 0.0, sin(angle) * dist)

	var origin: Vector3 = Vector3.ZERO
	if mtype == MissionData.TYPE_STREET_AMBUSH:
		origin = _city_gen.get_nearest_street(probe_pos)
	else:
		origin = _city_gen.get_nearest_rooftop(probe_pos)

	if origin.distance_to(player_pos) > DESPAWN_DISTANCE * 0.9:
		return null
	if origin.distance_to(player_pos) < 35.0:
		return null

	for existing_var: Variant in _available_missions.values():
		var existing: MissionData = existing_var as MissionData
		if existing != null and existing.origin.distance_to(origin) < MIN_BEACON_SEPARATION:
			return null

	_mission_serial += 1
	var mission: MissionData = MissionData.new()
	mission.id = "mission_%d" % _mission_serial
	mission.mission_type = mtype
	mission.origin = origin
	mission.state = MissionData.STATE_AVAILABLE

	match mtype:
		MissionData.TYPE_STREET_AMBUSH:
			mission.title = _STREET_TITLES[_rng.randi() % _STREET_TITLES.size()]
			mission.enemy_archetypes = _pick_street_squad()
			mission.reward_xp = 150 + mission.enemy_archetypes.size() * 20
			mission.time_limit = 0.0
		MissionData.TYPE_ROOFTOP_STRONGHOLD:
			mission.title = _STRONGHOLD_TITLES[_rng.randi() % _STRONGHOLD_TITLES.size()]
			mission.enemy_archetypes = _pick_stronghold_squad()
			mission.reward_xp = 190 + mission.enemy_archetypes.size() * 25
			mission.time_limit = 0.0
		MissionData.TYPE_ROOFTOP_TIME_TRIAL:
			mission.title = _TRIAL_TITLES[_rng.randi() % _TRIAL_TITLES.size()]
			mission.waypoints = _build_time_trial_waypoints(origin)
			if mission.waypoints.size() < 3:
				return null
			var path_len: float = 0.0
			var prev_pt: Vector3 = origin
			for wp: Vector3 in mission.waypoints:
				path_len += prev_pt.distance_to(wp)
				prev_pt = wp
			mission.time_limit = maxf(35.0, path_len / 15.0 + 16.0)
			mission.reward_xp = 180 + mission.waypoints.size() * 25

	return mission

func _pick_street_squad() -> Array[StringName]:
	var size: int = _rng.randi_range(3, 4)
	var squad: Array[StringName] = []
	for i: int in range(size):
		if i == 0:
			squad.append(&"THUG")
		elif i == size - 1:
			squad.append(&"BRAWLER")
		else:
			squad.append(&"SNIPER" if _rng.randf() < 0.3 else &"THUG")
	return squad

func _pick_stronghold_squad() -> Array[StringName]:
	var size: int = _rng.randi_range(4, 5)
	var squad: Array[StringName] = []
	for i: int in range(size):
		if i == 0:
			squad.append(&"BRAWLER")
		elif i % 2 == 1:
			squad.append(&"SNIPER")
		else:
			squad.append(&"THUG")
	return squad

func _build_time_trial_waypoints(origin: Vector3) -> Array[Vector3]:
	var waypoints: Array[Vector3] = []
	var candidate_pool: Array[Vector3] = []

	if _city_gen != null:
		var center_chunk: Vector2i = _city_gen.get_chunk_coords(origin)
		for dz: int in range(-2, 3):
			for dx: int in range(-2, 3):
				var chunk: CityChunk = _city_gen.get_chunk_at(center_chunk.x + dx, center_chunk.y + dz)
				if chunk == null:
					continue
				for pt: Vector3 in chunk.rooftop_points:
					candidate_pool.append(pt + Vector3(0.0, 5.5, 0.0))

	var target_count: int = 5
	var current: Vector3 = origin + Vector3(0.0, 5.0, 0.0)
	var heading: Vector3 = Vector3(_rng.randf_range(-1.0, 1.0), 0.0, _rng.randf_range(-1.0, 1.0)).normalized()
	if heading.length_squared() < 0.01:
		heading = Vector3.FORWARD

	for step: int in range(target_count):
		var best_pt: Vector3 = Vector3.ZERO
		var best_score: float = -INF
		for cand: Vector3 in candidate_pool:
			var d: float = current.distance_to(cand)
			if d < 42.0 or d > 115.0:
				continue
			var already_used: bool = false
			for used: Vector3 in waypoints:
				if used.distance_to(cand) < 30.0:
					already_used = true
					break
			if already_used:
				continue
			var dir: Vector3 = Vector3(cand.x - current.x, 0.0, cand.z - current.z).normalized()
			var forward_dot: float = dir.dot(heading)
			var score: float = forward_dot * 2.0 - absf(d - 75.0) * 0.02
			if score > best_score:
				best_score = score
				best_pt = cand

		if best_score > -INF:
			heading = Vector3(best_pt.x - current.x, 0.0, best_pt.z - current.z).normalized()
			current = best_pt
			waypoints.append(best_pt)
		else:
			var fallback_pt: Vector3 = current + heading * 68.0
			fallback_pt.y = maxf(24.0, current.y)
			current = fallback_pt
			waypoints.append(fallback_pt)

	return waypoints

func _spawn_beacon_for_mission(mission: MissionData) -> void:
	var beacon: MissionBeacon = MissionBeacon.new()
	beacon.name = "Beacon_%s" % mission.id
	add_child(beacon)
	beacon.global_position = mission.origin
	beacon.configure_beacon(mission.id, mission.get_accent_color())
	beacon.player_entered.connect(_on_beacon_player_entered.bind(mission.id))
	beacon.player_exited.connect(_on_beacon_player_exited.bind(mission.id))
	_beacons[mission.id] = beacon

func _remove_beacon(mission_id: String) -> void:
	if _beacons.has(mission_id):
		var beacon: MissionBeacon = _beacons[mission_id] as MissionBeacon
		_beacons.erase(mission_id)
		if beacon != null and is_instance_valid(beacon):
			beacon.queue_free()

func _clear_checkpoint_beacons() -> void:
	for beacon: MissionBeacon in _checkpoint_beacons:
		if beacon != null and is_instance_valid(beacon):
			beacon.queue_free()
	_checkpoint_beacons.clear()

func _clear_all_missions() -> void:
	for id_var: Variant in _beacons.keys():
		var beacon: MissionBeacon = _beacons[id_var] as MissionBeacon
		if beacon != null and is_instance_valid(beacon):
			beacon.queue_free()
	_beacons.clear()
	_available_missions.clear()
	_clear_checkpoint_beacons()
	_active_mission = null
	_active_enemy_nodes.clear()
	_active_kills_counted = 0
	_prompted_beacon_id = ""

func _update_proximity_prompt(player_pos: Vector3) -> void:
	var nearest_id: String = ""
	var nearest_dist_sq: float = INTERACT_RANGE * INTERACT_RANGE
	for id_var: Variant in _available_missions.keys():
		var mid: String = id_var as String
		var mission: MissionData = _available_missions[mid] as MissionData
		if mission == null:
			continue
		var d_sq: float = player_pos.distance_squared_to(mission.origin)
		if d_sq <= nearest_dist_sq:
			nearest_dist_sq = d_sq
			nearest_id = mid

	if nearest_id != _prompted_beacon_id:
		if not _prompted_beacon_id.is_empty() and _beacons.has(_prompted_beacon_id):
			var prev_beacon: MissionBeacon = _beacons[_prompted_beacon_id] as MissionBeacon
			if prev_beacon != null:
				prev_beacon.set_active_visual(false)

		_prompted_beacon_id = nearest_id
		if not _prompted_beacon_id.is_empty():
			var m: MissionData = _available_missions[_prompted_beacon_id] as MissionData
			if _beacons.has(_prompted_beacon_id):
				var cur_beacon: MissionBeacon = _beacons[_prompted_beacon_id] as MissionBeacon
				if cur_beacon != null:
					cur_beacon.set_active_visual(true)
			if m != null and _game_events != null:
				_game_events.toast_requested.emit(
					m.title,
					"Press [E] to start (%s)" % m.get_type_display_name(),
					m.get_accent_color()
				)

func _on_beacon_player_entered(node: Node3D, mission_id: String) -> void:
	if _player != null and node != _player:
		return
	if _active_mission != null or not _available_missions.has(mission_id):
		return
	_update_proximity_prompt(_player.global_position if _player != null else node.global_position)

func _on_beacon_player_exited(node: Node3D, mission_id: String) -> void:
	if _player != null and node != _player:
		return
	if _prompted_beacon_id == mission_id:
		_prompted_beacon_id = ""
		if _beacons.has(mission_id):
			var beacon: MissionBeacon = _beacons[mission_id] as MissionBeacon
			if beacon != null:
				beacon.set_active_visual(false)

func _on_checkpoint_entered(node: Node3D, checkpoint_idx: int) -> void:
	if _player != null and node != _player:
		return
	if _active_mission == null or not _active_mission.is_time_trial():
		return
	if _active_mission.progress == checkpoint_idx:
		_advance_time_trial_checkpoint()

func _on_enemy_defeated(_enemy_type: StringName, world_pos: Vector3) -> void:
	if _active_mission == null or _active_mission.is_time_trial():
		return
	if world_pos.distance_to(_active_mission.origin) <= 120.0:
		_active_kills_counted += 1
		_sync_combat_progress()

func _on_city_seed_changed(_new_seed: int) -> void:
	_clear_all_missions()
	if _city_gen != null:
		_rng.seed = _city_gen.get_city_seed() ^ 61337
	if _player != null:
		_replenish_missions(_player.global_position)

func _get_method_arg_count(obj: Object, method_name: StringName) -> int:
	var sig: Dictionary = _get_method_signature(obj, method_name)
	if sig.is_empty():
		return -1
	var args: Array = sig.get("args", []) as Array
	return args.size()

func _get_method_signature(obj: Object, method_name: StringName) -> Dictionary:
	if obj == null:
		return {}
	for method_info: Dictionary in obj.get_method_list():
		var m_name: String = str(method_info.get("name", ""))
		if StringName(m_name) == method_name:
			return method_info
	return {}
