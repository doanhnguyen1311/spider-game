shader_type spatial;

varying flat int finish;
varying vec3 pigment;

void vertex() {
	finish = int(round(UV.x));
	pigment = COLOR.rgb;
	if (finish == 1 || finish == 6) {
		pigment *= INSTANCE_CUSTOM.rgb;
	}
	// UV.y assigns a signed hip or shoulder pivot to each limb.
	float limb = UV.y;
	if (abs(limb) > 0.5) {
		bool leg = abs(limb) < 1.5;
		float pivot = leg ? 0.9 : 1.39;
		float angle = sin(TIME * 7.8 + INSTANCE_CUSTOM.a * 6.28318) * sign(limb) * (leg ? 0.42 : -0.35);
		mat2 swing = mat2(vec2(cos(angle), sin(angle)), vec2(-sin(angle), cos(angle)));
		VERTEX.yz = swing * (VERTEX.yz - vec2(pivot, 0.0)) + vec2(pivot, 0.0);
		NORMAL.yz = swing * NORMAL.yz;
	}
}

void fragment() {
	ALBEDO = pigment;
	ROUGHNESS = (finish == 1 || finish == 2) ? 0.2 : 0.78;
	METALLIC = finish == 1 ? 0.55 : (finish == 2 ? 0.3 : 0.0);
	EMISSION = (finish == 3) ? pigment * 2.0 : vec3(0.0);
}
