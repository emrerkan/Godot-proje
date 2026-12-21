## SmokeCloud.gd — Sis bombasının duman bulutu (CS:GO tarzı), her peer'da YEREL görsel (Bomb.gd oluşturur).
##
## Hacimsel sis (FogVolume) kullanır — kameraya dönük kart/parçacık DEĞİL (onlar "kare kare" görünüyordu ve zemine
## değdikleri yerde düz kenar bırakıyordu). Gerçek 3B yoğunluk: el feneri ışığı içinde saçılır (huzme), yoğun olduğu
## için içindekini/arkasındakini tamamen kapatır. Şekil/gölgeleme fog_smoke_cloud.gdshader'da: opak çekirdek +
## kenarda topaklı kümeler (tek FogVolume).
##
## Akış: fitil biter → bulut ~0.9 sn'de kutudan dışarı "patlayarak" büyür → SMOKE süresince durur, yavaşça döner
## (gürültü dokusu kayar, kıvrılan duman hissi) → sonunda seyrelip kaybolur.
##
## PERFORMANS: haritanın Environment'ında hacimsel sis normalde KAPALI. İlk bulut açar, son bulut silinince eski haline
## döndürür (_active_count) → duman yokken oyun hiç yavaşlamaz. Gürültü dokusu harita yüklenirken hazırlanır (warm_up).
## Oyun mantığına dokunmaz (mermiler geçer, hasar yok).

extends Node3D

const SHADER := preload("res://scenes/world/fog_smoke_cloud.gdshader")
const DENSITY := 8.0                  # yoğunluk (yüksek = birkaç metrede tamamen opak; CS:GO dumanı gibi)
const HEIGHT := 4.4                   # bulut yüksekliği (m) — görsel ölçekli karakter ~2.5 m; başın üstünde ≥1 m sis kalsın (tepeden kamera)
## Kutu yarı genişliği / yarıçap: kenar kümeleri oynanış yarıçapının biraz dışına taşar (shader `extent` ile aynı)
const EXTENT := 1.2
const GROW_TIME := 0.9                # patlayıp büyüme süresi
const FADE_TIME := 3.5                # sonunda seyrelme süresi
const SPIN_SPEED := 0.12              # rad/sn — gürültü dokusu kayar, duman kıvrılıyor gibi görünür
const ALBEDO := Color(0.62, 0.65, 0.68)   # ışığı saçan gri duman (çok açık albedo sıcak ışığı turuncuya boyuyordu)
const AMBIENT := Color(0.20, 0.21, 0.225)  # kendi hafif parlaklığı — karanlık haritada da gri bir duman kütlesi olarak seçilsin

static var _active_count := 0
static var _active_clouds: Array[Node3D] = []
static var _env_prev: Dictionary = {}   # hacimsel sis açılmadan önceki Environment ayarları
static var _noise_tex: NoiseTexture3D = null

var _radius := 5.0
var _duration := 12.0
var _volume: FogVolume
var _mat: ShaderMaterial
var _density := DENSITY
var _env: Environment
var _spin := 0.0
## true: yükleme sırasında shader/froxel ön ısıtması için minik, geçici bulut (ImportedMap._prewarm_render) — kendi kendine
## solmaz, çağıran siler. İlk gerçek sis bombasında hacimsel sis shader derlemesi oyunu dondurmasın.
var prewarm := false


func setup(radius: float, duration: float) -> void:
	_radius = radius
	_duration = duration


## Harita yüklenirken çağrılır (PowerupManager._ready) — gürültü dokusu ilk sis anında üretilip oyunu dondurmasın
static func warm_up() -> void:
	_get_noise()


func _ready() -> void:
	_enable_volumetric_fog()

	_mat = ShaderMaterial.new()
	_mat.shader = SHADER
	_mat.set_shader_parameter(&"density", DENSITY)
	_mat.set_shader_parameter(&"smoke_albedo", ALBEDO)
	_mat.set_shader_parameter(&"smoke_ambient", AMBIENT)
	_mat.set_shader_parameter(&"noise_tex", _get_noise())
	_mat.set_shader_parameter(&"extent", EXTENT)
	_apply_seed.call_deferred()

	_volume = FogVolume.new()
	_volume.shape = RenderingServer.FOG_VOLUME_SHAPE_BOX
	_volume.material = _mat
	_volume.size = Vector3(0.6, 0.5, 0.6)
	_volume.position.y = HEIGHT * 0.5 - 0.2
	add_child(_volume)

	# Patlayıp büyüme: önce hızlı, sonra yavaşlayarak
	var full := Vector3(_radius * 2.0 * EXTENT, HEIGHT, _radius * 2.0 * EXTENT)
	var tw := create_tween()
	tw.tween_property(_volume, "size", full, GROW_TIME).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	if not prewarm:
		_active_clouds.append(self)
		_fade_later()


## Küme düzeni konumdan türetilir (her bulut farklı siluet, her peer'da aynı). Ertelenmiş: Bomb konumu add_child'dan
## SONRA veriyor.
func _apply_seed() -> void:
	_mat.set_shader_parameter(&"seed", fposmod(global_position.x * 1.7 + global_position.z * 2.3, TAU))


