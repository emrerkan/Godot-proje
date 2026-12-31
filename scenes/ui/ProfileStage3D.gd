## ProfileStage3D.gd — PROFİL ekranının arka planı: ana menünün ızgara zemini, aynı tepeden açı, ama YAKIN.
## Ortada seçili operatör (ya da GÜÇ sekmesinde güç nesnesi) kehribar fener ışığında durur; arkada fenerli bir devriye geçer.
##  - show_operator(ad) / show_power(ağaç): ışık kısa bir an kısılır, nesne değişir (nişan pozu bu sırada oturur).
##  - set_zoom(1.0-1.07): sekmeye göre hafif yaklaşma. burst(): satın almada ışık + kıvılcım.
##  - set_active(false): çizim ve işlem tamamen durur (PROFİL kapalıyken maliyeti yok).
## Tamamen görsel; veri/oyun mantığı yok. MainMenu, MenuOverlay'in ALTINA ekler (duman + vinyet ortak).

extends "res://scenes/ui/SharpViewport.gd"

const CHARACTER_MODEL := preload("res://scenes/player/CharacterModel.tscn")
const UPPER_BODY := preload("res://scenes/player/UpperBodyLayer.gd")
const SPINE_TWIST := preload("res://scenes/player/SpineTwistModifier.gd")
const HAND_RIFLE := preload("res://scenes/player/HandRifle.gd")
const FLOOR_SHADER := preload("res://scenes/ui/MenuFloor.gdshader")
const GRATE := "res://asset model/haritalar/Map0_Labirent_v3/textures/bunker_steel_grate_2k_"
const POWER_MODELS := {"bomb": "Grenade", "heal": "Health", "sat": "Satellite", "flash": "Flashbang", "smoke": "Smoke", "trap": "Trap"}

const LOOK_AT := Vector3(0.62, 0.25, 0.10)      # nesne ekranın solunda-ortasında kalsın (sağda bilgi kartı var)
const CAM_OFFSET := Vector3(0.0, 4.15, 3.80)
const FOV := 42.0
const DESIGN_ASPECT := 16.0 / 9.0
const RENDER_SCALE := 0.8
const KEY_ENERGY := 20.0
const SWAP_TIME := 0.14                         # ışığın kısılma süresi; nesne tam karanlıkta değişir
const OPERATOR_POS := Vector3(0.0, 0.0, 0.25)
const OPERATOR_YAW := PI - 0.35
const POWER_SIZE := 1.15
const PATROL_PATH: Array[Vector3] = [Vector3(-5.0, 0, -3.1), Vector3(4.6, 0, -2.7)]
const PATROL_SPEED := 0.95
const WALK_ANIM_REF := 1.4
## Gövdesiz devriye fenerleri (kartların arkasında kalan nöbetçiler): konum, yön
const SWEEPS := [[Vector3(-2.2, 1.35, -1.9), 2.6], [Vector3(3.9, 1.35, -0.9), 0.6]]

var _cam: Camera3D
var _key: SpotLight3D
var _mouse_light: SpotLight3D
var _mouse_at := Vector3.ZERO
var _sparks: CPUParticles3D
var _actors := {}            # operatör adı → {root, ap, twist, hand, corr, fresh}
var _powers := {}            # ağaç id → Node3D
var _shown := ""             # "op:Tank" / "pw:bomb"
var _patrol := {}
var _patrol_to := 1
var _sweeps: Array[SpotLight3D] = []
var _zoom := 1.0
var _zoom_to := 1.0
var _clock := 0.0
var _tween: Tween


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	viewport.own_world_3d = true
	viewport.msaa_3d = Viewport.MSAA_2X
	viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	viewport.scaling_3d_scale = RENDER_SCALE
	_build_world()
	set_active(false)


func set_active(on: bool) -> void:
	set_process(on)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED
	for n: String in _actors:
		(_actors[n]["root"] as Node).process_mode = PROCESS_MODE_INHERIT if on and _shown == "op:" + n else PROCESS_MODE_DISABLED
	if not _patrol.is_empty():
		(_patrol["root"] as Node).process_mode = PROCESS_MODE_INHERIT if on else PROCESS_MODE_DISABLED


func show_operator(character: String) -> void:
	_swap("op:" + character)


func show_power(tree: String) -> void:
	_swap("pw:" + tree)


func set_zoom(z: float) -> void:
	_zoom_to = z


