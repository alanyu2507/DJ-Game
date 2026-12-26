// The player's bar: a polished sleeve around a third of the glass, lit by the world, with light
// escaping from it once it is where the next bar comes in. As play/dial/rim_cuff.gdshader.
shader_type spatial;
render_mode cull_disabled;

uniform sampler2D studio : hint_default_black, repeat_enable, filter_linear_mipmap;
uniform float angle = 0.0; // its middle, counterclockwise from the right
uniform float half_angle = 0.99;
uniform float radius = 0.302;
uniform float fits = 0.0;
uniform float spark = 0.0;
uniform float held = 0.0;
uniform float wrong = 0.0; // a press or a bar just failed
uniform vec3 light : source_color = vec3(1.0);
uniform vec3 spark_light : source_color = vec3(1.0);
uniform vec3 wound : source_color = vec3(0.9, 0.1, 0.08);

varying float across;
varying float outward;
varying float radial;
varying float to_end;

void vertex() {
	float share = VERTEX.x * 2.0 - 1.0;
	float a = angle + share * half_angle;
	vec2 out_ = vec2(cos(a), sin(a));
	vec2 along = vec2(-sin(a), cos(a));
	to_end = (1.0 - abs(share)) * half_angle * radius;
	float grow = 1.0 + 0.55 * step(to_end, 0.034); // its two ends are thicker
	across = VERTEX.z;
	outward = NORMAL.y;
	radial = VERTEX.y;
	NORMAL.y += VERTEX.y * 16.0 * step(0.5, abs(NORMAL.z));
	NORMAL = normalize(NORMAL);
	NORMAL = vec3(out_ * NORMAL.y + along * NORMAL.x, NORMAL.z);
	VERTEX = vec3(out_ * (radius + VERTEX.y * 0.62 * grow), VERTEX.z * 0.58 * mix(1.0, grow, 0.3));
}

vec3 studio_at(vec3 d, float lod) {
	return textureLod(studio, vec2(atan(d.x, -d.z) / TAU + 0.5, acos(clamp(d.y, -1.0, 1.0)) / PI), lod).rgb;
}

void fragment() {
	if (dot(NORMAL, VIEW) < 0.0) {
		NORMAL = -NORMAL;
	}
	ALBEDO = vec3(0.62, 0.63, 0.67);
	METALLIC = 1.0;
	ROUGHNESS = 0.16;
	vec3 mirrored = (INV_VIEW_MATRIX * vec4(reflect(-VIEW, NORMAL), 0.0)).xyz;
	vec3 room = pow(studio_at(mirrored, 1.5), vec3(1.6)) * 0.55;
	float slit = smoothstep(0.034, 0.012, abs(across)) * smoothstep(0.6, 0.95, outward);
	float seam = smoothstep(0.014, 0.008, abs(radial)) * step(0.0, across) * smoothstep(0.030, 0.040, to_end);
	vec3 glow = light * (0.55 + 0.85 * fits + 0.6 * held);
	glow = mix(glow, spark_light * 1.7, spark);
	glow = mix(glow, wound * 1.2, wrong);
	EMISSION = glow * (slit * 2.0 + seam * 1.9 + 0.12 + 0.15 * spark) + room;
}
