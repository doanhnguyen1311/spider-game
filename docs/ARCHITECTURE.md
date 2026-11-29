# ARCHITECTURE
## Stack
Godot 4, typed GDScript, Jolt Physics where supported.

## Modules
- PlayerController
- MovementStateMachine
- SwingController
- WallTraversalController
- CameraController
- CombatController
- CityGenerator
- NPCController
- MissionManager
- AudioManager
- SaveManager
- PerformanceMonitor

## Movement states
Idle, Running, Jumping, Falling, Swinging, WallRunning, WallClimbing, WebZipping, Landing.

## Requirements
Separate physics, rendering and input responsibilities.
Use signals for communication between independent systems.
Use resources for configurable gameplay parameters.
Avoid tightly coupled singleton dependencies.
Include a debug overlay and deterministic test scenes.
Validate every scene and script before integration.
