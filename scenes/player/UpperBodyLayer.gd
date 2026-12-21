## UpperBodyLayer.gd — üst gövde animasyon katmanı (SkeletonModifier3D, Skeleton3D'nin çocuğu).
## AnimationPlayer bacakları (Idle/Walk/Run/CrouchWalk) oynatır; bu katman spine_01 ve altındaki tüm kemiklere
## (kollar, boyun, baş, parmaklar) tüfek pozlarını uygular:
##   taban  : AimIdle (sürekli, tüfek nişanda)
##   aksiyon: Reload / Toss / HitReact (bir kez) ve FireStand / FireWalk (ateş ederken döngü, "hold")
## Animasyonlar Animation kaynağından doğrudan örneklenir (rotation_track_interpolate) — ikinci AnimationPlayer yok.
## Omurga kemikleri kısmi ağırlıkla karışır (koşunun gövde salınımı kaybolmasın). Sıra: bu → SpineTwistModifier → HandRifle.

extends SkeletonModifier3D

const ROOT_BONE := "spine_01"
## Kemik → bu katmanın ağırlığı (listede olmayanlar 1.0)
const BONE_WEIGHT := {"spine_01": 0.45, "spine_02": 0.65, "spine_03": 0.85}
const FADE_IN := 0.08
const FADE_OUT := 0.16

## 0..1 — ölüyken 0 (tam gövde Dying oynar)
var layer_weight := 1.0
var _layer_target := 1.0

var _base: Animation = null
var _base_t := 0.0

var _action: Animation = null
var _action_t := 0.0         # geçen süre (sn); klip zamanı → _clip_time
var _action_dur := 0.0       # bir kez oynayan aksiyonun süresi
var _action_keys: Array = [] # Vector2(ilerleme 0..1, klip zamanı) — boş = klibin tamamı doğrusal
var _action_fade_in := FADE_IN
var _action_w := 0.0
var _action_strength := 1.0  # aksiyonun en yüksek ağırlığı (HitReact kısmi)
var _action_loop := false
var _hold_until := 0.0       # loop aksiyonlar (ateş) bu zamana kadar sürer
## Kesilen aksiyonun son pozu: yenisi girerken söner (kollar bir karede sıçramasın)
var _prev: Animation = null
var _prev_t := 0.0
var _prev_w := 0.0

var _bones: Array[int] = []
var _weights: Array[float] = []
var _track_cache: Dictionary = {}  # Animation → {bone_idx: track_idx}


func _ready() -> void:
	var sk := get_skeleton()
	if sk == null:
		return
	var root := sk.find_bone(ROOT_BONE)
	if root < 0:
		return
	var stack: Array[int] = [root]
	while not stack.is_empty():
		var b: int = stack.pop_back()
		_bones.append(b)
		_weights.append(float(BONE_WEIGHT.get(sk.get_bone_name(b), 1.0)))
		for c in sk.get_bone_children(b):
			stack.append(c)


func set_base(anim: Animation) -> void:
	_base = anim


func set_enabled_smooth(on: bool) -> void:
	_layer_target = 1.0 if on else 0.0


## Bir kez oynayan aksiyon. keys verilirse klibin yalnız o bölümleri, o tempoyla oynar:
## Vector2(ilerleme 0..1, klip zamanı sn), ilerlemeye göre sıralı (Player.RELOAD_CLIP_KEYS / TOSS_CLIP_KEYS).
func play_once(anim: Animation, duration: float = -1.0, strength: float = 1.0, keys: Array = [], fade_in: float = FADE_IN) -> void:
	if anim == null:
		return
	_keep_previous()
	_action = anim
	_action_t = 0.0
	_action_dur = duration if duration > 0.0 else anim.length
	_action_keys = keys
	_action_fade_in = fade_in
	_action_loop = false
	_action_strength = strength
	_hold_until = 0.0


## Süren aksiyonu yumuşakça bitirir (ölüm / respawn)
func cancel_action() -> void:
	_hold_until = 0.0
	if _action != null and not _action_loop:
		_action_t = maxf(_action_t, _action_dur)


func _keep_previous() -> void:
	if _action == null or _action_w <= 0.05:
		return
	_prev = _action
	_prev_t = _clip_time()
	_prev_w = _action_w
	_action_w = 0.0


