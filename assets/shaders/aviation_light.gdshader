shader_type spatial;
render_mode unshaded;
varying flat float phase;
void vertex() {
	phase = fract(dot(MODEL_MATRIX[3].xz, vec2(0.027, 0.013)));
}
void fragment() {
	float pulse = 1.0 - smoothstep(0.04, 0.17, fract(TIME * 0.56 + phase));
	ALBEDO = vec3(0.20 + pulse * 1.8, 0.012, 0.006);
}
