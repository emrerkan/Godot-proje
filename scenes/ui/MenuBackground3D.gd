## MenuBackground3D.gd — Ana menü + Lobi arka planı: karanlık taktik ızgara üzerinde el feneriyle devriye gezen askerler.
## Kendi World3D'si olan SubViewport (oyun dünyasından bağımsız). Tamamen görsel, ağ/oyun mantığı yok.
##  - Askerler: CharacterModel + rastgele karakter gövdesi, tüfek (HandRifle) + AimIdle üst gövde, Walk bacaklar.
##    Rastgele hedeflere yavaşça yürür, arada durup etrafı tarar, birbirinden kaçınır. Her birinin feneri var.
##  - Fare: yukarıdan fareye bakan spot ışık (eski 2D el feneri efektinin 3D hali). `light_color` lobide takım rengine döner.
## Kullanım: MainMenu/Lobby `preload(...).new()` → add_child (en altta), üstüne MenuOverlay.gdshader vinyeti.

extends "res://scenes/ui/SharpViewport.gd"  # 3D'yi ekranın gerçek çözünürlüğünde çizer (1920×1080'de net)

const CHARACTER_MODEL := preload("res://scenes/player/CharacterModel.tscn")
const UPPER_BODY := preload("res://scenes/player/UpperBodyLayer.gd")
const SPINE_TWIST := preload("res://scenes/player/SpineTwistModifier.gd")
const HAND_RIFLE := preload("res://scenes/player/HandRifle.gd")
const FLOOR_SHADER := preload("res://scenes/ui/MenuFloor.gdshader")
const GRATE_DIFFUSE := preload("res://asset model/haritalar/Map0_Labirent_v3/textures/bunker_steel_grate_2k_Diffuse.png")
const GRATE_ARM := preload("res://asset model/haritalar/Map0_Labirent_v3/textures/bunker_steel_grate_2k_arm.png")
const GRATE_NORMAL := preload("res://asset model/haritalar/Map0_Labirent_v3/textures/bunker_steel_grate_2k_nor_gl.png")

const SOLDIER_COUNT := 5
const CHARACTERS: Array[String] = ["Tank", "Visioner", "Runner", "Sniper", "Medic"]
const BOUNDS := Vector2(9.0, 5.0)         # devriye alanı (kameradan görünen zemin, ±x / ±z)
const WALK_SPEED := Vector2(0.85, 1.35)    # m/s
const WALK_ANIM_REF := 1.4                 # Walk animasyonu bu hızda 1.0x (ayak kaymasın)
const TURN_RATE := 1.6                     # rad/s
const SEPARATION := 2.2                    # bu mesafeden yakın askerler birbirinden uzaklaşır
# Yeni tasarımda sol-üst zemindeki 3D TACTICAL/DARK logosu (+ asker başı izdüşümü) için kaçınma köşesi
const LOGO_AVOID_MAX_X := -3.2
const LOGO_AVOID_MAX_Z := -0.6
const LOGO_AVOID_BUFFER := 1.4
const FOG_DENSITY := 0.0                   # hacimsel sis (0 = kapalı). Açınca ~%10 FPS; menü dumanı MenuOverlay'den geliyor
const RENDER_SCALE := 0.6                  # arka plan 3D çözünürlüğü (1 = tam)
const SOLDIER_BODY_LIGHT := false          # iGPU performansı: 5 ekstra OmniLight3D kapalı (geri almak için true yap)

## Fare el fenerinin rengi (Lobby takım rengine göre ayarlar)
var light_color: Color = UITheme.ACCENT:
	set(v):
		light_color = v
		if _mouse_light:
			_mouse_light.light_color = v

## MainMenu OYNA maddeleri: fener fareyi bırakıp maddenin ekrandaki noktasına kilitlenir ("fenerle oraya tutmak")
const BASE_ENERGY := 14.0
const FOCUS_ENERGY := 20.0
const FOCUS_FOLLOW := 4.0
var _focus_active := false
var _focus_point := Vector2.ZERO   # global (canvas) koordinat