func _process(delta: float) -> void:
	_spin += SPIN_SPEED * delta
	_volume.rotation.y = _spin


func _fade_later() -> void:
	await get_tree().create_timer(GROW_TIME + _duration).timeout
	if not is_instance_valid(self):
		return
	var tw := create_tween().set_parallel(true)
	tw.tween_method(_set_density, DENSITY, 0.0, FADE_TIME).set_ease(Tween.EASE_IN)
	tw.tween_property(_volume, "size", _volume.size * 1.25, FADE_TIME)  # dağılırken genişler
	tw.chain().tween_callback(queue_free)


func _set_density(value: float) -> void:
	_density = value
	_mat.set_shader_parameter(&"density", value)


func _exit_tree() -> void:
	_active_clouds.erase(self)
	_active_count -= 1
	if _active_count <= 0:
		_active_count = 0
		_restore_volumetric_fog()


## Bot görüş kontrolü: a → b yatay doğru parçası aktif yoğun bir sis bulutundan geçiyor mu?
static func blocks_segment(a: Vector3, b: Vector3) -> bool:
	if _active_clouds.is_empty():
		return false
	var a2 := Vector2(a.x, a.z)
	var b2 := Vector2(b.x, b.z)
	var ab := b2 - a2
	var ab_len2 := ab.length_squared()
	for cloud: Node3D in _active_clouds:
		if not is_instance_valid(cloud) or not cloud.is_inside_tree():
			continue
		if float(cloud.get("_density")) < DENSITY / 6.0:
			continue  # dağılmak üzere olan ince sis görüşü kesmez
		var r: float = float(cloud.get("_radius")) * 0.85
		var c2 := Vector2(cloud.global_position.x, cloud.global_position.z)
		var t := clampf((c2 - a2).dot(ab) / ab_len2, 0.0, 1.0) if ab_len2 > 0.0001 else 0.0
		var closest := a2 + ab * t
		if closest.distance_squared_to(c2) <= r * r:
			return true
	return false


## Nokta (dünya) yerel kameradan bakınca bulutun içinde/arkasında mı? Toplamalı görseller (WallLamps huzmesi) sisten
## etkilenmez → bunu sorup kendileri söner, yoksa önlerindeki oyuncunun silueti sisin içinden seçilir.
static func hides_from_camera(point: Vector3, cam_pos: Vector3) -> bool:
	if _active_clouds.is_empty() or cam_pos.y <= point.y + 0.1:
		return false
	# Bakış ışınının bulut yüksekliği altında kalan parçası
	var k := clampf(HEIGHT / (cam_pos.y - point.y), 0.0, 1.0)
	return blocks_segment(point, point.lerp(cam_pos, k))


# ─────────────────────────────────────────────
#  Hacimsel sisi sadece duman varken aç
# ─────────────────────────────────────────────

func _enable_volumetric_fog() -> void:
	_env = _find_environment()
	_active_count += 1
	if _env == null or _active_count > 1:
		return
	_env_prev = {
		"enabled": _env.volumetric_fog_enabled,
		"density": _env.volumetric_fog_density,
		"length": _env.volumetric_fog_length,
		"temporal": _env.volumetric_fog_temporal_reprojection_enabled,
		"spread": _env.volumetric_fog_detail_spread,
	}
	_env.volumetric_fog_enabled = true
	if not bool(_env_prev["enabled"]):
		_env.volumetric_fog_density = 0.0        # global sis yok — sadece FogVolume'lar
	_env.volumetric_fog_length = maxf(_env.volumetric_fog_length, 72.0)  # FOV 40 kamera ~39 m uzakta → ekranın üst yarısındaki sis kesilmesin
	_env.volumetric_fog_temporal_reprojection_enabled = true  # yumuşak, titremesiz
	_env.volumetric_fog_detail_spread = 1.0   # derinlik dilimleri eşit → 39 m'deki bulutta topaklar seçilir


static func _restore_volumetric_fog() -> void:
	if _env_prev.is_empty():
		return
	var env := _last_env
	if env:
		env.volumetric_fog_enabled = _env_prev["enabled"]
		env.volumetric_fog_density = _env_prev["density"]
		env.volumetric_fog_length = _env_prev["length"]
		env.volumetric_fog_temporal_reprojection_enabled = _env_prev["temporal"]
		env.volumetric_fog_detail_spread = _env_prev["spread"]
	_env_prev = {}


static var _last_env: Environment = null

func _find_environment() -> Environment:
	var w := get_world_3d()
	var env: Environment = w.environment if w else null
	if env == null and w:
		env = w.fallback_environment
	_last_env = env
	return env


## Ham fbm gürültüsü (kontrast/rampa shader'da), tek sefer üretilir, tüm bulutlar paylaşır
static func _get_noise() -> NoiseTexture3D:
	if _noise_tex:
		return _noise_tex
	var n := FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = 0.085
	n.fractal_type = FastNoiseLite.FRACTAL_FBM
	n.fractal_octaves = 3
	_noise_tex = NoiseTexture3D.new()
	_noise_tex.width = 48
	_noise_tex.height = 32
	_noise_tex.depth = 48
	_noise_tex.seamless = true
	_noise_tex.normalize = true
	_noise_tex.noise = n
	return _noise_tex
