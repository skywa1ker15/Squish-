shader_type canvas_item;
// Soft menu backdrop: vertical theme gradient, slow diagonal candy stripes and drifting translucent bubbles.

uniform vec4 top_color : source_color = vec4(1.0, 0.62, 0.78, 1.0);
uniform vec4 bottom_color : source_color = vec4(1.0, 0.85, 0.66, 1.0);
uniform vec4 accent : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float aspect = 0.5625;
uniform float vignette = 0.18;

float hash(float n) { return fract(sin(n * 127.1) * 43758.5453); }

void fragment() {
	vec2 uv = UV;
	float t = TIME;
	vec3 col = mix(top_color.rgb, bottom_color.rgb, smoothstep(0.0, 1.0, uv.y));
	// diagonal stripes
	float s = (uv.x * aspect + uv.y) * 7.0 - t * 0.12;
	float stripe = smoothstep(0.45, 0.5, abs(fract(s) - 0.5));
	col = mix(col, accent.rgb, stripe * 0.06);
	// radial glow at top centre
	vec2 q = (uv - vec2(0.5, 0.18)) * vec2(aspect, 1.0);
	col = mix(col, vec3(1.0), (1.0 - smoothstep(0.0, 0.55, length(q))) * 0.18);
	// drifting bubbles
	for (int i = 0; i < 8; i++) {
		float fi = float(i);
		float r = 0.03 + 0.05 * hash(fi + 3.0);
		float speed = 0.015 + 0.02 * hash(fi + 7.0);
		vec2 c = vec2(hash(fi) * aspect, 1.15 - fract(hash(fi + 11.0) + t * speed) * 1.3);
		c.x += sin(t * 0.5 + fi) * 0.02;
		float d = length(uv * vec2(aspect, 1.0) - c);
		float ring = smoothstep(r, r - 0.006, d) * (0.06 + 0.1 * smoothstep(r * 0.55, r, d));
		col = mix(col, vec3(1.0), ring);
	}
	// gentle vignette
	vec2 v = (uv - 0.5) * vec2(aspect * 1.3, 1.0);
	col *= 1.0 - dot(v, v) * vignette;
	COLOR = vec4(col, 1.0);
}
