class_name AudioManager
extends Node3D

## Procedural audio pool, 3D spatial SFX, and speed-reactive wind/ambience manager.

const SFX_POOL_SIZE: int = 8
const SPATIAL_POOL_SIZE: int = 6
const AUDIO_DIR: String = "res://assets/audio/"

const STREAM_FILES: Dictionary = {
	&"wind_loop": "wind_loop.wav",
	&"city_ambience_loop": "city_ambience_loop.wav",
	&"adaptive_music_loop": "adaptive_music_loop.wav",
	&"suit_flutter_loop": "suit_flutter_loop.wav",
	&"city_horn": "city_horn.wav",
	&"web_shoot": "web_shoot.wav",
	&"web_attach": "web_attach.wav",
	&"web_creak": "web_creak.wav",
	&"web_zip": "web_zip.wav",
	&"swing_whoosh": "swing_whoosh.wav",
	&"footstep_01": "footstep_01.wav",
	&"footstep_02": "footstep_02.wav",
	&"footstep_metal": "footstep_metal.wav",
	&"footstep_wet": "footstep_wet.wav",
	&"land_impact": "land_impact.wav",
	&"land_metal": "land_metal.wav",
	&"land_wet": "land_wet.wav",
	&"punch_hit": "punch_hit.wav",
	&"heavy_hit": "heavy_hit.wav",
	&"finisher_hit": "finisher_hit.wav",
	&"dodge_whoosh": "dodge_whoosh.wav",
	&"spider_sense": "spider_sense.wav",
	&"mission_start": "mission_start.wav",
	&"mission_complete": "mission_complete.wav",
	&"ui_click": "ui_click.wav",
}

var wind_player: AudioStreamPlayer
var ambience_player: AudioStreamPlayer
var music_player: AudioStreamPlayer
var suit_flutter_player: AudioStreamPlayer

var _events: GameEvents
var _streams: Dictionary = {}
var _sfx_pool: Array[AudioStreamPlayer] = []
var _spatial_pool: Array[AudioStreamPlayer3D] = []
var _sfx_cursor: int = 0
var _spatial_cursor: int = 0
var _footstep_toggle: bool = false

var _master_volume_db: float = 0.0
var _sfx_volume_db: float = 0.0
var _ambience_volume_db: float = -3.0

var _target_speed: float = 0.0
var _smoothed_speed: float = 0.0
var _current_wind_db: float = -40.0
var _current_wind_pitch: float = 0.75
var _is_headless: bool = false
var _smoothed_altitude: float = 0.0
var _music_intensity: float = 0.0
var _wet_weather: bool = false


func _init() -> void:
	_is_headless = (
		DisplayServer.get_name().to_lower().contains("headless")
		or AudioServer.get_driver_name().to_lower().contains("dummy")
	)
	_preload_streams()


func _ready() -> void:
	_ensure_pools_created()
	_configure_loop_players()
	apply_volumes(_master_volume_db, _sfx_volume_db, _ambience_volume_db)


