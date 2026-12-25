## Door.gd (3D)
## Harita noktalarından birinde spawn olan kapı. Teslimat ANINDA DEĞİL: kart taşıyıcısı kapının etrafındaki
## KİLİT BÖLGESİNDE (çember, GameManager.DOOR_UNLOCK_RADIUS) terminali E ile DOOR_UNLOCK_TIME saniye kullanmalı.
## Çıkarsa / ölürse ilerleme sıfırlanır. Mantık host'ta (GameManager._update_door_unlock); burası sadece GÖRSEL:
## "Kapı" modeli yok — üstten kamerada kutu gibi duruyordu. Yerine TAHLİYE NOKTASI işareti (kullanıcı: "çıkış noktası
## olduğunu anlayabilmem lazım"): yerde ince çember (spatial_door_zone.gdshader) + etrafında uçuşan toz (_build_dust), ortadan yükselen
## ışık sütunu (spatial_door_beam.gdshader), ışık. Hepsi kehribar, kilit açılırken parlaklaşıp hızlanır; yazı YOK (kullanıcı: terminal + HUD yazısı yetiyor).
## GameManager.door_unlock'u okur.

extends Area3D

const ZONE_SHADER := preload("res://scenes/world/spatial_door_zone.gdshader")
const BEAM_SHADER := preload("res://scenes/world/spatial_door_beam.gdshader")
const BEAM_HEIGHT := 7.0
const BEAM_RADIUS_TOP := 0.9
const BEAM_RADIUS_BOTTOM := 0.55

const TERMINAL := preload("res://scenes/world/DoorTerminal.gd")

## Kart okuyuculu terminal (E): yuva sayısı = oda ayarındaki kart sayısı
var terminal: Node3D
var _zone_mat: ShaderMaterial
var _beam_mat: ShaderMaterial
var _light: OmniLight3D
var _dust: GPUParticles3D
var _reveal: Node
var _active := 0.0
var _active_written := false


func _init() -> void:
	# _init'te eklenir → ProximityReveal (_ready'de alt ağacı tarar) çemberi de yakınlığa göre gösterir
	var zone := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	var d: float = GameManager.DOOR_UNLOCK_RADIUS * 2.0 / 0.94  # shader çemberi UV 0.47 yarıçapta
	pm.size = Vector2(d, d)
	zone.mesh = pm
	zone.position.y = 0.04
	zone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_zone_mat = ShaderMaterial.new()
	_zone_mat.shader = ZONE_SHADER
	zone.material_override = _zone_mat
	add_child(zone)

	# Tahliye ışık sütunu (açık uçlu silindir, toplamalı)
	var beam := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = BEAM_RADIUS_TOP
	cm.bottom_radius = BEAM_RADIUS_BOTTOM
	cm.height = BEAM_HEIGHT
	cm.cap_top = false
	cm.cap_bottom = false
	beam.mesh = cm
	beam.position.y = BEAM_HEIGHT * 0.5
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_beam_mat = ShaderMaterial.new()
	_beam_mat.shader = BEAM_SHADER
	beam.material_override = _beam_mat
	add_child(beam)

	_build_dust()

	terminal = TERMINAL.new()
	terminal.name = "Terminal"
	add_child(terminal)
	terminal.build(GameManager.get_card_total())


const DUST_AMOUNT := 120
const DUST_LIFETIME := 4.0
const DUST_SIZE := 0.050
const DUST_COLOR := Color(1.0, 0.78, 0.45)
const DUST_ACTIVE_SPEED := 2.1     # kilit açılırken toz bu kadar hızlanır

