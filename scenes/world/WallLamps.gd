## WallLamps.gd (Map.tscn → "WallLamps" Node3D, çocukları Lamp* Marker3D)
## Duvar tepelerine monte küçük lambalar: koridora loş ışık havuzu + hafif ışık huzmesi ("sızıntı").
## Marker'ın -Z'si koridora bakar (tools/maze_lamps.py üretir; editörde taşınabilir/silinebilir/eklenebilir).
## Model ve renk haritaya göre (STYLES / MAP_STYLES; `map_id`'yi ImportedMap verir). Davranış tipleri
## (lamba sırasına göre deterministik — her client'ta aynı lamba aynı tipte):
##   STEADY  sürekli yanar, çok hafif dalgalanma (asılı fenerde alev gibi oynar)
##   FLICKER ara ara hızlı söner-yanar (kısa patlamalar)
##   DYING   çoğunlukla sönük, arada cızırdayarak kısa süre yanar
## Tamamen yerel görsel — ağ/oyun mantığı yok. Gölge kapalı (performans; ışık duvardan biraz sızar).

extends Node3D

enum Kind { STEADY, FLICKER, DYING }

const KIND_WEIGHTS := [55, 30, 15]
## Haritaya özel lamba (kullanıcı seçimi: UI-Design/duvar_lambasi_tasarimlari.html)
##   color ışık rengi · glow ampul parlaklığı çarpanı · light ışığın yeri · shaft huzmenin yeri · shaft_w huzme genişliği
const STYLES := {
	&"cage":    {"color": Color(1.0, 0.62, 0.3), "glow": 1.0, "light": Vector3(0, -0.2, -0.55), "shaft": Vector3(0, -1.35, -0.8), "shaft_w": 1.0},
	&"tube":    {"color": Color(0.78, 0.92, 1.0), "glow": 1.3, "light": Vector3(0, -0.2, -0.55), "shaft": Vector3(0, -1.35, -0.8), "shaft_w": 1.3},
	&"flood":   {"color": Color(1.0, 0.86, 0.66), "glow": 1.4, "light": Vector3(0, -0.2, -0.5), "shaft": Vector3(0, -1.42, -0.7), "shaft_w": 1.0},
	&"sconce":  {"color": Color(1.0, 0.78, 0.45), "glow": 0.8, "light": Vector3(0, -0.2, -0.55), "shaft": Vector3(0, -1.35, -0.8), "shaft_w": 1.0},
	&"lantern": {"color": Color(1.0, 0.66, 0.34), "glow": 2.0, "light": Vector3(0, -0.2, -0.55), "shaft": Vector3(0, -1.35, -0.8), "shaft_w": 1.0},
}
const MAP_STYLES := {
	"maze_v3": &"cage", "subway_v3": &"cage",
	"hospital_v3": &"tube", "quantum_v3": &"tube",
	"warehouse_v3": &"flood", "port_v3": &"flood",
	"embassy_v3": &"sconce",
	"desert_v3": &"lantern", "desert_v3_1": &"lantern", "forest_v3": &"lantern", "forest_v3_1": &"lantern",
}
const ENERGY := 1.15
const RANGE := 6.5
const FLOOD_ENERGY := 2.8     # projektör: aşağı bakan geniş SpotLight
const FLOOD_RANGE := 8.5
const TUBE_HALF := 0.52       # floresan tüpün yarı boyu: bu mesafede duvar yoksa içeri kayar
const TUBE_SHIFT := 0.4
const SHAFT_INTENSITY := 0.16  # huzmenin tam parlaklıktaki yoğunluğu (LightShaft.gdshader)
const SHAFT_SHADER := preload("res://scenes/world/LightShaft.gdshader")
const SMOKE_CLOUD := preload("res://scenes/world/SmokeCloud.gd")
const SHAFT_SMOKE_FADE := 4.0   # 1/sn — sis bombası huzmeyi örtünce sönme / sis dağılınca dönme