var _vp: SubViewport
var _cam: Camera3D
var _mouse_light: SpotLight3D
var _mouse_target := Vector3.ZERO
var _walkers: Array[Dictionary] = []
var _rng := RandomNumberGenerator.new()
var avoid_logo_zone := false
var use_labyrinth_floor := false
var _floor_mesh: MeshInstance3D = null
var _floor_mat: ShaderMaterial = null


func _ready() -> void:
	# Ofsetler de sıfırlanmalı — set_anchors_preset ofsetleri koruyup boyutu 0 bırakıyordu
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rng.randomize()

	_vp = viewport  # SharpViewport'un SubViewport'u (boyutu ekran pikseline göre otomatik)
	_vp.own_world_3d = true
	# PERFORMANS (ölçüm 1080p, iGPU): tam menü 73 FPS, 3D arka plan kapalıyken 589 → arka plan pahalı.
	# Duman/vinyet altında kaldığı için düşük çözünürlük fark edilmez; MSAA gereksiz.
	_vp.msaa_3d = Viewport.MSAA_DISABLED
	_vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR  # FSR/FXAA bu iGPU'da pahalı çıktı (160 → 80-95 FPS)
	_vp.scaling_3d_scale = RENDER_SCALE

	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = UITheme.BG
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.3, 0.33, 0.42)
	env.environment.ambient_light_energy = 0.07 if SOLDIER_BODY_LIGHT else 0.13
	env.environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment.glow_enabled = true
	env.environment.glow_intensity = 0.5
	env.environment.set_glow_level(0, 0.0)   # pahalı tam-çözünürlük glow seviyesini kapat (SceneLighting ile tutarlı)
	# Hacimsel sis: fener ve fare ışığı sisin içinde huzme olarak görünür (BF1 dumanlı menü havası)
	env.environment.volumetric_fog_enabled = FOG_DENSITY > 0.0
	env.environment.volumetric_fog_density = FOG_DENSITY
	env.environment.volumetric_fog_albedo = Color(0.78, 0.82, 0.88)
	env.environment.volumetric_fog_anisotropy = 0.6   # ışık yönünde daha parlak (huzme)
	env.environment.volumetric_fog_length = 40.0
	_vp.add_child(env)

	_floor_mesh = MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(90, 60)
	_floor_mesh.mesh = pm
	_floor_mat = ShaderMaterial.new()
	_floor_mat.shader = FLOOR_SHADER
	_floor_mat.set_shader_parameter("grate_albedo", GRATE_DIFFUSE)
	_floor_mat.set_shader_parameter("grate_arm", GRATE_ARM)
	_floor_mat.set_shader_parameter("grate_normal", GRATE_NORMAL)
	_floor_mat.set_shader_parameter("use_grate", use_labyrinth_floor)
	_floor_mesh.material_override = _floor_mat
	_vp.add_child(_floor_mesh)

	_cam = Camera3D.new()
	_cam.fov = 42.0
	_vp.add_child(_cam)
	_cam.look_at_from_position(Vector3(0, 11.0, 8.0), Vector3(0, 0, 0.3))

	# Fareyi takip eden el feneri (yukarıdan, hafif önden)
	_mouse_light = SpotLight3D.new()
	_mouse_light.light_color = light_color
	_mouse_light.light_energy = BASE_ENERGY
	_mouse_light.spot_range = 24.0
	_mouse_light.spot_angle = 15.0
	_mouse_light.spot_attenuation = 0.8
	_mouse_light.shadow_enabled = true
	_vp.add_child(_mouse_light)

	# Ayarlar → Grafik → "Menü 3D arka planı" kapalıysa askerler yok (en pahalı kısım) — zemin + fare feneri kalır
	if bool(preload("res://scenes/settings/GameSettings.gd").get_value("menu_background")):
		for i in SOLDIER_COUNT:
			_spawn_soldier(i)


