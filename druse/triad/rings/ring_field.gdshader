// The bars that come in to one deck's circle, on a sheet in the circles' plane. Each covers the
// third it comes from and shrinks towards the height at which it lands, between two lasers.
shader_type spatial;
render_mode unshaded, blend_premul_alpha, cull_disabled, depth_draw_never, depth_test_disabled, shadows_disabled;

const int MAX_NOTES = 20;
const int PLACES = 3;
uniform float x = 1.0;
uniform vec3 heights = vec3(-0.76, 0.0, 0.76);
uniform float land = 0.372;
uniform float far = 1.14;
uniform float half_angle = 0.99;
uniform float first_angle = 0.0;
uniform float shown = 0.0;
uniform float clock = 0.0;
uniform float kick = 0.0;
// height, middle angle, front radius, back radius (the same for a tap)
uniform vec4 notes[MAX_NOTES];
// opacity, 0 wasted to 1 alive, 1 while held (plus 2 if it is caught by turning alone),
// 1 for the next bar of this circle falling to 0
uniform vec4 looks[MAX_NOTES];
uniform int count = 0;
// Where the next bar lands: height, angle, brightness, how near it is
uniform vec4 pad = vec4(0.0);
uniform float eager = 0.0; // the next bar glows fully wherever it is, while both circles are turned
uniform float locked = 0.0; // the player's bar is there
uniform float struck = 0.0; // a bar was just caught there
uniform float wrong = 0.0; // a press or a bar just failed
uniform vec3 empty = vec3(0.0); // how clearly the empty circle shows at each height

uniform vec3 strike_color : source_color;
uniform vec3 block_inner : source_color;
uniform vec3 block_middle : source_color;
uniform vec3 block_outer : source_color;
uniform vec3 laser : source_color;
uniform vec3 laser_loose : source_color;
uniform vec3 accent : source_color;
uniform vec3 edge_light : source_color = vec3(1.0);
uniform vec3 wound : source_color = vec3(0.9, 0.1, 0.08);

varying vec2 p;

void vertex() {
	p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xy;
}

float fill(float d, float pixel) {
	return smoothstep(pixel * 0.7, -pixel * 0.7, d);
}

float apart(float a, float b) {
	return abs(mod(a - b + PI, TAU) - PI);
}

// Distance to the edge of a third, across it: negative inside.
float beside(vec2 q, float angle) {
	float over = apart(atan(q.y, q.x), angle) - half_angle;
	return sin(clamp(over, -1.5, 1.5)) * length(q);
}

