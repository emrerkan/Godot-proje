## CameraController.gd
## Yerel oyuncuyu sinematik şekilde takip eden izometrik kamera.
## Exponential lerp kullanır: hedefe hızlı yaklaşır, varınca yumuşar.

extends Camera3D

## Görüş açısı (kullanıcı: "eğiklik çok, aşağıdaki karakter küçük benimki kocaman"): FOV 75'te ekran kenarındaki duvarlar
## dışa devriliyor, kameraya yakın/uzak karakter boyu çok farklıydı. Dar FOV + aynı açıdan uzak kamera = ekran ortasında AYNI
## zemin kapsamı, çok daha az perspektif bozulması. OFFSET, FOV 75'teki (0,10,8) kapsamını koruyacak şekilde ölçeklenir
## (40° → ×2.11, kamera–oyuncu ~27 m). Kameradan mesafeyle çalışan eşikler (sis, uzak ışık sönmesi,
## ot/lamba görünürlüğü) bu yüzden kaydırıldı — FOV değişirse onları da güncelle.
const FOV_DEG      := 40.0
const BASE_OFFSET  := Vector3(0, 10, 8)   # FOV 75'teki temel ofset (kapsam referansı)
const BASE_FOV_DEG := 75.0
var OFFSET := BASE_OFFSET * (tan(deg_to_rad(BASE_FOV_DEG * 0.5)) / tan(deg_to_rad(FOV_DEG * 0.5)))
const PITCH        := -50.0
const FOLLOW_SPEED := 7.0   # Yükselt = daha hızlı; düşür = daha geride kalır

## Ekran sarsıntısı (trauma modeli): add_trauma(0..1) — PowerupManager patlamada yakınlığa göre çağırır.
## Takip konumuna dokunmaz; h_offset/v_offset + hafif yuvarlanma ile uygulanır.
const SHAKE_MAX_OFFSET := 0.55   # m
const SHAKE_MAX_ROLL   := 2.5    # derece
const SHAKE_DECAY      := 1.4    # trauma/sn
const SHAKE_FREQ       := 28.0

## ── Harita sınırı (kullanıcı: "sınıra gelince kamera en fazla orayı göstersin, arkasını göstermesin") ──
## Harita get_camera_limits() → yarı düzlemler Vector3(nx, nz, d): n·p ≤ d (ImportedMap: kare ya da sekizgen, Map.gd: Labirent).
## Kameranın baktığı nokta (oyuncu) clampf mantığıyla içeri itilir: ekranın yere düşen izi (footprint) hiçbir düzlemi geçmez.
## Ekranın üst kenarı ~50 m öteye bakıyor (pitch -50°, fov 75°) — tamamı sayılsa kamera kuzeyde hiç ilerlemezdi →
## iz FAR_VIEW_CAP'te kesilir (ötesi karanlıkta zaten görünmüyor).
const FAR_VIEW_CAP := 16.0
const SIDE_VIEW_FRACTION := 0.85
const FOOT_ROWS := 24
var _limits: Array[Vector3] = []
var _foot := PackedVector2Array()   # ekran izinin bakış noktasına göre XZ ofsetleri (önbellek)
var _foot_key := Vector3.ZERO       # (genişlik, yükseklik, fov) değişince yeniden hesaplanır

## ── Hareket vuruşları (yay): punch = bıçak hamlesi/takla yönünde kısa itme, dip = iniş çöküşü ──
## Takip konumu (_follow_pos) ayrı tutulur, yay ofseti üstüne eklenir → lerp ofseti yutmaz. Ofset küçük (≤ ~0.6 m)
## ve sınır kıstırmasından SONRA eklenir. Sadece yerel kamera (ağ yok). Ayarlar "Ekran sarsıntısı" ile ölçeklenir.
const PUNCH_OMEGA := 18.0    # rad/sn — ~0.25 sn'de durulur
const PUNCH_ZETA  := 0.6     # sönüm (tek küçük geri sekme ~%9)
const DIP_OMEGA   := 15.0    # ~0.3 sn
const DIP_ZETA    := 0.55
const DIP_MAX     := 2.0     # m (kullanıcı: 0.6 m 39 m'den fark edilmiyordu)
const KICK_MAX    := 2.6     # m — ofset tavanı (sınır mantığını bozmasın)
var _follow_pos := Vector3.ZERO
var _punch_x := Vector3.ZERO
var _punch_v := Vector3.ZERO
var _dip_x := Vector3.ZERO
var _dip_v := Vector3.ZERO
var _rot_x := Vector3.ZERO
var _rot_v := Vector3.ZERO

