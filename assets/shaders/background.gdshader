shader_type canvas_item;
// SQUISH world backgrounds: 10 animated themes selected by `mode`.
// Coordinates: p.x in [0, aspect], p.y in [0, 1] (top -> bottom), normalised by the rect height.
// `scroll` (px) drives parallax: a layer with factor f samples y - scroll/size.y * f.
// Everything is calm & low-contrast in the centre column so gameplay stays readable.
// In game this renders into a low-res SubViewport (GameBackground) and is upscaled by bg_composite.gdshader.

uniform int mode = 0;
uniform vec4 c_top : source_color = vec4(1.0, 0.7, 0.82, 1.0);
uniform vec4 c_bottom : source_color = vec4(1.0, 0.86, 0.72, 1.0);
uniform vec4 c_accent : source_color = vec4(1.0);
uniform vec4 c_accent2 : source_color = vec4(1.0, 0.5, 0.7, 1.0);
uniform vec2 size = vec2(720.0, 1280.0);
uniform float scroll = 0.0;
uniform float speed = 0.0;
uniform float time_offset = 0.0;
uniform float corner_radius = 0.0;   // px, > 0 rounds the rect (theme previews)
uniform int lod = 2;                 // detail level = Tuning.quality (0 drops secondary layers / octaves)
// --- environment variant (dawn / day / dusk / night; GameBackground lerps these for smooth transitions)
uniform vec4 c_land : source_color = vec4(0.5, 0.4, 0.6, 0.9);   // far landmark silhouette (a = opacity)
uniform vec4 c_rim : source_color = vec4(1.0, 1.0, 1.0, 1.0);    // light colour (landmark rim light)
uniform vec4 sky_body = vec4(0.78, 0.14, 0.05, 0.0);   // sun / moon: x (0..1 of width), y, radius, kind (0 none, 1 sun, 2 moon)
uniform vec4 body_col : source_color = vec4(1.0, 0.97, 0.86, 1.0);
uniform vec4 glow_col : source_color = vec4(1.0, 0.9, 0.7, 0.0);  // sky glow around the body (a = strength)
uniform float stars = 0.0;           // star visibility (night)
uniform float lights = 0.0;          // window / lantern / crater lights (night)
uniform float fog = 0.0;             // weather fog 0..1
uniform vec4 c_fog : source_color = vec4(0.9, 0.9, 1.0, 1.0);
uniform float wind = 0.0;            // -1..1 (fog drift)

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

vec2 hash22(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.xx + p3.yz) * p3.zy);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash12(i);
	float b = hash12(i + vec2(1.0, 0.0));
	float c = hash12(i + vec2(0.0, 1.0));
	float d = hash12(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(vec2 p, int oct) {
	float v = 0.0;
	float a = 0.5;
	mat2 m = mat2(vec2(1.6, 1.2), vec2(-1.2, 1.6));
	for (int i = 0; i < 5; i++) {
		if (i >= oct) { break; }
		v += a * vnoise(p);
		p = m * p;
		a *= 0.5;
	}
	return v;
}

float tri(float x) {
	return abs(fract(x) - 0.5) * 2.0;
}

// cellular noise: x = F1 distance, y = F2 - F1 (crack/edge distance). 3x3 neighbourhood as 3+3 loops.
vec2 voronoi(vec2 x, float t) {
	vec2 n = floor(x);
	vec2 f = fract(x);
	float f1 = 8.0;
	float f2 = 8.0;
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 g = vec2(float(i), float(j));
			vec2 o = hash22(n + g);
			o = 0.5 + 0.42 * sin(t + 6.2831 * o);
			vec2 r = g + o - f;
			float d = dot(r, r);
			if (d < f1) {
				f2 = f1;
				f1 = d;
			} else if (d < f2) {
				f2 = d;
			}
		}
	}
	f1 = sqrt(f1);
	f2 = sqrt(f2);
	return vec2(f1, f2 - f1);
}

vec3 screen_blend(vec3 a, vec3 b, float k) {
	return mix(a, 1.0 - (1.0 - a) * (1.0 - b), k);
}

// sparse twinkling point stars in cells of `cell`, probability `prob`
float starfield(vec2 p, float cell, float prob, float rad, float t, float seed) {
	vec2 g = p / cell;
	vec2 id = floor(g);
	float h = hash12(id + seed);
	if (h > prob) {
		return 0.0;
	}
	vec2 c = 0.2 + 0.6 * hash22(id + seed * 1.37);
	vec2 d = (fract(g) - c) * cell;
	float r2 = dot(d, d);
	float tw = 0.55 + 0.45 * sin(t * (0.8 + 2.5 * h / prob) + h * 63.0);
	float b = 0.45 + 0.55 * fract(h * 17.0);
	return exp(-r2 / (rad * rad)) * tw * b;
}

// 4-point flare star (sparse, bigger)
float flarestar(vec2 p, float cell, float prob, float rad, float t, float seed) {
	vec2 g = p / cell;
	vec2 id = floor(g);
	float h = hash12(id + seed);
	if (h > prob) {
		return 0.0;
	}
	vec2 c = 0.25 + 0.5 * hash22(id + seed * 2.1);
	vec2 d = (fract(g) - c) * cell;
	float tw = 0.6 + 0.4 * sin(t * (1.0 + 2.0 * h) + h * 40.0);
	float core = exp(-dot(d, d) / (rad * rad));
	float sx = exp(-abs(d.x) / (rad * 5.0)) * exp(-abs(d.y) / (rad * 0.45));
	float sy = exp(-abs(d.y) / (rad * 5.0)) * exp(-abs(d.x) / (rad * 0.45));
	return (core + (sx + sy) * 0.55) * tw;
}


float leaf_shape(vec2 p, vec2 base, float ang, float len, float wid, out float rib) {
	vec2 d = p - base;
	float ca = cos(ang);
	float sa = sin(ang);
	vec2 l = vec2(d.x * ca + d.y * sa, -d.x * sa + d.y * ca);
	float u = l.x / len;
	rib = 0.0;
	if (u < 0.0 || u > 1.0) {
		return 1.0;
	}
	float hw = wid * sin(3.14159 * pow(u, 0.75)) * (1.0 - 0.15 * u);
	rib = abs(l.y) / max(hw, 0.0001);
	// serrated notches
	float notch = 0.12 * hw * smoothstep(0.6, 1.0, abs(sin(u * 22.0)));
	return abs(l.y) - hw + notch * step(0.15, u);
}

// ------------------------------------------------------------------------------------------------ environment
float sd_rect(vec2 p, vec2 c, vec2 b) {
	vec2 d = abs(p - c) - b;
	return length(max(d, vec2(0.0))) + min(max(d.x, d.y), 0.0);
}

// isosceles triangle, base centred at c (half width w), apex h above it (y grows downwards)
float sd_tri(vec2 p, vec2 c, float w, float h) {
	vec2 q = vec2(abs(p.x - c.x), p.y - c.y);
	vec2 n = normalize(vec2(h, -w));
	return max(dot(q - vec2(0.0, -h), n), q.y);
}

float sd_seg2(vec2 p, vec2 a, vec2 b) {
	vec2 pa = p - a;
	vec2 ba = b - a;
	float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
	return length(pa - ba * h);
}

float smin(float a, float b, float k) {
	float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
	return mix(b, a, h) - k * h * (1.0 - h);
}

// Paints a far landmark (signed distance d < 0 inside) in the variant's land colour: vertical shade, a rim
// light on the side facing the sun / moon (lit = 0..1) and atmospheric fade toward the sky.
vec3 paint_land(vec3 col, float d, float px, float shade, float lit) {
	float m = 1.0 - smoothstep(-px, px, d);
	if (m <= 0.0) {
		return col;
	}
	vec3 lc = c_land.rgb * (0.86 + 0.28 * shade);
	float rim = 1.0 - smoothstep(0.0, 0.005 + px * 1.5, -d);
	lc = mix(lc, c_rim.rgb, rim * lit * 0.6);
	return mix(col, lc, m * c_land.a);
}

// which side of an object (centre x cx) faces the light: 0..1
float lit_side(float x, float cx, float w) {
	float lx = sky_body.x * size.x / max(size.y, 1.0);
	return clamp(0.5 + 0.5 * (x - cx) / max(w, 0.001) * sign(lx - cx), 0.0, 1.0);
}

// warm window / lantern glow: mask m (0..1) lights up with `lights`, dim unlit glass otherwise
vec3 paint_lights(vec3 col, float m, vec3 lc, float flick) {
	return mix(col, mix(c_land.rgb * 1.25, lc, lights * flick), m * c_land.a);
}

// generic sky extras: night stars, sun / moon disc with glow. mask = 0 hides them (e.g. below a horizon)
vec3 sky_fx(vec3 col, vec2 p, float A, float s, float t, float px, float mask, bool with_body) {
	if (mask <= 0.0) {
		return col;
	}
	if (stars > 0.01) {
		float st = starfield(vec2(p.x, p.y - s * 0.015), 0.042, 0.3, max(0.0011, px * 0.9), t, 17.0);
		if (lod > 0) {
			st += flarestar(vec2(p.x, p.y - s * 0.02), 0.21, 0.12, max(0.0016, px * 1.1), t, 23.0) * 0.6;
		}
		col += vec3(0.92, 0.94, 1.0) * st * stars * mask * smoothstep(0.85, 0.3, p.y);
	}
	if (with_body && sky_body.w > 0.5) {
		vec2 bc = vec2(sky_body.x * A, sky_body.y);
		float br = sky_body.z;
		vec2 d = p - bc;
		float dl = length(d);
		float out_d = max(dl - br, 0.0);
		col = screen_blend(col, glow_col.rgb, glow_col.a * exp(-out_d * 4.5) * mask);
		col += glow_col.rgb * glow_col.a * 0.35 * exp(-out_d * 26.0) * mask;
		float disc = 1.0 - smoothstep(br - px * 1.5, br, dl);
		vec3 bcol;
		if (sky_body.w > 1.5) {
			// moon: soft terminator + a few maria
			vec2 u = d / br;
			float lit = smoothstep(-0.55, 0.35, dot(u, vec2(-0.75, -0.55)) + 0.35);
			float mar = smoothstep(0.55, 0.7, vnoise(u * 3.1 + 4.0)) * 0.18;
			bcol = body_col.rgb * (0.32 + 0.68 * lit) * (1.0 - mar);
		} else {
			bcol = mix(vec3(1.0, 1.0, 0.94), body_col.rgb, smoothstep(0.2, 1.0, dl / br) * 0.8);
		}
		col = mix(col, bcol, disc * mask);
	}
	return col;
}

