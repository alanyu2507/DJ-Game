// A splinter of a broken strike bar: hot when it breaks off, then clear colored glass.
shader_type spatial;
render_mode cull_disabled, shadows_disabled;

uniform sampler2D studio : hint_default_black, repeat_enable, filter_linear_mipmap;
uniform vec3 color : source_color = vec3(0.8, 0.95, 0.2);
uniform float dull = 0.0; // 1 for lumps without light

void fragment() {
	if (dot(NORMAL, VIEW) < 0.0) {
		NORMAL = -NORMAL;
	}
	float heat = pow(max(COLOR.r, 0.0), 2.0);
	vec3 d = (INV_VIEW_MATRIX * vec4(reflect(-VIEW, NORMAL), 0.0)).xyz;
	vec3 room = textureLod(studio, vec2(atan(d.x, -d.z) / TAU + 0.5, acos(clamp(d.y, -1.0, 1.0)) / PI), 2.0).rgb;
	float facet = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	ALBEDO = color * 0.35;
	METALLIC = 0.3;
	ROUGHNESS = 0.12;
	EMISSION = (1.0 - 0.75 * dull) * color * (0.30 + 0.6 * (1.0 - facet)) + (1.0 - 0.85 * dull) * room * 0.8 + mix(color, vec3(1.0), 0.45 * (1.0 - dull)) * heat * 0.9;
}
