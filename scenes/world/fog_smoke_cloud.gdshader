// fog_smoke_cloud.gdshader — sis bombası bulutu (SmokeCloud.gd, FogVolume KUTU). Forward+.
// Tek hacim: ortada HER ZAMAN opak çekirdek (oynanıştaki görüş kesme yarıçapı = 0.85 R, BotBrain blocks_segment),
// çevresinde 6 kaydırılmış küme + gürültü → düzensiz, topaklı siluet. Gürültü ayrıca tepeyi yükseltip alçaltır ve
// albedo/emisyonu gölgeler (tepeden bakan kamerada düz gri leke yerine hacimli kütle).
// Yazar: Claude (shader uzmanı). Hedef: Forward+ (Iris Xe). Bütçe: froxel başına 2 adet 3B doku örneği + 6 küme.
shader_type fog;

uniform float density = 8.0;
uniform vec3 smoke_albedo : source_color = vec3(0.62, 0.65, 0.68);
uniform vec3 smoke_ambient : source_color = vec3(0.20, 0.21, 0.225);
uniform sampler3D noise_tex : filter_linear, repeat_enable;
uniform float seed = 0.0;
uniform float extent = 1.2;   // kutunun yatay yarı genişliği / sis yarıçapı R

void fog() {
	vec3 q = UVW - 0.5;                       // hacim yerel -0.5..0.5 (bulutla döner ve büyür)
	vec2 h = q.xz * 2.0 * extent;             // yatay konum, R biriminde
	float y01 = UVW.y;
	vec3 uv = q * vec3(1.15, 0.45, 1.15) + vec3(seed * 0.13, -TIME * 0.015, seed * 0.29);
	float lump = texture(noise_tex, uv).r * 0.68 + texture(noise_tex, uv * 2.2 + vec3(0.37)).r * 0.32;

	float core = 1.0 - smoothstep(0.84, 0.94, length(h));
	float blobs = 0.0;
	for (int i = 0; i < 6; i++) {
		float fi = float(i);
		float a = fi * 1.0472 + seed + sin(fi * 4.1 + seed) * 0.3;
		vec2 c = vec2(cos(a), sin(a)) * (0.70 + 0.07 * sin(fi * 2.7 + seed));
		float rr = 0.27 + 0.06 * cos(fi * 1.9 + seed);
		float d = length(h - c) / rr - (lump - 0.5) * 1.5;
		blobs = max(blobs, 1.0 - smoothstep(0.78, 1.0, d));
	}
	float shape = max(core, blobs);

	// Tepe: topaklar yükselip alçalır; çekirdekte en az ~3.5 m (ayakta karakter gizlenir)
	float top = clamp(0.80 + (lump - 0.5) * 1.1 - max(length(h) - 0.55, 0.0) * 0.35, 0.40, 1.0);
	top = max(top, core * 0.86);
	float vert = 1.0 - smoothstep(top - 0.10, top, y01);

	float body = mix(smoothstep(0.28, 0.62, lump) * 1.3, 0.65 + lump * 0.7, core);
	float m = shape * vert;
	float billow = smoothstep(0.34, 0.68, lump);
	float shade = mix(0.30, 1.55, billow) * mix(0.55, 1.15, y01);

	DENSITY = density * m * body;
	ALBEDO = smoke_albedo * mix(0.45, 1.25, billow);
	EMISSION = smoke_ambient * shade * DENSITY;   // motor emisyonu yoğunluğa böler → yoğunlukla çarpılır (şekil dışında 0)
}
