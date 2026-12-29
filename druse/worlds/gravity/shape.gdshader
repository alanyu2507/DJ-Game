// The rings and the sun themselves. They hide what is behind them, so they stand in the space.
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled;

#include "shape.gdshaderinc"

void fragment() {
	vec3 normal = normalize(cross(dFdx(seen_at), dFdy(seen_at)));
	ALBEDO = painted(UV, normal, normalize(-seen_at)) * shine;
}
