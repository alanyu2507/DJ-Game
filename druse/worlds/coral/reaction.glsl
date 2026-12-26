#[compute]
#version 450
// One step of a Gray-Scott reaction: two chemicals that feed on each other and draw
// branching stripes, like a fan coral. They spread faster away from the dial's middle, so
// the stripes run outwards.
//
// The picture spans the screen. Places are in dial radii, y up.

layout(local_size_x = 8, local_size_y = 8) in;
layout(rg16f, set = 0, binding = 0) uniform restrict readonly image2D from;
layout(rg16f, set = 1, binding = 0) uniform restrict writeonly image2D to;

layout(push_constant, std430) uniform Now {
	vec4 left; // how far out the stripes may grow along each deck, bass to air
	vec4 right;
	vec4 seeds; // where a strike landed: left xy, right xy
	vec2 seed_power;
	float ripple; // radius of the ring sent out by the last kick
	float ripple_power;
	vec2 half_size;
	float feed;
	float start; // 1 on the very first step
} now;

const float RIM_FROM = 0.6108652;
const float RIM_SPAN = 1.9198622;

float reach(vec2 p) {
	float s = clamp((atan(abs(p.x), -p.y) - RIM_FROM) / RIM_SPAN, 0.0, 1.0) * 4.0 - 0.5;
	vec4 side = p.x < 0.0 ? now.left : now.right;
	int i = int(clamp(floor(s), 0.0, 2.0));
	float mine = mix(side[i], side[i + 1], smoothstep(0.0, 1.0, s - float(i)));
	// straight up and down both decks meet
	float other = p.x < 0.0 ? (p.y < 0.0 ? now.right.x : now.right.w) : (p.y < 0.0 ? now.left.x : now.left.w);
	return mix(mix(mine, other, 0.5), mine, smoothstep(0.0, 0.35, abs(p.x)));
}

void main() {
	ivec2 size = imageSize(from);
	ivec2 at = ivec2(gl_GlobalInvocationID.xy);
	if (at.x >= size.x || at.y >= size.y) {
		return;
	}
	vec2 p = ((vec2(at) + 0.5) / vec2(size) * 2.0 - 1.0) * vec2(1.0, -1.0) * now.half_size;
	float r = length(p);
	if (now.start > 0.5) {
		float grain = fract(sin(dot(vec2(at / 6), vec2(12.9898, 78.233))) * 43758.5453);
		imageStore(to, ivec2(at), vec4(1.0, grain > 0.85 ? 0.5 : 0.0, 0.0, 0.0));
		return;
	}
	vec2 v[9];
	for (int i = 0; i < 9; i++) {
		v[i] = imageLoad(from, clamp(at + ivec2(i % 3 - 1, i / 3 - 1), ivec2(0), size - 1)).rg;
	}
	vec2 c = v[4];
	vec2 xx = v[3] + v[5] - 2.0 * c;
	vec2 yy = v[1] + v[7] - 2.0 * c;
	vec2 xy = (v[8] + v[0] - v[2] - v[6]) * 0.25;
	vec2 out_ = p / max(r, 1e-3) * vec2(1.0, -1.0);
	vec2 along = xx * out_.x * out_.x + yy * out_.y * out_.y + 2.0 * xy * out_.x * out_.y;
	vec2 across = xx + yy - along;
	vec2 spread = vec2(0.16, 0.08) * (along * 1.7 + across * 0.4);

	float outside = smoothstep(-0.05, 0.14, r - reach(p));
	float from_ring = (r - now.ripple) / 0.10;
	float ring = exp(-from_ring * from_ring) * now.ripple_power;
	float feed = now.feed + 0.012 * ring;
	float kill = 0.0615 + 0.010 * outside - 0.0020 * ring;
	float eaten = c.r * c.g * c.g;
	vec2 next = c + spread + vec2(-eaten + feed * (1.0 - c.r), eaten - (feed + kill) * c.g);
	next.g += now.seed_power.x * 0.12 * smoothstep(0.10, 0.04, distance(p, now.seeds.xy));
	next.g += now.seed_power.y * 0.12 * smoothstep(0.10, 0.04, distance(p, now.seeds.zw));
	// a slow trickle from under the dial, so the reef can always come back
	next.g = max(next.g, 0.26 * smoothstep(0.70, 0.66, r) * step(0.6, sin(atan(p.x, p.y) * 46.0)));
	imageStore(to, at, vec4(clamp(next, 0.0, 1.0), 0.0, 0.0));
}