// weather fog: slow drifting banks (denser low on the screen), drawn over the whole backdrop
vec3 fog_fx(vec3 col, vec2 p, float A, float s, float t) {
	float dr = t * (0.02 + 0.05 * abs(wind)) * (wind < 0.0 ? -1.0 : 1.0);
	float n = fbm(vec2(p.x * 2.3 - dr, (p.y - s * 0.12) * 3.2 + t * 0.01), lod > 0 ? 3 : 2);
	float n2 = lod > 1 ? fbm(vec2(p.x * 5.0 - dr * 2.0 + 3.0, (p.y - s * 0.2) * 7.0), 2) : 0.5;
	float bank = smoothstep(0.32, 0.78, n * 0.8 + n2 * 0.3);
	float low = 0.45 + 0.55 * smoothstep(0.2, 1.0, p.y);
	float a = fog * (0.14 + 0.5 * bank * low);
	return mix(col, c_fog.rgb, a);
}

// ---------------------------------------------------------------- landmarks (far layer, fixed horizon)
// 0 candy: a candy castle with striped cone roofs on gumdrop hills + lollipop trees
vec3 lm_candy(vec3 col, vec2 p, float A, float t, float px) {
	if (p.y < 0.5) {
		return col;
	}
	float base = 0.935;
	float cx = A * 0.34;
	float lx = lit_side(p.x, cx, 0.12);
	// hills
	float hill = base + 0.012 - 0.022 * sin(p.x * 11.0 + 1.3) - 0.012 * sin(p.x * 27.0 + 0.4);
	float dh = hill - p.y;
	// castle body: keep + two side towers + central tower
	float d = sd_rect(p, vec2(cx, base - 0.07), vec2(0.06, 0.07));
	float tooth = step(0.5, fract(p.x / 0.016));
	d = min(d, sd_rect(p, vec2(cx, base - 0.146), vec2(0.06, 0.008 * tooth)));
	float tw1 = sd_rect(p, vec2(cx - 0.072, base - 0.1), vec2(0.022, 0.1));
	float tw2 = sd_rect(p, vec2(cx + 0.072, base - 0.1), vec2(0.022, 0.1));
	float tw3 = sd_rect(p, vec2(cx, base - 0.19), vec2(0.026, 0.06));
	d = min(d, min(tw1, min(tw2, tw3)));
	float r1 = sd_tri(p, vec2(cx - 0.072, base - 0.198), 0.032, 0.085);
	float r2 = sd_tri(p, vec2(cx + 0.072, base - 0.198), 0.032, 0.085);
	float r3 = sd_tri(p, vec2(cx, base - 0.248), 0.036, 0.11);
	float roofs = min(r1, min(r2, r3));
	d = min(d, roofs);
	// gate arch cut out
	float arch = min(sd_rect(p, vec2(cx, base - 0.018), vec2(0.016, 0.018)), length(p - vec2(cx, base - 0.036)) - 0.016);
	d = max(d, -arch);
	// lollipops
	vec2 lp1 = vec2(A * 0.8, base - 0.13);
	vec2 lp2 = vec2(A * 0.93, base - 0.085);
	float lol = min(length(p - lp1) - 0.034, length(p - lp2) - 0.024);
	float sticks = min(sd_rect(p, vec2(lp1.x, base - 0.06), vec2(0.0035, 0.07)), sd_rect(p, vec2(lp2.x, base - 0.04), vec2(0.003, 0.045)));
	float dl = min(lol, sticks);
	// stripes on the roofs + swirl on lollipops for shading
	float stripe = step(0.5, fract((p.y + p.x * 0.6) * 55.0));
	float sh = 0.55 + 0.45 * smoothstep(base, base - 0.3, p.y);
	sh = mix(sh, sh + 0.35 * stripe, step(roofs, 0.0) * step(-roofs, 0.2));
	col = paint_land(col, d, px, sh, lx);
	vec2 q1 = p - lp1;
	float sw1 = smoothstep(-0.2, 0.2, sin(atan(q1.y, q1.x) * 2.0 + length(q1) * 180.0));
	col = paint_land(col, dl, px, 0.7 + 0.4 * sw1 * step(lol, 0.0), lit_side(p.x, A * 0.85, 0.06));
	// windows (arched slits) light up warm at night
	if (lod > 0) {
		vec2 wq = vec2(fract((p.x - cx) / 0.036 + 0.5) - 0.5, p.y);
		float win = step(abs(wq.x), 0.12) * step(abs(p.x - cx), 0.06) * step(abs(p.y - (base - 0.095)), 0.012);
		float win2 = step(abs(p.x - (cx - 0.072)), 0.006) * step(abs(p.y - (base - 0.16)), 0.012);
		win2 += step(abs(p.x - (cx + 0.072)), 0.006) * step(abs(p.y - (base - 0.16)), 0.012);
		win2 += step(abs(p.x - cx), 0.007) * step(abs(p.y - (base - 0.205)), 0.014);
		col = paint_lights(col, clamp(win + win2, 0.0, 1.0) * step(d, 0.0), vec3(1.0, 0.86, 0.5), 0.9 + 0.1 * sin(t * 3.0 + p.x * 40.0));
	}
	// gumdrop hills in front
	float hm = smoothstep(-px, px, -dh);
	vec3 hc = mix(c_land.rgb * 1.12, c_rim.rgb, 0.18 * smoothstep(0.01, 0.0, abs(dh)) );
	col = mix(col, hc, hm * c_land.a);
	return col;
}

// 1 bubble: towers of stacked soap bubbles rising from foam at both sides
vec3 lm_bubble(vec3 col, vec2 p, float A, float t, float px) {
	float side_d = min(p.x, A - p.x);
	if (p.y < 0.36 || side_d > 0.17) {
		return col;
	}
	float sd = step(A * 0.5, p.x);
	float x0 = mix(0.06, A - 0.075, sd);
	float d = 9.0;
	float hl = 0.0;
	for (int k = 0; k < 6; k++) {
		float fk = float(k);
		float r = 0.064 - fk * 0.0085 + sd * 0.006;
		float y = 1.0 - fk * 0.098 + sd * 0.05 - 0.02;
		vec2 c = vec2(x0 + 0.018 * sin(fk * 1.7 + sd * 2.0 + t * 0.4), y);
		float dk = length(p - c) - r;
		d = smin(d, dk, 0.012);
		hl = max(hl, 1.0 - smoothstep(0.0, r * 0.25, length(p - c - vec2(-r * 0.4, -r * 0.42))));
	}
	// spire tip
	float r5 = 0.064 - 5.0 * 0.0085 + sd * 0.006;
	d = min(d, sd_tri(p, vec2(x0 + 0.018 * sin(5.0 * 1.7 + sd * 2.0 + t * 0.4), 1.0 - 5.0 * 0.098 + sd * 0.05 - 0.02 - r5 * 0.6), 0.007, 0.055));
	float m = 1.0 - smoothstep(-px, px, d);
	vec3 film = 0.5 + 0.5 * cos(6.2831 * (vec3(0.0, 0.33, 0.67) + p.y * 3.0 + t * 0.04));
	float rim = 1.0 - smoothstep(0.0, 0.01, -d);
	vec3 lc = mix(c_land.rgb, film, 0.18 + rim * 0.35);
	lc = mix(lc, c_rim.rgb, rim * 0.45 * lit_side(p.x, x0, 0.05));
	lc = mix(lc, vec3(1.0), hl * 0.5);
	col = mix(col, lc, m * c_land.a * 0.85);
	// windows: glowing round portholes at night
	if (lod > 0) {
		vec2 wc = vec2(x0, 0.0);
		float wy = fract((p.y + 0.02) / 0.098);
		float win = (1.0 - smoothstep(0.006, 0.009, length(vec2(p.x - x0 - 0.018 * sin(floor((p.y + 0.02) / 0.098) * 1.7 + sd * 2.0 + t * 0.4), (wy - 0.5) * 0.098))));
		col = paint_lights(col, win * m * step(0.45, p.y), vec3(1.0, 0.85, 0.95), 1.0);
	}
	// foam at the bottom
	float foam = 0.965 - 0.018 * abs(sin(p.x * 30.0 + 1.0)) - 0.012 * abs(sin(p.x * 71.0));
	col = mix(col, mix(c_land.rgb, vec3(1.0), 0.45), smoothstep(-px, px, p.y - foam) * c_land.a * 0.8);
	return col;
}

