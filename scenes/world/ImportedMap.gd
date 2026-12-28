## ImportedMap.gd — asset model/haritalar/*.glb haritalarını oyuna kurar (ImportedMap.tscn kökü).
## Hangi GLB: NetworkManager.get_map_info()["glb"] (oda ayarındaki harita). Rehber: asset model/haritalar/HARITALAR_TEKNIK_REHBERI_AI.md
## (dosyalarla doğrulandı; farklar aşağıda not edildi).
##
## Kurulum sırası (_ready → map_ready sinyali; GameManager oyuncu/kart/kapı doğurmadan bunu bekler):
##  1. GLB örneklenir, örnek kart modelleri (CardVisual_*) gizlenir — yoksa 12 sahte kart görünür
##  2. Çarpışma: mesh başına trimesh, isim filtresi (yaprak/su/neon/holo yok) + harita kenarına görünmez duvar
##  3. Fizik hazır olunca: spawn / kart / kapı noktaları zemine (kart: kaidenin üstüne) ışınla oturtulur
##  4. Yükseklik taraması (1 m ızgara) → minimap duvar maskesi + güç noktaları + otomatik duvar lambaları
##     (rehberdeki WallLamps / PowerupPoints grupları GLB'lerde BOŞ — o yüzden üretiliyor; tohumlu RNG, her peer'da aynı)
##  5. Görüş engeli: yerel oyuncuyu kameradan SAKLAYAN duvar/bina parçası ve ağaç tepesi saydamlaşır (_physics_process)

extends Node3D

signal map_ready

## Çarpışma verilmeyecek mesh isim parçaları (rehber §6 + kendi eklemelerimiz).
## "Pad_Team": takım spawn platformları (parlak takım renkli ~7 m disk) GİZLENİR ve çarpışmasızdır — kullanıcı: "takım
## bölgeleri işaretli durmasın, oyuncular öğrenince taktiksel olarak kullanır". (Eskiden çarpışmalıydı; görünmez
## platforma takılmak daha kötü, oyuncu altındaki zemine basar.)
const NO_COLLISION_KEYWORDS: Array[String] = [
	"Canopy", "Needles", "Frond", "Neon", "LED", "Holo", "CardVisual", "Beacon", "GlowRing",
	"Water", "Pool", "Basin", "Screen", "Glass", "Light", "Lamp", "Horn", "HospitalRedCross", "ER_RedGuideLine",
	"Pad_Team",
	# Gerçekçi harita üretimi (HARITA_PROMPTLARI.md): yer decal'leri, serpiştirilmiş taş/enkaz kırıntısı, ot öbekleri
	"Decal", "Scatter", "Grass",
]
## MAPS "convex_props": bu adlardaki nesneler trimesh yerine DOLU convex çarpışma alır. Trimesh tek yönlü kabuktur: kayaya/kasaya
## basamak çıkma veya sıkışmayla giren kapsül içeride kilitleniyordu (v3 Çöl/Orman: 180 rastgele yürüyüşte 6'şar kilit).
## Duvar, zemin ve gövde gibi içi boş / kavisli parçalar listede yok, trimesh kalır.
const CONVEX_KEYWORDS: Array[String] = [
	"Cliff", "Rock", "Boulder", "Stump", "FallenLog", "LogPile", "Trunk", "RadarMast",
	"Camp_", "Hangar_", "Crate", "Barrel", "Generator", "Jerrycan", "Barrier", "PowerBox", "Console", "Server_Rack", "FuelTank",
	"Humvee", "SAM_Launcher", "Engine_Nacelle", "Fuselage_Wing", "LandingGear", "Sandbag", "Prop_CardPedestal",
]
## Anahtar kelimeye uysa da convex YAPILMAYACAKLAR: kavisli kabuk/köşe parçası — convex kabuk kavisin altını doldurur.
## Çöl v3 Quonset hangar duvarları ("Hangar_" eşleşiyordu): 4 köşe parçası içe kıvrılıyor → hangar içinde köşelerde 2.2 m görünmez blok vardı.
const CONVEX_EXCLUDE: Array[String] = ["Quonset"]
const HIDDEN_KEYWORDS: Array[String] = ["CardVisual", "Pad_Team"]
const CANOPY_KEYWORDS: Array[String] = ["Canopy", "Needles", "Frond"]
const WATER_KEYWORDS: Array[String] = ["Water", "Basin"]

const GRID_STEP := 1.0                 # tarama çözünürlüğü (m) — minimap 1 px = 1 m
const WALL_STEP_HEIGHT := 1.2          # komşusundan bu kadar yüksek hücre = duvar/engel
const LAMP_MIN_WALL := 2.4             # lamba asılacak duvar en az bu kadar yüksek olmalı
const LAMP_SPACING := 11.0
const LAMP_PER_M2 := 1.0 / 240.0
const LAMP_MAX := 40
const POWERUP_SPACING := 9.0
const POWERUP_MAX := 32
const POWERUP_MIN_FROM_SPAWN := 7.0
## Zemini olmayan hücreler (Liman: çarpışmasız su havuzu) → görünmez duvar. Ayrı katman: sadece oyuncu çarpar
## (Player.VOID_WALL_LAYER), mermi/bomba/ışınlar (maske 1) suyun üstünden geçer.
const VOID_WALL_LAYER := 16
const VOID_WALL_HEIGHT := 3.0          # minimap/lamba için hücre yüksekliği (zemin üstü)

var is_map_ready := false
var minimap_min := Vector2(-62, -46)
var minimap_max := Vector2(62, 46)
var minimap_texture: Texture2D = null

var _model: Node3D
var _bounds := AABB()
var _heights := PackedFloat32Array()
var _grid_w := 0
var _grid_h := 0
var _wall := PackedByteArray()
## Bot gezinmesi için ek kapalı hücreler: zemini olmayan (void) + kısmen boşluğa taşan kenar hücreleri (_build_void_walls)
var _nav_block := PackedByteArray()
var _nav_grid: Dictionary = {}   # get_nav_grid önbelleği (tarama bitince bir kez kurulur)
## Bot ızgarası: 4-komşusundan bu kadar yüksek hücre geçilmez sayılır — bot zıplamaz; Metro çukuru 0.85 / Liman rıhtımı
## 0.94 m sadece zıplanarak aşılıyor. Merdiven/rampa 1 m hücrede ~0.5-0.7 m yükselir → açık kalır.
const NAV_STEP_MAX := 0.75
var _canopies: Array[GeometryInstance3D] = []
var _canopy_aabb: Array[AABB] = []
var _lamp_scale := 1.0
var _water_floor := false
var _convex_props := false
const LOADING := preload("res://scenes/ui/LoadingScreen.gd")
const LOAD_SHARE := 0.55               # yükleme çubuğunda GLB yüklemesinin payı (kalanı yükseklik taraması)
const SCAN_ROWS_PER_FRAME := 6
var _spawn_list: Array[Vector3] = []
var _card_list: Array[Vector3] = []
## MAPS "hide_meshes": haritaya özel gizlenen (ve çarpışmasız) mesh adları (Kuantum: zeminin altındaki havuz köşeleri dışarı taşıyordu)
var _extra_hidden: Array[String] = []
## Oyun alanı sınırı: yarı düzlemler Vector3(nx, nz, d) → n·p ≤ d. Duvarlar + kamera sınırı (get_camera_limits) buradan.
var _play_planes: Array[Vector3] = []