## Çemberin üstünde ağır ağır uçuşan kehribar toz. ProximityReveal parçacıkları tanımaz → görünürlüğü _process verir.
func _build_dust() -> void:
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	pm.emission_ring_axis = Vector3.UP
	pm.emission_ring_radius = GameManager.DOOR_UNLOCK_RADIUS + 0.25
	pm.emission_ring_inner_radius = GameManager.DOOR_UNLOCK_RADIUS - 0.3
	pm.emission_ring_height = 0.2
	pm.direction = Vector3.UP
	pm.spread = 50.0
	pm.initial_velocity_min = 0.08
	pm.initial_velocity_max = 0.35
	pm.gravity = Vector3.ZERO
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.4
	pm.turbulence_noise_scale = 2.0
	pm.turbulence_influence_min = 0.02
	pm.turbulence_influence_max = 0.08
	pm.scale_min = 0.5
	pm.scale_max = 1.3
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, 0.2, 0.7, 1.0])
	fade.colors = PackedColorArray([Color(1, 1, 1, 0), Color(1, 1, 1, 0.75), Color(1, 1, 1, 0.55), Color(1, 1, 1, 0)])
	var ramp := GradientTexture1D.new()
	ramp.gradient = fade
	pm.color_ramp = ramp

	var dot := Gradient.new()
	dot.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0)])
	var tex := GradientTexture2D.new()
	tex.gradient = dot
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	tex.width = 32
	tex.height = 32
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.billboard_keep_scale = true
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = DUST_COLOR
	mat.albedo_texture = tex
	mat.disable_fog = true
	var quad := QuadMesh.new()
	quad.size = Vector2(DUST_SIZE, DUST_SIZE)
	quad.material = mat

	_dust = GPUParticles3D.new()
	_dust.name = "Dust"
	_dust.amount = DUST_AMOUNT
	_dust.lifetime = DUST_LIFETIME
	_dust.preprocess = DUST_LIFETIME
	_dust.process_material = pm
	_dust.draw_pass_1 = quad
	_dust.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_dust.position.y = 0.15
	var r: float = GameManager.DOOR_UNLOCK_RADIUS + 2.0
	_dust.visibility_aabb = AABB(Vector3(-r, -1.0, -r), Vector3(r * 2.0, 4.0, r * 2.0))
	_dust.visible = false
	add_child(_dust)


## Toz yalnız çıkış bu oyuncuya görünürken belirir (gizli çıkışın yerini ele vermesin)
func _update_dust() -> void:
	var shown := clampf(float(_reveal.get("_factor")), 0.0, 1.0) if _reveal else 1.0
	_dust.visible = shown > 0.01
	_dust.transparency = 1.0 - shown


## Görünürlük: yaklaşınca belirir (eski 16 → 7 m) ve SADECE kartı taşıyan görür.
## DOOR_CARRIER_ONLY false yapılırsa herkes yaklaşınca görür (kullanıcı: "sonra değiştirebiliriz").
const REVEAL_FAR := 10.0
const REVEAL_NEAR := 4.0
const DOOR_CARRIER_ONLY := true


func _ready() -> void:
	var pr := get_node_or_null("ProximityReveal")
	_reveal = pr
	if pr:
		pr.reveal_far = REVEAL_FAR
		pr.reveal_near = REVEAL_NEAR
		pr.carrier_only = DOOR_CARRIER_ONLY
	# Kapı kutusu (tscn'deki 1.4×2.4 BoxMesh) çizilmez — yerde sadece ince çember kalsın (kullanıcı: "kalın dikdörtgen
	# yerine yuvarlak ince çizgi, O gibi"). Düğüm silinmez: ProximityReveal _ready'de listesine aldı.
	var box := get_node_or_null("MeshInstance3D") as MeshInstance3D
	if box:
		box.mesh = null
	# tscn'deki "KAPI" yazısı boş (düğüm silinmez: ProximityReveal listesinde)
	var label := get_node_or_null("Label3D") as Label3D
	if label:
		label.text = ""
	_light = get_node_or_null("OmniLight3D")
	if _light:
		_light.light_color = UITheme.ACCENT


func _process(delta: float) -> void:
	_update_terminal(delta)
	_update_dust()
	# Aktiflik yumuşak geçsin (shader nabzı + renk)
	var want := 1.0 if GameManager.door_unlock > 0.0 else 0.0
	if is_equal_approx(_active, want) and _active_written:
		return   # geçiş bitti → shader parametrelerini her karede yeniden yazma
	_active = lerpf(_active, want, 1.0 - exp(-8.0 * delta))
	if absf(_active - want) < 0.002:
		_active = want
	_active_written = true
	_zone_mat.set_shader_parameter("active", _active)
	_beam_mat.set_shader_parameter("active", _active)
	_dust.speed_scale = lerpf(1.0, DUST_ACTIVE_SPEED, _active)


## Terminal ekranı ve yönü: çalışan oyuncunun kendi zaman sayacını izler (el hareketiyle aynı anda dolsun)
func _update_terminal(delta: float) -> void:
	var pl: Variant = GameManager.active_players.get(GameManager.get_unlocking_peer())
	if pl == null or not is_instance_valid(pl) or not pl.is_at_terminal():
		terminal.show_state(0.0, 0.0)
		terminal.turn_to(Vector3.INF, delta)
		return
	var t: float = pl.terminal_time()
	terminal.show_state(maxf(t, 0.001), t / GameManager.get_door_unlock_time())
	terminal.turn_to((pl as Node3D).global_position, delta)


## Door.tscn'deki body_entered bağlantısı için — artık girince teslim YOK (kilit süresi GameManager'da)
func _on_body_entered(_body: Node) -> void:
	pass
