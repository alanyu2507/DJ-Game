// The rig's light as shaders see it: beams and laser fans in the air, and where they land.
// stage/light_rig.gd fills these in. Everything is worked out per pixel from the shape of
// each beam, so beams stay sharp and pass in front of and behind things correctly.

const int HEADS = 8;
const int FANS = 4;

uniform vec4 head_at[HEADS]; // place, w how much it widens per unit of length
uniform vec4 head_way[HEADS]; // direction, w length
uniform vec4 head_light[HEADS]; // color times power
uniform vec4 fan_at[FANS]; // place, w half its opening in radians
uniform vec4 fan_way[FANS]; // middle direction, w number of rays
uniform vec4 fan_side[FANS]; // direction it opens in
uniform vec4 fan_light[FANS]; // color times power
uniform float beam_share = 1.0; // how much of a beam's light shows in the air
uniform float haze = 1.0; // how much there is in the air to light up
uniform float smoke_time = 0.0;


// The level's own light, which is mostly off. Hits send waves of light over the scenery.
const int WAVES = 10;
uniform float house = 1.0;
uniform float house_front = 100.0; // how far from the dial's middle a drop's light has come
uniform vec4 wave_at[WAVES]; // place on the dial's plane, how far it has come, strength
uniform vec4 wave_light[WAVES]; // color

const float LENS = 0.05; // radius of a beam where it starts

// Where a pixel is on the dial's plane, in dial radii.
vec2 rig_spot(vec2 screen_uv, vec2 viewport) {
	return (screen_uv - 0.5) * vec2(viewport.x / viewport.y, -1.0) * 2.34;
}

// Light of the hits on the scenery at a spot.
vec3 rig_wash(vec2 p) {
	vec3 sum = vec3(0.0);
	for (int i = 0; i < WAVES; i++) {
		vec4 w = wave_at[i];
		if (w.w < 0.004) {
			continue;
		}
		float d = distance(p, w.xy);
		float behind = smoothstep(w.z + 0.10, w.z - 0.45, d);
		float ring = exp(-pow((d - w.z) / 0.16, 2.0));
		sum += wave_light[i].rgb * w.w * (behind * exp(-d * d * 0.62) + ring * 0.8 * exp(-d * d * 0.16));
	}
	return 1.25 * (1.0 - exp(-sum));
}

// The level's own light at a spot, a drop's light racing outwards.
float rig_house(vec2 p) {
	return house * smoothstep(house_front, house_front - 0.8, length(p));
}

float rig_smoke(vec3 p) {
	p += vec3(0.10, 0.17, 0.05) * smoke_time;
	float a = sin(p.x * 2.1 + 1.7 * sin(p.y * 1.3 + p.z)) + sin(p.y * 2.7 + 1.9 * sin(p.z * 1.1 - p.x * 1.6));
	float b = sin(p.x * 5.3 - 2.0 * sin(p.y * 3.1 + smoke_time * 0.2)) * sin(p.y * 4.7 + p.z * 3.9);
	return clamp(0.62 + 0.20 * a + 0.16 * b, 0.12, 1.2);
}