func _process(delta: float) -> void:
	_smoothed_speed = lerpf(_smoothed_speed, _target_speed, clampf(delta * 6.5, 0.0, 1.0))
	var player: Node3D = get_parent().get_node_or_null("Player") as Node3D
	var altitude: float = player.global_position.y if player != null else 0.0
	_smoothed_altitude = lerpf(_smoothed_altitude, clampf(altitude / 90.0, 0.0, 1.0), clampf(delta * 3.0, 0.0, 1.0))
	var speed_ratio: float = clampf(_smoothed_speed / 45.0, 0.0, 1.0)
	var target_db: float = lerpf(-40.0, -4.0, pow(speed_ratio, 0.85)) + lerpf(0.0, 4.0, _smoothed_altitude) + _ambience_volume_db
	var target_pitch: float = lerpf(0.75, 1.45, speed_ratio)

	_current_wind_db = lerpf(_current_wind_db, target_db, clampf(delta * 8.0, 0.0, 1.0))
	_current_wind_pitch = lerpf(_current_wind_pitch, target_pitch, clampf(delta * 8.0, 0.0, 1.0))

	if wind_player != null:
		wind_player.volume_db = clampf(_current_wind_db, -80.0, 6.0)
		wind_player.pitch_scale = clampf(_current_wind_pitch, 0.5, 2.0)
		if not _is_headless and wind_player.stream != null and not wind_player.playing and wind_player.is_inside_tree():
			wind_player.play()

	if ambience_player != null:
		ambience_player.volume_db = clampf(lerpf(-12.0, -25.0, _smoothed_altitude) + _ambience_volume_db, -80.0, 6.0)
		ambience_player.pitch_scale = lerpf(1.0, 0.92, _smoothed_altitude)
		if not _is_headless and ambience_player.stream != null and not ambience_player.playing and ambience_player.is_inside_tree():
			ambience_player.play()

	if music_player != null:
		var speed_mix: float = clampf(speed_ratio * 0.75, 0.0, 0.75)
		var target_music_db: float = lerpf(-34.0, -10.0, clampf(maxf(_music_intensity, speed_mix), 0.0, 1.0)) + _ambience_volume_db
		music_player.volume_db = lerpf(music_player.volume_db, target_music_db, clampf(delta * 3.5, 0.0, 1.0))
		if not _is_headless and music_player.stream != null and not music_player.playing and music_player.is_inside_tree():
			music_player.play()

	if suit_flutter_player != null:
		var flutter_drive: float = clampf(speed_ratio * 0.75 + _smoothed_altitude * 0.35, 0.0, 1.0)
		var target_flutter_db: float = lerpf(-46.0, -11.0, pow(flutter_drive, 1.15)) + _ambience_volume_db
		suit_flutter_player.volume_db = clampf(lerpf(suit_flutter_player.volume_db, target_flutter_db, clampf(delta * 7.0, 0.0, 1.0)), -80.0, 6.0)
		suit_flutter_player.pitch_scale = clampf(lerpf(0.88, 1.28, flutter_drive), 0.5, 2.0)
		if not _is_headless and suit_flutter_player.stream != null and not suit_flutter_player.playing and suit_flutter_player.is_inside_tree():
			suit_flutter_player.play()
	_music_intensity = move_toward(_music_intensity, 0.0, delta * 0.28)


func setup(game_events: GameEvents) -> void:
	_events = game_events
	if _events == null:
		return

	_connect_unique(_events.swing_started, _on_swing_started)
	_connect_unique(_events.swing_ended, _on_swing_ended)
	_connect_unique(_events.web_zip_started, _on_web_zip_started)
	_connect_unique(_events.player_speed_updated, _on_player_speed_updated)
	_connect_unique(_events.player_landed, _on_player_landed)
	_connect_unique(_events.attack_performed, _on_attack_performed)
	_connect_unique(_events.hit_landed, _on_hit_landed)
	_connect_unique(_events.dodge_performed, _on_dodge_performed)
	_connect_unique(_events.finisher_performed, _on_finisher_performed)
	_connect_unique(_events.spider_sense_triggered, _on_spider_sense_triggered)
	_connect_unique(_events.mission_started, _on_mission_started)
	_connect_unique(_events.mission_completed, _on_mission_completed)
	_connect_unique(_events.sfx_requested, play_sfx)
	_connect_unique(_events.graphics_settings_changed, _on_graphics_settings_changed)
	_connect_unique(_events.weather_changed, _on_weather_changed)
	_connect_unique(_events.movement_state_changed, _on_movement_state_changed)
	_connect_unique(_events.combo_updated, _on_combo_updated)
	_connect_unique(_events.finisher_performed, _on_finisher_performed_music)


