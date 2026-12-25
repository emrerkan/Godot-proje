## HandRifle.gd — eldeki tüfek görseli (SkeletonModifier3D, en son çalışır: UpperBodyLayer + SpineTwist sonrası).
## Tüfek her kare sağ elde (kabza) durur ve sol ele (ön el) doğru hizalanır → hangi animasyon oynarsa
## oynasın iki elin arasında kalır. Sol el ayrılınca (şarjör değiştirme / bomba atma) son geçerli tutuşu
## sağ ele göre korur. Mermi tüfeğin "Muzzle" marker'ından çıkar (Weapon.visual_muzzle).

extends SkeletonModifier3D

const GRIP_BONE := "hand_r"
const SUPPORT_BONE := "hand_l"
const VALID_HAND_DIST := Vector2(0.12, 0.65)  # bu aralıktaysa iki elle tutuş geçerli

var rifle: Node3D = null
## Nişan yönünü veren node (Player root, -Z = nişan). Atanırsa tüfeğin nişandan yatay sapması ölçülür.
var aim_node: Node3D = null
## Tüfek namlusunun nişan yönünden yatay sapması (rad, dünya +Y etrafında; + = sola). Player omurgayı
## bununla düzeltir (Mixamo nişan pozu tüfeği gövdenin ~60° soluna tutuyor).
var aim_error := 0.0
var aim_valid := false   # bu kare iki elle geçerli tutuş + ölçüm var mı
var _grip := -1
var _support := -1
var _mid1_r := -1
var _mid2_r := -1
var _mid1_l := -1
var _mid2_l := -1
var _rel_to_hand := Transform3D.IDENTITY   # son geçerli tutuşta tüfeğin sağ ele göre konumu
var _has_rel := false

## Bıçaklama: show_knife(süre) boyunca tüfek gizlenir, sağ elde bıçak (yumruk içinde, ağız başparmak yönünde)
var knife: Node3D = null
var _knife_time := 0.0
var _middle := -1
var _thumb := -1


## ── Prosedürel hareketler (yalnız görsel; headless'ta hiç çalışmaz) ──
## Hepsi tutuş ölçüldükten (xf, aim_error, _rel_*) SONRA uygulanır: tüfek `ofset` kadar oynar, iki kol da IK ile
## tüfeği izler (eller kopmaz). Merminin doğduğu nokta ("BulletMuzzle", bullet_muzzle()) ofsetsiz kalır →
## seri atışta önceki tepme sonraki mermiyi kaydırmaz. Alev/kovan görünen "Muzzle"/"Eject" marker'larını kullanır.
## Uzunluklar iskelet uzayında (m); tüfek uzayı: -Z namlu, +Y üst, +X sağ.
##
## Geri tepme: karakter → (geri itiş m, namlu kalkışı °, dönüş süresi sn). Her atış baştan başlar, birikmez.
const RECOIL := {
	"Runner": Vector3(0.02, 1.0, 0.06), "Visioner": Vector3(0.03, 1.5, 0.08), "Tank": Vector3(0.04, 2.0, 0.10),
	"Medic": Vector3(0.06, 4.0, 0.16), "Sniper": Vector3(0.12, 9.0, 0.35),
}
const RECOIL_LEAN := 0.4         # namlu kalkışının bu kadarı omza (spine_03) yayılır
const STOCK_PIVOT := Vector3(0.0, 0.02, 0.18)   # tüfek dipçikten (omuzdan) döner
## Şarjör sırasında tüfeğin duruşu: [ilerleme, geri m, yukarı m, namlu yukarı °, yana yatma ° (+ = sola)]
## Sesler %0 / %55 / %85'te (Player._play_reload_sounds) → takma ve kurma darbeleri aynı anlara oturur.
const RELOAD_RIFLE := {
	# Kısa ve çevik: hemen havaya kalkar, tek hamlede takılır
	"Runner": [[0.0, 0, 0, 0, 0], [0.12, 0.03, 0.03, 16, 22], [0.50, 0.03, 0.03, 18, 24], [0.55, 0.0, 0.06, 22, 20],
		[0.66, 0.02, 0.02, 8, 8], [0.85, 0.05, 0.02, 4, 0], [1.0, 0, 0, 0, 0]],
	"Visioner": [[0.0, 0, 0, 0, 0], [0.16, 0.01, -0.02, -6, 12], [0.50, 0.01, -0.02, -6, 12], [0.55, 0.0, 0.01, -3, 10],
		[0.66, 0.01, -0.01, -4, 6], [0.85, 0.04, 0.01, 3, 2], [1.0, 0, 0, 0, 0]],
	# Ağır: yavaşça öne çöker, takılınca sarsılır, sonunda omza oturur
	"Tank": [[0.0, 0, 0, 0, 0], [0.30, -0.02, -0.10, -20, 8], [0.51, -0.02, -0.11, -22, 10], [0.55, 0.0, -0.05, -15, 6],
		[0.62, -0.01, -0.09, -18, 6], [0.80, 0.0, -0.06, -10, 2], [0.85, 0.07, -0.03, -4, 0], [0.93, -0.01, -0.03, -4, 0], [1.0, 0, 0, 0, 0]],
	# Tok: az hareket, keskin iki darbe
	"Medic": [[0.0, 0, 0, 0, 0], [0.10, 0.01, -0.03, -8, 16], [0.50, 0.01, -0.04, -9, 17], [0.55, 0.0, 0.03, 2, 14],
		[0.62, 0.01, -0.02, -5, 12], [0.81, 0.01, -0.01, -3, 5], [0.85, 0.07, 0.01, 4, 2], [0.93, 0, 0, 0, 0], [1.0, 0, 0, 0, 0]],
	# Sürgü açılır → mermiler yukarıdan bastırılır → sürgü kapanır
	"Sniper": [[0.0, 0, 0, 0, 0], [0.10, 0.03, -0.05, 6, -10], [0.20, 0.0, -0.08, 2, 14], [0.46, 0.0, -0.08, 2, 14],
		[0.50, 0.0, -0.10, 0, 14], [0.54, 0.0, -0.08, 2, 14], [0.62, 0.0, -0.10, 0, 14], [0.68, 0.0, -0.08, 2, 12],
		[0.80, 0.03, -0.04, 6, -8], [0.86, -0.01, -0.03, 3, -8], [1.0, 0, 0, 0, 0]],
}
## Sol avucun tüfekteki hedefi, "Eject" noktasına göre: [ilerleme, ağırlık, x, y, z]. Ağırlık 0 → klip (kemer/yelek hareketi)
const LEFT_MAG := [[0.0, 0, -0.03, -0.13, -0.05], [0.08, 1, -0.03, -0.13, -0.05], [0.15, 1, -0.06, -0.27, -0.02],
	[0.24, 0, -0.06, -0.27, -0.02], [0.42, 0, -0.06, -0.28, -0.02], [0.50, 1, -0.05, -0.24, -0.03], [0.55, 1, -0.03, -0.13, -0.05],
	[0.62, 1, -0.03, -0.13, -0.05], [0.76, 1, -0.08, 0.02, -0.03], [0.80, 1, -0.07, 0.02, -0.03], [0.85, 1, -0.07, 0.02, 0.07],
	[0.95, 0, -0.07, 0.02, 0.0], [1.0, 0, 0, 0, 0]]
