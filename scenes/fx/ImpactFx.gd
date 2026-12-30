## ImpactFx.gd — mermi duvar/engel isabeti, YÜZEYE GÖRE (statik, class_name YOK — kullananlar preload eder).
## Tamamen YEREL görsel (Bullet._physics_process çağırır; ağ yok, oyun mantığı yok). Headless'ta no-op.
##   beton/taş  → gri toz pufu + küçük kırıntı + kısık çarpma parlaması
##   kum/toprak → daha büyük ten rengi toz pufu
##   metal      → uzun kıvılcım çizgileri + parlama
##   ahşap      → kıymık + kahverengi toz
## + mermi deliği (Decal, HOLE_LIFE sn, en çok MAX_HOLES, havuzlu; ışıklı → karanlıkta/siste parlamaz).
## Yüzey: çarpışma gövdesinin ebeveyni MeshInstance3D → en çok üçgenli yüzeyinin malzeme adı (mesh başına bir kez,
## önbellekli). Bilinçli basitleştirme: çok malzemeli mesh'te isabet üçgeni ARANMAZ.
##   spawn(tree, pos, normal, collider, big)  — big: özel silah (büyük kıvılcım, yüzeyden bağımsız)
##   trap_snap(tree, pos)                     — tuzak kapanması (kıvılcım + toz)
##   prewarm(rig)                             — yükleme perdesi arkasında shader derlemesi

extends RefCounted

enum Surface { CONCRETE, SAND, METAL, WOOD }

const DUST := preload("res://scenes/fx/DustEmitter.gd")   # aynı ışıklı toz quad'ı/shader'ı paylaşılır
const SFX := preload("res://scenes/audio/Sfx.gd")

const DEBRIS := preload("res://scenes/fx/DebrisBurst.gd")
static var _streak_mesh: ArrayMesh = null
const MAX_ACTIVE := 14
const METAL_SOUND_MIN_GAP_MS := 45
static var _last_metal_sound_ms := -100000
const HOLDER_LIFE := 0.55
const FLASH_LIFE := 0.065
const MAX_CAMERA_DIST := 75.0
const MAX_DUST := 10
const DUST_LIFE := 0.6
const DUST_AMOUNT := 6
const MAX_HOLES := 30
const HOLE_LIFE := 5.0
const HOLE_FADE := 1.0
const HOLE_SIZE := 0.24

const FLASH_COLOR := Color(1.0, 0.9, 0.65)

## Malzeme adı parçaları (küçük harf), SIRAYLA denenir; hiçbiri yoksa beton
const RULES: Array = [
	[Surface.SAND, ["sandbag", "adobe", "burlap", "tent", "tarp", "fabric"]],
	[Surface.CONCRETE, ["concrete", "sandstone", "rock", "boulder", "brick", "marble", "stone", "tile", "asphalt", "plaster"]],
	[Surface.METAL, ["metal", "steel", "iron", "brass", "rust", "hull", "humvee", "container", "forklift", "crane", "tokamak",
		"server", "barrel", "generator", "power_box", "pipes", "train", "truck", "limo", "enamel", "quonset", "forest_camo"]],
	[Surface.WOOD, ["wood", "timber", "plank", "parquet", "mahogany", "bark", "log", "crate", "cardboard", "trunk", "stump"]],
	[Surface.SAND, ["sand", "soil", "mud", "dirt", "gravel", "earth", "mossfloor", "leaves", "needles", "ballast"]],
]

static var _active: Array = []
static var _surface_cache: Dictionary = {}   # MeshInstance3D instance id → Surface
static var _spark_mesh: BoxMesh = null
static var _chip_mesh: BoxMesh = null
static var _splinter_mesh: BoxMesh = null
static var _flash_mesh: QuadMesh = null
static var _dust_procs: Dictionary = {}      # Surface → ParticleProcessMaterial
static var _dust_pool: Array[GPUParticles3D] = []
static var _dust_next := 0
static var _holes: Array[Decal] = []
static var _hole_next := 0
static var _hole_tex: ImageTexture = null


static func _headless() -> bool:
	return DisplayServer.get_name() == "headless"


# ─────────────────────────────────────────────
#  Yüzey tanıma
# ─────────────────────────────────────────────

static func classify(material_name: String) -> Surface:
	var nm := material_name.to_lower()
	for rule: Array in RULES:
		for word: String in rule[1]:
			if word in nm:
				return rule[0] as Surface
	return Surface.CONCRETE


