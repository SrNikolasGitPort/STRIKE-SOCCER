shader_type spatial;
render_mode specular_schlick_ggx;

uniform sampler2D turf_surface : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec2 pitch_half = vec2(40.0, 23.0);
uniform vec2 penalty_area = vec2(13.0, 20.0);
uniform float goal_area_width = 12.0;
uniform float stripe_width = 8.0;
uniform float center_radius = 5.0;
uniform float line_width = 0.13;
uniform float relief = 0.45;
varying vec2 turf_position;

void vertex() {
	turf_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

float box_distance(vec2 p, vec2 half_size) {
	vec2 d = abs(p) - half_size;
	return length(max(d, vec2(0.0))) + min(max(d.x, d.y), 0.0);
}

float paint_distance(vec2 p) {
	vec2 q = abs(p);
	float edge = abs(box_distance(p, pitch_half));
	float middle = max(q.x, q.y - pitch_half.y);
	float circle = abs(length(p) - center_radius);
	float large_area = abs(box_distance(vec2(q.x - pitch_half.x + penalty_area.x * 0.5, q.y),
		vec2(penalty_area.x * 0.5, penalty_area.y * 0.5)));
	float small_depth = penalty_area.x * 0.45;
	float small_area = abs(box_distance(vec2(q.x - pitch_half.x + small_depth * 0.5, q.y),
		vec2(small_depth * 0.5, goal_area_width * 0.5)));
	float dots = min(length(p) - 0.17, length(vec2(q.x - pitch_half.x + penalty_area.x * 0.7, q.y)) - 0.12);
	float corner = max(abs(length(q - pitch_half) - 0.9), box_distance(p, pitch_half));
	return min(min(min(edge, middle), min(circle, large_area)), min(min(small_area, dots), corner));
}

void fragment() {
	vec2 p = turf_position;
	vec3 surface = texture(turf_surface, p / 2.2).rgb;
	float bands = (p.x + pitch_half.x) / stripe_width;
	float wave = cos(bands * 3.14159265);
	float mowing = smoothstep(-0.14, 0.14, wave);
	vec3 dark = vec3(0.037, 0.110, 0.042);
	vec3 light = vec3(0.050, 0.141, 0.056);
	float patches = sin(p.x * 0.66 + sin(p.y * 0.45)) * cos(p.y * 0.36);
	vec3 grass = mix(dark, light, mowing) * (0.73 + surface.r * 0.64 + patches * 0.11);
	float wear = 0.09 * exp(-abs(p.y) * 0.26);
	grass = mix(grass, vec3(0.122, 0.100, 0.038), wear);
	float d = paint_distance(p) - line_width * 0.5;
	float aa = max(fwidth(d) * 0.6, 0.016);
	float paint = 1.0 - smoothstep(-aa, aa, d);
	vec3 chalk = vec3(0.78, 0.83, 0.73) * (0.79 + surface.r * 0.29);
	ALBEDO = mix(grass, chalk, paint);
	ROUGHNESS = mix(0.77 + 0.16 * surface.r, 0.95, paint);
	SPECULAR = 0.20;
	if (relief > 0.0) {
		vec2 slope = (surface.gb * 2.0 - 1.0) * relief;
		vec3 detail = mat3(VIEW_MATRIX) * vec3(slope.x, 0.0, slope.y);
		NORMAL = normalize(NORMAL + detail);
	}
}