// 2 neon: city skyline on the horizon with lit windows, two antenna towers
vec3 lm_neon(vec3 col, vec2 p, float A, float t, float px, float hy) {
	if (p.y > hy || p.y < hy - 0.2) {
		return col;
	}
	float cw = 0.03;
	float ci = floor(p.x / cw);
	float hsh = hash12(vec2(ci, 3.0));
	float side = smoothstep(0.02, A * 0.42, abs(p.x - A * 0.5));
	float h = (0.012 + 0.05 * hsh * hsh) * (0.35 + 0.9 * side) + 0.004;
	// landmark towers
	float t1 = abs(p.x - A * 0.17);
	float t2 = abs(p.x - A * 0.86);
	h = max(h, step(t1, 0.016) * 0.11 + step(t1, 0.008) * 0.03);
	h = max(h, step(t2, 0.014) * 0.085 + step(t2, 0.006) * 0.025);
	float gap = step(0.08, fract(p.x / cw)) * step(fract(p.x / cw), 0.95);
	float top = hy - h;
	float inb = step(top, p.y) * max(gap, step(0.03, h));
	float spire = step(abs(p.x - A * 0.17), 0.0015) * step(hy - 0.17, p.y);
	spire += step(abs(p.x - A * 0.86), 0.0013) * step(hy - 0.135, p.y);
	float m = max(inb, clamp(spire, 0.0, 1.0));
	if (m <= 0.0) {
		// beacon glow at the antenna tips
		float bl = step(0.5, fract(t * 0.8));
		col += vec3(1.0, 0.25, 0.4) * bl * (exp(-length(p - vec2(A * 0.17, hy - 0.17)) * 260.0) + exp(-length(p - vec2(A * 0.86, hy - 0.135)) * 260.0)) * 0.8;
		return col;
	}
	vec3 bc = c_land.rgb * (0.9 + 0.25 * hsh);
	// neon roof line
	float edge = 1.0 - smoothstep(0.0, px * 2.0 + 0.001, p.y - top);
	bc = mix(bc, c_rim.rgb, edge * 0.8);
	// windows grid
	vec2 wg = vec2(p.x / 0.006, (p.y - hy) / 0.008);
	vec2 wf = fract(wg);
	float wh = hash12(floor(wg) + ci * 7.0);
	float win = step(0.25, wf.x) * step(wf.x, 0.75) * step(0.3, wf.y) * step(wf.y, 0.8) * step(0.55, wh) * step(top + 0.006, p.y);
	float on = (0.35 + 0.65 * lights) * (0.8 + 0.2 * step(0.5, fract(wh * 13.0 + t * 0.05)));
	vec3 wc = mix(c_accent2.rgb, vec3(1.0, 0.75, 0.95), step(0.8, wh));
	bc = mix(bc, wc, win * on * (lod > 0 ? 0.85 : 0.5));
	return mix(col, bc, m * c_land.a);
}

// 3 ocean: sea floor with a sunken ship (tilted hull, broken masts) and a coral reef
vec3 lm_ocean(vec3 col, vec2 p, float A, float t, float px) {
	if (p.y < 0.55) {
		return col;
	}
	float floor_y = 0.93 - 0.015 * sin(p.x * 7.0 + 0.5) - 0.008 * sin(p.x * 23.0);
	// ship (rotated frame)
	vec2 sc = vec2(A * 0.3, 0.9);
	float ang = -0.16;
	vec2 q = p - sc;
	q = vec2(q.x * cos(ang) - q.y * sin(ang), q.x * sin(ang) + q.y * cos(ang));
	float hull = sd_rect(q, vec2(0.0, -0.01), vec2(0.13, 0.028));
	hull = max(hull, length(q * vec2(0.85, 2.2) - vec2(0.0, -0.06)) - 0.15);
	float bow = sd_tri(q, vec2(0.12, -0.03), 0.03, 0.035);
	float cabin = sd_rect(q, vec2(-0.075, -0.052), vec2(0.03, 0.016));
	float mast1 = sd_rect(q, vec2(-0.01, -0.14), vec2(0.0035, 0.11));
	float yard = sd_rect(q, vec2(-0.01, -0.2), vec2(0.045, 0.003));
	float mast2 = sd_rect(q + vec2(-0.06, 0.0), vec2(0.0, -0.075), vec2(0.003, 0.05));
	float ship = min(min(hull, bow), min(cabin, min(mast1, min(yard, mast2))));
	// torn sail hanging from the yard
	float sail = max(sd_rect(q, vec2(-0.01, -0.165), vec2(0.04, 0.03)), -(length(q - vec2(0.01, -0.13)) - 0.03));
	ship = min(ship, sail + 0.0005);
	float sh = 0.7 + 0.3 * smoothstep(0.0, -0.2, q.y);
	col = paint_land(col, ship, px, sh, lit_side(p.x, sc.x, 0.14) * 0.6);
	// portholes glow (bioluminescent) at night
	if (lod > 0) {
		float ph = 1.0 - smoothstep(0.004, 0.006, length(vec2(fract(q.x / 0.03) - 0.5, (q.y + 0.012) / 0.03)) * 0.03);
		col = paint_lights(col, ph * step(abs(q.x + 0.02), 0.09) * step(hull, 0.0), vec3(0.5, 1.0, 0.9), 0.8 + 0.2 * sin(t * 2.0));
	}
	// coral reef: branching coral + brain coral domes + tube sponges
	vec2 cb = vec2(A * 0.8, 0.93);
	float sway = 0.006 * sin(t * 0.8);
	float coral = 9.0;
	for (int i = 0; i < 5; i++) {
		float fi = float(i);
		float an = -1.57 + (fi - 2.0) * 0.42;
		vec2 tip = cb + vec2(cos(an), sin(an)) * (0.1 + 0.03 * sin(fi * 2.3)) + vec2(sway * (fi - 2.0), 0.0);
		coral = min(coral, sd_seg2(p, cb, tip) - 0.007 + 0.003 * (fi - 2.0) * 0.0);
		vec2 tip2 = tip + vec2(cos(an + 0.6), sin(an + 0.6)) * 0.04;
		coral = min(coral, sd_seg2(p, mix(cb, tip, 0.6), tip2) - 0.005);
	}
	coral = smin(coral, length(p - vec2(A * 0.64, 0.935)) - 0.035, 0.01);
	coral = min(coral, length(p - vec2(A * 0.95, 0.925)) - 0.045);
	float tubes = min(sd_rect(p, vec2(A * 0.92, 0.86), vec2(0.008, 0.07)), sd_rect(p, vec2(A * 0.89, 0.88), vec2(0.007, 0.05)));
	coral = min(coral, tubes);
	vec3 keep = c_land.rgb;
	col = paint_land(col, coral, px, 0.8 + 0.3 * sin(p.y * 160.0) * step(coral, 0.0) * 0.3, lit_side(p.x, cb.x, 0.1) * 0.6);
	// sea floor
	float fm = smoothstep(-px, px, p.y - floor_y);
	col = mix(col, c_land.rgb * (0.9 + 0.12 * vnoise(p * 80.0)), fm * c_land.a);
	return col;
}

// 4 galaxy: a giant banded gas giant rising in the lower right, its ring, and a small cratered moon
vec3 lm_galaxy(vec3 col, vec2 p, float A, float s, float t, float px) {
	if (p.y < 0.5) {
		return col;
	}
	vec2 pc = vec2(A * 0.98, 1.13);
	float pr = 0.3;
	vec2 dp = p - pc;
	float dl = length(dp);
	// atmosphere glow
	col += c_rim.rgb * exp(-max(dl - pr, 0.0) * 30.0) * 0.28 * c_land.a;
	float pm = 1.0 - smoothstep(pr - px * 1.5, pr, dl);
	if (pm > 0.0) {
		vec2 u = dp / pr;
		float bands = sin(u.y * 22.0 + sin(u.x * 3.0 + u.y * 5.0) * 1.2 + (lod > 0 ? fbm(u * 3.0 + t * 0.01, 2) * 2.0 : 0.0));
		vec3 pbase = mix(c_land.rgb * 2.2, c_accent.rgb, 0.28);
		vec3 pcol = mix(pbase * 0.75, mix(pbase, c_rim.rgb, 0.35), 0.5 + 0.5 * bands);
		float lit = smoothstep(-0.35, 0.75, dot(u, normalize(vec2(-0.75, -0.65))));
		pcol = pcol * (0.25 + 0.95 * lit);
		pcol += c_rim.rgb * pow(smoothstep(0.75, 1.0, length(u)), 2.0) * lit * 0.55;
		col = mix(col, pcol, pm * c_land.a);
	}
	// ring (front half over the planet, back half hidden by it)
	vec2 rd = vec2(dp.x * 0.96 + dp.y * 0.28, -dp.x * 0.28 + dp.y * 0.96);
	float re = length(rd * vec2(1.0, 4.2));
	float ring = smoothstep(0.03, 0.0, abs(re - pr * 1.45)) * 0.7 + smoothstep(0.012, 0.0, abs(re - pr * 1.62)) * 0.5;
	float front = step(0.0, rd.y) + (1.0 - pm);
	col = mix(col, mix(c_land.rgb * 1.8, c_rim.rgb, 0.4), clamp(ring * front, 0.0, 1.0) * 0.55 * c_land.a);
	// small moon
	vec2 mc = vec2(A * 0.58, 0.79 - s * 0.01);
	float mr = 0.022;
	float md = length(p - mc) - mr;
	float mm = 1.0 - smoothstep(-px, px, md);
	if (mm > 0.0) {
		vec2 u = (p - mc) / mr;
		float lit = smoothstep(-0.3, 0.6, dot(u, vec2(-0.7, -0.7)));
		float cr = smoothstep(0.6, 0.72, vnoise(u * 2.5 + 9.0));
		col = mix(col, mix(c_land.rgb * 1.4, c_rim.rgb, 0.5) * (0.2 + 0.9 * lit) * (1.0 - cr * 0.25), mm * c_land.a);
	}
	return col;
}

