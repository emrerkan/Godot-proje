## Mixamo (mixamorig_*) → oyunun iskeleti (pelvis/spine_01/...) animasyon aktarımı (bake).
## Yöntem: model uzayında rest'e göre rotasyon farkı Δ = srcPose·srcRest⁻¹, hedefte Δ·align·tgtRest
## (align = kemik rest yönlerini hizalar). Pelvis yer değiştirmesi boy oranıyla ölçeklenir.
## tools/build_anim_library.gd kullanır.
extends RefCounted

const MAP := {
	"Hips": "pelvis", "Spine": "spine_01", "Spine1": "spine_02", "Spine2": "spine_03",
	"Neck": "neck_01", "Head": "head",
	"LeftShoulder": "clavicle_l", "LeftArm": "upperarm_l", "LeftForeArm": "lowerarm_l", "LeftHand": "hand_l",
	"RightShoulder": "clavicle_r", "RightArm": "upperarm_r", "RightForeArm": "lowerarm_r", "RightHand": "hand_r",
	"LeftUpLeg": "thigh_l", "LeftLeg": "calf_l", "LeftFoot": "foot_l", "LeftToeBase": "ball_l",
	"RightUpLeg": "thigh_r", "RightLeg": "calf_r", "RightFoot": "foot_r", "RightToeBase": "ball_r",
	"LeftHandThumb1": "thumb_01_l", "LeftHandThumb2": "thumb_02_l", "LeftHandThumb3": "thumb_03_l",
	"LeftHandIndex1": "index_01_l", "LeftHandIndex2": "index_02_l", "LeftHandIndex3": "index_03_l",
	"LeftHandMiddle1": "middle_01_l", "LeftHandMiddle2": "middle_02_l", "LeftHandMiddle3": "middle_03_l",
	"LeftHandRing1": "ring_01_l", "LeftHandRing2": "ring_02_l", "LeftHandRing3": "ring_03_l",
	"LeftHandPinky1": "pinky_01_l", "LeftHandPinky2": "pinky_02_l", "LeftHandPinky3": "pinky_03_l",
	"RightHandThumb1": "thumb_01_r", "RightHandThumb2": "thumb_02_r", "RightHandThumb3": "thumb_03_r",
	"RightHandIndex1": "index_01_r", "RightHandIndex2": "index_02_r", "RightHandIndex3": "index_03_r",
	"RightHandMiddle1": "middle_01_r", "RightHandMiddle2": "middle_02_r", "RightHandMiddle3": "middle_03_r",
	"RightHandRing1": "ring_01_r", "RightHandRing2": "ring_02_r", "RightHandRing3": "ring_03_r",
	"RightHandPinky1": "pinky_01_r", "RightHandPinky2": "pinky_02_r", "RightHandPinky3": "pinky_03_r",
}
const FPS := 30.0