static func _hit_mesh(collider: Object) -> MeshInstance3D:
	if not is_instance_valid(collider) or not (collider is StaticBody3D):
		return null
	return (collider as Node).get_parent() as MeshInstance3D


static func surface_of(collider: Object) -> Surface:
	var mi := _hit_mesh(collider)
	if mi == null or mi.mesh == null:
		return Surface.CONCRETE
	var id := mi.get_instance_id()
	if _surface_cache.has(id):
		return _surface_cache[id] as Surface
	var best := 0
	var best_len := -1
	var am := mi.mesh as ArrayMesh
	if am != null:
		for s in am.get_surface_count():
			var n := am.surface_get_array_index_len(s)
			if n <= 0:
				n = am.surface_get_array_len(s)
			if n > best_len:
				best_len = n
				best = s
	var mat := mi.get_active_material(best) if mi.mesh.get_surface_count() > 0 else null
	var result := classify(mat.resource_name if mat != null else "")
	_surface_cache[id] = result
	return result


# ─────────────────────────────────────────────
#  Kaynaklar
# ─────────────────────────────────────────────

static func _ensure_resources() -> void:
	if _spark_mesh != null:
		return
	var sm := StandardMaterial3D.new()
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	sm.disable_fog = true   # toplamalı + sis = sis rengi iki kez eklenir (siluet sızar)
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.vertex_color_use_as_albedo = true
	sm.cull_mode = BaseMaterial3D.CULL_DISABLED
	sm.disable_receive_shadows = true
	_spark_mesh = BoxMesh.new()
	_spark_mesh.size = Vector3(0.035, 0.28, 0.035)
	_spark_mesh.material = sm

	_chip_mesh = BoxMesh.new()
	_chip_mesh.size = Vector3(0.07, 0.08, 0.06)
	_chip_mesh.material = _solid_mat(Color(0.34, 0.32, 0.30))
	_splinter_mesh = BoxMesh.new()
	_splinter_mesh.size = Vector3(0.04, 0.26, 0.03)
	_splinter_mesh.material = _solid_mat(Color(0.48, 0.32, 0.18))

	var g := Gradient.new()
	g.set_color(0, Color(1.0, 1.0, 1.0, 1.0))
	g.set_color(1, Color(1.0, 0.55, 0.15, 0.0))
	g.set_offset(0, 0.25)
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	tex.width = 24
	tex.height = 24
	var fm := StandardMaterial3D.new()
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	fm.disable_fog = true   # toplamalı + sis = sis rengi iki kez eklenir (siluet sızar)
	fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	fm.billboard_keep_scale = true
	fm.albedo_color = FLASH_COLOR * 1.8
	fm.albedo_texture = tex
	fm.disable_receive_shadows = true
	_flash_mesh = QuadMesh.new()
	_flash_mesh.size = Vector2(0.32, 0.32)
	_flash_mesh.material = fm

	# Toz rengi DustEmitter'ın dust_color'ıyla çarpılır (parçacık COLOR)
	DUST._ensure_resources()
	_dust_procs[Surface.CONCRETE] = _dust_proc(Color(1.0, 1.04, 1.1), 0.75)
	_dust_procs[Surface.SAND] = _dust_proc(Color(1.25, 1.05, 0.72), 0.9)
	_dust_procs[Surface.WOOD] = _dust_proc(Color(0.95, 0.75, 0.52), 0.55)

	_hole_tex = _make_hole_tex()


