// The wave that leaves the rim when a strike bar breaks: a thin bright front over the part
// of the rim the bar covered, with fine rays behind it.
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;

uniform float side = 1.0;
uniform vec2 open = vec2(0.0);
uniform float age = 1.0;
uniform float force = 1.0;
uniform vec3 color : source_color = vec3(0.8, 0.95, 0.2);

const float RIM_FROM = 0.6108652;
const float RIM_SPAN = 1.9198622;

varying vec2 p;

void vertex() {
	p = VERTEX.xy;
}

float hash(float n) {
	return fract(sin(n * 91.345) * 47453.5453);
}

void fragment() {
	float r = length(p);
	float angle = atan(p.x * side, -p.y);
	float from = RIM_FROM + RIM_SPAN * open.x;
	float to = RIM_FROM + RIM_SPAN * open.y;
	float within = smoothstep(0.10, -0.03, max(from - angle, angle - to));
	float gone = 1.0 - pow(clamp(1.0 - age, 0.0, 1.0), 2.6);
	float front = 0.90 + 0.62 * force * gone;
	float back = r - front;
	float ring = exp(-abs(back) * mix(75.0, 26.0, age)) + 0.35 * exp(back * 9.0) * step(back, 0.0);
	float cell = floor(angle * 46.0);
	float inside = 1.0 - abs(fract(angle * 46.0) - 0.5) * 2.0;
	float ray = pow(max(inside, 0.0), 3.0) * step(0.45, hash(cell)) * smoothstep(0.0, -0.02, back) * smoothstep(0.92, 1.0, r);
	float fade = pow(clamp(1.0 - age, 0.0, 1.0), 1.6);
	float outside = smoothstep(0.90, 0.985, r);
	ALBEDO = mix(color, vec3(1.0), 0.35 * fade) * (ring * 0.40 + ray * 0.25) * within * fade * outside * force;
}
