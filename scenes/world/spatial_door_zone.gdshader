// spatial_door_zone.gdshader — Çıkış (tahliye) noktasının yer işareti (TacticalDark, Door.gd).
// Yerde düz bir PlaneMesh üstüne: ince kesintisiz çember ("O" — kullanıcı). Ortadaki oklar kullanıcı isteğiyle kaldırıldı;
// çemberin etrafındaki tozlar ayrı parçacık (Door.gd _build_dust).
// Hep kehribar (kullanıcı); biri kilit açarken çember parlaklaşıp nabız atar. Işıktan bağımsız (unshaded), karanlıkta da okunur.
// Hedef: Forward+ / masaüstü. Tek geçiş, doku okuması yok, dallanma yerine smoothstep/mix.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

group_uniforms durum;
uniform float active : hint_range(0.0, 1.0) = 0.0;            // biri kilit açıyorsa 1 (parlaklık + nabız)

group_uniforms gorunum;
uniform vec4 ring_color : source_color = vec4(1.0, 0.68, 0.25, 0.6);     // kehribar (UITheme.ACCENT)
uniform vec4 active_color : source_color = vec4(1.0, 0.68, 0.25, 0.9);   // aktifken daha opak
uniform float ring_width : hint_range(0.001, 0.05) = 0.006;   // çember yarı kalınlığı (UV; 3 m yarıçapta ~4 cm)
uniform float pulse_speed : hint_range(0.0, 12.0) = 6.0;      // aktifken nabız hızı (rad/sn)
uniform float pulse_amount : hint_range(0.0, 1.0) = 0.35;     // aktifken nabzın alfa genliği
group_uniforms;

const float RING_RADIUS = 0.47;      // çember (UV 0..0.5 yarıçap içinde — Door.gd düzlem boyutu buna göre)
const float EDGE_SOFT = 0.004;       // kenar yumuşatma (titreşmesin)

void fragment() {
	float r = length(UV - 0.5);
	float ring = 1.0 - smoothstep(ring_width, ring_width + EDGE_SOFT, abs(r - RING_RADIUS));
	float pulse = 1.0 - pulse_amount * active * (0.5 + 0.5 * sin(TIME * pulse_speed));
	ALBEDO = mix(ring_color.rgb, active_color.rgb, active);
	ALPHA = ring * mix(ring_color.a, active_color.a, active) * pulse;
}