static func _solid_mat(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 1.0
	return m


static func _dust_proc(tint: Color, alpha: float) -> ParticleProcessMaterial:
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.08
	pm.direction = Vector3(0.0, 0.2, -1.0).normalized()   # yayıcı -Z = duvar normali
	pm.spread = 38.0
	pm.initial_velocity_min = 1.2
	pm.initial_velocity_max = 3.6
	pm.damping_min = 4.5
	pm.damping_max = 6.5
	pm.gravity = Vector3(0.0, -0.9, 0.0)
	pm.angle_min = 0.0
	pm.angle_max = 360.0
	pm.scale_min = 0.55
	pm.scale_max = 0.95
	var curve := Curve.new()
	curve.add_point(Vector2(0.0, 0.4))
	curve.add_point(Vector2(0.3, 0.9))
	curve.add_point(Vector2(1.0, 1.0))
	var ct := CurveTexture.new()
	ct.curve = curve
	pm.scale_curve = ct
	var ramp := Gradient.new()
	ramp.set_color(0, Color(tint.r, tint.g, tint.b, alpha))
	ramp.set_color(1, Color(tint.r, tint.g, tint.b, 0.0))
	ramp.add_point(0.35, Color(tint.r, tint.g, tint.b, alpha * 0.65))
	var rt := GradientTexture1D.new()
	rt.gradient = ramp
	rt.use_hdr = true
	pm.color_ramp = rt
	pm.lifetime_randomness = 0.3
	return pm


## Koyu delik + soluk, düzensiz kırık halkası
static func _make_hole_tex() -> ImageTexture:
	const SZ := 32
	var img := Image.create(SZ, SZ, false, Image.FORMAT_RGBA8)
	for y in SZ:
		var fy := (float(y) + 0.5) / float(SZ) * 2.0 - 1.0
		for x in SZ:
			var fx := (float(x) + 0.5) / float(SZ) * 2.0 - 1.0
			var ang := atan2(fy, fx)
			var r := sqrt(fx * fx + fy * fy) * (1.0 + 0.18 * sin(ang * 5.0) + 0.1 * sin(ang * 9.0 + 1.3))
			var core := 1.0 - smoothstep(0.32, 0.46, r)
			var rim := (1.0 - smoothstep(0.55, 0.95, r)) * 0.55
			var v := lerpf(0.16, 0.015, core)
			img.set_pixel(x, y, Color(v, v * 0.92, v * 0.85, maxf(core, rim)))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


# ─────────────────────────────────────────────
#  Parçalar
# ─────────────────────────────────────────────

static func _make_sparks(count: int, speed: float, life: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.mesh = _spark_mesh
	p.amount = count
	p.lifetime = life
	p.one_shot = true
	p.explosiveness = 1.0
	p.local_coords = false
	p.particle_flag_align_y = true
	p.direction = Vector3(0.0, 0.15, -1.0)    # holder -Z = duvar normali
	p.spread = 55.0
	p.initial_velocity_min = speed * 0.45
	p.initial_velocity_max = speed
	p.gravity = Vector3(0.0, -16.0, 0.0)
	p.damping_min = 2.0
	p.damping_max = 4.5
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.3
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1.0, 0.95, 0.75, 1.0))
	ramp.set_color(1, Color(1.0, 0.35, 0.05, 0.0))
	ramp.add_point(0.35, Color(1.0, 0.78, 0.38, 0.95))
	p.color = Color.WHITE
	p.color_ramp = ramp
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return p


static func _make_chips(mesh: BoxMesh, count: int) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.mesh = mesh
	p.amount = count
	p.lifetime = 0.45
	p.one_shot = true
	p.explosiveness = 1.0
	p.local_coords = false
	p.particle_flag_align_y = true
	p.direction = Vector3(0.0, 0.35, -1.0)
	p.spread = 48.0
	p.initial_velocity_min = 2.0
	p.initial_velocity_max = 5.0
	p.gravity = Vector3(0.0, -18.0, 0.0)
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.4
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return p


static func _add_flash(holder: Node3D, size: float, life: float) -> void:
	var flash := MeshInstance3D.new()
	flash.mesh = _flash_mesh
	flash.scale = Vector3.ONE * size
	flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(flash)
	var tw := flash.create_tween()
	tw.tween_property(flash, "scale", Vector3.ONE * 0.001, life).set_ease(Tween.EASE_OUT)
	tw.tween_callback(flash.hide)


static func _new_dust(parent: Node) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.name = "ImpactDust"
	p.top_level = true
	p.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	p.amount = DUST_AMOUNT
	p.lifetime = DUST_LIFE
	p.one_shot = true
	p.explosiveness = 1.0
	p.fixed_fps = 0
	p.local_coords = false
	p.emitting = false
	p.draw_pass_1 = DUST._mesh
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-3, -2, -3), Vector3(6, 4, 6))
	parent.add_child(p)
	return p


static func _puff(scene: Node, xf: Transform3D, surface: Surface, size: float) -> void:
	for i in range(_dust_pool.size() - 1, -1, -1):
		if not is_instance_valid(_dust_pool[i]):
			_dust_pool.remove_at(i)
	var p: GPUParticles3D
	if _dust_pool.size() < MAX_DUST:
		p = _new_dust(scene)
		_dust_pool.append(p)
	else:
		_dust_next = (_dust_next + 1) % _dust_pool.size()
		p = _dust_pool[_dust_next]
	p.process_material = _dust_procs.get(surface, _dust_procs[Surface.CONCRETE])
	p.global_transform = xf
	p.set_instance_shader_parameter(&"size_mult", size)
	p.set_instance_shader_parameter(&"seed", randf() * 100.0)
	p.restart()


