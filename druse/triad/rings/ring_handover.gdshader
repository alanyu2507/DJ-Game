// Shows whose turn it is, on a sheet behind the circles. The half of the picture that rests is in
// shade, with a bright curtain at its edge. Before a change four arcs close around each circle that
// comes next, one per beat, and as it starts light runs out from it.
shader_type spatial;
render_mode unshaded, blend_premul_alpha, cull_disabled, depth_draw_never, depth_test_disabled, shadows_disabled;

uniform vec2 shade = vec2(0.0); // left and right half, 0 to 1
uniform float shown = 0.0;
uniform float clock = 0.0;
uniform vec2 coming = vec2(0.0); // how clearly the arcs of each circle show
uniform float count = 0.0; // how many arcs are closed, 0 to 4
uniform vec2 started = vec2(9.0); // seconds since each circle's turn began
uniform float spin = 0.0; // the next stretch is played by turning alone
uniform float middle = 1.0; // of the circles, left and right
uniform vec3 color : source_color = vec3(1.0);
uniform vec3 spin_color : source_color = vec3(1.0);

varying vec2 p;

void vertex() {
	p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xy;
}

float fill(float d, float pixel) {
	return smoothstep(pixel * 0.7, -pixel * 0.7, d);
}

void fragment() {
	float pixel = max(length(fwidth(p)) * 0.7, 1e-5);
	vec3 light = mix(color, spin_color, spin);
	vec3 glow = vec3(0.0);
	// The shade ends in a curtain that hangs in the middle, and moves with the change
	float edge = (shade.x - shade.y) * 0.16 + 0.012 * sin(p.y * 5.0 + clock);
	float dark = mix(shade.x, shade.y, smoothstep(-0.05, 0.05, p.x - edge));
	float apart = abs(shade.x - shade.y);
	float curtain = abs(p.x - edge);
	glow += light * (exp(-curtain * 260.0) * 0.55 + exp(-curtain * 26.0) * 0.10) * apart * (0.7 + 0.3 * sin(p.y * 40.0 - clock * 6.0));

	for (int i = 0; i < 2; i++) {
		vec2 q = p - vec2(i == 0 ? -middle : middle, 0.0);
		float r = length(q);
		if (coming[i] > 0.01 && r < 0.75) {
			float turn = mod(atan(q.x, q.y), TAU) / TAU * 4.0; // clockwise from the top
			float place = fract(turn);
			float gap = min(place, 1.0 - place) / 4.0 * TAU * r;
			float d = max(abs(r - 0.52) - 0.016, 0.022 - gap);
			float closed = clamp(count - floor(turn), 0.0, 1.0);
			float full = step(place, closed);
			glow += color * fill(d, pixel) * mix(0.22, 1.5, full) * coming[i];
			glow += color * exp(-max(d, 0.0) * 34.0) * 0.30 * full * coming[i];
			// Comets chase around it when it is only turned
			if (spin > 0.5) {
				float around = fract(turn * 1.5 - clock * 1.1);
				around *= smoothstep(1.0, 0.97, around);
				glow += light * fill(abs(r - 0.60) - 0.020 * around, pixel) * around * around * coming[i] * 1.3;
			}
		}
		float age = started[i];
		if (age < 1.2) {
			float front = r - (0.35 + 2.6 * (1.0 - exp(-age * 2.2)));
			float left = pow(1.0 - age / 1.2, 1.6);
			glow += light * (exp(-abs(front) * 34.0) * 0.45 + exp(front * 5.0) * step(front, 0.0) * 0.07) * left;
		}
	}
	dark *= 0.72;
	ALBEDO = glow * shown;
	ALPHA = dark * shown;
}