// 5 jungle: a stepped temple in the mist + giant tree trunks with buttress roots at the edges
vec3 lm_jungle(vec3 col, vec2 p, float A, float t, float px) {
	float side_d = min(p.x, A - p.x);
	// giant trunks (full height, behind the leaves)
	if (side_d < 0.09) {
		float sd = step(A * 0.5, p.x);
		float tx = mix(0.035, A - 0.04, sd) + 0.012 * sin(p.y * 4.0 + sd * 2.0);
		float w = 0.022 + 0.05 * pow(smoothstep(0.78, 1.0, p.y), 2.0);
		float dtr = abs(p.x - tx) - w;
		float bark = sin(p.y * 120.0 + sin(p.x * 300.0) * 0.6) * 0.1;
		col = paint_land(col, dtr, px, 0.6 + bark, lit_side(p.x, tx, w));
	}
	float base = 0.9;
	float cx = A * 0.56;
	if (p.y < 0.6) {
		return col;
	}
	// mist band at the temple foot
	vec3 mist = mix(c_land.rgb, c_rim.rgb, 0.3);
	float mist_a = smoothstep(0.84, 0.95, p.y) * 0.35 * c_land.a;
	if (abs(p.x - cx) > 0.15 || p.y < base - 0.24 || p.y > base + 0.01) {
		return mix(col, mist, mist_a);
	}
	float d = 9.0;
	for (int i = 0; i < 5; i++) {
		float fi = float(i);
		d = min(d, sd_rect(p, vec2(cx, base - 0.016 - fi * 0.032), vec2(0.125 - fi * 0.021, 0.016)));
	}
	float shrine = sd_rect(p, vec2(cx, base - 0.18), vec2(0.026, 0.02));
	float roof = sd_tri(p, vec2(cx, base - 0.2), 0.034, 0.022);
	d = min(d, min(shrine, roof));
	float door = sd_rect(p, vec2(cx, base - 0.174), vec2(0.009, 0.014));
	d = max(d, -door);
	float stairs = step(abs(p.x - cx), 0.018);
	float sh = 0.75 + 0.15 * stairs + 0.12 * step(0.5, fract((p.y - base) / 0.032));
	col = paint_land(col, d, px, sh, lit_side(p.x, cx, 0.12));
	// vines draped on the temple
	if (lod > 0) {
		float vine = step(abs(fract(p.x / 0.023) - 0.5), 0.06) * step(hash12(vec2(floor(p.x / 0.023), 1.0)), 0.4);
		vine *= step(p.y, base - 0.03 + 0.06 * hash12(vec2(floor(p.x / 0.023), 2.0)));
		col = mix(col, c_land.rgb * 0.8 + vec3(0.0, 0.05, 0.0), vine * step(d, 0.0) * 0.6 * c_land.a);
	}
	// braziers on the shrine
	float fl = 0.8 + 0.2 * sin(t * 9.0 + p.x * 50.0);
	float br = exp(-length((p - vec2(cx - 0.04, base - 0.165)) * vec2(1.0, 0.7)) * 220.0) + exp(-length((p - vec2(cx + 0.04, base - 0.165)) * vec2(1.0, 0.7)) * 220.0);
	col += vec3(1.0, 0.6, 0.2) * br * lights * fl * 1.2;
	col = paint_lights(col, (1.0 - smoothstep(0.0, px, door)) * 1.0, vec3(1.0, 0.7, 0.35), fl);
	return mix(col, mist, mist_a);
}

// 6 crystal: a cluster of glowing crystal spires rising from the cave floor + stalactites
vec3 lm_crystal(vec3 col, vec2 p, float A, float t, float px) {
	float side_d = min(p.x, A - p.x);
	if (p.y < 0.12 && side_d < 0.2) {
		// stalactites hanging from the ceiling at the sides
		float cw = 0.035;
		float ci = floor(p.x / cw);
		float h = 0.03 + 0.08 * hash12(vec2(ci, 8.0)) * smoothstep(0.2, 0.02, side_d);
		float lx = abs(fract(p.x / cw) - 0.5) * cw;
		float dd = lx - 0.014 * (1.0 - p.y / h);
		col = paint_land(col, max(dd, p.y - h), px, 0.6 + 0.3 * step(fract(p.x / cw), 0.5), 0.5);
	}
	if (p.y < 0.6) {
		return col;
	}
	float d = 9.0;
	float face = 0.0;
	float glow = 0.0;
	for (int i = 0; i < 6; i++) {
		float fi = float(i);
		float side = step(2.5, fi);
		float x = mix(A * (0.05 + fi * 0.11), A * (0.68 + (fi - 3.0) * 0.12), side);
		float hgt = (0.11 + 0.1 * hash12(vec2(fi, 4.0))) * (1.0 + 0.6 * smoothstep(A * 0.35, 0.0, min(x, A - x)));
		float w = 0.022 + 0.012 * hash12(vec2(fi, 5.0));
		float ang = (fi - 2.5) * 0.06;
		vec2 q = p - vec2(x, 1.0);
		q = vec2(q.x * cos(ang) - q.y * sin(ang), q.x * sin(ang) + q.y * cos(ang));
		float body_d = sd_rect(q, vec2(0.0, -hgt * 0.5), vec2(w, hgt * 0.5));
		float tip = sd_tri(q, vec2(0.0, -hgt), w, w * 2.2);
		float dk = min(body_d, tip);
		if (dk < d) {
			d = dk;
			face = step(0.0, q.x) + 0.35 * step(abs(q.x), w * 0.25);
			glow = smoothstep(0.0, -hgt, q.y);
		}
	}
	float lit = lit_side(p.x, A * 0.5, A * 0.5);
	col = paint_land(col, d, px, 0.65 + 0.4 * face, lit);
	// inner light pulsing up the crystals + aura bleeding out
	float m = 1.0 - smoothstep(-px, px, d);
	float pulse = 0.6 + 0.4 * sin(t * 1.3 - p.y * 18.0);
	col += c_rim.rgb * m * glow * pulse * (0.12 + 0.3 * lights) * c_land.a;
	col += c_rim.rgb * exp(-max(d, 0.0) * 50.0) * (1.0 - m) * (0.05 + 0.1 * lights) * c_land.a;
	return col;
}

// 7 sunset: a cliff with a lighthouse (sweeping beam at dusk / night)
vec3 lm_sunset(vec3 col, vec2 p, float A, float t, float px) {
	if (p.y < 0.45) {
		return col;
	}
	vec2 lb = vec2(A * 0.89, 0.72);
	float hh = 0.14;
	if (p.x > A * 0.66) {
	// cliff on the right
	float cliff_top = 0.715 + 0.012 * sin(p.x * 40.0) + 0.008 * sin(p.x * 97.0) + 0.05 * smoothstep(A * 0.9, A * 0.76, p.x);
	float cliff_x = A * 0.74 - 0.03 * smoothstep(0.72, 1.0, p.y) + 0.008 * sin(p.y * 70.0);
	float dc = max(cliff_top - p.y, cliff_x - p.x);
	// lighthouse
	float k = clamp((lb.y - p.y) / hh, 0.0, 1.0);
	float tw = 0.016 - 0.006 * k;
	float tower = max(abs(p.x - lb.x) - tw, max(p.y - lb.y, lb.y - hh - p.y));
	float lamp = sd_rect(p, vec2(lb.x, lb.y - hh - 0.012), vec2(0.011, 0.012));
	float cap = sd_tri(p, vec2(lb.x, lb.y - hh - 0.024), 0.015, 0.018);
	float lh = min(tower, min(lamp, cap));
	float stripes = step(0.5, fract(k * 4.0));
	float d = min(dc, lh);
	col = paint_land(col, d, px, 0.8 + 0.3 * stripes * step(tower, 0.0), lit_side(p.x, lb.x, 0.05));
	}
	// lantern + rotating beam
	vec2 lc = vec2(lb.x, lb.y - hh - 0.012);
	float lm = 1.0 - smoothstep(0.0, px * 2.0, sd_rect(p, lc, vec2(0.008, 0.008)));
	float on = clamp(lights, 0.0, 1.0);
	col = mix(col, vec3(1.0, 0.95, 0.7), lm * (0.3 + 0.7 * on) * c_land.a);
	if (on > 0.01) {
		vec2 bv = p - lc;
		float ba = sin(t * 0.6) * 0.5 + 3.14159;
		vec2 bd = vec2(cos(ba), sin(ba) * 0.25);
		float along = dot(bv, normalize(bd));
		float perp = abs(bv.x * normalize(bd).y - bv.y * normalize(bd).x);
		float beam = step(0.0, along) * exp(-perp / (0.004 + max(along, 0.0) * 0.08) * 1.5) * exp(-max(along, 0.0) * 2.2);
		col = screen_blend(col, vec3(1.0, 0.95, 0.75), beam * on * 0.5);
		col += vec3(1.0, 0.9, 0.6) * exp(-length(bv) * 90.0) * on * 0.6;
	}
	return col;
}

// 8 aurora: snow-capped mountain range behind the pine hills
vec3 lm_aurora(vec3 col, vec2 p, float A, float t, float px) {
	if (p.y < 0.5) {
		return col;
	}
	float side = smoothstep(0.0, A * 0.45, abs(p.x - A * 0.5));
	float r1 = tri(p.x * 1.6 + 0.35);
	float ridge = 0.86 - (0.15 * r1 + 0.05 * tri(p.x * 4.1 + 0.15) + 0.015 * tri(p.x * 10.3)) * (0.6 + 0.55 * side);
	float d = ridge - p.y;
	if (d > 0.002) {
		return col;
	}
	// faces: slope sign of the big ridge term gives a light / shadow side
	float slope = sign(fract(p.x * 1.6 + 0.35) - 0.5);
	float lx = sky_body.x * A;
	float facing = 0.5 + 0.5 * slope * sign(lx - p.x + 0.0001);
	float depth = smoothstep(ridge, ridge + 0.12, p.y);
	vec3 rock = c_land.rgb * (0.75 + 0.4 * facing);
	float snowline = ridge + 0.03 + 0.03 * vnoise(vec2(p.x * 40.0, 1.0)) + 0.015 * sin(p.x * 90.0);
	float snow = 1.0 - smoothstep(snowline - 0.004, snowline + 0.004, p.y);
	vec3 snowc = mix(c_land.rgb * 1.9 + 0.08, c_rim.rgb, 0.35 + 0.4 * facing);
	vec3 mc = mix(rock, snowc, snow * 0.9);
	mc = mix(mc, col, depth * 0.35);
	float m = 1.0 - smoothstep(-px, px, d);
	return mix(col, mc, m * c_land.a);
}

