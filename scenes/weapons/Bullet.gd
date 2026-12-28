## Bullet.gd (3D)
## Sadece atan oyuncunun clienti sunucuya hasar bildirir (bot mermisini host bildirir).

extends Area3D

var direction: Vector3 = Vector3.FORWARD
var speed: float = 30.0
var damage: float = 25.0
var shooter_peer_id: int = -1
var shooter_team_id: int = -1

var max_distance: float = 60.0
var _travel_distance: float = 0.0
var _spawn_pos: Vector3 = Vector3.ZERO
## Mesafe bazlı hasar (Sniper): one_shot_radius içinde tek atış, dışında falloff_end'e kadar min_damage_ratio'ya düşer
var one_shot_radius: float = 0.0
var one_shot_damage: float = 999.0
var falloff_end: float = 0.0
var min_damage_ratio: float = 1.0
## Görsel namlu hizası: mermi fiziği 1.8 m kapsülü aşmamak için daha alçakta doğabilir;
## tracer modeli ilk VISUAL_CONVERGE_DIST m boyunca tam namlu ağzından fizik çizgisine iner.
const VISUAL_CONVERGE_DIST := 2.0
var _visual_offset_world: Vector3 = Vector3.ZERO
## Duvar delme: pierce_walls = sınırsız (Özel Silah); max_wall_pierces = sınırlı (Sniper = 1, delince wall_damage_mult)
const WALL_THICKNESS_GRACE := 1.2   # aynı duvarın arka yüzü / kalınlığı ikinci duvar sayılmasın
var pierce_walls := false
var max_wall_pierces: int = 0
var wall_damage_mult: float = 1.0
var _walls_pierced: int = 0
var _last_wall_travel: float = -100.0
var _done := false   # ışın taraması + Area sinyali aynı karede iki kez işlemesin (çift hasar)

## Özel silah mermisi (make_special): çömelmiş hedefi de vurur, takım arkadaşından geçer (yok olmaz),
## ilk rakipte hasar verip durur. Hasar kaynağı DAMAGE_SPECIAL → host çömelme korumasını uygulamaz.
var is_special := false
## Çömelerek atıldı (Weapon._spawn_bullet) → çömelmiş rakibi de vurur; ayaktan atılan mermi çömelmişin içinden geçer
var crouch_shot := false
const SPECIAL_FX_PATH := "res://scenes/weapons/SpecialGunFx.gd"
## = Player.DAMAGE_SPECIAL (Player'ı preload etmek Player→Weapon→Bullet döngüsü yaratırdı)
const DAMAGE_SPECIAL := 4
const BLOOD_FX := preload("res://scenes/fx/BloodFx.gd")
const IMPACT_FX := preload("res://scenes/fx/ImpactFx.gd")
const BREAKABLES := preload("res://scenes/world/Breakables.gd")
const STREAK_SHADER := preload("res://scenes/weapons/bullet_tracer_streak.gdshader")
const SPLAT_CHANCE := 0.3   # isabetlerin bu kadarında hedefin arkasına küçük yer lekesi

## Gerçekçi mermi varyantları (Pafta R-1 & R-2 — parlak pirinç + ince sıcak kehribar iz):
##   &"r1": 7.62 NATO FMJ (saf metal, izsiz)
##   &"r2": M62 Askeri İzli (Tank / Visioner / Medic varsayılanı)
##   &"r3": 9mm / .45 ACP Yuvarlak Uçlu (Runner MP5)
##   &"r4": .308 / .338 Keskin Nişancı Boat-Tail Spitzer (Sniper)
const VARIANT_SPECS: Dictionary = {
	&"r1": {
		"glb": "res://asset model/mermiler/bullet_r1_762_fmj.glb",
		"base_z": 0.130,
		"streak_len": 0.0,
		"streak_width": 0.0,
	},
	&"r2": {
		"glb": "res://asset model/mermiler/bullet_r2_m62_tracer.glb",
		"base_z": 0.125,
		"streak_len": 0.72,
		"streak_width": 0.07,
		"core_color": Color(1.0, 0.96, 0.82, 1.0),
		"streak_color": Color(1.0, 0.72, 0.28, 1.0),
		"strength": 1.55,
		"tail_power": 1.85,
	},
	&"r3": {
		"glb": "res://asset model/mermiler/bullet_r3_9mm_smg.glb",
		"base_z": 0.088,
		"streak_len": 0.38,
		"streak_width": 0.058,
		"core_color": Color(1.0, 0.94, 0.78, 1.0),
		"streak_color": Color(1.0, 0.76, 0.34, 1.0),
		"strength": 1.15,
		"tail_power": 2.1,
	},
	&"r4": {
		"glb": "res://asset model/mermiler/bullet_r4_308_sniper.glb",
		"base_z": 0.165,
		"streak_len": 1.35,
		"streak_width": 0.076,
		"core_color": Color(1.0, 0.98, 0.90, 1.0),
		"streak_color": Color(1.0, 0.84, 0.52, 1.0),
		"strength": 1.75,
		"tail_power": 1.55,
	},
}

