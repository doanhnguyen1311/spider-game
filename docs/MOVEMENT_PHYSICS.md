# MOVEMENT PHYSICS
## Web swinging
Implement momentum-preserving pendulum movement.
Select valid attachment points on building geometry.
Use raycasts to validate attachment points.
Apply gravity and rope-length constraints.
Preserve velocity when releasing the web.
Allow controlled acceleration without abrupt velocity changes.
Render a visible web line.

## Wall traversal
Detect wall normals and surface validity.
Support wall running, climbing and transitions to rooftop movement.
Prevent clipping and invalid state transitions.

## Camera
Smooth third-person follow camera.
Collision-aware camera positioning.
Speed-dependent field of view.
Adjustable sensitivity and camera shake.

## Testing
Test low-speed swings, high-speed swings, release momentum, corner collisions, wall transitions and landing recovery.
Expose physics parameters in the editor.
