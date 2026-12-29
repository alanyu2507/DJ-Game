// The forms of the cloth in this world, all about falling and being thrown up: curtains that come
// down, three strands that wind around the middle, a well that everything sinks into, and a fountain.

// Where threads across would join parts that don't belong together: at half of u, at thirds of v.
vec2 seams() {
	return vec2(0.0, forms.x + forms.y);
}

// Three curtains, one behind the other
vec3 veil(float u, float v) {
	float t = clock * 0.20;
	float layer = floor((v * 0.5 + 0.5) * 3.0);
	float x = (fract((v * 0.5 + 0.5) * 3.0) - 0.5) * (8.4 + 1.8 * layer);
	vec3 p = vec3(x, mix(2.9, -2.6, u) * (1.0 + 0.16 * layer), -3.0 - 1.4 * layer);
	p.z += 0.75 * folds(vec2(x * 0.8 + layer * 3.0, u * 1.2 + 0.05 * flow), t);
	p.x += 0.35 * folds(vec2(u * 2.6 - flow * 0.10, x * 0.5 + layer * 5.0), t);
	return p;
}

// One strand for each third of a circle
vec3 strands(float u, float v) {
	float strand = floor((v * 0.5 + 0.5) * 3.0);
	float along = fract((v * 0.5 + 0.5) * 3.0) - 0.5;
	float y = mix(3.2, -3.2, u);
	float angle = strand * TAU / 3.0 + y * (0.75 + 0.9 * swirl) + 0.14 * flow + along * 1.25;
	float r = (2.1 + 0.30 * sin(y * 2.0 + flow * 0.5)) * (1.0 - 0.30 * swirl);
	return vec3(cos(angle) * r * 1.35, y, sin(angle) * r * 0.75 - 3.4);
}

vec3 well(float u, float v) {
	float r = 0.30 + 7.0 * u;
	float angle = v * PI + 0.06 * flow + 1.6 * (1.0 + swirl) / (r + 0.5);
	float y = -1.05 - 1.1 / (0.45 * r * r + 0.5);
	y += 0.20 * sin(r * 2.4 - flow * PI * 0.5) * exp(-r * 0.18) + 0.10 * folds(vec2(angle * 2.0, r), clock * 0.3);
	return vec3(cos(angle) * r * 1.15, y, sin(angle) * r * 0.8 - 4.6);
}

vec3 fountain(float u, float v) {
	float t = clock * 0.25;
	float angle = v * PI + 0.05 * flow;
	float petal = cos(angle * 3.0 + 0.10 * flow);
	float reach = 3.1 + 0.9 * petal + 0.6 * sin(angle * 7.0 + t);
	float high = 4.3 + 0.7 * petal + 0.5 * sin(angle * 5.0 - t * 1.3);
	float r = 0.16 + reach * u;
	float y = -2.3 + high * 3.2 * u * (1.12 - u);
	r += 0.10 * folds(vec2(angle * 3.0, u * 5.0 - flow * 0.4), t);
	return vec3(cos(angle) * r * 1.3, y, sin(angle) * r * 0.62 - 3.3);
}

vec3 cloth(float u, float v) {
	vec3 p = vec3(0.0);
	if (forms.x > 0.001) p += veil(u, v) * forms.x;
	if (forms.y > 0.001) p += strands(u, v) * forms.y;
	if (forms.z > 0.001) p += well(u, v) * forms.z;
	if (forms.w > 0.001) p += fountain(u, v) * forms.w;
	return p;
}
