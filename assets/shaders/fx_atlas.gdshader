shader_type canvas_item;
render_mode blend_disabled, unshaded;
// Procedural FX sprite atlas, rendered ONCE into a 1024x512 SubViewport and read back into an ImageTexture
// (see scripts/fx/atlas_baker.gd). Left half: 8x8 grid of 64 px cells. Right half: 2x2 grid of 256 px rings.
// Sprites are white (shaded with grey for rims / facets) so modulate tints them; alpha is straight.
// Cell ids must match scripts/fx/atlas_baker.gd.


float dot2(vec2 v) {
	return dot(v, v);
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
		return sqrt(dot2(p - vec2(0.25, 0.75))) - sqrt(2.0) / 4.0;
	}
	return sqrt(min(dot2(p - vec2(0.0, 1.0)), dot2(p - 0.5 * max(p.x + p.y, 0.0)))) * sign(p.x - p.y);
}

float sd_seg(vec2 p, vec2 a, vec2 b) {
	vec2 pa = p - a;
	vec2 ba = b - a;
	float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
	return length(pa - ba * h);
}

float sd_box(vec2 p, vec2 b, float r) {
	vec2 d = abs(p) - b + r;
	return length(max(d, vec2(0.0))) + min(max(d.x, d.y), 0.0) - r;
}

float sd_ellipse_approx(vec2 p, vec2 r) {
	float k0 = length(p / r);
	float k1 = length(p / (r * r));
	return k0 * (k0 - 1.0) / max(k1, 0.0001);
}

// fill alpha from a signed distance (negative inside)
float fill(float d, float aa) {
	return 1.0 - smoothstep(-aa, aa, d);
}

