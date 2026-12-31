## CharacterModel.gd
## Oyunun karakter modeli (Player.tscn'de CharacterMesh; karakter seçimi, menü ve profil sahnesi de kullanır).
##  - İskelet kendi üretimimiz: asset model/karakterler/iskelet.scn (tools/build_skeleton.gd).
##  - Gövdeler: karakterler/<K>/<k>_rig.scn (Tripo modeli → Mixamo rig → tools/build_custom_character.gd).
##    apply_outfit(karakter) gövdeyi iskelete takar ve kemik konumlarını o gövdeye göre ayarlar. Çağrılmazsa DEFAULT_CHARACTER.
##  - Animasyonlar anims/character_anims.res (hepsi Mixamo, tools/build_anim_library.gd).

extends Node3D

const ANIM_LIBRARY := preload("res://anims/character_anims.res")
const IDLE_NAME := &"Idle"
const CROUCH_IDLE_NAME := &"CrouchIdle"
const CROUCH_IDLE_FRAME := 0.0   # CrouchWalk'ın bu anı (ayaklar bir arada, toplu çömelme)
static var _crouch_idle_cache: Animation = null
const DEFAULT_CHARACTER := "Visioner"

const CUSTOM_DIR := "res://asset model/karakterler/"
const CUSTOM_MODELS: Dictionary = {
	"Tank": "Tank/tank",
	"Visioner": "Visioner/visioner",
	"Runner": "Runner/runner",
	"Sniper": "Sniper/sniper",
	"Medic": "Medic/medic",
}
static var _custom_cache: Dictionary = {}   # karakter → [PackedScene, StandardMaterial3D]
var _custom_body: MeshInstance3D = null
var _outfit_applied := false


func _ready() -> void:
	_setup_animations()
	# Kimse apply_outfit çağırmazsa bir sonraki karede varsayılan gövde
	_apply_default_outfit.call_deferred()


## CrouchWalk'ın tek karesinden 1 sn'lik durağan döngü üretir (tüm oyuncular paylaşır).
## Ayrı klip gerekli: speed_scale=0 ile dondurmak AnimationPlayer geçişini de durduruyordu.
static func _get_crouch_idle(src: Animation) -> Animation:
	if _crouch_idle_cache:
		return _crouch_idle_cache
	var a := Animation.new()
	a.length = 1.0
	a.loop_mode = Animation.LOOP_LINEAR
	var t0 := clampf(CROUCH_IDLE_FRAME, 0.0, src.length)
	for i in src.get_track_count():
		var type := src.track_get_type(i)
		if type != Animation.TYPE_ROTATION_3D and type != Animation.TYPE_POSITION_3D:
			continue
		var t := a.add_track(type)
		a.track_set_path(t, src.track_get_path(i))
		if type == Animation.TYPE_ROTATION_3D:
			var q := src.rotation_track_interpolate(i, t0)
			a.rotation_track_insert_key(t, 0.0, q)
			a.rotation_track_insert_key(t, 1.0, q)
		else:
			var p := src.position_track_interpolate(i, t0)
			a.position_track_insert_key(t, 0.0, p)
			a.position_track_insert_key(t, 1.0, p)
	_crouch_idle_cache = a
	return a


func _apply_default_outfit() -> void:
	if not _outfit_applied:
		apply_outfit(DEFAULT_CHARACTER)


## Karakterin gövdesini takar (önceki varsa söker)
func apply_outfit(character: String) -> void:
	_outfit_applied = true
	var sk := get_node("Model/Skeleton3D") as Skeleton3D
	var data := _get_custom(character)
	if data.is_empty():
		return
	if _custom_body:
		_custom_body.queue_free()
	_custom_body = (data[0] as PackedScene).instantiate() as MeshInstance3D
	var rests: Dictionary = _custom_body.get_meta("bone_rests", {})
	sk.add_child(_custom_body)
	_custom_body.skeleton = NodePath("..")
	_custom_body.material_override = data[1]
	for bone_name: String in rests:
		var i := sk.find_bone(bone_name)
		if i >= 0:
			sk.set_bone_rest(i, rests[bone_name])
	# Animasyonlar sadece dönüş (+ pelvis konumu) yazar → diğer kemiklerin poz konumu yeni rest'ten gelmeli
	sk.reset_bone_poses()


## [PackedScene, malzeme] — dosya yoksa boş dizi. Tüm oyuncular paylaşır.
static func _get_custom(character: String) -> Array:
	if not CUSTOM_MODELS.has(character):
		return []
	if _custom_cache.has(character):
		return _custom_cache[character]
	var base: String = CUSTOM_DIR + CUSTOM_MODELS[character]
	var out: Array = []
	if ResourceLoader.exists(base + "_rig.scn"):
		var m := StandardMaterial3D.new()
		m.resource_name = character + ":custom"
		m.albedo_texture = load(base + "_color.jpg") as Texture2D
		if ResourceLoader.exists(base + "_normal.png"):
			m.normal_enabled = true
			m.normal_texture = load(base + "_normal.png") as Texture2D   # OpenGL normal (Tripo "NormalGL")
		if ResourceLoader.exists(base + "_orm.jpg"):
			var orm := load(base + "_orm.jpg") as Texture2D            # R = AO, G = pürüzlülük, B = metal
			m.ao_enabled = true
			m.ao_texture = orm
			m.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
			m.ao_light_affect = 0.3
			m.roughness_texture = orm
			m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
			m.metallic = 1.0
			m.metallic_texture = orm
			m.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
		out = [load(base + "_rig.scn"), m]
	else:
		push_warning("Özel karakter modeli bulunamadı: " + base + "_rig.scn")
	_custom_cache[character] = out
	return out


func _setup_animations() -> void:
	var player := get_node("Model/AnimationPlayer") as AnimationPlayer
	var lib := AnimationLibrary.new()
	for anim_name: StringName in ANIM_LIBRARY.get_animation_list():
		lib.add_animation(anim_name, ANIM_LIBRARY.get_animation(anim_name))
	# Olduğu yerde çömelme pozu: CrouchWalk'ın ayakların bir arada olduğu karesinden durağan döngü
	lib.add_animation(CROUCH_IDLE_NAME, _get_crouch_idle(lib.get_animation(&"CrouchWalk")))
	player.add_animation_library(&"", lib)
	player.play(IDLE_NAME)  # (autoplay ağaca eklendikten sonra etkisiz — doğrudan oynat)
