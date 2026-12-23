// The threads of the cloth: hair-thin ribbons that keep their width in pixels.
// UV holds u and v, UV2.x the side of the ribbon, UV2.y 0 for threads along u and 1 across.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, depth_test_disabled, shadows_disabled, fog_disabled, cull_disabled;

#include "motion.gdshaderinc"
#include "../../stage/light_rig.gdshaderinc"

uniform float brightness = 1.0;
uniform float drop = 0.0;
uniform float whole = 1.0; // how much of the thread cloth is there at all
uniform vec3 white : source_color = vec3(0.90, 0.94, 1.0);
uniform vec3 blue : source_color = vec3(0.50, 0.72, 1.0);
uniform vec3 violet : source_color = vec3(0.50, 0.36, 1.0);
uniform vec3 gold : source_color = vec3(1.0, 0.72, 0.36);

varying vec3 tint;
varying float side;
varying float half_width;

void vertex() {
	float u = UV.x;
	float v = UV.y;
	float along = UV2.y;
	vec2 next_ = along < 0.5 ? vec2(u + 0.004, v) : vec2(u, v + 0.012);
	float light;
	float unused;
	vec3 p = shaken(cloth(u, v), light);
	vec3 n = shaken(cloth(next_.x, next_.y), unused);
	vec4 view = VIEW_MATRIX * vec4(p, 1.0);
	vec4 a = PROJECTION_MATRIX * view;
	vec4 b = PROJECTION_MATRIX * (VIEW_MATRIX * vec4(n, 1.0));
	vec2 way = (b.xy / max(b.w, 0.05) - a.xy / max(a.w, 0.05)) * VIEWPORT_SIZE;
	way = way / max(length(way), 1e-4);
	float pixels = VIEWPORT_SIZE.y / 1080.0;
	float distance_ = max(-view.z, 0.05);
	float width = clamp(5.5 / distance_, 0.5, 1.6) * pixels;
	half_width = max(width, 1.0) * 0.5 + 0.7;
	side = UV2.x * half_width;
	a.xy += vec2(-way.y, way.x) * side * 2.0 / VIEWPORT_SIZE * a.w;
	POSITION = a;

	vec4 h = heard(p.x);
	float loose = dusty(u, v, 0.30);
	// A wave of light runs along the cloth with the chords.
	float run = pow(0.5 + 0.5 * sin(u * 16.0 + v * 2.5 - beat * PI * 0.5), 6.0);
	float level = 0.16 + 0.20 * h.x + h.z * (0.22 + 0.75 * run) + light * 0.9;
	float edge = smoothstep(0.0, 0.06, u) * smoothstep(1.0, 0.92, u);
	edge *= mix(1.0, smoothstep(0.0, 0.02, abs(u - 0.5)), forms.z); // no thread from floor to ceiling
	edge *= mix(1.0, smoothstep(0.03, 0.10, min(fract((v * 0.5 + 0.5) * 3.0), 1.0 - fract((v * 0.5 + 0.5) * 3.0))), forms.w);
	float mist = exp(-max(distance_ - 6.0, 0.0) * 0.10);
	float near = smoothstep(0.6, 2.4, distance_);
	tint = mix(white, blue, 0.55 * h.z * run);
	tint = mix(tint, mix(violet, blue, 0.5 + 0.5 * sin(v * 6.0 + u * 5.0 + clock * 0.4)) * 1.5, clamp(drop * 0.8, 0.0, 0.75));
	tint = mix(tint, gold * 1.3, clamp(light - 0.7, 0.0, 0.7));
	tint = tint * level * 0.28 + rig_in(p) * (0.9 + 0.5 * tint) * (0.26 + 0.35 * h.z + 0.08 * light);
	tint *= brightness * whole * edge * mist * near * (1.0 - loose) * min(width, 1.0) * (along < 0.5 ? 0.8 : 1.0);
	if (whole * (1.0 - loose) < 0.004) {
		POSITION = vec4(2.0, 2.0, 2.0, 1.0);
	}
}

void fragment() {
	ALBEDO = tint * smoothstep(half_width, half_width - 1.3, abs(side));
	ALPHA = 1.0;
}