## src_path: Mixamo FBX (ağaca eklenip örneklenir), dst_root: hedef model (ağaçta), parent: geçici node'ların ekleneceği yer
## in_place: kalçanın kök hareketi (ileri/yukarı — ör. Mixamo koşarak zıplama 4 m ileri, 1 m yukarı) atılır,
## pelvis ilk karedeki konumunda kalır; hareketi oyunda fizik yapar.
## keep_height (in_place ile): sadece YATAY kök hareketi atılır, kalça yüksekliği klipten gelir — takla klipleri:
## havaya kalkış/dönüş görseli animasyondan, ilerleme oyunda fizikten (çarpışma gövdesi yerde kalır).
static func retarget(src_path: String, parent: Node, dst_root: Node3D, in_place := false, keep_height := false) -> Animation:
	var src_root := load_scene(src_path)
	parent.add_child(src_root)
	var src_sk: Skeleton3D = src_root.find_children("*", "Skeleton3D", true, false)[0]
	var dst_sk: Skeleton3D = dst_root.find_children("*", "Skeleton3D", true, false)[0]
	var ap: AnimationPlayer = src_root.find_children("*", "AnimationPlayer", true, false)[0]
	var anim_name: StringName = &""
	for an in ap.get_animation_list():
		if an != &"RESET":
			anim_name = an
			break
	if ap.has_animation(&"mixamo_com"):   # bazı dosyalarda ilk klip ("Take 001") boş T-poz
		anim_name = &"mixamo_com"
	var src_anim := ap.get_animation(anim_name)
	var sk_path := str(dst_root.get_path_to(dst_sk))

	var pairs := {}
	for m: String in MAP:
		var si := src_sk.find_bone("mixamorig_" + m)
		var di := dst_sk.find_bone(MAP[m])
		if si >= 0 and di >= 0:
			pairs[di] = si
	var order := _hier_order(dst_sk)
	var src_rest_g := _global_rests(src_sk)
	var dst_rest_g := _global_rests(dst_sk)
	var src_hips := src_sk.find_bone("mixamorig_Hips")
	var dst_pelvis := dst_sk.find_bone("pelvis")
	var h_scale: float = dst_rest_g[dst_pelvis].origin.y / maxf(src_rest_g[src_hips].origin.y, 0.001)

	var align := {}
	for m: String in MAP:
		var child_m := _chain_child(m)
		if child_m.is_empty() or not MAP.has(child_m):
			continue
		var si := src_sk.find_bone("mixamorig_" + m)
		var sc := src_sk.find_bone("mixamorig_" + child_m)
		var di := dst_sk.find_bone(MAP[m])
		var dc := dst_sk.find_bone(MAP[child_m])
		if si < 0 or sc < 0 or di < 0 or dc < 0:
			continue
		var ds: Vector3 = (src_rest_g[sc].origin - src_rest_g[si].origin).normalized()
		var dd: Vector3 = (dst_rest_g[dc].origin - dst_rest_g[di].origin).normalized()
		if ds.length() > 0.5 and dd.length() > 0.5:
			align[di] = Basis(Quaternion(dd, ds))

	var anim := Animation.new()
	anim.length = src_anim.length
	var rot_tracks := {}
	for di: int in pairs:
		var t := anim.add_track(Animation.TYPE_ROTATION_3D)
		anim.track_set_path(t, NodePath("%s:%s" % [sk_path, dst_sk.get_bone_name(di)]))
		rot_tracks[di] = t
	var pos_track := anim.add_track(Animation.TYPE_POSITION_3D)
	anim.track_set_path(pos_track, NodePath("%s:%s" % [sk_path, "pelvis"]))

	var frames := int(ceil(src_anim.length * FPS))
	var first_off = null
	for f in range(frames + 1):
		var time := minf(f / FPS, src_anim.length)
		ap.play(anim_name)
		ap.seek(time, true)
		var src_g := _global_poses(src_sk)
		var dst_g := {}
		for di: int in order:
			var p := dst_sk.get_bone_parent(di)
			var parent_b: Basis = dst_g[p] if p >= 0 else Basis.IDENTITY
			var gb: Basis
			if pairs.has(di):
				var si: int = pairs[di]
				var delta: Basis = src_g[si].basis.orthonormalized() * src_rest_g[si].basis.orthonormalized().inverse()
				var al: Basis = align.get(di, Basis.IDENTITY)
				gb = delta * al * dst_rest_g[di].basis.orthonormalized()
				anim.rotation_track_insert_key(rot_tracks[di], time, (parent_b.inverse() * gb).orthonormalized().get_rotation_quaternion())
			else:
				gb = parent_b * dst_sk.get_bone_rest(di).basis.orthonormalized()
			dst_g[di] = gb
		var src_off: Vector3 = src_g[src_hips].origin - src_rest_g[src_hips].origin
		if in_place:
			if first_off == null:
				first_off = src_off
			src_off = Vector3(first_off.x, src_off.y, first_off.z) if keep_height else first_off
		var pel_parent := dst_sk.get_bone_parent(dst_pelvis)
		var parent_rest: Transform3D = dst_rest_g[pel_parent] if pel_parent >= 0 else Transform3D.IDENTITY
		var local_pos: Vector3 = dst_sk.get_bone_rest(dst_pelvis).origin + parent_rest.basis.inverse() * (src_off * h_scale)
		anim.position_track_insert_key(pos_track, time, local_pos)
	src_root.free()
	return anim


