class_name SaveManager
extends RefCounted

## Atomic JSON progression persistence and ConfigFile graphics/audio settings storage.

const DEFAULT_SAVE_PATH: String = "user://save_data.json"
const DEFAULT_SETTINGS_PATH: String = "user://settings.cfg"

static func save_progression(
	progression: ProgressionSystem,
	mission_mgr: MissionManager,
	city_seed: int,
	path: String = DEFAULT_SAVE_PATH
) -> bool:
	var payload: Dictionary = {
		"version": 1,
		"city_seed": city_seed,
		"progression": progression.to_dict() if progression != null else {},
		"completed_missions_mgr": mission_mgr.get_completed_count() if mission_mgr != null else 0,
		"saved_at_unix": int(Time.get_unix_time_from_system())
	}

	var json_text: String = JSON.stringify(payload, "\t")
	var base_dir: String = path.get_base_dir()
	if not base_dir.is_empty():
		var abs_dir: String = ProjectSettings.globalize_path(base_dir)
		DirAccess.make_dir_recursive_absolute(abs_dir)

	var tmp_path: String = path + ".tmp"
	var tmp_file: FileAccess = FileAccess.open(tmp_path, FileAccess.WRITE)
	if tmp_file == null:
		return false

	tmp_file.store_string(json_text)
	tmp_file.flush()
	tmp_file.close()

	var abs_tmp: String = ProjectSettings.globalize_path(tmp_path)
	var abs_dest: String = ProjectSettings.globalize_path(path)
	var rename_err: Error = DirAccess.rename_absolute(abs_tmp, abs_dest)
	if rename_err != OK:
		# Fallback to direct write if cross-filesystem rename is unsupported.
		var direct_file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
		if direct_file == null:
			return false
		direct_file.store_string(json_text)
		direct_file.flush()
		direct_file.close()
		if FileAccess.file_exists(tmp_path):
			DirAccess.remove_absolute(abs_tmp)
	return true

static func load_progression(path: String = DEFAULT_SAVE_PATH) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}

	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}

	var raw_text: String = file.get_as_text()
	file.close()
	if raw_text.strip_edges().is_empty():
		return {}

	var parser: JSON = JSON.new()
	var err: Error = parser.parse(raw_text)
	if err != OK:
		return {}

	var parsed: Variant = parser.data
	if not (parsed is Dictionary):
		return {}
	return parsed as Dictionary

static func has_save(path: String = DEFAULT_SAVE_PATH) -> bool:
	return FileAccess.file_exists(path)

static func save_settings(settings: GraphicsSettings, path: String = DEFAULT_SETTINGS_PATH) -> bool:
	if settings == null:
		return false

	var base_dir: String = path.get_base_dir()
	if not base_dir.is_empty():
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(base_dir))

	var cfg: ConfigFile = ConfigFile.new()
	cfg.set_value("graphics", "quality_preset", settings.quality_preset)
	cfg.set_value("graphics", "shadow_quality", settings.shadow_quality)
	cfg.set_value("graphics", "render_scale", settings.render_scale)
	cfg.set_value("graphics", "msaa_mode", settings.msaa_mode)
	cfg.set_value("graphics", "max_fps", settings.max_fps)
	cfg.set_value("graphics", "weather_preset", settings.weather_preset)

	cfg.set_value("controls", "mouse_sensitivity", settings.mouse_sensitivity)
	cfg.set_value("controls", "camera_shake_enabled", settings.camera_shake_enabled)

	cfg.set_value("audio", "master_volume_db", settings.master_volume_db)
	cfg.set_value("audio", "sfx_volume_db", settings.sfx_volume_db)
	cfg.set_value("audio", "ambience_volume_db", settings.ambience_volume_db)

	return cfg.save(path) == OK

static func load_settings(path: String = DEFAULT_SETTINGS_PATH) -> GraphicsSettings:
	var settings: GraphicsSettings = GraphicsSettings.new()
	if not FileAccess.file_exists(path):
		return settings

	var cfg: ConfigFile = ConfigFile.new()
	if cfg.load(path) != OK:
		return settings

	settings.quality_preset = clampi(int(cfg.get_value("graphics", "quality_preset", settings.quality_preset)), 0, 2)
	settings.shadow_quality = clampi(int(cfg.get_value("graphics", "shadow_quality", settings.shadow_quality)), 0, 3)
	settings.render_scale = clampf(float(cfg.get_value("graphics", "render_scale", settings.render_scale)), 0.5, 1.0)
	settings.msaa_mode = clampi(int(cfg.get_value("graphics", "msaa_mode", settings.msaa_mode)), 0, 2)
	settings.max_fps = maxi(0, int(cfg.get_value("graphics", "max_fps", settings.max_fps)))
	settings.weather_preset = str(cfg.get_value("graphics", "weather_preset", settings.weather_preset))

	settings.mouse_sensitivity = clampf(float(cfg.get_value("controls", "mouse_sensitivity", settings.mouse_sensitivity)), 0.1, 5.0)
	settings.camera_shake_enabled = bool(cfg.get_value("controls", "camera_shake_enabled", settings.camera_shake_enabled))

	settings.master_volume_db = clampf(float(cfg.get_value("audio", "master_volume_db", settings.master_volume_db)), -80.0, 6.0)
	settings.sfx_volume_db = clampf(float(cfg.get_value("audio", "sfx_volume_db", settings.sfx_volume_db)), -80.0, 6.0)
	settings.ambience_volume_db = clampf(float(cfg.get_value("audio", "ambience_volume_db", settings.ambience_volume_db)), -80.0, 6.0)

	return settings