void fragment() {
	float pixel = max(length(fwidth(p)) * 0.7, 1e-5);
	vec3 glow = vec3(0.0);
	// The world is a little darker around the circles, so that they and the bars stand out
	float aside = (p.x - x) / 0.62;
	float veil = 1.0 - 0.50 * exp(-aside * aside * aside * aside);

	// The three places a circle can be
	for (int i = 0; i < PLACES; i++) {
		vec2 q = p - vec2(x, heights[i]);
		float r = length(q);
		if (r > land + 0.1 || empty[i] < 0.01) {
			continue;
		}
		float ring = fill(abs(r - 0.29) - 0.0013, pixel);
		float turn = mod(atan(q.y, q.x) - first_angle, TAU / 3.0);
		float cut = sin(min(apart(turn, PI / 3.0), 1.5)) * r;
		ring = max(ring, fill(cut - 0.0014, pixel) * smoothstep(0.24, 0.245, r) * smoothstep(0.335, 0.33, r));
		glow += edge_light * ring * 0.42 * empty[i];
		veil *= 1.0 - 0.30 * empty[i] * fill(r - 0.29, pixel);
	}

	// The box in which the next bar has to be caught. It fills as the bar comes in.
	if (pad.z > 0.005) {
		vec2 q = p - vec2(x, pad.x);
		float r = length(q);
		float side = beside(q, pad.y);
		float d = max(side, abs(r - land) - 0.030);
		if (d < 0.25) {
			vec3 c = mix(mix(accent, laser, locked), wound, wrong);
			float frame = fill(abs(d) - mix(0.0032, 0.0056, pad.w), pixel) * pad.z;
			float body = fill(d, pixel) * pad.z;
			veil *= 1.0 - max(frame, body * 0.55);
			glow *= 1.0 - body * 0.6;
			glow += c * body * (0.16 + 0.42 * pad.w * pad.w);
			glow = mix(glow, mix(c, vec3(1.0), 0.55) * (0.95 + 0.8 * pad.w), frame);
			glow += c * exp(-max(d, 0.0) * 38.0) * (1.0 - body) * (0.12 + 0.34 * pad.w) * pad.z;
			glow += (strike_color + 0.3) * body * struck * 1.1;
		}
	}

	for (int i = count - 1; i >= 0; i--) { // the next bar is drawn last, over the others
		vec4 note = notes[i];
		vec4 look = looks[i];
		vec2 q = p - vec2(x, note.x);
		float r = length(q);
		if (r > note.w + 0.35 || r < land - 0.12) {
			continue;
		}
		float side = beside(q, note.y);
		if (side > 0.35) {
			continue;
		}
		float close = smoothstep(far, land, note.z);
		float seen = look.x;
		float alive = look.y;
		float free = step(1.5, look.z);
		float held = look.z - 2.0 * free;
		vec3 catch_color = mix(strike_color, laser, free);
		float hold = step(0.001, note.w - note.z);

		// A long bar: colored light between its front and its back
		if (hold > 0.5) {
			float d = max(side, max(note.z - r, r - note.w));
			float share = clamp((r - land) / (far - land), 0.0, 1.0);
			vec3 c = mix(mix(block_inner, block_middle, smoothstep(0.0, 0.35, share)), block_outer, 0.45 * smoothstep(0.3, 1.0, share));
			c = mix(vec3(dot(c, vec3(0.3, 0.5, 0.2))) * 0.35, c, alive);
			float in_ = fill(d, pixel) * seen;
			float streaks = 0.91 + 0.09 * sin(r * 46.0 + clock * 4.0) * sin(atan(q.y, q.x) * 9.0 + clock);
			float edge = smoothstep(0.026, 0.0, -d);
			veil *= 1.0 - 0.72 * in_;
			glow *= 1.0 - 0.60 * in_;
			glow += c * in_ * mix(0.55, 1.15, max(close, held)) * ((0.26 + 0.14 * close + 0.42 * held + 0.10 * kick) * streaks + edge * edge * (0.7 + 0.6 * held));
			glow += c * exp(-max(d, 0.0) * 26.0) * (1.0 - in_) * 0.20 * seen;
			// Its back end
			float back = fill(max(side, abs(r - note.w) - 0.006), pixel) * seen;
			glow = mix(glow, mix(c, vec3(1.0), 0.5) * mix(0.5, 1.2, max(close, held)), back);
			veil *= 1.0 - back;
		}

		// Its way to the circle lies in shade, so nothing behind competes with it
		float way = fill(max(side, max(land - r, r - note.z)), pixel);
		veil *= 1.0 - 0.42 * way * seen * alive * look.w;

		// The two lasers it slides along, clearest for the next bar
		float lane = smoothstep(land - 0.02, land, r) * smoothstep(note.w + 0.01, note.w - 0.01, r);
		float ray = abs(side);
		vec3 beam = mix(laser_loose, laser, alive);
		float strength = seen * look.w * (0.15 + 0.85 * close * close);
		float core = fill(ray - 0.0026, pixel) * lane * strength;
		veil *= 1.0 - core;
		glow = mix(glow, mix(beam, vec3(1.0), 0.45) * 1.5, core);
		glow += beam * (exp(-ray * 85.0) * 0.55 + exp(-ray * 24.0) * 0.12) * lane * strength * (1.0 - core);

		// The bar itself, which has to be caught on the beat
		// One that got away breaks into blocks that drift apart and go out one by one
		float block = floor((mod(atan(q.y, q.x) - note.y + PI, TAU) - PI) * 11.0);
		float luck = fract(sin(block * 91.7 + note.y * 13.0) * 4375.5);
		float gone = (1.0 - alive) * (1.0 - clamp(seen / 0.8, 0.0, 1.0));
		// It glows more the nearer it is: the one to catch now burns, one that just appeared only smoulders
		float now = eager * free * step(0.9, look.w) * alive;
		float heat = max(max(pow(close, 1.9), held), now);
		float thick = mix(0.0115, 0.0240, heat);
		float d = max(side, abs(r - note.z + (luck - 0.3) * gone * 0.16) - thick * (1.0 - 0.4 * gone));
		vec3 c = mix(mix(vec3(0.20), wound * 0.7, luck), catch_color, alive);
		// A shadow around it sets it off against whatever is behind
		float shade = (0.80 * fill(d - 0.014, pixel) + 0.75 * exp(-max(d, 0.0) * 9.0)) * seen * alive;
		veil *= 1.0 - min(shade, 0.92);
		glow *= 1.0 - 0.75 * min(shade, 1.0) * (1.0 - fill(ray - 0.004, pixel));
		float bar = fill(d, pixel) * mix(step(gone, luck * 0.8 + 0.25) * min(seen * 1.6, 1.0), seen, alive);
		veil *= 1.0 - bar;
		float middle = smoothstep(-0.2 * thick, -0.9 * thick, d); // white-hot inside at the end
		// Yellow looks far brighter than pink, so all start from the same dim light
		float dim = min(0.13 / dot(c, vec3(0.2126, 0.7152, 0.0722)), 0.5);
		vec3 burning = mix(c, vec3(1.0), middle * heat * 0.8) * mix(dim, 2.9, heat);
		glow = mix(glow, mix(c * 1.1, burning, alive), bar);
		glow += c * (exp(-max(d, 0.0) * 30.0) * mix(0.03, 0.95, heat) + exp(-max(d, 0.0) * 9.0) * 0.36 * heat * heat) * (1.0 - bar) * seen * alive;
		// Its ends run on the lasers
		vec2 tip = vec2(ray, r - note.z);
		glow += mix(beam, vec3(1.0), 0.6) * exp(-length(tip) * 60.0) * 1.1 * seen * alive * strength;
	}
	ALBEDO = glow * shown;
	ALPHA = (1.0 - veil) * shown;
}
