// The light around a circle: flames of the song that reach further out with every bar caught in a
// row, motes that circle it, a tail behind the bar when it turns, and echoes of the disc when it
// moves up or down. At the peak of a long run a rosette opens around it.
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;

uniform float clock = 0.0;
uniform float shown = 0.0;
uniform float kick = 0.0;
uniform vec4 voices = vec4(0.0); // bass, drums, chords and voice
uniform float heard = 0.0;
uniform float heat = 0.0; // 0 to 1, bars caught in a row
uniform float bar_angle = 0.0;
uniform float half_angle = 0.99;
uniform float tail = 0.0; // how far the light lags behind the bar, in radians
uniform vec2 echoes = vec2(0.0); // how far below or above the disc its echoes still are
uniform float boost = 1.0; // more in a chorus
uniform float bloom = 0.0; // 1 when a rosette opens, falling to 0
uniform vec3 hue : source_color = vec3(1.0);
uniform vec3 laser : source_color = vec3(1.0);
uniform vec3 strike_color : source_color = vec3(1.0);

const float RADIUS = 0.29;
const float BAR = 0.302;

varying vec2 p;

void vertex() {
	p = VERTEX.xy;
}

float hash(vec2 q) {
	return fract(sin(dot(q, vec2(127.1, 311.7))) * 43758.5453);
}

// Noise that closes around the circle after `around` cells
float noise(vec2 q, float around) {
	vec2 cell = floor(q);
	vec2 f = fract(q);
	f = f * f * (3.0 - 2.0 * f);
	float a = mod(cell.x, around);
	float b = mod(cell.x + 1.0, around);
	return mix(mix(hash(vec2(a, cell.y)), hash(vec2(b, cell.y)), f.x), mix(hash(vec2(a, cell.y + 1.0)), hash(vec2(b, cell.y + 1.0)), f.x), f.y);
}

void fragment() {
	float r = length(p);
	float out_ = r - BAR;
	float angle = atan(p.y, p.x);
	float around = angle / TAU + 0.5;
	vec3 glow = vec3(0.0);

	// Flames
	if (out_ > -0.02 && out_ < 0.6) {
		float reach = 0.030 + 0.050 * heard + 0.115 * heat;
		float tongues = noise(vec2(around * 14.0, out_ * 9.0 - clock * 0.9), 14.0) * 0.6 + noise(vec2(around * 38.0, out_ * 16.0 - clock * 2.3), 38.0) * 0.4;
		float flame = exp(-max(out_, 0.0) / (reach * (0.25 + 1.5 * tongues * tongues)));
		glow += mix(hue, laser, clamp(out_ * 5.0, 0.0, 1.0) * 0.8) * flame * (0.10 + 0.16 * heard + 0.32 * heat) * smoothstep(-0.02, 0.0, out_);
		// Rays of the voice
		float ray = noise(vec2(around * 90.0, clock * 0.8), 90.0);
		glow += hue * pow(ray, 5.0) * exp(-max(out_, 0.0) * 9.0) * voices.w * (0.18 + 0.45 * heat) * step(0.0, out_);
	}

	// Motes on three orbits, one more orbit for each third of the heat
	for (int i = 0; i < 3; i++) {
		float there = clamp(heat * 3.2 - float(i), 0.0, 1.0);
		if (there <= 0.0) {
			break;
		}
		float many = 9.0 + 5.0 * float(i);
		float way = i == 1 ? -1.0 : 1.0;
		float turned = around * many + way * clock * (0.9 + 0.35 * float(i));
		float cell = mod(floor(turned), many);
		float luck = hash(vec2(cell, float(i) + 5.0));
		float orbit = RADIUS + 0.115 + 0.055 * float(i) + 0.018 * sin(clock * 1.3 + luck * TAU) + 0.02 * kick * heard;
		float aside = (fract(turned) - 0.3 - 0.4 * luck) / many * TAU * r;
		float behind = max(aside * way, 0.0); // each draws a short tail
		vec2 to = vec2(mix(aside, behind * 0.22, step(0.001, behind)), r - orbit);
		float mote = exp(-dot(to, to) * 26000.0) * 1.2 + exp(-length(to) * 95.0) * 0.30;
		glow += mix(laser, vec3(1.0), 0.45) * mote * there * (0.35 + 0.65 * luck) * (0.7 + 0.6 * heard);
	}

	// The tail of the bar when it turns
	if (abs(tail) > 0.01) {
		float back = mod((bar_angle - angle) * sign(tail) + PI, TAU) - PI; // from the bar's middle, against its way
		float long = abs(tail) + half_angle;
		float along = clamp(1.0 - (back + half_angle) / (long + half_angle), 0.0, 1.0);
		float within = step(-half_angle, back) * step(back, long);
		float band = exp(-abs(out_ - 0.012) * 48.0) + 0.55 * smoothstep(0.006, 0.0, abs(fract(out_ * 34.0) - 0.5) / 34.0) * smoothstep(0.10, 0.0, abs(out_ - 0.02));
		glow += mix(laser, vec3(1.0), 0.35 * along) * band * along * along * within * min(abs(tail) * 2.0, 1.0) * 0.85;
	}

	// Echoes when it moves up or down
	for (int i = 0; i < 2; i++) {
		float far = echoes[i];
		if (abs(far) > 0.01) {
			float d = abs(length(p - vec2(0.0, far)) - RADIUS);
			glow += mix(hue, laser, 0.5) * (exp(-d * 260.0) * 0.8 + exp(-d * 45.0) * 0.16) * min(abs(far) * 5.0, 1.0) * (0.8 - 0.3 * float(i));
		}
	}

	// The rosette
	if (bloom > 0.01) {
		float open = 1.0 - bloom * bloom;
		float leaf = 0.0;
		for (int i = 0; i < 3; i++) {
			float size = (0.34 + 0.13 * float(i)) + (0.18 + 0.14 * float(i)) * open;
			float edge = size + 0.055 * open * cos(angle * (9.0 + 3.0 * float(i)) + clock * (0.8 - 0.8 * float(i)));
			leaf += exp(-abs(r - edge) * 210.0) + 0.22 * exp(-abs(r - edge) * 34.0);
		}
		glow += mix(strike_color, laser, 0.5 + 0.5 * sin(angle * 3.0 + clock)) * leaf * bloom * 0.60;
	}
	// In a chorus a wide, soft glow on top: thin lights that got this strong would flicker
	float more = boost - 1.0;
	glow *= 1.0 + 0.15 * more;
	glow += mix(hue, laser, clamp(out_ * 3.0, 0.0, 1.0)) * exp(-max(out_, 0.0) * 5.5) * smoothstep(-0.02, 0.01, out_) * more * (0.10 + 0.10 * heard);
	ALBEDO = glow * shown;
}