// Light scattered towards the eye along a ray, up to `far` away. `pixel` is the size of a
// pixel one unit away. The ray must have unit length.
vec3 rig_air(vec3 eye, vec3 ray, float far, float pixel) {
	vec3 sum = vec3(0.0);
	for (int i = 0; i < HEADS; i++) {
		vec3 light = head_light[i].rgb;
		if (light.r + light.g + light.b < 0.003) {
			continue;
		}
		vec3 from = eye - head_at[i].xyz;
		vec3 way = head_way[i].xyz;
		float slope = head_at[i].w;
		// Where the ray and the middle of the beam come closest
		float b = dot(ray, way);
		float e = dot(way, from);
		float f = dot(ray, from);
		float across = max(1.0 - b * b, 0.03);
		float s = clamp((e - b * f) / across, 0.0, head_way[i].w);
		float t = max(b * s - f, 0.0);
		s = clamp(e + b * min(t, far), 0.0, head_way[i].w);
		float r = LENS + s * slope;
		vec3 off = from + ray * t - way * s;
		float q = dot(off, off) / (r * r);
		float in_front = smoothstep(-r, r, far - t);
		float core_ = sqrt(max(1.0 - q, 0.0)) * 0.55 + 0.75 * exp(-q * 7.0);
		float glare = 0.8 + 0.4 * pow(max(-b, 0.0), 3.0); // brighter when it points at us
		float strength_ = core_ * LENS / r / sqrt(across) * exp(-s * 0.10) * smoothstep(head_way[i].w, head_way[i].w * 0.55, s);
		sum += light * strength_ * glare * beam_share * rig_smoke(way * s + head_at[i].xyz + off) * in_front;
		// The lamp itself
		float near = max(-f, 0.0);
		vec3 lamp = from + ray * near;
		sum += light * 0.9 * exp(-dot(lamp, lamp) / 0.0045) * (0.25 + 0.75 * max(-b, 0.0)) * step(near, far + 0.05);
	}
	for (int i = 0; i < FANS; i++) {
		vec3 light = fan_light[i].rgb;
		if (light.r + light.g + light.b < 0.003) {
			continue;
		}
		vec3 flat_way = cross(fan_way[i].xyz, fan_side[i].xyz);
		float toward = dot(ray, flat_way);
		if (abs(toward) < 0.004) {
			continue;
		}
		float t = dot(fan_at[i].xyz - eye, flat_way) / toward;
		if (t < 0.0 || t > far) {
			continue;
		}
		vec3 p = eye + ray * t - fan_at[i].xyz;
		float away = length(p);
		float angle = atan(dot(p, fan_side[i].xyz), dot(p, fan_way[i].xyz)) / fan_at[i].w;
		if (abs(angle) > 1.0) {
			continue;
		}
		float count = fan_way[i].w;
		float ray_at = (angle * 0.5 + 0.5) * count;
		float off = abs(fract(ray_at) - 0.5) * 2.0 * fan_at[i].w / count * away;
		float thick = max(pixel * t, 0.0035);
		float line = smoothstep(thick * 1.6, thick * 0.3, off) + 0.16 * exp(-off * off / 0.0006);
		float film = 0.07 / (0.6 + away); // the thin sheet between the rays
		float edge_on = min(1.0 / abs(toward), 3.0);
		sum += light * (line * 0.55 + film * edge_on) * rig_smoke(p * 1.7 + 3.0) * exp(-away * 0.16) * smoothstep(0.05, 0.5, away);
	}
	return sum * haze;
}

// Light landing on a surface that Godot doesn't light itself. Lit materials get the same
// from the rig's real lamps.
vec3 rig_on(vec3 p, vec3 normal) {
	vec3 sum = vec3(0.0);
	for (int i = 0; i < HEADS; i++) {
		vec3 to = p - head_at[i].xyz;
		float s = dot(to, head_way[i].xyz);
		if (s <= 0.0) {
			continue;
		}
		float r = LENS + s * head_at[i].w;
		float q = length(to - head_way[i].xyz * s) / r;
		float landed = smoothstep(1.25, 0.55, q) + 0.22 * exp(-q * q * 0.35);
		sum += head_light[i].rgb * landed * max(dot(normal, -normalize(to)), 0.0) / (0.6 + 0.10 * s * s);
	}
	return sum;
}

// Adds light to a color without blowing it out: bright places have less room for more.
vec3 with_air(vec3 color, vec3 air) {
	return color + (1.0 - exp(-air)) * max(1.12 - color, 0.0);
}

// Light passing through a point in the air, for dust and dots.
vec3 rig_in(vec3 p) {
	vec3 sum = vec3(0.0);
	for (int i = 0; i < HEADS; i++) {
		vec3 to = p - head_at[i].xyz;
		float s = dot(to, head_way[i].xyz);
		if (s <= 0.0) {
			continue;
		}
		float r = LENS + s * head_at[i].w;
		vec3 off = to - head_way[i].xyz * s;
		float q = dot(off, off) / (r * r);
		sum += head_light[i].rgb * (exp(-q * 1.6) + 0.10 * exp(-q * 0.12)) / (0.5 + 0.35 * s);
	}
	for (int i = 0; i < FANS; i++) {
		vec3 to = p - fan_at[i].xyz;
		float off = dot(to, cross(fan_way[i].xyz, fan_side[i].xyz));
		float angle = atan(dot(to, fan_side[i].xyz), dot(to, fan_way[i].xyz)) / fan_at[i].w;
		sum += fan_light[i].rgb * exp(-off * off / 0.004) * step(abs(angle), 1.0) * 0.35;
	}
	return sum;
}

// The way from the eye through a point of the picture, for sheets that fill the view.
vec3 rig_ray(vec2 screen_uv, mat4 inverse_projection, mat4 inverse_view) {
	vec4 view = inverse_projection * vec4(screen_uv * 2.0 - 1.0, 0.5, 1.0);
	return normalize((inverse_view * vec4(view.xyz / view.w, 0.0)).xyz);
}