func _ready() -> void:
	preload("res://scenes/world/SceneLighting.gd").apply_node(self)
	var info: Dictionary = NetworkManager.get_map_info()
	var path: String = info.get("glb", "")
	var packed: PackedScene = null
	# GLB iş parçacığında yüklenir → yükleme perdesi (LoadingScreen) akmaya devam eder
	if not path.is_empty() and ResourceLoader.exists(path) and ResourceLoader.load_threaded_request(path, "", true) == OK:
		var progress := []
		while ResourceLoader.load_threaded_get_status(path, progress) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			LOADING.set_progress(get_tree(), LOAD_SHARE * (float(progress[0]) if not progress.is_empty() else 0.0))
			await get_tree().process_frame
		if not is_instance_valid(self):
			return
		packed = ResourceLoader.load_threaded_get(path) as PackedScene
	if packed == null:
		push_error("Harita modeli yüklenemedi: %s" % path)
		_finish()
		return
	_model = packed.instantiate()
	_model.name = "MapModel"
	add_child(_model)
	move_child(_model, 0)
	separate_floors(_model)

	_extra_hidden.assign(info.get("hide_meshes", []))
	_hide_card_visuals(_model)
	_scale_emission(_model, float(info.get("emission_scale", 1.0)))
	_scale_emission(_model, float(info.get("water_emission", 1.0)), ["Water", "Basin"])
	_lamp_scale = float(info.get("lamp_scale", 1.0))
	_bounds = _compute_bounds(_model)
	_water_floor = bool(info.get("water_floor", false))
	_convex_props = bool(info.get("convex_props", false))
	_optimize_render(_model, _convex_props)   # su/neon/cam tüm haritalarda gölgesiz; v3'te decal/ot/serpinti kırpma + gölgesiz
	_build_collisions(_model)
	_build_bounds_walls(String(info.get("play_octagon", "")))
	if bool(info.get("outer_world", false)):
		_build_outer_world(hash(String(info.get("id", "map"))))

	# Haritaya özel canlı ayrıntılar: çarpışmalı ekler taramadan ÖNCE (her peer + headless; minimap/bot yolu görsün)
	var moments: Node3D = MOMENTS.new()
	moments.name = "MapMoments"
	moments.set("map_id", String(info.get("id", "")))
	add_child(moments)
	moments.call("build_solids", _model)

	# Yeni çarpışma şekillerinin fizik uzayına girmesi için birkaç fizik karesi
	for i in 3:
		await get_tree().physics_frame
	if not is_instance_valid(self):
		return

	var space := get_world_3d().direct_space_state
	_snap_points(space)
	_build_rock_blockers(space, _model)
	_build_wall_top_blockers(_model)
	_build_wall_top_blockers(moments)   # MapMoments'in eklediği duvarlar (Kuantum iç halka)
	await _scan_heights(space)
	if not is_instance_valid(self):
		return
	LOADING.set_progress(get_tree(), 1.0)
	_build_minimap()
	var seed_base := hash(String(info.get("id", "map")))
	var pm := get_node_or_null("PowerupManager")
	if pm and pm.has_method("set_points"):
		pm.set_points(_pick_powerup_points(seed_base))
	_place_lamps(space, seed_base)
	_collect_canopies(_model)
	var lamp_nodes: Array = []
	var wl := get_node_or_null("WallLamps")
	if wl:
		lamp_nodes = wl.get_children()
	preload("res://scenes/fx/MapEnvFx.gd").setup(self, String(info.get("id", "map")), _bounds, lamp_nodes)
	moments.call("build", _model, wl)
	if bool(info.get("breakables", false)):   # patlayan varil + ışık kesen elektrik kutusu
		var breakables: Node3D = preload("res://scenes/world/Breakables.gd").new()
		breakables.name = "Breakables"
		add_child(breakables)
		breakables.call("setup", _model, wl)
	await _prewarm_render()
	if not is_instance_valid(self):
		return
	_finish()


## ── Çizim optimizasyonu (v3 haritalar, MAPS "convex_props") ──
## v3'te 165 yer decal'i + ~90 ot + 24-36 serpinti AYRI mesh. Hepsi gölge atıyordu: oyuncu fenerleri (SpotLight) ve Halo
## (OmniLight, çift paraboloid) gölgeli → her ışık menzilindeki bu yüzlerce düz yamayı gölge haritasına yeniden çiziyordu
## (yürürken ani kare süresi sıçramaları). Düz yamalar zaten gölge vermez → gölge KAPALI; ayrıca kameradan uzakta çizilmez
## (kamera oyuncuyu ~18 m'den görür, ekran en fazla ~40 m kapsar). Sert kesim (fade yok): fade dither'ı da ek maliyet.
const DETAIL_KEYWORDS: Array[String] = ["Decal", "Grass", "Scatter"]
const NO_SHADOW_KEYWORDS: Array[String] = ["Water", "Neon", "LED", "Beacon", "Holo", "Glass", "GlowRing"]
const DETAIL_VIS_END := 90.0   # kameradan; FOV 40 kamerası oyuncudan ~39 m (eskiden ~18 → 70 idi)
const DETAIL_VIS_MARGIN := 6.0


func _optimize_render(root: Node, cull_details: bool = true) -> void:
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null:
			continue
		var nm := String(mi.name)
		if cull_details and _has_keyword(nm, DETAIL_KEYWORDS):
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.visibility_range_end = DETAIL_VIS_END
			mi.visibility_range_end_margin = DETAIL_VIS_MARGIN
			mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
		elif _has_keyword(nm, NO_SHADOW_KEYWORDS):
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## ── Shader/pipeline ön ısıtma (yükleme perdesi açıkken) ──
## İlk kez görülen malzeme + (özellikle) görüş engeli saydamlığı (instance transparency → alfa geçişi, ayrı pipeline) +
## gölge geçişi + ilk sis bombasının hacimsel sis shader'ları oyun sırasında derlenip ani donma yapıyordu. Burada her
## benzersiz (malzeme, mesh formatı) için minik opak + saydam bir kopya, geçici gölgeli SpotLight/OmniLight ve minik bir
## SmokeCloud kameranın önüne konup birkaç kare çizilir, sonra silinir. Hepsi perdenin arkasında, oyuncu doğmadan önce.
const PREWARM_MAX := 160
const PREWARM_FRAMES := 6
const MOMENTS := preload("res://scenes/world/MapMoments.gd")
const SMOKE := preload("res://scenes/world/SmokeCloud.gd")


func _prewarm_render() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null or _model == null:
		return
	var rig := Node3D.new()
	rig.name = "PrewarmRig"
	rig.position = Vector3(0, 0, -3.0)
	cam.add_child(rig)
	var seen := {}
	var count := 0
	for mi: MeshInstance3D in _model.find_children("*", "MeshInstance3D", true, false):
		if count >= PREWARM_MAX:
			break
		if mi.mesh == null or not mi.visible:
			continue
		var key := ""
		for s in mi.mesh.get_surface_count():
			var mat := mi.get_active_material(s)
			key += "%d:%d|" % [mat.get_rid().get_id() if mat else 0, mi.mesh.surface_get_format(s)]
		if seen.has(key):
			continue
		seen[key] = true
		for variant in 2:
			var c := MeshInstance3D.new()
			c.mesh = mi.mesh
			c.scale = Vector3.ONE * 0.02
			if variant == 1:
				c.transparency = 0.5
			rig.add_child(c)
			count += 1
	# Gölge geçişleri (oyuncu feneri = SpotLight, Halo = OmniLight) ve hacimsel sis (sis bombası)
	var spot := SpotLight3D.new()
	spot.shadow_enabled = true
	spot.spot_range = 6.0
	spot.position = Vector3(0, 0, 1.5)
	rig.add_child(spot)
	var omni := OmniLight3D.new()
	omni.shadow_enabled = true
	omni.omni_range = 6.0
	omni.position = Vector3(0.4, 0.4, 0.6)
	rig.add_child(omni)
	var smoke: Node3D = SMOKE.new()
	smoke.call("setup", 0.3, 0.0)
	smoke.set("prewarm", true)
	rig.add_child(smoke)
	# Vuruş/hareket efektleri (kan, kovan + namlu alevi, toz, bıçak yayı, duvar kıvılcımı, ölüm ışığı)
	preload("res://scenes/fx/BloodFx.gd").prewarm(rig)
	preload("res://scenes/fx/ShellCasing.gd").prewarm(rig)   # namlu alevini de ısıtır
	preload("res://scenes/fx/DustEmitter.gd").prewarm(rig)
	preload("res://scenes/fx/DeathFlash.gd").prewarm(rig)
	preload("res://scenes/fx/SlashFx.gd").prewarm(rig)
	preload("res://scenes/fx/ImpactFx.gd").prewarm(rig)
	preload("res://scenes/fx/ExplosionFx.gd").prewarm(rig)
	preload("res://scenes/fx/MapEnvFx.gd").prewarm(rig)
	for i in PREWARM_FRAMES:
		await get_tree().process_frame
		if not is_instance_valid(self):
			return
	rig.queue_free()


func _finish() -> void:
	is_map_ready = true
	map_ready.emit()


# ─────────────────────────────────────────────
#  1-2. Model hazırlığı + çarpışma
# ─────────────────────────────────────────────

