// Cloudy amethyst: silk-fibre skin over an interior that is marched for real depth.
shader_type spatial;
render_mode specular_schlick_ggx;

#include "../../stage/light_rig.gdshaderinc"

uniform sampler2D silk : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler3D veil : hint_default_black, filter_linear_mipmap, repeat_enable;
uniform vec3 deep : source_color = vec3(0.17, 0.153, 0.43);
uniform vec3 body : source_color = vec3(0.61, 0.585, 0.76);
uniform vec3 frost : source_color = vec3(0.79, 0.785, 0.86);
uniform vec3 dirt : source_color = vec3(0.17, 0.17, 0.22);
uniform float inner_light = 0.30;
uniform float night = 0.0; // the studio light that soaks into the crystals is off
uniform float skin_scale = 0.9;
uniform float skin_depth = 0.9;

instance uniform float clarity : hint_range(0.0, 1.0) = 0.5; // 1 = dark and deep, 0 = milky
instance uniform vec3 tint : source_color = vec3(1.0);
instance uniform float glow = 0.0; // light from inside, for reacting to music

varying vec3 local_pos;
varying vec3 local_normal;
varying vec3 local_eye;
varying vec3 world;
varying vec3 shown; // light of the level and the hits here
varying vec3 silk_normal; // full detail, for highlights only

void vertex() {
	local_pos = VERTEX;
	local_normal = NORMAL;
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	local_eye = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
}

vec2 turn(vec2 p, float a) {
	return mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a))) * p;
}

// Silk texture from three sides. Returns the detail tilt in object space, fibre in w.
vec4 skin(vec3 p, vec3 n, vec3 w, float angle, out float crumple) {
	vec4 x = texture(silk, turn(p.zy, angle));
	vec4 y = texture(silk, turn(p.xz, angle + 1.3));
	vec4 z = texture(silk, turn(p.xy, angle + 2.1));
	vec2 tx = turn(x.xy * 2.0 - 1.0, -angle);
	vec2 ty = turn(y.xy * 2.0 - 1.0, -angle - 1.3);
	vec2 tz = turn(z.xy * 2.0 - 1.0, -angle - 2.1);
	crumple = x.a * w.x + y.a * w.y + z.a * w.z;
	vec3 tilt = vec3(0.0, tx.y, tx.x) * w.x + vec3(ty.x, 0.0, ty.y) * w.y + vec3(tz, 0.0) * w.z;
	return vec4(tilt, x.b * w.x + y.b * w.y + z.b * w.z);
}

