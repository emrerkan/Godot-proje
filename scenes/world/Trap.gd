## Trap.gd — Ayı kapanı (3D PBR model: PowerUp_Trap.glb; yüklenemezse prosedürel yedek).
## PowerupManager tarafından yönetilir (bu script'te @rpc YOK — tüm ağ yüzeyi PowerupManager'da merkezi,
## bkz Powerup.gd/Bomb.gd kalıbı). Host _process'te armed/trapped_peer/rescue_ratio alanlarını doğrudan
## günceller; _trap_spawn_rpc/_trap_trigger_rpc/_trap_rescue_sync_rpc/_trap_freed_rpc her peer'da aynı
## broadcast'ten çalışıp bu node'un görselini senkron tutar.

extends Node3D

const PROXIMITY_SCRIPT := preload("res://scenes/world/ProximityReveal.gd")
const MODEL_PATH := "res://asset model/PowerUp_Trap.glb"
const MODEL_TARGET_SIZE := 0.93   # 0.62 * 1.5
const FALLBACK_SCALE := 1.5

var id := 0
var team_id := -1          # tuzağı koyan takım (bu takım tetikleyemez)
var owner_peer := -1       # tuzağı koyan oyuncu — tuzak hasarıyla gelen kill ona yazılır
## Koyanın güç ağacından (PowerTrees "trap_*") — her peer aynı players listesinden aynı değeri hesaplar
var trigger_radius := 0.9
var dot_damage := 12.0
var rescue_time := 4.0
var reveal_far := 5.0
var reveal_near := 2.0
var armed := true
var trapped_peer := -1
var rescue_ratio := 0.0
var rescuer_peer := -1     # şu an çözen (her peer, _trap_rescue_sync_rpc) — Player diz çökme pozu
## Tuzak Çözücü: yakalanan kendini çözüyor (PowerupManager.TRAP_SELF_RESCUE_TIME). Host Q'da yazar; client'lar
## _trap_rescue_sync_rpc'de (rescuer_peer == trapped_peer) yazar — HUD barı süreyi buna göre hesaplar.
var self_rescue := false
var _dot_timer := 0.0      # tetiklenince saniyelik hasar tiker

var _manager: Node = null
var _model_root: Node3D
var _model_meshes: Array[MeshInstance3D] = []
var _light: OmniLight3D
var _jaw_left: MeshInstance3D
var _jaw_right: MeshInstance3D
var _tween: Tween


func setup(manager: Node, p_id: int, p_team: int, p_owner: int) -> void:
	_manager = manager
	id = p_id
	team_id = p_team
	owner_peer = p_owner
	var m: Dictionary = manager.POWER_TREES.mods_for(p_owner)
	trigger_radius = m["trap_trigger"]
	dot_damage = m["trap_dot"]
	rescue_time = m["trap_rescue"]
	reveal_far = m["trap_reveal_far"]
	reveal_near = m["trap_reveal_near"]


## Yakından fark edilsin diye: parlak metal (flaşör ışığında gözükür) + çene kenarlarında ince kehribar
## uyarı şeridi (emissive, düşük yoğunluk) + çok kısa menzilli kehribar ışık (ProximityReveal bunu da
## mesafeye göre söndürür/yakar — uzaktan ele vermez, ~1.3 m'den sonra belli olur).
func _ready() -> void:
	var warn := Color(0.95, 0.65, 0.15)
	if not _add_trap_model():
		_build_fallback_trap(warn)

	_light = OmniLight3D.new()
	_light.light_color = warn
	_light.light_energy = 0.12
	_light.omni_range = 1.1
	_light.shadow_enabled = false
	_light.position.y = 0.22
	add_child(_light)

	var reveal := PROXIMITY_SCRIPT.new()
	reveal.reveal_far = reveal_far
	reveal.reveal_near = reveal_near
	reveal.mesh_hidden_when_far = true
	add_child(reveal)


func _add_trap_model() -> bool:
	if not ResourceLoader.exists(MODEL_PATH):
		return false
	var scene := load(MODEL_PATH) as PackedScene
	if scene == null:
		return false
	var model := scene.instantiate() as Node3D
	if model == null:
		return false
	_model_root = Node3D.new()
	_model_root.add_child(model)
	add_child(_model_root)
	var has_bounds := false
	var bounds := AABB()
	for node in model.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		_model_meshes.append(mi)
		var local_aabb := _relative_transform(mi, _model_root) * mi.get_aabb()
		bounds = bounds.merge(local_aabb) if has_bounds else local_aabb
		has_bounds = true
	if has_bounds:
		# X/Z merkezle, alt yüzeyi yere (y = 0.01) oturt
		model.position -= Vector3(bounds.get_center().x, bounds.position.y, bounds.get_center().z)
		var max_ext := maxf(bounds.size.x, maxf(bounds.size.y, bounds.size.z))
		if max_ext > 0.0001:
			_model_root.scale = Vector3.ONE * (MODEL_TARGET_SIZE / max_ext)
		_model_root.position.y = 0.01
	return true


