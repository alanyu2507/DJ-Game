// The figures out of focus, at low resolution.
shader_type canvas_item;
render_mode unshaded, blend_disabled;

uniform sampler2D figures : repeat_disable, filter_linear;
uniform float radius = 0.02; // in picture heights
uniform float aspect = 1.778;

const int TAPS = 28;

void fragment() {
	vec4 sum = vec4(0.0);
	float total = 0.0;
	for (int i = 0; i < TAPS; i++) {
		float r = sqrt((float(i) + 0.5) / float(TAPS));
		float a = float(i) * 2.39996323;
		float w = 1.0 - 0.6 * r * r;
		sum += texture(figures, UV + vec2(cos(a) / aspect, sin(a)) * r * radius) * w;
		total += w;
	}
	COLOR = sum / total;
}