// returns vec2(shade, alpha) for small cell `id`, q in [-1, 1]
vec2 cell(int id, vec2 q, float aa) {
	float d = length(q);
	if (id == 0) { // GLOW
		float a = exp(-d * d * 4.6) * (1.0 - smoothstep(0.82, 1.0, d));
		return vec2(1.0, a);
	} else if (id == 1) { // DISC
		return vec2(1.0, fill(d - 0.92, aa));
	} else if (id == 2) { // SOFT disc
		return vec2(1.0, 1.0 - smoothstep(0.3, 0.96, d));
	} else if (id == 3) { // STAR (rim)
		float s = sd_star5(vec2(q.x, -q.y + 0.08), 0.95, 0.47);
		float rim = smoothstep(-0.16, -0.1, s);
		return vec2(mix(1.0, 0.72, rim), fill(s, aa));
	} else if (id == 4) { // SPARKLE (4 point)
		vec2 a = abs(q);
		float f = sqrt(a.x) + sqrt(a.y);
		float core = exp(-d * d * 30.0);
		return vec2(1.0, clamp(1.0 - smoothstep(0.88, 1.0, f) + core, 0.0, 1.0));
	} else if (id == 5) { // HEART (rim)
		float s = sd_heart(vec2(q.x, 0.86 - q.y) * 0.66) / 0.66;
		float rim = smoothstep(-0.17, -0.1, s);
		return vec2(mix(1.0, 0.72, rim), fill(s, aa));
	} else if (id == 6) { // SQUARE (rounded)
		float s = sd_box(q, vec2(0.86), 0.16);
		return vec2(1.0, fill(s, aa));
	} else if (id == 7) { // CAPSULE (sprinkle), darker underside
		float s = sd_seg(q, vec2(-0.66, 0.0), vec2(0.66, 0.0)) - 0.3;
		float sh = mix(1.0, 0.8, smoothstep(-0.05, 0.28, q.y));
		sh = mix(sh, 1.0, (1.0 - smoothstep(0.0, 0.08, abs(q.y + 0.14))) * step(abs(q.x), 0.55));
		return vec2(sh, fill(s, aa));
	} else if (id == 8) { // BUBBLE: thin rim + faint fill + highlight arc
		float rim = 1.0 - smoothstep(0.035, 0.035 + aa * 1.5, abs(d - 0.88));
		float inside = fill(d - 0.9, aa) * 0.13;
		float ang = atan(q.y, q.x);
		float arc = (1.0 - smoothstep(0.05, 0.05 + aa * 1.5, abs(d - 0.66))) * smoothstep(0.35, 0.0, abs(ang + 2.2));
		float dot_hl = fill(length(q - vec2(0.42, 0.42)) - 0.08, aa);
		return vec2(1.0, clamp(max(max(rim, inside), max(arc, dot_hl)), 0.0, 1.0));
	} else if (id == 9) { // LEAF pointing +x, midrib
		float u = clamp((q.x + 0.95) / 1.9, 0.0, 1.0);
		float w = 0.36 * sin(PI * pow(u, 0.8));
		float s = abs(q.y) - w;
		s = max(s, abs(q.x) - 0.95);
		float rib = 1.0 - smoothstep(0.02, 0.02 + aa, abs(q.y)) ;
		float rim = smoothstep(-0.07, -0.02, s);
		float sh = mix(1.0, 0.82, max(rim, rib * step(u, 0.92)));
		sh *= mix(1.0, 0.9, step(0.0, q.y));
		return vec2(sh, fill(s, aa));
	} else if (id == 10) { // FISH pointing +x
		float body = sd_ellipse_approx(q - vec2(0.12, 0.0), vec2(0.62, 0.3));
		vec2 t = q - vec2(-0.5, 0.0);
		float tail = max(abs(t.y) - (-t.x) * 0.95 - 0.02, max(t.x - 0.05, -t.x - 0.42));
		tail = max(tail, -(abs(t.y) - (-t.x - 0.3) * 0.7));
		float s = min(body, tail);
		float fin = max(sd_ellipse_approx(q - vec2(0.05, -0.3), vec2(0.22, 0.12)), q.y + 0.22);
		s = min(s, fin);
		float sh = mix(0.78, 1.0, smoothstep(-0.25, 0.2, q.y));
		float eye = fill(length(q - vec2(0.5, -0.05)) - 0.06, aa);
		sh = mix(sh, 0.2, eye);
		float gill = 1.0 - smoothstep(0.015, 0.015 + aa, abs(length(q - vec2(0.55, 0.0)) - 0.25));
		sh = mix(sh, 0.8, gill * step(q.x, 0.4) * step(abs(q.y), 0.22));
		return vec2(sh, fill(s, aa));
	} else if (id == 11) { // BIRD (gull, wings up)
		float ax = abs(q.x);
		float yc = -0.34 * sin(PI * clamp(ax / 0.95, 0.0, 1.0)) + 0.08;
		float th = 0.11 * (1.0 - ax / 0.95) + 0.025;
		float s = max(abs(q.y - yc) - th, ax - 0.95);
		float bodyd = sd_ellipse_approx(q - vec2(0.0, 0.1), vec2(0.1, 0.16));
		s = min(s, bodyd);
		return vec2(1.0, fill(s, aa));
	} else if (id == 12) { // BUTTERFLY
		vec2 p = vec2(abs(q.x), q.y);
		vec2 u1 = p - vec2(0.42, -0.25);
		u1 = vec2(u1.x * 0.94 + u1.y * 0.34, -u1.x * 0.34 + u1.y * 0.94);
		float w1 = sd_ellipse_approx(u1, vec2(0.42, 0.34));
		float w2 = sd_ellipse_approx(p - vec2(0.3, 0.33), vec2(0.27, 0.25));
		float wing = min(w1, w2);
		float body = sd_ellipse_approx(q, vec2(0.07, 0.42));
		float s = min(wing, body);
		float sh = mix(1.0, 0.7, smoothstep(-0.12, -0.02, wing));
		sh = mix(sh, 0.85, fill(length(p - vec2(0.48, -0.3)) - 0.1, aa));
		sh = mix(sh, 0.25, fill(body, aa));
		return vec2(sh, fill(s, aa));
	} else if (id == 13) { // SHARD crystal pointing up, two facets
		float hw = (q.y < -0.35) ? 0.32 * clamp((q.y + 0.95) / 0.6, 0.0, 1.0) : 0.32 - 0.06 * (q.y + 0.35);
		float s = max(abs(q.x) - hw, max(-q.y - 0.95, q.y - 0.9));
		float sh = (q.x < 0.0) ? 0.66 : 1.0;
		sh = mix(sh, 1.0, 1.0 - smoothstep(0.0, 0.05, abs(q.x)));
		sh = mix(sh, 0.85, step(q.y, -0.35) * step(0.0, q.x) * 0.5);
		return vec2(sh, fill(s, aa));
	} else if (id == 14) { // CLOUD puff
		float s = length(q - vec2(-0.45, 0.12)) - 0.36;
		s = min(s, length(q - vec2(0.02, -0.12)) - 0.48);
		s = min(s, length(q - vec2(0.48, 0.1)) - 0.38);
		s = min(s, sd_box(q - vec2(0.0, 0.25), vec2(0.62, 0.22), 0.2));
		float sh = mix(1.0, 0.84, smoothstep(0.0, 0.45, q.y));
		return vec2(sh, fill(s, aa * 2.5));
	} else if (id == 15) { // SNOWFLAKE
		float ang = atan(q.y, q.x);
		float sec = mod(ang + PI / 6.0, PI / 3.0) - PI / 6.0;
		vec2 p = vec2(cos(sec), sin(sec)) * d;
		float s = sd_seg(p, vec2(0.0), vec2(0.86, 0.0));
		s = min(s, sd_seg(vec2(p.x, abs(p.y)), vec2(0.48, 0.0), vec2(0.7, 0.2)));
		s = min(s, sd_seg(vec2(p.x, abs(p.y)), vec2(0.25, 0.0), vec2(0.38, 0.13)));
		return vec2(1.0, max(fill(s - 0.065, aa), fill(d - 0.16, aa)));
	} else if (id == 16) { // STREAK (horizontal, fades both ends)
		float ay = exp(-q.y * q.y / 0.03);
		float core = exp(-q.y * q.y / 0.004);
		float ax = 1.0 - smoothstep(0.35, 1.0, abs(q.x));
		return vec2(1.0, clamp((ay * 0.6 + core) * ax, 0.0, 1.0));
	} else if (id == 17) { // TAIL (comet: head at +x)
		float u = (q.x + 1.0) * 0.5;
		float wdt = 0.004 + 0.06 * (1.0 - u) * u;
		float a = pow(u, 1.6) * exp(-q.y * q.y / wdt) * (1.0 - smoothstep(0.82, 0.98, u));
		a += exp(-dot2(q - vec2(0.78, 0.0)) * 60.0);
		return vec2(1.0, clamp(a, 0.0, 1.0));
	} else if (id == 18) { // SOFT RING
		float a = exp(-pow((d - 0.68) / 0.14, 2.0)) * (1.0 - smoothstep(0.9, 1.0, d));
		return vec2(1.0, a);
	} else if (id == 19) { // CHUNK (debris, rim)
		float ang = atan(q.y, q.x);
		float r = 0.72 + 0.12 * sin(ang * 3.0 + 1.0) + 0.07 * sin(ang * 5.0 + 2.0);
		float s = (d - r) * 0.9;
		float rim = smoothstep(-0.16, -0.08, s);
		float sh = mix(mix(1.0, 0.82, step(0.0, q.x + q.y)), 0.68, rim);
		return vec2(sh, fill(s, aa));
	} else if (id == 20) { // DIAMOND glint (facets)
		float s = (abs(q.x) * 1.4 + abs(q.y) - 0.92) * 0.7;
		float sh = (q.x * q.y > 0.0) ? 1.0 : 0.8;
		return vec2(sh, fill(s, aa));
	} else if (id == 21) { // SMOKE puff (lumpy, soft)
		float ang = atan(q.y, q.x);
		float r = 0.62 + 0.09 * sin(ang * 4.0 + 0.5) + 0.06 * sin(ang * 7.0 + 2.0);
		float a = 1.0 - smoothstep(r * 0.35, r * 1.15, d);
		return vec2(1.0, a * 0.85);
	} else if (id == 22) { // WEDGE (speed line: thick at +x, sharp at -x)
		float u = (q.x + 1.0) * 0.5;
		float hw = 0.3 * u;
		float s = max(abs(q.y) - hw, abs(q.x) - 0.96);
		return vec2(1.0, fill(s, aa) * smoothstep(0.0, 0.5, u));
	} else if (id == 23) { // DROP (teardrop pointing up)
		float s = length(q - vec2(0.0, 0.28)) - 0.6;
		float cone = max(abs(q.x) - (q.y + 0.95) * 0.52, max(-q.y - 0.95, q.y - 0.28));
		s = min(s, cone);
		float sh = mix(1.0, 0.84, smoothstep(0.0, 0.85, length(q - vec2(-0.2, 0.1))));
		return vec2(sh, fill(s, aa));
	} else if (id == 24) { // COIN: embossed disc, rim, inner ring, diagonal shine
		float s = d - 0.9;
		float sh = mix(1.0, 0.7, smoothstep(-0.2, 0.7, q.x * 0.5 + q.y * 0.8));
		float rim = smoothstep(-0.17, -0.12, s);
		sh = mix(sh, 0.62, rim * 0.8);
		float inner = 1.0 - smoothstep(0.025, 0.025 + aa, abs(d - 0.62));
		sh = mix(sh, 0.58, inner * 0.7);
		float shine = 1.0 - smoothstep(0.05, 0.12, abs(q.x + q.y * 0.55 + 0.18));
		sh = mix(sh, 1.0, shine * (1.0 - rim) * 0.8);
		// tiny star emblem
		float st = sd_star5(vec2(q.x, -q.y + 0.03) * 2.6, 0.95, 0.47) / 2.6;
		sh = mix(sh, 0.66, fill(st, aa) * 0.75);
		return vec2(sh, fill(s, aa));
	} else if (id == 25) { // FLARE: hot core + 4 long rays + 4 short diagonal rays (soft, for glints)
		vec2 a = abs(q);
		float core = exp(-d * d * 18.0);
		float r1 = exp(-a.y * 40.0) * (1.0 - smoothstep(0.0, 1.0, a.x)) + exp(-a.x * 40.0) * (1.0 - smoothstep(0.0, 1.0, a.y));
		vec2 rq = vec2(q.x + q.y, q.x - q.y) * 0.7071;
		vec2 ra = abs(rq);
		float r2 = exp(-ra.y * 55.0) * (1.0 - smoothstep(0.0, 0.6, ra.x)) + exp(-ra.x * 55.0) * (1.0 - smoothstep(0.0, 0.6, ra.y));
		float a2 = core + r1 * 0.85 + r2 * 0.45 + exp(-d * 5.0) * 0.18;
		return vec2(1.0, clamp(a2, 0.0, 1.0) * (1.0 - smoothstep(0.9, 1.0, d)));
	} else if (id == 26) { // SHIELD: fresnel rim, faint hex lattice, highlight arc
		float inside = fill(d - 0.92, aa);
		float fres = pow(clamp(d / 0.92, 0.0, 1.0), 3.0);
		vec2 h = q * 2.7;
		vec2 r = vec2(1.0, 1.732);
		vec2 ha = mod(h, r) - r * 0.5;
		vec2 hb = mod(h - r * 0.5, r) - r * 0.5;
		vec2 g = dot(ha, ha) < dot(hb, hb) ? ha : hb;
		vec2 ag = abs(g);
		float hx = max(ag.x, ag.x * 0.5 + ag.y * 0.866);
		float hexl = (1.0 - smoothstep(0.025, 0.06, abs(hx - 0.5))) * (0.06 + 0.5 * fres);
		float ang = atan(q.y, q.x);
		float arc = (1.0 - smoothstep(0.04, 0.04 + aa * 1.5, abs(d - 0.7))) * smoothstep(0.5, 0.0, abs(ang + 2.25));
		float rim = 1.0 - smoothstep(0.03, 0.03 + aa * 1.5, abs(d - 0.89));
		float a3 = inside * (0.1 + 0.55 * fres + hexl);
		return vec2(1.0, clamp(max(max(a3, rim), arc), 0.0, 1.0));
	} else if (id == 27) { // RAY: soft beam from the origin (-x, thin) outward (+x, wide), fading out
		float u = (q.x + 1.0) * 0.5;
		float wdt = 0.06 + 0.5 * u;
		float a = exp(-q.y * q.y / (wdt * wdt) * 2.0) * smoothstep(0.0, 0.12, u) * (1.0 - smoothstep(0.45, 1.0, u));
		return vec2(1.0, clamp(a, 0.0, 1.0));
	} else if (id == 28) { // CRESCENT (moon sliver / slash arc)
		float s = max(d - 0.9, -(length(q - vec2(0.38, -0.22)) - 0.78));
		return vec2(1.0, fill(s, aa));
	}
	return vec2(1.0, 0.0);
}

