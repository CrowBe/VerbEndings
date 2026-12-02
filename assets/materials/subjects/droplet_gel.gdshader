shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform vec4 substrate : source_color = vec4(0.94, 0.86, 0.70, 1.0);

varying vec3 local_point;

void vertex() {
	local_point = VERTEX;
}

void fragment() {
	vec3 n = normalize(NORMAL);
	float rim = pow(1.0 - clamp(dot(n, normalize(VIEW)), 0.0, 1.0), 2.5);
	float crown = smoothstep(0.08, 1.18, local_point.y);
	// Denser pigment in the belly, with light scattering through the thin edges.
	vec3 deep = substrate.rgb * vec3(0.52, 0.64, 0.76);
	vec3 gel = mix(deep, substrate.rgb, 0.18 + 0.82 * crown);
	gel = mix(gel, vec3(1.0), 0.21 * rim);
	// Two softbox reflections follow the curved glass even in rooms without a sky.
	vec3 reflection = reflect(-normalize(VIEW), n);
	float softbox = smoothstep(0.86, 0.98, dot(reflection, normalize(vec3(-0.58, 0.71, 0.42))));
	float strip = smoothstep(0.96, 0.995, dot(reflection, normalize(vec3(0.84, 0.36, 0.28))));
	ALBEDO = gel;
	ROUGHNESS = 0.27;
	SPECULAR = 0.46;
	CLEARCOAT = 0.62;
	CLEARCOAT_ROUGHNESS = 0.25;
	EMISSION = gel * (0.045 + 0.15 * rim) + vec3(0.30, 0.32, 0.34) * (0.47 * softbox + 0.33 * strip);
}
