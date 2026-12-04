shader_type canvas_item;
// Slow-motion grade: partially desaturates and cools whatever is behind it (only visible during slow-mo).

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float amount = 0.0;
uniform vec4 tint : source_color = vec4(0.72, 0.62, 1.0, 1.0);

void fragment() {
	vec3 c = texture(screen_tex, SCREEN_UV).rgb;
	float l = dot(c, vec3(0.299, 0.587, 0.114));
	vec3 g = mix(c, vec3(l) * tint.rgb * 1.1, 0.55 * amount);
	COLOR = vec4(g, 1.0);
}