## ── Öldüreni izleme (kullanıcı isteği): ölünce kısa süre kendi cesedi, sonra yeniden doğana kadar öldüren oyuncu ──
## Sadece yerel kamera (ağ yok). Öldüren görünmezse ya da öldüyse kamera son görülen yerde bekler (yerini ele vermez,
## doğduğu üsse atlamaz). Kart/kapı/güç görünürlüğü hâlâ cesedin konumuna bağlı → izleyen ek bilgi almaz.
const DEATH_WATCH_DELAY := 0.6   # sn
var _watched: Node3D = null
var _watch_delay := 0.0
var _focus := Vector3.INF        # kameranın baktığı oyuncu konumu (sınır kıstırmasından önce)

var _target: Node3D = null
var _snapped: bool  = false
var _trauma := 0.0
var _blast := 0.0   # patlama kanalı (ayrı genlik: TestTuning.cam_shake_max_offset)
var _shake_t := 0.0
var _noise := FastNoiseLite.new()


func add_trauma(amount: float) -> void:
	# Ayarlar → Kontroller → Ekran sarsıntısı (0 = kapalı)
	var mult := float(preload("res://scenes/settings/GameSettings.gd").get_value("camera_shake"))
	_trauma = clampf(_trauma + amount * mult, 0.0, 1.0)


## Patlama sarsıntısı: kendi (büyük) genliği var; add_trauma (iniş, flaş...) SHAKE_MAX_OFFSET'te kalır
func add_blast_trauma(amount: float) -> void:
	var mult := float(preload("res://scenes/settings/GameSettings.gd").get_value("camera_shake"))
	_blast = clampf(_blast + amount * mult, 0.0, 1.0)


## Bıçak hamlesi / takla: görüşü dünya XZ yönünde kısa itme (amount m, ~0.25-0.4), yayla geri döner
func punch(dir: Vector3, amount: float) -> void:
	var flat := Vector3(dir.x, 0.0, dir.z)
	if flat.length_squared() < 0.0001:
		return
	var mult := float(preload("res://scenes/settings/GameSettings.gd").get_value("camera_shake"))
	if mult <= 0.0:
		return
	# Hız darbesi: tepe ofseti ≈ amount olacak şekilde
	var omega: float = TestTuning.cam_punch_omega
	var zeta: float = TestTuning.cam_punch_zeta
	_punch_v += flat.normalized() * (amount * mult / _spring_peak(omega, zeta))


## Bıçak hamlesi vb. için X/Y/Z rotasyon darbesi (derece), yayla geri döner
func rot_kick(deg: Vector3) -> void:
	if deg.length_squared() < 0.0001:
		return
	var mult := float(preload("res://scenes/settings/GameSettings.gd").get_value("camera_shake"))
	if mult <= 0.0:
		return
	var omega: float = TestTuning.cam_punch_omega
	var zeta: float = TestTuning.cam_punch_zeta
	_rot_v += deg * (mult / _spring_peak(omega, zeta))


## İniş: kamera kısa süre oyuncuya doğru (bakış ekseni + biraz aşağı) çöker, ~0.3 sn'de geri yaylanır (amount 0..1)
func dip(amount: float) -> void:
	var mult := float(preload("res://scenes/settings/GameSettings.gd").get_value("camera_shake"))
	var a := clampf(amount, 0.0, 1.0) * mult
	if a <= 0.0:
		return
	var axis := (-global_basis.z + Vector3.DOWN * 0.5).normalized()
	_dip_v += axis * (DIP_MAX * a / _spring_peak(DIP_OMEGA, DIP_ZETA))


## 0'dan birim hızla başlayan sönümlü yayın ulaştığı tepe ofseti — _update_kicks'in AYRIK adımıyla simüle edilir
## (analitik formül 60 Hz'de tepeyi ~%45 fazla tahmin ediyordu)
static func _spring_peak(omega: float, zeta: float) -> float:
	var dt := 1.0 / float(maxi(Engine.physics_ticks_per_second, 1))
	var x := 0.0
	var v := 1.0
	var peak := 0.0
	for i in 120:
		v += (-omega * omega * x - 2.0 * zeta * omega * v) * dt
		x += v * dt
		if x < peak:
			break
		peak = x
	return maxf(peak, 0.001)


