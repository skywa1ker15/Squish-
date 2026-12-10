shader_type canvas_item;
// SQUISH jelly body. UV is the body's material frame: a unit disc (0.5,0.5 = centre, radius 0.5 = outline)
// that deforms with the soft body. Pseudo-3D sphere shading + skin pattern + jelly translucency + gloss.

uniform vec4 base_color : source_color = vec4(1.0, 0.494, 0.714, 1.0);
uniform vec4 secondary_color : source_color = vec4(1.0, 0.82, 0.9, 1.0);
uniform int pattern = 0;          // 0 solid 1 gradient 2 stripes 3 dots 4 stars 5 swirl 6 galaxy 7 rainbow
                                  // 8 marble 9 checker 10 hearts 11 lava 12 glitter
uniform float gloss : hint_range(0.0, 1.0) = 0.8;
uniform float translucency : hint_range(0.0, 1.0) = 0.25;
uniform float flash : hint_range(0.0, 1.0) = 0.0;
uniform float shield : hint_range(0.0, 1.0) = 0.0;
uniform float time_offset = 0.0;
uniform float alpha_mul : hint_range(0.0, 1.0) = 1.0;
uniform float fever : hint_range(0.0, 1.0) = 0.0;     // golden glossy shimmer
uniform float charge : hint_range(0.0, 1.0) = 0.0;    // dash charge: glowing core
uniform float ghost : hint_range(0.0, 1.0) = 0.0;     // v1.2 ghost power-up: translucent spirit + shimmer
uniform vec4 core_color : source_color = vec4(1.0, 0.85, 0.93, 1.0);
// The blob submits ONE triangle array: jelly vertices carry the material-frame UV (0..1); every other vertex
// (shadow, outline, face, sparkles) carries an atlas UV offset by +2 in x and is drawn as texture * vertex colour.

// fragment COLOR arrives pre-multiplied by texture(TEXTURE, UV); keep the raw vertex colour instead
varying vec4 vcol;

void vertex() {
	vcol = COLOR;
}

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), u.x),
			mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * vnoise(p);
		p = p * 2.03 + vec2(1.7, 9.2);
		a *= 0.5;
	}
	return v;
}

vec3 hsv2rgb(vec3 c) {
	vec4 K = vec4(1.0, 2.0 / 3.0, 1.0 / 3.0, 3.0);
	vec3 p = abs(fract(c.xxx + K.xyz) * 6.0 - K.www);
	return c.z * mix(K.xxx, clamp(p - K.xxx, 0.0, 1.0), c.y);
}

// coverage of (d < 0) with screen-space anti-aliasing
float fill_aa(float d) {
	float w = max(fwidth(d), 1e-4);
	return clamp(0.5 - d / w, 0.0, 1.0);
}

float sd_star5(vec2 p, float r, float rf) {
	vec2 k1 = vec2(0.809016994375, -0.587785252292);
	vec2 k2 = vec2(-k1.x, k1.y);
	p.x = abs(p.x);
	p -= 2.0 * max(dot(k1, p), 0.0) * k1;
	p -= 2.0 * max(dot(k2, p), 0.0) * k2;
	p.x = abs(p.x);
	p.y -= r;
	vec2 ba = rf * vec2(-k1.y, k1.x) - vec2(0.0, 1.0);
	float h = clamp(dot(p, ba) / dot(ba, ba), 0.0, r);
	return length(p - ba * h) * sign(p.y * ba.x - p.x * ba.y);
}

float sd_heart(vec2 p) {
	p.x = abs(p.x);
	if (p.y + p.x > 1.0) {
		return length(p - vec2(0.25, 0.75)) - sqrt(2.0) / 4.0;
	}
	vec2 a = p - vec2(0.0, 1.0);
	vec2 b = p - 0.5 * max(p.x + p.y, 0.0);
	return sqrt(min(dot(a, a), dot(b, b))) * sign(p.x - p.y);
}

mat2 rot2(float a) {
	float c = cos(a);
	float s = sin(a);
	return mat2(vec2(c, s), vec2(-s, c));
}