static var _variant_scenes: Dictionary = {}
static var _streak_meshes: Dictionary = {}
static var _streak_mats: Dictionary = {}
var _current_variant: StringName = &"r2"


## Mermi modelini ve ince izli şeridini silah sınıfına göre uygular (varsayılan &"r2").
func set_variant(variant_id: StringName) -> void:
	var key: StringName = variant_id if VARIANT_SPECS.has(variant_id) else &"r2"
	var spec: Dictionary = VARIANT_SPECS[key]
	var model_root := get_node_or_null("Model") as Node3D
	if model_root == null:
		return

	# Çekirdek GLB farklıysa değiştir (varsayılan r2 Bullet.tscn'de hazır gelir)
	if key != _current_variant:
		var old_slug := model_root.get_node_or_null("Slug")
		if old_slug != null:
			old_slug.queue_free()
		var scene := _get_variant_scene(key, spec["glb"])
		if scene != null:
			var new_slug := scene.instantiate() as Node3D
			if new_slug != null:
				new_slug.name = "Slug"
				model_root.add_child(new_slug)
		_current_variant = key

	# İnce gerçekçi iz şeridi (4 üçgenlik X-çapraz şerit, paylaşılır)
	var old_streak := model_root.get_node_or_null("TracerStreak")
	if old_streak != null:
		old_streak.queue_free()
	var s_len: float = spec.get("streak_len", 0.0)
	if s_len > 0.01:
		var streak := MeshInstance3D.new()
		streak.name = "TracerStreak"
		streak.mesh = _get_streak_mesh(key, s_len, spec.get("streak_width", 0.04))
		streak.material_override = _get_streak_mat(key, spec)
		streak.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		streak.position.z = spec.get("base_z", 0.12)
		model_root.add_child(streak)

	_disable_shadows(model_root)


static func _get_variant_scene(key: StringName, path: String) -> PackedScene:
	if _variant_scenes.has(key):
		return _variant_scenes[key] as PackedScene
	if ResourceLoader.exists(path):
		var sc := load(path) as PackedScene
		_variant_scenes[key] = sc
		return sc
	return null


