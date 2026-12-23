// A coral colony that grows, breathes and carries light from root to tip.
//
// tools/build_corals.py stores per vertex the way to the middle of its branch (UV, UV2.x) and
// how far along it sits (UV2.y), so branches can lengthen without getting stretched flesh.
shader_type spatial;

#include "scan.gdshaderinc"
#include "../../stage/light_rig.gdshaderinc"

instance uniform float grown = 1.0; // 0 bare rock .. 1 full size
instance uniform float glow = 0.0; // loudness of the stem it belongs to
instance uniform float pulse = 9.0; // beats since that stem last struck
instance uniform vec3 body : source_color = vec3(0.2, 0.8, 0.65);
instance uniform vec3 tip : source_color = vec3(1.0, 0.95, 0.5);
instance uniform float distance_dim = 1.0;

uniform float clock = 0.0;
uniform float drop = 0.0;
uniform float build = 0.0;
uniform vec3 water : source_color = vec3(0.006, 0.030, 0.140); // what far corals fade into

varying float far_along;
varying float wave;
varying vec3 own;
varying vec3 world_at;
varying vec3 shown; // light of the level and the hits here

uniform float day = 1.0; // light from the surface

// The net of light that waves throw on the sea floor
float caustics(vec2 p, float t) {
	float net = 1.0;
	for (int i = 0; i < 3; i++) {
		p += vec2(sin(p.y * 1.9 + t + float(i)), cos(p.x * 2.1 - t * 0.8 + float(i) * 2.0)) * 0.55;
		net *= 0.35 + abs(sin(p.x * 1.6 + p.y * 1.1 + float(i)));
	}
	return pow(clamp(1.25 - net, 0.0, 1.0), 4.0);
}

void vertex() {
	vec3 inward = vec3(UV, UV2.x);
	far_along = UV2.y;
	own = VERTEX;
	// each hit runs up the branches as a swelling
	float ahead = (far_along - pulse * 0.85) / 0.13;
	wave = exp(-ahead * ahead) * exp(-pulse * 0.9);
	// a young coral has the same branches, only shorter and a little thinner
	vec3 middle = (VERTEX + inward) * mix(0.30, 1.0, grown);
	VERTEX = middle - inward * (mix(0.62, 1.0, grown) + 0.30 * wave + 0.12 * glow * COLOR.g);
	float reach = far_along * far_along;
	VERTEX.x += sin(clock * 0.9 + VERTEX.y * 3.0 + COLOR.a * 4.0) * 0.022 * reach;
	VERTEX.z += cos(clock * 0.7 + VERTEX.y * 2.5 + COLOR.a * 5.0) * 0.022 * reach;
	// branches that lean far forward flatten against the back of the dial
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	if (world.z > -0.9) {
		world.z = -0.9 + 0.75 * (1.0 - exp(-(world.z + 0.9) / 0.75));
		VERTEX = (inverse(MODEL_MATRIX) * vec4(world, 1.0)).xyz;
	}
	world_at = world;
}