func play_sfx(sfx_name: StringName, world_pos: Vector3 = Vector3.ZERO, is_spatial: bool = false) -> void:
	var resolved_name: StringName = sfx_name
	var pitch: float = 1.0
	match sfx_name:
		&"footstep":
			_footstep_toggle = not _footstep_toggle
			if _wet_weather:
				resolved_name = &"footstep_wet"
			elif world_pos.y > 4.0:
				resolved_name = &"footstep_metal"
			else:
				resolved_name = &"footstep_01" if _footstep_toggle else &"footstep_02"
			pitch = 0.96 if _footstep_toggle else 1.04
			pitch += clampf(world_pos.y / 100.0, 0.0, 0.14)
		&"punch":
			resolved_name = &"punch_hit"
		&"web_strike":
			resolved_name = &"web_zip"
			pitch = 1.18
		&"dive_bomb":
			resolved_name = &"swing_whoosh"
			pitch = 0.78
		&"point_launch":
			resolved_name = &"web_zip"
			pitch = 1.32
		&"skill_upgrade":
			resolved_name = &"mission_complete"
			pitch = 1.15
		&"checkpoint_collect":
			resolved_name = &"ui_click"
			pitch = 1.28

	var stream: AudioStream = _streams.get(resolved_name, null) as AudioStream
	if stream == null:
		return

	_ensure_pools_created()
	if not is_inside_tree():
		return

	if is_spatial and not _spatial_pool.is_empty():
		var player_3d: AudioStreamPlayer3D = _acquire_spatial_player()
		player_3d.global_position = world_pos
		player_3d.stream = stream
		player_3d.volume_db = clampf(_sfx_volume_db, -80.0, 6.0)
		player_3d.pitch_scale = pitch
		if not _is_headless:
			player_3d.play()
	elif not _sfx_pool.is_empty():
		var player_2d: AudioStreamPlayer = _acquire_sfx_player()
		player_2d.stream = stream
		player_2d.volume_db = clampf(_sfx_volume_db, -80.0, 6.0)
		player_2d.pitch_scale = pitch
		if not _is_headless:
			player_2d.play()


func apply_volumes(master_db: float, sfx_db: float, ambience_db: float) -> void:
	_master_volume_db = master_db
	_sfx_volume_db = sfx_db
	_ambience_volume_db = ambience_db

	if AudioServer.get_bus_count() > 0:
		AudioServer.set_bus_volume_db(0, clampf(master_db, -80.0, 6.0))

	if ambience_player != null:
		ambience_player.volume_db = clampf(-14.0 + _ambience_volume_db, -80.0, 6.0)
	if music_player != null:
		music_player.volume_db = clampf(-34.0 + _ambience_volume_db, -80.0, 6.0)
	if suit_flutter_player != null:
		suit_flutter_player.volume_db = clampf(-46.0 + _ambience_volume_db, -80.0, 6.0)
	if wind_player != null:
		wind_player.volume_db = clampf(_current_wind_db, -80.0, 6.0)


func verify_loaded_streams() -> Dictionary:
	if _streams.is_empty():
		_preload_streams()

	var missing: Array[StringName] = []
	var loaded_count: int = 0
	for key: Variant in STREAM_FILES.keys():
		var sfx_key: StringName = key as StringName
		var stream: AudioStream = _streams.get(sfx_key, null) as AudioStream
		if stream != null:
			loaded_count += 1
		else:
			missing.append(sfx_key)

	return {
		"loaded": loaded_count,
		"total": STREAM_FILES.size(),
		"missing": missing,
	}


func _preload_streams() -> void:
	for key: Variant in STREAM_FILES.keys():
		var sfx_key: StringName = key as StringName
		var filename: String = str(STREAM_FILES[key])
		var full_path: String = AUDIO_DIR + filename
		if ResourceLoader.exists(full_path):
			var loaded_res: Resource = ResourceLoader.load(full_path)
			var stream: AudioStream = loaded_res as AudioStream
			if stream != null:
				if sfx_key in [&"wind_loop", &"city_ambience_loop", &"adaptive_music_loop", &"suit_flutter_loop"]:
					_configure_wav_loop(stream)
				_streams[sfx_key] = stream


func _configure_wav_loop(stream: AudioStream) -> void:
	var wav: AudioStreamWAV = stream as AudioStreamWAV
	if wav == null:
		return
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	var bytes_per_sample: int = 2
	if wav.format == AudioStreamWAV.FORMAT_8_BITS:
		bytes_per_sample = 1
	elif wav.format == AudioStreamWAV.FORMAT_16_BITS:
		bytes_per_sample = 2
	if wav.stereo:
		bytes_per_sample *= 2
	var sample_count: int = maxi(1, wav.data.size() / maxi(1, bytes_per_sample))
	wav.loop_end = sample_count