func _spawn_soldier(i: int) -> void:
	var root := Node3D.new()
	_vp.add_child(root)
	var model: Node3D = CHARACTER_MODEL.instantiate()
	model.transform = Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO)  # Player.tscn gibi 180° (model +Z'ye bakıyor)
	root.add_child(model)
	model.apply_outfit(CHARACTERS[i % CHARACTERS.size()])

	# Üst gövde tüfek pozu + omurga düzeltmesi + eldeki tüfek (Player ile aynı modifier zinciri)
	var sk: Skeleton3D = model.find_children("*", "Skeleton3D", true, false)[0]
	var ap: AnimationPlayer = model.find_children("*", "AnimationPlayer", true, false)[0]
	var upper: Node = UPPER_BODY.new()
	sk.add_child(upper)
	var twist: Node = SPINE_TWIST.new()
	sk.add_child(twist)
	var rifle: Node3D = HAND_RIFLE.build_weapon_mesh(CHARACTERS[i % CHARACTERS.size()])
	sk.add_child(rifle)
	var hand: Node = HAND_RIFLE.new()
	hand.rifle = rifle
	hand.aim_node = root
	sk.add_child(hand)
	if ap.has_animation(&"AimIdle"):
		upper.set_base(ap.get_animation(&"AimIdle"))

	# Asker feneri (gövdeyle döner, hafif aşağı bakar)
	var fl := SpotLight3D.new()
	fl.position = Vector3(0.25, 1.35, -0.5)
	fl.rotation_degrees = Vector3(-26, 0, 0)
	fl.light_color = Color(1.0, 0.93, 0.8)
	fl.light_energy = 9.0
	fl.spot_range = 11.0
	fl.spot_angle = 26.0
	fl.spot_attenuation = 0.7
	fl.shadow_enabled = false  # performans — sadece fare feneri gölge atar
	root.add_child(fl)
	# Gövde ışığı (SOLDIER_BODY_LIGHT = true yapılırsa geri açılır)
	if SOLDIER_BODY_LIGHT:
		var body := OmniLight3D.new()
		body.position = Vector3(0, 1.2, 0.4)
		body.light_energy = 0.9
		body.omni_range = 2.2
		body.light_color = Color(0.85, 0.88, 1.0)
		root.add_child(body)

	var pos := _random_target()
	root.position = pos
	var w := {
		"root": root, "ap": ap, "twist": twist, "hand": hand,
		"yaw": _rng.randf_range(-PI, PI), "speed": _rng.randf_range(WALK_SPEED.x, WALK_SPEED.y),
		"target": _random_target(), "pause": 0.0, "corr": 0.0, "scan": 0.0,
	}
	root.rotation.y = w["yaw"]
	_walkers.append(w)


func set_labyrinth_floor(enabled: bool) -> void:
	use_labyrinth_floor = enabled
	if _floor_mat:
		_floor_mat.set_shader_parameter("use_grate", enabled)


func set_avoid_logo_zone(enabled: bool) -> void:
	avoid_logo_zone = enabled
	if not enabled:
		return
	for w: Dictionary in _walkers:
		var root: Node3D = w["root"]
		if _in_logo_zone(root.position):
			root.position = _push_out_of_logo_zone(root.position)
		if _in_logo_zone(w["target"]):
			w["target"] = _random_target()


func _in_logo_zone(p: Vector3, pad: float = 0.0) -> bool:
	return avoid_logo_zone and p.x < LOGO_AVOID_MAX_X + pad and p.z < LOGO_AVOID_MAX_Z + pad


func _push_out_of_logo_zone(p: Vector3) -> Vector3:
	if not _in_logo_zone(p):
		return p
	var dx := LOGO_AVOID_MAX_X - p.x
	var dz := LOGO_AVOID_MAX_Z - p.z
	if dx < dz:
		p.x = LOGO_AVOID_MAX_X
	else:
		p.z = LOGO_AVOID_MAX_Z
	return p


func _random_target() -> Vector3:
	for _attempt in 16:
		var p := Vector3(_rng.randf_range(-BOUNDS.x, BOUNDS.x), 0, _rng.randf_range(-BOUNDS.y, BOUNDS.y))
		if not _in_logo_zone(p, 0.4):
			return p
	return Vector3(0.0, 0.0, 2.0)


func _process(delta: float) -> void:
	super(delta)  # SubViewport boyutunu ekran pikseline eşitle
	_update_mouse_light(delta)
	for w: Dictionary in _walkers:
		_update_soldier(w, delta)


func focus_light(global_point: Vector2) -> void:
	_focus_active = true
	_focus_point = global_point


func release_light() -> void:
	_focus_active = false


