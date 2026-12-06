// MenuFloor.gdshader — menü/lobi 3D arka planının taktik ızgara zemini.
// `use_grate = false` (Eski Tasarım / Lobi): koyu duman grisi zemin + el fenerinde belirginleşen taktik ızgara.
// `use_grate = true` (Yeni Tasarım): taktik ızgara çizgileri korunur, panellerin içine Labirent v3 orta bölüm
// çelik ızgara PBR dokusu (Diffuse + ARM + Normal) 2×2 m pano sınırlarına tam hizalı olarak eklenir.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform vec4 base_color : source_color = vec4(0.04, 0.045, 0.05, 1.0);   // soğuk duman grisi (UITheme.BG ailesi)
uniform vec4 line_color : source_color = vec4(0.56, 0.61, 0.67, 1.0);    // soğuk gri — ışıkta belirginleşir
uniform float cell = 2.0;          // ince çizgi aralığı (m)
uniform float major_every = 4.0;   // her N hücrede kalın çizgi
uniform float glow = 0.006;        // karanlıkta görünür kalan ızgara

uniform bool use_grate = false;
uniform sampler2D grate_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grate_arm : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grate_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float grate_tint = 0.78;

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float grid(vec2 p, float size, float width) {
	vec2 g = abs(fract(p / size - 0.5) - 0.5) * size;
	float w = max(fwidth(p.x) * width, 0.015 * width);
	return 1.0 - smoothstep(0.0, w, min(g.x, g.y));
}

void fragment() {
	vec2 p = wpos.xz;
	float l = max(grid(p, cell, 1.2) * 0.55, grid(p, cell * major_every, 1.8));

	if (use_grate) {
		// 4×4 m doku = 2×2 adet 2 m'lik çelik ızgara paneli → pano sınırları `cell = 2.0` ızgarasıyla birebir örtüşür
		vec2 guv = p * 0.25;
		vec3 g_col = texture(grate_albedo, guv).rgb * grate_tint;
		vec3 arm = texture(grate_arm, guv).rgb;
		ALBEDO = mix(g_col, line_color.rgb, l * 0.82);
		EMISSION = line_color.rgb * l * glow;
		AO = arm.r;
		ROUGHNESS = mix(arm.g, 0.92, l * 0.7);
		METALLIC = mix(arm.b, 0.0, l * 0.85);
		SPECULAR = 0.55;
		NORMAL_MAP = texture(grate_normal, guv).rgb;
		NORMAL_MAP_DEPTH = mix(1.35, 0.0, l);
	} else {
		ALBEDO = mix(base_color.rgb, line_color.rgb, l);
		EMISSION = line_color.rgb * l * glow;
		ROUGHNESS = 0.92;
		METALLIC = 0.0;
		SPECULAR = 0.0;
	}
}