void fragment() {
	vec2 spot_ = rig_spot(SCREEN_UV, VIEWPORT_SIZE);
	vec3 wash = rig_wash(spot_);
	shown = vec3(rig_house(spot_)) + wash;
	float ao = COLOR.r;
	float thick = COLOR.g;
	float crease = COLOR.b;
	float foil = COLOR.a;
	float lobe = UV.x;
	float curve = UV.y;

	vec3 n = normalize(local_normal);
	vec3 w = pow(abs(n), vec3(4.0));
	w /= w.x + w.y + w.z;
	float crumple;
	float fine_crumple;
	vec4 broad = skin(local_pos * skin_scale, n, w, lobe * 6.28, crumple);
	vec4 fine = skin(local_pos * skin_scale * 2.7 + 0.37, n, w, lobe * 6.28 + 0.5, fine_crumple);
	float dust;
	vec4 micro = skin(local_pos * skin_scale * 6.3 + 0.71, n, w, lobe * 6.28 - 0.4, dust);
	vec3 tilt = broad.xyz + fine.xyz * 0.6 + micro.xyz * 0.45;
	float fibre = broad.w * 0.42 + fine.w * 0.36 + micro.w * 0.22;
	vec3 bumped = normalize(n + tilt * skin_depth * mix(0.28, 0.85, foil));
	silk_normal = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(bumped, 0.0)).xyz);
	// Light that has soaked into the crystal no longer sees the fine relief.
	NORMAL = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(normalize(mix(n, bumped, 0.35)), 0.0)).xyz);

	// Look into the crystal along the bent ray.
	vec3 ray = normalize(local_pos - local_eye);
	vec3 in_ray = refract(ray, normalize(n + tilt * 0.35), 1.0 / 1.5);
	float seen = 1.0;
	float cloud = 0.0;
	float cracks = 0.0;
	vec3 q = local_pos + lobe * 3.0;
	for (int i = 0; i < 7; i++) {
		q += in_ray * 0.055;
		vec4 v = textureLod(veil, q * 0.9, 0.0);
		float c = smoothstep(0.42, 0.85, v.r);
		cloud += seen * c * 0.34;
		cracks += seen * v.g * 0.35;
		seen *= 1.0 - 0.28 * c - 0.1;
	}

	float up = (MODEL_MATRIX * vec4(n, 0.0)).y * 0.5 + 0.5;
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float edge = pow(1.0 - facing, 2.5);

	float milk = clamp(mix(0.70, 0.10, clarity) + cloud * 0.55 - thick * 0.20 + (up - 0.42) * 1.0 + (lobe - 0.5) * 0.55, 0.0, 1.0);
	vec3 color = mix(deep, body, milk);
	color += body * cracks * 0.7;

	float rime = smoothstep(0.55, 1.20, fibre * (0.45 + 0.30 * foil) + crumple * 0.10 * foil + (curve - 0.5) * 0.35 + up * 0.62 + edge * 0.10 + (1.0 - clarity) * 0.16);
	rime *= smoothstep(0.2, 0.75, ao);
	color = mix(color, frost, rime * 0.85);

	float strand = smoothstep(0.60, 0.80, fine.w) * smoothstep(0.45, 0.62, broad.w);
	color = mix(color, frost, strand * (0.25 + 0.45 * foil) * smoothstep(0.3, 0.8, ao));

	float speck = smoothstep(0.66, 0.80, crumple) * smoothstep(0.35, 0.8, thick) * (1.0 - rime);
	float grime = clamp(smoothstep(0.12, 0.9, crease * (0.35 + 0.75 * fine_crumple + 0.45 * fibre)) + smoothstep(0.70, 0.30, ao) * 0.75 + speck * 0.5, 0.0, 1.0);
	color = mix(color, dirt * mix(0.35, 1.0, fibre), grime * 0.85);
	color *= tint;

	ALBEDO = color;
	AO = mix(0.25, 1.0, ao);
	AO_LIGHT_AFFECT = 0.45;
	ROUGHNESS = clamp(mix(0.33, 0.52, rime) - 0.16 * foil + (0.5 - fibre) * 0.35 + grime * 0.3, 0.12, 1.0);
	SPECULAR = mix(0.40 + 0.35 * foil * up, 0.1, grime);
	BACKLIGHT = body * tint * (1.0 - thick) * 0.6;
	// Studio light entering from above and leaving towards the eye: strongest where the
	// crystal is thin, near its edges, and where clouds inside catch it.
	float thin = 1.0 - thick;
	float entering = 0.35 + 0.65 * up;
	float inner = (0.10 + 0.55 * cloud + 0.35 * edge + 0.55 * thin * thin + 0.5 * cracks) * entering;
	vec3 bleed = mix(vec3(0.20, 0.15, 0.54), vec3(0.62, 0.53, 0.86), clamp(cloud + thin * 0.5, 0.0, 1.0));
	EMISSION = bleed * tint * inner * inner_light * (1.0 - 0.85 * night) * (1.0 - grime) * (1.0 - 0.7 * rime);
	// Lit from inside: the core burns brightest and fractures carry the light outwards.
	vec3 ember = mix(vec3(0.42, 0.20, 1.0), vec3(1.0, 0.80, 1.0), clamp(cloud * 0.7 + cracks, 0.0, 1.0));
	EMISSION += ember * tint * glow * 0.75 * (0.12 + 0.7 * cloud + 1.1 * cracks + 0.5 * facing * facing * thick) * (1.0 - 0.6 * grime);
	EMISSION *= shown;
	// A hit's light falls on the crystals from the dial and soaks in.
	vec3 from_dial = normalize((VIEW_MATRIX * vec4(vec3(0.0, 0.0, 0.8) - world, 0.0)).xyz);
	EMISSION += (color * (0.15 + 0.85 * max(dot(NORMAL, from_dial), 0.0)) * ao + bleed * tint * inner * 0.6) * wash;
	vec3 ray_ = world - CAMERA_POSITION_WORLD;
	float far = length(ray_);
	EMISSION += 1.0 - exp(-rig_air(CAMERA_POSITION_WORLD, ray_ / far, far, 2.0 / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y)));
}

void light() {
	float nl = dot(NORMAL, LIGHT);
	// Light bleeds round the terminator, bluer the further it travels.
	vec3 wrap = vec3(0.42, 0.36, 0.68);
	vec3 soft = clamp((vec3(nl) + wrap) / (1.0 + wrap), 0.0, 1.0);
	vec3 through = BACKLIGHT * clamp(-nl * 0.6 + 0.3, 0.0, 1.0);
	// Studio shadows are never quite black. A moving lamp lights only what it reaches, and
	// from behind it shines through the thin parts.
	float reached = LIGHT_IS_DIRECTIONAL ? mix(1.0, ATTENUATION, 0.85) : ATTENUATION;
	through *= LIGHT_IS_DIRECTIONAL ? 1.0 : ATTENUATION * 3.0;
	vec3 lit_by = LIGHT_COLOR * (LIGHT_IS_DIRECTIONAL ? shown : mix(shown, vec3(1.0), 0.3));
	DIFFUSE_LIGHT += (soft * soft * reached + through) * lit_by / PI;

	vec3 h = normalize(LIGHT + VIEW);
	float a = ROUGHNESS * ROUGHNESS;
	float nh = clamp(dot(silk_normal, h), 0.0, 1.0);
	float d = nh * nh * (a * a - 1.0) + 1.0;
	float spec = a * a / (PI * d * d) * 0.04 / max(4.0 * mix(0.4, 1.0, clamp(nl, 0.0, 1.0)), 0.1);
	SPECULAR_LIGHT += spec * clamp(nl, 0.0, 1.0) * ATTENUATION * lit_by * SPECULAR_AMOUNT * 2.0;
}
