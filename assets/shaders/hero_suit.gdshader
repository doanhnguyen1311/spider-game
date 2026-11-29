shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec4 suit_color : source_color = vec4(0.72, 0.035, 0.06, 1.0);
uniform float wetness : hint_range(0.0, 1.0) = 0.0;
uniform float roughness = 0.46;
uniform float metallic = 0.08;
uniform float weave_scale : hint_range(8.0, 160.0) = 72.0;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 345.45));
	p += dot(p, p + 34.345);
	return fract(p.x * p.y);
}

void fragment() {
	vec2 weave_uv = UV * weave_scale;
	float warp = sin(weave_uv.x + sin(weave_uv.y * 0.41)) * 0.5 + 0.5;
	float weft = sin(weave_uv.y + sin(weave_uv.x * 0.37)) * 0.5 + 0.5;
	float weave = (warp + weft) * 0.5;
	float grain = hash21(weave_uv) * 0.08;
	vec2 ribs = abs(sin(vec2(UV.x * 28.0, UV.y * 30.0 + 0.45 * cos(UV.x * 56.0))));
	float web_line = 1.0 - smoothstep(0.02, 0.13, min(ribs.x, ribs.y));
	float detail = 1.0 - smoothstep(0.18, 1.2, length(fwidth(weave_uv)));
	weave = mix(0.5, weave, detail);
	ALBEDO = suit_color.rgb * (0.91 + weave * 0.10 + grain) * mix(1.0, 0.74, web_line);
	ROUGHNESS = mix(roughness, 0.16, wetness) + (1.0 - weave) * 0.08;
	METALLIC = metallic;
	RIM = 0.22 + wetness * 0.25;
	RIM_TINT = 0.25;
	SPECULAR = mix(0.45, 0.9, wetness);
	NORMAL_MAP = vec3(vec2(0.5) + (vec2(warp, weft) - 0.5) * 0.10 * detail - vec2(dFdx(web_line), dFdy(web_line)) * 0.05, 1.0);
}