static func _get_streak_mesh(key: StringName, length: float, width: float) -> ArrayMesh:
	if _streak_meshes.has(key):
		return _streak_meshes[key] as ArrayMesh
	var hw := width * 0.5
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Yatay şerit (üstten bakışta net görünüm): z = 0 (mermi dibi) → +length (kuyruk)
	st.set_uv(Vector2(0.0, 0.0)); st.add_vertex(Vector3(-hw, 0.0, 0.0))
	st.set_uv(Vector2(1.0, 0.0)); st.add_vertex(Vector3( hw, 0.0, 0.0))
	st.set_uv(Vector2(1.0, 1.0)); st.add_vertex(Vector3( hw, 0.0, length))
	st.set_uv(Vector2(0.0, 0.0)); st.add_vertex(Vector3(-hw, 0.0, 0.0))
	st.set_uv(Vector2(1.0, 1.0)); st.add_vertex(Vector3( hw, 0.0, length))
	st.set_uv(Vector2(0.0, 1.0)); st.add_vertex(Vector3(-hw, 0.0, length))
	# Dikey şerit (eğik açılarda hacim kaybını önler)
	st.set_uv(Vector2(0.0, 0.0)); st.add_vertex(Vector3(0.0, -hw, 0.0))
	st.set_uv(Vector2(1.0, 0.0)); st.add_vertex(Vector3(0.0,  hw, 0.0))
	st.set_uv(Vector2(1.0, 1.0)); st.add_vertex(Vector3(0.0,  hw, length))
	st.set_uv(Vector2(0.0, 0.0)); st.add_vertex(Vector3(0.0, -hw, 0.0))
	st.set_uv(Vector2(1.0, 1.0)); st.add_vertex(Vector3(0.0,  hw, length))
	st.set_uv(Vector2(0.0, 1.0)); st.add_vertex(Vector3(0.0, -hw, length))
	var mesh := st.commit()
	_streak_meshes[key] = mesh
	return mesh


static func _get_streak_mat(key: StringName, spec: Dictionary) -> ShaderMaterial:
	if _streak_mats.has(key):
		return _streak_mats[key] as ShaderMaterial
	var mat := ShaderMaterial.new()
	mat.shader = STREAK_SHADER
	mat.set_shader_parameter("core_color", spec.get("core_color", Color(1.0, 0.96, 0.82, 1.0)))
	mat.set_shader_parameter("streak_color", spec.get("streak_color", Color(1.0, 0.72, 0.28, 1.0)))
	mat.set_shader_parameter("strength", spec.get("strength", 1.5))
	mat.set_shader_parameter("tail_power", spec.get("tail_power", 1.85))
	_streak_mats[key] = mat
	return mat


## Özel mermi görünümü: normal tracer modeli gizlenir, SpecialGunFx iz eklenir (Fx dosyası yoksa normal model açık kalır)
func make_special() -> void:
	is_special = true
	var tracer: Node3D = null
	if ResourceLoader.exists(SPECIAL_FX_PATH):
		var fx := load(SPECIAL_FX_PATH) as GDScript
		if fx != null:
			tracer = fx.call(&"build_tracer") as Node3D
	if tracer != null:
		var model := get_node_or_null("Model") as Node3D
		if model != null:
			model.visible = false
		add_child(tracer)
		_disable_shadows(self)


func initialize(
	dir: Vector3,
	spd: float,
	dmg: float,
	peer_id: int,
	team_id: int,
	p_max_distance: float = 60.0
) -> void:
	direction = dir.normalized()   # dikey bileşen Weapon._pitched'den (farklı yükseklikteki hedef); düzde 0
	speed = spd
	damage = dmg
	shooter_peer_id = peer_id
	shooter_team_id = team_id
	max_distance = p_max_distance
	_spawn_pos = global_position
	# Model (bullet_r*.glb) ucu -Z'ye bakar → uçuş yönüne çevir
	if direction.length_squared() > 0.0001:
		global_basis = Basis.looking_at(direction, Vector3.UP)
	if get_node_or_null("Model/TracerStreak") == null and not is_special:
		set_variant(_current_variant)
	_disable_shadows(self)


## Mesafe bazlı hasar eğrisi (Sniper): p_one_shot_radius içinde tek atış, dışında p_falloff_end'e kadar düşer
func configure_falloff(
	p_one_shot_radius: float,
	p_one_shot_damage: float,
	p_falloff_end: float,
	p_min_damage_ratio: float
) -> void:
	one_shot_radius = p_one_shot_radius
	one_shot_damage = p_one_shot_damage
	falloff_end = p_falloff_end
	min_damage_ratio = p_min_damage_ratio