const LEFT_ROUNDS := [[0.0, 0, -0.03, 0.12, 0], [0.42, 0, -0.03, 0.14, 0], [0.47, 1, -0.03, 0.12, 0], [0.50, 1, -0.03, 0.05, 0],
	[0.55, 1, -0.03, 0.12, 0], [0.62, 1, -0.03, 0.05, 0], [0.67, 1, -0.03, 0.11, 0], [0.76, 0, -0.03, 0.10, -0.05], [1.0, 0, 0, 0, 0]]
## Sniper sürgüsü, sağ el: [zaman, el sürgüde 0..1, sürgü geride 0..1]. Şarjörde zaman = ilerleme.
const BOLT_RELOAD := [[0.0, 0, 0], [0.05, 1, 0], [0.11, 1, 1], [0.17, 0, 1], [0.74, 0, 1], [0.79, 1, 1], [0.86, 1, 0], [0.94, 0, 0], [1.0, 0, 0]]
## Atıştan sonra (sn, atış anından): sürgü tam gerideyken kovan düşer (Player.SNIPER_EJECT_DELAY 0.45)
const BOLT_SHOT := [[0.28, 0, 0], [0.38, 1, 0], [0.47, 1, 1], [0.54, 1, 1], [0.64, 1, 0], [0.78, 0, 0]]
const BOLT_SHOT_RIFLE := [[0.28, 0, 0, 0, 0], [0.40, 0.0, -0.02, 3, -8], [0.48, 0.03, -0.02, 6, -10], [0.64, -0.01, -0.02, 2, -8], [0.78, 0, 0, 0, 0]]
const BOLT_SHOT_END := 0.78
const BOLT_POINT := Vector3(0.05, 0.02, 0.05)   # "Eject"e göre sürgü kolu
const BOLT_TRAVEL := 0.10
const MOTION_CANCEL := 0.10      # bıçak / ölüm: hareket bu sürede söner
const HOLD_OUT := 0.14           # tek elden iki elle tutuşa dönüş (giriş anında: son tutuş zaten sürekli)
enum Motion { NONE, RELOAD, BOLT, TOSS }
## Duvar önünde silahı indirme: namlu (tepmesiz hali) duvara giriyorsa tüfek geri çekilir, yetmezse dipçikten aşağı eğilir.
## Yalnız görsel ve her peer kendi hesaplar; mermi yine ofsetsiz "BulletMuzzle"dan doğar.
const WALL_MARGIN := 0.10        # namlu ile duvar arasında kalan pay (dünya m)
const WALL_BACK_MAX := 0.12      # en fazla geri çekilme (iskelet m)
const WALL_PITCH_MAX := 75.0     # en fazla eğilme (°)
const WALL_IN_TIME := 0.10       # tam inişin süresi
const WALL_OUT_TIME := 0.18      # tam kalkışın süresi
const WALL_CHECK_GAP := 0.033    # ışın aralığı (sn)

## Player atar. null ise (menü, karakter seçimi, profil sahneleri) duvar kontrolü yapılmaz.
var wall_body: CollisionObject3D = null
var _wall_back := 0.0
var _wall_pitch := 0.0           # rad, + = aşağı
var _wall_back_to := 0.0
var _wall_pitch_to := 0.0
var _wall_wait := 0.0

