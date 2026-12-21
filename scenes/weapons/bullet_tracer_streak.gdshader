// bullet_tracer_streak.gdshader — Gercekci ince izli mermi (tracer) seridi (TacticalDark).
// 4 ucgenlik X-capraz serit uzerinde calisir: mermi dibinde (UV.y = 0) parlak fosfor noktasi,
// arkaya dogru (UV.y = 1) yumusakca sonen ince gercekci iz.
// Isik YOK, golge YOK, additive, tek gecis.
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

group_uniforms renk;
uniform vec4 core_color : source_color = vec4(1.0, 0.96, 0.82, 1.0);
uniform vec4 streak_color : source_color = vec4(1.0, 0.72, 0.28, 1.0);
uniform float strength : hint_range(0.0, 3.0) = 1.45;

group_uniforms sekil;
uniform float tail_power : hint_range(0.5, 4.0) = 1.85;
uniform float edge_power : hint_range(0.5, 5.0) = 2.4;
uniform float core_length : hint_range(0.02, 0.4) = 0.14;
group_uniforms;

void fragment() {
	// UV.y: 0 = mermi dibi (en parlak), 1 = kuyruk ucu (0)
	// UV.x: 0..1 serit genisligi, 0.5 = merkez eksen
	float along = clamp(UV.y, 0.0, 1.0);
	float tail = pow(1.0 - along, tail_power);
	// Kenarlara dogru yumusak ince profil + kuyruga dogru dogal incelme
	float dist_from_center = abs(UV.x - 0.5) * 2.0;
	float width_taper = mix(1.0, 0.35, along);
	float radial = pow(clamp(1.0 - dist_from_center / max(width_taper, 0.05), 0.0, 1.0), edge_power);
	// Dipte sicak fosfor noktasi, arkada sicak kehribar/hava izi
	float core_mix = 1.0 - smoothstep(0.0, core_length, along);
	vec3 col = mix(streak_color.rgb, core_color.rgb, core_mix);
	ALBEDO = col * strength * tail * radial;
}
