shader_type spatial;

varying vec3 local_pos;
varying vec3 local_normal;

void vertex() {
	local_pos = VERTEX;
	local_normal = NORMAL;
}

void fragment() {
	float along = abs(local_normal.z) > 0.5 ? local_pos.x : local_pos.z;
	float aa = max(fwidth(along), 0.003);
	float module = abs(mod(along + 1.0, 2.0) - 1.0);
	float joint = 1.0 - smoothstep(0.045 - aa, 0.045 + aa, module);
	float face = 1.0 - smoothstep(0.38, 0.43, abs(local_pos.y));
	float bracket = 1.0 - smoothstep(0.12 - aa, 0.12 + aa, module);
	vec3 rubber = vec3(0.065, 0.089, 0.095);
	// The striking face has three horizontal compression ribs between steel shoes.
	float ridge = smoothstep(0.34, 0.76, cos(local_pos.y * 38.0));
	vec3 base = mix(vec3(0.25, 0.29, 0.30), rubber * (0.82 + 0.36 * ridge), face);
	base = mix(base, vec3(0.42, 0.46, 0.45), bracket);
	base = mix(base, vec3(0.027, 0.041, 0.045), joint);
	// On the top face the diagonal paint crosses both orientations of buffer.
	float diagonal = local_pos.x + local_pos.z;
	float paint_aa = max(fwidth(diagonal), 0.003);
	float stencil = abs(mod(diagonal + 1.0, 2.0) - 1.0);
	float marker = smoothstep(0.43, 0.46, local_pos.y)
		* (1.0 - smoothstep(0.29 - paint_aa, 0.29 + paint_aa, stencil));
	ALBEDO = mix(base, vec3(0.71, 0.48, 0.12), marker);
	ROUGHNESS = mix(0.48, 0.86, face * (1.0 - bracket));
	METALLIC = 0.38 * (1.0 - face * (1.0 - bracket));
}