## Yarı örtük Euler yay adımı (fizik karesinde kararlı)
func _update_kicks(delta: float) -> void:
	var p_omega: float = TestTuning.cam_punch_omega
	var p_zeta: float = TestTuning.cam_punch_zeta
	var acc := -p_omega * p_omega * _punch_x - 2.0 * p_zeta * p_omega * _punch_v
	_punch_v += acc * delta
	_punch_x += _punch_v * delta
	acc = -DIP_OMEGA * DIP_OMEGA * _dip_x - 2.0 * DIP_ZETA * DIP_OMEGA * _dip_v
	_dip_v += acc * delta
	_dip_x += _dip_v * delta
	acc = -p_omega * p_omega * _rot_x - 2.0 * p_zeta * p_omega * _rot_v
	_rot_v += acc * delta
	_rot_x += _rot_v * delta
	if _punch_x.length_squared() < 1e-6 and _punch_v.length_squared() < 1e-5:
		_punch_x = Vector3.ZERO
		_punch_v = Vector3.ZERO
	if _dip_x.length_squared() < 1e-6 and _dip_v.length_squared() < 1e-5:
		_dip_x = Vector3.ZERO
		_dip_v = Vector3.ZERO
	if _rot_x.length_squared() < 1e-6 and _rot_v.length_squared() < 1e-5:
		_rot_x = Vector3.ZERO
		_rot_v = Vector3.ZERO


## _physics_process'ten — kamera physics interpolation açık, dönüş fizik karesinde değişmeli
func _update_shake(delta: float) -> void:
	var shake_rot := Vector3.ZERO
	if _trauma > 0.0 or _blast > 0.0:
		_trauma = maxf(_trauma - TestTuning.cam_shake_decay * delta, 0.0)
		_blast = maxf(_blast - TestTuning.cam_shake_decay * delta, 0.0)
		_shake_t += delta * TestTuning.cam_shake_freq
		var s := maxf(_trauma * _trauma, _blast * _blast)
		var off := maxf(SHAKE_MAX_OFFSET * _trauma * _trauma, TestTuning.cam_shake_max_offset * _blast * _blast)
		var max_rot: Vector3 = TestTuning.cam_shake_max_rot
		h_offset = off * _noise.get_noise_2d(_shake_t, 0.0)
		v_offset = off * _noise.get_noise_2d(_shake_t, 100.0)
		shake_rot = Vector3(
			max_rot.x * s * _noise.get_noise_2d(_shake_t, 300.0),
			max_rot.y * s * _noise.get_noise_2d(_shake_t, 400.0),
			max_rot.z * s * _noise.get_noise_2d(_shake_t, 200.0),
		)
	elif h_offset != 0.0 or v_offset != 0.0:
		h_offset = 0.0
		v_offset = 0.0
	rotation_degrees = Vector3(TestTuning.camera_pitch, 0.0, 0.0) + shake_rot + _rot_x


func _ready() -> void:
	_apply_tuning()
	_noise.frequency = 0.4  # × SHAKE_FREQ ≈ 11 Hz titreşim
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_ON
	GameManager.local_player_spawned.connect(_on_local_player_spawned)
	GameManager.kill_happened.connect(_on_kill_happened)
	if not TestTuning.camera_changed.is_connected(_apply_tuning):
		TestTuning.camera_changed.connect(_apply_tuning)


func _apply_tuning() -> void:
	var cur_fov: float = clampf(TestTuning.camera_fov_deg, 10.0, 120.0)
	OFFSET = TestTuning.camera_base_offset * (tan(deg_to_rad(BASE_FOV_DEG * 0.5)) / tan(deg_to_rad(cur_fov * 0.5)))
	rotation_degrees = Vector3(TestTuning.camera_pitch, 0.0, rotation_degrees.z)
	fov = cur_fov
	_foot_key = Vector3.ZERO   # sınır izi yeni açı/ofsetle yeniden hesaplansın


func _on_local_player_spawned(player: Node) -> void:
	_target  = player
	_watched = null
	_snapped = false   # Yeni oyuncu: ilk frame'de anında konumlan
	_fetch_limits()


## Sistem testi (scenes/benchmark/Benchmark.gd): kamerayı başka bir oyuncuya bağla (yumuşak geçiş, snap yok)
func spectate(node: Node3D) -> void:
	_target = node


func _on_kill_happened(killer_peer_id: int, victim_peer_id: int, _method: int) -> void:
	if victim_peer_id != NetworkManager.get_local_id() or killer_peer_id == victim_peer_id or GameManager.is_benchmark:
		return
	var killer: Variant = GameManager.active_players.get(killer_peer_id)
	if killer == null or not is_instance_valid(killer):
		return
	_watched = killer as Node3D
	_watch_delay = DEATH_WATCH_DELAY