## Ölü: tüfek sağ elde kalır (iki elle hizalama düşen kolların arasında savuruyordu). Player ölüm/respawn'da yazar.
var one_hand := false
## Çıkış terminalinde: tüfek ve bıçak gizli (Player._enter_terminal / _exit_terminal yazar)
var stowed := false
## UpperBodyLayer — takla/dash/ölümde (katman ağırlığı 0) prosedürel hareket de söner. Atanmazsa 1 sayılır.
var layer: Node = null
var _visual := false             # headless değil
var _motion: int = Motion.NONE
var _motion_t := 0.0
var _motion_dur := 0.0
var _motion_w := 0.0             # iptalde 1 → 0
var _motion_cancel := false
var _motion_rows: Array = []     # RELOAD_RIFLE / BOLT_SHOT_RIFLE satırları
var _motion_left: Array = []
var _motion_bolt: Array = []
var _recoil := Vector3.ZERO
var _recoil_t := 0.0
var _hold_w := 0.0               # 1 = tüfek tek elde (şarjörde sağ, bomba atarken sol)
var _hold_left := false
var _rel_to_left := Transform3D.IDENTITY
var _muzzle_base: Marker3D = null
var _muzzle_local := Vector3.ZERO
var _muzzle_moved := false
var _eject_local := Vector3(0.0, 0.06, -0.1)
var _spine3 := -1
var _arm_r := Vector2i(-1, -1)   # (üst kol, ön kol)
var _arm_l := Vector2i(-1, -1)
var _seg_i := 0                  # _seek'in bulduğu tablo aralığı
var _seg_f := 0.0


## Merminin doğduğu marker: tepme/şarjör ofseti OLMADAN namlu ağzı (tüfeğin çocuğu → görünürlüğü birlikte)
func bullet_muzzle() -> Node3D:
	if _muzzle_base == null and rifle != null:
		var tip := rifle.get_node_or_null("Muzzle") as Node3D
		if tip == null:
			return null
		_muzzle_local = tip.position
		_muzzle_base = Marker3D.new()
		_muzzle_base.name = "BulletMuzzle"
		_muzzle_base.position = _muzzle_local
		rifle.add_child(_muzzle_base)
	return _muzzle_base


## Atış (her peer)
func kick(character: String) -> void:
	if not _visual:
		return
	_recoil = RECOIL.get(character, RECOIL["Visioner"])
	_recoil_t = 0.0


## Sniper: her atıştan sonra sürgü çek-it
func start_bolt() -> void:
	if _motion == Motion.RELOAD and not _motion_cancel:
		return
	_start_motion(Motion.BOLT, BOLT_SHOT_END, BOLT_SHOT_RIFLE, [], BOLT_SHOT)


func start_reload(character: String, duration: float) -> void:
	var sniper := character == "Sniper"
	_start_motion(Motion.RELOAD, duration, RELOAD_RIFLE.get(character, RELOAD_RIFLE["Visioner"]),
			LEFT_ROUNDS if sniper else LEFT_MAG, BOLT_RELOAD if sniper else [])


## Bomba atarken tüfek sol elde kalır (sağ elle savrulmaz)
func start_toss(duration: float) -> void:
	_start_motion(Motion.TOSS, duration, [], [], [])


## Bıçak / ölüm / takla: süren hareketi yumuşakça bırak
func cancel_motion() -> void:
	_motion_cancel = true
	_recoil = Vector3.ZERO


func _start_motion(kind: int, duration: float, rows: Array, left: Array, bolt: Array) -> void:
	if not _visual:
		return
	_motion = kind
	_motion_t = 0.0
	_motion_dur = maxf(duration, 0.05)
	_motion_w = 1.0
	_motion_cancel = false
	_motion_rows = rows
	_motion_left = left
	_motion_bolt = bolt


func _advance_motion(delta: float) -> void:
	if _motion == Motion.NONE:
		return
	if _motion_cancel:
		_motion_w = move_toward(_motion_w, 0.0, delta / MOTION_CANCEL)
	else:
		_motion_t += delta
	if _motion_w <= 0.0 or _motion_t >= _motion_dur:
		_motion = Motion.NONE


## Tablo araması (satır[0] = zaman/ilerleme) → _col ile sütun okunur; kare başına tahsis yok
func _seek(rows: Array, x: float) -> void:
	_seg_i = 0
	while _seg_i < rows.size() - 2 and x > float(rows[_seg_i + 1][0]):
		_seg_i += 1
	var a := float(rows[_seg_i][0])
	var b := float(rows[_seg_i + 1][0])
	_seg_f = smoothstep(0.0, 1.0, clampf((x - a) / maxf(b - a, 0.0001), 0.0, 1.0))


func _col(rows: Array, c: int) -> float:
	return lerpf(float(rows[_seg_i][c]), float(rows[_seg_i + 1][c]), _seg_f)


func _ready() -> void:
	_visual = DisplayServer.get_name() != "headless"
	bullet_muzzle()
	var ej := rifle.get_node_or_null("Eject") as Node3D if rifle != null else null
	if ej != null:
		_eject_local = Vector3(0.0, ej.position.y, ej.position.z)
	var sk := get_skeleton()
	if sk:
		_spine3 = sk.find_bone("spine_03")
		_arm_r = Vector2i(sk.find_bone("upperarm_r"), sk.find_bone("lowerarm_r"))
		_arm_l = Vector2i(sk.find_bone("upperarm_l"), sk.find_bone("lowerarm_l"))
		_grip = sk.find_bone(GRIP_BONE)
		_support = sk.find_bone(SUPPORT_BONE)
		_mid1_r = sk.find_bone("middle_01_r")
		_mid2_r = sk.find_bone("middle_02_r")
		_mid1_l = sk.find_bone("middle_01_l")
		_mid2_l = sk.find_bone("middle_02_l")
		_middle = _mid1_r
		_thumb = sk.find_bone("thumb_02_r")


