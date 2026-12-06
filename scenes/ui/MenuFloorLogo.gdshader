// MenuFloorLogo.gdshader — Gerçek 3D TextMesh (TACTICAL / DARK) için PBR fırçalanmış çelik,
// gerçek yanık/darbe (decal_scorch_crater) ve kan sıçraması (decal_blood_trail) dokuları,
// 3D kenar aşınması (edge highlight) ve periyodik metalik shiny yansıma kuşağı.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec3 base_tint : source_color = vec3(0.88, 0.91, 0.96);
uniform vec3 side_tint : source_color = vec3(0.32, 0.36, 0.42);
uniform vec3 logo_origin = vec3(-6.95, 0.0, -4.35);

uniform sampler2D metal_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D metal_arm : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D metal_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;

uniform sampler2D blood_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D scorch_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;

uniform float base_emission = 0.08;
uniform float shine_period = 4.6;
uniform float shine_duration = 1.2;
uniform float shine_strength = 1.35;

varying vec3 v_world_pos;
varying vec3 v_world_normal;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

vec4 sample_decal(sampler2D tex, vec2 lp, vec2 center, vec2 scale, float angle) {
	vec2 d = lp - center;
	float c = cos(angle);
	float s = sin(angle);
	vec2 r = vec2(d.x * c - d.y * s, d.x * s + d.y * c);
	vec2 uv = r / scale + 0.5;
	if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) {
		return vec4(0.0);
	}
	return texture(tex, uv);
}

void fragment() {
	vec2 lp = v_world_pos.xz - logo_origin.xz;
	float is_top = smoothstep(0.55, 0.90, v_world_normal.y);

	// 1) Gerçek PBR fırçalanmış çelik dokusu (üst yüzde XZ, yan 3D duvarlarda XY/ZY triplanar benzeri)
	vec2 m_uv = mix(vec2((v_world_pos.x + v_world_pos.z) * 0.7, v_world_pos.y * 2.2), lp * 0.55, is_top);
	vec3 steel_diff = texture(metal_albedo, m_uv).rgb;
	vec3 steel_arm = texture(metal_arm, m_uv).rgb;
	vec3 steel_norm = texture(metal_normal, m_uv).rgb;

	// Üst yüzey cilalı/fırçalanmış metal, 3D yan duvarlar daha koyu işlenmiş çelik
	vec3 top_col = mix(steel_diff, vec3(1.0), 0.35) * base_tint;
	vec3 wall_col = steel_diff * side_tint;
	// Zemine gömülme derinliği gölgesi (tabana indikçe koyulaşır — yere gömülü hissi)
	float embed_ao = smoothstep(-0.04, 0.075, v_world_pos.y);
	vec3 col = mix(wall_col * (0.45 + 0.55 * embed_ao), top_col, is_top);

	float rough = mix(0.46, clamp(steel_arm.g * 0.65 + 0.12, 0.14, 0.48), is_top);
	float metal = mix(0.82, clamp(steel_arm.b * 0.4 + 0.68, 0.65, 0.96), is_top);
	float ao = mix(0.65 + 0.35 * embed_ao, steel_arm.r, is_top);

	// 2) Gerçek yanık / çatışma darbe dokuları (decal_scorch_crater)
	vec4 sc1 = sample_decal(scorch_tex, lp, vec2(-1.45, 0.48), vec2(1.15, 1.15), 0.4);
	vec4 sc2 = sample_decal(scorch_tex, lp, vec2(0.85, 0.25),  vec2(1.25, 1.25), -0.7);
	vec4 sc3 = sample_decal(scorch_tex, lp, vec2(-0.55, -0.72), vec2(0.85, 0.85), 1.1);
	float scorch = clamp(max(max(sc1.a, sc2.a), sc3.a) * 0.72 * is_top, 0.0, 0.85);

	col = mix(col, vec3(0.035, 0.038, 0.042), scorch);
	rough = mix(rough, 0.92, scorch);
	metal = mix(metal, 0.15, scorch);

	// 3) Gerçek organik kan sıçraması dokuları (decal_blood_trail)
	vec4 bl1 = sample_decal(blood_tex, lp, vec2(-1.62, 0.55), vec2(1.35, 1.15), 0.35);
	vec4 bl2 = sample_decal(blood_tex, lp, vec2(1.18, 0.62),  vec2(1.40, 1.10), -0.45);
	vec4 bl3 = sample_decal(blood_tex, lp, vec2(0.48, -0.76), vec2(0.95, 0.80), 0.85);
	float blood_a = clamp(max(max(bl1.a, bl2.a), bl3.a) * 0.88, 0.0, 0.92);
	vec3 blood_rgb = max(max(bl1.rgb * bl1.a, bl2.rgb * bl2.a), bl3.rgb * bl3.a);
	// Kanı gerçekçi koyu pıhtılaşmış bordo tonda tut
	vec3 blood_col = mix(vec3(0.22, 0.015, 0.018), blood_rgb * 0.72, 0.6);

	col = mix(col, blood_col, blood_a);
	rough = mix(rough, 0.20, blood_a);
	metal = mix(metal, 0.04, blood_a);

	// 4) İnce 3D Fresnel kenar parıltısı (metalik hacim vurgusu)
	float fresnel = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 3.0);
	col += base_tint * fresnel * 0.16 * (1.0 - blood_a * 0.7);

	// 5) Periyodik Çapraz "Shiny" Metal Parıltı Geçişi
	float cycle_t = mod(TIME, shine_period);
	float sweep_phase = cycle_t / shine_duration;
	float shine = 0.0;
	if (sweep_phase <= 1.0) {
		float diag = lp.x * 0.28 + lp.y * 0.16;
		float pos = mix(-1.35, 1.35, sweep_phase);
		float main_band = exp(-pow((diag - pos) / 0.14, 2.0));
		float trail_band = exp(-pow((diag - (pos - 0.24)) / 0.038, 2.0)) * 0.50;
		float clean_metal = (1.0 - blood_a * 0.85) * (1.0 - scorch * 0.65) * (0.35 + 0.65 * is_top);
		shine = (main_band + trail_band) * clean_metal;
	}

	ALBEDO = col;
	METALLIC = clamp(metal, 0.0, 1.0);
	ROUGHNESS = clamp(rough, 0.10, 0.96);
	SPECULAR = 0.65;
	AO = clamp(ao, 0.2, 1.0);
	NORMAL_MAP = steel_norm;
	NORMAL_MAP_DEPTH = mix(0.45, 0.85, is_top) * (1.0 - blood_a * 0.5);

	vec3 base_glow = col * base_emission * is_top * (1.0 - scorch * 0.6);
	vec3 shine_col = mix(vec3(1.0, 0.99, 0.96), base_tint * 1.35, 0.45);
	EMISSION = base_glow + shine_col * shine * shine_strength;
}