// 9 lava: a distant volcano with a glowing crater, lava rivers down its flanks and a rising plume
vec3 lm_lava(vec3 col, vec2 p, float A, float t, float px) {
	if (p.y < 0.36) {
		return col;
	}
	float cx = A * 0.66;
	float top = 0.73;
	float u = clamp((p.y - top) / (1.02 - top), 0.0, 1.0);
	float hw = 0.045 + 0.3 * pow(u, 1.35);
	float crater = 0.006 * smoothstep(0.03, 0.0, abs(p.x - cx));
	float dv = max(abs(p.x - cx) - hw, top + crater - p.y);
	float m = 1.0 - smoothstep(-px, px, dv);
	// plume (fbm smoke column with a glowing underside)
	if (p.y < top + 0.01) {
		float py = top - p.y;
		float wob = 0.02 * sin(py * 9.0 - t * 0.5);
		float pw = 0.03 + py * 0.35;
		float n = lod > 0 ? fbm(vec2((p.x - cx - wob) * 9.0, py * 5.0 - t * 0.25), 3) : 0.55;
		float plume = smoothstep(pw, pw * 0.3, abs(p.x - cx - wob - py * 0.1)) * smoothstep(0.38, 0.0, py) * smoothstep(0.35, 0.7, n + 0.2);
		vec3 smoke = mix(c_land.rgb * 1.6, c_rim.rgb, exp(-py * 14.0) * 0.6);
		col = mix(col, smoke, plume * 0.75 * c_land.a);
	}
	if (m > 0.0) {
		vec3 vc = c_land.rgb * (0.8 + 0.4 * lit_side(p.x, cx, hw));
		// lava rivers
		float river = 0.0;
		for (int i = 0; i < 3; i++) {
			float fi = float(i);
			float rx = cx + (fi - 1.0) * hw * 0.55 + 0.012 * sin(p.y * 60.0 + fi * 2.0);
			river = max(river, 1.0 - smoothstep(0.0, 0.0035 + 0.004 * u, abs(p.x - rx)));
		}
		river *= smoothstep(0.0, 0.08, u) * (1.0 - smoothstep(0.55 - 0.1 * float(lod == 0), 0.9, u));
		float hot = 0.75 + 0.25 * sin(t * 2.0 - p.y * 40.0);
		vc = mix(vc, mix(c_accent.rgb, c_accent2.rgb, 0.4), river * hot * (0.55 + 0.45 * lights));
		col = mix(col, vc, m * c_land.a);
	}
	// crater glow
	col += c_accent2.rgb * exp(-length((p - vec2(cx, top)) * vec2(1.0, 2.2)) * 28.0) * (0.35 + 0.35 * lights) * (0.85 + 0.15 * sin(t * 3.0));
	return col;
}

// ------------------------------------------------------------------------------------------------ 0 candy
vec3 m_candy(vec2 p, float A, float s, float t, float px) {
	float y = p.y;
	vec3 col = mix(c_top.rgb, c_bottom.rgb, smoothstep(0.0, 1.0, y));
	// warm sugary glow
	col = screen_blend(col, c_accent.rgb, 0.4 * exp(-pow(length((p - vec2(A * 0.5, 0.35)) * vec2(1.0, 1.3)), 2.0) * 3.0));
	// diagonal candy stripes (parallax 0.12)
	float sy = y - s * 0.12;
	float d = (p.x * 0.8 + sy) * 4.2 - t * 0.03;
	float fd = abs(fract(d) - 0.5);
	float band = smoothstep(0.24, 0.26 + px * 8.0, fd);
	float thin = 1.0 - smoothstep(0.0, 0.012 + px * 6.0, abs(fd - 0.14));
	col = mix(col, c_accent.rgb, band * 0.13);
	col = mix(col, c_accent2.rgb, thin * 0.12);
	// peppermint swirls drifting in a far layer (parallax 0.25)
	vec2 q = vec2(p.x, y - s * 0.25);
	float cs = 0.34;
	vec2 id = floor(q / cs);
	vec2 f = fract(q / cs) - 0.5;
	vec2 h2 = hash22(id + 3.1);
	float r = 0.2 + 0.12 * h2.x;
	vec2 off = (h2 - 0.5) * (0.9 - 2.0 * r);
	vec2 dv = f - off;
	float dd = length(dv);
	float on = step(0.5, hash12(id + 9.7));
	float disk = 1.0 - smoothstep(r - 0.012, r, dd);
	float ang = atan(dv.y, dv.x) + t * 0.25 * (h2.y - 0.5);
	float sw = smoothstep(-0.15, 0.15, sin(ang * 3.0 + dd / r * 5.0));
	vec3 mint = mix(c_accent.rgb, c_accent2.rgb, sw * 0.8);
	mint = mix(mint, c_accent.rgb, smoothstep(r * 0.55, r * 0.0, length(dv - vec2(-r * 0.3, -r * 0.3))) * 0.5);
	col = mix(col, mint, disk * on * 0.30);
	col = mix(col, c_accent.rgb, (1.0 - smoothstep(0.0, 0.01, abs(dd - r + 0.008))) * on * 0.25);
	col = sky_fx(col, p, A, s, t, px, 1.0, true);
	col = lm_candy(col, p, A, t, px);
	// cotton-candy clouds puffing in from both sides (two layers, scalloped puffs)
	for (int i = 0; i < 2; i++) {
		if (lod == 0 && i == 0) { continue; }
		float fi = float(i);
		float fac = 0.18 + fi * 0.16;
		vec2 cq = vec2(p.x, y - s * fac);
		float sided = min(cq.x, A - cq.x);
		float n = fbm(vec2(cq.y * 2.5 + fi * 7.0 + step(A * 0.5, cq.x) * 13.0, t * 0.02), 3);
		float lobe = abs(sin(cq.y * (24.0 - fi * 6.0) + fi * 2.0 + n * 4.0));
		float reach = 0.012 + 0.05 * smoothstep(0.3, 0.7, n) + 0.025 * lobe - fi * 0.006;
		float shape = reach - sided;
		float cm = smoothstep(0.0, px * 2.0 + 0.002, shape);
		float shade = smoothstep(0.0, 0.05, shape);
		vec3 cc = mix(mix(c_accent2.rgb, c_top.rgb, 0.35), c_accent.rgb, 0.25 + shade * 0.75 - fi * 0.2);
		col = mix(col, cc, cm * (0.9 - fi * 0.15));
	}
	return col;
}

// ------------------------------------------------------------------------------------------------ 1 bubble
vec3 bubble_layer(vec3 col, vec2 p, float cellsz, float s, float fac, float rise, float t, float seed, float alpha, float px) {
	vec2 q = vec2(p.x + seed * 0.37, p.y - s * fac + t * rise);
	vec2 id = floor(q / cellsz);
	vec2 f = fract(q / cellsz) - 0.5;
	float h = hash12(id + seed);
	if (h > 0.55) {
		return col;
	}
	vec2 h2 = hash22(id + seed * 3.3);
	float r = 0.18 + 0.2 * h2.y;
	vec2 c = (h2 - 0.5) * (0.92 - 2.0 * r);
	c.x += 0.05 * sin(t * 0.7 + h * 30.0);
	vec2 d = f - c;
	float dist = length(d) / r;
	float aa = px * 2.0 / (cellsz * r);
	float inside = 1.0 - smoothstep(1.0 - aa, 1.0, dist);
	float rim = smoothstep(0.72, 1.0, dist) * inside;
	float ang = atan(d.y, d.x);
	vec3 film = 0.5 + 0.5 * cos(6.2831 * (vec3(0.0, 0.33, 0.67) + ang * 0.25 + dist * 0.7 + t * 0.05 + h * 4.0));
	vec3 bcol = mix(c_accent.rgb, film, 0.55);
	col = mix(col, col + 0.06, inside * alpha);
	col = mix(col, bcol, rim * alpha * 0.9);
	float hl = 1.0 - smoothstep(0.0, 0.22, length(d / r - vec2(-0.42, -0.42)));
	col = mix(col, vec3(1.0), hl * alpha * 1.1);
	return col;
}

vec3 m_bubble(vec2 p, float A, float s, float t, float px) {
	float y = p.y;
	float g = smoothstep(0.0, 1.0, y * 0.85 + p.x * 0.25);
	vec3 col = mix(c_top.rgb, c_bottom.rgb, g);
	// iridescent sheen flowing diagonally
	float n = fbm(vec2(p.x * 1.4, (y - s * 0.06) * 1.4) + t * 0.025, 3);
	float k = p.x * 0.9 + y * 0.7 + n * 1.3 + t * 0.02;
	vec3 iri = 0.5 + 0.5 * cos(6.2831 * (vec3(0.0, 0.33, 0.67) + k));
	col = mix(col, screen_blend(col, iri, 0.6), 0.20);
	col = mix(col, c_accent2.rgb, 0.12 * smoothstep(0.35, 0.75, n));
	// soft light from above
	col = screen_blend(col, vec3(1.0), 0.25 * smoothstep(0.45, 0.0, y));
	col = sky_fx(col, p, A, s, t, px, 1.0, true);
	col = lm_bubble(col, p, A, t, px);
	// soap bubbles: far (small, faint) and mid layer
	if (lod > 0) {
		col = bubble_layer(col, p, 0.16, s, 0.18, 0.012, t, 1.0, 0.25, px);
	}
	col = bubble_layer(col, p, 0.30, s, 0.32, 0.02, t, 7.0, 0.38, px);
	return col;
}

