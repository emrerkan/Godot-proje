## SpineTwistModifier.gd
## Animasyonun üstüne omurgayı (spine_01..03) dikey eksen etrafında döndürür — "bacaklar hareket yönüne,
## üst gövde nişana" için. Player.gd her kare `twist`'i (radyan) ayarlar: bacakların nişandan sapmasının tersi.
## Skeleton3D'nin çocuğu olmalı (SkeletonModifier3D). Dönüş kemiklere eşit bölünür.

class_name SpineTwistModifier
extends SkeletonModifier3D

const BONES: Array[String] = ["spine_01", "spine_02", "spine_03"]

## İsabet itmesi (push): omurga PUSH_RISE sn'de merminin gittiği yöne eğilir, PUSH_TIME sonunda geri gelmiş olur
const PUSH_TIME := 0.18
const PUSH_RISE := 0.05

## Toplam omurga dönüşü (radyan, iskelet uzayında +Y etrafında)
var twist := 0.0
var _push_axis := Vector3.ZERO   # iskelet uzayında eğilme ekseni (UP × yön)
var _push_angle := 0.0
var _push_t := PUSH_TIME

var _bone_ids: Array[int] = []


func _ready() -> void:
	var sk := get_skeleton()
	if sk == null:
		return
	for b in BONES:
		var idx := sk.find_bone(b)
		if idx >= 0:
			_bone_ids.append(idx)


## world_dir: darbenin gittiği yön (dünya, yatay). Süren itme varsa yenisi yerine geçer (birikmez).
func push(world_dir: Vector3, degrees: float) -> void:
	var sk := get_skeleton()
	if sk == null:
		return
	var axis := Vector3.UP.cross(sk.global_transform.basis.inverse() * world_dir)
	if axis.length_squared() < 0.0001:
		return
	_push_axis = axis.normalized()
	_push_angle = deg_to_rad(degrees)
	_push_t = 0.0


func _process_modification_with_delta(delta: float) -> void:
	var sk := get_skeleton()
	if sk == null or _bone_ids.is_empty():
		return
	var pushing := _push_t < PUSH_TIME
	if absf(twist) < 0.001 and not pushing:
		return
	var per_bone := Basis(Vector3.UP, twist / _bone_ids.size())
	if pushing:
		var k := smoothstep(0.0, PUSH_RISE, _push_t) * (1.0 - smoothstep(PUSH_RISE, PUSH_TIME, _push_t))
		per_bone = Basis(_push_axis, _push_angle * k / _bone_ids.size()) * per_bone
		_push_t += delta
	for idx in _bone_ids:
		# İskelet uzayındaki dikey eksen rotasyonunu kemiğin yerel uzayına taşı (konjugasyon)
		var g := sk.get_bone_global_pose(idx).basis.orthonormalized()
		var local_delta := g.inverse() * per_bone * g
		var pose_rot := Basis(sk.get_bone_pose_rotation(idx)) * local_delta
		sk.set_bone_pose_rotation(idx, pose_rot.get_rotation_quaternion())
