shader_type spatial;

uniform int strategy : hint_range(0, 2) = 0;
uniform vec4 plate : source_color = vec4(0.43, 0.49, 0.50, 1.0);
uniform vec4 inset : source_color = vec4(0.15, 0.20, 0.22, 1.0);
uniform vec4 paint : source_color = vec4(0.95, 0.78, 0.36, 1.0);
uniform vec4 ceramic : source_color = vec4(0.88, 0.89, 0.82, 1.0);
varying vec2 metres;

void vertex() {
	metres = VERTEX.xz;
}

float band(float d, float width, float aa) {
	return 1.0 - smoothstep(width - aa, width + aa, abs(d));
}

float segment(vec2 p, vec2 a, vec2 b) {
	vec2 ab = b - a;
	return length(p - a - ab * clamp(dot(p - a, ab) / dot(ab, ab), 0.0, 1.0));
}

void fragment() {
	vec2 p = metres;
	vec2 q = abs(p);
	float aa = max(max(fwidth(p.x), fwidth(p.y)), 0.002);
	// Chamfered landing field inside a square steel mounting plate.
	float edge = max(max(q.x, q.y), (q.x + q.y + 0.75) * 0.5);
	float perimeter = smoothstep(3.71 - aa, 3.71 + aa, edge);
	vec3 colour = mix(plate.rgb, inset.rgb, perimeter);
	float rim = band(edge - 3.54, 0.095, aa);
	float interrupted = smoothstep(1.15 - aa, 1.15 + aa, min(q.x, q.y));
	colour = mix(colour, paint.rgb, rim * (0.25 + 0.75 * interrupted));
	float mid = 1.0 - smoothstep(1.74 - aa, 1.74 + aa, length(p));
	colour = mix(colour, inset.rgb, mid * 0.85);
	float ticks = band(length(p) - 1.97, 0.042, aa) * smoothstep(0.15, 0.26, min(q.x, q.y));
	colour = mix(colour, ceramic.rgb, ticks);
	// Mirrored half-stencils: approach chevrons, a shelter shield and a branching route.
	vec2 h = vec2(q.x, p.y);
	float icon;
	if (strategy == 0) {
		icon = min(segment(h, vec2(0.0, -0.88), vec2(0.82, -0.12)),
			segment(h, vec2(0.0, -0.08), vec2(0.82, 0.68)));
	} else if (strategy == 1) {
		icon = min(segment(h, vec2(0.0, -0.83), vec2(0.79, -0.65)),
			min(segment(h, vec2(0.79, -0.65), vec2(0.65, 0.32)),
			segment(h, vec2(0.65, 0.32), vec2(0.0, 0.89))));
	} else {
		icon = min(segment(h, vec2(0.0, 0.92), vec2(0.0, 0.05)),
			min(segment(h, vec2(0.0, 0.05), vec2(0.75, -0.64)),
			segment(h, vec2(0.75, -0.64), vec2(0.75, -0.98))));
	}
	colour = mix(colour, paint.rgb, band(icon, 0.115, aa));
	float ruler = band(mod(p.x + 0.24, 0.48) - 0.24, 0.046, aa)
		* band(q.y - 3.33, 0.14, aa) * (1.0 - smoothstep(0.90, 1.0, q.x));
	ALBEDO = mix(colour, ceramic.rgb, ruler);
	METALLIC = 0.24;
	ROUGHNESS = 0.52 + 0.15 * rim;
}