static func _new_hole() -> Decal:
	var d := Decal.new()
	d.name = "BulletHole"
	d.texture_albedo = _hole_tex
	d.size = Vector3(HOLE_SIZE, 0.3, HOLE_SIZE)
	d.cull_mask = 1               # yalnız harita (karakter mesh'leri katman 20'de → delik üstlerine bulaşmaz)
	d.normal_fade = 0.35          # dik yüzeylere sürülmesin
	d.distance_fade_enabled = true
	d.distance_fade_begin = 60.0
	d.distance_fade_length = 10.0
	return d


## Delik yalnız GÖRÜNEN harita mesh'ine (sınır duvarı / hareketli gövde yok). Decal gerçek geometriye izdüşer →
## sadeleştirilmiş çarpışma kabuğu yüzeyden uzaksa havada asılı leke oluşmaz.
static func _hole(scene: Node, pos: Vector3, nrm: Vector3, collider: Object) -> void:
	var mi := _hit_mesh(collider)
	if mi == null or not mi.is_visible_in_tree():
		return
	for i in range(_holes.size() - 1, -1, -1):
		if not is_instance_valid(_holes[i]):
			_holes.remove_at(i)
	var d: Decal
	if _holes.size() < MAX_HOLES:
		d = _new_hole()
		scene.add_child(d)
		_holes.append(d)
	else:
		_hole_next = (_hole_next + 1) % _holes.size()
		d = _holes[_hole_next]
	# Decal -Y yönüne izdüşer → +Y = yüzey normali
	var side := nrm.cross(Vector3.UP if absf(nrm.y) < 0.95 else Vector3.RIGHT).normalized()
	d.global_transform = Transform3D(Basis(side, nrm, side.cross(nrm)).rotated(nrm, randf() * TAU), pos)
	d.reset_physics_interpolation()
	d.modulate = Color.WHITE
	d.visible = true
	var old: Tween = d.get_meta("tween") if d.has_meta("tween") else null
	if old != null and old.is_valid():
		old.kill()
	var tw := d.create_tween()
	tw.tween_interval(HOLE_LIFE - HOLE_FADE)
	tw.tween_property(d, "modulate:a", 0.0, HOLE_FADE)
	tw.tween_callback(d.hide)
	d.set_meta("tween", tw)


## Kısa ömürlü efekt taşıyıcısı (önce konumlanır, sonra eklenir — CPUParticles3D + fizik interpolasyonu kuralı)
static func _make_holder(tree: SceneTree, pos: Vector3, nrm: Vector3) -> Node3D:
	_active = _active.filter(func(n) -> bool: return is_instance_valid(n))
	while _active.size() >= MAX_ACTIVE:
		(_active.pop_front() as Node).queue_free()
	var holder := Node3D.new()
	holder.name = "ImpactFx"
	holder.position = pos
	holder.basis = Basis.looking_at(nrm, Vector3.UP if absf(nrm.y) < 0.95 else Vector3.RIGHT)
	tree.current_scene.add_child(holder)
	holder.reset_physics_interpolation()
	_active.append(holder)
	tree.create_timer(HOLDER_LIFE, false).timeout.connect(holder.queue_free)
	return holder


static func _emit(holder: Node3D, p: CPUParticles3D) -> void:
	holder.add_child(p)
	p.emitting = true


static func _visible_from_camera(tree: SceneTree, pos: Vector3) -> bool:
	if _headless() or tree == null or tree.current_scene == null:
		return false
	var cam := tree.root.get_camera_3d()
	return cam == null or cam.global_position.distance_to(pos) <= MAX_CAMERA_DIST


# ─────────────────────────────────────────────
#  Dış API
# ─────────────────────────────────────────────

static func _play_metal_hit(tree: SceneTree, pos: Vector3) -> void:
	var now := Time.get_ticks_msec()
	if now - _last_metal_sound_ms < METAL_SOUND_MIN_GAP_MS:
		return
	_last_metal_sound_ms = now
	SFX.play_at(tree, "metal_hit", pos, -11.5, 9.0, 48.0, 0.08)