var _lamps: Array[Dictionary] = []
## Lamba modelini seçer (MAP_STYLES); rebuild'den önce verilir
var map_id := ""
## Olay karartması (MapMoments): Callable(konum) → 0..1 güç; geçersizse tam güç
var zone_power := Callable()
## Vurulan elektrik kutusu (Breakables): Callable(konum) → 0..1 güç; olay karartmasıyla çarpılır
var box_power := Callable()
## Harita bazlı lamba gücü çarpanı (ImportedMap: MAPS "lamp_energy")
var energy_scale := 1.0   # {light, bulb_mat, shaft_mat, kind, rng, level, timer, state}


func _ready() -> void:
	rebuild()


## Marker3D çocuklarından lambaları kurar. İçe aktarılan haritalar (ImportedMap) marker'ları sonradan ekleyip tekrar çağırır.
func rebuild() -> void:
	var idx := 0
	for child in get_children():
		if child is Marker3D:
			if child.get_child_count() == 0:   # zaten kurulmuşsa tekrar kurma
				_build_lamp(child as Marker3D, idx)
			idx += 1


static var _shaft_mesh: CylinderMesh
static var _models: Dictionary = {}   # stil → {"parts": [[mesh, malzeme]...], "glow": mesh} (tüm lambalar paylaşır)