## Satın alma / ödül: ışık parlar, yerden kıvılcım kalkar
func burst() -> void:
	if _key == null:
		return
	_sparks.restart()
	_light_tween()
	_key.light_energy = KEY_ENERGY * 2.3
	_tween.tween_property(_key, "light_energy", KEY_ENERGY, 0.55).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _light_tween() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = create_tween()


func _swap(id: String) -> void:
	if id == _shown:
		return
	var first := _shown.is_empty()
	_shown = id
	_light_tween()
	if first:
		_apply_shown()
		_key.light_energy = 0.0
	else:
		_tween.tween_property(_key, "light_energy", 0.6, SWAP_TIME)
		_tween.tween_callback(_apply_shown)
		_tween.tween_interval(0.06)
	_tween.tween_property(_key, "light_energy", KEY_ENERGY, 0.38).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _apply_shown() -> void:
	var kind := _shown.get_slice(":", 0)
	var what := _shown.get_slice(":", 1)
	if kind == "op" and not _actors.has(what):
		var a := _make_actor(what)
		(a["root"] as Node3D).position = OPERATOR_POS
		(a["root"] as Node3D).rotation.y = OPERATOR_YAW
		(a["ap"] as AnimationPlayer).play(&"Idle")
		_actors[what] = a
	elif kind == "pw" and not _powers.has(what):
		_powers[what] = _make_power(what)
	for n: String in _actors:
		var on := _shown == "op:" + n
		var root: Node3D = _actors[n]["root"]
		root.visible = on
		root.process_mode = PROCESS_MODE_INHERIT if on else PROCESS_MODE_DISABLED
	for t: String in _powers:
		(_powers[t] as Node3D).visible = _shown == "pw:" + t


# ─────────────────────────────────────────────
#  Sahne
# ─────────────────────────────────────────────

func _build_world() -> void:
	var we := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.016, 0.019, 0.024)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.40, 0.41, 0.44)
	e.ambient_light_energy = 0.30
	e.tonemap_mode = Environment.TONE_MAPPER_ACES
	e.glow_enabled = true
	e.glow_intensity = 0.45
	e.set_glow_level(0, 0.0)
	we.environment = e
	viewport.add_child(we)

	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(60, 40)
	ground.mesh = pm
	var mat := ShaderMaterial.new()
	mat.shader = FLOOR_SHADER
	mat.set_shader_parameter("grate_albedo", load(GRATE + "Diffuse.png"))
	mat.set_shader_parameter("grate_arm", load(GRATE + "arm.png"))
	mat.set_shader_parameter("grate_normal", load(GRATE + "nor_gl.png"))
	mat.set_shader_parameter("use_grate", true)
	mat.set_shader_parameter("line_color", Color(0.40, 0.41, 0.42))
	ground.material_override = mat
	viewport.add_child(ground)

	var moon := DirectionalLight3D.new()
	moon.rotation_degrees = Vector3(-42.0, 22.0, 0.0)
	moon.light_color = Color(0.86, 0.89, 0.96)
	moon.light_energy = 0.16
	viewport.add_child(moon)

	_key = _spot(Vector3(0, 8.0, 2.5), Vector3(0, 0, -0.05), UITheme.ACCENT, KEY_ENERGY, 10.2, 24.0)
	_key.shadow_enabled = true
	# Kameradan gelen zayıf beyaz dolgu: yüz ve tüfek karanlıkta kaybolmasın
	_spot(Vector3(0.4, 3.6, 3.6), Vector3(0, 0.9, 0.2), Color(0.86, 0.90, 1.0), 1.1, 12.0, 13.5)
	# Fareyi izleyen fener (ana menüdekinin aynısı, nesnenin üstünde kısılır)
	_mouse_light = _spot(Vector3(0, 8.0, 2.5), Vector3.ZERO, UITheme.ACCENT, 0.0, 8.0, 24.0)

	_cam = Camera3D.new()
	viewport.add_child(_cam)
	_cam.look_at_from_position(LOOK_AT + CAM_OFFSET, LOOK_AT)
	_cam.current = true

	_build_particles()

	# Ayarlar → Grafik → "Menü 3D arka planı" kapalıysa devriye yok (ana menüyle aynı kural)
	if bool(preload("res://scenes/settings/GameSettings.gd").get_value("menu_background")):
		_patrol = _make_actor("Tank")
		var root: Node3D = _patrol["root"]
		root.position = PATROL_PATH[0]
		root.rotation.y = _yaw_to(PATROL_PATH[1] - PATROL_PATH[0])
		(_patrol["ap"] as AnimationPlayer).play(&"Walk")
		(_patrol["ap"] as AnimationPlayer).speed_scale = PATROL_SPEED / WALK_ANIM_REF
		var torch := _make_torch(7.0)
		torch.position = Vector3(0.25, 1.35, -0.5)
		root.add_child(torch)
		for s: Array in SWEEPS:
			var l := _make_torch(6.0)
			l.position = s[0]
			l.rotation.y = s[1]
			viewport.add_child(l)
			_sweeps.append(l)