## Avuç içi merkezi: bilek (hand_*) yerine orta parmak köklerine kaydırarak tüfeği gerçek kavrama noktasına oturtur.
func _palm_center(sk: Skeleton3D, hand_id: int, mid1_id: int, mid2_id: int) -> Vector3:
	var h := sk.get_bone_global_pose(hand_id).origin
	if mid1_id < 0:
		return h
	var palm := h.lerp(sk.get_bone_global_pose(mid1_id).origin, 0.55)
	if mid2_id >= 0:
		palm = palm.lerp(sk.get_bone_global_pose(mid2_id).origin, 0.35)
	return palm


## Sadece bıçak modu: tüfek hep gizli, bıçak hep sağ elde; aim_error 0 (nişan düzeltmesi yok)
var knife_only := false
## Hazır duruş bıçak ince ayarı (Remote sahne ağacında HandRifle düğümünden canlı ayarlanabilir)
@export var knife_offset := Vector3(0.028, 0.0, 0.0)
@export var knife_rot_deg := Vector3(0.0, 30.0, 0.0)


func show_knife(duration: float) -> void:
	_knife_time = duration


func _process_modification_with_delta(delta: float) -> void:
	var sk := get_skeleton()
	if sk == null or rifle == null or _grip < 0 or _support < 0:
		return
	_advance_motion(delta)
	if stowed:
		aim_error = 0.0
		aim_valid = false
		rifle.visible = false
		if knife:
			knife.visible = false
		return
	rifle.visible = true   # stowed bitince (aşağıdaki bıçak dalları gerekirse yine gizler)
	if knife_only and knife:
		_knife_time = maxf(_knife_time - delta, 0.0)
		aim_error = 0.0
		aim_valid = false
		rifle.visible = false
		var on := _middle >= 0 and _thumb >= 0
		knife.visible = on
		if on:
			_place_knife(sk, _knife_time > 0.0)
		return
	if knife:
		_knife_time = maxf(_knife_time - delta, 0.0)
		var knife_on := _knife_time > 0.0 and _middle >= 0 and _thumb >= 0
		knife.visible = knife_on
		rifle.visible = not knife_on
		if knife_on:
			_place_knife(sk, true)
			aim_valid = false
			return
	var hand := sk.get_bone_global_pose(_grip)
	var grip_pos := _palm_center(sk, _grip, _mid1_r, _mid2_r)
	var support_pos := _palm_center(sk, _support, _mid1_l, _mid2_l)
	var to_support := support_pos - grip_pos
	var d := to_support.length()
	var xf: Transform3D
	aim_valid = false
	var hold := _visual and _has_rel and (one_hand or (not _motion_cancel and (_motion == Motion.RELOAD or _motion == Motion.TOSS)))
	if hold:
		_hold_left = _motion == Motion.TOSS and not one_hand
		_hold_w = 1.0
	else:
		_hold_w = move_toward(_hold_w, 0.0, delta / HOLD_OUT)
	if _hold_w >= 1.0:
		xf = _one_hand_grip(sk, hand)
	elif d > VALID_HAND_DIST.x and d < VALID_HAND_DIST.y:
		# Kabza (0, 0, 0) sağ avuçta, el kundağı (0, fg_y, -d*cos_a) tam sol avuç içinde olacak şekilde kapalı form hizalama
		var dir := to_support / d
		var up_hint := Vector3.UP if absf(dir.dot(Vector3.UP)) <= 0.95 else Vector3.FORWARD
		var x_axis := dir.cross(up_hint).normalized()
		var chord_up := x_axis.cross(dir)
		var fg_y: float = float(rifle.get_meta("foregrip_y", 0.06))
		var sin_a := clampf(fg_y / d, -0.75, 0.75)
		var cos_a := sqrt(maxf(1.0 - sin_a * sin_a, 0.0))
		var fwd := dir * cos_a - chord_up * sin_a
		var y_axis := dir * sin_a + chord_up * cos_a
		xf = Transform3D(Basis(x_axis, y_axis, -fwd), grip_pos)
		if _hold_w > 0.0:
			xf = xf.interpolate_with(_one_hand_grip(sk, hand), smoothstep(0.0, 1.0, _hold_w))
		else:
			_rel_to_hand = hand.affine_inverse() * xf
			_rel_to_left = sk.get_bone_global_pose(_support).affine_inverse() * xf
			_has_rel = true
		if aim_node and _hold_w <= 0.0:
			var rifle_fwd := sk.global_transform.basis * fwd
			var aim_fwd := -aim_node.global_transform.basis.z
			var a := Vector2(aim_fwd.x, aim_fwd.z)
			var r := Vector2(rifle_fwd.x, rifle_fwd.z)
			if a.length() > 0.01 and r.length() > 0.01:
				# Dünya +Y etrafında aim → rifle işaretli açı (yukarıdan bakış, sağ el kuralı)
				aim_error = atan2(a.x * r.y - a.y * r.x, a.dot(r)) * -1.0
				aim_valid = true
	elif _has_rel:
		xf = hand * _rel_to_hand
	else:
		return
	_update_wall(sk, xf, delta)
	# rifle iskeletin çocuğu → iskelet uzayı = rifle'ın yerel uzayı
	if _visual and (_wall_back > 0.0 or _wall_pitch > 0.0 or _recoil_t < _recoil.z or (_motion != Motion.NONE and not _motion_rows.is_empty())):
		_apply_offsets(sk, xf, hand, delta)
	else:
		rifle.transform = xf
		if _muzzle_moved:
			_muzzle_moved = false
			_muzzle_base.position = _muzzle_local


func _one_hand_grip(sk: Skeleton3D, hand: Transform3D) -> Transform3D:
	return sk.get_bone_global_pose(_support) * _rel_to_left if _hold_left else hand * _rel_to_hand


