// Small lights in the water. Plankton always drifts; at a drop every coral spawns, and
// thousands of glowing eggs rise from the reef.
shader_type spatial;
render_mode unshaded, blend_add, shadows_disabled, depth_draw_never, fog_disabled;

#include "../../stage/light_rig.gdshaderinc"

uniform float clock = 0.0;
uniform float since_drop = 1000.0; // beats
uniform float kick = 0.0;
uniform vec3 egg : source_color = vec3(1.0, 0.45, 0.62);
uniform vec3 plankton : source_color = vec3(0.55, 0.95, 1.0);

varying vec3 tint;

float hash(float n) {
	return fract(sin(n * 91.3458) * 47453.5453);
}

void vertex() {
	// INSTANCE_CUSTOM: kind (0 plankton, 1 egg), three random numbers
	vec3 rnd = INSTANCE_CUSTOM.yzw;
	vec3 at = MODEL_MATRIX[3].xyz;
	float size = mix(0.0035, 0.009, rnd.x * rnd.x);
	if (INSTANCE_CUSTOM.x < 0.5) {
		at.y = mod(at.y + clock * (0.015 + 0.03 * rnd.y) + 1.7, 3.4) - 1.7;
		at.x += 0.10 * sin(clock * 0.3 * (0.5 + rnd.z) + rnd.x * 40.0);
		tint = plankton * (0.25 + 0.35 * kick * rnd.z) * (0.5 + 0.5 * sin(clock * (0.6 + rnd.y) + rnd.z * 30.0));
	} else {
		float age = since_drop - rnd.x * 9.0;
		float life = 20.0 + 10.0 * rnd.y;
		float shown = smoothstep(0.0, 0.7, age) * smoothstep(life, life * 0.6, age);
		float push = 1.0 - exp(-max(age, 0.0) * 0.45);
		vec3 away = normalize(vec3(at.xy, 0.25));
		at += away * push * (0.10 + 0.40 * rnd.y);
		at.y += max(age, 0.0) * (0.035 + 0.055 * rnd.z);
		at.x += 0.05 * sin(age * 0.8 + rnd.y * 30.0) * push;
		at.z += 0.25 * push * rnd.z;
		size = mix(0.006, 0.015, rnd.z) * shown;
		tint = mix(egg, vec3(1.0, 0.85, 0.6), rnd.y * 0.7) * shown * 0.9;
	}
	tint += rig_in(at) * (INSTANCE_CUSTOM.x < 0.5 ? 0.9 : 0.5 * step(0.001, size));
	vec3 view = (VIEW_MATRIX * vec4(at, 1.0)).xyz;
	view.xy += VERTEX.xy * size * 2.0;
	POSITION = PROJECTION_MATRIX * vec4(view, 1.0);
}

void fragment() {
	float r = length(UV - 0.5) * 2.0;
	float ball = smoothstep(0.55, 0.45, r) * (0.45 + 0.55 * smoothstep(0.1, 0.5, r)) + 0.35 * exp(-r * r * 6.0) * step(r, 1.0);
	ALBEDO = tint * ball;
}