## Yatay uçuş mesafesine göre uygulanacak hasar (çember içi tek atış, çember dışı mesafeyle azalan).
## Duvar delinmişse (_walls_pierced > 0) tek atış iptal olur ve tüm mesafelerde wall_damage_mult uygulanır.
func compute_damage_at(dist: float) -> float:
	if is_special:
		return damage
	var wall_mult: float = wall_damage_mult if _walls_pierced > 0 else 1.0
	if one_shot_radius <= 0.0:
		return damage * wall_mult
	var base_dmg: float
	if dist <= one_shot_radius:
		base_dmg = damage if _walls_pierced > 0 else maxf(one_shot_damage, damage)
	elif falloff_end <= one_shot_radius:
		base_dmg = damage
	else:
		var t := clampf((dist - one_shot_radius) / (falloff_end - one_shot_radius), 0.0, 1.0)
		base_dmg = lerpf(damage, damage * min_damage_ratio, t)
	return base_dmg * wall_mult


## Görsel tracer'ı ilk karede tam silah namlu ağzına taşır; uçuşun ilk birkaç metresinde fizik çizgisine kavuşur.
func set_visual_offset(world_offset: Vector3) -> void:
	_visual_offset_world = world_offset
	_apply_visual_offset(1.0)


func _apply_visual_offset(weight: float) -> void:
	var local_off: Vector3 = global_basis.inverse() * (_visual_offset_world * weight)
	var model := get_node_or_null("Model") as Node3D
	if model != null:
		model.position = local_off
	var special_tracer := get_node_or_null("SpecialTracer") as Node3D
	if special_tracer != null:
		special_tracer.position = local_off