## xf = ofsetsiz tüfek → ölçüm kendi sonucundan etkilenmez, duvar dibinde titremez
func _update_wall(sk: Skeleton3D, xf: Transform3D, delta: float) -> void:
	if not _visual or wall_body == null:
		return
	if one_hand or _motion == Motion.TOSS or not rifle.is_visible_in_tree():
		_wall_back_to = 0.0
		_wall_pitch_to = 0.0
	else:
		_wall_wait -= delta
		if _wall_wait <= 0.0:
			_wall_wait = WALL_CHECK_GAP
			_measure_wall(sk.global_transform * xf)
	var pitch_max := deg_to_rad(WALL_PITCH_MAX)
	_wall_back = move_toward(_wall_back, _wall_back_to,
			WALL_BACK_MAX * delta / (WALL_IN_TIME if _wall_back_to > _wall_back else WALL_OUT_TIME))
	_wall_pitch = move_toward(_wall_pitch, _wall_pitch_to,
			pitch_max * delta / (WALL_IN_TIME if _wall_pitch_to > _wall_pitch else WALL_OUT_TIME))


## Gövdeden namluya ışın → duvara sığmak için gereken geri çekilme ve eğim. g: tüfeğin dünya dönüşümü (ofsetsiz)
func _measure_wall(g: Transform3D) -> void:
	_wall_back_to = 0.0
	_wall_pitch_to = 0.0
	var tip := g * _muzzle_local
	var from := Vector3(wall_body.global_position.x, tip.y, wall_body.global_position.z)
	var out := tip - from
	if out.length_squared() < 0.0001:
		return
	var q := PhysicsRayQueryParameters3D.create(from, tip + out.normalized() * WALL_MARGIN, 1)
	q.exclude = [wall_body.get_rid()]
	var hit := wall_body.get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty() or hit["collider"] is CharacterBody3D:
		return
	var n: Vector3 = hit["normal"]
	if absf(n.y) > 0.6:
		return   # zemin / rampa
	n = Vector3(n.x, 0.0, n.z).normalized()
	if n.dot(from - (hit["position"] as Vector3)) < 0.0:
		n = -n   # çift yüzlü trimesh
	var stock := g * STOCK_PIVOT
	var reach := (stock - tip).dot(n)                                        # dipçikten namluya, duvara doğru
	var room := (stock - (hit["position"] as Vector3)).dot(n) - WALL_MARGIN   # dipçikten duvara kalan yer
	if reach <= room:
		return
	var back_gain := g.basis.z.dot(n)   # 1 birim geri çekilmenin duvardan uzaklaştırdığı mesafe (ölçek dahil)
	if back_gain > 0.05:
		_wall_back_to = minf((reach - room) / back_gain, WALL_BACK_MAX)
		room += _wall_back_to * back_gain
	if reach > room:
		_wall_pitch_to = minf(acos(clampf(room / maxf(reach, 0.01), 0.0, 1.0)), deg_to_rad(WALL_PITCH_MAX))


## Tepme + şarjör/sürgü duruşu: tüfeği xf'ten oynatır, kolları IK ile peşinden götürür
func _apply_offsets(sk: Skeleton3D, xf: Transform3D, hand: Transform3D, delta: float) -> void:
	var back := 0.0
	var up := 0.0
	var pitch := 0.0
	var roll := 0.0
	var w := _motion_w * (float(layer.get("layer_weight")) if layer != null else 1.0)
	var x := _motion_t / _motion_dur if _motion == Motion.RELOAD else _motion_t
	var moving := _motion != Motion.NONE and not _motion_rows.is_empty()
	if moving:
		_seek(_motion_rows, x)
		back = _col(_motion_rows, 1) * w
		up = _col(_motion_rows, 2) * w
		pitch = deg_to_rad(_col(_motion_rows, 3)) * w
		roll = deg_to_rad(_col(_motion_rows, 4)) * w
	var lw_wall := float(layer.get("layer_weight")) if layer != null else 1.0   # takla/dash'te klip serbest
	back += _wall_back * lw_wall
	pitch -= _wall_pitch * lw_wall
	var kick_pitch := 0.0
	if _recoil_t < _recoil.z:
		var k := 1.0 - _recoil_t / _recoil.z
		k *= k
		back += _recoil.x * k
		kick_pitch = deg_to_rad(_recoil.y) * k
		pitch += kick_pitch
		_recoil_t += delta
	var b := Basis(Vector3.RIGHT, pitch) * Basis(Vector3.BACK, roll)
	var off := Transform3D(b, STOCK_PIVOT - b * STOCK_PIVOT + Vector3(0.0, up, back))
	var moved := xf * off
	rifle.transform = moved
	if _muzzle_base != null:
		_muzzle_base.position = off.affine_inverse() * _muzzle_local
		_muzzle_moved = true
	# El hedefleri: tüfekle birlikte katı hareket
	var follow := moved * xf.affine_inverse()
	var left := sk.get_bone_global_pose(_support)
	var target_r := follow * hand
	var target_l := follow * left
	if moving and not _motion_left.is_empty():
		_seek(_motion_left, x)
		var lw := _col(_motion_left, 1) * w
		if lw > 0.0:
			var p := moved * (_eject_local + Vector3(_col(_motion_left, 2), _col(_motion_left, 3), _col(_motion_left, 4)))
			p += left.origin - _palm_center(sk, _support, _mid1_l, _mid2_l)
			target_l.origin = target_l.origin.lerp(p, lw)
	if moving and not _motion_bolt.is_empty():
		_seek(_motion_bolt, x)
		var rw := _col(_motion_bolt, 1) * w
		if rw > 0.0:
			var p := moved * (_eject_local + BOLT_POINT + Vector3(0.0, 0.0, _col(_motion_bolt, 2) * BOLT_TRAVEL))
			p += hand.origin - _palm_center(sk, _grip, _mid1_r, _mid2_r)
			target_r.origin = target_r.origin.lerp(p, rw)
	# Omuz payı: üst gövde atışla hafif geriye yaslanır (eller zaten hedefe kilitli)
	if kick_pitch > 0.001 and _spine3 >= 0:
		var g := sk.get_bone_global_pose(_spine3)
		_set_global_rotation(sk, _spine3, Basis(xf.basis.x.normalized(), kick_pitch * RECOIL_LEAN) * g.basis)
	_reach(sk, _arm_r, _grip, target_r)
	_reach(sk, _arm_l, _support, target_l)