func _spot(pos: Vector3, at: Vector3, col: Color, energy: float, angle: float, reach: float) -> SpotLight3D:
	var s := SpotLight3D.new()
	viewport.add_child(s)
	s.look_at_from_position(pos, at)
	s.light_color = col
	s.light_energy = energy
	s.spot_range = reach
	s.spot_angle = angle
	s.spot_attenuation = 0.8
	return s


func _make_torch(energy: float) -> SpotLight3D:
	var f := SpotLight3D.new()
	f.rotation_degrees = Vector3(-24, 0, 0)
	f.light_color = Color(1.0, 0.93, 0.8)
	f.light_energy = energy
	f.spot_range = 11.0
	f.spot_angle = 26.0
	f.spot_attenuation = 0.7
	return f


## Player / MenuBackground3D ile aynı modifier zinciri: UpperBodyLayer(AimIdle) → SpineTwist → HandRifle
func _make_actor(character: String) -> Dictionary:
	var root := Node3D.new()
	viewport.add_child(root)
	var model: Node3D = CHARACTER_MODEL.instantiate()
	model.transform = Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO)
	root.add_child(model)
	model.call("apply_outfit", character)
	var sk: Skeleton3D = model.find_children("*", "Skeleton3D", true, false)[0]
	var ap: AnimationPlayer = model.find_children("*", "AnimationPlayer", true, false)[0]
	var upper: Node = UPPER_BODY.new()
	sk.add_child(upper)
	var twist: Node = SPINE_TWIST.new()
	sk.add_child(twist)
	var rifle: Node3D = HAND_RIFLE.build_weapon_mesh(character)
	sk.add_child(rifle)
	var hand: Node = HAND_RIFLE.new()
	hand.rifle = rifle
	hand.aim_node = root
	sk.add_child(hand)
	if ap.has_animation(&"AimIdle"):
		upper.set_base(ap.get_animation(&"AimIdle"))
	return {"root": root, "ap": ap, "twist": twist, "hand": hand, "corr": 0.0, "age": 0.0}


## Güç modelini ortalar, tabanını zemine oturtur, en uzun kenarını POWER_SIZE yapar
func _make_power(tree: String) -> Node3D:
	var pivot := Node3D.new()
	viewport.add_child(pivot)
	var scene := load("res://asset model/PowerUp_%s.glb" % POWER_MODELS.get(tree, "Grenade")) as PackedScene
	if scene == null:
		return pivot
	var model: Node3D = scene.instantiate()
	pivot.add_child(model)
	var box := AABB()
	var first := true
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var b: AABB = mi.global_transform * mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	var c := box.get_center()
	model.position -= Vector3(c.x, box.position.y, c.z)
	pivot.scale = Vector3.ONE * (POWER_SIZE / maxf(box.get_longest_axis_size(), 0.01))
	pivot.rotation.y = deg_to_rad(70.0 if tree == "sat" else 26.0)
	return pivot


