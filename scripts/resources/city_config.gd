class_name CityConfig
extends Resource

## Tunable procedural city dimensions, chunk streaming, and district density.

@export_group("World Grid")
@export var seed: int = 42026
@export var chunk_size: float = 96.0
@export var stream_radius: int = 3
@export var road_width: float = 16.0
@export var sidewalk_width: float = 4.0
@export var alley_width: float = 6.0

@export_group("Building Heights")
@export var downtown_min_height: float = 62.0
@export var downtown_max_height: float = 142.0
@export var midtown_min_height: float = 30.0
@export var midtown_max_height: float = 74.0
@export var park_probability: float = 0.14
@export var bridge_probability: float = 0.12

@export_group("Traffic & Optimization")
@export var traffic_cull_distance: float = 165.0
@export var detail_lod_distance: float = 210.0
@export var vehicles_per_chunk: int = 4
@export var pedestrians_per_chunk: int = 8