void fragment() {
	if (!(dot(NORMAL, NORMAL) > 0.5)) {
		NORMAL = VIEW; // opposite normals can cancel out, and the dial's blur would spread the broken pixel
	}
	float open = COLOR.r;
	float tips = COLOR.g;
	float pit = COLOR.b;
	vec2 spot_ = rig_spot(SCREEN_UV, VIEWPORT_SIZE);
	vec3 wash = rig_wash(spot_);
	shown = vec3(rig_house(spot_)) + wash;
	int look = look_at(SCREEN_UV);
	float dot_size = VIEWPORT_SIZE.y / 720.0;
	float grain = dots(FRAGCOORD.xy / dot_size);
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float rim = pow(1.0 - facing, 3.0);

	// deep between the branches, pale where the light falls, bright at the tips
	vec3 light_way = normalize((VIEW_MATRIX * vec4(-0.45, 0.75, 0.50, 0.0)).xyz);
	float top = clamp(dot(NORMAL, light_way) * 0.5 + 0.5, 0.0, 1.0);
	float shade = smoothstep(0.10, 0.90, open);
	vec3 flesh = mix(body * vec3(0.25, 0.42, 0.75), body, shade);
	flesh = mix(flesh, tip, smoothstep(0.35, 1.05, tips * 0.35 + top * 0.55 + far_along * 0.25) * shade);
	flesh = mix(flesh, vec3(0.95, 1.0, 1.0), 0.45 * smoothstep(0.80, 1.0, top) * tips);
	flesh *= mix(0.45, 1.10, pit);
	float pores = dots(own.xy * 330.0 + own.zz * vec2(170.0, 290.0)); // open polyps
	flesh *= mix(0.60, 1.10, step(0.18 + 0.25 * (1.0 - shade), pores));
	vec3 light_ = flesh * (0.04 + 0.42 * glow) * mix(0.25, 1.0, tips) * shade;
	light_ += mix(body, tip, 0.5) * wave * 1.1 * mix(0.3, 1.0, shade);
	if (look == 1) { // bleached, printed in dots
		float tone = open * (0.35 + 0.65 * facing) * mix(0.75, 1.1, pit);
		flesh = vec3(0.60, 0.64, 0.72) * mix(0.22, 1.0, step(grain, tone * 1.15));
		light_ = vec3(0.65, 0.72, 0.85) * (wave * 0.9 + 0.12 * glow);
	} else if (look == 2) { // X-ray: only outlines and growth rings
		float rings = abs(fract(far_along * 26.0 - clock * 0.25) - 0.5);
		float w = max(fwidth(far_along * 26.0), 0.001);
		float line = smoothstep(0.5 - w * 1.3, 0.5, rings);
		vec3 ink = mix(body, vec3(0.7, 0.9, 1.0), 0.5);
		flesh = vec3(0.01, 0.02, 0.08);
		light_ = ink * (rim * 0.9 + line * (0.22 + 0.6 * glow + 1.2 * wave) + wave * 0.30) * mix(0.4, 1.0, open);
	} else if (look == 3) { // heat
		float heat = clamp(0.18 + 0.45 * far_along + 0.40 * glow + 0.8 * wave - 0.20 * (1.0 - open), 0.0, 1.0);
		vec3 ramp = mix(vec3(0.05, 0.02, 0.40), vec3(0.95, 0.12, 0.45), smoothstep(0.1, 0.55, heat));
		ramp = mix(ramp, vec3(1.0, 0.85, 0.35), smoothstep(0.5, 1.0, heat));
		flesh = ramp * 0.62;
		light_ = ramp * (0.25 + 0.5 * heat) * open;
	}
	light_ += mix(body, vec3(0.6, 0.85, 1.0), 0.6) * rim * 0.28 * open;
	light_ += vec3(0.7, 1.0, 0.95) * scan_line(SCREEN_UV, VIEWPORT_SIZE.y) * 0.8 * step(scan, 0.999);
	light_ *= 1.0 + 0.2 * drop + 0.3 * build * tips;

	flesh *= mix(vec3(0.45, 0.85, 1.7), vec3(1.0), smoothstep(0.2, 1.0, distance_dim));
	ALBEDO = flesh * distance_dim * mix(0.25, 1.0, open);
	AO = open * open;
	AO_LIGHT_AFFECT = 0.8;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	// Waves above, seen on everything that faces up
	float above = clamp((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).y * 0.6 + 0.4, 0.0, 1.0);
	light_ += flesh * vec3(0.6, 1.0, 1.05) * caustics(world_at.xy * 3.0 + world_at.z, clock * 0.8) * above * open * (0.25 + 0.75 * day);
	vec3 ray = world_at - CAMERA_POSITION_WORLD;
	float far = length(ray);
	vec3 air = 1.0 - exp(-rig_air(CAMERA_POSITION_WORLD, ray / far, far, 2.0 / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y)));
	vec3 own_light = clamp(light_, 0.0, 4.0) * distance_dim * (0.35 + 0.65 * day) + water * (1.0 - distance_dim);
	// A hit's light falls on the reef from the dial.
	own_light += flesh * wash * (0.25 + 0.75 * top) * mix(0.35, 1.0, distance_dim) * open * 0.9;
	EMISSION = air + own_light * shown;
}

// Plain shading with a soft wet sheen. Always finite: one broken pixel here would be spread
// into a blot by the blur of the dial's glass.
void light() {
	vec3 lit_by = LIGHT_COLOR * (LIGHT_IS_DIRECTIONAL ? shown : mix(shown, vec3(1.0), 0.6));
	float lit = max(dot(NORMAL, LIGHT), 0.0) * ATTENUATION;
	vec3 half_way = LIGHT + VIEW;
	float sheen = max(dot(NORMAL, half_way) / max(length(half_way), 0.01), 0.0);
	sheen *= sheen * sheen * sheen;
	sheen *= sheen * sheen;
	DIFFUSE_LIGHT += lit * lit_by / PI;
	SPECULAR_LIGHT += min(lit * sheen, 1.0) * lit_by / PI * 0.06;
}