// albedo of the skin pattern at material position q (-1..1, y down); emissive added to `emis`
vec3 skin_albedo(vec2 q, float t, inout vec3 emis) {
	vec3 base = base_color.rgb;
	vec3 sec = secondary_color.rgb;
	if (pattern == 0) {
		return mix(base, mix(base, sec, 0.5), 0.18 * smoothstep(-1.0, 1.0, q.y));
	} else if (pattern == 1) {
		float g = smoothstep(-0.95, 0.95, q.y * 0.9 - q.x * 0.35 + 0.08 * sin(t * 1.3 + q.x * 2.2));
		return mix(base, sec, g);
	} else if (pattern == 2) {
		float s = sin((q.x * 0.75 + q.y) * 6.2 - t * 1.2);
		float m = fill_aa(0.15 - s);
		return mix(base, sec, 1.0 - m);
	} else if (pattern == 3) {
		vec2 g = q * 2.7 + vec2(0.0, t * 0.12);
		float row = floor(g.y);
		g.x += mod(row, 2.0) * 0.5;
		vec2 f = fract(g) - 0.5;
		float d = length(f) - 0.2;
		return mix(base, sec, fill_aa(d));
	} else if (pattern == 4) {
		vec2 g = q * 2.3 + vec2(0.0, t * 0.1);
		float row = floor(g.y);
		g.x += mod(row, 2.0) * 0.5;
		vec2 id = floor(g);
		vec2 f = fract(g) - 0.5;
		float h = hash21(id);
		f = rot2(t * (0.6 + h) + h * 6.28) * f;
		float d = sd_star5(vec2(f.x, -f.y) * 3.2, 0.95, 0.45) / 3.2;
		float m = fill_aa(d);
		float tw = 0.5 + 0.5 * sin(t * 3.0 + h * 40.0);
		emis += sec * m * 0.18 * tw;
		return mix(base, sec, m);
	} else if (pattern == 5) {
		float a = atan(q.y, q.x);
		float r = length(q);
		float s = sin(a * 3.0 + r * 6.5 - t * 1.5);
		float m = smoothstep(-0.35, 0.35, s);
		return mix(base, sec, m);
	} else if (pattern == 6) {
		float n = fbm(q * 1.7 + vec2(t * 0.05, -t * 0.035));
		float n2 = fbm(q * 3.3 - vec2(t * 0.04, 0.0) + n);
		vec3 deep = base * 0.6;
		vec3 neb = mix(sec, vec3(1.0, 0.45, 0.85), smoothstep(0.45, 0.8, n2));
		vec3 col = mix(deep, neb, smoothstep(0.38, 0.85, n) * 0.8);
		// two star layers
		vec2 g1 = q * 9.0;
		vec2 id1 = floor(g1);
		float h1 = hash21(id1);
		vec2 o1 = vec2(hash21(id1 + 3.1), hash21(id1 + 7.7)) - 0.5;
		float d1 = length(fract(g1) - 0.5 - o1 * 0.6);
		float s1 = step(0.78, h1) * smoothstep(0.14, 0.0, d1) * (0.55 + 0.45 * sin(t * 3.2 + h1 * 60.0));
		vec2 g2 = q * 4.0 + 11.0;
		vec2 id2 = floor(g2);
		float h2 = hash21(id2);
		vec2 f2 = fract(g2) - 0.5 - (vec2(hash21(id2 + 1.3), hash21(id2 + 5.1)) - 0.5) * 0.5;
		float cross = max(smoothstep(0.035, 0.0, abs(f2.x)) * smoothstep(0.22, 0.0, abs(f2.y)),
				smoothstep(0.035, 0.0, abs(f2.y)) * smoothstep(0.22, 0.0, abs(f2.x)));
		float s2 = step(0.86, h2) * (cross + smoothstep(0.09, 0.0, length(f2))) * (0.6 + 0.4 * sin(t * 2.1 + h2 * 30.0));
		emis += vec3(1.0) * (s1 + s2) * 0.9;
		return col;
	} else if (pattern == 7) {
		float hue = q.y * 0.3 + q.x * 0.12 + t * 0.07;
		vec3 c = hsv2rgb(vec3(fract(hue), 0.58, 1.0));
		return mix(c, base, 0.12);
	} else if (pattern == 8) {
		float n = fbm(q * 1.8 + vec2(t * 0.03, t * 0.02));
		float v = sin((q.x + q.y * 0.6) * 4.0 + n * 7.0);
		float vein = 1.0 - smoothstep(0.0, 0.22, abs(v));
		float v2 = sin((q.x * 0.4 - q.y) * 7.0 + n * 9.0);
		float vein2 = (1.0 - smoothstep(0.0, 0.12, abs(v2))) * 0.5;
		vec3 col = mix(base, mix(base, sec, 0.35), n);
		return mix(col, sec, clamp(vein + vein2, 0.0, 1.0) * 0.85);
	} else if (pattern == 9) {
		vec2 g = rot2(0.5 + 0.08 * sin(t * 0.8)) * q * 2.4;
		float s = sin(g.x * 3.14159) * sin(g.y * 3.14159);
		return mix(base, sec, fill_aa(-s));
	} else if (pattern == 10) {
		vec2 g = q * 2.2 + vec2(0.0, t * 0.12);
		float row = floor(g.y);
		g.x += mod(row, 2.0) * 0.5;
		vec2 id = floor(g);
		vec2 f = fract(g) - 0.5;
		float h = hash21(id);
		float beat = 1.0 + 0.12 * max(0.0, sin(t * 4.0 + h * 6.28));
		vec2 hp = vec2(f.x, -f.y) * 3.4 / beat + vec2(0.0, 0.5);
		float d = sd_heart(hp) / 3.4;
		return mix(base, sec, fill_aa(d));
	} else if (pattern == 11) {
		float n = fbm(q * 1.5 + vec2(0.0, -t * 0.22));
		float n2 = fbm(q * 3.0 + vec2(t * 0.13, -t * 0.3) + n * 1.5);
		float v = n * 0.55 + n2 * 0.55;
		float hot = smoothstep(0.48, 0.78, v);
		vec3 col = mix(base * 0.85, sec, hot);
		emis += sec * smoothstep(0.62, 0.9, v) * 0.55 + vec3(1.0, 0.9, 0.5) * smoothstep(0.82, 0.98, v) * 0.35;
		return col;
	} else {
		float n = fbm(q * 2.0 + t * 0.04);
		vec3 col = mix(base, sec, smoothstep(0.3, 0.8, n) * 0.6);
		vec2 g = q * 11.0;
		vec2 id = floor(g);
		float h = hash21(id);
		col *= 0.88 + 0.24 * hash21(floor(q * 26.0));
		vec2 f = fract(g) - 0.5 - (vec2(hash21(id + 2.7), hash21(id + 8.3)) - 0.5) * 0.5;
		float tw = pow(max(0.0, sin(t * 3.6 + h * 80.0)), 10.0);
		float star = max(smoothstep(0.05, 0.0, abs(f.x)) * smoothstep(0.32, 0.0, abs(f.y)),
				smoothstep(0.05, 0.0, abs(f.y)) * smoothstep(0.32, 0.0, abs(f.x)));
		float s = step(0.55, h) * (star + smoothstep(0.12, 0.0, length(f))) * tw;
		emis += mix(vec3(1.0), sec, 0.25) * s * 1.1;
		return col;
	}
}

