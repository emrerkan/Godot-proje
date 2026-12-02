shader_type canvas_item;

// TacticalDark HUD Siluet Göstergeleri (Alan Wake referanslı, fwidth tabanlı tam keskin AA)
// icon_type:
//   0 = Gerçekçi Anatomik Kalp (3B kas hacmi, aort/koroner damarlar, dalgalı canlı kan seviyesi)
//   1 = Öne Eğilmiş Koşan Asker
//   2 = Silah Tutan Çömelen Asker
//   3 = Kısa Kompakt El Feneri (yatay dolgu)

uniform int icon_type = 0;
uniform float fill_ratio : hint_range(0.0, 1.0) = 1.0;
uniform float ghost_ratio : hint_range(0.0, 1.0) = 1.0;
uniform float is_locked : hint_range(0.0, 1.0) = 0.0;
uniform float is_active : hint_range(0.0, 1.0) = 0.0;
uniform float is_crit : hint_range(0.0, 1.0) = 0.0;
uniform float hit_pulse : hint_range(0.0, 1.0) = 0.0;
uniform float blink_alpha : hint_range(0.0, 1.0) = 1.0;
uniform float aspect = 1.0; // width / height

float sd_circle(vec2 p, vec2 c, float r) {
	return length(p - c) - r;
}

float sd_segment(vec2 p, vec2 a, vec2 b) {
	vec2 pa = p - a;
	vec2 ba = b - a;
	float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-6), 0.0, 1.0);
	return length(pa - ba * h);
}

float sd_capsule(vec2 p, vec2 a, vec2 b, float r) {
	return sd_segment(p, a, b) - r;
}

float sd_box(vec2 p, vec2 center, vec2 half_size) {
	vec2 d = abs(p - center) - half_size;
	return length(max(d, vec2(0.0))) + min(max(d.x, d.y), 0.0);
}

float smin(float a, float b, float k) {
	float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
	return mix(b, a, h) - k * h * (1.0 - h);
}

// ─── 0: GERÇEKÇİ ANATOMİK KALP SDF ───
float heart_sdf(vec2 p) {
	float d = sd_circle(p, vec2(0.62, 0.49), 0.192);
	d = smin(d, sd_circle(p, vec2(0.31, 0.47), 0.145), 0.085);
	d = smin(d, sd_circle(p, vec2(0.40, 0.65), 0.140), 0.085);
	d = smin(d, sd_circle(p, vec2(0.57, 0.71), 0.135), 0.085);
	d = smin(d, sd_circle(p, vec2(0.55, 0.855), 0.068), 0.075);

	float svc = sd_capsule(p, vec2(0.29, 0.155), vec2(0.32, 0.36), 0.048);
	d = smin(d, svc, 0.025);

	float aorta = sd_capsule(p, vec2(0.45, 0.35), vec2(0.46, 0.175), 0.056);
	aorta = smin(aorta, sd_capsule(p, vec2(0.46, 0.175), vec2(0.555, 0.135), 0.056), 0.02);
	aorta = smin(aorta, sd_capsule(p, vec2(0.555, 0.135), vec2(0.635, 0.165), 0.052), 0.02);
	aorta = smin(aorta, sd_capsule(p, vec2(0.48, 0.15), vec2(0.46, 0.072), 0.020), 0.012);
	aorta = smin(aorta, sd_capsule(p, vec2(0.545, 0.135), vec2(0.545, 0.062), 0.019), 0.012);
	aorta = smin(aorta, sd_capsule(p, vec2(0.605, 0.145), vec2(0.625, 0.082), 0.018), 0.012);
	d = smin(d, aorta, 0.024);

	float pulm = sd_capsule(p, vec2(0.51, 0.36), vec2(0.63, 0.255), 0.043);
	pulm = smin(pulm, sd_capsule(p, vec2(0.63, 0.255), vec2(0.745, 0.265), 0.040), 0.018);
	d = smin(d, pulm, 0.022);

	return d;
}

float coronary_dist(vec2 p) {
	float c = 10.0;
	c = min(c, sd_segment(p, vec2(0.48, 0.35), vec2(0.45, 0.48)) - 0.0085);
	c = min(c, sd_segment(p, vec2(0.45, 0.48), vec2(0.49, 0.62)) - 0.0075);
	c = min(c, sd_segment(p, vec2(0.49, 0.62), vec2(0.47, 0.76)) - 0.0065);
	c = min(c, sd_segment(p, vec2(0.47, 0.76), vec2(0.53, 0.87)) - 0.0055);
	c = min(c, sd_segment(p, vec2(0.46, 0.46), vec2(0.58, 0.53)) - 0.0060);
	c = min(c, sd_segment(p, vec2(0.58, 0.53), vec2(0.71, 0.64)) - 0.0048);
	c = min(c, sd_segment(p, vec2(0.48, 0.61), vec2(0.63, 0.72)) - 0.0045);
	c = min(c, sd_segment(p, vec2(0.58, 0.53), vec2(0.66, 0.48)) - 0.0038);
	c = min(c, sd_segment(p, vec2(0.38, 0.42), vec2(0.29, 0.53)) - 0.0055);
	c = min(c, sd_segment(p, vec2(0.29, 0.53), vec2(0.33, 0.71)) - 0.0045);
	c = min(c, sd_segment(p, vec2(0.29, 0.54), vec2(0.21, 0.58)) - 0.0038);
	return c;
}