func _build_lamp(marker: Marker3D, idx: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1000 + idx * 7919
	var kind := _pick_kind(rng)
	var style: StringName = MAP_STYLES.get(map_id, &"cage")
	var cfg: Dictionary = STYLES[style]
	var color: Color = cfg["color"]
	if not _models.has(style):
		_models[style] = _build_model(style, color)
	var model: Dictionary = _models[style]

	var root := Node3D.new()
	if style == &"tube":
		root.position.x = _tube_shift(marker)
	marker.add_child(root)
	for part: Array in model["parts"]:
		_add_mesh(root, part[0] as Mesh, part[1] as Material)

	# Ampul: ışığa göre parlayan yüzey (malzeme lambaya özel, titreşim ayrı ayrı)
	var bulb_mat := StandardMaterial3D.new()
	bulb_mat.albedo_color = color
	bulb_mat.emission_enabled = true
	bulb_mat.emission = color
	bulb_mat.emission_energy_multiplier = 3.0
	_add_mesh(root, model["glow"] as Mesh, bulb_mat)

	# Işık: koridor tarafında, duvar tepesinin biraz altında
	var light: Light3D
	var energy := ENERGY
	if style == &"flood":
		var spot := SpotLight3D.new()
		spot.spot_range = FLOOD_RANGE
		spot.spot_angle = 68.0
		spot.spot_attenuation = 1.0
		spot.rotation_degrees.x = -78.0
		light = spot
		energy = FLOOD_ENERGY
	else:
		var omni := OmniLight3D.new()
		omni.omni_range = RANGE
		omni.omni_attenuation = 1.6
		light = omni
	light.position = cfg["light"]
	light.light_color = color
	light.light_energy = energy
	light.shadow_enabled = false
	root.add_child(light)

	# Sızıntı huzmesi: aşağı doğru genişleyen, toplamalı (additive) saydam koni (paylaşılan mesh)
	if _shaft_mesh == null:
		_shaft_mesh = CylinderMesh.new()
		_shaft_mesh.top_radius = 0.08
		_shaft_mesh.bottom_radius = 1.25
		_shaft_mesh.height = 2.6
		_shaft_mesh.cap_top = false
		_shaft_mesh.cap_bottom = false
	var shaft_mat := ShaderMaterial.new()
	shaft_mat.shader = SHAFT_SHADER
	shaft_mat.set_shader_parameter("color", color)
	shaft_mat.set_shader_parameter("intensity", SHAFT_INTENSITY)
	var shaft := _add_mesh(root, _shaft_mesh, shaft_mat)
	shaft.position = cfg["shaft"]
	shaft.scale.x = cfg["shaft_w"]

	_lamps.append({
		"light": light, "energy": energy, "glow": float(cfg["glow"]), "bulb_mat": bulb_mat, "shaft_mat": shaft_mat,
		"flame": style == &"lantern", "kind": kind, "rng": rng, "level": 1.0, "target": 1.0,
		"timer": rng.randf_range(0.5, 4.0), "burst": 0, "clear": 1.0,
	})


func _add_mesh(parent: Node3D, mesh: Mesh, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


## Tüpün bir ucu duvarın bittiği yere denk geliyorsa diğer yana kaydırır (iki uç da boşsa yerinde kalır)
func _tube_shift(marker: Marker3D) -> float:
	var space := marker.get_world_3d().direct_space_state
	if space == null:
		return 0.0
	var shift := 0.0
	for side: float in [-1.0, 1.0]:
		var from := marker.global_transform * Vector3(side * TUBE_HALF, 0, -0.3)
		var q := PhysicsRayQueryParameters3D.create(from, from + marker.global_basis.z * 0.7, 1)
		if space.intersect_ray(q).is_empty():
			shift -= side * TUBE_SHIFT
	return shift


# ───────────────────────── Modeller ─────────────────────────
# Orijin duvar yüzeyi, -Z koridora bakar. Aynı malzemeli parçalar tek mesh'te (lamba başına 2-3 çizim).

static func _build_model(style: StringName, color: Color) -> Dictionary:
	var parts: Array = []
	var glow: Mesh
	var face := Basis(Vector3.RIGHT, -PI * 0.5)   # silindir ekseni koridora
	match style:
		&"tube":
			parts.append([_merge([
				[_box(0.96, 0.09, 0.1), _at(0, 0.05, -0.05)],
				[_box(0.05, 0.1, 0.12), _at(-0.45, -0.01, -0.11)],
				[_box(0.05, 0.1, 0.12), _at(0.45, -0.01, -0.11)],
			]), _metal(Color(0.55, 0.57, 0.58), 0.45, 0.1)])
			glow = _merge([[_cyl(0.035, 0.035, 0.88, 12), Transform3D(Basis(Vector3.BACK, PI * 0.5), Vector3(0, -0.02, -0.12))]])
		&"flood":
			var tilt := Basis(Vector3.RIGHT, deg_to_rad(28.0))
			parts.append([_merge([
				[_box(0.16, 0.24, 0.04), _at(0, 0.06, -0.02)],
				[_box(0.05, 0.05, 0.34), _at(0, 0.11, -0.19)],
				[_cyl(0.07, 0.09, 0.12), Transform3D(tilt, Vector3(0, 0.08, -0.345))],
				[_cyl(0.09, 0.25, 0.2), Transform3D(tilt, Vector3(0, -0.06, -0.42))],
			]), _metal(Color(0.2, 0.27, 0.23), 0.45, 0.3)])
			glow = _merge([[_cyl(0.215, 0.215, 0.02), Transform3D(tilt, Vector3(0, -0.145, -0.465))]])
		&"sconce":
			parts.append([_merge([
				[_box(0.16, 0.42, 0.03), _at(0, 0, -0.015)],
				[_box(0.05, 0.05, 0.12), _at(0, 0, -0.08)],
				[_cyl(0.1, 0.1, 0.03), _at(0, 0.18, -0.17)],
				[_cyl(0.1, 0.1, 0.025), _at(0, 0, -0.17)],
				[_cyl(0.1, 0.1, 0.03), _at(0, -0.18, -0.17)],
			]), _metal(Color(0.62, 0.44, 0.18), 0.3, 0.85)])
			glow = _merge([[_cyl(0.085, 0.085, 0.34), _at(0, 0, -0.17)]])
		&"lantern":
			var frame: Array = [
				[_box(0.08, 0.3, 0.04), _at(0, 0.1, -0.02)],
				[_box(0.035, 0.035, 0.42), _at(0, 0.22, -0.21)],
				[_cyl(0.008, 0.008, 0.12, 6), _at(0, 0.15, -0.38)],
				[_cyl(0.03, 0.13, 0.08), _at(0, 0.06, -0.38)],
				[_cyl(0.12, 0.13, 0.05), _at(0, -0.25, -0.38)],
			]
			for i in 4:
				var o := Vector3(0.105, 0, 0).rotated(Vector3.UP, i * PI * 0.5)
				frame.append([_cyl(0.008, 0.008, 0.26, 6), Transform3D(Basis(), Vector3(0, -0.1, -0.38) + o)])
			parts.append([_merge(frame), _metal(Color(0.16, 0.12, 0.09), 0.7, 0.3)])
			var glass := _metal(Color(color, 0.22), 0.15, 0.0)
			glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			parts.append([_merge([[_cyl(0.085, 0.095, 0.24), _at(0, -0.1, -0.38)]]), glass])
			glow = _merge([[_cyl(0.035, 0.05, 0.14), _at(0, -0.14, -0.38)]])
		_:   # cage
			var ring := TorusMesh.new()
			ring.inner_radius = 0.175
			ring.outer_radius = 0.205
			ring.rings = 24
			ring.ring_segments = 6
			var ring_front := ring.duplicate() as TorusMesh
			ring_front.inner_radius = 0.105
			ring_front.outer_radius = 0.125
			var cage: Array = [
				[_cyl(0.2, 0.21, 0.07), Transform3D(face, Vector3(0, 0, -0.035))],
				[ring, Transform3D(face, Vector3(0, 0, -0.08))],
				[ring_front, Transform3D(face, Vector3(0, 0, -0.2))],
				[_box(0.23, 0.02, 0.02), _at(0, 0, -0.2)],
				[_box(0.02, 0.23, 0.02), _at(0, 0, -0.2)],
			]
			for i in 4:
				var dir := Vector3.RIGHT.rotated(Vector3.BACK, PI * 0.25 + i * PI * 0.5)
				var a := dir * 0.19 + Vector3(0, 0, -0.08)
				var b := dir * 0.115 + Vector3(0, 0, -0.2)
				cage.append([_cyl(0.011, 0.011, a.distance_to(b), 6), Transform3D(Basis(Quaternion(Vector3.UP, (b - a).normalized())), (a + b) * 0.5)])
			parts.append([_merge(cage), _metal(Color(0.1, 0.1, 0.105), 0.5, 0.5)])
			var dome := SphereMesh.new()
			dome.radius = 0.16
			dome.height = 0.16
			dome.is_hemisphere = true
			dome.radial_segments = 20
			dome.rings = 6
			glow = _merge([[dome, Transform3D(face, Vector3(0, 0, -0.07))]])
	return {"parts": parts, "glow": glow}


static func _merge(parts: Array) -> ArrayMesh:
	var st := SurfaceTool.new()
	for p: Array in parts:
		st.append_from(p[0] as Mesh, 0, p[1] as Transform3D)
	return st.commit()


static func _at(x: float, y: float, z: float) -> Transform3D:
	return Transform3D(Basis(), Vector3(x, y, z))


static func _box(x: float, y: float, z: float) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = Vector3(x, y, z)
	return m


static func _cyl(top: float, bottom: float, height: float, segments: int = 20) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = top
	m.bottom_radius = bottom
	m.height = height
	m.radial_segments = segments
	m.rings = 1
	return m


static func _metal(color: Color, roughness: float, metallic: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	m.metallic = metallic
	return m


func _pick_kind(rng: RandomNumberGenerator) -> int:
	var roll := rng.randi_range(0, 99)
	if roll < KIND_WEIGHTS[0]:
		return Kind.STEADY
	if roll < KIND_WEIGHTS[0] + KIND_WEIGHTS[1]:
		return Kind.FLICKER
	return Kind.DYING


## Performans: titreşim 30 Hz'de güncellenir (gözle fark edilmez, ışık/shader parametresi yazımı yarıya iner) ve kameradan
## ACTIVE_DIST'ten uzak lambalar tamamen atlanır + ışıkları gizlenir (ekran ~40 m kapsar; uzak ışık kümeleme maliyeti boşuna).
const UPDATE_INTERVAL := 1.0 / 30.0
const ACTIVE_DIST := 58.0   # kameradan; ekran ~40 m kapsar, 58 m dışı ışık kümeleme maliyetini azaltır
var _acc := 0.0


func _process(delta: float) -> void:
	_acc += delta
	if _acc < UPDATE_INTERVAL:
		return
	delta = _acc
	_acc = 0.0
	var t := Time.get_ticks_msec() / 1000.0
	var cam := get_viewport().get_camera_3d()
	var cam_pos := cam.global_position if cam else Vector3.ZERO
	var max_d2 := ACTIVE_DIST * ACTIVE_DIST
	for L: Dictionary in _lamps:
		var lt := L["light"] as Light3D
		if cam != null:
			var far := lt.global_position.distance_squared_to(cam_pos) > max_d2
			if lt.visible == far:
				lt.visible = not far
			if far:
				continue
		var rng: RandomNumberGenerator = L["rng"]
		var level: float
		match L["kind"]:
			Kind.STEADY:
				# Şebeke dalgalanması gibi çok hafif nefes
				level = 0.92 + 0.06 * sin(t * 1.3 + float(L["timer"])) + rng.randf_range(-0.015, 0.015)
				if L["flame"]:   # asılı fener: alev gibi oynar
					level -= 0.1 + 0.07 * sin(t * 6.1 + float(L["timer"]) * 9.0) + 0.05 * sin(t * 13.7 + float(L["timer"]) * 5.0)
			Kind.FLICKER:
				# Çoğunlukla açık; zamanlayıcı dolunca 2-5 hızlı söndür-yak patlaması
				L["timer"] -= delta
				if L["timer"] <= 0.0:
					if L["burst"] > 0:
						L["burst"] -= 1
						L["target"] = 0.05 if L["target"] > 0.5 else 1.0
						L["timer"] = rng.randf_range(0.03, 0.12)
					else:
						L["burst"] = rng.randi_range(3, 9)
						L["target"] = 1.0
						L["timer"] = rng.randf_range(1.5, 6.0)
				if L["burst"] == 0:
					L["target"] = 1.0
				level = L["target"] + rng.randf_range(-0.03, 0.03)
			_:
				# Ölmek üzere: çoğunlukla sönük, arada kısa cızırtılı yanma
				L["timer"] -= delta
				if L["timer"] <= 0.0:
					if L["target"] > 0.5:
						L["target"] = rng.randf_range(0.0, 0.08)
						L["timer"] = rng.randf_range(1.0, 4.0)
					else:
						L["target"] = rng.randf_range(0.6, 1.0)
						L["timer"] = rng.randf_range(0.08, 0.5)
				level = L["target"] * (1.0 if L["target"] < 0.5 else rng.randf_range(0.7, 1.0))
		# Floresan anlık söner; diğerleri hafif yumuşak geçiş (ampul filamanı)
		var smooth := 1.0 if L["kind"] == Kind.FLICKER else 1.0 - exp(-25.0 * delta)
		L["level"] = lerpf(L["level"], clampf(level, 0.0, 1.0), smooth)
		var lv: float = L["level"]
		if zone_power.is_valid():
			lv *= float(zone_power.call(lt.global_position))
		if box_power.is_valid():
			lv *= float(box_power.call(lt.global_position))
		lt.light_energy = float(L["energy"]) * lv * energy_scale
		(L["bulb_mat"] as StandardMaterial3D).emission_energy_multiplier = (0.2 + 3.0 * lv) * energy_scale * float(L["glow"])
		# Huzmenin orta-alt noktası sisin içinde/arkasındaysa huzme söner (sisteki oyuncunun silueti sızmasın)
		var smoked := cam != null and SMOKE_CLOUD.hides_from_camera(lt.global_position + Vector3.DOWN * 1.6, cam_pos)
		L["clear"] = move_toward(float(L["clear"]), 0.0 if smoked else 1.0, SHAFT_SMOKE_FADE * delta)
		(L["shaft_mat"] as ShaderMaterial).set_shader_parameter("intensity", SHAFT_INTENSITY * lv * energy_scale * float(L["clear"]))