// ------------------------------------------------------------------------------------------------ 2 neon
vec3 m_neon(vec2 p, float A, float s, float t, float px) {
	float y = p.y;
	float hy = 0.40;
	vec3 sky = mix(c_top.rgb, c_bottom.rgb, smoothstep(0.0, hy, y));
	vec3 col = sky;
	float cx = A * 0.5;
	// stars above the horizon
	float st = starfield(vec2(p.x, y - s * 0.02), 0.035, 0.28, max(0.0011, px * 0.9), t, 2.0);
	col += vec3(0.85, 0.8, 1.0) * st * 0.7 * smoothstep(hy, hy * 0.4, y) * stars;
	// synthwave sun sinking into the horizon (dawn / day / dusk variants)
	if (sky_body.w > 0.5 && y < hy) {
		vec2 sc = vec2(sky_body.x * A, sky_body.y);
		float sr = sky_body.z;
		vec2 d = p - sc;
		float dl = length(d);
		col += glow_col.rgb * glow_col.a * exp(-max(dl - sr, 0.0) * 6.0);
		float sy = d.y / sr;
		float gaps = 1.0;
		if (sy > -0.1) {
			float sp = fract(sy * 5.0 + t * 0.15);
			gaps = smoothstep(0.1 + 0.3 * (sy + 0.1), 0.16 + 0.3 * (sy + 0.1), sp);
		}
		float disc = (1.0 - smoothstep(sr - px * 1.5, sr, dl)) * gaps;
		col = mix(col, mix(body_col.rgb, c_accent2.rgb * 0.4 + vec3(1.0, 0.3, 0.6) * 0.6, smoothstep(-0.9, 0.9, sy)), disc);
	}
	// horizon glow
	float hg = exp(-abs(y - hy) * 9.0);
	col += c_accent2.rgb * hg * 0.35 + c_accent.rgb * exp(-abs(y - hy) * 3.5) * 0.18;
	// wireframe mountains
	float mh = 0.035 + 0.05 * tri(p.x * 1.7 + 0.2) + 0.025 * tri(p.x * 4.3 + 0.7);
	mh *= 0.6 + 0.8 * smoothstep(0.0, cx, abs(p.x - cx));
	float my = hy - mh;
	if (y > my && y < hy) {
		col = mix(col, c_top.rgb * 0.6 + c_accent.rgb * 0.07, 0.92);
		float rid = 1.0 - smoothstep(0.0, px * 2.0 + 0.001, abs(fract(p.x * 4.3 + 0.7) - 0.5) * 0.08);
		col += c_accent.rgb * rid * 0.10 * smoothstep(my, hy, y);
	}
	float edge = exp(-abs(y - my) / (px * 1.6 + 0.0008));
	col += c_accent2.rgb * edge * 0.9 * step(y, hy + 0.001);
	col += c_accent2.rgb * exp(-abs(y - my) * 60.0) * 0.18 * step(y, hy);
	col = lm_neon(col, p, A, t, px, hy);
	// perspective floor grid
	if (y > hy) {
		float dy = y - hy;
		float z = 0.12 / dy;
		float gx = (p.x - cx) * z * 11.0;
		float gz = z * 5.0 + s * 2.4 + t * 0.2;
		vec2 fw = vec2(fwidth(gx), fwidth(gz));
		float lx = 1.0 - smoothstep(0.0, fw.x * 1.5, abs(fract(gx) - 0.5) * -1.0 + 0.5);
		float lz = 1.0 - smoothstep(0.0, fw.y * 1.5, abs(fract(gz) - 0.5) * -1.0 + 0.5);
		float lines = max(lx, lz);
		float soft_x = exp(-(0.5 - abs(fract(gx) - 0.5)) / max(fw.x * 4.0, 0.0001));
		float soft_z = exp(-(0.5 - abs(fract(gz) - 0.5)) / max(fw.y * 4.0, 0.0001));
		float glow = max(soft_x, soft_z);
		float fade = smoothstep(0.0, 0.10, dy) * (0.55 + 0.45 * smoothstep(0.6, 0.0, dy));
		vec3 floorc = mix(c_bottom.rgb * 0.8, c_top.rgb * 1.2 + c_accent.rgb * 0.06, smoothstep(0.0, 0.6, dy));
		col = floorc + c_accent2.rgb * exp(-dy * 14.0) * 0.22 + c_accent.rgb * exp(-dy * 4.0) * 0.08;
		col += mix(c_accent.rgb, vec3(1.0, 0.35, 0.9), 0.25) * (lines * 0.5 + glow * 0.22) * fade;
		// moving light pulse along the floor
		float pulse = exp(-pow(fract(gz * 0.125 - t * 0.05) - 0.5, 2.0) * 60.0);
		col += c_accent2.rgb * lines * pulse * 0.25 * fade;
	}
	// subtle scanlines
	col *= 0.97 + 0.03 * sin(y * size.y * 1.5);
	return col;
}

// ------------------------------------------------------------------------------------------------ 3 ocean
vec3 m_ocean(vec2 p, float A, float s, float t, float px) {
	float y = p.y;
	vec3 col = mix(c_top.rgb, c_bottom.rgb, smoothstep(-0.1, 1.0, y));
	// sunlight from the surface
	col = screen_blend(col, c_accent.rgb, 0.22 * smoothstep(0.5, -0.1, y));
	// god rays fanning from above
	float rx = (p.x - A * 0.35) / (y + 0.35);
	float rays = 0.5 + 0.5 * sin(rx * 9.0 + t * 0.25) * sin(rx * 15.0 - t * 0.35 + 1.3);
	rays = pow(rays, 3.0) * smoothstep(0.85, 0.0, y);
	col = mix(col, c_accent.rgb, rays * 0.16);
	// caustics shimmer (top half)
	if (lod > 0 && y < 0.55) {
		vec2 cq = vec2(p.x * 13.0, (y - s * 0.15) * 13.0);
		cq += 0.6 * vec2(sin(cq.y * 0.7 + t * 0.4), cos(cq.x * 0.6 + t * 0.35));
		vec2 vo = voronoi(cq, t * 0.6);
		float cvar = smoothstep(0.3, 0.7, fbm(cq * 0.15 + t * 0.05, 2));
		float caus = (1.0 - smoothstep(0.0, 0.14, vo.y)) * (0.25 + 0.75 * cvar);
		col += c_accent.rgb * caus * 0.06 * smoothstep(0.5, 0.0, y);
	}
	// drifting particulate haze
	float haze = fbm(vec2(p.x * 2.0, (y - s * 0.25) * 2.0 + t * 0.02), lod > 1 ? 3 : 2);
	col = mix(col, c_accent2.rgb * 0.6 + col * 0.4, smoothstep(0.5, 0.8, haze) * 0.14);
	col = lm_ocean(col, p, A, t, px);
	// kelp forest silhouettes swaying at the sides
	for (int i = 0; i < 4; i++) {
		if (lod == 0 && i >= 2) { break; }
		float fi = float(i);
		float side = mod(fi, 2.0);
		float bx = mix(0.03 + fi * 0.025, A - 0.03 - fi * 0.025, side);
		float hgt = 0.35 + 0.15 * hash12(vec2(fi, 3.0));
		float up = 1.0 - y;
		float sway = sin(up * 9.0 - t * 0.8 + fi * 2.0) * 0.025 * smoothstep(0.0, hgt, up);
		float kw = 0.012 * (1.0 - smoothstep(0.0, hgt, up)) + 0.002;
		float kd = abs(p.x - bx - sway) - kw;
		float leaf = sin(up * 40.0 + fi) * 0.006;
		float km = (1.0 - smoothstep(0.0, px * 2.0, kd - abs(leaf))) * step(up, hgt);
		col = mix(col, c_bottom.rgb * 0.7 + vec3(0.0, 0.06, 0.05), km * 0.65);
	}
	// sea floor glow
	col += c_accent2.rgb * 0.06 * smoothstep(0.75, 1.0, y);
	return col;
}

// ------------------------------------------------------------------------------------------------ 4 galaxy
vec3 m_galaxy(vec2 p, float A, float s, float t, float px) {
	float y = p.y;
	vec3 col = mix(c_top.rgb, c_bottom.rgb, smoothstep(0.0, 1.0, y));
	vec2 q = vec2(p.x, y - s * 0.06);
	// milky-way band across the screen
	float band = exp(-pow((p.x - A * 0.5) * 1.1 + (q.y - 0.5 - 0.0 * t) * 0.55 - 0.08 * sin(q.y * 3.0), 2.0) * 7.0);
	vec2 wq = q * 2.2 + vec2(t * 0.008, -t * 0.004);
	float w1 = fbm(wq, lod > 1 ? 4 : 3);
	float n = fbm(wq * 1.3 + vec2(w1 * 1.8, -w1), lod > 1 ? 4 : 3);
	float neb = smoothstep(0.35, 0.85, n) * (0.35 + band * 0.9);
	float dust = lod > 0 ? smoothstep(0.55, 0.75, fbm(wq * 2.5 + 7.0, 2)) : 0.0;
	col += c_accent.rgb * pow(neb, 1.6) * 0.55;
	col += c_accent2.rgb * smoothstep(0.4, 0.95, w1) * (0.15 + band * 0.35) * 0.6;
	col += vec3(1.0, 0.55, 0.85) * pow(neb, 3.0) * 0.18;
	col *= 1.0 - dust * band * 0.35;
	// stars: far / near / flares (different parallax)
	float st1 = starfield(vec2(p.x, y - s * 0.03), 0.028, 0.32, max(0.0010, px * 0.85), t, 1.0);
	float st2 = starfield(vec2(p.x, y - s * 0.07), 0.055, 0.30, max(0.0016, px * 1.1), t * 1.3, 5.0);
	float fl = flarestar(vec2(p.x, y - s * 0.1), 0.16, 0.22, max(0.0022, px * 1.3), t, 9.0);
	col += vec3(0.85, 0.88, 1.0) * st1 * (0.5 + band * 0.6);
	col += vec3(1.0, 0.95, 0.9) * st2 * 0.85;
	col += mix(vec3(0.8, 0.9, 1.0), vec3(1.0, 0.85, 0.95), hash12(floor(p / 0.16))) * fl * 0.9;
	// a distant ringed planet low on the left
	vec2 pc = vec2(A * 0.16, 0.86 - s * 0.012);
	vec2 dp = p - pc;
	float pr = 0.055;
	float pl = 1.0 - smoothstep(pr - px * 1.5, pr, length(dp));
	float shade = clamp(0.5 - dot(normalize(dp + 0.0001), vec2(-0.7, -0.7)) * 0.5, 0.0, 1.0);
	vec3 pcol = mix(c_accent2.rgb * 0.9 + 0.15, c_bottom.rgb * 0.6, shade);
	pcol += 0.05 * sin(dp.y * 140.0 + dp.x * 30.0);
	vec2 rd = vec2(dp.x * 0.94 + dp.y * 0.34, -dp.x * 0.34 + dp.y * 0.94);
	float ring = abs(length(rd * vec2(1.0, 3.6)) - pr * 1.65);
	float rm = (1.0 - smoothstep(0.004, 0.009, ring)) * (step(0.0, rd.y) + (1.0 - pl));
	col = mix(col, pcol, pl * 0.92);
	col = mix(col, c_accent.rgb * 0.7 + 0.3, rm * 0.55);
	col += c_accent2.rgb * exp(-max(length(dp) - pr, 0.0) * 40.0) * 0.12 * (1.0 - pl);
	col = lm_galaxy(col, p, A, s, t, px);
	return col;
}

