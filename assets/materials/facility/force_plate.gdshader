shader_type spatial;

varying vec2 pos;

void vertex() {
	pos = VERTEX.xz;
}

void fragment() {
	float aa = max(max(fwidth(pos.x), fwidth(pos.y)), 0.002);
	float radius = length(pos);
	vec2 corner = abs(pos);
	float edge = max(corner.x, corner.y);
	float recess = smoothstep(1.93 - aa, 1.93 + aa, radius);
	vec3 base = mix(vec3(0.22, 0.29, 0.30), vec3(0.11, 0.15, 0.16), recess);
	float ring = 1.0 - smoothstep(0.048 - aa, 0.048 + aa, abs(radius - 1.80));
	float zero = (1.0 - smoothstep(0.04 - aa, 0.04 + aa, min(corner.x, corner.y)))
		* (1.0 - smoothstep(0.46, 0.48, radius));
	float scale = smoothstep(1.55, 1.60, radius) * (1.0 - smoothstep(1.77, 1.79, radius));
	float tick = 1.0 - smoothstep(0.025 - aa, 0.025 + aa,
		radius * abs(sin(atan(pos.y, pos.x + 0.00001) * 12.0)) / 12.0);
	base = mix(base, vec3(0.78, 0.80, 0.69), max(zero, max(ring, tick * scale)));
	float corner_tag = smoothstep(2.16, 2.2, edge) * smoothstep(1.68, 1.72, min(corner.x, corner.y));
	ALBEDO = mix(base, vec3(0.68, 0.47, 0.14), corner_tag);
	ROUGHNESS = 0.55;
	METALLIC = 0.32;
}
