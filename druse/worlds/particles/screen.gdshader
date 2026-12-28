// The finished world on a sheet behind the dial, opaque so the dial's glass can see it:
// black to gray light, the sharp particles, their trails, and the level meters.
shader_type spatial;
render_mode unshaded, shadows_disabled, fog_disabled, cull_disabled;

uniform sampler2D scene : filter_linear, repeat_disable;
uniform sampler2D trails : filter_linear, repeat_disable;
uniform float trail_amount = 0.5;
uniform float energy[8];
uniform float beat = 0.0;
uniform float clock = 0.0;
uniform float lasers = 0.0; // fans of light behind the dial, after a drop
uniform float split = 0.0; // red and blue pulled apart, away from the dial
uniform float gray = 0.5; // light in the air
uniform float exposure = 1.0;
uniform float meters = 1.0;
uniform vec2 slip = vec2(0.0); // per deck: bands of the picture knocked sideways after a mistake

float hash(vec2 p) {
	return fract(52.9829189 * fract(dot(p, vec2(0.06711056, 0.00583715))));
}

// Two fans of thin beams from behind the dial. Each beat they swing to new angles.
vec3 fan(vec2 p, float pixel) {
	float side = p.x < 0.0 ? -1.0 : 1.0;
	vec2 q = vec2(abs(p.x), p.y) - vec2(0.12, 0.0);
	float r = length(q);
	float whole = floor(beat);
	float into = smoothstep(0.0, 0.45, fract(beat));
	float wide = mix(0.35 + 0.65 * hash(vec2(whole * 5.0 - 5.0, 3.0)), 0.35 + 0.65 * hash(vec2(whole * 5.0, 3.0)), into);
	float lean = mix(hash(vec2(whole * 9.0 - 9.0, side + 8.0)), hash(vec2(whole * 9.0, side + 8.0)), into) - 0.5;
	float angle = atan(q.y, q.x) - lean * 0.9;
	vec3 sum = vec3(0.0);
	for (int i = 0; i < 9; i++) {
		float at = (float(i) - 4.0) / 4.0 * wide * 1.25;
		float off = abs(sin(clamp(angle - at, -1.5, 1.5))) * r;
		float core = smoothstep(pixel * 1.6, 0.0, off) * 0.55 + 0.10 * exp(-off * off / 0.00016);
		vec3 hue = mix(vec3(0.42, 0.30, 1.0), vec3(0.45, 0.78, 1.0), abs(at) / 1.25);
		sum += mix(hue, vec3(1.0, 0.70, 0.32), i == 4 ? 0.9 : 0.0) * core;
	}
	float smoke = 0.55 + 0.45 * sin(p.x * 3.0 + clock * 0.7 + 2.0 * sin(p.y * 2.3 - clock * 0.4));
	int deck = side < 0.0 ? 0 : 4;
	return sum * smoke * smoothstep(0.7, 1.1, r) * exp(-r * 0.35) * (0.3 + 0.7 * max(energy[deck + 1], energy[deck + 3]));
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

	// Light falls in from the upper right and dies towards the lower left.
	float beam = dot(p, normalize(vec2(0.75, 0.55)));
	float air = smoothstep(-0.4, 2.4, beam) * (0.75 + 0.25 * sin(p.y * 1.3 - p.x * 0.8 + clock * 0.13));
	float left = smoothstep(-0.2, 2.4, dot(p, normalize(vec2(-0.9, 0.35)))) * 0.35;
	vec3 color = vec3(0.075, 0.079, 0.092) * (air + left) * gray * 1.6 + vec3(0.0012, 0.0012, 0.002);

	vec3 light = sharp + soft * trail_amount;
	if (lasers > 0.004) {
		light += fan(p, 2.0 / VIEWPORT_SIZE.y) * lasers * 4.5;
	}
	color += (1.0 - exp(-light * exposure)) * 1.08;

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