// ------------------------------------------------------------------------------------------------ 5 jungle
vec3 leaf_layer(vec3 col, vec2 p, float A, float s, float fac, float cell, float len, float wid, vec3 lc, float t, float seed, float px) {
	float y = p.y - s * fac;
	float ci = floor(y / cell);
	for (int k = -1; k <= 1; k++) {
		float c = ci + float(k);
		for (int side = 0; side < 2; side++) {
			float sd = float(side);
			float h = hash12(vec2(c, seed + sd * 11.0));
			if (h < 0.25) {
				continue;
			}
			float by = (c + 0.5 + (hash12(vec2(c, seed + 5.0 + sd)) - 0.5) * 0.6) * cell;
			float bx = mix(-0.02, A + 0.02, sd);
			float dir = mix(1.0, -1.0, sd);
			float a0 = mix(-0.75, 0.55, h) + 0.06 * sin(t * 0.9 + c * 1.7);
			float ang = (sd > 0.5) ? (3.14159 - a0) : a0;
			float ll = len * (0.75 + 0.5 * fract(h * 7.3));
			float rib;
			float dd = leaf_shape(vec2(p.x, y), vec2(bx, by), ang, ll, wid * (0.8 + 0.4 * fract(h * 3.1)), rib);
			float m = 1.0 - smoothstep(-px, px, dd);
			vec3 lcol = lc * (0.9 + 0.2 * fract(h * 13.0));
			lcol = mix(lcol, lcol * 1.25, smoothstep(0.0, 0.8, rib) * (1.0 - smoothstep(0.8, 1.0, rib)) * 0.4);
			lcol = mix(lcol, lc * 0.7, (1.0 - smoothstep(0.0, 0.08, rib)) * 0.6);
			col = mix(col, lcol, m);
		}
	}
	return col;
}

vec3 m_jungle(vec2 p, float A, float s, float t, float px) {
	float y = p.y;
	vec3 col = mix(c_top.rgb, c_bottom.rgb, smoothstep(-0.05, 1.05, y));
	// canopy sun
	col = screen_blend(col, c_accent.rgb, 0.45 * exp(-pow(length((p - vec2(A * 0.7, -0.05)) * vec2(1.0, 1.3)), 2.0) * 5.0));
	// light shafts
	float rx = (p.x - A * 0.8) + y * 0.45;
	float sh = pow(0.5 + 0.5 * sin(rx * 26.0 + t * 0.12) * sin(rx * 11.0 - 1.0), 4.0);
	col = screen_blend(col, c_accent.rgb, sh * 0.16 * smoothstep(1.0, 0.0, y));
	col = sky_fx(col, p, A, s, t, px, 1.0, true);
	col = lm_jungle(col, p, A, t, px);
	// dappled bokeh
	if (lod > 0) {
		float bk = fbm(vec2(p.x * 5.0, (y - s * 0.2) * 5.0) + t * 0.05, 2);
		col = screen_blend(col, c_accent.rgb, smoothstep(0.62, 0.8, bk) * 0.12);
	}
	// leaf layers (far -> near); leaves only live near the side edges, skip the centre column
	float side_d = min(p.x, A - p.x);
	vec3 far_c = mix(c_top.rgb, c_bottom.rgb, 0.45) * vec3(0.85, 0.95, 0.9);
	if (lod > 1 && side_d < 0.24) {
		col = leaf_layer(col, p, A, s, 0.12, 0.16, 0.20, 0.045, mix(far_c, c_top.rgb, 0.25), t, 1.0, px);
	}
	if (lod > 0 && side_d < 0.2) {
		col = leaf_layer(col, p, A, s, 0.22, 0.22, 0.16, 0.05, mix(c_accent2.rgb * 0.95, col, 0.2), t * 1.1, 4.0, px);
	}
	if (side_d < 0.17) {
		col = leaf_layer(col, p, A, s, 0.38, 0.30, 0.135, 0.055, c_bottom.rgb * 0.78, t * 1.2, 8.0, px);
	}
	// humid haze toward the bottom
	col = mix(col, c_bottom.rgb * 1.1, 0.12 * smoothstep(0.6, 1.0, y));
	return col;
}

// ------------------------------------------------------------------------------------------------ 6 crystal
vec3 shard_layer(vec3 col, vec2 p, float A, float s, float fac, float cell, float len, float wid, vec3 cc, float t, float seed, float px, float alpha) {
	float y = p.y - s * fac;
	float ci = floor(y / cell);
	for (int k = -1; k <= 1; k++) {
		float c = ci + float(k);
		for (int side = 0; side < 2; side++) {
			float sd = float(side);
			float h = hash12(vec2(c, seed + sd * 13.0));
			if (h < 0.3) {
				continue;
			}
			float by = (c + 0.5 + (hash12(vec2(c + 2.0, seed + sd)) - 0.5) * 0.5) * cell;
			float bx = mix(-0.07, A + 0.07, sd);
			float a0 = mix(-0.95, -0.15, fract(h * 3.7));
			float ang = (sd > 0.5) ? (3.14159 - a0) : a0;
			vec2 d = vec2(p.x, y) - vec2(bx, by);
			float ca = cos(ang);
			float sa = sin(ang);
			vec2 l = vec2(d.x * ca + d.y * sa, -d.x * sa + d.y * ca);
			float L = len * (0.7 + 0.6 * fract(h * 5.7));
			float W = wid * (0.7 + 0.6 * fract(h * 9.1));
			float u = l.x / L;
			if (u < 0.0 || u > 1.0) {
				continue;
			}
			float hw = W * min(1.0, (1.0 - u) / 0.28);
			float dd = abs(l.y) - hw;
			float m = (1.0 - smoothstep(-px, px, dd)) * alpha;
			float face = step(0.0, l.y);
			vec3 sc = mix(cc * 0.72, cc * 1.18 + 0.06, face);
			// tip facets
			sc = mix(sc, sc * 1.12 + 0.05, step(0.72, u) * (1.0 - face) * 0.6);
			// glint sweeping along the shard
			float gl = exp(-pow(u - fract(t * 0.12 + h * 3.0) * 1.6 + 0.3, 2.0) * 80.0);
			sc += vec3(1.0) * gl * 0.35 * face;
			// bright ridge + rim
			float ridge = 1.0 - smoothstep(0.0, px * 2.0 + 0.001, abs(l.y));
			float rim = 1.0 - smoothstep(0.0, px * 2.0 + 0.0015, abs(dd));
			sc = mix(sc, vec3(1.0), (ridge * 0.35 + rim * 0.45));
			col = mix(col, sc, m);
			// inner light bleeding out of the crystal
			col += cc * exp(-max(dd, 0.0) * 30.0) * 0.08 * alpha * (1.0 - m);
		}
	}
	return col;
}

vec3 m_crystal(vec2 p, float A, float s, float t, float px) {
	float y = p.y;
	vec3 col = mix(c_top.rgb, c_bottom.rgb, smoothstep(-0.1, 1.0, y));
	// faceted gem walls: triangular lattice, flat shaded per facet
	vec2 q = vec2(p.x, y - s * 0.08) * 7.0;
	vec2 sk = vec2(q.x + q.y * 0.57735, q.y * 1.1547);
	vec2 fi = floor(sk);
	vec2 ff = fract(sk);
	float up = step(ff.x + ff.y, 1.0);
	float fh = hash12(fi * 2.0 + up);
	col *= 0.94 + 0.10 * fh;
	col = mix(col, c_accent2.rgb, 0.05 * step(0.82, fh));
	float tri_edge = min(min(ff.x, ff.y), abs(1.0 - ff.x - ff.y));
	col += c_accent.rgb * (1.0 - smoothstep(0.0, 0.03, tri_edge)) * 0.05;
	// glowing veins of light
	float glow = exp(-pow(length((p - vec2(A * 0.5, 0.55)) * vec2(1.6, 1.0)), 2.0) * 2.5);
	col = screen_blend(col, mix(c_accent2.rgb, vec3(1.0, 0.75, 0.95), 0.4), glow * 0.18);
	col = lm_crystal(col, p, A, t, px);
	// shards: far (dim) and near
	vec3 c1 = mix(c_accent2.rgb, c_bottom.rgb, 0.45);
	vec3 c2 = mix(vec3(0.85, 0.65, 1.0), c_top.rgb, 0.3);
	float side_d = min(p.x, A - p.x);
	if (lod > 0 && side_d < 0.26) {
		col = shard_layer(col, p, A, s, 0.14, 0.13, 0.2, 0.03, mix(c1, col, 0.35), t, 2.0, px, 0.6);
	}
	if (side_d < 0.24) {
		col = shard_layer(col, p, A, s, 0.3, 0.2, 0.17, 0.042, c2, t, 6.0, px, 0.9);
	}
	return col;
}

