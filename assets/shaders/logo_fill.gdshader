shader_type canvas_item;
// Vertical candy gradient for logo glyphs + a moving glossy shine band. Gradient runs over local y in
// [y_top, y_bottom] (logo-local pixels, glyph draw transforms included).

uniform vec4 top_color : source_color = vec4(1.0, 0.93, 0.97, 1.0);
uniform vec4 mid_color : source_color = vec4(1.0, 0.55, 0.78, 1.0);
uniform vec4 bottom_color : source_color = vec4(0.93, 0.25, 0.55, 1.0);
uniform float y_top = 0.0;
uniform float y_bottom = 100.0;
uniform float shine = 0.0;      // -0.5..1.5 sweep position

varying vec2 lp;

void vertex() {
	lp = VERTEX;
}

void fragment() {
	float a = texture(TEXTURE, UV).a * COLOR.a;
	float t = clamp((lp.y - y_top) / max(y_bottom - y_top, 1.0), 0.0, 1.0);
	vec3 c = t < 0.45 ? mix(top_color.rgb, mid_color.rgb, smoothstep(0.0, 0.45, t)) : mix(mid_color.rgb, bottom_color.rgb, smoothstep(0.45, 1.0, t));
	// glossy upper highlight
	c = mix(c, vec3(1.0), (1.0 - smoothstep(0.18, 0.34, t)) * 0.35);
	// diagonal shine sweep
	float s = (lp.x * 0.0016 - t * 0.35) - shine;
	c = mix(c, vec3(1.0), (1.0 - smoothstep(0.0, 0.05, abs(s))) * 0.55);
	COLOR = vec4(c, a);
}
