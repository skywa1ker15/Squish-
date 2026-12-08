shader_type canvas_item;
render_mode blend_disabled;
// GameBackground composite: the ONLY full-resolution background pass. Upscales the low-res theme render
// (SubViewport), cross-wipes to the next theme during zone changes, and adds the static vignette
// (moved here from ScreenOverlay so the overlay can be hidden when idle), beat pulse and fever energy.
// Opaque (blend disabled): no destination read, 1 texture fetch normally (2 during a 1 s transition).

uniform sampler2D tex_a : filter_linear, repeat_disable;   // current theme
uniform sampler2D tex_b : filter_linear, repeat_disable;   // previous theme (transition only)
uniform vec2 size = vec2(720.0, 1280.0);
uniform float mix_t = 1.0;            // 0 -> 1 transition progress (>= 1: no transition)
uniform vec4 seam_color : source_color = vec4(1.0, 0.95, 0.8, 1.0);
uniform vec4 vig_color : source_color = vec4(0.35, 0.08, 0.3, 1.0);
uniform float vig_strength = 0.26;
uniform float pulse = 0.0;            // beat pulse 0..1 (brightness + slight zoom)
uniform float fever = 0.0;            // fever energy 0..1

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void fragment() {
	vec2 uv = UV;
	if (pulse > 0.001) {
		uv = 0.5 + (uv - 0.5) * (1.0 - 0.012 * pulse);
	}
	vec3 col = texture(tex_a, uv).rgb;
	if (mix_t < 0.999) {
		// the new zone flows in from the top (where new content comes from) behind a wavy glowing seam
		vec3 old = texture(tex_b, UV).rgb;
		float e = mix_t * mix_t * (3.0 - 2.0 * mix_t);
		float front = mix(-0.15, 1.18, e) + 0.03 * sin(UV.x * 10.0 + TIME * 3.0) + 0.018 * sin(UV.x * 27.0 - TIME * 5.0);
		float m = 1.0 - smoothstep(front - 0.07, front, UV.y);
		col = mix(old, col, m);
		float d = UV.y - front + 0.03;
		float env = sin(3.14159 * clamp(mix_t * 1.1, 0.0, 1.0));
		col += seam_color.rgb * (exp(-abs(d) * 34.0) * 0.6 + exp(-abs(d) * 7.0) * 0.12) * env;
	}
	// static vignette (cheap: one length)
	vec2 c = (UV - 0.5) * vec2(size.x / size.y, 1.0);
	float r = length(c * vec2(1.25, 0.9));
	col = mix(col, vig_color.rgb, smoothstep(0.32, 0.85, r) * vig_strength);
	col *= 1.0 + 0.08 * pulse;
	if (fever > 0.001) {
		vec3 gold = vec3(1.0, 0.8, 0.28);
		col = mix(col, col * vec3(1.06, 1.0, 0.84) + gold * 0.07, fever);
		// the edge energy + lanes only exist in the outer columns: the calm centre (~40 % of the pixels,
		// whole coherent column blocks) skips them entirely
		float ax = abs(UV.x - 0.5);
		if (ax > 0.2) {
			// rainbow-gold energy along the side edges
			float ex = (0.5 - ax) * size.x / size.y;
			vec3 rainbow = 0.5 + 0.5 * cos(6.2831 * (UV.y * 0.9 - TIME * 0.5 + vec3(0.0, 0.33, 0.67)));
			col += mix(gold, rainbow, 0.5) * (exp(-ex * 22.0) * 0.25 * fever * smoothstep(0.2, 0.27, ax));
			// golden speed lanes rushing down the outer columns
			if (ax > 0.22) {
				float lx = UV.x * 44.0;
				float h = hash12(vec2(floor(lx), 7.0));
				if (h > 0.5) {
					float st = smoothstep(0.8, 1.0, fract(UV.y * 1.2 - TIME * (1.4 + 1.6 * h) + h * 9.0));
					st *= (1.0 - smoothstep(0.06, 0.3, abs(fract(lx) - 0.5))) * smoothstep(0.22, 0.44, ax);
					col += gold * st * 0.45 * fever;
				}
			}
		}
	}
	// gentle dithering kills gradient banding on phones (interleaved gradient noise: 4 ALU)
	col += (fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715)))) - 0.5) / 255.0;
	COLOR = vec4(clamp(col, 0.0, 1.0), 1.0);
}