// ─── 1: ÖNE EĞİLMİŞ KOŞAN ASKER SDF (keskin hatlı, izotropik uzay) ───
float runner_sdf(vec2 uv) {
	vec2 p = vec2(uv.x * aspect, uv.y);
	float ox = 0.16 * aspect;
	float sw = 0.84 * aspect;
	vec2 q = vec2((p.x - ox) / sw, p.y);

	// Kasklı baş
	float d = sd_circle(q, vec2(0.66, 0.17), 0.086);
	d = smin(d, sd_capsule(q, vec2(0.58, 0.145), vec2(0.75, 0.155), 0.030), 0.010);
	// Öne eğik gövde + sırt çantası
	d = smin(d, sd_capsule(q, vec2(0.60, 0.28), vec2(0.48, 0.53), 0.082), 0.014);
	d = smin(d, sd_capsule(q, vec2(0.485, 0.28), vec2(0.425, 0.43), 0.044), 0.010);
	// Ön kol
	d = smin(d, sd_capsule(q, vec2(0.61, 0.30), vec2(0.73, 0.41), 0.038), 0.008);
	d = smin(d, sd_capsule(q, vec2(0.73, 0.41), vec2(0.86, 0.31), 0.033), 0.007);
	// Arka kol
	d = smin(d, sd_capsule(q, vec2(0.55, 0.30), vec2(0.37, 0.37), 0.038), 0.008);
	d = smin(d, sd_capsule(q, vec2(0.37, 0.37), vec2(0.26, 0.46), 0.032), 0.007);
	// Ön bacak + bot
	d = smin(d, sd_capsule(q, vec2(0.50, 0.53), vec2(0.74, 0.62), 0.052), 0.010);
	d = smin(d, sd_capsule(q, vec2(0.74, 0.62), vec2(0.68, 0.85), 0.042), 0.008);
	d = smin(d, sd_capsule(q, vec2(0.68, 0.85), vec2(0.76, 0.87), 0.034), 0.007);
	// Arka itiş bacağı + bot
	d = smin(d, sd_capsule(q, vec2(0.46, 0.54), vec2(0.32, 0.72), 0.052), 0.010);
	d = smin(d, sd_capsule(q, vec2(0.32, 0.72), vec2(0.16, 0.88), 0.041), 0.008);
	d = smin(d, sd_capsule(q, vec2(0.16, 0.88), vec2(0.21, 0.925), 0.032), 0.007);

	return d;
}

// ─── 2: SİLAH TUTAN ÇÖMELEN ASKER SDF (izotropik, keskin tüfek hatlı) ───
float crouch_sdf(vec2 uv) {
	vec2 q = vec2(uv.x, uv.y);
	// Kasklı baş
	float d = sd_circle(q, vec2(0.45, 0.24), 0.078);
	d = smin(d, sd_capsule(q, vec2(0.37, 0.215), vec2(0.53, 0.225), 0.028), 0.010);
	// Çömelmiş gövde + çanta
	d = smin(d, sd_capsule(q, vec2(0.41, 0.35), vec2(0.33, 0.58), 0.082), 0.012);
	d = smin(d, sd_capsule(q, vec2(0.30, 0.36), vec2(0.26, 0.50), 0.044), 0.010);
	// Piyade tüfeği: gövde + namlu + optik + şarjör
	float gun = sd_box(q, vec2(0.61, 0.38), vec2(0.185, 0.034));
	gun = min(gun, sd_box(q, vec2(0.86, 0.377), vec2(0.095, 0.016)));
	gun = min(gun, sd_box(q, vec2(0.61, 0.320), vec2(0.038, 0.023)));
	gun = min(gun, sd_capsule(q, vec2(0.655, 0.42), vec2(0.685, 0.52), 0.022));
	d = min(d, gun);
	// Ön destek kolu
	d = smin(d, sd_capsule(q, vec2(0.44, 0.38), vec2(0.58, 0.49), 0.035), 0.008);
	d = smin(d, sd_capsule(q, vec2(0.58, 0.49), vec2(0.73, 0.39), 0.031), 0.007);
	// Ön kırık diz + ön bacak + bot
	d = smin(d, sd_capsule(q, vec2(0.35, 0.58), vec2(0.60, 0.59), 0.052), 0.010);
	d = smin(d, sd_capsule(q, vec2(0.60, 0.59), vec2(0.59, 0.87), 0.043), 0.008);
	d = smin(d, sd_capsule(q, vec2(0.58, 0.87), vec2(0.68, 0.89), 0.034), 0.007);
	// Yere yakın arka çömelme bacağı + bot
	d = smin(d, sd_capsule(q, vec2(0.32, 0.60), vec2(0.43, 0.84), 0.050), 0.010);
	d = smin(d, sd_capsule(q, vec2(0.43, 0.84), vec2(0.21, 0.87), 0.041), 0.008);
	d = smin(d, sd_capsule(q, vec2(0.21, 0.87), vec2(0.19, 0.915), 0.032), 0.007);

	return d;
}