## Süren aksiyonun klip zamanı
func _clip_time() -> float:
	if _action_loop:
		return fposmod(_action_t, maxf(_action.length, 0.01))
	var p := clampf(_action_t / maxf(_action_dur, 0.01), 0.0, 1.0)
	if _action_keys.is_empty():
		return p * _action.length
	for i in range(1, _action_keys.size()):
		var k: Vector2 = _action_keys[i]
		if p <= k.x:
			var j: Vector2 = _action_keys[i - 1]
			return lerpf(j.y, k.y, (p - j.x) / maxf(k.x - j.x, 0.0001))
	return (_action_keys[-1] as Vector2).y


## Döngülü aksiyon (ateş): her çağrı süreyi uzatır; zaten oynuyorsa baştan başlamaz
func hold(anim: Animation, seconds: float) -> void:
	if anim == null:
		return
	# Bir kez oynayan güçlü aksiyon (reload/toss) sürüyorsa ateş onu kesmez
	if is_busy():
		return
	if _action != anim or not _action_loop:
		_keep_previous()
		_action = anim
		_action_t = 0.0
	_action_fade_in = FADE_IN
	_action_loop = true
	_action_strength = 1.0
	_hold_until = Time.get_ticks_msec() / 1000.0 + seconds


func is_busy() -> bool:
	return _action != null and not _action_loop and _action_t < _action_dur


func _process_modification_with_delta(delta: float) -> void:
	var sk := get_skeleton()
	if sk == null or _bones.is_empty() or _base == null:
		return
	layer_weight = move_toward(layer_weight, _layer_target, delta / 0.2)
	_base_t = fposmod(_base_t + delta, maxf(_base.length, 0.01))

	# Aksiyon zamanı + ağırlık
	var now := Time.get_ticks_msec() / 1000.0
	var action_active := false
	if _action != null:
		_action_t += delta
		if _action_loop:
			action_active = now < _hold_until
		else:
			action_active = _action_t < _action_dur - FADE_OUT
	var target_w := _action_strength if action_active else 0.0
	_action_w = move_toward(_action_w, target_w, delta / (_action_fade_in if target_w > _action_w else FADE_OUT))
	if _action_w <= 0.0 and not action_active:
		_action = null
	if _prev != null:
		_prev_w = move_toward(_prev_w, 0.0, delta / FADE_OUT)
		if _prev_w <= 0.0:
			_prev = null

	if layer_weight <= 0.001:
		return
	var base_tracks: PackedInt32Array = _tracks(_base)
	var has_act := _action != null and _action_w > 0.0
	var act_tracks: PackedInt32Array = _tracks(_action) if has_act else PackedInt32Array()
	var act_t := _clip_time() if has_act else 0.0
	var prev_tracks: PackedInt32Array = _tracks(_prev) if _prev != null else PackedInt32Array()
	for i in _bones.size():
		var bt := base_tracks[i]
		if bt < 0:
			continue
		var b := _bones[i]
		var q: Quaternion = _base.rotation_track_interpolate(bt, _base_t)
		if _prev != null and prev_tracks[i] >= 0:
			q = q.slerp(_prev.rotation_track_interpolate(prev_tracks[i], _prev_t), _prev_w)
		if has_act:
			var at := act_tracks[i]
			if at >= 0:
				q = q.slerp(_action.rotation_track_interpolate(at, act_t), _action_w)
		var w := _weights[i] * layer_weight
		sk.set_bone_pose_rotation(b, sk.get_bone_pose_rotation(b).slerp(q, w))


func _tracks(anim: Animation) -> PackedInt32Array:
	if anim == null:
		return PackedInt32Array()
	if _track_cache.has(anim):
		return _track_cache[anim]
	var sk := get_skeleton()
	var by_bone := {}
	for t in anim.get_track_count():
		if anim.track_get_type(t) != Animation.TYPE_ROTATION_3D:
			continue
		var bone := sk.find_bone(str(anim.track_get_path(t).get_concatenated_subnames()))
		if bone >= 0:
			by_bone[bone] = t
	var out := PackedInt32Array()
	out.resize(_bones.size())
	for i in _bones.size():
		out[i] = int(by_bone.get(_bones[i], -1))
	_track_cache[anim] = out
	return out