void fragment() {
	vec2 px = UV * vec2(1024.0, 512.0);
	vec2 res;
	if (px.x < 512.0) {
		vec2 c = floor(px / 64.0);
		int id = int(c.y) * 8 + int(c.x);
		vec2 q = (fract(px / 64.0) - 0.5) * 2.0;
		q *= 1.08;   // padding so mip levels don't bleed between cells
		res = cell(id, q, 2.0 / 64.0 * 1.08);
		res.y *= 1.0 - smoothstep(0.985, 1.05, max(abs(q.x), abs(q.y)));
	} else {
		vec2 c = floor((px - vec2(512.0, 0.0)) / 256.0);
		int k = int(c.y) * 2 + int(c.x);
		vec2 q = (fract((px - vec2(512.0, 0.0)) / 256.0) - 0.5) * 2.0;
		float t = (k == 0) ? 0.05 : ((k == 1) ? 0.10 : ((k == 2) ? 0.18 : 0.32));
		float rc = 0.96 - t * 0.5;
		float aa = 2.0 / 256.0;
		float a = 1.0 - smoothstep(t * 0.5 - aa, t * 0.5 + aa, abs(length(q) - rc));
		res = vec2(1.0, a);
	}
	COLOR = vec4(vec3(res.x), clamp(res.y, 0.0, 1.0));
}