// ─── 3: KISA KOMPAKT EL FENERİ SDF (Alan Wake tarzı, keskin izotropik piksel konturu) ───
float flashlight_sdf(vec2 uv) {
	vec2 p = vec2(uv.x * aspect, uv.y);
	float px = uv.x;
	float py = abs(uv.y - 0.5);

	float d_tail = sd_box(p, vec2(0.08 * aspect, 0.5), vec2(0.032 * aspect, 0.145));
	float d_ring = sd_box(p, vec2(0.14 * aspect, 0.5), vec2(0.032 * aspect, 0.255));
	float d_body = sd_box(p, vec2(0.37 * aspect, 0.5), vec2(0.205 * aspect, 0.165));
	float cone_t = clamp((px - 0.56) / (0.79 - 0.56), 0.0, 1.0);
	float half_h = mix(0.165, 0.315, cone_t);
	float d_head_x = max(0.56 - px, px - 0.94) * aspect;
	float d_head_y = py - half_h;
	float d_head = length(max(vec2(d_head_x, d_head_y), vec2(0.0))) + min(max(d_head_x, d_head_y), 0.0);

	return min(min(d_tail, d_ring), min(d_body, d_head));
}

void fragment() {
	vec2 uv = UV;

	if (icon_type == 0) {
		// ── GERÇEKÇİ ANATOMİK KALP ──
		float d = heart_sdf(uv);
		float aa = max(fwidth(d) * 0.85, 0.0025);
		float outline_w = 0.020;
		float outer_mask = 1.0 - smoothstep(outline_w - aa, outline_w + aa, d);
		float inner_mask = 1.0 - smoothstep(-aa, aa, d);

		// Kritik/hasar kızıl arka hale
		vec4 bg_glow = vec4(0.0);
		float glow_str = max(is_crit * 0.42, hit_pulse * 0.35);
		if (glow_str > 0.005) {
			float g = smoothstep(0.26, -0.02, d) * (1.0 - outer_mask);
			bg_glow = vec4(0.92, 0.12, 0.18, g * glow_str);
		}

		// İç doku: 3B hacimli radyal kas gölgesi + damar kıvrımları + koroner ağaç
		float r_main = length(uv - vec2(0.54, 0.48));
		vec3 full_rgb = mix(vec3(0.94, 0.18, 0.23), vec3(0.77, 0.086, 0.133), smoothstep(0.06, 0.30, r_main));
		full_rgb = mix(full_rgb, vec3(0.32, 0.03, 0.05), smoothstep(0.26, 0.48, r_main));

		float sulcus = min(
			sd_segment(uv, vec2(0.39, 0.29), vec2(0.66, 0.28)) - 0.012,
			sd_segment(uv, vec2(0.23, 0.40), vec2(0.39, 0.37)) - 0.010
		);
		float sulcus_mask = 1.0 - smoothstep(-0.006, 0.014, sulcus);
		full_rgb = mix(full_rgb, vec3(0.16, 0.015, 0.03), sulcus_mask * 0.48);

		float cor = coronary_dist(uv);
		float cor_aa = max(fwidth(cor) * 0.85, 0.002);
		float cor_mask = 1.0 - smoothstep(-cor_aa, cor_aa, cor);
		float cor_hi = 1.0 - smoothstep(-cor_aa, cor_aa, coronary_dist(uv + vec2(0.006, 0.006)));
		full_rgb = mix(full_rgb, vec3(0.26, 0.02, 0.04), cor_mask * 0.68);
		full_rgb += vec3(0.45, 0.14, 0.16) * cor_hi * (1.0 - cor_mask) * 0.38;

		float spec1 = smoothstep(0.17, 0.01, length(uv - vec2(0.66, 0.46)));
		float spec2 = smoothstep(0.11, 0.01, length(uv - vec2(0.28, 0.47)));
		full_rgb += vec3(1.0, 0.76, 0.78) * (spec1 * 0.30 + spec2 * 0.20);

		float r_emp = length(uv - vec2(0.50, 0.50));
		vec3 emp_rgb = mix(vec3(0.16, 0.04, 0.055), vec3(0.06, 0.015, 0.028), smoothstep(0.05, 0.46, r_emp));
		emp_rgb = mix(emp_rgb, vec3(0.45, 0.12, 0.15), cor_mask * 0.25);

		float top_pad = 0.07;
		float bot_pad = 0.93;
		float level_y = top_pad + (1.0 - fill_ratio) * (bot_pad - top_pad);
		float wave = (fill_ratio < 0.992 && fill_ratio > 0.008)
			? sin(uv.x * 16.0 + TIME * 4.8) * 0.014
			: 0.0;
		float liq_aa = max(fwidth(uv.y) * 1.1, 0.004);
		float liq_mask = smoothstep(level_y + wave - liq_aa, level_y + wave + liq_aa, uv.y) * step(0.004, fill_ratio);

		float ghost_y = top_pad + (1.0 - ghost_ratio) * (bot_pad - top_pad);
		float ghost_mask = smoothstep(ghost_y - liq_aa, ghost_y + liq_aa, uv.y) * (1.0 - liq_mask) * step(fill_ratio + 0.005, ghost_ratio);

		vec3 inner_rgb = mix(emp_rgb, vec3(0.95, 0.42, 0.46), ghost_mask * 0.55);
		float inner_a = mix(0.84, 0.92, ghost_mask);
		inner_rgb = mix(inner_rgb, full_rgb, liq_mask);
		inner_a = mix(inner_a, 1.0, liq_mask);

		if (fill_ratio < 0.985 && fill_ratio > 0.015) {
			float meniscus = 1.0 - smoothstep(0.0, 0.016, abs(uv.y - (level_y + wave)));
			inner_rgb = mix(inner_rgb, vec3(1.0, 0.62, 0.66), meniscus * 0.72);
		}

		// Dikişsiz birleştirme: dış kontur rengiyle iç renk inner_mask üzerinden tek adımda karışır
		vec3 rim_rgb = mix(vec3(0.85, 0.22, 0.26), vec3(1.0, 0.42, 0.46), is_crit);
		vec4 shape_col = mix(vec4(rim_rgb, 0.98), vec4(inner_rgb, inner_a), inner_mask);
		COLOR = mix(bg_glow, shape_col, outer_mask);
	} else {
		// ── KOŞAN ASKER (1) · ÇÖMELEN ASKER (2) · EL FENERİ (3) ──
		float d = 1.0;
		float outline_w = 0.026;
		if (icon_type == 1) {
			d = runner_sdf(uv);
			outline_w = 0.024;
		} else if (icon_type == 2) {
			d = crouch_sdf(uv);
			outline_w = 0.024;
		} else {
			d = flashlight_sdf(uv);
			outline_w = 0.044;
		}

		// Ekran-uzayı fwidth ile 1 piksel keskin anti-aliasing (sıfır bulanıklık, sıfır gri dikiş)
		float aa = max(fwidth(d) * 0.85, 0.0025);
		float outer_mask = 1.0 - smoothstep(outline_w - aa, outline_w + aa, d);
		float inner_mask = 1.0 - smoothstep(-aa, aa, d);

		float filled = 0.0;
		if (icon_type == 3) {
			float fx = 0.05 + fill_ratio * 0.89;
			float faa = max(fwidth(uv.x) * 1.1, 0.004);
			filled = (1.0 - smoothstep(fx - faa, fx + faa, uv.x)) * step(0.004, fill_ratio);
		} else {
			float fy = 1.0 - fill_ratio;
			float faa = max(fwidth(uv.y) * 1.1, 0.004);
			filled = smoothstep(fy - faa, fy + faa, uv.y) * step(0.004, fill_ratio);
		}

		vec3 base_white = (icon_type == 3) ? vec3(1.0) : vec3(0.96, 0.97, 0.98);
		vec3 locked_red = vec3(1.0, 0.33, 0.29);
		vec3 tint = mix(base_white, locked_red, is_locked);
		float active_a = mix(0.98, blink_alpha, is_locked);

		vec4 outline_col = vec4(tint, active_a);
		vec4 empty_col = vec4(vec3(0.035, 0.05, 0.07), (icon_type == 3) ? 0.68 : 0.62);
		vec4 inner_col = mix(empty_col, outline_col, filled);

		// Dikişsiz tek-adım birleştirme: dolu bölgede inner_col == outline_col → sıfır gri çizgi!
		vec4 shape_col = mix(outline_col, inner_col, inner_mask);
		COLOR = vec4(shape_col.rgb, shape_col.a * outer_mask);
	}
}
