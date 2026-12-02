shader_type spatial;

// Local metres keep the joints on the Laboratory grid as the three rooms rotate.
varying vec3 local_pos;

void vertex() {
	local_pos = VERTEX;
}

float stripe(float distance_to_line, float half_width, float footprint) {
	return 1.0 - smoothstep(half_width - footprint, half_width + footprint, abs(distance_to_line));
}

void fragment() {
	vec2 p = local_pos.xz;
	vec2 aa = max(fwidth(p) * 0.55, vec2(0.001));
	vec2 bay = floor(p / 4.0);
	vec2 folded = abs(mod(p + 2.0, 4.0) - 2.0);
	float seam = max(stripe(folded.x, 0.018, aa.x), stripe(folded.y, 0.018, aa.y));
	float batch = fract(sin(dot(bay, vec2(12.9898, 78.233))) * 43758.55);
	vec3 porcelain = mix(vec3(0.44, 0.48, 0.49), vec3(0.51, 0.54, 0.54), batch);
	vec3 colour = mix(porcelain, vec3(0.13, 0.17, 0.18), seam * 0.78);

	// Small registration crosses sit inside the joint, away from the boot path.
	vec2 marks = abs(mod(p - 0.18 + 2.0, 4.0) - 2.0);
	float cross_mark = max(
		stripe(marks.x, 0.014, aa.x) * stripe(marks.y, 0.105, aa.y),
		stripe(marks.y, 0.014, aa.y) * stripe(marks.x, 0.105, aa.x));
	colour = mix(colour, vec3(0.20, 0.24, 0.24), 0.70 * cross_mark);

	float radius = max(abs(p.x), abs(p.y));
	float across = abs(p.x) > abs(p.y) ? p.y : p.x;
	float edge_aa = max(aa.x, aa.y);
	float drain = stripe(radius - 23.5, 0.21, edge_aa);
	float grate = stripe(mod(across + 0.09, 0.18) - 0.09, 0.031, edge_aa);
	colour = mix(colour, mix(vec3(0.065, 0.09, 0.10), vec3(0.26, 0.30, 0.31), grate), drain);
	// A broken white survey line picks out the perimeter from Drop height.
	float line = stripe(radius - 22.85, 0.045, edge_aa);
	float dash = smoothstep(0.23 - edge_aa, 0.23 + edge_aa, mod(across, 2.0));
	ALBEDO = mix(colour, vec3(0.79, 0.79, 0.70), line * dash);
	ROUGHNESS = mix(0.66, 0.43, drain);
	METALLIC = 0.06 + drain * 0.42;
}
