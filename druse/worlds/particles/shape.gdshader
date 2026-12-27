// The form itself. It hides the dust behind it, so it stands in the space.
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled;

#include "shape.gdshaderinc"

void fragment() {
	vec3 normal = normalize(cross(dFdx(seen_at), dFdy(seen_at)));
	ALBEDO = painted(normal, normalize(-seen_at)) * shine;
}