void fragment() {
	if (UV.x > 1.5) {
		vec4 tc = texture(TEXTURE, UV - vec2(2.0, 0.0));
		COLOR = vec4(vcol.rgb * tc.rgb, vcol.a * tc.a * alpha_mul * (1.0 - 0.3 * ghost));
	} else {
	vec2 p = UV * 2.0 - 1.0;
	float r2 = clamp(dot(p, p), 0.0, 1.0);
	float r = sqrt(r2);
	float t = TIME + time_offset;

	vec3 emis = vec3(0.0);
	vec3 alb = skin_albedo(p, t, emis);
	if (fever > 0.0) {
		vec3 gold = mix(vec3(1.0, 0.86, 0.32), vec3(1.0, 0.62, 0.12), smoothstep(-1.0, 1.0, p.y + 0.3 * p.x));
		alb = mix(alb, gold * mix(vec3(1.0), alb * 0.5 + 0.6, 0.25), fever * 0.82);
	}

	// pseudo-3D sphere
	float z = sqrt(1.0 - r2);
	vec3 n = normalize(vec3(p.x, p.y, z * 0.95 + 0.05));
	vec3 L = normalize(vec3(-0.5, -0.72, 0.78));
	float ndl = dot(n, L);
	float wrap = clamp(ndl * 0.62 + 0.42, 0.0, 1.0);
	vec3 shadow_col = alb * mix(vec3(0.52, 0.46, 0.72), alb, 0.35);
	vec3 col = mix(shadow_col, alb * 1.04, smoothstep(0.0, 1.0, wrap));

	// translucent jelly core (subsurface) + inner glow where light exits at the bottom
	float core = pow(1.0 - r2, 1.5);
	col += mix(alb, vec3(1.0), 0.25) * core * translucency * 0.32;
	vec2 pd = p / max(r, 1e-3);
	float exitl = smoothstep(0.45, 0.95, r) * smoothstep(-0.1, 0.9, dot(pd, normalize(vec2(0.45, 1.0))));
	col += mix(alb * 1.2, vec3(1.0), 0.3) * exitl * (0.12 + 0.3 * translucency);

	// deeper colour at the silhouette for volume, then a thin rim light
	float rim = smoothstep(0.7, 1.0, r);
	col = mix(col, col * vec3(0.8, 0.74, 0.88), rim * 0.45);
	float rim_light = smoothstep(0.86, 0.99, r) * clamp(dot(pd, normalize(vec2(0.7, 0.7))) * 0.8 + 0.2, 0.0, 1.0);
	col += mix(alb, vec3(1.0), 0.6) * rim_light * 0.22;

	// big soft gloss crescent (top-left), phong hot spot and a tiny sparkle
	vec2 hp = rot2(-0.62) * (p - vec2(-0.34, -0.47));
	float e1 = length(hp / vec2(0.44, 0.22));
	float hl = 1.0 - smoothstep(0.45, 1.0, e1);
	float e2 = length((hp - vec2(0.0, 0.12)) / vec2(0.4, 0.2));
	hl *= mix(0.35, 1.0, smoothstep(0.55, 1.1, e2));
	float ph = pow(clamp(dot(reflect(-L, n), vec3(0.0, 0.0, 1.0)), 0.0, 1.0), 22.0);
	float spark = 1.0 - smoothstep(0.035, 0.075, length((p - vec2(-0.66, -0.06)) * vec2(1.0, 0.8)));
	float spark2 = 1.0 - smoothstep(0.02, 0.05, length(p - vec2(-0.12, -0.72)));
	col += vec3(1.0) * (hl * 0.68 + ph * 0.25 + spark * 0.85 + spark2 * 0.5) * gloss;

	col += emis;
	if (fever > 0.0) {
		float band = pow(max(0.0, sin((p.x * 0.9 + p.y) * 2.6 - t * 4.2)), 14.0);
		float band2 = pow(max(0.0, sin((p.x * 0.9 + p.y) * 2.6 - t * 4.2 + 0.7)), 30.0);
		col += vec3(1.0, 0.97, 0.8) * (band * 0.45 + band2 * 0.3) * fever * (1.0 - r2 * 0.6);
		col += vec3(1.0, 0.95, 0.75) * hl * 0.25 * fever;
	}
	if (charge > 0.0) {
		float pulse = 0.82 + 0.18 * sin(t * (7.0 + 16.0 * charge));
		float size = mix(0.12, 0.55, charge);
		float core_g = exp(-r2 / (size * size)) * pulse;
		col = mix(col, core_color.rgb + vec3(0.25), clamp(core_g * charge * 0.9, 0.0, 1.0));
		col += core_color.rgb * exp(-r2 / (size * size * 0.25)) * charge * 0.6;
	}
	col = mix(col, col + vec3(0.18, 0.4, 0.36) * (0.4 + 0.6 * rim), shield * 0.5);
	col = mix(col, vec3(1.0), flash);
	float a = 1.0 - translucency * 0.18 * core;
	if (ghost > 0.0) {
		// spirit tint, drifting interference bands and a bright fresnel rim; the core turns see-through
		float lum = dot(col, vec3(0.299, 0.587, 0.114));
		col = mix(col, mix(vec3(lum), vec3(0.8, 0.88, 1.0), 0.6) * 1.12, ghost * 0.55);
		float sh = sin(p.y * 9.0 - t * 6.5 + sin(p.x * 3.1 + t * 1.7) * 1.4);
		float shimmer = smoothstep(0.55, 1.0, sh);
		float fres = smoothstep(0.5, 1.0, r);
		col += vec3(0.72, 0.88, 1.0) * (shimmer * 0.22 + fres * 0.4) * ghost;
		a *= mix(1.0, 0.34 + 0.42 * fres + 0.16 * shimmer, ghost);
	}
	COLOR = vec4(col, a * alpha_mul * vcol.a);
	}
}
