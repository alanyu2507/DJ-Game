// Sparks and slices of a sheared laser. Their color carries their brightness.
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float body = smoothstep(1.0, 0.25, abs(p.x)) * smoothstep(1.0, 0.55, abs(p.y));
	ALBEDO = COLOR.rgb * body * 1.8;
}