static func _relative_transform(node: Node3D, ancestor: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var cur: Node = node
	while cur != null and cur != ancestor:
		if cur is Node3D:
			xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	return xf


func _build_fallback_trap(warn: Color) -> void:
	var color: Color = _manager.INFO[_manager.Type.TRAP]["color"] if _manager else Color(0.55, 0.5, 0.42)
	var fallback_root := Node3D.new()
	fallback_root.scale = Vector3.ONE * FALLBACK_SCALE
	add_child(fallback_root)

	var metal := StandardMaterial3D.new()
	metal.albedo_color = color.darkened(0.1)
	metal.metallic = 0.9
	metal.roughness = 0.18

	var warn_mat := StandardMaterial3D.new()
	warn_mat.albedo_color = warn
	warn_mat.emission_enabled = true
	warn_mat.emission = warn
	warn_mat.emission_energy_multiplier = 0.25

	var base := MeshInstance3D.new()
	var base_mesh := CylinderMesh.new()
	base_mesh.top_radius = 0.27
	base_mesh.bottom_radius = 0.29
	base_mesh.height = 0.05
	base.mesh = base_mesh
	base.position.y = 0.025
	base.material_override = metal
	fallback_root.add_child(base)

	var plate := MeshInstance3D.new()
	var plate_mesh := CylinderMesh.new()
	plate_mesh.top_radius = 0.14
	plate_mesh.bottom_radius = 0.15
	plate_mesh.height = 0.035
	plate.mesh = plate_mesh
	plate.position.y = 0.06
	plate.material_override = metal
	fallback_root.add_child(plate)

	var stripe := MeshInstance3D.new()
	var stripe_mesh := TorusMesh.new()
	stripe_mesh.inner_radius = 0.235
	stripe_mesh.outer_radius = 0.26
	stripe.mesh = stripe_mesh
	stripe.position.y = 0.03
	stripe.material_override = warn_mat
	fallback_root.add_child(stripe)

	_jaw_left = _build_jaw(metal, warn_mat, -1.0)
	_jaw_right = _build_jaw(metal, warn_mat, 1.0)
	fallback_root.add_child(_jaw_left)
	fallback_root.add_child(_jaw_right)


func _build_jaw(mat: StandardMaterial3D, warn_mat: StandardMaterial3D, side: float) -> MeshInstance3D:
	var jaw := MeshInstance3D.new()
	var mesh := PrismMesh.new()
	mesh.size = Vector3(0.26, 0.08, 0.08)
	jaw.mesh = mesh
	jaw.material_override = mat
	jaw.position = Vector3(side * 0.13, 0.065, 0.0)
	jaw.rotation.z = deg_to_rad(20.0 * side)

	var teeth := MeshInstance3D.new()
	var teeth_mesh := BoxMesh.new()
	teeth_mesh.size = Vector3(0.22, 0.018, 0.02)
	teeth.mesh = teeth_mesh
	teeth.position = Vector3(0.0, 0.042, 0.0)
	teeth.material_override = warn_mat
	jaw.add_child(teeth)

	return jaw


## Tetiklenince kapanma + kırmızı tehlike vurgusu — görsel "yakalandı" tellini verir.
func spring_shut() -> void:
	if _tween:
		_tween.kill()
	_tween = create_tween().set_parallel(true)
	if _model_root != null:
		var base_scale := _model_root.scale
		_tween.tween_property(_model_root, "scale", Vector3(base_scale.x * 0.84, base_scale.y * 1.45, base_scale.z * 0.84), 0.12).set_trans(Tween.TRANS_BACK)
		var alert_mat := StandardMaterial3D.new()
		alert_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		alert_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		alert_mat.albedo_color = Color(0.95, 0.16, 0.10, 0.42)
		for mi in _model_meshes:
			if is_instance_valid(mi):
				mi.material_overlay = alert_mat
	elif _jaw_left != null and _jaw_right != null:
		_tween.tween_property(_jaw_left, "rotation:z", deg_to_rad(80.0), 0.12).set_trans(Tween.TRANS_BACK)
		_tween.tween_property(_jaw_right, "rotation:z", deg_to_rad(-80.0), 0.12).set_trans(Tween.TRANS_BACK)
		for jaw in [_jaw_left, _jaw_right]:
			var mat := jaw.material_override as StandardMaterial3D
			if mat:
				var glow := mat.duplicate() as StandardMaterial3D
				glow.emission_enabled = true
				glow.emission = Color(0.9, 0.15, 0.1)
				glow.emission_energy_multiplier = 1.4
				jaw.material_override = glow
	if _light != null:
		_light.light_color = Color(1.0, 0.2, 0.12)
		_light.light_energy = 1.2
		_light.omni_range = 2.2
