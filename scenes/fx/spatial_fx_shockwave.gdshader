// spatial_fx_shockwave.gdshader — patlama toz basınç dalgası (ExplosionFx.gd). Forward+.
// Yere yatık quad: ince ön cephe + arkasında soluk toz; açıya göre gürültüyle kırılır (pürüzsüz "nişan halkası" olmasın).
// Normal karışım, toz rengi — ışık halkası değil. Yazar: Claude (shader uzmanı).
// Hedef: Forward+, Iris Xe. Bütçe: piksel başına 2 doku örneği, ışıksız; ~0.22 sn yaşar.
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled;

uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform vec4 dust_color : source_color = vec4(0.55, 0.45, 0.35, 0.45);
instance uniform float fade = 1.0;
instance uniform float seed = 0.0;

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	// Açı 0..1 → gürültü tam sayı kez döşenir (±PI'de dikiş yok)
	float a01 = atan(p.y, p.x) / TAU;
	float n1 = texture(noise_tex, vec2(a01 * 2.0 + seed, seed * 0.37 + r * 0.25)).r;
	float n2 = texture(noise_tex, vec2(a01 * 5.0 - seed, seed * 0.71 + r * 0.6)).r;
	float rr = r + (n2 - 0.5) * 0.09;
	float front = smoothstep(0.85, 0.90, rr) * (1.0 - smoothstep(0.90, 0.96, rr));
	float tail = smoothstep(0.55, 0.88, rr) * (1.0 - smoothstep(0.88, 0.92, rr)) * 0.48 * n2;
	float broken = smoothstep(0.34, 0.62, n1);
	ALBEDO = dust_color.rgb * (0.8 + n2 * 0.45);
	ALPHA = clamp((front + tail) * broken * dust_color.a * fade, 0.0, 1.0);
}