func _hide_card_visuals(n: Node) -> void:
	if n is Node3D and (_has_keyword(String(n.name), HIDDEN_KEYWORDS) or _has_keyword(String(n.name), _extra_hidden)):
		(n as Node3D).visible = false
	for c in n.get_children():
		_hide_card_visuals(c)


## Haritaya özel parlaklık (MAPS "emission_scale"): Yeraltı Kuantum'da 156 neon şerit + plazma (enerji 4-6.5) fazla aydınlıktı.
## Malzemeler içe aktarılan sahneyle PAYLAŞILIYOR → kopyalanıp surface override olarak verilir (yoksa her yüklemede tekrar kısılırdı).
## only_names doluysa sadece adı bunları içeren mesh'ler (MAPS "water_emission": Liman suyu tüm haritayı camgöbeği aydınlatıyordu).
func _scale_emission(n: Node, scale: float, only_names: Array[String] = []) -> void:
	if is_equal_approx(scale, 1.0):
		return
	var dup := {}
	for mi: MeshInstance3D in n.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null or (not only_names.is_empty() and not _has_keyword(String(mi.name), only_names)):
			continue
		for s in mi.mesh.get_surface_count():
			var mat := (mi.get_surface_override_material(s) if mi.get_surface_override_material(s) else mi.mesh.surface_get_material(s)) as StandardMaterial3D
			if mat == null or not mat.emission_enabled:
				continue
			if not dup.has(mat):
				var c := mat.duplicate() as StandardMaterial3D
				c.emission_energy_multiplier = mat.emission_energy_multiplier * scale
				dup[mat] = c
			mi.set_surface_override_material(s, dup[mat])


func _has_keyword(node_name: String, words: Array[String]) -> bool:
	for w in words:
		if w in node_name:
			return true
	return false


func _build_collisions(n: Node) -> void:
	if n is MeshInstance3D and (n as MeshInstance3D).mesh and not _has_keyword(String(n.name), NO_COLLISION_KEYWORDS) \
			and not _has_keyword(String(n.name), _extra_hidden):
		if _convex_props and _has_keyword(String(n.name), CONVEX_KEYWORDS) and not _has_keyword(String(n.name), CONVEX_EXCLUDE):
			(n as MeshInstance3D).create_convex_collision(true, true)   # dolu, sadeleştirilmiş gövde — içine girilemez
		else:
			_create_optimized_trimesh(n as MeshInstance3D)   # StaticBody3D çocuğu, layer 1 (yüksek poligonlu arazi/duvarlarda sadeleştirilmiş LOD trimesh)
	elif _water_floor and n is MeshInstance3D and (n as MeshInstance3D).mesh and _has_keyword(String(n.name), WATER_KEYWORDS):
		# Güvenlik zemini (MAPS "water_floor"): kenar duvarının kısmi hücrelerden (gemi gövdesi/rampa yanı) sızan oyuncu
		# sonsuza düşmesin, suya basar ve zıplayarak rıhtıma çıkar. Sadece oyuncu katmanı — tarama/mermi görmez.
		(n as MeshInstance3D).create_trimesh_collision()
		for b in n.get_children():
			if b is StaticBody3D:
				(b as StaticBody3D).collision_layer = VOID_WALL_LAYER
				(b as StaticBody3D).collision_mask = 0
	for c in n.get_children():
		if not (c is StaticBody3D):
			_build_collisions(c)


## Yüksek poligonlu görsel arazi/duvarlarda (>3000 üçgen) Jolt fizik motoruna tam çözünürlüklü
## trimesh vermek yerine Godot LOD sadeleştirmesiyle ~%25–30 yoğunluklu çarpışma şekli üretir.
const TRIMESH_SIMPLIFY_THRESHOLD := 3000
const TRIMESH_TARGET_RATIO := 0.30

