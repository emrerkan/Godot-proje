## render_map_previews.gd — NetworkManager.MAPS içindeki tüm haritalar için karaktersiz,
## HUD'suz, sinematik 3D önizleme görsellerini (960x400) otomatik üretir.
## Çalıştırma: Godot --path . --script tools/render_map_previews.gd
## Çıktı: res://assets/ui/map_previews/<map_id>.png
extends SceneTree

const SceneLightingScript := preload("res://scenes/world/SceneLighting.gd")
const NetworkManagerScript := preload("res://autoload/NetworkManager.gd")

const OUT_DIR := "res://assets/ui/map_previews"
const IMG_W := 960
const IMG_H := 400
const HIDDEN_KEYWORDS: Array[String] = ["CardVisual", "Pad_Team"]

## Harita bazlı özel kamera ince ayarları (kapalı tavanlı/ağaçlı haritalar için en iyi açı)
## offset_scale: (x, y, z) — x/z bounds.size oranında, y metre cinsinden yükseklik
const CAM_OVERRIDES := {
	"maze_v3":      {"look": Vector3(0.0, 1.0, 2.0),   "pos": Vector3(13.0, 20.0, 20.0), "fov": 40.0},
	"embassy_v3":   {"look": Vector3(0.0, 1.0, 2.0),   "pos": Vector3(17.0, 22.0, 22.0), "fov": 38.0},
	"quantum_v3":   {"look": Vector3(0.0, 1.0, 2.0),   "pos": Vector3(15.0, 20.0, 21.0), "fov": 39.0},
	"desert_v3":    {"look": Vector3(-2.0, 1.0, 4.0),  "pos": Vector3(17.0, 22.0, 25.0), "fov": 38.0},
	"desert_v3_1":  {"look": Vector3(0.0, 1.0, 2.0),   "pos": Vector3(18.0, 22.0, 24.0), "fov": 38.0},
	"forest_v3":    {"look": Vector3(0.0, 1.0, 2.0),   "pos": Vector3(18.0, 23.0, 23.0), "fov": 38.0},
	"forest_v3_1":  {"look": Vector3(0.0, 1.0, 0.0),   "pos": Vector3(18.0, 22.0, 22.0), "fov": 38.0},
	"hospital_v3":  {"look": Vector3(0.0, 1.0, 2.0),   "pos": Vector3(13.0, 19.0, 18.0), "fov": 40.0},
	"subway_v3":    {"look": Vector3(0.0, 1.0, 5.0),   "pos": Vector3(14.0, 18.0, 21.0), "fov": 40.0},
	"warehouse_v3": {"look": Vector3(0.0, 1.0, 2.0),   "pos": Vector3(15.0, 20.0, 21.0), "fov": 39.0},
	"port_v3":      {"look": Vector3(0.0, 1.4, 2.0),   "pos": Vector3(20.0, 24.0, 26.0), "fov": 38.0},
}

var _maps: Array = []
var _idx := 0
var _stage := 0   # 0: load next, 1..5: wait frames, 6: capture
var _world: Node3D
var _env_node: WorldEnvironment
var _cam: Camera3D
var _current_model: Node3D
var _key_light: DirectionalLight3D
var _fill_light: DirectionalLight3D


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	get_root().size = Vector2i(IMG_W, IMG_H)
	get_root().msaa_3d = Viewport.MSAA_4X

	_world = Node3D.new()
	get_root().add_child(_world)

	_env_node = WorldEnvironment.new()
	_env_node.environment = Environment.new()
	_world.add_child(_env_node)

	# Sinematik gece ana ışığı (düşük yoğunluklu ay ışığı)
	_key_light = DirectionalLight3D.new()
	_key_light.rotation_degrees = Vector3(-52.0, 38.0, 0.0)
	_key_light.light_color = Color(0.76, 0.86, 1.0)
	_key_light.light_energy = 0.34
	_key_light.shadow_enabled = true
	_key_light.directional_shadow_max_distance = 160.0
	_world.add_child(_key_light)

	# Sıcak düşük ters dolgu ışığı (gölgeleri tamamen boğmadan derinlik verir)
	_fill_light = DirectionalLight3D.new()
	_fill_light.rotation_degrees = Vector3(-32.0, -145.0, 0.0)
	_fill_light.light_color = Color(1.0, 0.76, 0.50)
	_fill_light.light_energy = 0.15
	_fill_light.shadow_enabled = false
	_world.add_child(_fill_light)

	_cam = Camera3D.new()
	_cam.far = 350.0
	_world.add_child(_cam)
	_cam.make_current()

	var filter_id := ""
	var uargs := OS.get_cmdline_user_args()
	if uargs.size() > 0:
		filter_id = uargs[0]

	for m: Dictionary in NetworkManagerScript.MAPS:
		if filter_id.is_empty() or String(m["id"]) == filter_id:
			_maps.append(m)

	print("[MapPreview] %d harita render edilecek -> %s" % [_maps.size(), OUT_DIR])


