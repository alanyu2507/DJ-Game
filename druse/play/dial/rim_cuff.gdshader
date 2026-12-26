// The port in the player's hand: a polished sleeve on the rim of the glass, lit by the
// world, with light escaping from it while it sits where the mix wants it.
shader_type spatial;
render_mode cull_disabled;

uniform sampler2D studio : hint_default_black, repeat_enable, filter_linear_mipmap;
uniform float side = 1.0; // -1 left deck, 1 right deck
uniform vec2 port = vec2(0.0); // from, to along the rim
uniform float fits = 1.0;
uniform float grow = 1.0; // thicker than the sleeve, for its two ends
uniform float segments = 8.0; // equal parts of the rim, see play/chart/segments.gd
uniform float middle = -1.0; // the part the wheel holds; the rest of the port grew around it
uniform float power = 0.0; // how loud the deck is heard
uniform float spark = 0.0;
uniform vec3 light : source_color = vec3(1.0);
uniform vec3 spark_light : source_color = vec3(1.0);

const float RIM_FROM = 0.6108652;
const float RIM_SPAN = 1.9198622;

varying float along_rim;
varying float across;
varying float outward;
varying float radial;

void vertex() {
	float center = RIM_FROM + RIM_SPAN * (port.x + port.y) * 0.5;
	float half_angle = max(RIM_SPAN * (port.y - port.x) * 0.5, 0.022);
	float a = center + (VERTEX.x * 2.0 - 1.0) * half_angle;
	vec2 out_ = vec2(side * sin(a), -cos(a));
	vec2 along = vec2(side * cos(a), sin(a));
	along_rim = (a - RIM_FROM) / RIM_SPAN;
	across = VERTEX.z;
	outward = NORMAL.y;
	radial = VERTEX.y;
	NORMAL.y += VERTEX.y * 16.0 * step(0.5, abs(NORMAL.z)); // the front is slightly round
	NORMAL = normalize(NORMAL);
	NORMAL = vec3(out_ * NORMAL.y + along * NORMAL.x, NORMAL.z);
	VERTEX = vec3(out_ * (1.004 + VERTEX.y * grow), VERTEX.z * mix(1.0, grow, 0.4));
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
	// A slit of light along the outer face
	float slit = smoothstep(0.034, 0.012, abs(across)) * smoothstep(0.6, 0.95, outward);
	float seam = smoothstep(0.007, 0.003, abs(radial + 0.017)) * step(0.0, across);
	vec3 glow = mix(light * (0.35 + 1.4 * power) * fits, spark_light * 1.6, spark);
	if (grow < 1.01) {
		// A groove at every edge between segments, and the middle one shines brighter
		float edge = abs(fract(along_rim * segments + 0.5) - 0.5) / segments * RIM_SPAN;
		float inner = step(0.02, min(along_rim - port.x, port.y - along_rim));
		float groove = smoothstep(0.013, 0.007, edge) * inner;
		float held = smoothstep(0.52, 0.46, abs(along_rim - middle) * segments);
		glow *= mix(0.55, 1.5, held) * (1.0 - groove);
		ALBEDO *= 1.0 - 0.85 * groove;
		room *= 1.0 - 0.85 * groove;
	}
	EMISSION = glow * (slit * 2.0 + seam * 2.4 + 0.10) + room;
}
