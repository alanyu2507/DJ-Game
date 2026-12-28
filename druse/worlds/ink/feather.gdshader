// A feather of the ink wings. Writes the same data as hand.gdshader.
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled;

uniform float clock = 0.0;
uniform float flutter = 0.0;

varying flat vec4 own; // random, layer 0..1, presence, side

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = p - i;
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

void vertex() {
	own = INSTANCE_CUSTOM;
	float along = UV.y;
	// Tips bend back and tremble.
	VERTEX.x += along * along * (0.10 + 0.05 * sin(clock * 1.3 + own.x * 40.0));
	VERTEX.x += along * along * flutter * 0.05 * sin(clock * 21.0 + own.x * 90.0);
	VERTEX.z += along * along * 0.05 * sin(clock * 0.9 + own.x * 20.0);
}

void fragment() {
	float across = UV.x * 2.0 - 1.0;
	float along = UV.y;
	// Barbs run outwards and forwards; they split and fray towards the tip.
	float barb = along * 1.0 - abs(across) * 0.10;
	float fine = noise(vec2(barb * 190.0, own.x * 57.0 + sign(across) * 9.0));
	float locks = noise(vec2(barb * 17.0, own.x * 131.0 + sign(across) * 5.0));
	float reach = 1.0 - 0.10 * fine - (0.15 + 0.75 * along * along) * smoothstep(0.55, 0.95, locks);
	if (abs(across) > reach || own.z < 0.01) {
		discard;
	}
	float edge = abs(across) / max(reach, 0.01);
	float ink = 0.97 - 0.10 * fine * edge - 0.26 * smoothstep(0.45, 1.0, edge) * (0.4 + 0.6 * locks);
	ink -= 0.22 * smoothstep(0.75, 1.0, along);
	float shaft = smoothstep(0.045, 0.015, abs(across)) * smoothstep(0.95, 0.3, along);
	ALBEDO = vec3(ink * own.z, shaft * 0.16 * own.y * own.z, 0.0);
}
