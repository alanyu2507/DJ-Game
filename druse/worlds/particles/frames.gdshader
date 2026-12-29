// The wireframe: nested rectangles in perspective and the rails that join them. A tall box
// around the dial that opens into an endless corridor.
// VERTEX.xy is a corner (-1 or 1), VERTEX.z the frame's number (or both rail ends),
// CUSTOM0 the same for the other end, UV2.x the side of the line, UV2.y 1 for rails.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, depth_test_disabled, shadows_disabled, fog_disabled, cull_disabled;

uniform float beat = 0.0;
uniform float clock = 0.0;
uniform float energy[8];
uniform float travel = 0.0; // frames passed
uniform float open = 0.0; // 0 tall box, 1 corridor
uniform float twist = 0.0; // each frame turned a little more than the last
uniform float brightness = 1.0;
uniform float frames = 26.0;
uniform vec2 box = vec2(1.52, 2.05); // half the size of a frame, closed and as a corridor
uniform vec2 corridor = vec2(2.75, 1.62);
uniform vec3 white : source_color = vec3(0.86, 0.90, 1.0);
uniform vec3 violet : source_color = vec3(0.46, 0.36, 1.0);

varying vec3 tint;
varying float side;
varying float half_width;

vec3 corner(vec3 c, out float index) {
	index = c.z - fract(travel);
	float gap = mix(0.17, 1.25, open);
	float depth = index * gap;
	vec2 size = mix(box, corridor, open);
	float kick = exp(-fract(max(beat, 0.0)) * 3.0) * max(energy[1], energy[5]);
	depth *= 1.0 + 0.10 * kick * (1.0 - open);
	vec2 p = c.xy * size;
	float angle = twist * index;
	p = mat2(vec2(cos(angle), sin(angle)), vec2(-sin(angle), cos(angle))) * p;
	return vec3(p, mix(-0.6, 1.4, open) - depth);
}

void vertex() {
	float i0;
	float i1;
	vec3 p = corner(VERTEX, i0);
	vec3 q = corner(CUSTOM0.xyz, i1);
	vec4 view = VIEW_MATRIX * vec4(p, 1.0);
	vec4 other = VIEW_MATRIX * vec4(q, 1.0);
	vec4 a = PROJECTION_MATRIX * view;
	vec4 b = PROJECTION_MATRIX * other;
	vec2 way = (b.xy / max(b.w, 0.05) - a.xy / max(a.w, 0.05)) * VIEWPORT_SIZE;
	way = way / max(length(way), 1e-4);
	float pixels = VIEWPORT_SIZE.y / 1080.0;
	float width = clamp(7.0 / max(-view.z, 0.1), 0.6, 1.6) * pixels;
	half_width = width * 0.5 + 0.7;
	side = UV2.x * half_width;
	a.xy += vec2(-way.y, way.x) * side * 2.0 / VIEWPORT_SIZE * a.w * UV.x;
	POSITION = a;

	float number = i0 + floor(travel) + fract(travel);
	float drums = max(energy[1], energy[5]);
	// Light runs down the corridor, one frame after another, instead of all flashing at once.
	float chase = exp(-abs(i0 - fract(max(beat, 0.0)) * mix(12.0, 16.0, open)) * 0.55) * drums;
	float bar = step(mod(round(number), 4.0), 0.5);
	float level = mix(0.34, 0.20, open) + 0.22 * bar + 1.0 * chase;
	level *= smoothstep(-1.0, 0.6, i0) * smoothstep(frames - 1.0, frames * 0.5, i0);
	level *= mix(1.0, smoothstep(9.0, 7.0, i0), 1.0 - open);
	if (UV2.y > 0.5) {
		level = (0.30 + 0.25 * drums) * mix(1.0, 0.5, open) * step(twist * twist, 0.0005);
		level *= 1.0 - smoothstep(0.0, 24.0, i0) * 0.8;
	}
	level *= exp(-max(-view.z - 6.0, 0.0) * 0.07);
	tint = mix(white, violet * 1.6, clamp(chase * 0.5 * open + 0.4 * open * bar, 0.0, 1.0)) * level * brightness;
}

void fragment() {
	ALBEDO = tint * smoothstep(half_width, half_width - 1.3, abs(side));
	ALPHA = 1.0;
}
