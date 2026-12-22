// spatial_map_puddle.gdshader — ıslak zemin birikintisi + damla halkaları (MapMoments). Dokusuz, ekran okuması yok.
// Zemini koyultur ve düşük pürüzlülükle fener/lamba ışığını yansıtır; halkalar saatten hesaplanır.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, shadows_disabled;

uniform float seed = 0.0;
uniform float radius = 2.0;
varying vec3 v_world;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

void vertex() { v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }

void fragment() {
	vec2 p = (UV * 2.0 - 1.0) * radius;
	float n = noise(p * 1.1 + seed * 37.0) * 0.65 + noise(p * 2.7 + seed * 91.0) * 0.35;
	float mask = 1.0 - smoothstep(0.50, 0.62, length(p) / radius + (n - 0.5) * 0.55);
	// Üç damla noktası, her biri kendi temposunda yayılan halka
	vec2 slope = vec2(0.0);
	float ring = 0.0;
	for (int i = 0; i < 3; i++) {
		float fi = float(i);
		vec2 c = (vec2(hash(vec2(seed, fi)), hash(vec2(fi, seed + 3.0))) - 0.5) * radius * 0.7;
		float age = fract(TIME / (2.1 + 0.7 * fi) + fi * 0.37 + seed);
		vec2 d = p - c;
		float r = length(d);
		float w = r - age * 1.5;
		float a = exp(-w * w * 60.0) * (1.0 - age);
		slope += d / max(r, 0.02) * a * sin(w * 26.0);
		ring += a;
	}
	vec3 wn = normalize(vec3(slope.x * 0.7, 1.0, slope.y * 0.7));
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	ALBEDO = vec3(0.012, 0.016, 0.02) + vec3(0.10, 0.12, 0.14) * ring;
	ROUGHNESS = 0.12;
	SPECULAR = 0.9;
	ALPHA = mask * 0.72;
}
