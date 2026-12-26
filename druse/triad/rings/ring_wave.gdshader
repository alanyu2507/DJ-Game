// The wave that leaves a circle when a bar is caught: a thin bright front over the third it came
// from, with fine rays behind it. As play/dial/strike_wave.gdshader.
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;

uniform float angle = 0.0;
uniform float half_angle = 0.99;
uniform float land = 0.372;
uniform float age = 1.0;
uniform float force = 1.0;
uniform vec3 color : source_color = vec3(0.8, 0.95, 0.2);

varying vec2 p;

void vertex() {
	p = VERTEX.xy;
}

float hash(float n) {
	return fract(sin(n * 91.345) * 47453.5453);
}

void fragment() {
	float r = length(p);
	float turn = atan(p.y, p.x);
	float over = abs(mod(turn - angle + PI, TAU) - PI) - half_angle;
	float within = smoothstep(0.30, -0.05, over);
	float gone = 1.0 - pow(clamp(1.0 - age, 0.0, 1.0), 2.6);
	float back = r - (land + 0.62 * force * gone);
	float ring = exp(-abs(back) * mix(85.0, 30.0, age)) + 0.35 * exp(back * 12.0) * step(back, 0.0);
	float cell = floor(turn * 14.0);
	float inside = 1.0 - abs(fract(turn * 14.0) - 0.5) * 2.0;
	float ray = pow(max(inside, 0.0), 3.0) * step(0.45, hash(cell)) * smoothstep(0.0, -0.02, back);
	float fade = pow(clamp(1.0 - age, 0.0, 1.0), 1.6);
	float outside = smoothstep(land - 0.04, land + 0.02, r);
	ALBEDO = mix(color, vec3(1.0), 0.35 * fade) * (ring * 0.34 + ray * 0.22) * within * fade * outside * force;
}