static func spawn(tree: SceneTree, pos: Vector3, normal: Vector3, collider: Object = null, big: bool = false) -> void:
	if not _visible_from_camera(tree, pos):
		return
	_ensure_resources()
	var nrm := normal.normalized() if normal.length_squared() > 0.0001 else Vector3.UP
	var holder := _make_holder(tree, pos + nrm * 0.03, nrm)
	if big:
		var burst := _make_sparks(28, 14.0, 0.45)
		if _streak_mesh == null:
			_streak_mesh = DEBRIS.streak_mesh(0.3, 0.03, _spark_mesh.material)
		burst.mesh = _streak_mesh   # büyütülünce kutu gibi duran kıvılcım yerine sivri çizgi
		burst.lifetime_randomness = 0.6
		burst.spread = 80.0
		burst.scale_amount_min = 0.6
		burst.scale_amount_max = 1.9
		_emit(holder, burst)
		_add_flash(holder, 4.0, 0.12)
		if collider != null and surface_of(collider) == Surface.METAL:
			_play_metal_hit(tree, pos)
		_hole(tree.current_scene, pos, nrm, collider)
		return
	var surface := surface_of(collider)
	var xf := Transform3D(holder.basis, pos + nrm * 0.12)
	match surface:
		Surface.METAL:
			_emit(holder, _make_sparks(randi_range(8, 11), 10.0, 0.26))
			_add_flash(holder, 1.1, FLASH_LIFE)
			_play_metal_hit(tree, pos)
		Surface.SAND:
			_puff(tree.current_scene, xf, surface, 1.75)
		Surface.WOOD:
			_emit(holder, _make_chips(_splinter_mesh, 6))
			_puff(tree.current_scene, xf, surface, 1.1)
		_:
			_emit(holder, _make_chips(_chip_mesh, 4))
			_puff(tree.current_scene, xf, surface, 1.4)
			_add_flash(holder, 0.55, FLASH_LIFE * 0.7)
	_hole(tree.current_scene, pos, nrm, collider)


## Kırılan ahşap kasa (CrateFx): iki ucundan yükselen talaş tozu
static func wood_dust(tree: SceneTree, center: Vector3, half_width: float) -> void:
	if not _visible_from_camera(tree, center):
		return
	_ensure_resources()
	for side: float in [-0.7, 0.7]:   # üst üste binince beyaz bulut oluyordu → iki ayrı uçtan
		var at := center + Vector3(side * half_width, randf_range(-0.3, 0.0), randf_range(-0.3, 0.3))
		_puff(tree.current_scene, Transform3D(Basis.looking_at(Vector3.UP, Vector3.RIGHT), at), Surface.WOOD, 1.5)


## Ayı kapanı kapanması: metal kıvılcımı + zeminden toz
static func trap_snap(tree: SceneTree, pos: Vector3) -> void:
	if not _visible_from_camera(tree, pos):
		return
	_ensure_resources()
	var holder := _make_holder(tree, pos + Vector3(0.0, 0.15, 0.0), Vector3.UP)
	var sparks := _make_sparks(18, 9.0, 0.35)
	sparks.spread = 75.0
	sparks.scale_amount_min = 1.0
	sparks.scale_amount_max = 1.8
	_emit(holder, sparks)
	_add_flash(holder, 2.2, 0.1)
	var up := Basis.looking_at(Vector3.UP, Vector3.RIGHT)
	_puff(tree.current_scene, Transform3D(up, pos + Vector3(0.0, 0.2, 0.0)), Surface.SAND, 1.6)


static func prewarm(rig: Node3D) -> void:
	if _headless() or rig == null:
		return
	_ensure_resources()
	for p: CPUParticles3D in [_make_sparks(2, 2.0, 0.25), _make_chips(_chip_mesh, 2), _make_chips(_splinter_mesh, 2)]:
		p.one_shot = false
		p.lifetime = 0.25
		rig.add_child(p)
		p.emitting = true
	var f := MeshInstance3D.new()
	f.mesh = _flash_mesh
	f.scale = Vector3.ONE * 0.1
	f.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rig.add_child(f)
	var dust := _new_dust(rig)
	dust.top_level = false
	dust.one_shot = false
	dust.local_coords = true
	dust.process_material = _dust_procs[Surface.CONCRETE]
	dust.scale = Vector3.ONE * 0.1
	dust.set_instance_shader_parameter(&"size_mult", 0.1)
	dust.emitting = true
	rig.add_child(_new_hole())