func _ensure_pools_created() -> void:
	if _sfx_pool.is_empty():
		for i: int in range(SFX_POOL_SIZE):
			var p: AudioStreamPlayer = AudioStreamPlayer.new()
			p.name = "SfxChannel_%d" % i
			p.max_polyphony = 2
			add_child(p)
			_sfx_pool.append(p)

	if _spatial_pool.is_empty():
		for i: int in range(SPATIAL_POOL_SIZE):
			var p3d: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
			p3d.name = "SpatialChannel_%d" % i
			p3d.unit_size = 8.0
			p3d.max_distance = 75.0
			p3d.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
			add_child(p3d)
			_spatial_pool.append(p3d)

	if wind_player == null:
		wind_player = AudioStreamPlayer.new()
		wind_player.name = "WindLoopPlayer"
		add_child(wind_player)

	if ambience_player == null:
		ambience_player = AudioStreamPlayer.new()
		ambience_player.name = "CityAmbiencePlayer"
		add_child(ambience_player)

	if music_player == null:
		music_player = AudioStreamPlayer.new()
		music_player.name = "AdaptiveMusicPlayer"
		add_child(music_player)

	if suit_flutter_player == null:
		suit_flutter_player = AudioStreamPlayer.new()
		suit_flutter_player.name = "SuitFlutterLoopPlayer"
		add_child(suit_flutter_player)


func _configure_loop_players() -> void:
	var wind_stream: AudioStream = _streams.get(&"wind_loop", null) as AudioStream
	if wind_player != null and wind_stream != null:
		wind_player.stream = wind_stream
		wind_player.volume_db = clampf(-40.0 + _ambience_volume_db, -80.0, 6.0)
		wind_player.pitch_scale = 0.75
		if not _is_headless and wind_player.is_inside_tree():
			wind_player.play()

	var ambience_stream: AudioStream = _streams.get(&"city_ambience_loop", null) as AudioStream
	if ambience_player != null and ambience_stream != null:
		ambience_player.stream = ambience_stream
		ambience_player.volume_db = clampf(-14.0 + _ambience_volume_db, -80.0, 6.0)
		if not _is_headless and ambience_player.is_inside_tree():
			ambience_player.play()

	var music_stream: AudioStream = _streams.get(&"adaptive_music_loop", null) as AudioStream
	if music_player != null and music_stream != null:
		music_player.stream = music_stream
		music_player.volume_db = clampf(-34.0 + _ambience_volume_db, -80.0, 6.0)
		if not _is_headless and music_player.is_inside_tree():
			music_player.play()

	var flutter_stream: AudioStream = _streams.get(&"suit_flutter_loop", null) as AudioStream
	if suit_flutter_player != null and flutter_stream != null:
		suit_flutter_player.stream = flutter_stream
		suit_flutter_player.volume_db = clampf(-46.0 + _ambience_volume_db, -80.0, 6.0)
		suit_flutter_player.pitch_scale = 0.88
		if not _is_headless and suit_flutter_player.is_inside_tree():
			suit_flutter_player.play()


func _acquire_sfx_player() -> AudioStreamPlayer:
	for p: AudioStreamPlayer in _sfx_pool:
		if not p.playing:
			return p
	var chosen: AudioStreamPlayer = _sfx_pool[_sfx_cursor]
	_sfx_cursor = (_sfx_cursor + 1) % _sfx_pool.size()
	return chosen


func _acquire_spatial_player() -> AudioStreamPlayer3D:
	for p3d: AudioStreamPlayer3D in _spatial_pool:
		if not p3d.playing:
			return p3d
	var chosen: AudioStreamPlayer3D = _spatial_pool[_spatial_cursor]
	_spatial_cursor = (_spatial_cursor + 1) % _spatial_pool.size()
	return chosen


func _connect_unique(sig: Signal, callable_target: Callable) -> void:
	if not sig.is_connected(callable_target):
		sig.connect(callable_target)


