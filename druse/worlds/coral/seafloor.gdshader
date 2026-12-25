// Everything far behind the coral: deep water, the living fan pattern (reaction.glsl) in
// stippled blue, a fine grid and rings of sound.
shader_type spatial;
render_mode unshaded, shadows_disabled, fog_disabled;

#include "scan.gdshaderinc"
#include "../../stage/light_rig.gdshaderinc"

uniform sampler2D pattern : repeat_disable, filter_linear;
uniform vec2 half_size = vec2(2.08, 1.17); // of the picture, in dial radii
uniform vec3 deep : source_color = vec3(0.004, 0.006, 0.040);
uniform vec3 water : source_color = vec3(0.010, 0.030, 0.150);
uniform vec3 left_color : source_color = vec3(0.10, 0.62, 0.80);
uniform vec3 right_color : source_color = vec3(0.10, 0.24, 0.95);
uniform float clock = 0.0;
uniform float kick = 0.0;
uniform float drop = 0.0;
uniform float build = 0.0;
uniform float energy[8];
uniform float day = 1.0;
uniform vec2 slip; // sideways jump of the band around the scan line

void fragment() {
	vec2 uv = SCREEN_UV;
	float band = step(abs(uv.y - scan - 0.05), 0.05);
	uv.x += slip.x * band;
	vec2 p = (uv - 0.5) * vec2(2.0, -2.0) * half_size;
	float r = length(p);
	float side = smoothstep(-0.6, 0.6, p.x);
	int look = look_at(SCREEN_UV);

	vec2 texel = 1.0 / vec2(textureSize(pattern, 0));
	vec2 chem = texture(pattern, uv).rg;
	float v = chem.g;
	float vx = texture(pattern, uv + vec2(texel.x, 0.0)).g - texture(pattern, uv - vec2(texel.x, 0.0)).g;
	float vy = texture(pattern, uv + vec2(0.0, texel.y)).g - texture(pattern, uv - vec2(0.0, texel.y)).g;
	float soft = fwidth(v) + 1e-4;
	float body = smoothstep(0.17 - soft, 0.17 + soft, v);
	float lit = clamp(0.55 + (vy - vx) * 2.2, 0.0, 1.3);

	vec3 color = mix(water, deep, smoothstep(0.3, 1.9, r));
	color += water * 1.6 * exp(-r * r * 0.9) * (0.35 + 0.45 * kick);

	// stipple: finer than the pattern, denser where it is lit
	float dot_size = VIEWPORT_SIZE.y / 540.0;
	float grain = dots(FRAGCOORD.xy / dot_size);
	float far = smoothstep(2.1, 0.7, r);
	float stipple = step(grain, lit * (0.35 + 0.65 * far));
	vec3 hue = mix(left_color, right_color, side);
	hue = mix(hue, vec3(0.75, 0.90, 1.0), 0.30 * clamp(vy * 4.0, 0.0, 1.0));
	vec3 fan = hue * mix(0.10, 0.85, stipple) * (0.40 + 0.60 * far);
	if (look == 1) {
		fan = vec3(0.62, 0.68, 0.78) * mix(0.10, 0.75, stipple) * (0.35 + 0.65 * far);
	} else if (look == 2) {
		float edge = exp(-abs(v - 0.17) / max(soft * 1.4, 0.012));
		fan = hue * 0.10 + hue * 1.2 * edge;
	} else if (look == 3) {
		fan = mix(vec3(0.06, 0.02, 0.32), vec3(0.95, 0.20, 0.45), smoothstep(0.17, 0.36, v)) * (0.25 + 0.55 * lit);
	}
	color = mix(color, fan * (0.75 + 0.25 * build + 0.5 * drop), body);

	// grid: thin lines, brighter crossings
	vec2 cell = abs(fract(p / 0.25 + 0.5) - 0.5) * 0.25;
	float px = fwidth(p.y);
	float lines = smoothstep(px, 0.0, min(cell.x, cell.y));
	float cross_ = smoothstep(px * 1.5, px * 0.5, min(cell.x, cell.y)) * step(max(cell.x, cell.y), 0.018);
	color += vec3(0.45, 0.65, 1.0) * (lines * 0.045 + cross_ * 0.30);

	color += mix(vec3(0.55, 1.0, 0.85), vec3(0.60, 0.80, 1.0), side) * scan_line(SCREEN_UV, VIEWPORT_SIZE.y) * 0.30 * step(scan, 0.999);
	vec3 ray = rig_ray(SCREEN_UV, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX);
	vec3 wall = CAMERA_POSITION_WORLD + ray * ((-7.0 - CAMERA_POSITION_WORLD.z) / ray.z);
	vec2 spot_ = rig_spot(SCREEN_UV, VIEWPORT_SIZE);
	vec3 wash = rig_wash(spot_);
	color *= (0.45 + 0.55 * day) * rig_house(spot_) + wash * 1.1;
	color += body * stipple * rig_on(wall, vec3(0.0, 0.0, 1.0)) * 0.8;
	color = with_air(color, rig_air(CAMERA_POSITION_WORLD, ray, 12.0, 2.0 / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y)));
	ALBEDO = color + (dots(FRAGCOORD.xy) - 0.5) / 255.0;
}
