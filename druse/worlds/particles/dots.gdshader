// The dots: up to a million points on the cloth, thrown off it as colored dust.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, depth_test_disabled, shadows_disabled, fog_disabled, cull_disabled;

#include "motion.gdshaderinc"
#include "../../stage/light_rig.gdshaderinc"

uniform float brightness = 1.0;
uniform float drop = 0.0;
uniform float share = 1.0; // makes up for fewer dots at lower detail
uniform vec3 white : source_color = vec3(0.92, 0.95, 1.0);
uniform vec3 gold : source_color = vec3(1.0, 0.72, 0.36);
uniform vec3 blue : source_color = vec3(0.50, 0.74, 1.0);
uniform vec3 violet : source_color = vec3(0.50, 0.36, 1.0);
uniform float focus = 8.5;
instance uniform float batch = 0.0;

varying vec3 tint;
varying flat float soft;

void vertex() {
	float id = float(VERTEX_ID);
	vec3 r = hash3(vec2(mod(id, 1024.0) + 0.5, floor(id / 1024.0) + batch * 311.0 + 0.5));
	vec3 q = hash3(vec2(floor(id / 1024.0) + 71.5, mod(id, 1024.0) + batch * 173.0 + 9.5));
	float seed = q.x;
	// Most dots sit in rows like the weave of the cloth; the rest anywhere.
	float u = r.x;
	float v = r.y * 2.0 - 1.0;
	if (q.y < 0.72) {
		float rows = 230.0;
		u = (floor(u * rows) + 0.5) / rows;
		v = (floor((v * 0.5 + 0.5) * 420.0) + 0.5) / 210.0 - 1.0;
	}
	float loose = dusty(u, v, seed);
	vec3 p = cloth(u, v);
	float light;
	p = shaken(p, light);
	vec4 h = heard(p.x);

	// Dust drifts off, further for a few, and is thrown out by the drop.
	float far = pow(r.z, 3.0);
	float t = clock * 0.35;
	vec3 w = p * 0.9;
	vec3 drift = vec3(sin(w.y * 1.7 + t + q.z * 5.0) + 0.5 * sin(w.z * 3.1 - t * 1.6),
		sin(w.z * 1.5 - t * 0.8 + q.z * 4.0) + 0.5 * sin(w.x * 2.9 + t),
		sin(w.x * 1.3 + t * 1.1 + q.z * 6.0) + 0.5 * sin(w.y * 3.3 + t * 1.4));
	vec3 scatter = (q - 0.5) * vec3(2.6, 2.0, 2.2);
	p += loose * (drift * (0.16 + 0.5 * far) + scatter * (0.06 + 0.95 * far) * (0.7 + 0.5 * h.w));
	vec2 away = p.xy + (q.xy - 0.5) * 0.7;
	p += loose * burst * vec3(normalize(away + 1e-3) * (0.3 + 2.9 * r.z * (0.45 + 0.55 * folds(vec2(atan(away.y, away.x) * 3.0, seed * 0.6), 1.0))), 1.8 * (q.z - 0.35));

	vec4 view = VIEW_MATRIX * vec4(p, 1.0);
	POSITION = PROJECTION_MATRIX * view;
	float distance_ = max(-view.z, 0.05);
	float pixels = VIEWPORT_SIZE.y / 1080.0;
	float size = (1.0 + 1.3 * pow(q.z, 6.0)) * 12.5 / distance_;
	float blur = abs(distance_ - focus) / distance_ * 5.0 * (0.35 + loose * 1.0);
	blur = min(blur, 15.0);
	float wide = size + blur;
	float real = max(wide * pixels, 1.4);
	POINT_SIZE = real + 1.0;
	soft = clamp(blur / 5.0, 0.0, 1.0);
	float dim = (size * size) / (wide * wide) * min((wide * pixels * wide * pixels) / (real * real), 1.0);
	dim = mix(dim, sqrt(dim), 0.35);

	// Color lies in clouds through the dust and wakes with the chords.
	float c1 = 0.5 + 0.5 * folds(p.xy * 1.1 + 4.0, t * 0.5);
	float c2 = 0.5 + 0.5 * folds(p.yx * 1.4 - 2.0, 3.0 - t * 0.4);
	vec3 hue = mix(blue, violet, smoothstep(0.35, 0.75, c1));
	hue = mix(hue, gold, smoothstep(0.60, 0.80, c2));
	float stain = max(loose * (0.35 + 0.65 * h.z), drop * 0.75);
	tint = mix(white, hue * 1.5, clamp(stain, 0.0, 1.0));
	tint = mix(tint, gold * 1.6, clamp(light - 0.7, 0.0, 0.7));

	float twinkle = 0.65 + 0.35 * sin(clock * (2.0 + 5.0 * q.x) + q.y * 40.0);
	float level = 0.30 + 0.35 * max(h.x, h.z) + light * 0.8 + loose * (0.10 + 0.7 * h.w * twinkle);
	level += drop * (0.28 + 0.85 * loose);
	// Dust gathers in veins with dark between them.
	float vein = 1.0 - abs(folds(p.xy * 1.5 + vec2(p.z * 0.5, 9.0), t));
	level *= mix(1.0, 0.12 + 2.2 * pow(clamp(vein, 0.0, 1.0), 5.0), loose);
	level *= mix(1.0, 0.25 + 2.2 * pow(q.y, 5.0), loose);
	float edge = smoothstep(0.0, 0.05, u) * smoothstep(1.0, 0.93, u);
	float near = smoothstep(0.7, 2.2, distance_);
	float mist = exp(-max(distance_ - 6.0, 0.0) * 0.085);
	// The cloth itself is threads until it loosens, so its dots start faint.
	float cover = mix(0.50, 1.0, loose);
	// In the dark between the beams dots are faint; a beam wakes every dot it passes through.
	// Not so much at a drop, when all lamps are on: thousands of bright moving dots flicker.
	vec3 shone = rig_in(p) * mix(1.0, 0.10, drop);
	// Rings of the beat push the lit dots but hardly brighten them: that would flash.
	float steady = mix(0.42, 0.80 * mix(1.0, 0.12 + 2.2 * pow(clamp(vein, 0.0, 1.0), 5.0), 0.7) * (0.35 + 1.6 * pow(q.y, 4.0)), loose) + 0.10 * light;
	tint = tint * level * mix(0.16, 0.10, loose) + shone * (0.6 + 0.5 * tint) * steady * (1.5 + 0.8 * loose);
	tint *= brightness * mix(share, pow(share, 0.45), drop) * dim * edge * near * mist * cover;
	if (dot(tint, vec3(1.0)) < 0.003) {
		POSITION = vec4(2.0, 2.0, 2.0, 1.0);
	}
}

void fragment() {
	float d = length(POINT_COORD - 0.5) * 2.0;
	float disc = mix(smoothstep(1.0, 0.45, d), smoothstep(1.0, 0.75, d) * (0.75 + 0.35 * d * d), soft);
	ALBEDO = tint * disc;
	ALPHA = 1.0;
}