## Ölüyken öldüren oyuncu izleniyor mu (ses dinleyicisi ve görüş engeli taraması buna göre odak değiştirir)
func is_watching_killer() -> bool:
	return _watched != null and _watch_delay <= 0.0


## Kameranın odağı: normalde takip edilen oyuncunun, ölüyken öldürenin (son görülen) konumu
func get_focus_position() -> Vector3:
	return _focus


func _update_focus(delta: float) -> void:
	if _watched != null and not bool(_target.get("is_dead")):
		_watched = null   # yeniden doğdu
	if _watched == null:
		_focus = _target.global_position
		return
	if _watch_delay > 0.0:
		_watch_delay -= delta
		_focus = _target.global_position
		return
	if not is_instance_valid(_watched) or bool(_watched.get("is_dead")):
		_watched = _target   # öldüren öldü/ayrıldı: bir daha takip etme, _focus son yerinde kalır
	if _watched != _target and not bool(_watched.call("is_hidden_from_local")):
		_focus = _watched.global_position


func _fetch_limits() -> void:
	var map := get_parent()
	if map != null and map.has_method("get_camera_limits"):
		_limits.assign(map.call("get_camera_limits"))


## Ekranın yere düşen izi: ekran kenarlarındaki ışınların bakış noktası yüksekliğindeki zemin kesişimleri (ofset olarak)
func _footprint() -> PackedVector2Array:
	var vp := get_viewport().get_visible_rect().size
	var key := Vector3(vp.x, vp.y, fov)
	if key == _foot_key and not _foot.is_empty():
		return _foot
	_foot_key = key
	_foot = PackedVector2Array()
	# Ekran üstü yanlara daha geniş açılır (yamuk) — yan sınır oyuncunun satırındaki genişliğe göre alınır, yoksa kenara
	# giden oyuncu ekrandan çıkardı. SIDE_VIEW_FRACTION: oyuncu kenardayken ekran kenarına bu oran kadar yaklaşabilir.
	var mid := project_ray_normal(Vector2(vp.x, vp.y * 0.5))
	var half_w := absf((OFFSET + mid * (OFFSET.y / maxf(-mid.y, 0.01))).x) * SIDE_VIEW_FRACTION
	for i in FOOT_ROWS + 1:
		var sy := vp.y * float(i) / float(FOOT_ROWS)
		for sx: float in [0.0, vp.x]:
			var dir := project_ray_normal(Vector2(sx, sy))
			if dir.y > -0.01:
				continue
			var p := OFFSET + dir * (OFFSET.y / -dir.y)   # kamera bakış noktasının OFFSET kadar üstünde
			if p.z < -FAR_VIEW_CAP:
				continue
			_foot.append(Vector2(clampf(p.x, -half_w, half_w), p.z))
	return _foot


## Bakış noktasını sınırların içine kıstır (her düzlem için clampf; köşelerde birkaç tur yeter)
func _clamp_look(p: Vector3) -> Vector3:
	if _limits.is_empty():
		return p
	var foot := _footprint()
	if foot.is_empty():
		return p
	var t := Vector2(p.x, p.z)
	for _it in 4:
		for pl: Vector3 in _limits:
			var n := Vector2(pl.x, pl.y)
			var reach := -INF
			for f: Vector2 in foot:
				reach = maxf(reach, n.dot(f))
			var over := n.dot(t) - (pl.z - reach)
			if over > 0.0:
				t -= n * over
	return Vector3(t.x, p.y, t.y)


func _physics_process(delta: float) -> void:
	if _target == null or not is_instance_valid(_target):
		_update_shake(delta)
		return
	if _limits.is_empty():
		_fetch_limits()
	_update_focus(delta)
	var desired: Vector3 = _clamp_look(_focus) + OFFSET
	if not _snapped:
		_follow_pos = desired
		_punch_x = Vector3.ZERO
		_punch_v = Vector3.ZERO
		_dip_x = Vector3.ZERO
		_dip_v = Vector3.ZERO
		_rot_x = Vector3.ZERO
		_rot_v = Vector3.ZERO
		global_position = desired
		_update_shake(delta)
		reset_physics_interpolation()
		_snapped = true
	else:
		# Exponential decay lerp — framerate bağımsız, sinematik yumuşaklık
		_follow_pos = _follow_pos.lerp(desired, 1.0 - exp(-TestTuning.camera_follow_speed * delta))
		_update_kicks(delta)
		_update_shake(delta)
		global_position = _follow_pos + (_punch_x + _dip_x).limit_length(KICK_MAX)