## Kalça yüksekliğini kare kare düzeltir: alçak ayak hep yerde (dinlenme yüksekliğinde) kalır
static func ground_feet(anim: Animation, dst_root: Node3D) -> void:
	var sk: Skeleton3D = dst_root.find_children("*", "Skeleton3D", true, false)[0]
	var pelvis := sk.find_bone("pelvis")
	var rest_g := _global_rests(sk)
	var pos_track := -1
	for f in range(int(ceil(anim.length * FPS)) + 1):
		var time := minf(f / FPS, anim.length)
		for t in anim.get_track_count():
			var b := sk.find_bone(str(anim.track_get_path(t).get_concatenated_subnames()))
			if anim.track_get_type(t) == Animation.TYPE_ROTATION_3D:
				sk.set_bone_pose_rotation(b, anim.rotation_track_interpolate(t, time))
			elif b == pelvis:
				pos_track = t
				sk.set_bone_pose_position(b, anim.position_track_interpolate(t, time))
		var g := _global_poses(sk)
		var low := INF
		for n: String in ["foot_l", "ball_l", "foot_r", "ball_r"]:
			var i := sk.find_bone(n)
			low = minf(low, (g[i] as Transform3D).origin.y - (rest_g[i] as Transform3D).origin.y)
		var p := sk.get_bone_pose_position(pelvis)
		p.y -= low
		anim.position_track_insert_key(pos_track, time, p)
	sk.reset_bone_poses()


## Kalçayı depth m alçaltır (ayaklar yerinde kalır) ve adımı stride katına uzatır — iki kemikli bacak IK, diz kendi yönünde kırılır
static func adjust_legs(anim: Animation, dst_root: Node3D, depth: float, stride := 1.0) -> void:
	var sk: Skeleton3D = dst_root.find_children("*", "Skeleton3D", true, false)[0]
	var track := {}
	for t in anim.get_track_count():
		var b := sk.find_bone(str(anim.track_get_path(t).get_concatenated_subnames()))
		track[[b, anim.track_get_type(t)]] = t
	var pelvis := sk.find_bone("pelvis")
	for f in range(int(ceil(anim.length * FPS)) + 1):
		var time := minf(f / FPS, anim.length)
		for key: Array in track:
			if key[1] == Animation.TYPE_ROTATION_3D:
				sk.set_bone_pose_rotation(key[0], anim.rotation_track_interpolate(track[key], time))
			else:
				sk.set_bone_pose_position(key[0], anim.position_track_interpolate(track[key], time))
		var g := _global_poses(sk)
		var down := Vector3.DOWN * depth
		anim.position_track_insert_key(track[[pelvis, Animation.TYPE_POSITION_3D]], time, sk.get_bone_pose_position(pelvis) + down)
		for side: String in ["_l", "_r"]:
			var thigh := sk.find_bone("thigh" + side)
			var calf := sk.find_bone("calf" + side)
			var foot := sk.find_bone("foot" + side)
			var ab: Vector3 = g[calf].origin - g[thigh].origin
			var bc: Vector3 = g[foot].origin - g[calf].origin
			var l1 := ab.length()
			var l2 := bc.length()
			var to: Vector3 = g[foot].origin - g[thigh].origin
			to = Vector3(to.x, to.y, to.z * stride) - down
			var dist := clampf(to.length(), absf(l1 - l2) + 0.01, l1 + l2 - 0.002)
			var dir := to.normalized()
			var pole := ab - dir * ab.dot(dir)
			var c := clampf((l1 * l1 + dist * dist - l2 * l2) / (2.0 * l1 * dist), -1.0, 1.0)
			var new_ab := (dir * c + pole.normalized() * sqrt(1.0 - c * c)) * l1
			var thigh_b := Basis(Quaternion(ab / l1, new_ab / l1)) * (g[thigh] as Transform3D).basis.orthonormalized()
			var calf_b := Basis(Quaternion(bc / l2, (dir * dist - new_ab).normalized())) * (g[calf] as Transform3D).basis.orthonormalized()
			var foot_b := (g[foot] as Transform3D).basis.orthonormalized()
			var hip_b := (g[pelvis] as Transform3D).basis.orthonormalized()
			for e: Array in [[thigh, hip_b, thigh_b], [calf, thigh_b, calf_b], [foot, calf_b, foot_b]]:
				anim.rotation_track_insert_key(track[[e[0], Animation.TYPE_ROTATION_3D]], time,
						((e[1] as Basis).inverse() * (e[2] as Basis)).orthonormalized().get_rotation_quaternion())
	sk.reset_bone_poses()