func _create_optimized_trimesh(mi: MeshInstance3D) -> void:
	var m := mi.mesh
	if m == null:
		return
	var total_tris := 0
	for s in m.get_surface_count():
		var arr := m.surface_get_arrays(s)
		if arr.size() > Mesh.ARRAY_INDEX and arr[Mesh.ARRAY_INDEX] is PackedInt32Array and (arr[Mesh.ARRAY_INDEX] as PackedInt32Array).size() > 0:
			total_tris += (arr[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
		elif arr.size() > Mesh.ARRAY_VERTEX and arr[Mesh.ARRAY_VERTEX] is PackedVector3Array:
			total_tris += (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
	if total_tris <= TRIMESH_SIMPLIFY_THRESHOLD:
		mi.create_trimesh_collision()
		return
	var target_tris := maxi(2500, int(float(total_tris) * TRIMESH_TARGET_RATIO))
	var faces := PackedVector3Array()
	for s in m.get_surface_count():
		var arr := m.surface_get_arrays(s)
		if arr.size() <= Mesh.ARRAY_VERTEX or not (arr[Mesh.ARRAY_VERTEX] is PackedVector3Array):
			continue
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		if verts.is_empty():
			continue
		var has_idx: bool = arr.size() > Mesh.ARRAY_INDEX and arr[Mesh.ARRAY_INDEX] is PackedInt32Array and not (arr[Mesh.ARRAY_INDEX] as PackedInt32Array).is_empty()
		if not has_idx:
			faces.append_array(verts)
			continue
		var im := ImporterMesh.new()
		im.add_surface(Mesh.PRIMITIVE_TRIANGLES, arr)
		im.generate_lods(35.0, 60.0, [])
		var best_idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		var surf_target := maxi(800, int(float(best_idx.size() / 3) * TRIMESH_TARGET_RATIO))
		for l in im.get_surface_lod_count(0):
			var li: PackedInt32Array = im.get_surface_lod_indices(0, l)
			if li.is_empty():
				continue
			var l_tris := li.size() / 3
			if l_tris <= surf_target and (best_idx.size() / 3 > surf_target or l_tris > best_idx.size() / 3):
				best_idx = li
		var base := faces.size()
		faces.resize(base + best_idx.size())
		for k in best_idx.size():
			faces[base + k] = verts[best_idx[k]]
	if faces.size() < 3 or (faces.size() / 3) >= total_tris:
		mi.create_trimesh_collision()
		return
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	var body := StaticBody3D.new()
	body.name = "%s_col" % mi.name
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	mi.add_child(body)


func _compute_bounds(n: Node) -> AABB:
	var out := AABB()
	var first := true
	for mi: MeshInstance3D in n.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null:
			continue
		var b: AABB = mi.global_transform * mi.get_aabb()
		out = b if first else out.merge(b)
		first = false
	return out


## Modelde AYNI yükseklikte üst üste binen zeminler (üçgen üçgen birbirini delip titreşiyordu) → altta kalması gereken
## zemin biraz iner (m). Çarpışma kurulmadan ÖNCE çağrılır, her peer'da aynı.
const FLOOR_DROP := {
	"Terrain_Subway_Ground": 0.12,      # ray yataklarıyla aynı kottaydı
	"Terrain_Hospital_Ground": 0.05,
	"Floor_Rotunda_Center": 0.015,      # dört kanadın zeminiyle köşelerde çakışıyordu
	"Floor_Boulevard_North": 0.015,
	"Floor_Boulevard_South": 0.015,
}


static func separate_floors(model: Node) -> void:
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if FLOOR_DROP.has(String(mi.name)):
			mi.position.y -= float(FLOOR_DROP[String(mi.name)])


## ── Harita dışı görsel kuşak (MAPS "outer_world") ──
## Kamera oyuncunun 12 m gerisinde: kenara gelince arazinin bittiği boşluk görünüyor, harita havada duruyordu. Dışarıya arazinin
## malzemesiyle zemin + haritanın kendi kaya modellerinden kuşak eklenir. Tamamen görsel: çarpışma yok, _bounds'tan SONRA kurulur
## (oyun alanı/minimap/tarama etkilenmez). Güney sırası alçak: kamera o taraftan bakıyor, yüksek kaya oyuncuyu kapatırdı.
const OUTER_GROUND_SIZE := 110.0
const OUTER_GROUND_Y := -0.08
const OUTER_ROCK_SPACING := 6.5
const OUTER_ROCK_OFFSET := 2.0
const OUTER_SOUTH_HEIGHT := 0.26


func _build_outer_world(seed_v: int) -> void:
	var terrain: MeshInstance3D = null
	var cliff: MeshInstance3D = null
	for mi: MeshInstance3D in _model.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null:
			continue
		if terrain == null and "Terrain" in String(mi.name):
			terrain = mi
		if cliff == null and "Cliff" in String(mi.name):
			cliff = mi
	var root := Node3D.new()
	root.name = "OuterWorld"
	add_child(root)
	if terrain:
		_add_outer_ground(root, terrain)
	if cliff:
		_add_outer_rocks(root, cliff, seed_v)


func _add_outer_ground(root: Node3D, terrain: MeshInstance3D) -> void:
	var mat := terrain.get_active_material(0)
	# Doku ölçeği arazinin kendi UV yoğunluğundan (dış zemin aynı tekrar boyunda görünsün)
	var arrays := terrain.mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var uv_per_m := 0.3
	if verts.size() > 1 and uvs.size() == verts.size():
		var a := 0
		var b := 0
		for i in verts.size():
			if verts[i].x < verts[a].x:
				a = i
			if verts[i].x > verts[b].x:
				b = i
		if verts[b].x - verts[a].x > 1.0 and absf(uvs[b].x - uvs[a].x) > 0.01:
			uv_per_m = absf(uvs[b].x - uvs[a].x) / (verts[b].x - verts[a].x)
	var x0 := _bounds.position.x
	var x1 := _bounds.end.x
	var z0 := _bounds.position.z
	var z1 := _bounds.end.z
	var o := OUTER_GROUND_SIZE
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for r: Rect2 in [Rect2(x0 - o, z0 - o, x1 - x0 + o * 2.0, o), Rect2(x0 - o, z1, x1 - x0 + o * 2.0, o),
			Rect2(x0 - o, z0, o, z1 - z0), Rect2(x1, z0, o, z1 - z0)]:
		for c: Vector2 in [r.position, r.position + Vector2(r.size.x, 0), r.end,
				r.position, r.end, r.position + Vector2(0, r.size.y)]:
			st.set_normal(Vector3.UP)
			st.set_uv(c * uv_per_m)
			st.add_vertex(Vector3(c.x, OUTER_GROUND_Y, c.y))
	st.generate_tangents()
	var ground := MeshInstance3D.new()
	ground.name = "OuterGround"
	ground.mesh = st.commit()
	ground.material_override = mat
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(ground)


func _add_outer_rocks(root: Node3D, cliff: MeshInstance3D, seed_v: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v + 31
	var box := cliff.get_aabb()
	var center := Vector3(box.get_center().x, 0.0, box.get_center().z)
	# Model hangi eksende uzunsa kenara paralel yatsın
	var long_yaw := PI * 0.5 if box.size.z > box.size.x else 0.0
	var sides: Array = [
		[Vector3(_bounds.position.x, 0, _bounds.position.z - OUTER_ROCK_OFFSET), Vector3.RIGHT, _bounds.size.x, 0.0, 1.0],
		[Vector3(_bounds.position.x, 0, _bounds.end.z + OUTER_ROCK_OFFSET), Vector3.RIGHT, _bounds.size.x, 0.0, OUTER_SOUTH_HEIGHT],
		[Vector3(_bounds.position.x - OUTER_ROCK_OFFSET, 0, _bounds.position.z), Vector3.BACK, _bounds.size.z, PI * 0.5, 1.0],
		[Vector3(_bounds.end.x + OUTER_ROCK_OFFSET, 0, _bounds.position.z), Vector3.BACK, _bounds.size.z, PI * 0.5, 1.0],
	]
	for s: Array in sides:
		var count := int(ceil(float(s[2]) / OUTER_ROCK_SPACING)) + 1
		for i in count:
			var scale_v := rng.randf_range(0.95, 1.4)
			var h: float = float(s[4]) * rng.randf_range(0.85, 1.25)
			var yaw: float = float(s[3]) + long_yaw + rng.randf_range(-0.22, 0.22) + (PI if rng.randf() < 0.5 else 0.0)
			var basis := Basis(Vector3.UP, yaw).scaled(Vector3(scale_v, h, scale_v))
			var p: Vector3 = (s[0] as Vector3) + (s[1] as Vector3) * (float(i) * OUTER_ROCK_SPACING)
			var rock := MeshInstance3D.new()
			rock.mesh = cliff.mesh
			rock.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(rock)
			rock.global_transform = Transform3D(basis, p - basis * center + Vector3(0, OUTER_GROUND_Y, 0))


## Harita kenarına görünmez duvarlar (oyuncu dışarı yürümesin / düşmesin) + kamera sınırı düzlemleri.
## Varsayılan: modelin kare kapsayıcısı. MAPS "play_octagon" = zemin mesh'inin adı → oyun alanı o mesh'in kapsayıcısına
## oturan DÜZGÜN SEKİZGEN (kenarları eksenlere paralel; Kuantum: kare duvar köşelerde sekizgenin dışını açık bırakıyordu).
func _build_bounds_walls(octagon_mesh: String = "") -> void:
	var body := StaticBody3D.new()
	body.name = "Bounds"
	add_child(body)
	var h := 12.0
	_play_planes.clear()
	var oct: MeshInstance3D = null
	if not octagon_mesh.is_empty():
		oct = _model.find_child(octagon_mesh, true, false) as MeshInstance3D
	if oct != null and oct.mesh != null:
		var a: AABB = oct.global_transform * oct.get_aabb()
		var oc := a.get_center()
		var r := minf(a.size.x, a.size.z) * 0.5          # iç yarıçap (merkezden kenara)
		var edge := 2.0 * r * tan(deg_to_rad(22.5)) + 1.2   # kenar boyu + köşelerde bindirme
		for k in 8:
			var ang := k * PI / 4.0
			var n := Vector2(cos(ang), sin(ang))
			_play_planes.append(Vector3(n.x, n.y, r + n.x * oc.x + n.y * oc.z))
			var cs := CollisionShape3D.new()
			var box := BoxShape3D.new()
			box.size = Vector3(1, h, edge)
			cs.shape = box
			cs.position = Vector3(oc.x + n.x * (r + 0.5), 0, oc.z + n.y * (r + 0.5))
			cs.rotation.y = -ang   # kutunun X ekseni n yönüne döner (ince kenar dışa bakar)
			body.add_child(cs)
		return
	var c := _bounds.get_center()
	var s := _bounds.size
	for side: Array in [[Vector3(_bounds.position.x - 0.5, 0, c.z), Vector3(1, h, s.z + 2)],
			[Vector3(_bounds.end.x + 0.5, 0, c.z), Vector3(1, h, s.z + 2)],
			[Vector3(c.x, 0, _bounds.position.z - 0.5), Vector3(s.x + 2, h, 1)],
			[Vector3(c.x, 0, _bounds.end.z + 0.5), Vector3(s.x + 2, h, 1)]]:
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = side[1]
		cs.shape = box
		cs.position = side[0]
		body.add_child(cs)
	_play_planes.append(Vector3(1, 0, _bounds.end.x))
	_play_planes.append(Vector3(-1, 0, -_bounds.position.x))
	_play_planes.append(Vector3(0, 1, _bounds.end.z))
	_play_planes.append(Vector3(0, -1, -_bounds.position.z))


## CameraController: kamera görüş alanı bu yarı düzlemlerin dışına taşmasın (n·p ≤ d, Vector3(nx, nz, d))
func get_camera_limits() -> Array[Vector3]:
	return _play_planes


# ─────────────────────────────────────────────
#  3. Noktaları zemine oturt + kaydet
# ─────────────────────────────────────────────

func _ray_down(space: PhysicsDirectSpaceState3D, p: Vector3, up: float, down: float) -> Variant:
	var q := PhysicsRayQueryParameters3D.create(p + Vector3(0, up, 0), p - Vector3(0, down, 0))
	var hit := space.intersect_ray(q)
	return null if hit.is_empty() else (hit["position"] as Vector3)


func _snap_points(space: PhysicsDirectSpaceState3D) -> void:
	# Spawn: SpawnPoints çocukları SIRAYLA takım 0-3 (rehber kural 2 — isimler haritaya göre değişiyor)
	var sp: Node = _model.find_child("SpawnPoints", true, false)
	if sp:
		var teams := sp.get_children()
		for t in mini(teams.size(), 4):
			var pts: Array[Vector3] = []
			for slot in teams[t].get_children():
				if slot is Node3D:
					var p: Vector3 = (slot as Node3D).global_position
					var g: Variant = _ray_down(space, p, 3.0, 6.0)
					if g != null:
						p.y = (g as Vector3).y + 0.05
					pts.append(p)
					_spawn_list.append(p)
			TeamManager.register_spawn_points(t, pts)
	# Kart: kaidenin üstüne (Card.tscn zeminden yukarı doğru kurulu) · Kapı: zemine
	for grp: Array in [["CardPoints", 0.6], ["DoorPoints", 2.0]]:
		var root: Node = _model.find_child(grp[0], true, false)
		if root == null:
			continue
		for c in root.get_children():
			if c is Node3D:
				var n3 := c as Node3D
				var g2: Variant = _ray_down(space, n3.global_position, float(grp[1]), 6.0)
				if g2 != null:
					n3.global_position = Vector3(n3.global_position.x, (g2 as Vector3).y + 0.02, n3.global_position.z)
				if grp[0] == "CardPoints":
					_card_list.append(n3.global_position)


# ─────────────────────────────────────────────
#  4. Yükseklik taraması → minimap / güç noktaları / lambalar
# ─────────────────────────────────────────────

func _scan_heights(space: PhysicsDirectSpaceState3D) -> void:
	_grid_w = int(ceil(_bounds.size.x / GRID_STEP))
	_grid_h = int(ceil(_bounds.size.z / GRID_STEP))
	_heights.resize(_grid_w * _grid_h)
	var top := _bounds.end.y + 2.0
	var bottom := _bounds.position.y - 2.0
	# Hücre büyüklüğünde ince kutu aşağı süpürülür → hücredeki EN YÜKSEK yüzey. Tek merkez ışını 0.4 m'lik ince
	# duvarları (Hastane/Metro: tam sayı koordinatta, hücre merkezlerinin arasında) kaçırıyordu.
	var box := BoxShape3D.new()
	box.size = Vector3(GRID_STEP, 0.05, GRID_STEP)
	var sq := PhysicsShapeQueryParameters3D.new()
	sq.shape = box
	sq.collision_mask = 1
	sq.motion = Vector3(0, bottom - top, 0)
	for z in _grid_h:
		# Tarama 1-2 sn sürüyor: satır gruplarına bölünür, aralarda perde ilerler (fizik karesi — uzay sorgusu güvenli)
		if z > 0 and z % SCAN_ROWS_PER_FRAME == 0:
			LOADING.set_progress(get_tree(), LOAD_SHARE + (1.0 - LOAD_SHARE) * float(z) / float(_grid_h))
			await get_tree().physics_frame
			if not is_instance_valid(self):
				return
			space = get_world_3d().direct_space_state
		for x in _grid_w:
			var p := _cell_center(x, z)
			sq.transform = Transform3D(Basis(), Vector3(p.x, top, p.z))
			var frac: PackedFloat32Array = space.cast_motion(sq)
			var h := top + (bottom - top) * frac[0] - 0.025 if frac[0] < 1.0 else NAN
			# Çatılı geçit / tünel / hangar kontrolü: üst yüzey tabandan >= 2.4 m yüksekse altındaki yürünebilir zemini ara
			if not is_nan(h) and h > _bounds.position.y + 2.4:
				var rq := PhysicsRayQueryParameters3D.create(Vector3(p.x, h - 0.5, p.z), Vector3(p.x, bottom, p.z), 1)
				var rhit := space.intersect_ray(rq)
				if not rhit.is_empty():
					var under_y: float = (rhit["position"] as Vector3).y
					if h - under_y >= 2.1:
						h = under_y
			_heights[z * _grid_w + x] = h
	_build_void_walls(space)
	# Duvar/engel: 3×3 komşuluğunun en alçağından belirgin yüksek hücre veya gerçek boşluk (_nav_block)
	_wall.resize(_grid_w * _grid_h)
	for z in _grid_h:
		for x in _grid_w:
			var idx := z * _grid_w + x
			var h := _heights[idx]
			var low := h
			for dz in range(-1, 2):
				for dx in range(-1, 2):
					var nx := clampi(x + dx, 0, _grid_w - 1)
					var nz := clampi(z + dz, 0, _grid_h - 1)
					low = minf(low, _heights[nz * _grid_w + nx])
			_wall[idx] = 1 if h - low > WALL_STEP_HEIGHT or _nav_block[idx] != 0 else 0


## Işın hiçbir şeye çarpmayan (NAN) hücreleri satır satır birleştirip kutu çarpışma olarak kapatır; hücre yüksekliği
## duvar sayılır (minimap'te dolu, lamba/güç noktası kenarına yerleşmez — lamba ışını maske 1 olduğundan engele asılmaz).
## Kısmi hücreler (Liman: bordalama rampası/gemi gövdesi hücrenin bir kısmını kaplıyor, kutu tarama "zemin var" der ama
## yanından suya düşülüyordu): boşluğa komşu hücreler 0.5 m'lik 4 alt hücreye bölünür, merkez ışını (maske 1) bir şeye
## çarpmayan alt hücre de kapatılır.
func _build_void_walls(space: PhysicsDirectSpaceState3D) -> void:
	var body: StaticBody3D = null
	var y0 := _bounds.position.y - 2.0
	var top := _bounds.end.y + 2.0
	var edge: Array[Vector2i] = []
	_nav_block.resize(_grid_w * _grid_h)
	_nav_block.fill(0)
	for z in _grid_h:
		for x in _grid_w:
			if is_nan(_heights[z * _grid_w + x]):
				continue
			for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var nx := x + d.x
				var nz := z + d.y
				if nx >= 0 and nz >= 0 and nx < _grid_w and nz < _grid_h and is_nan(_heights[nz * _grid_w + nx]):
					edge.append(Vector2i(x, z))
					break
	if not edge.is_empty():
		body = StaticBody3D.new()
		body.name = "VoidWalls"
		body.collision_layer = VOID_WALL_LAYER
		body.collision_mask = 0
		add_child(body)
	var half := GRID_STEP * 0.5
	for e in edge:
		var c := _cell_center(e.x, e.y)
		for o: Vector2 in [Vector2(-0.25, -0.25), Vector2(0.25, -0.25), Vector2(-0.25, 0.25), Vector2(0.25, 0.25)]:
			var sx := c.x + o.x * GRID_STEP
			var sz := c.z + o.y * GRID_STEP
			var q := PhysicsRayQueryParameters3D.create(Vector3(sx, top, sz), Vector3(sx, y0, sz), 1)
			if not space.intersect_ray(q).is_empty():
				continue
			_nav_block[e.y * _grid_w + e.x] = 1   # kısmen suya taşan hücre: bot buradan yürümesin
			var cs0 := CollisionShape3D.new()
			var b0 := BoxShape3D.new()
			b0.size = Vector3(half, 10.0, half)
			cs0.shape = b0
			cs0.position = Vector3(sx, y0 + 5.0, sz)
			body.add_child(cs0)
	for z in _grid_h:
		var x := 0
		while x < _grid_w:
			if not is_nan(_heights[z * _grid_w + x]):
				x += 1
				continue
			var start := x
			while x < _grid_w and is_nan(_heights[z * _grid_w + x]):
				_heights[z * _grid_w + x] = VOID_WALL_HEIGHT
				_nav_block[z * _grid_w + x] = 1
				x += 1
			if body == null:
				body = StaticBody3D.new()
				body.name = "VoidWalls"
				body.collision_layer = VOID_WALL_LAYER
				body.collision_mask = 0
				add_child(body)
			var cs := CollisionShape3D.new()
			var box := BoxShape3D.new()
			box.size = Vector3((x - start) * GRID_STEP, 10.0, GRID_STEP)
			cs.shape = box
			var c0 := _cell_center(start, z)
			cs.position = Vector3(c0.x + (x - start - 1) * GRID_STEP * 0.5, y0 + 5.0, c0.z)
			body.add_child(cs)


## ── Kaya engeli (kullanıcı: taşın üstünden köşe duvarlarına çıkılabiliyordu) ──
## Zıplama + kenara tutunma ~1.5 m çıkarır: yer → kaya → 3 m duvar. Kayanın ROCK_SKIRT üstünde kalan kesiti, tepesinden
## ROCK_BLOCK_ABOVE yukarı uzanan görünmez dolu prizma olur. VOID_WALL_LAYER → yalnız oyuncu/bot çarpar; mermi, bomba, görüş ve
## yükseklik taraması kayanın gerçek şeklini görür. ROCK_MIN_HEIGHT altındaki alçak taşlara dokunulmaz.
const ROCK_KEYWORDS: Array[String] = ["Rock", "Boulder", "Cliff"]
const ROCK_MIN_HEIGHT := 0.9
const ROCK_SKIRT := 0.6
const ROCK_BLOCK_ABOVE := 3.5
var _rock_polys: Array[PackedVector2Array] = []   # xz kesitleri (get_nav_grid: bot bu hücrelere girmesin)

func _build_rock_blockers(space: PhysicsDirectSpaceState3D, root: Node) -> void:
	if not _convex_props:
		return
	var body := StaticBody3D.new()
	body.name = "RockBlockers"
	body.collision_layer = VOID_WALL_LAYER
	body.collision_mask = 0
	for n in root.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null or not _has_keyword(String(mi.name), ROCK_KEYWORDS) \
				or _has_keyword(String(mi.name), NO_COLLISION_KEYWORDS) or _has_keyword(String(mi.name), _extra_hidden):
			continue
		var bb := mi.global_transform * mi.get_aabb()
		# Kayanın çevresindeki zemin: en alçak komşu (yanındaki duvarın tepesi sayılmasın)
		var ground := INF
		var c := bb.get_center()
		for k in 8:
			var d := Vector2.RIGHT.rotated(TAU * k / 8.0) * (Vector2(bb.size.x, bb.size.z) * 0.5 + Vector2(0.5, 0.5))
			var g: Variant = _ray_down(space, Vector3(c.x + d.x, bb.end.y, c.z + d.y), 0.2, bb.size.y + 3.0)
			if g != null:
				ground = minf(ground, (g as Vector3).y)
		if ground == INF:
			ground = bb.position.y
		if bb.end.y - ground < ROCK_MIN_HEIGHT:
			continue
		var cut := ground + ROCK_SKIRT
		var pts := PackedVector2Array()
		var faces := mi.mesh.get_faces()
		for i in range(0, faces.size(), 3):
			for e in 3:
				var a := mi.global_transform * faces[i + e]
				var b := mi.global_transform * faces[i + (e + 1) % 3]
				if a.y >= cut:
					pts.append(Vector2(a.x, a.z))
				if (a.y < cut) != (b.y < cut):   # kesit çizgisi
					var m := a.lerp(b, (cut - a.y) / (b.y - a.y))
					pts.append(Vector2(m.x, m.z))
		var hull := Geometry2D.convex_hull(pts)
		if hull.size() < 4:
			continue
		var solid := PackedVector3Array()
		for p in hull:
			solid.append(Vector3(p.x, ground - 0.5, p.y))
			solid.append(Vector3(p.x, bb.end.y + ROCK_BLOCK_ABOVE, p.y))
		var shape := ConvexPolygonShape3D.new()
		shape.points = solid
		var cs := CollisionShape3D.new()
		cs.name = "Block_%s" % mi.name
		cs.shape = shape
		body.add_child(cs)
		_rock_polys.append(hull)
	if body.get_child_count() == 0:
		body.free()
		return
	add_child(body)


## ── Duvar tepesi engeli (kullanıcı: kenar/köşe duvarlarının üstüne hiçbir yerden çıkılmasın) ──
## Adında "Wall" geçen ≥WALL_TOP_MIN boylu her mesh'in tepe yüzeyi (yukarı bakan üst üçgenler, mesh'in kendi ekseninde 0.25 m
## hücrelere işlenip dikdörtgenlere birleştirilir) üstüne yalnız oyuncuyu durduran kutular. Kutu tepenin ÜSTÜNDE başlar →
## duvar dibi, kapı boşlukları, mermi ve bomba etkilenmez; halka/oda biçimli tek parça duvarların içi açık kalır.
const WALL_TOP_MIN := 2.2
const WALL_TOP_CELL := 0.25
const WALL_TOP_BAND := 0.7      # yanındaki hücre bundan daha yüksekse burası duvar tepesi değil, dar çıkıntıdır
const WALL_TOP_BLOCK := 4.0

func _build_wall_top_blockers(root: Node) -> void:
	if not _convex_props:
		return
	var body := StaticBody3D.new()
	body.name = "WallTopBlockers"
	body.collision_layer = VOID_WALL_LAYER
	body.collision_mask = 0
	for n in root.find_children("*Wall*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null or _has_keyword(String(mi.name), NO_COLLISION_KEYWORDS) or _has_keyword(String(mi.name), _extra_hidden):
			continue
		var gt := mi.global_transform
		if (gt * mi.get_aabb()).size.y < WALL_TOP_MIN:
			continue
		# Yalnız Y ekseninde dönmüşse kutular duvarla aynı yöne bakar; ölçek noktalara uygulanır (şekiller ölçeksiz kalsın)
		var rot := gt.basis.orthonormalized() if absf(gt.basis.y.normalized().y) > 0.999 and gt.basis.determinant() > 0.0 else Basis()
		var frame := Transform3D(rot, gt.origin)
		var to_local := frame.affine_inverse() * gt
		var pts := to_local * mi.mesh.get_faces()
		var base := INF
		for p in pts:
			base = minf(base, p.y)
		var tops: Dictionary = {}   # hücre → en yüksek yüzey (tek parça çevre duvarında köşe kuleleri duvardan yüksek olabilir)
		for i in range(0, pts.size(), 3):
			var a := pts[i]
			var b := pts[i + 1]
			var c := pts[i + 2]
			var ty := maxf(a.y, maxf(b.y, c.y))
			if ty - base < WALL_TOP_MIN:
				continue
			var nrm := (b - a).cross(c - a)
			if absf(nrm.y) < nrm.length() * 0.7 or nrm.length_squared() < 1e-8:
				continue
			for x in range(floori(minf(a.x, minf(b.x, c.x)) / WALL_TOP_CELL + 0.01), ceili(maxf(a.x, maxf(b.x, c.x)) / WALL_TOP_CELL - 0.01)):
				for z in range(floori(minf(a.z, minf(b.z, c.z)) / WALL_TOP_CELL + 0.01), ceili(maxf(a.z, maxf(b.z, c.z)) / WALL_TOP_CELL - 0.01)):
					var key := Vector2i(x, z)
					tops[key] = maxf(ty, float(tops.get(key, -INF)))
		# Yarım metrelik yükseklik dilimleri ayrı kutulanır; daha yüksek duvara bitişik dar çıkıntı atlanır (üstünde durulamaz)
		var levels: Dictionary = {}   # dilim → {cells, top}
		for key: Vector2i in tops:
			var y: float = tops[key]
			var ledge := false
			for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				if float(tops.get(key + d, -INF)) > y + WALL_TOP_BAND:
					ledge = true
					break
			if ledge:
				continue
			var lv := floori(y / 0.5)
			if not levels.has(lv):
				levels[lv] = {"cells": {}, "top": -INF}
			levels[lv]["cells"][key] = true
			levels[lv]["top"] = maxf(y, float(levels[lv]["top"]))
		for lv: int in levels:
			var top: float = levels[lv]["top"]
			for r in _merge_cells(levels[lv]["cells"]):
				var box := BoxShape3D.new()
				box.size = Vector3(r.size.x * WALL_TOP_CELL, WALL_TOP_BLOCK, r.size.y * WALL_TOP_CELL)
				var cs := CollisionShape3D.new()
				cs.shape = box
				var mid := (Vector2(r.position) + Vector2(r.size) * 0.5) * WALL_TOP_CELL
				cs.transform = frame * Transform3D(Basis(), Vector3(mid.x, top + 0.05 + WALL_TOP_BLOCK * 0.5, mid.y))
				body.add_child(cs)
	add_child(body)


## Hücre kümesini dikdörtgenlere birleştirir (önce uzun yön, sonra genişlet)
static func _merge_cells(cells: Dictionary) -> Array[Rect2i]:
	var out: Array[Rect2i] = []
	var keys := cells.keys()
	keys.sort()
	for k: Vector2i in keys:
		if not cells.has(k):
			continue
		var w := 1
		while cells.has(k + Vector2i(w, 0)):
			w += 1
		var h := 1
		while cells.has(k + Vector2i(0, h)):
			h += 1
		var size := Vector2i(w, 1) if w >= h else Vector2i(1, h)
		var side := Vector2i(0, 1) if w >= h else Vector2i(1, 0)
		var run := maxi(w, h)
		var along := Vector2i(1, 0) if w >= h else Vector2i(0, 1)
		while true:
			var full := true
			var start := k + side * (size.y if w >= h else size.x)
			for i in run:
				if not cells.has(start + along * i):
					full = false
					break
			if not full:
				break
			size += side
		for x in size.x:
			for z in size.y:
				cells.erase(k + Vector2i(x, z))
		out.append(Rect2i(k, size))
	return out


## Kaya engeline değen (köşe ya da merkez) hücreleri geçilmez yapar
func _mark_rock_cells(wall: PackedByteArray) -> PackedByteArray:
	for poly in _rock_polys:
		var r := Rect2(poly[0], Vector2.ZERO)
		for p in poly:
			r = r.expand(p)
		var x0 := clampi(int((r.position.x - _bounds.position.x) / GRID_STEP), 0, _grid_w - 1)
		var x1 := clampi(int((r.end.x - _bounds.position.x) / GRID_STEP), 0, _grid_w - 1)
		var z0 := clampi(int((r.position.y - _bounds.position.z) / GRID_STEP), 0, _grid_h - 1)
		var z1 := clampi(int((r.end.y - _bounds.position.z) / GRID_STEP), 0, _grid_h - 1)
		for z in range(z0, z1 + 1):
			for x in range(x0, x1 + 1):
				var c := _cell_center(x, z)
				for o: Vector2 in [Vector2.ZERO, Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2(-0.5, 0.5), Vector2(0.5, 0.5)]:
					if Geometry2D.is_point_in_polygon(Vector2(c.x, c.z) + o * GRID_STEP, poly):
						wall[z * _grid_w + x] = 1
						break
	return wall


## Bot gezinme ızgarası (BotNav sözleşmesi): {wall, width, height, origin, cell}; idx = z*width + x, 1 = geçilmez.
## Yükseklik taraması bitmeden {} döner. Geçilmez = minimap duvarı + void/kısmi void hücre + zıplama isteyen basamağın
## üst hücresi (NAV_STEP_MAX). Hücre (0,0) min köşesi = _bounds min X/Z (_cell_center ile aynı hiza).
func get_nav_grid() -> Dictionary:
	if not is_map_ready or _grid_w <= 0 or _grid_h <= 0 or _wall.size() != _grid_w * _grid_h:
		return {}
	if not _nav_grid.is_empty():
		return _nav_grid
	var n := _grid_w * _grid_h
	var wall := PackedByteArray()
	wall.resize(n)
	var has_block := _nav_block.size() == n
	for z in _grid_h:
		for x in _grid_w:
			var i := z * _grid_w + x
			var blocked := _wall[i] == 1 or (has_block and _nav_block[i] == 1)
			if not blocked:
				var hh := _heights[i]
				for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					var nx := x + d.x
					var nz := z + d.y
					if nx < 0 or nz < 0 or nx >= _grid_w or nz >= _grid_h:
						continue
					var j := nz * _grid_w + nx
					if has_block and _nav_block[j] == 1:
						continue   # void komşunun yapay yüksekliği basamak sayılmaz
					if hh - _heights[j] > NAV_STEP_MAX:
						blocked = true
						break
			wall[i] = 1 if blocked else 0
	wall = _mark_rock_cells(wall)
	_nav_grid = {
		"wall": wall,
		"width": _grid_w,
		"height": _grid_h,
		"origin": Vector2(_bounds.position.x, _bounds.position.z),
		"cell": GRID_STEP,
		"heights": _heights,
	}
	return _nav_grid


func _cell_center(x: int, z: int) -> Vector3:
	return Vector3(_bounds.position.x + (x + 0.5) * GRID_STEP, 0, _bounds.position.z + (z + 0.5) * GRID_STEP)


func _is_wall(x: int, z: int) -> bool:
	if x < 0 or z < 0 or x >= _grid_w or z >= _grid_h:
		return true
	return _wall[z * _grid_w + x] == 1


func _build_minimap() -> void:
	minimap_min = Vector2(_bounds.position.x, _bounds.position.z)
	minimap_max = Vector2(_bounds.end.x, _bounds.end.z)
	var img := Image.create(_grid_w, _grid_h, false, Image.FORMAT_RGBA8)
	for z in _grid_h:
		for x in _grid_w:
			img.set_pixel(x, z, Color(1, 1, 1, 1) if _wall[z * _grid_w + x] == 1 else Color(1, 1, 1, 0))
	minimap_texture = ImageTexture.create_from_image(img)


## Güç noktaları: duvar dibindeki açık hücreler (köşe/kenar — labirentteki "köşe" mantığı), spawn'lardan uzak, aralıklı
func _pick_powerup_points(seed_base: int) -> Array[Vector3]:
	var cands: Array[Vector3] = []
	for z in range(1, _grid_h - 1):
		for x in range(1, _grid_w - 1):
			if _is_wall(x, z):
				continue
			var clear := true
			var near_wall := 0
			for dz in range(-1, 2):
				for dx in range(-1, 2):
					if _is_wall(x + dx, z + dz):
						clear = false
			if not clear:
				continue
			for d: Vector2i in [Vector2i(2, 0), Vector2i(-2, 0), Vector2i(0, 2), Vector2i(0, -2)]:
				if _is_wall(x + d.x, z + d.y):
					near_wall += 1
			if near_wall == 0:
				continue
			var p := _cell_center(x, z)
			p.y = _heights[z * _grid_w + x]
			if _near_any(p, _spawn_list, POWERUP_MIN_FROM_SPAWN) or _near_any(p, _card_list, 3.0):
				continue
			cands.append(p)
	return _spread_pick(cands, POWERUP_SPACING, POWERUP_MAX, seed_base + 17)


func _near_any(p: Vector3, list: Array[Vector3], r: float) -> bool:
	for q in list:
		if Vector2(p.x - q.x, p.z - q.z).length() < r:
			return true
	return false


func _spread_pick(cands: Array[Vector3], spacing: float, max_count: int, seed_v: int) -> Array[Vector3]:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	# Fisher-Yates (tohumlu → her peer'da aynı sıra)
	for i in range(cands.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var t := cands[i]
		cands[i] = cands[j]
		cands[j] = t
	var out: Array[Vector3] = []
	for c in cands:
		if out.size() >= max_count:
			break
		if not _near_any(c, out, spacing):
			out.append(c)
	return out


## Otomatik duvar lambaları: duvar dibindeki hücreden duvara yatay ışın → yüzeye Marker3D (-Z koridora bakar)
func _place_lamps(space: PhysicsDirectSpaceState3D, seed_base: int) -> void:
	var lamps := get_node_or_null("WallLamps")
	if lamps == null:
		return
	lamps.set("map_id", String(NetworkManager.get_map_info().get("id", "")))
	lamps.set("energy_scale", float(NetworkManager.get_map_info().get("lamp_energy", 1.0)))
	var cands: Array[Vector3] = []
	var dirs: Array[Vector3] = []
	for z in range(1, _grid_h - 1):
		for x in range(1, _grid_w - 1):
			if _is_wall(x, z):
				continue
			for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				if _is_wall(x + d.x, z + d.y) and not _is_wall(x - d.x, z - d.y):
					var p := _cell_center(x, z)
					p.y = _heights[z * _grid_w + x]
					cands.append(p)
					dirs.append(Vector3(d.x, 0, d.y))
					break
	var order: Array[int] = []
	for i in cands.size():
		order.append(i)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_base + 911
	for i in range(order.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var t := order[i]
		order[i] = order[j]
		order[j] = t
	var max_count := mini(LAMP_MAX, int(_bounds.size.x * _bounds.size.z * LAMP_PER_M2 * _lamp_scale))
	var placed: Array[Vector3] = []
	for i in order:
		if placed.size() >= max_count:
			break
		var floor_p: Vector3 = cands[i]
		if _near_any(floor_p, placed, LAMP_SPACING):
			continue
		var from := floor_p + Vector3(0, 2.0, 0)
		var q := PhysicsRayQueryParameters3D.create(from, from + dirs[i] * 2.5, 1)
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			continue
		var normal: Vector3 = hit["normal"]
		if absf(normal.y) > 0.3:
			continue
		var wall_top: Variant = _ray_down(space, (hit["position"] as Vector3) - normal * 0.3, 8.0, 0.5)
		if wall_top == null or (wall_top as Vector3).y - floor_p.y < LAMP_MIN_WALL:
			continue
		var m := Marker3D.new()
		lamps.add_child(m)
		var y := minf(floor_p.y + 2.75, (wall_top as Vector3).y - 0.25)
		var pos := Vector3((hit["position"] as Vector3).x, y, (hit["position"] as Vector3).z) + normal * 0.02
		m.global_transform = Transform3D(Basis.looking_at(Vector3(normal.x, 0, normal.z).normalized()), pos)
		placed.append(floor_p)
	if lamps.has_method("rebuild"):
		lamps.rebuild()


# ─────────────────────────────────────────────
#  5. Ağaç tepeleri: yerel oyuncuya yakınsa saydam
# ─────────────────────────────────────────────

func _collect_canopies(n: Node) -> void:
	for gi: GeometryInstance3D in n.find_children("*", "GeometryInstance3D", true, false):
		if _has_keyword(String(gi.name), CANOPY_KEYWORDS):
			_canopies.append(gi)
			_canopy_aabb.append((gi.global_transform * gi.get_aabb()).grow(0.3))


## ── Görüş engeli saydamlaştırma (sadece yerel, kullanıcı kuralı: "karakter kameradan GÖRÜNMÜYORSA") ──
## Fizik karesinde kameradan yerel oyuncunun ayak/bel/baş hizasına ışınlar: araya giren duvar/bina mesh'i (trimesh
## StaticBody'sinin ebeveyni) saydamlaşır. Ağaç tepelerinin çarpışması yok → kamera–oyuncu doğrusu AABB'lerini kesiyorsa.
## Zemin/arazi saydamlaşmaz. Karakter açığa çıkınca nesne yavaşça eski haline döner.
const FALL_RESCUE_DEPTH := 4.0
const OCCLUDE_ALPHA := 0.72
const OCCLUDE_HEIGHTS: Array[float] = [0.35, 1.1, 1.8]
const NO_FADE_KEYWORDS: Array[String] = ["Terrain", "Floor", "Ground", "Deck", "Plaza", "Driveway", "Bridge"]
var _occluders: Dictionary = {}   # GeometryInstance3D → true (bu kare kapatanlar)
var _faded: Dictionary = {}       # şu an saydam/geri dönen nesneler


## Tarama 30 Hz'e kısıldı (her fizik karesinde 3 yükseklik × 4 ışın + tüm ağaç AABB'leri + dizi kopyaları çöp üretiyordu);
## geçiş yumuşatması _process'te her karede sürer. Aynı anda saydam nesne sayısı sınırlı: Godot belgesi "20'den fazla
## saydam nesne performansı düşürür" der — ormanda ışın boyunca 10-30 ağaç tepesi birden saydamlaşabiliyordu.
const OCCLUDE_SCAN_INTERVAL := 1.0 / 30.0
const MAX_CANOPY_FADE := 6
var _scan_t := 0.0
var _canopy_cand: Dictionary = {}   # tepe indeksi → oyuncuya uzaklık² (bu taramada ışının kestikleri)


func _physics_process(delta: float) -> void:
	if not is_map_ready:
		return
	_scan_t -= delta
	if _scan_t > 0.0:
		return
	_scan_t = OCCLUDE_SCAN_INTERVAL
	if NetworkManager.is_host():
		_rescue_fallen_bots()
	var me: Variant = GameManager.active_players.get(NetworkManager.get_local_id())
	var cam := get_viewport().get_camera_3d()
	_occluders.clear()
	if me == null or not is_instance_valid(me) or cam == null:
		return
	var watching: bool = me.is_dead and cam.has_method("is_watching_killer") and cam.is_watching_killer()
	if me.is_dead and not watching:
		return
	if not me.is_dead and _rescue_local_if_fallen(me as CharacterBody3D):
		return
	var space := get_world_3d().direct_space_state
	var cpos := cam.global_position
	var players_rids: Array[RID] = []
	for p in GameManager.active_players.values():
		if is_instance_valid(p):
			players_rids.append((p as CollisionObject3D).get_rid())
	var base: Vector3 = cam.get_focus_position() if watching else (me as Node3D).global_position
	_canopy_cand.clear()
	for h in OCCLUDE_HEIGHTS:
		var target := base + Vector3(0, h, 0)
		var exclude := players_rids.duplicate()
		var q := PhysicsRayQueryParameters3D.create(cpos, target, 1)
		for _i in 4:
			q.exclude = exclude
			var hit := space.intersect_ray(q)
			if hit.is_empty():
				break
			exclude.append(hit["rid"])
			var gi := (hit["collider"] as Node).get_parent() as GeometryInstance3D
			if gi and not _has_keyword(String(gi.name), NO_FADE_KEYWORDS):
				_occluders[gi] = true
		for i in _canopies.size():
			if not _canopy_cand.has(i) and _canopy_aabb[i].intersects_segment(cpos, target):
				_canopy_cand[i] = _canopy_aabb[i].get_center().distance_squared_to(base)
	# Ağaç tepeleri: oyuncuya EN YAKIN MAX_CANOPY_FADE tanesi (asıl saklayanlar onlar)
	var picked: Array = _canopy_cand.keys()
	if picked.size() > MAX_CANOPY_FADE:
		picked.sort_custom(func(a: int, b: int) -> bool: return float(_canopy_cand[a]) < float(_canopy_cand[b]))
		picked.resize(MAX_CANOPY_FADE)
	for i: int in picked:
		_occluders[_canopies[i]] = true


var _last_safe_pos: Vector3 = Vector3.INF
var _bot_safe_pos: Dictionary = {}


func _rescue_local_if_fallen(me: CharacterBody3D) -> bool:
	if me == null:
		return false
	if me.is_on_floor() and me.global_position.y >= _bounds.position.y - 0.5:
		_last_safe_pos = me.global_position
		return false
	if me.global_position.y >= _bounds.position.y - FALL_RESCUE_DEPTH:
		return false
	# Haritadan düşme engeli: üsse (kartla bedava kaçış) değil son güvenli zemine geri koy
	me.velocity = Vector3.ZERO
	me.global_position = _last_safe_pos if _last_safe_pos != Vector3.INF else GameManager.get_spawn_position(NetworkManager.get_local_id(), int(me.get("team_id")))
	me.reset_physics_interpolation()
	return true


## Düşme kurtarmasının bot karşılığı: botları SADECE host sürer (konum host otoriteli, _broadcast_state ile yayılır) →
## haritanın altına düşen canlı bot son güvenli zemine (yoksa spawn'ına) geri konur.
func _rescue_fallen_bots() -> void:
	var limit := _bounds.position.y - FALL_RESCUE_DEPTH
	for p in GameManager.active_players.values():
		if not is_instance_valid(p) or p.get("is_bot") != true or p.get("is_dead") == true:
			continue
		var body := p as CharacterBody3D
		if body == null:
			continue
		var bid := int(body.get("peer_id"))
		if body.is_on_floor() and body.global_position.y >= _bounds.position.y - 0.5:
			_bot_safe_pos[bid] = body.global_position
			continue
		if body.global_position.y >= limit:
			continue
		body.velocity = Vector3.ZERO
		body.global_position = _bot_safe_pos.get(bid, GameManager.get_spawn_position(bid, int(body.get("team_id"))))
		body.reset_physics_interpolation()


func _process(delta: float) -> void:
	if _occluders.is_empty() and _faded.is_empty():
		return
	for gi in _occluders:
		_faded[gi] = true
	var k := 1.0 - exp(-10.0 * delta)
	for gi: GeometryInstance3D in _faded.keys():
		if not is_instance_valid(gi):
			_faded.erase(gi)
			continue
		var want := OCCLUDE_ALPHA if _occluders.has(gi) else 0.0
		gi.transparency = lerpf(gi.transparency, want, k)
		if want == 0.0 and gi.transparency < 0.01:
			gi.transparency = 0.0
			_faded.erase(gi)