// ------------------------------------------------------------------------------------------------ 7 sunset
vec3 m_sunset(vec2 p, float A, float s, float t, float px) {
	float y = p.y;
	vec3 col = mix(c_top.rgb, c_accent2.rgb, smoothstep(0.0, 0.5, y));
	col = mix(col, c_bottom.rgb, smoothstep(0.42, 1.0, y));
	col = sky_fx(col, p, A, s, t, px, 1.0, false);
	// sun (striped, sinking) or moon, from the variant's sky body
	vec2 sc = vec2(sky_body.x * A, sky_body.y);
	float sr = sky_body.z;
	vec2 d = p - sc;
	float dl = length(d);
	if (sky_body.w > 1.5) {
		col = sky_fx(col, p, A, s, t, px, 1.0, true);
		// moonlight glitter path toward the dunes
		col += glow_col.rgb * exp(-abs(p.x - sc.x) * 30.0) * smoothstep(sc.y + sr, 0.85, y) * 0.12;
	} else if (sky_body.w > 0.5) {
		col = screen_blend(col, c_accent.rgb, exp(-max(dl - sr, 0.0) * 7.0) * 0.55);
		float stripes = 1.0;
		float sy = (d.y / sr);
		if (sy > 0.05) {
			float sp = fract(sy * 4.5 - t * 0.12);
			float thick = 0.12 + 0.35 * sy;
			stripes = smoothstep(thick - 0.04, thick + 0.04, sp);
		}
		float sun = (1.0 - smoothstep(sr - px * 1.5, sr, dl)) * stripes;
		vec3 sunc = mix(vec3(1.0, 0.97, 0.75), c_accent.rgb, smoothstep(-1.0, 0.1, sy));
		sunc = mix(sunc, c_accent2.rgb * 1.1, smoothstep(0.1, 1.0, sy));
		col = mix(col, sunc, sun);
	}
	// layered clouds drifting with the scroll
	for (int i = 0; i < 3; i++) {
		if (lod == 0 && i == 0) { continue; }
		float fi = float(i);
		float fac = 0.05 + fi * 0.05;
		vec2 cq = vec2(p.x * (2.0 - fi * 0.3) + t * (0.01 + fi * 0.006), (y - s * fac) * (6.0 - fi));
		float rowc = floor(cq.y);
		float rowh = hash12(vec2(rowc, fi));
		float yy = fract(cq.y) - 0.5;
		float n = fbm(vec2(cq.x * 1.5 + rowh * 10.0, rowc), 3);
		float shape = n - abs(yy) * 1.7 - 0.12 + rowh * 0.15;
		float cm = smoothstep(0.0, 0.03, shape) * step(0.5, rowh);
		vec3 cc = mix(c_accent2.rgb, vec3(1.0, 0.85, 0.75), 0.45 - fi * 0.1);
		cc = mix(cc, c_bottom.rgb * 1.3, smoothstep(-0.2, 0.5, yy) * 0.6);
		col = mix(col, cc, cm * (0.45 + fi * 0.15));
	}
	col = lm_sunset(col, p, A, t, px);
	// distant hills
	for (int i = 0; i < 3; i++) {
		float fi = float(i);
		float hy = 0.86 + fi * 0.05 - 0.045 * sin(p.x * (5.0 + fi * 2.0) + fi * 2.3) - 0.02 * sin(p.x * 13.0 + fi);
		float hm = smoothstep(hy - px, hy + px, y);
		vec3 hc = mix(c_bottom.rgb * 1.15, c_bottom.rgb * 0.55, fi / 2.0);
		hc = mix(hc, c_accent2.rgb, 0.12 * (1.0 - fi / 2.0));
		col = mix(col, hc, hm);
	}
	// warm haze
	col = screen_blend(col, c_accent.rgb, 0.08 * smoothstep(0.6, 0.3, abs(y - 0.4)));
	return col;
}

// ------------------------------------------------------------------------------------------------ 8 aurora
vec3 m_aurora(vec2 p, float A, float s, float t, float px) {
	float y = p.y;
	vec3 col = mix(c_top.rgb, c_bottom.rgb, smoothstep(0.0, 1.0, y));
	float st = starfield(vec2(p.x, y - s * 0.03), 0.032, 0.30, max(0.0010, px * 0.85), t, 4.0);
	float fl = flarestar(vec2(p.x, y - s * 0.05), 0.2, 0.15, max(0.0018, px * 1.2), t, 2.0);
	col += vec3(0.9, 0.95, 1.0) * (st * 0.75 + fl * 0.6) * stars;
	col = sky_fx(col, p, A, s, t, px, 1.0, true);
	// aurora curtains
	vec3 aur = vec3(0.0);
	for (int i = 0; i < 2; i++) {
		float fi = float(i);
		float ay = y - s * (0.04 + fi * 0.02);
		float cy = 0.24 + fi * 0.2 + 0.07 * sin(p.x * (3.0 + fi) + t * 0.18 + fi * 2.0) + 0.04 * fbm(vec2(p.x * 2.0 + t * 0.05, fi * 3.0), 3);
		float dy = ay - cy;
		// bright lower edge, long soft fade upward
		float body = (dy < 0.0) ? exp(dy * (5.5 - fi * 1.5)) : exp(-dy * 38.0);
		float rays = fbm(vec2(p.x * 26.0 + sin(ay * 4.0 + t * 0.3) * 1.5 + t * 0.12 * (fi + 1.0), ay * 1.5), lod > 1 ? 3 : 2);
		rays = 0.35 + 0.9 * smoothstep(0.3, 0.8, rays);
		float fold = 0.6 + 0.4 * sin(p.x * 9.0 - t * 0.4 + fi * 3.0);
		vec3 ac = mix(c_accent.rgb, c_accent2.rgb, smoothstep(-0.02, -0.22, dy));
		aur += ac * body * rays * fold * (0.75 - fi * 0.25);
	}
	aur *= 0.3 + 0.7 * stars;
	col += aur * 0.65;
	col = lm_aurora(col, p, A, t, px);
	col = screen_blend(col, c_accent.rgb, 0.05 * smoothstep(0.5, 0.9, y));
	// snowy hills with pine silhouettes
	float hy = 0.88 - 0.04 * sin(p.x * 4.0 + 1.0) - 0.015 * sin(p.x * 11.0);
	float tc = floor(p.x / 0.045);
	float th = hash12(vec2(tc, 7.0));
	float tx = abs(fract(p.x / 0.045) - 0.5) * 0.045;
	float tree_h = 0.04 + 0.05 * th;
	float tri_w = (1.0 - clamp((hy - y) / tree_h, 0.0, 1.0)) * 0.018;
	float zig = fract((hy - y) / tree_h * 3.0) * 0.006;
	float tree = step(0.35, th) * step(tx, tri_w - zig + 0.003) * step(hy - tree_h, y);
	vec3 treec = c_top.rgb * 0.8 + vec3(0.0, 0.03, 0.05);
	col = mix(col, treec, tree * step(y, hy + 0.01));
	float hm = smoothstep(hy - px, hy + px, y);
	vec3 snow = mix(vec3(0.78, 0.88, 1.0), c_bottom.rgb * 1.4, smoothstep(hy, 1.0, y));
	snow += aur * 0.25;
	col = mix(col, snow * 0.75, hm);
	return col;
}

// ------------------------------------------------------------------------------------------------ 9 lava
vec3 m_lava(vec2 p, float A, float s, float t, float px) {
	float y = p.y;
	vec3 col = mix(c_top.rgb, c_bottom.rgb, smoothstep(0.0, 1.0, y));
	vec2 q = vec2(p.x, y - s * 0.22);
	// heat shimmer
	q.x += 0.003 * sin(q.y * 50.0 + t * 3.0);
	// cracked obsidian crust: plates with glowing magma in the cracks
	vec2 wq = q * 4.2;
	if (lod > 1) {
		wq += 0.9 * vec2(fbm(q * 2.5 + t * 0.03, 2), fbm(q * 2.5 + 4.0 - t * 0.03, 2));
	} else {
		wq += 0.35 * vec2(sin(q.y * 9.0 + t * 0.2), sin(q.x * 8.0 - t * 0.17));
	}
	vec2 vo = voronoi(wq, t * 0.08);
	float heat = smoothstep(0.32, 0.68, fbm(q * 2.2 + vec2(0.0, t * 0.04) + 11.0, 3));
	float crack = vo.y / (0.35 + 0.65 * heat);
	float side = 0.4 + 0.6 * smoothstep(0.06, 0.24, abs(p.x - A * 0.5));
	float deep = 0.5 + 0.5 * smoothstep(0.1, 1.0, y);
	float flick = 0.85 + 0.15 * sin(t * 2.2 + vo.x * 9.0 + q.y * 12.0);
	float plate = fbm(q * 18.0, lod > 1 ? 2 : 1);
	vec3 crust = col * (0.8 + 0.35 * plate) * (0.75 + 0.25 * vo.x);
	// plates are lit by the magma around them
	crust += c_accent.rgb * (1.0 - smoothstep(0.0, 0.35, crack)) * 0.10 * deep;
	col = crust;
	float core = 1.0 - smoothstep(0.0, 0.035, crack);
	float halo = 1.0 - smoothstep(0.0, 0.16, crack);
	vec3 magma = mix(c_accent.rgb, c_accent2.rgb, core * 0.6);
	col += c_accent.rgb * halo * 0.16 * side * deep;
	col = mix(col, magma, core * 0.62 * side * deep * flick * (0.25 + 0.75 * heat));
	// magma glow pooling at the bottom + rising heat haze
	float pool = smoothstep(0.6, 1.08, y);
	col += c_accent.rgb * pool * (0.32 + 0.08 * sin(t * 1.3 + p.x * 6.0));
	col += c_accent2.rgb * pow(pool, 3.0) * 0.22;
	if (lod > 0) {
		float hz = fbm(vec2(p.x * 3.0, y * 2.0 + t * 0.15), 2);
		col += c_accent.rgb * smoothstep(0.55, 0.85, hz) * 0.06;
	}
	col = lm_lava(col, p, A, t, px);
	// dark vignette at the top: smoky ceiling
	col *= 0.7 + 0.3 * smoothstep(0.0, 0.25, y);
	return col;
}

void fragment() {
	float A = size.x / max(size.y, 1.0);
	vec2 p = vec2(UV.x * A, UV.y);
	float s = scroll / max(size.y, 1.0);
	float t = TIME + time_offset;
	float px = 1.0 / max(size.y, 1.0);
	vec3 col;
	if (mode == 0) {
		col = m_candy(p, A, s, t, px);
	} else if (mode == 1) {
		col = m_bubble(p, A, s, t, px);
	} else if (mode == 2) {
		col = m_neon(p, A, s, t, px);
	} else if (mode == 3) {
		col = m_ocean(p, A, s, t, px);
	} else if (mode == 4) {
		col = m_galaxy(p, A, s, t, px);
	} else if (mode == 5) {
		col = m_jungle(p, A, s, t, px);
	} else if (mode == 6) {
		col = m_crystal(p, A, s, t, px);
	} else if (mode == 7) {
		col = m_sunset(p, A, s, t, px);
	} else if (mode == 8) {
		col = m_aurora(p, A, s, t, px);
	} else {
		col = m_lava(p, A, s, t, px);
	}
	if (fog > 0.001) {
		col = fog_fx(col, p, A, s, t);
	}
	// gentle dithering kills gradient banding on phones
	col += (hash12(UV * size + fract(t) * 13.0) - 0.5) / 255.0;
	float a = 1.0;
	if (corner_radius > 0.0) {
		vec2 hp = abs(UV * size - size * 0.5) - (size * 0.5 - vec2(corner_radius));
		float dd = length(max(hp, vec2(0.0))) + min(max(hp.x, hp.y), 0.0) - corner_radius;
		a = clamp(0.5 - dd, 0.0, 1.0);
	}
	COLOR = vec4(clamp(col, 0.0, 1.0), a * COLOR.a);
}
