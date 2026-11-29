shader_type spatial;

uniform vec2 active_lamps = vec2(2.0, 0.0);
varying flat float active;
varying flat vec3 lamp_color;

void vertex() {
	float lens = round(INSTANCE_CUSTOM.r * 2.0);
	float lit_lens = mix(active_lamps.x, active_lamps.y, step(0.5, INSTANCE_CUSTOM.g));
	active = 1.0 - step(0.1, abs(lens - lit_lens));
	lamp_color = lens < 0.5 ? vec3(1.0, 0.018, 0.006) :
		(lens < 1.5 ? vec3(1.0, 0.43, 0.015) : vec3(0.02, 0.95, 0.22));
}

void fragment() {
	ALBEDO = lamp_color * mix(0.07, 0.7, active);
	EMISSION = lamp_color * active * 3.0;
	ROUGHNESS = 0.22;
}
