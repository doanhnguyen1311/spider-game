# Crimson Weaver — Development Log

## Phase 1: Foundation (2026-11-28)
- Installed Godot 4.7.2-stable (Linux x86_64) and verified headless execution.
- Configured `project.godot` with `gl_compatibility` renderer, `Jolt Physics`, 3D physics layer names, and complete input action bindings (`WASD`, `Space`, `Shift`, `RMB`, `E`, `Q`, `LMB`, `R`/`MMB`, `X`, `F`, `C`/`Ctrl`, `Esc`, `F3`).
- Established modular architecture (`PhysicsLayers`, `GameEvents`, `Resource` configs, `PlayerInput`, baseline `PlayerController`, `test_sandbox.tscn`, and `run_validation.gd`).

## Phase 2: Traversal & Camera (2026-11-28)
- Implemented `MovementStateMachine` with all 9 states (`Idle`, `Running`, `Jumping`, `Falling`, `Swinging`, `WallRunning`, `WallClimbing`, `WebZipping`, `Landing`).
- Implemented `SwingController` (17-ray smart anchor selection, momentum-preserving pendulum constraint, ground-skim reel assist, release boost, swing jump, and multi-ray web-zip targeting).
- Implemented `WallTraversalController` (wall-normal detection, wall run/climb, smooth rooftop ledge mantle, detach cooldown) and `CameraController` (`SpringArm3D` occlusion, speed-dependent FOV, swing banking, trauma shake).
- Integrated `HeroVisualRig` (articulated 3D suit + 17-state `AnimationTree`), `WebLineRenderer`, and `AudioManager` (17 synthesized procedural `.wav` assets + speed-reactive wind).

## Phase 3: Procedural City & Environment (2026-11-28)
- Implemented deterministic chunked `CityGenerator` & `CityChunk` (`96m` grid, Downtown skyscrapers with setbacks/skybridges, Midtown towers, Parks, Overpasses, `building_facade.gdshader`, `NavigationRegion3D`, LOD visibility ranges).
- Implemented `TrafficPedestrianSim` (`MultiMeshInstance3D` pooled vehicles & pedestrians with distance culling) and `EnvironmentController` (4 weather/time presets).
- Headless validation (`--phase=1,2,3`): **46/46 assertions passed** with zero script/runtime errors.

## Phase 4: Combat & Enemy AI (2026-11-28)
- Implemented `CombatController` (4-hit melee combo with input buffering, soft target lock, aerial juggling, dodge i-frames + Perfect Dodge focus/slow-mo, 5-charge `WebProjectile` immobilization, Focus-driven Cinematic Finishers, out-of-combat health regen, and seamless rooftop KO respawn).
- Implemented `EnemyAI` (`Striker`, `Enforcer`, `Marksman` procedural meshes, floating health bars, attack telegraph rings + Spider-Sense trigger, web cocoon immobilization, `NavigationAgent3D` pursuit, full 6-state FSM: `PATROL`, `ALERT`, `PURSUIT`, `ATTACK`, `STAGGER`, `RETREAT`) and `NPCController` squad management & distance throttling.

## Phase 5: Missions, Progression & Save System (2026-11-28)
- Implemented `MissionManager` & `MissionBeacon` maintaining 3–4 discoverable dynamic city events (`STREET_AMBUSH`, `ROOFTOP_TIME_TRIAL`, `ROOFTOP_STRONGHOLD`) around the player without restarting.
- Implemented `ProgressionSystem` (XP, leveling, skill points, 5 multi-tier live-scaling skills) and atomic `SaveManager` (`user://save_data.json` & `user://settings.cfg`).
- Implemented `PerformanceMonitor` sampling FPS, frame/physics ms, draw calls, active chunks, active enemies, and traffic counts.

## Phase 6: UI, Polish & Full Validation (2026-11-28)
- Implemented `GameHUD` (speed lines shader, damage & Spider-Sense pulses, dynamic reticle + screen-space Web Zip lock brackets, compass + mission beacons, vitals, speedometer, combo/toast banners), tabbed `PauseMenu` (Upgrades + live Low/Medium/High Graphics/Audio/Weather Settings), `DebugOverlay` (`F3`), and `MainMenu` with custom city seed support.
- Full headless validation (`--phase=all`): **191/191 assertions passed** with zero script/runtime errors.

## Phase 7: Release & Export (2026-11-28)
- Configured `export_presets.cfg` with `Linux/X11` (`build/linux/crimson_weaver.x86_64` + `.pck`) and `Windows Desktop` (`build/windows/crimson_weaver.exe` + `.pck`) using Godot 4.7.2-stable export templates.
- Exported release builds for both Linux x86_64 and Windows x86_64 and smoke-tested the exported Linux binary headless.
- Updated `README.md` with controls, architecture summary, validation commands, and launch instructions.

## Phase 8: Realism Upgrade & Polish (2026-11-29)
- Fixed entry scene routing to `res://scenes/ui/main_menu.tscn` (replacing the Phase 1 placeholder) and added regression checks in `run_validation.gd`.
- Upgraded shaders & environment: Parallax Interior Mapping in `building_facade.gdshader`, wet-puddle `road_surface.gdshader`, drifting-cloud `atmosphere_sky.gdshader`, `hero_suit.gdshader`, ACES Filmic tonemapping, and `Rainy Night` weather preset with rain particles and distant lightning.
- Upgraded traversal, combat, city & audio: Dive Bomb, Point Launch, catenary web lines + anchor splats, `TraversalEffects` (`top_level` shockwave rings, splashes, limb wind ribbons), Web Strike, hitstop, 3D impact VFX, web-pinned KO visuals, cycling traffic lights, neon storefronts, multi-variant traffic, animated pedestrians, and 25 synthesized audio assets with altitude-reactive suit flutter, surface/wet footsteps & landings, `web_creak`, `city_horn`, and adaptive music.
- Fixed `city_agent.gdshader` flat integer finish interpolation, wired all 25 audio streams and SFX aliases in `AudioManager`, guarded `TraversalEffects` shockwave ring/limb transforms, updated `MainMenu` controls & docs, and re-exported Linux/Windows release builds.



