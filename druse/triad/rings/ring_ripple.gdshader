// The world around a circle bends as a hit's shock runs through it. Drawn before everything else
// that is see-through, so only the solid world moves.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, depth_test_disabled, shadows_disabled;

uniform sampler2D screen : hint_screen_texture, repeat_disable, filter_linear_mipmap;
uniform float land = 0.372;
uniform float age = 1.0; // 0 to 1
uniform float force = 1.0;

varying vec2 p;

void vertex() {
	p = VERTEX.xy;
}

void fragment() {
	float r = length(p);
	float gone = 1.0 - pow(clamp(1.0 - age, 0.0, 1.0), 2.2);
	float off = (r - (0.28 + 0.52 * gone)) / mix(0.06, 0.13, age);
	float band = exp(-off * off);
	if (band < 0.02) {
		discard;
	}
	vec2 out_ = p / max(r, 1e-3);
	vec2 aspect = vec2(VIEWPORT_SIZE.y / VIEWPORT_SIZE.x, -1.0);
	float push = -off * band * 0.036 * force * (1.0 - age);
	vec3 seen;
	for (int i = 0; i < 3; i++) { // colors part ways a little
		seen[i] = textureLod(screen, SCREEN_UV + out_ * aspect * push * (0.85 + 0.15 * float(i)), 0.0)[i];
	}
	ALBEDO = seen;
	ALPHA = smoothstep(0.02, 0.25, band);
}