## İki kemikli IK: bilek hedefe, dirsek mevcut düzleminde kalır
func _reach(sk: Skeleton3D, arm: Vector2i, hand_bone: int, target: Transform3D) -> void:
	if arm.x < 0 or arm.y < 0:
		return
	var up_pose := sk.get_bone_global_pose(arm.x)
	var lo_pose := sk.get_bone_global_pose(arm.y)
	var a := up_pose.origin
	var ab := lo_pose.origin - a
	var bc := sk.get_bone_global_pose(hand_bone).origin - lo_pose.origin
	var l1 := ab.length()
	var l2 := bc.length()
	var to := target.origin - a
	var old_dir := ab + bc
	if l1 < 0.01 or l2 < 0.01 or to.length_squared() < 0.0001 or old_dir.length_squared() < 0.0001:
		return
	var dist := clampf(to.length(), absf(l1 - l2) + 0.01, l1 + l2 - 0.002)
	var dir := to.normalized()
	var pole := Quaternion(old_dir.normalized(), dir) * ab
	pole -= dir * pole.dot(dir)
	if pole.length_squared() < 0.000001:
		pole = Vector3.DOWN - dir * Vector3.DOWN.dot(dir)
	var c := clampf((l1 * l1 + dist * dist - l2 * l2) / (2.0 * l1 * dist), -1.0, 1.0)
	var new_ab := (dir * c + pole.normalized() * sqrt(maxf(1.0 - c * c, 0.0))) * l1
	var r1 := Basis(Quaternion(ab / l1, new_ab / l1))
	_set_global_rotation(sk, arm.x, r1 * up_pose.basis)
	var new_bc := dir * dist - new_ab
	_set_global_rotation(sk, arm.y, Basis(Quaternion((r1 * bc).normalized(), new_bc.normalized())) * r1 * lo_pose.basis)
	_set_global_rotation(sk, hand_bone, target.basis)


func _set_global_rotation(sk: Skeleton3D, bone: int, b: Basis) -> void:
	var parent := sk.get_bone_global_pose(sk.get_bone_parent(bone)).basis
	sk.set_bone_pose_rotation(bone, (parent.inverse() * b).get_rotation_quaternion())


## Bıçak sap ortası avuç içinde (_palm_center).
## - stabbing=true (bıçaklama anı): başparmak yönünde ileri saplama.
## - stabbing=false (hazır duruş / yürüyüş / karakter seçimi): tüm özel karakterlerin el kemik rest
##   açıları farklı olduğundan, iskelet uzayında ileri (+Z) + hafif aşağı (-Y) + kalçadan hafif dışa (-X)
##   sabit taktik tutuş kullanılır; kol kalkınca (takla/hareket) el yönüyle harmanlanır.
func _place_knife(sk: Skeleton3D, stabbing: bool = false) -> void:
	var hand := sk.get_bone_global_pose(_grip).origin
	var fingers := sk.get_bone_global_pose(_middle).origin - hand
	var thumb := sk.get_bone_global_pose(_thumb).origin - hand
	if fingers.length() < 0.001:
		return
	var f := fingers.normalized()
	var palm := _palm_center(sk, _grip, _mid1_r, _mid2_r)
	if stabbing:
		var blade := thumb - f * thumb.dot(f)
		if blade.length() < 0.001:
			return
		knife.transform = Transform3D(Basis.looking_at(blade.normalized(), f), palm)
		return
	# İskelet uzayında karakter +Z'ye bakar, sağ el -X tarafındadır → ileri + hafif aşağı + hafif dışa
	var ready_dir := Vector3(-0.06, -0.42, 0.90).normalized()
	# Kol doğal sarktığında (f.y < 0) ready_dir tam geçerli; taklada kol yukarı kalkınca f ile karışır
	var upright := clampf(-f.y * 1.6, 0.0, 1.0)
	var blade_dir := f.lerp(ready_dir, upright).normalized()
	var up_dir := Vector3.UP if absf(blade_dir.y) < 0.95 else Vector3.FORWARD
	var rot_extra := Basis.from_euler(Vector3(
		deg_to_rad(knife_rot_deg.x),
		deg_to_rad(knife_rot_deg.y),
		deg_to_rad(knife_rot_deg.z)
	))
	knife.transform = Transform3D(Basis.looking_at(blade_dir, up_dir) * rot_extra, palm + knife_offset)


