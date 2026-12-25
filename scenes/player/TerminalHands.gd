## TerminalHands.gd — çıkış terminalinde sağ el: bele gider, kartı çıkarır, yuvaya takar (SkeletonModifier3D, en son çalışır).
## Gövde "TerminalWork" klibinden gelir; burası sadece sağ kolu IK ile hedefe götürür ve elde kartı gösterir.
## Zaman (t) Player._term_t'den gelir, çizelge DoorTerminal'de. Yalnız görsel, headless'ta çalışmaz.

extends SkeletonModifier3D

const TERMINAL := preload("res://scenes/world/DoorTerminal.gd")
const GRAB_AT := 0.45            # kart hareketinin bu oranında el belde → kart ele gelir
const RELEASE_TIME := 0.3        # son karttan sonra kol klibe döner
const POCKET := Vector3(0.30, 0.10, 0.06)   # kalçadan: sağ, yukarı, geri (m, oyuncu yönünde)
const ELBOW := Vector3(0.7, -0.35, 0.6)     # dirsek: dışa, aşağı, geri
const CARD_FROM_WRIST := 0.18

var body: Node3D = null          # Player root (-Z = terminal)
var terminal: Node3D = null
var t := 0.0
var total := 1
var show_card := true            # görünmez rakipte kart da gizli

var _card: MeshInstance3D = null
var _pelvis := -1
var _upper := -1
var _lower := -1
var _hand := -1


func _ready() -> void:
	active = false
	var sk := get_skeleton()
	if sk == null:
		return
	_pelvis = sk.find_bone("pelvis")
	_upper = sk.find_bone("upperarm_r")
	_lower = sk.find_bone("lowerarm_r")
	_hand = sk.find_bone("hand_r")


func start(p_body: Node3D, p_terminal: Node3D, p_total: int) -> void:
	if DisplayServer.get_name() == "headless" or _hand < 0 or p_terminal == null:
		return
	body = p_body
	terminal = p_terminal
	total = p_total
	t = 0.0
	if _card == null:
		_card = TERMINAL.build_card()
		_card.top_level = true
		_card.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		add_child(_card)
	_card.visible = false
	active = true


func stop() -> void:
	active = false
	if _card:
		_card.visible = false


func _process_modification_with_delta(_delta: float) -> void:
	var sk := get_skeleton()
	if sk == null or body == null or terminal == null or not is_instance_valid(terminal):
		return
	var end := TERMINAL.cards_time(total)
	if t >= end + RELEASE_TIME:
		_card.visible = false
		return
	var i := 0
	while i < total - 1 and t >= TERMINAL.card_start(i + 1):
		i += 1
	var u := clampf((t - TERMINAL.card_start(i)) / TERMINAL.card_duration(i), 0.0, 1.0)
	var xf := sk.global_transform
	var facing := body.global_transform.basis.orthonormalized()
	var clip_hand := xf * sk.get_bone_global_pose(_hand).origin
	var pocket := xf * sk.get_bone_global_pose(_pelvis).origin + facing * POCKET
	var target: Vector3
	if u < GRAB_AT:
		var from: Vector3 = clip_hand if i == 0 else terminal.hand_target(i - 1)
		target = from.lerp(pocket, smoothstep(0.0, GRAB_AT, u))
	else:
		target = pocket.lerp(terminal.hand_target(i), smoothstep(GRAB_AT, TERMINAL.INSERT_AT, u))
	var w := 1.0 - smoothstep(end, end + RELEASE_TIME, t)
	_reach(sk, clip_hand.lerp(target, w), facing * ELBOW)
	_card.visible = show_card and u >= GRAB_AT and u < TERMINAL.INSERT_AT
	if _card.visible:
		var wrist := xf * sk.get_bone_global_pose(_hand).origin
		var fore := (wrist - xf * sk.get_bone_global_pose(_lower).origin).normalized()
		_card.global_transform = Transform3D(terminal.global_transform.basis.orthonormalized(), wrist + fore * CARD_FROM_WRIST)


## İki kemikli IK: bilek hedefe, dirsek `pole_world` yönüne
func _reach(sk: Skeleton3D, target_world: Vector3, pole_world: Vector3) -> void:
	var inv := sk.global_transform.affine_inverse()
	var a := sk.get_bone_global_pose(_upper).origin
	var e := sk.get_bone_global_pose(_lower).origin
	var h := sk.get_bone_global_pose(_hand).origin
	var l1 := a.distance_to(e)
	var l2 := e.distance_to(h)
	var to := inv * target_world - a
	if l1 < 0.01 or l2 < 0.01 or to.length_squared() < 0.0001:
		return
	var dist := clampf(to.length(), absf(l1 - l2) + 0.01, (l1 + l2) * 0.985)
	var dir := to.normalized()
	var pole := inv.basis * pole_world
	pole -= dir * pole.dot(dir)
	if pole.length_squared() < 0.000001:
		return
	var x := (l1 * l1 - l2 * l2 + dist * dist) / (2.0 * dist)
	_aim(sk, _upper, _lower, a + dir * x + pole.normalized() * sqrt(maxf(l1 * l1 - x * x, 0.0)))
	_aim(sk, _lower, _hand, a + dir * dist)


func _aim(sk: Skeleton3D, bone: int, child: int, target: Vector3) -> void:
	var g := sk.get_bone_global_pose(bone)
	var from := (sk.get_bone_global_pose(child).origin - g.origin).normalized()
	var turned := Basis(Quaternion(from, (target - g.origin).normalized())) * g.basis.orthonormalized()
	var parent := sk.get_bone_global_pose(sk.get_bone_parent(bone)).basis.orthonormalized()
	sk.set_bone_pose_rotation(bone, (parent.inverse() * turned).orthonormalized().get_rotation_quaternion())
