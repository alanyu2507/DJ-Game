// The studio's paper sweep. Far behind everything, always fills the view.
shader_type spatial;
render_mode unshaded, shadows_disabled, fog_disabled;

#include "light_rig.gdshaderinc"

uniform vec3 top : source_color = vec3(0.635, 0.64, 0.69);
uniform vec3 middle : source_color = vec3(0.725, 0.72, 0.77);
uniform vec3 bottom : source_color = vec3(0.715, 0.69, 0.75);
uniform vec3 shade : source_color = vec3(1.0); // the studio's light turned down
uniform vec2 pool = vec2(0.18, 0.60); // where light gathers on the paper
uniform vec3 pool_color : source_color = vec3(0.86, 0.86, 0.885);

varying vec3 world;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float grain(vec2 p) {
	return fract(52.9829189 * fract(dot(p, vec2(0.06711056, 0.00583715))));
}

void fragment() {
	vec2 p = SCREEN_UV;
	vec3 c = mix(top, middle, smoothstep(0.0, 0.55, p.y));
	c = mix(c, bottom, smoothstep(0.5, 1.0, p.y));
	c = mix(c, pool_color, 0.75 * exp(-dot((p - pool) * vec2(1.5, 1.9), (p - pool) * vec2(1.5, 1.9)) * 5.0));
	c *= 1.0 - 0.22 * smoothstep(0.35, 0.85, distance(p, vec2(0.45, 0.55)));
	vec2 spot_ = rig_spot(SCREEN_UV, VIEWPORT_SIZE);
	c *= shade * rig_house(spot_) + rig_wash(spot_) * 0.75;
	vec3 eye = CAMERA_POSITION_WORLD;
	vec3 ray = world - eye;
	float far = length(ray);
	c = with_air(c, rig_on(world, vec3(0.0, 0.0, 1.0)) * 0.35);
	c = with_air(c, rig_air(eye, ray / far, far, 2.0 / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y)));
	ALBEDO = c + (grain(FRAGCOORD.xy) - 0.5) / 255.0;
}
