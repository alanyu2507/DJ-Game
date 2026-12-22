// Cloudy amethyst: silk-fibre skin over an interior that is marched for real depth.
shader_type spatial;
render_mode specular_schlick_ggx;

uniform sampler2D silk : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler3D veil : hint_default_black, filter_linear_mipmap, repeat_enable;
uniform vec3 deep : source_color = vec3(0.17, 0.15, 0.44);
uniform vec3 body : source_color = vec3(0.63, 0.59, 0.83);
uniform vec3 frost : source_color = vec3(0.87, 0.865, 0.93);
uniform vec3 dirt : source_color = vec3(0.17, 0.17, 0.22);
uniform float skin_scale = 0.9;
uniform float skin_depth = 0.9;

instance uniform float clarity : hint_range(0.0, 1.0) = 0.5; // 1 = dark and deep, 0 = milky
instance uniform vec3 tint : source_color = vec3(1.0);
instance uniform float glow = 0.0; // light from inside, for reacting to music

varying vec3 local_pos;
varying vec3 local_normal;
varying vec3 local_eye;

void vertex() {
	local_pos = VERTEX;
	local_normal = NORMAL;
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
	vec3 bumped = normalize(n + tilt * skin_depth * mix(0.28, 1.15, foil));
	NORMAL = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(bumped, 0.0)).xyz);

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
	float grime = clamp(crease * (0.25 + fine_crumple * 0.8) + smoothstep(0.70, 0.30, ao) * 0.75 + speck * 0.5, 0.0, 1.0);
	color = mix(color, dirt * mix(0.35, 1.0, fibre), grime * 0.85);
	color *= tint;

	ALBEDO = color;
	AO = mix(0.25, 1.0, ao);
	AO_LIGHT_AFFECT = 0.45;
	ROUGHNESS = clamp(mix(0.25, 0.46, rime) - 0.16 * foil + (0.5 - fibre) * 0.35 + grime * 0.3, 0.12, 1.0);
	SPECULAR = mix(0.40 + 0.35 * foil * up, 0.1, grime);
	BACKLIGHT = body * tint * (1.0 - thick) * 0.6;
	EMISSION = body * tint * (glow * (0.3 + cloud) + 0.10 * cloud + 0.16 * (1.0 - thick) * (1.0 - thick)) * (1.0 - grime);
}

void light() {
	float nl = dot(NORMAL, LIGHT);
	// Light bleeds round the terminator, bluer the further it travels.
	vec3 wrap = vec3(0.30, 0.26, 0.48);
	vec3 soft = clamp((vec3(nl) + wrap) / (1.0 + wrap), 0.0, 1.0);
	vec3 through = BACKLIGHT * clamp(-nl * 0.6 + 0.3, 0.0, 1.0);
	DIFFUSE_LIGHT += (soft * soft * mix(1.0, ATTENUATION, 0.85) + through) * LIGHT_COLOR / PI;

	vec3 h = normalize(LIGHT + VIEW);
	float a = ROUGHNESS * ROUGHNESS;
	float nh = clamp(dot(NORMAL, h), 0.0, 1.0);
	float d = nh * nh * (a * a - 1.0) + 1.0;
	float spec = a * a / (PI * d * d) * 0.04 / max(4.0 * mix(0.4, 1.0, clamp(nl, 0.0, 1.0)), 0.1);
	SPECULAR_LIGHT += spec * clamp(nl, 0.0, 1.0) * ATTENUATION * LIGHT_COLOR * SPECULAR_AMOUNT * 2.0;
}
