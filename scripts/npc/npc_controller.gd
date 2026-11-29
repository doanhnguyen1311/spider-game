class_name NPCController
extends Node3D

## Spawns, tracks, throttles, and cleans up enemy squads while enforcing a safe active enemy cap.

signal squad_cleared(squad_id: String)

const ENEMY_SCENE_PATH: String = "res://scenes/combat/enemy.tscn"
const MAX_ACTIVE_ENEMIES: int = 18
const THROTTLE_DISTANCE: float = 90.0

var events: GameEvents = null
var player: Node3D = null
var city_generator: CityGenerator = null

var _enemy_scene: PackedScene = null
var _enemies: Array[EnemyAI] = []
var _squads: Dictionary = {}
var _throttle_tick_timer: float = 0.0
var _anon_squad_counter: int = 0


func _ready() -> void:
	_ensure_enemy_scene_loaded()


func setup(game_events: GameEvents, target_player: Node3D, city_gen: CityGenerator = null) -> void:
	events = game_events
	player = target_player
	city_generator = city_gen
	_ensure_enemy_scene_loaded()


func spawn_squad(center_pos: Vector3, archetypes: Array[StringName], squad_id: String = "") -> Array[EnemyAI]:
	_ensure_enemy_scene_loaded()
	_prune_invalid_enemies()

	var spawned: Array[EnemyAI] = []
	if archetypes.is_empty():
		return spawned

	var resolved_squad_id: String = squad_id
	if resolved_squad_id == "":
		_anon_squad_counter += 1
		resolved_squad_id = "squad_%d" % _anon_squad_counter

	if not _squads.has(resolved_squad_id):
		_squads[resolved_squad_id] = []
	var squad_list: Array = _squads[resolved_squad_id] as Array

	var total_to_spawn: int = archetypes.size()
	for i: int in range(total_to_spawn):
		if _enemies.size() >= MAX_ACTIVE_ENEMIES:
			break

		var enemy: EnemyAI = _instantiate_enemy()
		if enemy == null:
			continue

		var angle: float = (TAU / float(maxi(1, total_to_spawn))) * float(i)
		var ring_radius: float = 0.0 if total_to_spawn == 1 else (2.8 + float(i / 6) * 2.2)
		var offset: Vector3 = Vector3(cos(angle) * ring_radius, 0.0, sin(angle) * ring_radius)
		var spawn_pos: Vector3 = center_pos + offset

		add_child(enemy)
		enemy.global_position = spawn_pos
		enemy.setup(events, player, archetypes[i])
		enemy.squad_id = resolved_squad_id
		if not enemy.defeated.is_connected(_on_enemy_defeated):
			enemy.defeated.connect(_on_enemy_defeated)

		_enemies.append(enemy)
		squad_list.append(enemy)
		spawned.append(enemy)

	return spawned


func get_active_enemies() -> Array[EnemyAI]:
	_prune_invalid_enemies()
	var active: Array[EnemyAI] = []
	for enemy: EnemyAI in _enemies:
		if is_instance_valid(enemy) and not enemy.is_queued_for_deletion() and not enemy.is_defeated():
			active.append(enemy)
	return active


func get_active_enemy_count() -> int:
	return get_active_enemies().size()


func clear_squad(squad_id: String) -> void:
	if not _squads.has(squad_id):
		return
	var squad_list: Array = _squads[squad_id] as Array
	for item: Variant in squad_list:
		var enemy: EnemyAI = item as EnemyAI
		if is_instance_valid(enemy):
			_enemies.erase(enemy)
			enemy.queue_free()
	_squads.erase(squad_id)


func clear_all_enemies() -> void:
	for enemy: EnemyAI in _enemies:
		if is_instance_valid(enemy):
			enemy.queue_free()
	_enemies.clear()
	_squads.clear()


func _physics_process(delta: float) -> void:
	if player == null or not is_instance_valid(player):
		return
	_throttle_tick_timer -= delta
	if _throttle_tick_timer > 0.0:
		return
	_throttle_tick_timer = 0.25

	_prune_invalid_enemies()
	var p_pos: Vector3 = player.global_position
	for enemy: EnemyAI in _enemies:
		if is_instance_valid(enemy) and not enemy.is_defeated():
			var dist: float = enemy.global_position.distance_to(p_pos)
			enemy.set_ai_throttled(dist > THROTTLE_DISTANCE)


func _on_enemy_defeated(enemy: EnemyAI) -> void:
	if enemy == null:
		return
	_enemies.erase(enemy)
	var sid: String = enemy.squad_id
	if sid != "" and _squads.has(sid):
		var squad_list: Array = _squads[sid] as Array
		squad_list.erase(enemy)
		var remaining: int = 0
		for item: Variant in squad_list:
			var member: EnemyAI = item as EnemyAI
			if is_instance_valid(member) and not member.is_queued_for_deletion() and not member.is_defeated():
				remaining += 1
		if remaining == 0:
			_squads.erase(sid)
			squad_cleared.emit(sid)


func _prune_invalid_enemies() -> void:
	var kept: Array[EnemyAI] = []
	for enemy: EnemyAI in _enemies:
		if is_instance_valid(enemy) and not enemy.is_queued_for_deletion() and not enemy.is_defeated():
			kept.append(enemy)
	_enemies = kept


func _ensure_enemy_scene_loaded() -> void:
	if _enemy_scene == null and ResourceLoader.exists(ENEMY_SCENE_PATH):
		_enemy_scene = ResourceLoader.load(ENEMY_SCENE_PATH) as PackedScene


func _instantiate_enemy() -> EnemyAI:
	if _enemy_scene != null:
		var inst: EnemyAI = _enemy_scene.instantiate() as EnemyAI
		if inst != null:
			return inst
	return EnemyAI.new()
