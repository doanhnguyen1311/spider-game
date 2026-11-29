# Crimson Weaver

A native 3D open-world superhero web-swinging and combat game built with **Godot 4.7.2**, typed **GDScript**, **Jolt Physics**, procedural city streaming, custom shaders, and synthesized original audio.

## Key Features
- **Physics-Based Web Swinging**: 17-ray smart building anchor selection, momentum-preserving pendulum solver, ground-skim reel assist, sweet-spot release boost, swing jump, airborne Dive Bomb, aimed Web Zip traversal, Point Launch, and animated catenary web strands with anchor splats.
- **Wall Running, Climbing & Parkour**: Normal-validated wall running, 4-way climbing, rooftop ledge mantling without clipping, momentum-retaining parkour landing rolls, mid-air tricks, and dust/splash/shockwave traversal VFX.
- **Third-Person Camera**: Collision-aware `SpringArm3D`, speed-dependent FOV (`72°`–`94°`), swing banking roll, velocity look-ahead, dive lag, and configurable trauma shake.
- **Procedural Open-World City**: Deterministic seeded `96m` chunk streaming (`7×7` grid), Downtown skyscrapers with setbacks and skybridges, Midtown towers, Parks, Overpasses, Parallax Interior Mapping facade shader, procedural wet-puddle road & sidewalk shader, `NavigationRegion3D` per chunk, neon signage, cycling traffic lights, and pooled `MultiMeshInstance3D` multi-variant traffic & animated pedestrians.
- **Combat & Enemy AI**: 4-hit buffered melee combos, soft target lock, aerial juggling, Web Strike gap-closer, hitstop & 3D impact VFX, dodge i-frames + Perfect Dodge slow-motion & Focus surge, 5-charge Web-Shot immobilization, Focus-driven Cinematic Finishers, and 3 enemy archetypes (`Striker`, `Enforcer`, `Marksman`) using a 6-state FSM (`PATROL`, `ALERT`, `PURSUIT`, `ATTACK`, `STAGGER`, `RETREAT`).
- **Dynamic Missions & Progression**: Endless discoverable city events (`STREET_AMBUSH`, `ROOFTOP_TIME_TRIAL`, `ROOFTOP_STRONGHOLD`), XP/leveling, 5 multi-tier live-scaling skills, and atomic JSON/ConfigFile save persistence.
- **Graphics, Audio & Debug Telemetry**: 5 atmospheric lighting/weather presets (`Golden Sunset`, `Bright Noon`, `Overcast Dusk`, `Neon Night`, `Rainy Night`) with drifting clouds, rain particles & distant lightning, Low/Medium/High quality presets, 25 original synthesized `.wav` assets with altitude-reactive wind/suit flutter & adaptive music, speed-lines shader, tabbed Pause Menu, and `F3` Debug Overlay.

## Controls
| Input | Action |
| :--- | :--- |
| `W / A / S / D` | Move / Swing Pump & Steer |
| `Mouse` | Orbit Camera |
| `Space` | Jump / Point Launch / Wall Kick-Off |
| `Left Shift` | Sprint / Wall Run / Airborne Dive Bomb |
| `Right Mouse` | Hold to Web Swing |
| `E` | Web Zip to Targeted Building/Ledge |
| `Q` | Dodge / Perfect Dodge |
| `Left Mouse` | Melee Attack Combo / Aerial Combo |
| `T` | Web Strike (zip kick locked target) |
| `R` or `Middle Mouse` | Fire Web-Shot (3 hits immobilize) |
| `X` | Cinematic Finisher (at 100% Focus) |
| `C` or `Left Ctrl` | Air Trick (grants Focus & XP) |
| `F` | Interact / Start Mission Beacon |
| `Escape` | Pause Menu (Upgrades, Settings, Save) |
| `F3` | Toggle Telemetry Debug Overlay |

## Running Locally

### Play Exported Builds
- **Linux (x86_64)**:
  ```bash
  ./build/linux/crimson_weaver.x86_64
  ```
- **Windows (x86_64)**:
  Run `build/windows/crimson_weaver.exe` (keep `crimson_weaver.pck` in the same folder).

### Open in Godot 4.7+
Open `/home/doanh/Documents/Spiderman-game/project.godot` in Godot 4.7.2-stable (or launch directly with `godot4 --path .`).

### Run Headless Automated Validation
```bash
godot4 --headless --path . --import --quit
godot4 --headless --path . --script scripts/tests/run_validation.gd -- --phase=all
```

### Regenerate Procedural Audio Assets
```bash
python3 tools/generate_audio.py
```
