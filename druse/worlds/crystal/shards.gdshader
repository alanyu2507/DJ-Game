// Splinters of crystal hanging in the hall. They catch the beams as they turn, stream past
// while a drop builds, and are thrown outwards by strikes and drops.
shader_type spatial;

#include "../../stage/light_rig.gdshaderinc"

uniform float drift = 0.0; // how far they have come, in units
uniform float spin = 0.0;
uniform vec2 thrown = vec2(0.0); // per deck, 0..1
uniform float burst = 0.0;

varying vec3 world;
varying float fade;
varying vec3 own;

void vertex() {
	// INSTANCE_CUSTOM: three random numbers and size
	vec3 rnd = INSTANCE_CUSTOM.xyz;
	own = rnd;
	const float HALL = 8.6;
	vec3 at = MODEL_MATRIX[3].xyz;
	at.z = -7.6 + mod(at.z + 7.6 + drift * (0.6 + 0.8 * rnd.x), HALL);
	fade = smoothstep(-7.6, -6.4, at.z) * smoothstep(1.0, 0.3, at.z);
	float push = at.x < 0.0 ? thrown.x : thrown.y;
	vec2 out_ = normalize(at.xy + vec2(0.001));
	at.xy += out_ * (0.35 * push + 0.8 * burst) * (0.4 + rnd.y);
	at.y += 0.05 * sin(spin * 0.6 + rnd.z * 30.0);
	// Nothing drifts in front of the dial.
	float from_middle = length(at.xy);
	at.xy *= mix(1.0, max(1.30 / max(from_middle, 0.01), 1.0), smoothstep(-1.2, -0.3, at.z));
	float a = spin * (0.4 + rnd.z) + rnd.x * 40.0;
	float b = spin * (0.3 + 0.7 * rnd.y) + rnd.y * 40.0;
	mat3 turn = mat3(vec3(cos(a), 0.0, -sin(a)), vec3(0.0, 1.0, 0.0), vec3(sin(a), 0.0, cos(a)))
		* mat3(vec3(cos(b), sin(b), 0.0), vec3(-sin(b), cos(b), 0.0), vec3(0.0, 0.0, 1.0));
	world = at + turn * VERTEX * INSTANCE_CUSTOM.w * smoothstep(0.0, 0.2, fade);
	VERTEX = (VIEW_MATRIX * vec4(world, 1.0)).xyz;
	NORMAL = (VIEW_MATRIX * vec4(turn * NORMAL, 0.0)).xyz;
	POSITION = PROJECTION_MATRIX * vec4(VERTEX, 1.0);
}

void fragment() {
	vec3 ray = world - CAMERA_POSITION_WORLD;
	float far = length(ray);
	vec3 violet = mix(vec3(0.30, 0.22, 0.62), vec3(0.66, 0.50, 0.86), own.y);
	float edge = pow(1.0 - abs(dot(NORMAL, VIEW)), 3.0);
	ALBEDO = violet * 0.45;
	ROUGHNESS = 0.16;
	SPECULAR = 0.9;
	METALLIC = 0.35;
	BACKLIGHT = violet * 0.5;
	vec2 spot_ = rig_spot(SCREEN_UV, VIEWPORT_SIZE);
	vec3 wash = rig_wash(spot_);
	EMISSION = violet * wash * (0.25 + 0.5 * abs(NORMAL.z)) + violet * (0.02 + 0.10 * edge) + 1.0 - exp(-rig_air(CAMERA_POSITION_WORLD, ray / far, far, 2.0 / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y)));
}

// Light bends through thin splinters, so they also glow with a lamp behind them.
void light() {
	float nl = dot(NORMAL, LIGHT);
	float through = pow(max(dot(-LIGHT, VIEW), 0.0), 4.0);
	vec3 h = normalize(LIGHT + VIEW);
	float glint = pow(max(dot(NORMAL, h), 0.0), 60.0);
	DIFFUSE_LIGHT += (abs(nl) * 0.7 + through * 1.5) * ATTENUATION * LIGHT_COLOR / PI;
	SPECULAR_LIGHT += glint * 5.0 * step(0.0, nl) * ATTENUATION * LIGHT_COLOR / PI;
}
