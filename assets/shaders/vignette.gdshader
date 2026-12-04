shader_type canvas_item;
// Screen overlay: soft vignette, red damage edge pulse, safe-zone edge glow, slow-mo edge tint and a
// full-screen flash, composited in one pass (no screen texture: cheap on phones).

uniform vec2 size = vec2(720.0, 1280.0);
uniform vec4 vig_color : source_color = vec4(0.35, 0.08, 0.3, 1.0);
uniform float vig_strength = 0.28;
uniform float damage = 0.0;
uniform vec4 damage_color : source_color = vec4(1.0, 0.12, 0.22, 1.0);
uniform float safe = 0.0;
uniform vec4 safe_color : source_color = vec4(0.45, 1.0, 0.85, 1.0);
uniform float slowmo = 0.0;
uniform vec4 slowmo_color : source_color = vec4(0.55, 0.3, 1.0, 1.0);
uniform vec4 flash_color : source_color = vec4(1.0, 1.0, 1.0, 0.0);

float edge_dist(vec2 uv) {
	// distance (in fractions of the width) to the nearest screen edge
	// smooth minimum of the four edge distances -> softly rounded corners
	vec2 px = uv * size / size.x;
	vec2 e = min(px, size / size.x - px);
	float k = 0.06;
	return -k * log(exp(-e.x / k) + exp(-e.y / k));
}

void fragment() {
	vec2 uv = UV;
	float t = TIME;
	vec2 c = (uv - 0.5) * vec2(size.x / size.y, 1.0);
	float r = length(c * vec2(1.25, 0.9));
	float vig = smoothstep(0.32, 0.85, r) * vig_strength;
	vec3 col = vig_color.rgb;
	float a = vig;
	float e = edge_dist(uv);
	// wobbly edge so glows feel organic
	float wob = 0.012 * sin(uv.y * 18.0 + t * 3.0) + 0.012 * sin(uv.x * 14.0 - t * 2.3);
	// damage: thick pulsing red rim
	if (damage > 0.001) {
		float pulse = 0.82 + 0.18 * sin(t * 22.0);
		float g = (1.0 - smoothstep(0.0, 0.2 + wob, e)) * damage * pulse;
		g = max(g, (1.0 - smoothstep(0.0, 0.03, e)) * damage);
		col = mix(col, damage_color.rgb, clamp(g / max(a + g, 0.001), 0.0, 1.0));
		a = a + g * (1.0 - a) * 0.85;
	}
	// safe-zone glow: breathing mint rim with sparkle-like shimmer
	if (safe > 0.001) {
		float br = 0.75 + 0.25 * sin(t * 4.0);
		float g = (1.0 - smoothstep(0.0, 0.11 + wob * 0.6, e)) * safe * br * 0.75;
		col = mix(col, safe_color.rgb, clamp(g / max(a + g, 0.001), 0.0, 1.0));
		a = a + g * (1.0 - a);
	}
	// slow-mo: violet cinematic edges + soft overall tint
	if (slowmo > 0.001) {
		float g = smoothstep(0.25, 0.95, r) * 0.6 * slowmo + 0.08 * slowmo;
		col = mix(col, slowmo_color.rgb, clamp(g / max(a + g, 0.001), 0.0, 1.0));
		a = a + g * (1.0 - a);
	}
	// flash on top
	col = mix(col, flash_color.rgb, clamp(flash_color.a / max(a + flash_color.a * (1.0 - a), 0.001), 0.0, 1.0));
	a = a + flash_color.a * (1.0 - a);
	COLOR = vec4(col, clamp(a, 0.0, 1.0));
}
