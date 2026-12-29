// Copies of the rings in light, a moment behind them. They only show in a chorus.
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

#include "shape.gdshaderinc"

void fragment() {
	vec3 normal = normalize(cross(dFdx(seen_at), dFdy(seen_at)));
	ALBEDO = painted(UV, normal, normalize(-seen_at)) * 0.22 * step(sun, 2.5) * wild * shine / echo;
}
