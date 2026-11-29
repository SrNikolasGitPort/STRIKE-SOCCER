shader_type spatial;
// Chão do campo na Meta-Visão: ladrilhos quadriculados animados (ondas a partir do jogador,
// ladrilhos que pulsam, anéis de varredura) + ladrilho aceso sob CADA jogador e a bola.
// marks_tex: 1 linha, até 32 pixels RGBAF = (x, z, tipo, extra); tipo 1=aliado 2=adversário 3=bola.
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;

uniform vec4 col_ally : source_color = vec4(0.3, 0.9, 1.0, 1.0);
uniform vec4 col_enemy : source_color = vec4(1.0, 0.25, 0.3, 1.0);
uniform vec4 col_grid : source_color = vec4(0.3, 0.6, 1.0, 1.0);
uniform sampler2D marks_tex : filter_nearest, repeat_disable;
uniform int mark_count = 0;
uniform vec2 origin = vec2(0.0);
uniform vec2 half_size = vec2(40.0, 23.0);
uniform float cell = 2.0;
uniform float open_amt = 1.0;
uniform float t_s = 0.0;

varying vec2 wp;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

void fragment() {
	vec2 q = wp / cell;
	vec2 id = floor(q);
	vec2 f = fract(q);
	vec2 cen = (id + 0.5) * cell;
	float edge = min(min(f.x, 1.0 - f.x), min(f.y, 1.0 - f.y));
	float line = smoothstep(0.07, 0.0, edge);
	float chk = mod(id.x + id.y, 2.0);

	float d = length(wp - origin);
	float reach = open_amt * 140.0;
	float inside = smoothstep(reach, reach - 6.0, d);
	// ondas de varredura saindo do jogador
	float w1 = exp(-abs(d - mod(t_s * 16.0, 80.0)) * 0.35);
	float w2 = exp(-abs(d - mod(t_s * 16.0 + 40.0, 80.0)) * 0.35);
	float sweep = max(w1, w2);
	// ladrilhos que "piscam" em ordem aleatória
	float h = hash(id);
	float blink = smoothstep(0.82, 1.0, sin(t_s * 2.2 + h * 6.2831) * 0.5 + 0.5);
	// ondulação diagonal de brilho
	float diag = 0.5 + 0.5 * sin((id.x + id.y) * 0.55 - t_s * 3.0);

	vec3 col = col_grid.rgb * (0.05 + 0.10 * chk + 0.12 * diag * chk);
	col += col_grid.rgb * line * (0.45 + 0.5 * diag);
	col += col_grid.rgb * sweep * (0.30 + 0.6 * line + 0.25 * chk);
	col += vec3(1.0) * blink * 0.22 * chk;
	float a = 0.18 + 0.25 * chk + 0.55 * line + 0.5 * sweep + 0.3 * blink;

	// marcadores: ladrilho aceso sob cada jogador/bola + brilho em volta
	for (int i = 0; i < 32; i++) {
		if (i >= mark_count) {
			break;
		}
		vec4 m = texelFetch(marks_tex, ivec2(i, 0), 0);
		vec2 mid = floor(m.xy / cell);
		vec3 mc = m.z < 1.5 ? col_ally.rgb : (m.z < 2.5 ? col_enemy.rgb : vec3(1.0, 0.95, 0.6));
		float dm = length(wp - m.xy);
		float same = (mid.x == id.x && mid.y == id.y) ? 1.0 : 0.0;
		float pulse = 0.75 + 0.25 * sin(t_s * 8.0 + float(i));
		float big = m.w > 0.5 ? 1.6 : 1.0;
		col += mc * same * (0.55 + 0.35 * pulse) * big;
		col += mc * line * smoothstep(cell * 2.6, 0.0, dm) * 0.9;
		col += mc * smoothstep(cell * 2.2, 0.0, dm) * 0.12;
		float ring = smoothstep(0.18, 0.0, abs(dm - (1.2 + mod(t_s * 2.0 + float(i) * 0.37, 1.0) * cell * 1.8)));
		col += mc * ring * 0.6;
		a += same * 0.6 + ring * 0.4 + smoothstep(cell * 2.4, 0.0, dm) * 0.15;
	}
	// só dentro do campo (com folga pro gramado externo)
	vec2 ad = abs(wp) - half_size;
	float inside_field = smoothstep(0.6, 0.0, max(ad.x, ad.y));
	float fade = inside * inside_field * open_amt;
	ALBEDO = col * fade;
	ALPHA = clamp(a, 0.0, 1.0) * fade;
}