## ── Gerçek silah modelleri (kullanıcının Tripo modelleri, 2026-11-14) ──
## Tripo GLB'leri EXT_meshopt_compression + KHR_mesh_quantization ile geliyordu (Godot açamıyor) → scratchpad Python çözücüyle
## düz GLB'ye çevrildi: asset model/silahlar/*.glb (orijinaller silahlar/kaynak/, .gdignore). M4A1 FBX doğrudan içe aktarılıyor.
## Modeller 1 m'ye normalize ve kendi içlerinde eğik/dönük → her biri için MODEL uzayında ölçülen:
##   fwd   = namlu yönü (dipçikten namluya; köşe verisinden ölçüldü), grip = sağ elin tuttuğu kabza noktası,
##   tip   = namlu ağzı (mermi buradan), tb = uç–dip boyu (model birimi), length = oyundaki gerçek boy (m, iskelet uzayı).
## Dönüşüm: tüfek uzayı = ölçek × looking_at(fwd)⁻¹ × (p − grip) → -Z namlu, +Y üst, orijin kabza (prosedürel tüfekle aynı sözleşme).
## Dokular içe aktarmada 1024'e sınırlı (4K geliyordu). Tripo GLB'lerde ORM: G=pürüzlülük, B=metal (glTF ile aynı) → importer bağlar.
const WEAPON_MODELS := {
	"Medic": {"path": "res://asset model/silahlar/medic_silah.glb", "fwd": Vector3(0, 0.007, 1),
		"grip": Vector3(0, -0.046, -0.225), "tip": Vector3(0.001, 0.097, 0.491), "tb": 0.986, "length": 0.88,
		"eject_fwd": 0.10, "foregrip_y": 0.090, "grip_shift": Vector3(0.0, -0.015, -0.045)},
	"Runner": {"path": "res://asset model/silahlar/mp5.glb", "fwd": Vector3(0, 0.259, 0.966),
		"grip": Vector3(0, -0.126, -0.172), "tip": Vector3(0.002, 0.191, 0.493), "tb": 1.022, "length": 0.78,
		"eject_fwd": 0.09, "foregrip_y": 0.072, "grip_shift": Vector3(0.0, -0.010, -0.025)},
	"Sniper": {"path": "res://asset model/silahlar/sniper_tufek.glb", "fwd": Vector3(-0.331, 0.666, 0.965),
		"up": Vector3(-0.112, 0.799, -0.590),
		"grip": Vector3(0.061, -0.184, -0.218), "tip": Vector3(-0.179, 0.380, 0.483), "tb": 1.218, "length": 1.00,
		"eject_fwd": 0.12, "foregrip_y": 0.055, "grip_shift": Vector3(0.019, 0.030, -0.015)},
	"Tank": {"path": "res://asset model/silahlar/tank_tufek.glb", "fwd": Vector3(0, 0, 1),
		"grip": Vector3(0, 0.0, -0.179), "tip": Vector3(-0.001, 0.073, 0.494), "tb": 0.989, "length": 1.00,
		"eject_fwd": 0.10, "foregrip_y": 0.050, "grip_shift": Vector3(0.0, -0.010, -0.020)},
	"Visioner": {"path": "res://asset model/karakterler/Visioner/m4a1.fbx", "fwd": Vector3(0, 0.005, 1),
		"grip": Vector3(0, -0.028, -0.149), "tip": Vector3(0, 0.077, 0.493), "tb": 0.987, "length": 0.84,
		"eject_fwd": 0.10, "foregrip_y": 0.068, "grip_shift": Vector3(0.0, -0.015, -0.030),
		# FBX importer pürüzlülük/metal dokularını bağlamadı
		"rough_tex": "res://asset model/karakterler/Visioner/m4a1_2.png", "metal_tex": "res://asset model/karakterler/Visioner/m4a1_3.png"},
}
## Bıçak: grip = sap ortası, tip = ağız ucu; bıçak uzayı -Z = ağız (prosedürel bıçakla aynı sözleşme, _place_knife yerleştirir)
const KNIFE_MODEL := {"path": "res://asset model/silahlar/bicak.glb", "fwd": Vector3(0, 0.812, 0.984),
	"grip": Vector3(0, -0.251, -0.350), "tip": Vector3(0, 0.444, 0.492), "tb": 1.276, "length": 0.30}
static var _model_cache := {}   # yol → PackedScene (20 oyuncu aynı sahneyi paylaşır)


## Model + "Muzzle" marker; dosya yoksa null (çağıran prosedürele düşer)
static func _build_from_model(spec: Dictionary, node_name: String) -> Node3D:
	var path: String = spec["path"]
	if not _model_cache.has(path):
		_model_cache[path] = load(path) if ResourceLoader.exists(path) else null
	var packed := _model_cache[path] as PackedScene
	if packed == null:
		return null
	var root := Node3D.new()
	root.name = node_name
	var model: Node3D = packed.instantiate()
	var s: float = float(spec["length"]) / float(spec["tb"])
	var up_vec: Vector3 = (spec.get("up", Vector3.UP) as Vector3).normalized()
	var b := Basis.looking_at((spec["fwd"] as Vector3).normalized(), up_vec).inverse().scaled(Vector3.ONE * s)
	var shift: Vector3 = spec.get("grip_shift", Vector3.ZERO)
	model.transform = Transform3D(b, -(b * (spec["grip"] as Vector3)) + shift)
	root.add_child(model)
	if spec.has("rough_tex"):
		_bind_extra_textures(model, spec)
	var tip := Marker3D.new()
	tip.name = "Muzzle"
	tip.position = b * ((spec["tip"] as Vector3) - (spec["grip"] as Vector3)) + shift
	root.add_child(tip)
	root.set_meta("foregrip_y", float(spec.get("foregrip_y", clampf(tip.position.y * 0.65, 0.03, 0.09))))
	if spec.has("eject_fwd"):
		root.add_child(_make_eject_marker(tip.position, float(spec["eject_fwd"])))
	return root


