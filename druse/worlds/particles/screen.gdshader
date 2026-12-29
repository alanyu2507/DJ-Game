// The finished world on a sheet behind the dial, opaque so the dial's glass can see it:
// black to gray light, the sharp particles, their trails, and the level meters.
shader_type spatial;
render_mode unshaded, shadows_disabled, fog_disabled, cull_disabled;

#include "../../stage/light_rig.gdshaderinc"

uniform sampler2D scene : filter_linear, repeat_disable;
uniform sampler2D trails : filter_linear, repeat_disable;
uniform float trail_amount = 0.5;
uniform float melt = 0.0; // the sharp picture dissolves into its own trails
uniform float energy[8];
uniform float clock = 0.0;
uniform float split = 0.0; // red and blue pulled apart, away from the dial
uniform float gray = 0.5; // light in the air
uniform float exposure = 1.0;
uniform float meters = 1.0;
uniform vec3 air_color = vec3(0.075, 0.079, 0.092);
uniform vec3 corona = vec3(0.0); // light around a dark sun in the middle, none in most worlds
uniform float sun = 0.24; // its size
uniform float rays = 0.0; // how far the corona reaches, 0..1
uniform float rich = 0.0; // deeper colors and shadows
uniform vec2 slip = vec2(0.0); // per deck: bands of the picture knocked sideways after a mistake

float hash(vec2 p) {
	return fract(52.9829189 * fract(dot(p, vec2(0.06711056, 0.00583715))));
}

// Soft streams of light around the sun, which slowly turn against each other.
vec3 sunlight(vec2 p) {
	float d = length(p);
	float a = atan(p.y, p.x);
	float streams = 0.5 + 0.25 * sin(a * 6.0 + clock * 0.21 + 1.5 * sin(a * 2.0 - clock * 0.13)) + 0.25 * sin(a * 15.0 - clock * 0.34 + 2.0 * sin(a * 3.0));
	float out_ = max(d - sun, 0.0);
	float glow = exp(-out_ / (0.05 + 0.05 * rays)) * 0.9 + exp(-out_ / (0.10 + 0.42 * rays * streams)) * (0.25 + 0.5 * streams);
	return corona * glow * smoothstep(sun - 0.012, sun + 0.006, d);
}

void vertex() {
	POSITION = vec4(VERTEX.xy * 2.0, 0.0001, 1.0);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	float aspect = VIEWPORT_SIZE.x / VIEWPORT_SIZE.y;
	vec2 p = (uv - 0.5) * vec2(aspect, -1.0) * 2.0;
	float hurt = p.x < 0.0 ? slip.x : slip.y;
	float band = floor(p.y * 11.0 + floor(clock * 5.0) * 3.7);
	uv.x += hurt * 0.03 * (hash(vec2(band * 7.0, floor(clock * 5.0))) - 0.5) * step(0.55, hash(vec2(band * 3.0, 9.0)));

	vec2 pull = (uv - 0.5) * split;
	vec3 sharp;
	vec3 soft;
	if (split > 0.0002) {
		sharp = vec3(texture(scene, uv - pull).r, texture(scene, uv).g, texture(scene, uv + pull).b);
	} else {
		sharp = texture(scene, uv).rgb;
	}
	soft = texture(trails, uv).rgb;
	sharp = mix(sharp, soft * 0.7, melt);

	// Light falls in from the upper right and dies towards the lower left.
	float beam = dot(p, normalize(vec2(0.75, 0.55)));
	float air = smoothstep(-0.4, 2.4, beam) * (0.75 + 0.25 * sin(p.y * 1.3 - p.x * 0.8 + clock * 0.13));
	float left = smoothstep(-0.2, 2.4, dot(p, normalize(vec2(-0.9, 0.35)))) * 0.35;
	vec3 color = air_color * (air + left) * gray * 0.7 + vec3(0.0012, 0.0012, 0.002);

	vec2 spot_ = rig_spot(SCREEN_UV, VIEWPORT_SIZE);
	vec3 wash = rig_wash(spot_);
	vec3 shown = vec3(rig_house(spot_)) + wash * 1.7;
	color = color * shown + vec3(0.10, 0.10, 0.13) * wash;
	vec3 light = (sharp + soft * trail_amount) * shown;
	if (corona.r + corona.g + corona.b > 0.0) {
		light *= 1.0 - 0.88 * melt * smoothstep(sun, sun - 0.02, length(p)); // the sun stays dark in the brightest chorus
		light += sunlight(p) * shown;
	}
	vec3 ray = rig_ray(SCREEN_UV, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX);
	light += rig_air(CAMERA_POSITION_WORLD, ray, 14.0, 2.0 / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y)) * 0.8;
	color += (1.0 - exp(-light * exposure)) * 1.08;
	if (rich > 0.0) {
		vec3 deep = clamp(mix(vec3(dot(color, vec3(0.2126, 0.7152, 0.0722))), color, 1.0 + rich), 0.0, 1.0);
		color = mix(color, deep * deep * (3.0 - 2.0 * deep), rich);
		// Never pure red: flashes of that are the riskiest
		color.gb += vec2(0.6, 0.4) * max(0.36 * color.r - color.g - color.b, 0.0);
	}

	// Meters: four columns of dots at each edge, one per stem
	vec2 m = vec2(aspect - 0.075 - abs(p.x), p.y);
	vec2 cell = vec2(0.030, 0.034);
	vec2 at = floor(m / cell);
	if (at.x >= 0.0 && at.x < 4.0 && at.y >= -9.0 && at.y < 9.0) {
		int stem = p.x < 0.0 ? 3 - int(at.x) : 3 - int(at.x) + 4;
		float lit = step((at.y + 9.0) / 18.0, energy[stem] - 0.02);
		float d = length((fract(m / cell) - 0.5) * cell) - mix(0.0028, 0.0062, lit);
		float px = 2.0 / VIEWPORT_SIZE.y;
		color = mix(color, vec3(mix(0.30, 0.95, lit)), smoothstep(px, -px, d) * meters);
	}
	// Room for the song names
	color *= 1.0 - 0.88 * smoothstep(0.62, 0.1, length((vec2(aspect - abs(p.x), p.y + 1.0)) * vec2(0.62, 1.5)));
	ALBEDO = color + (hash(FRAGCOORD.xy) - 0.5) * 1.5 / 255.0;
}
