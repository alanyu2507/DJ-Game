// A laser that nothing stopped, running on past the glass into the room.
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;

uniform vec3 color : source_color = vec3(1.0, 0.3, 0.2);
uniform float strength = 0.0;

void fragment() {
	float off = abs(UV.x - 0.5) * 0.16;
	float along = 1.0 - UV.y;
	float pixel = max(fwidth(off), 1e-4);
	float core = smoothstep(0.0045 + pixel, 0.0045 - pixel * 0.5, off);
	float fade = pow(clamp(1.0 - along, 0.0, 1.0), 1.3);
	ALBEDO = (mix(color, vec3(1.0), 0.45) * core * 1.5 + color * exp(-off * 75.0) * smoothstep(0.08, 0.05, off) * 0.55) * fade * strength;
}