func _on_swing_started(anchor: Vector3, _hand_side: int) -> void:
	play_sfx(&"web_shoot", anchor, false)
	play_sfx(&"web_attach", anchor, true)
	if _smoothed_speed > 14.0:
		play_sfx(&"web_creak", anchor, true)


func _on_swing_ended(release_velocity: Vector3) -> void:
	if release_velocity.length() > 14.0:
		play_sfx(&"swing_whoosh")


func _on_web_zip_started(target: Vector3) -> void:
	play_sfx(&"web_shoot", target, false)
	play_sfx(&"web_zip", target, false)


func _on_player_speed_updated(speed: float, _velocity: Vector3) -> void:
	_target_speed = maxf(0.0, speed)


func _on_player_landed(impact_speed: float, rolled: bool) -> void:
	if impact_speed > 3.0:
		var player: Node3D = get_parent().get_node_or_null("Player") as Node3D if get_parent() != null else null
		var altitude: float = player.global_position.y if player != null else 0.0
		var land_sfx: StringName = &"land_wet" if _wet_weather else (&"land_metal" if altitude > 4.0 else &"land_impact")
		play_sfx(land_sfx)
	if rolled:
		play_sfx(&"dodge_whoosh")


func _on_attack_performed(combo_step: int, is_aerial: bool) -> void:
	var stream: AudioStream = _streams.get(&"dodge_whoosh", null) as AudioStream
	if stream == null or not is_inside_tree():
		return
	_ensure_pools_created()
	var player_2d: AudioStreamPlayer = _acquire_sfx_player()
	player_2d.stream = stream
	player_2d.volume_db = clampf(_sfx_volume_db - 4.0, -80.0, 6.0)
	var step_pitch: float = 1.05 + float(clampi(combo_step, 1, 4) - 1) * 0.08
	if is_aerial:
		step_pitch += 0.08
	player_2d.pitch_scale = step_pitch
	if not _is_headless:
		player_2d.play()


func _on_hit_landed(target: Node3D, damage: float, is_critical: bool) -> void:
	var use_spatial: bool = is_instance_valid(target)
	var hit_pos: Vector3 = target.global_position if use_spatial else Vector3.ZERO
	var sfx: StringName = &"heavy_hit" if (is_critical or damage >= 25.0) else &"punch_hit"
	play_sfx(sfx, hit_pos, use_spatial)


func _on_dodge_performed(_is_perfect: bool) -> void:
	play_sfx(&"dodge_whoosh")


func _on_finisher_performed(target: Node3D) -> void:
	var use_spatial: bool = is_instance_valid(target)
	var hit_pos: Vector3 = target.global_position if use_spatial else Vector3.ZERO
	play_sfx(&"finisher_hit", hit_pos, use_spatial)


func _on_spider_sense_triggered(_danger_origin: Vector3) -> void:
	play_sfx(&"spider_sense")


func _on_mission_started(_mission_id: String, _title: String, _objective_text: String) -> void:
	play_sfx(&"mission_start")


func _on_mission_completed(_mission_id: String, _title: String, _reward_xp: int) -> void:
	play_sfx(&"mission_complete")


func _on_graphics_settings_changed(settings: Resource) -> void:
	var gfx: GraphicsSettings = settings as GraphicsSettings
	if gfx != null:
		apply_volumes(gfx.master_volume_db, gfx.sfx_volume_db, gfx.ambience_volume_db)

func _on_weather_changed(preset_name: String) -> void:
	_wet_weather = preset_name.to_lower().contains("rain") or preset_name.to_lower().contains("storm")

func _on_movement_state_changed(_previous: StringName, current: StringName) -> void:
	if current == &"Swinging" or current == &"WebZipping":
		_music_intensity = maxf(_music_intensity, 0.65)

func _on_combo_updated(combo_count: int) -> void:
	_music_intensity = maxf(_music_intensity, clampf(float(combo_count) / 4.0, 0.2, 1.0))

func _on_finisher_performed_music(_target: Node3D) -> void:
	_music_intensity = 1.0
