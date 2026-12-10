shader_type canvas_item;
// ScreenOverlay: damage edge pulse, safe-zone glow, slow-mo grade (tinted cinematic edges + light wash:
// replaces the old screen-texture desaturation), fever rainbow rim, zone wipe band and a full-screen flash,
// composited in ONE pass with no screen texture. The overlay node hides itself when all of them are idle,
// so this costs nothing most of the time (the static vignette lives in the background composite).
// The node draws either one full quad or (edge-only effects: fever / safe / damage) 4 thin edge strips, so
// screen-space UVs come from the local vertex position, not UV.

uniform vec2 size = vec2(720.0, 1280.0);
uniform float damage = 0.0;
uniform vec4 damage_color : source_color = vec4(1.0, 0.12, 0.22, 1.0);
uniform float safe = 0.0;
uniform vec4 safe_color : source_color = vec4(0.45, 1.0, 0.85, 1.0);
uniform float slowmo = 0.0;
uniform vec4 slowmo_color : source_color = vec4(0.55, 0.3, 1.0, 1.0);
uniform float fever = 0.0;
uniform float wipe = -1.0;            // zone wipe progress 0..1 (< 0: off)
uniform vec4 wipe_color : source_color = vec4(1.0);
uniform vec4 flash_color : source_color = vec4(1.0, 1.0, 1.0, 0.0);
uniform float sweep = -1.0;           // level complete light sweep progress 0..1 (< 0: off)
uniform vec4 sweep_color : source_color = vec4(1.0, 0.92, 0.6, 1.0);
uniform float warn = 0.0;             // boss warning red edge pulse 0..1
uniform vec4 warn_color : source_color = vec4(1.0, 0.08, 0.16, 1.0);

varying vec2 suv;

// premultiplied "over": layer (c, g) on top of (col, a)
void over(inout vec3 col, inout float a, vec3 c, float g) {
	g = clamp(g, 0.0, 1.0);
	col = c * g + col * (1.0 - g);
	a = g + a * (1.0 - g);
}

void vertex() {
	suv = VERTEX / size;
}

void fragment() {
	vec2 uv = suv;
	float t = TIME;
	float asp = size.y / size.x;
	// distance to the nearest screen edge in screen-widths, with softly rounded corners (cheap)
	vec2 e2 = vec2(min(uv.x, 1.0 - uv.x), min(uv.y, 1.0 - uv.y) * asp);
	float e = min(e2.x, e2.y) - 0.35 * max(0.06 - max(e2.x, e2.y), 0.0);
	float wob = 0.012 * sin(uv.y * 18.0 + t * 3.0) + 0.01 * sin(uv.x * 14.0 - t * 2.3);
	vec3 col = vec3(0.0);
	float a = 0.0;
	if (slowmo > 0.001) {
		// cinematic slow-mo: violet edges + a faint cool wash (no screen read)
		vec2 c = (uv - 0.5) * vec2(1.0 / asp, 1.0);
		float r = length(c * vec2(1.25, 0.9));
		over(col, a, slowmo_color.rgb, (smoothstep(0.25, 0.95, r) * 0.6 + 0.09) * slowmo);
	}
	if (safe > 0.001) {
		float br = 0.75 + 0.25 * sin(t * 4.0);
		over(col, a, safe_color.rgb, (1.0 - smoothstep(0.0, 0.11 + wob * 0.6, e)) * safe * br * 0.75);
	}
	if (fever > 0.001) {
		// golden-rainbow rim flowing around the screen
		float k = uv.y * 1.4 + uv.x * 0.6 - t * 0.7;
		vec3 rb = 0.5 + 0.5 * cos(6.2831 * (k + vec3(0.0, 0.33, 0.67)));
		vec3 fc = mix(vec3(1.0, 0.82, 0.3), rb, 0.45);
		float rim = (1.0 - smoothstep(0.0, 0.05 + wob * 0.5, e)) * (0.45 + 0.15 * sin(t * 7.0));
		rim += (1.0 - smoothstep(0.0, 0.012, e)) * 0.5;
		over(col, a, mix(fc, vec3(1.0, 0.97, 0.85), 0.25), rim * fever);
	}
	if (damage > 0.001) {
		float pulse = 0.82 + 0.18 * sin(t * 22.0);
		float g = (1.0 - smoothstep(0.0, 0.2 + wob, e)) * damage * pulse;
		g = max(g, (1.0 - smoothstep(0.0, 0.03, e)) * damage);
		over(col, a, damage_color.rgb, g * 0.85);
	}
	if (wipe >= 0.0) {
		// bright band sweeping down + a fading tint trail behind it
		float yc = mix(-0.15, 1.15, wipe);
		float d = (uv.y - yc + 0.03 * sin(uv.x * 9.0 + t * 4.0)) * asp;
		float band = exp(-d * d * 60.0);
		float trail = smoothstep(-0.9, 0.0, d) * step(d, 0.0) * 0.22;
		float env = 1.0 - smoothstep(0.75, 1.0, wipe);
		over(col, a, mix(wipe_color.rgb, vec3(1.0), band * 0.5), (band * 0.7 + trail) * env);
	}
	if (warn > 0.001) {
		// boss warning: thick red edges with diagonal hazard stripes crawling along them + a hot inner line
		float g = 1.0 - smoothstep(0.0, 0.17 + wob, e);
		float stripes = smoothstep(-0.15, 0.15, sin((uv.x + uv.y * asp) * 34.0 - t * 9.0));
		vec3 wc = mix(warn_color.rgb * 0.55, warn_color.rgb, stripes);
		over(col, a, wc, g * warn * (0.55 + 0.25 * stripes));
		over(col, a, vec3(1.0, 0.55, 0.5), (1.0 - smoothstep(0.0, 0.012, e)) * warn * 0.8);
	}
	if (sweep >= 0.0) {
		// level complete: a soft golden glow from the edges + a bright diagonal light band sweeping up-right
		float env = sin(3.14159 * clamp(sweep, 0.0, 1.0));
		over(col, a, sweep_color.rgb, (1.0 - smoothstep(0.0, 0.22, e)) * 0.5 * env);
		float diag = (uv.x - (1.0 - uv.y) * asp * 0.55);
		float pos = mix(-1.1, 1.3, sweep);
		float d = diag - pos;
		float band = exp(-d * d * 90.0) * 0.75 + exp(-d * d * 9.0) * 0.18;
		float thin = exp(-pow(d - 0.09, 2.0) * 900.0) * 0.5;
		over(col, a, mix(sweep_color.rgb, vec3(1.0), 0.55), (band + thin) * env);
	}
	over(col, a, flash_color.rgb, flash_color.a);
	COLOR = vec4(col / max(a, 0.0001), a);
}
