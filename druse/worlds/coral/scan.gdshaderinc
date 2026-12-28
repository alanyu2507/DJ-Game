// The scanner looks at the reef in several ways ("looks") at once. A line sweeps down the
// screen and leaves a new look behind it, and two windows show the next one.
// 0 living color, 1 bleached and stippled, 2 X-ray lines, 3 heat

uniform float scan = 1.0; // where the line is, 0 top .. 1 bottom
uniform int look_new = 0; // above the line
uniform int look_old = 0; // below it
uniform vec4 windows[2]; // from xy, to xy in SCREEN_UV
uniform int window_look = 2;

int look_at(vec2 uv) {
	for (int i = 0; i < 2; i++) {
		if (all(greaterThan(uv, windows[i].xy)) && all(lessThan(uv, windows[i].zw))) {
			return window_look;
		}
	}
	return uv.y < scan ? look_new : look_old;
}

float scan_line(vec2 uv, float height) {
	float behind = scan - uv.y;
	return exp(-abs(behind) * height * 0.35) + 0.25 * exp(-max(behind, 0.0) * 26.0) * step(0.0, behind);
}

float dots(vec2 p) {
	return fract(sin(dot(floor(p), vec2(127.1, 311.7))) * 43758.5453);
}
