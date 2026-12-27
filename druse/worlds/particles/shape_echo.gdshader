// Shells of light around the form, a moment behind it. They only show in a chorus.
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

#include "shape.gdshaderinc"

void fragment() {
	vec3 normal = normalize(cross(dFdx(seen_at), dFdy(seen_at)));
	float thin = pow(1.0 - abs(dot(normal, normalize(-seen_at))), 3.0);
	ALBEDO = painted(normal, normalize(-seen_at)) * (0.015 + 0.20 * thin) * wild * shine / echo;
}
