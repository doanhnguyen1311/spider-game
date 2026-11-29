class_name MissionData
extends RefCounted

## Data structure representing a dynamic city mission and its runtime progress.

const TYPE_STREET_AMBUSH: StringName = &"STREET_AMBUSH"
const TYPE_ROOFTOP_TIME_TRIAL: StringName = &"ROOFTOP_TIME_TRIAL"
const TYPE_ROOFTOP_STRONGHOLD: StringName = &"ROOFTOP_STRONGHOLD"

const STATE_AVAILABLE: StringName = &"AVAILABLE"
const STATE_ACTIVE: StringName = &"ACTIVE"
const STATE_COMPLETED: StringName = &"COMPLETED"
const STATE_FAILED: StringName = &"FAILED"

var id: String = ""
var title: String = ""
var mission_type: StringName = TYPE_STREET_AMBUSH
var origin: Vector3 = Vector3.ZERO
var waypoints: Array[Vector3] = []
var enemy_archetypes: Array[StringName] = []
var time_limit: float = 0.0
var reward_xp: int = 150
var state: StringName = STATE_AVAILABLE

var objective_text: String = ""
var progress: int = 0
var total: int = 0
var time_left: float = 0.0

func is_combat_mission() -> bool:
	return mission_type == TYPE_STREET_AMBUSH or mission_type == TYPE_ROOFTOP_STRONGHOLD

func is_time_trial() -> bool:
	return mission_type == TYPE_ROOFTOP_TIME_TRIAL

func get_type_display_name() -> String:
	match mission_type:
		TYPE_STREET_AMBUSH:
			return "Street Ambush"
		TYPE_ROOFTOP_TIME_TRIAL:
			return "Time Trial"
		TYPE_ROOFTOP_STRONGHOLD:
			return "Stronghold"
		_:
			return "Mission"

func get_accent_color() -> Color:
	match mission_type:
		TYPE_STREET_AMBUSH:
			return Color(1.0, 0.30, 0.24, 0.85)
		TYPE_ROOFTOP_TIME_TRIAL:
			return Color(0.20, 0.86, 1.0, 0.85)
		TYPE_ROOFTOP_STRONGHOLD:
			return Color(1.0, 0.65, 0.16, 0.85)
		_:
			return Color(0.95, 0.95, 0.95, 0.85)