func _process(_delta: float) -> bool:
	if _idx >= _maps.size():
		print("[MapPreview] Tamamlandı.")
		return true

	if _stage == 0:
		_load_map(_maps[_idx])
		_stage = 1
		return false

	_stage += 1
	if _stage < 8:
		return false

	var m: Dictionary = _maps[_idx]
	var id := String(m["id"])
	var img := get_root().get_texture().get_image()
	var out_path := "%s/%s.png" % [OUT_DIR, id]
	var err := img.save_png(out_path)
	print("[MapPreview] [%d/%d] %s -> %s (err=%d)" % [_idx + 1, _maps.size(), id, out_path, err])

	_idx += 1
	_stage = 0
	return false


func _load_map(m: Dictionary) -> void:
	if _current_model != null:
		_current_model.queue_free()
		_current_model = null

	var id := String(m["id"])
	var glb_path := String(m.get("glb", ""))
	var packed := load(glb_path) as PackedScene
	if packed == null:
		push_error("[MapPreview] Yüklenemedi: %s" % glb_path)
		return

	_current_model = packed.instantiate()
	_world.add_child(_current_model)
	_hide_nodes(_current_model, m.get("hide_meshes", []))
	_apply_preview_env(id)

	var bounds := _compute_bounds(_current_model)
	var center := bounds.get_center()
	var sz := bounds.size

	if CAM_OVERRIDES.has(id):
		var ov: Dictionary = CAM_OVERRIDES[id]
		var look_pt: Vector3 = ov["look"]
		var cam_pos: Vector3 = ov["pos"]
		_cam.fov = float(ov.get("fov", 44.0))
		_cam.look_at_from_position(cam_pos, look_pt)
	else:
		var span := maxf(sz.x, sz.z)
		var cam_pos := Vector3(center.x + sz.x * 0.24, maxf(18.0, span * 0.30), center.z + sz.z * 0.34)
		_cam.fov = 44.0
		_cam.look_at_from_position(cam_pos, Vector3(center.x, 1.4, center.z))


func _apply_preview_env(map_id: String) -> void:
	var env := _env_node.environment
	var theme: Dictionary = SceneLightingScript.MAP_THEMES.get(map_id, {})
	var amb: Color = theme.get("ambient", Color(0.10, 0.125, 0.22))
	var fog_col: Color = theme.get("fog", Color(0.035, 0.05, 0.10))

	env.background_mode = Environment.BG_COLOR
	env.background_color = fog_col.darkened(0.45)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = amb.lightened(0.06)
	env.ambient_light_energy = 0.85

	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 0.95
	env.tonemap_white = 6.0

	env.glow_enabled = true
	env.glow_intensity = 0.72
	env.glow_bloom = 0.16
	env.glow_hdr_threshold = 0.95

	env.fog_enabled = true
	env.fog_light_color = fog_col
	env.fog_density = 0.0055
	env.fog_sky_affect = 0.0

	env.adjustment_enabled = true
	env.adjustment_brightness = 0.92
	env.adjustment_contrast = 1.14
	env.adjustment_saturation = 1.06


func _hide_nodes(n: Node, extra: Array) -> void:
	var nm := String(n.name)
	if n is Node3D:
		for kw in HIDDEN_KEYWORDS:
			if nm.contains(kw):
				(n as Node3D).visible = false
				break
		for kw in extra:
			if nm.contains(String(kw)):
				(n as Node3D).visible = false
				break
	for c in n.get_children():
		_hide_nodes(c, extra)


func _compute_bounds(n: Node) -> AABB:
	var out := AABB()
	var first := true
	for mi: MeshInstance3D in n.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null or not mi.visible:
			continue
		var b: AABB = mi.global_transform * mi.get_aabb()
		out = b if first else out.merge(b)
		first = false
	return out
