// The forms of the cloth in this world: a hanging sheet that twists and flares, a tunnel around
// the view, a floor and ceiling of waves, and a slow spiral around the dial.

// Where threads across would join parts that don't belong together: at half of u, at thirds of v.
vec2 seams() {
	return forms.zw;
}

vec3 sheet(float u, float v) {
	float t = clock * 0.22;
	float waist = smoothstep(0.0, 0.52, u) * (1.0 - smoothstep(0.52, 0.86, u));
	float width = mix(3.3, 0.85, waist) + 0.9 * smoothstep(0.75, 1.0, u);
	float turn = 0.5 + u * (2.3 + 2.6 * swirl) + 0.35 * sin(t) + 0.10 * flow;
	float lay = smoothstep(0.62, 0.92, u); // the lower part lies down as a wave
	float across = v * width * (1.0 + 0.16 * folds(vec2(v * 2.0, u * 5.0 - flow * 0.12), t));
	vec3 hang = vec3(across * cos(turn), mix(2.7, -1.6, u), across * sin(turn) * 0.8);
	hang.x += 0.55 * sin(u * 3.4 + t * 1.7) - 0.2;
	hang.z += 0.5 * folds(vec2(v * 2.6 + 3.0, u * 4.0), t * 1.4);
	vec3 flat_ = vec3(v * 4.6, -1.0 - 0.25 * (u - 0.8), 2.6 - (u - 0.62) * 13.0);
	flat_.y += 0.30 * folds(vec2(v * 3.0, u * 14.0 - flow * 0.3), t * 2.0);
	return mix(hang, flat_, lay) + vec3(0.0, 0.0, -3.6);
}

vec3 tunnel(float u, float v) {
	float depth = u * 17.0;
	float t = clock * 0.3;
	float angle = v * PI + depth * (0.10 + 0.12 * swirl) + 0.12 * flow;
	float wrap = v * PI;
	float fold = sin(wrap * 3.0 + depth * 0.5 - flow * 0.35) * 0.5 + sin(wrap * 5.0 - depth * 0.8 - flow * 0.2 + t) * 0.3
		+ sin(wrap * 2.0 + depth * 1.3 - flow * 0.7) * 0.2;
	float r = 2.45 * (1.0 + 0.30 * fold);
	return vec3(cos(angle) * r * 1.25, sin(angle) * r, 0.6 - depth);
}

vec3 sea(float u, float v) {
	float up = fract(u * 2.0) ; // two sheets: floor, then ceiling
	float roof = step(0.5, u);
	float t = clock * 0.5;
	vec3 p = vec3(v * 8.5, 0.0, 1.2 - up * 17.0);
	float swell = folds(vec2(p.x * 0.55, p.z * 0.6 + flow * 0.45), t);
	p.y = -1.25 + 0.42 * swell;
	p.y *= 1.0 - 2.15 * roof;
	return p;
}

vec3 spiral(float u, float v) {
	float r = 1.25 + 2.7 * pow(u, 0.8);
	float arm = floor((v * 0.5 + 0.5) * 3.0);
	float along = fract((v * 0.5 + 0.5) * 3.0) - 0.5;
	float angle = arm * TAU / 3.0 + r * 1.15 + along * abs(along) * 5.6 - 0.10 * flow * 3.0 / r;
	float lift = 0.45 * folds(vec2(angle * 2.0, r * 2.0), clock * 0.5);
	return vec3(cos(angle) * r * 1.2, sin(angle) * r * 0.92 + lift * 0.4, -2.0 + lift * 1.6 - 0.5 * r);
}

vec3 cloth(float u, float v) {
	vec3 p = vec3(0.0);
	if (forms.x > 0.001) p += sheet(u, v) * forms.x;
	if (forms.y > 0.001) p += tunnel(u, v) * forms.y;
	if (forms.z > 0.001) p += sea(u, v) * forms.z;
	if (forms.w > 0.001) p += spiral(u, v) * forms.w;
	return p;
}