## Klibin [span.x, span.y] sn bölümü, baştan başlayan yeni klip olarak
static func trim(src: Animation, span: Vector2) -> Animation:
	var out := Animation.new()
	out.length = span.y - span.x
	for t in src.get_track_count():
		var type := src.track_get_type(t)
		var n := out.add_track(type)
		out.track_set_path(n, src.track_get_path(t))
		for f in range(int(round(out.length * FPS)) + 1):
			var at := minf(f / FPS, out.length)
			if type == Animation.TYPE_ROTATION_3D:
				out.rotation_track_insert_key(n, at, src.rotation_track_interpolate(t, span.x + at))
			else:
				out.position_track_insert_key(n, at, src.position_track_interpolate(t, span.x + at))
	return out


static func _chain_child(m: String) -> String:
	const NEXT := {
		"Spine": "Spine1", "Spine1": "Spine2", "Spine2": "Neck", "Neck": "Head",
		"Shoulder": "Arm", "Arm": "ForeArm", "ForeArm": "Hand", "Hand": "HandMiddle1",
		"UpLeg": "Leg", "Leg": "Foot", "Foot": "ToeBase",
	}
	for side in ["Left", "Right"]:
		if m.begins_with(side):
			var rest := m.substr(side.length())
			if NEXT.has(rest):
				return side + NEXT[rest]
			var last := rest.right(1)
			if rest.begins_with("Hand") and (last == "1" or last == "2"):
				return side + rest.left(rest.length() - 1) + str(int(last) + 1)
	if NEXT.has(m):
		return NEXT[m]
	return ""


static func _hier_order(sk: Skeleton3D) -> Array[int]:
	var out: Array[int] = []
	var stack: Array[int] = []
	for b in sk.get_bone_count():
		if sk.get_bone_parent(b) < 0:
			stack.append(b)
	while not stack.is_empty():
		var b: int = stack.pop_back()
		out.append(b)
		for c in sk.get_bone_children(b):
			stack.append(c)
	return out


static func _global_rests(sk: Skeleton3D) -> Dictionary:
	var out := {}
	for b in _hier_order(sk):
		var p := sk.get_bone_parent(b)
		out[b] = (out[p] as Transform3D) * sk.get_bone_rest(b) if p >= 0 else sk.get_bone_rest(b)
	return out


static func _global_poses(sk: Skeleton3D) -> Dictionary:
	var out := {}
	for b in _hier_order(sk):
		var p := sk.get_bone_parent(b)
		out[b] = (out[p] as Transform3D) * sk.get_bone_pose(b) if p >= 0 else sk.get_bone_pose(b)
	return out


## İçe aktarılmamış FBX'i de doğrudan okur
static func load_scene(path: String) -> Node3D:
	if ResourceLoader.exists(path):
		return (load(path) as PackedScene).instantiate()
	var doc := FBXDocument.new()
	var state := FBXState.new()
	if doc.append_from_file(path, state) != OK:
		push_error("FBX okunamadı: " + path)
		return null
	return doc.generate_scene(state) as Node3D