## El feneri mermiden gölge atmasın (koridorda kayan dev gölge)
func _disable_shadows(node: Node) -> void:
	for c in node.get_children():
		if c is GeometryInstance3D:
			(c as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_disable_shadows(c)


## Işın taraması: mermi karede 0.5–1.3 m ilerliyor, yeni haritaların duvarları 0.2–0.3 m → Area çakışması duvarı
## "atlıyordu" (mermi duvardan geçiyordu). Eski→yeni konum arası ışın, aradaki ilk duvar/oyuncuyu yakalar.
func _physics_process(delta: float) -> void:
	if _done:
		return
	var move := direction * speed * delta
	var move_len := move.length()
	var seg_from := global_position
	var to := seg_from + move
	var exclude: Array[RID] = []
	for _i in (12 if is_special else 8):
		if (to - seg_from).dot(direction) <= 0.001:
			break
		var q := PhysicsRayQueryParameters3D.create(seg_from, to, collision_mask)
		q.exclude = exclude
		if max_wall_pierces > 0:
			q.hit_back_faces = false
		var hit := get_world_3d().direct_space_state.intersect_ray(q)
		if hit.is_empty():
			break
		var col: Object = hit["collider"]
		var hit_pos: Vector3 = hit["position"]
		if col is CharacterBody3D:
			# Atanın kendisi / çömelmiş hedef: içinden geç, taramaya devam
			# Özel mermi: çömelmiş hedefi GEÇMEZ (vurur), takım arkadaşının içinden geçer
			var crouch_skip: bool = not is_special and not crouch_shot and col.has_method("is_crouching") and col.is_crouching()
			var ally_skip: bool = is_special and not GameManager.is_deathmatch() and col.get("team_id") == shooter_team_id
			if col.get("peer_id") == shooter_peer_id or crouch_skip or ally_skip:
				exclude.append((col as CollisionObject3D).get_rid())
				continue
			global_position = hit_pos
			_on_body_entered(col)
			return
		# Duvar / engel
		if pierce_walls:
			_report_breakable(col)
			if is_special:
				IMPACT_FX.spawn(get_tree(), hit_pos, hit["normal"], col, true)
			exclude.append(hit["rid"])
			continue
		if max_wall_pierces > 0:
			var hit_travel := _travel_distance + (hit_pos - global_position).length()
			# Aynı duvarın kalınlığı / ikinci yüzeyi içindeyse yeni duvar sayma
			if _walls_pierced > 0 and (hit_travel - _last_wall_travel) <= WALL_THICKNESS_GRACE:
				seg_from = hit_pos + direction * 0.05
				continue
			if _walls_pierced < max_wall_pierces:
				_walls_pierced += 1
				_last_wall_travel = hit_travel
				_report_breakable(col)
				IMPACT_FX.spawn(get_tree(), hit_pos, hit["normal"], col)
				seg_from = hit_pos + direction * 0.05
				continue
		global_position = hit_pos
		IMPACT_FX.spawn(get_tree(), hit_pos, hit["normal"], col)
		_report_breakable(col)
		_done = true
		queue_free()
		return
	global_position = to
	_travel_distance += move_len
	if _visual_offset_world != Vector3.ZERO:
		var w: float = maxf(1.0 - _travel_distance / VISUAL_CONVERGE_DIST, 0.0)
		_apply_visual_offset(w)
		if w <= 0.0:
			_visual_offset_world = Vector3.ZERO
	if _travel_distance >= max_distance:
		queue_free()


func _on_body_entered(body: Node) -> void:
	if _done:
		return
	if not (body is CharacterBody3D) and (pierce_walls or max_wall_pierces > 0):
		return   # Duvar delme çarpışması _physics_process ışın taramasında yönetilir
	if body is CharacterBody3D:
		# Shooter'ın kendi vücudu: mermiyi yok etme, geç
		if body.get("peer_id") == shooter_peer_id:
			return

		# Takım dostu ateş: mermiyi yok et, hasar verme (Deathmatch'te herkes tek — dost ateşi engeli yok)
		if not GameManager.is_deathmatch() and body.get("team_id") == shooter_team_id:
			if is_special:
				return
			_done = true
			queue_free()
			return

		# Çömelmiş hedef: mermi üstünden geçer (yok olmaz, hasar yok). Host take_damage'de de kontrol eder.
		# Özel mermi ve çömelerek atılan mermi çömelmeyi umursamaz.
		if not is_special and not crouch_shot and body.has_method("is_crouching") and body.is_crouching():
			return

		# Doğma koruması (2.5 sn vurulamaz): mermi durur ama kan / hasar yok (host take_damage de engeller)
		if body.has_method("is_spawn_protected") and body.is_spawn_protected():
			_done = true
			queue_free()
			return

		# Özel silah isabeti: büyük kıvılcım (görünmez hedefte yok — yerini ele vermesin, kan zaten var)
		if is_special and not (body.has_method("is_hidden_from_local") and body.is_hidden_from_local()):
			IMPACT_FX.spawn(get_tree(), global_position, -direction, null, true)

		# Vuruş geri bildirimi: kan (YEREL görsel, her peer kendi mermisinde çizer — ağ yok). Isınmada / ölüde yok.
		if GameManager.match_live and body.get("is_dead") != true:
			BLOOD_FX.spawn(get_tree(), global_position, direction, 2.0 if is_special else 1.0, body)
			if randf() < SPLAT_CHANCE:
				BLOOD_FX.splat(get_tree(), global_position + Vector3(direction.x, 0.0, direction.z) * 0.6, 0.6)

		if _is_reporter():
			var source: int = DAMAGE_SPECIAL if is_special else 0   # 0 = Player.DAMAGE_BULLET
			var hit_dist := Vector2(global_position.x - _spawn_pos.x, global_position.z - _spawn_pos.z).length()
			var final_damage := compute_damage_at(hit_dist)
			if NetworkManager.is_host():
				body.take_damage(final_damage, shooter_peer_id, source)
			else:
				body.take_damage.rpc_id(1, final_damage, shooter_peer_id, source)
	else:
		_report_breakable(body)

	_done = true
	queue_free()


## Sadece atan oyuncunun clienti hasar bildirir — çift hasar önlenir.
## Bot mermisi: botun "client"ı yok → host bildirir (diğer peer'lar bildirmez, çift hasar yine yok)
func _is_reporter() -> bool:
	return NetworkManager.get_local_id() == shooter_peer_id \
			or (NetworkManager.is_host() and NetworkManager.is_bot(shooter_peer_id))


## Varil / elektrik kutusu (Breakables) — diğer engellerde etkisiz
func _report_breakable(col: Object) -> void:
	if col != null and col.has_meta(BREAKABLES.META) and _is_reporter():
		BREAKABLES.report_hit(get_tree(), col, shooter_peer_id, is_special)
