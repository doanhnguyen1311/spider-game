shader_type spatial;
render_mode cull_back;
uniform sampler2D panels : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
varying flat float panel;
void vertex() {
	vec2 block = floor(MODEL_MATRIX[3].xz * 0.41);
	panel = mod(block.x * 7.0 + block.y * 3.0, 4.0);
}
void fragment() {
	vec3 print_color = texture(panels, vec2(UV.x, (clamp(UV.y, 0.008, 0.992) + panel) * 0.25)).rgb;
	ALBEDO = print_color;
	EMISSION = print_color * 0.95;
	ROUGHNESS = 0.43;
}
