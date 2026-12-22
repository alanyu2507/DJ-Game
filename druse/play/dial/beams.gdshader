// Light leaving the ports towards the crystals. A plane just behind the dial, added to
// whatever is there.
shader_type spatial;
render_mode unshaded, blend_add, shadows_disabled, depth_draw_never, depth_test_disabled, cull_disabled;

uniform vec2 size = vec2(6.0, 4.0);
uniform vec4 ports = vec4(0.0); // left from, to, right from, to
uniform vec2 strength = vec2(0.0);
uniform vec2 sparks = vec2(0.0);
uniform vec3 tint : source_color;
uniform vec3 spark_tint : source_color;
uniform float brightness = 1.0;

const float RIM_FROM = 0.6108652;
const float RIM_SPAN = 1.9198622;

void fragment() {
	vec2 p = (UV - 0.5) * vec2(1.0, -1.0) * size;
	float r = length(p);
	float angle = atan(abs(p.x), -p.y);
	vec2 port = RIM_FROM + RIM_SPAN * (p.x < 0.0 ? ports.xy : ports.zw);
	float power = p.x < 0.0 ? strength.x : strength.y;
	float spark = p.x < 0.0 ? sparks.x : sparks.y;
	float open = step(0.01, port.y - port.x);
	float soft = 0.006 + 0.05 * max(r - 1.0, 0.0); // edges blur with distance
	float inside = smoothstep(-soft, soft, (angle - port.x) * r) * smoothstep(-soft, soft, (port.y - angle) * r);
	float fade = exp(-(r - 1.0) * 3.2) * step(1.0, r);
	ALBEDO = mix(tint, spark_tint, spark) * brightness * inside * open * fade * (0.24 * power + 0.40 * spark);
}