## Kovan atma deliği ("Eject", Muzzle'ın kardeşi; ShellCasing.eject kullanır). Tüfek uzayında: kabzanın
## eject_fwd m önünde, namlu ekseni yüksekliğinin ~%85'inde, gövdenin sağ yüzünde. Bazis birim:
## -Z = tüfek ileri, +X = atma yönü (tüfeğin sağı), +Y = üst.
static func _make_eject_marker(muzzle_pos: Vector3, fwd_dist: float) -> Marker3D:
	var m := Marker3D.new()
	m.name = "Eject"
	m.position = Vector3(0.03, muzzle_pos.y * 0.85, -fwd_dist)
	return m


static var _extra_mat_cache := {}
static func _bind_extra_textures(model: Node, spec: Dictionary) -> void:
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		for i in mi.mesh.get_surface_count():
			var src := mi.mesh.surface_get_material(i) as StandardMaterial3D
			if src == null:
				continue
			if not _extra_mat_cache.has(src):
				var m := src.duplicate() as StandardMaterial3D
				m.roughness_texture = load(spec["rough_tex"])
				m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
				m.roughness = 1.0
				m.metallic_texture = load(spec["metal_tex"])
				m.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
				m.metallic = 1.0
				_extra_mat_cache[src] = m
			mi.set_surface_override_material(i, _extra_mat_cache[src])


## Karakterin silahı (Player + MenuBackground3D). Tablo/dosya yoksa prosedürel tüfek.
static func build_weapon_mesh(character: String) -> Node3D:
	if WEAPON_MODELS.has(character):
		var w := _build_from_model(WEAPON_MODELS[character], "HandRifle")
		if w != null:
			return w
	return build_rifle_mesh()


## Bıçak modeli (gizli başlar); dosya yoksa prosedürel
static func build_knife_model() -> Node3D:
	var k := _build_from_model(KNIFE_MODEL, "HandKnife")
	if k == null:
		return build_knife_mesh()
	k.visible = false
	return k


## Prosedürel bıçak: -Z = ağız, orijin = sap ortası
static func build_knife_mesh() -> Node3D:
	var knife := Node3D.new()
	knife.name = "HandKnife"
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(0.72, 0.74, 0.78)
	steel.metallic = 0.95
	steel.roughness = 0.2
	var grip := StandardMaterial3D.new()
	grip.albedo_color = Color(0.08, 0.08, 0.08)
	grip.roughness = 0.85
	# [boyut, konum, malzeme] — sap, siper, ağız
	var parts := [
		[Vector3(0.028, 0.034, 0.11), Vector3(0, 0, 0.0), grip],
		[Vector3(0.05, 0.012, 0.012), Vector3(0, 0, -0.06), steel],
		[Vector3(0.006, 0.03, 0.17), Vector3(0, 0.002, -0.15), steel],
	]
	for p: Array in parts:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = p[0]
		mi.mesh = bm
		mi.position = p[1]
		mi.material_override = p[2]
		knife.add_child(mi)
	knife.visible = false
	return knife


## Basit prosedürel tüfek (Weapon sahnesinde görsel yok). -Z = namlu; orijin = kabza (sağ el).
## Player ve menü arka planı (MenuBackground3D) kullanır.
static func build_rifle_mesh() -> Node3D:
	var rifle := Node3D.new()
	rifle.name = "HandRifle"
	var metal := StandardMaterial3D.new()
	metal.albedo_color = Color(0.09, 0.09, 0.1)
	metal.metallic = 0.7
	metal.roughness = 0.45
	var polymer := StandardMaterial3D.new()
	polymer.albedo_color = Color(0.16, 0.15, 0.13)
	polymer.roughness = 0.8
	# [boyut, konum, malzeme] — gövde, el kundağı, dipçik, şarjör, kabza
	var parts := [
		[Vector3(0.06, 0.09, 0.36), Vector3(0, 0.03, -0.12), metal],
		[Vector3(0.055, 0.07, 0.26), Vector3(0, 0.025, -0.42), polymer],
		[Vector3(0.05, 0.1, 0.24), Vector3(0, 0.0, 0.17), polymer],
		[Vector3(0.035, 0.14, 0.06), Vector3(0, -0.07, -0.16), metal],
		[Vector3(0.035, 0.1, 0.045), Vector3(0, -0.04, 0.0), polymer],
	]
	for p: Array in parts:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = p[0]
		mi.mesh = bm
		mi.position = p[1]
		mi.material_override = p[2]
		rifle.add_child(mi)
	var barrel := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.012
	cm.bottom_radius = 0.012
	cm.height = 0.26
	barrel.mesh = cm
	barrel.rotation.x = PI / 2.0
	barrel.position = Vector3(0, 0.035, -0.66)
	barrel.material_override = metal
	rifle.add_child(barrel)
	# Namlu ağzı (namlu ucu z = -0.66 - 0.13) — Weapon mermiyi buradan doğurur (Weapon.visual_muzzle)
	var tip := Marker3D.new()
	tip.name = "Muzzle"
	tip.position = Vector3(0, 0.035, -0.8)
	rifle.add_child(tip)
	# Kovan atma deliği: gövde kutusunun sağ yüzü (x 0.03), kabzanın biraz önü
	var ej := Marker3D.new()
	ej.name = "Eject"
	ej.position = Vector3(0.035, 0.05, -0.1)
	rifle.add_child(ej)
	return rifle
