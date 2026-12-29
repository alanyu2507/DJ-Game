// Feedback: the last picture, a little larger, turned and darker, under the new one.
shader_type canvas_item;
render_mode blend_disabled, unshaded;

uniform sampler2D fresh : filter_linear, repeat_disable;
uniform sampler2D before : filter_linear, repeat_disable;
uniform float keep = 0.9;
uniform float zoom = 0.01;
uniform float turn = 0.0;
uniform float rise = 0.0; // how far the trails climb
uniform float aspect = 1.7778;
uniform float seconds = 0.0;
uniform bool copy_only = false;

void fragment() {
	vec4 color;
	if (copy_only) {
		color = texture(before, UV);
	} else {
		vec2 p = (UV - 0.5) * vec2(aspect, 1.0);
		float c = cos(turn);
		float s = sin(turn);
		p = mat2(vec2(c, s), vec2(-s, c)) * p * (1.0 - zoom);
		p.y += rise;
		p += 0.0012 * vec2(sin(p.y * 9.0 + seconds), cos(p.x * 8.0 - seconds * 0.8));
		vec3 old = texture(before, p / vec2(aspect, 1.0) + 0.5).rgb * keep;
		// The trail cools as it fades
		old *= mix(vec3(0.94, 0.965, 1.0), vec3(1.0), keep);
		color = vec4(min(max(old, texture(fresh, UV).rgb), vec3(6.0)), 1.0);
		color.rgb = max(color.rgb - 0.0004, 0.0);
	}
	COLOR = color;
}