func _build_particles() -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * 0.035
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	var grad := GradientTexture2D.new()
	grad.fill = GradientTexture2D.FILL_RADIAL
	grad.fill_from = Vector2(0.5, 0.5)
	grad.fill_to = Vector2(0.5, 0.0)
	grad.width = 32
	grad.height = 32
	grad.gradient = Gradient.new()
	grad.gradient.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, 0)])
	m.albedo_texture = grad
	quad.material = m
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, 0.3, 0.7, 1.0])
	fade.colors = PackedColorArray([Color(1, 1, 1, 0), Color(1, 1, 1, 0.8), Color(1, 1, 1, 0.8), Color(1, 1, 1, 0)])

	var dust := CPUParticles3D.new()
	dust.mesh = quad
	dust.amount = 44
	dust.lifetime = 6.0
	dust.preprocess = 6.0
	dust.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	dust.emission_box_extents = Vector3(1.1, 1.0, 0.9)
	dust.gravity = Vector3.ZERO
	dust.direction = Vector3.UP
	dust.spread = 180.0
	dust.initial_velocity_min = 0.02
	dust.initial_velocity_max = 0.08
	dust.scale_amount_min = 0.4
	dust.scale_amount_max = 1.2
	dust.color = Color(1.0, 0.72, 0.38, 0.75)
	dust.color_ramp = fade
	dust.position = Vector3(0, 1.1, 0.4)
	viewport.add_child(dust)

	_sparks = CPUParticles3D.new()
	_sparks.mesh = quad
	_sparks.amount = 60
	_sparks.lifetime = 1.3
	_sparks.one_shot = true
	_sparks.explosiveness = 0.92
	_sparks.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	_sparks.emission_sphere_radius = 0.55
	_sparks.direction = Vector3.UP
	_sparks.spread = 28.0
	_sparks.gravity = Vector3(0, -1.2, 0)
	_sparks.initial_velocity_min = 1.0
	_sparks.initial_velocity_max = 2.8
	_sparks.scale_amount_min = 0.4
	_sparks.scale_amount_max = 1.1
	_sparks.color = Color(1.0, 0.76, 0.42, 1.0)
	_sparks.color_ramp = fade
	_sparks.position = Vector3(0, 0.2, 0.25)
	_sparks.emitting = false
	viewport.add_child(_sparks)


# ─────────────────────────────────────────────
#  Her kare
# ─────────────────────────────────────────────

func _process(delta: float) -> void:
	super(delta)
	_clock += delta
	_update_camera(delta)
	_update_mouse_light(delta)
	for n: String in _actors:
		if _shown == "op:" + n:
			_settle_aim(_actors[n], delta)
	for t: String in _powers:
		if _shown == "pw:" + t:
			(_powers[t] as Node3D).rotate_y(0.22 * delta)
	if not _patrol.is_empty():
		_update_patrol(delta)
	for i: int in _sweeps.size():
		_sweeps[i].rotation.y = float(SWEEPS[i][1]) + sin(_clock * 0.35 + i * 2.1) * 0.55


func _update_camera(delta: float) -> void:
	_zoom = lerpf(_zoom, _zoom_to, 1.0 - exp(-4.5 * delta))
	var t := tan(deg_to_rad(FOV) * 0.5) / _zoom
	# 16:9'dan dar ekranda yatay açı sabit kalır → nesne, orantılı küçülen kartların arasında aynı yerde durur
	if size.x / maxf(size.y, 1.0) >= DESIGN_ASPECT:
		_cam.keep_aspect = Camera3D.KEEP_HEIGHT
	else:
		_cam.keep_aspect = Camera3D.KEEP_WIDTH
		t *= DESIGN_ASPECT
	_cam.fov = rad_to_deg(atan(t) * 2.0)


func _update_mouse_light(delta: float) -> void:
	var mp := to_viewport(get_local_mouse_position())
	var from := _cam.project_ray_origin(mp)
	var dir := _cam.project_ray_normal(mp)
	if dir.y < -0.05:
		_mouse_at = _mouse_at.lerp(from + dir * (-from.y / dir.y), 1.0 - exp(-6.0 * delta))
	_mouse_light.light_energy = KEY_ENERGY * 0.7 * smoothstep(1.2, 2.4, _mouse_at.length())
	_mouse_light.look_at_from_position(_mouse_at + Vector3(0, 8.0, 2.5), _mouse_at)


## Tüfeği gövdenin önüne getirir (Player._update_leg_facing ile aynı düzeltme); yeni gelen operatörde hızlı oturur
func _settle_aim(a: Dictionary, delta: float) -> void:
	var hand: Node = a["hand"]
	a["age"] = float(a["age"]) + delta
	var gain := 24.0 if float(a["age"]) < 0.5 else 10.0
	if hand.aim_valid:
		a["corr"] = clampf(float(a["corr"]) - float(hand.aim_error) * minf(gain * delta, 0.5), -1.4, 1.4)
	(a["twist"] as Node).twist = a["corr"]


func _yaw_to(d: Vector3) -> float:
	return atan2(-d.x, -d.z)


func _update_patrol(delta: float) -> void:
	_settle_aim(_patrol, delta)
	var root: Node3D = _patrol["root"]
	var to := PATROL_PATH[_patrol_to] - root.position
	if to.length() < 0.3:
		_patrol_to = 1 - _patrol_to
		return
	root.rotation.y = rotate_toward(root.rotation.y, _yaw_to(to), 1.6 * delta)
	root.position += to.normalized() * PATROL_SPEED * delta
