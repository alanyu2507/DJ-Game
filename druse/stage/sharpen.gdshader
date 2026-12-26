// Contrast-adaptive sharpening of the finished picture: strongest in soft areas,
// gentle on edges that are already hard, so it adds no halos.
shader_type canvas_item;
render_mode unshaded;

uniform sampler2D screen : hint_screen_texture, repeat_disable, filter_nearest;
uniform float strength : hint_range(0.0, 1.0) = 0.6;

void fragment() {
	vec2 px = SCREEN_PIXEL_SIZE;
	vec3 c = textureLod(screen, SCREEN_UV, 0.0).rgb;
	vec3 n = textureLod(screen, SCREEN_UV - vec2(0.0, px.y), 0.0).rgb;
	vec3 s = textureLod(screen, SCREEN_UV + vec2(0.0, px.y), 0.0).rgb;
	vec3 w = textureLod(screen, SCREEN_UV - vec2(px.x, 0.0), 0.0).rgb;
	vec3 e = textureLod(screen, SCREEN_UV + vec2(px.x, 0.0), 0.0).rgb;
	vec3 low = min(c, min(min(n, s), min(w, e)));
	vec3 high = max(c, max(max(n, s), max(w, e)));
	vec3 room = sqrt(clamp(min(low, 1.0 - high) / max(high, vec3(0.001)), 0.0, 1.0));
	vec3 k = -room * mix(0.125, 0.2, strength);
	COLOR = vec4(clamp((c + (n + s + w + e) * k) / (1.0 + 4.0 * k), 0.0, 1.0), 1.0);
}
