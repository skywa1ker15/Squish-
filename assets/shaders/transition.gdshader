shader_type canvas_item;
// Goo-wipe screen transition: a wobbly, glossy jelly blob that grows from `center` until it covers the screen,
// with gooey satellite droplets merging into its rim (smooth-min metaballs).
// progress 0 = nothing covered, 1 = fully covered.

uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform vec4 color : source_color = vec4(1.0, 0.44, 0.66, 1.0);
uniform vec2 center = vec2(0.5, 0.5);      // in UV
uniform float aspect = 0.5625;             // width / height
uniform float seed = 0.0;

float smin(float a, float b, float k) {
	float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
	return mix(b, a, h) - k * h * (1.0 - h);
}

void fragment() {
	vec2 p = UV - center;
	p.x *= aspect;
	float t = TIME;
	vec2 c2 = center;
	c2.x *= aspect;
	float maxr = length(vec2(max(c2.x, aspect - c2.x), max(c2.y, 1.0 - c2.y)));
	float ease = progress * progress * (3.0 - 2.0 * progress);
	float R = mix(progress, ease, 0.5) * (maxr + 0.22);
	float ang = atan(p.y, p.x);
	float amp = smoothstep(0.0, 0.25, R) * 0.028;
	float wob = sin(ang * 5.0 + t * 3.1 + seed) * 0.6 + sin(ang * 8.0 - t * 4.3 + seed * 1.7) * 0.3
		+ sin(ang * 13.0 + t * 6.0) * 0.1;
	float d = length(p) - (R + wob * amp);
	// satellite droplets riding the rim
	for (int i = 0; i < 7; i++) {
		float fi = float(i);
		float a = fi * 0.8976 + seed + t * (0.35 + 0.07 * fi) * (mod(fi, 2.0) < 1.0 ? 1.0 : -1.0);
		float rr = R + 0.045 + 0.03 * sin(t * 2.3 + fi * 1.9);
		float br = (0.018 + 0.012 * fract(fi * 0.618)) * smoothstep(0.02, 0.2, R) * (1.0 - smoothstep(0.85, 1.0, progress));
		vec2 cp = vec2(cos(a), sin(a)) * rr;
		d = smin(d, length(p - cp) - br, 0.045);
	}
	float px = fwidth(d) * 1.2 + 0.0008;
	float alpha = 1.0 - smoothstep(-px, px, d);
	// jelly shading: lighter rim band, deeper centre, glossy highlight arc on the upper-left inside the edge
	vec3 base = color.rgb;
	vec3 deep = base * vec3(0.82, 0.78, 0.86);
	vec3 col = mix(base, deep, smoothstep(0.0, maxr, length(p)) * 0.35);
	float rim = smoothstep(-0.05, -0.004, d);
	col = mix(col, mix(base, vec3(1.0), 0.35), rim * 0.55);
	float hl_ang = smoothstep(0.9, 0.0, abs(ang + 2.25));
	float hl = smoothstep(-0.045, -0.025, d) * (1.0 - smoothstep(-0.02, -0.008, d)) * hl_ang;
	col = mix(col, vec3(1.0), hl * 0.6);
	// soft candy polka dots inside
	vec2 g = UV * vec2(aspect, 1.0) * 9.0 + vec2(t * 0.15, t * 0.25);
	vec2 cell = fract(g) - 0.5;
	float dots = 1.0 - smoothstep(0.16, 0.19, length(cell));
	col = mix(col, vec3(1.0), dots * 0.07 * (1.0 - rim));
	COLOR = vec4(col, alpha * color.a);
}
