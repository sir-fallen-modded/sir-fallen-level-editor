// CUSTOM BUILD (0.3): a recolour of the game's own art (level editor "My art").
// Used on a recoloured block style's tile layer and on recoloured objects;
// the same sums as Art.recolour_color in le_art.gd. Looks only.
shader_type canvas_item;

uniform float hue_shift = 0.0;      // in turns, -0.5 to 0.5
uniform float saturation = 1.0;     // 0 grey, 1 as is, 2 twice as strong
uniform float brightness = 1.0;     // 0 black, 1 as is, 2 twice as bright
uniform vec4 tint : source_color = vec4(1.0);
uniform float tint_amount = 0.0;    // 0 none, 1 all tint

vec3 rgb2hsv(vec3 c) {
	vec4 K = vec4(0.0, -1.0 / 3.0, 2.0 / 3.0, -1.0);
	vec4 p = mix(vec4(c.bg, K.wz), vec4(c.gb, K.xy), step(c.b, c.g));
	vec4 q = mix(vec4(p.xyw, c.r), vec4(c.r, p.yzx), step(p.x, c.r));
	float d = q.x - min(q.w, q.y);
	float e = 1.0e-10;
	return vec3(abs(q.z + (q.w - q.y) / (6.0 * d + e)), d / (q.x + e), q.x);
}

vec3 hsv2rgb(vec3 c) {
	vec4 K = vec4(1.0, 2.0 / 3.0, 1.0 / 3.0, 3.0);
	vec3 p = abs(fract(c.xxx + K.xyz) * 6.0 - K.www);
	return c.z * mix(K.xxx, clamp(p - K.xxx, 0.0, 1.0), c.y);
}

void fragment() {
	vec4 c = COLOR;
	vec3 hsv = rgb2hsv(c.rgb);
	hsv.x = fract(hsv.x + hue_shift);
	hsv.y = clamp(hsv.y * saturation, 0.0, 1.0);
	hsv.z = clamp(hsv.z * brightness, 0.0, 1.0);
	vec3 rgb = hsv2rgb(hsv);
	rgb = mix(rgb, rgb * tint.rgb, tint_amount);
	COLOR = vec4(rgb, c.a);
}