func _update_mouse_light(delta: float) -> void:
	if _cam == null:
		return
	# Menü maddesine kilitliyse oraya (biraz daha yavaş "savrularak"), değilse fareye
	var focused := _focus_active
	var local := get_global_transform().affine_inverse() * _focus_point if focused else get_local_mouse_position()
	var mp := to_viewport(local)
	var from := _cam.project_ray_origin(mp)
	var dir := _cam.project_ray_normal(mp)
	if absf(dir.y) > 0.001:
		var hit := from + dir * (-from.y / dir.y)
		_mouse_target = _mouse_target.lerp(hit, 1.0 - exp(-(FOCUS_FOLLOW if focused else 6.0) * delta))
	_mouse_light.light_energy = lerpf(_mouse_light.light_energy, FOCUS_ENERGY if focused else BASE_ENERGY, 1.0 - exp(-5.0 * delta))
	_mouse_light.position = _mouse_target + Vector3(0, 8.0, 2.5)
	_mouse_light.look_at(_mouse_target, Vector3.UP)


func _update_soldier(w: Dictionary, delta: float) -> void:
	var root: Node3D = w["root"]
	var ap: AnimationPlayer = w["ap"]
	var pos := root.position

	if w["pause"] > 0.0:
		# Durmuş: etrafı tara (yavaşça sağa-sola dön)
		w["pause"] -= delta
		w["scan"] += delta
		w["yaw"] = float(w["yaw"]) + sin(float(w["scan"]) * 1.3) * 0.6 * delta
		if ap.current_animation != &"Idle":
			ap.play(&"Idle", 0.3)
		ap.speed_scale = 1.0
	else:
		var to: Vector3 = w["target"] - pos
		to.y = 0
		if to.length() < 0.8:
			# Hedefe vardı: bazen dur, yeni hedef seç
			w["target"] = _random_target()
			if _rng.randf() < 0.45:
				w["pause"] = _rng.randf_range(1.2, 3.2)
				w["scan"] = 0.0
		var desired := to.normalized()
		# Diğer askerlerden uzak dur
		for o: Dictionary in _walkers:
			if o == w:
				continue
			var away: Vector3 = pos - (o["root"] as Node3D).position
			away.y = 0
			var d := away.length()
			if d > 0.01 and d < SEPARATION:
				desired += away / d * (SEPARATION - d) * 0.8
		# Yeni tasarımda sol-üstteki 3D zemin logosu bölgesine yaklaşan askerleri yumuşakça dışarı yönlendir
		if _in_logo_zone(pos, LOGO_AVOID_BUFFER):
			var dx := (LOGO_AVOID_MAX_X + LOGO_AVOID_BUFFER) - pos.x
			var dz := (LOGO_AVOID_MAX_Z + LOGO_AVOID_BUFFER) - pos.z
			if dx < dz:
				desired.x += clampf(dx / LOGO_AVOID_BUFFER, 0.2, 1.5) * 2.4
			else:
				desired.z += clampf(dz / LOGO_AVOID_BUFFER, 0.2, 1.5) * 2.4
		if desired.length() > 0.01:
			var want_yaw := atan2(-desired.x, -desired.z)
			w["yaw"] = rotate_toward(float(w["yaw"]), want_yaw, TURN_RATE * delta)
		var fwd := Vector3(-sin(float(w["yaw"])), 0, -cos(float(w["yaw"])))
		var next_pos := pos + fwd * float(w["speed"]) * delta
		if _in_logo_zone(next_pos):
			next_pos = _push_out_of_logo_zone(next_pos)
			if _in_logo_zone(w["target"], 0.4):
				w["target"] = _random_target()
		root.position = next_pos
		if ap.current_animation != &"Walk":
			ap.play(&"Walk", 0.3)
		ap.speed_scale = float(w["speed"]) / WALK_ANIM_REF
	root.rotation.y = w["yaw"]

	# Tüfek gövdenin önüne (Player._update_leg_facing ile aynı nişan düzeltmesi)
	var hand: Node = w["hand"]
	if hand.aim_valid:
		w["corr"] = clampf(float(w["corr"]) - float(hand.aim_error) * minf(10.0 * delta, 1.0), -1.4, 1.4)
	(w["twist"] as Node).twist = w["corr"]
