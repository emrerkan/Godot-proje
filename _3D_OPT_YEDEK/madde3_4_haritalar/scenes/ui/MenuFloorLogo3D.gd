## MenuFloorLogo3D.gd — Ana menü (yeni tasarım) için tam 1080p MSAA 4X keskinlikte,
## gerçek 3D ekstrüzyonlu (TextMesh) ve zemine yarı gömülü TACTICAL / DARK logosu.
## Gerçek PBR fırçalanmış çelik, yanık ve kan sıçraması dokuları + 3D rim ışığı + fare feneri
## ile Labirent v3 çelik ızgara zeminiyle aynı görsel kalitede bütünleşir.

extends "res://scenes/ui/SharpViewport.gd"

const FLOOR_LOGO_SHADER := preload("res://scenes/ui/MenuFloorLogo.gdshader")
const STEEL_DIFFUSE := preload("res://asset model/haritalar/Map0_Labirent_v3/textures/hospital_brushed_steel_1k_Diffuse.png")
const STEEL_ARM := preload("res://asset model/haritalar/Map0_Labirent_v3/textures/hospital_brushed_steel_1k_arm.png")
const STEEL_NORMAL := preload("res://asset model/haritalar/Map0_Labirent_v3/textures/hospital_brushed_steel_1k_nor_gl.png")
const BLOOD_DECAL := preload("res://asset model/haritalar/Map0_Labirent_v3/textures/decal_blood_trail_Diffuse.png")
const SCORCH_DECAL := preload("res://asset model/haritalar/Map0_Labirent_v3/textures/decal_scorch_crater_Diffuse.png")

const FLOOR_LOGO_POS := Vector3(-6.95, 0.0, -4.35)

var _vp: SubViewport
var _cam: Camera3D
var _mouse_light: SpotLight3D
var _mouse_target := FLOOR_LOGO_POS
var _active := true


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	_vp = viewport
	_vp.own_world_3d = true
	_vp.transparent_bg = true
	_vp.msaa_3d = Viewport.MSAA_4X
	_vp.scaling_3d_scale = 1.0

	var env_node := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.0, 0.0, 0.0, 0.0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.62, 0.74)
	env.ambient_light_energy = 0.42
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.glow_enabled = true
	env.glow_intensity = 0.42
	env.glow_bloom = 0.12
	env.set_glow_level(0, 0.0)
	env_node.environment = env
	_vp.add_child(env_node)

	# MenuBackground3D ile birebir aynı kamera perspektifi
	_cam = Camera3D.new()
	_cam.fov = 42.0
	_vp.add_child(_cam)
	_cam.look_at_from_position(Vector3(0, 11.0, 8.0), Vector3(0, 0, 0.3))

	# 3D harf yan duvarları ve metal dokusuna hacim veren soğuk üst-yan dolgu ışığı
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-42.0, -32.0, 0.0)
	rim.light_color = Color(0.84, 0.90, 1.0)
	rim.light_energy = 0.85
	rim.shadow_enabled = false
	_vp.add_child(rim)

	# MenuBackground3D ile birebir eşleşen fare el feneri
	_mouse_light = SpotLight3D.new()
	_mouse_light.light_color = UITheme.ACCENT
	_mouse_light.light_energy = 24.0
	_mouse_light.spot_range = 24.0
	_mouse_light.spot_angle = 17.0
	_mouse_light.spot_attenuation = 0.8
	_mouse_light.shadow_enabled = false
	_vp.add_child(_mouse_light)

	_build_3d_letters()
	set_logo_active(_active)


func _build_3d_letters() -> void:
	var root := Node3D.new()
	root.position = FLOOR_LOGO_POS
	_vp.add_child(root)

	# Bahnschrift ve Segoe UI değişken (variable) fontları kendi içinde kesişen konturlara sahip olduğu için
	# TextMesh'te "Convex decomposing failed" hatası verir (C ve R düşer). Statik TrueType font (Arial Bold / Arial Black)
	# ve varsayılan curve_step (0.5) tüm harflerde sıfır hatayla temiz 3D geometri üretir.
	var tac_base := SystemFont.new()
	tac_base.font_names = PackedStringArray(["Arial", "Verdana", "Liberation Sans", "DejaVu Sans"])
	tac_base.font_weight = 700
	tac_base.fallbacks = [UITheme.font_regular]

	var tac_font := FontVariation.new()
	tac_font.base_font = tac_base
	tac_font.spacing_glyph = 12

	var tac_mesh := TextMesh.new()
	tac_mesh.text = "TACTICAL"
	tac_mesh.font = tac_font
	tac_mesh.font_size = 78
	tac_mesh.pixel_size = 0.0112
	tac_mesh.depth = 0.14
	tac_mesh.curve_step = 0.5
	tac_mesh.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tac_mesh.vertical_alignment = VERTICAL_ALIGNMENT_CENTER

	var tac_inst := MeshInstance3D.new()
	tac_inst.mesh = tac_mesh
	tac_inst.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	tac_inst.position = Vector3(0.0, 0.035, -0.76)  # yarısı zemine gömülü (y = -0.035 .. +0.105)
	tac_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	tac_inst.material_override = _make_logo_mat(Color(0.88, 0.92, 0.98), Color(0.28, 0.33, 0.40))
	root.add_child(tac_inst)

	# Alt satır: DARK (statik TrueType Arial Black — kesişen kontur yok, tüm harfler eksiksiz)
	var dark_base := SystemFont.new()
	dark_base.font_names = PackedStringArray(["Arial Black", "Impact", "Arial", "Verdana", "DejaVu Sans"])
	dark_base.font_weight = 900
	dark_base.fallbacks = [UITheme.font_regular]

	var dark_font := FontVariation.new()
	dark_font.base_font = dark_base
	dark_font.spacing_glyph = 16

	var dark_mesh := TextMesh.new()
	dark_mesh.text = "DARK"
	dark_mesh.font = dark_font
	dark_mesh.font_size = 138
	dark_mesh.pixel_size = 0.0112
	dark_mesh.depth = 0.18
	dark_mesh.curve_step = 0.5
	dark_mesh.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	dark_mesh.vertical_alignment = VERTICAL_ALIGNMENT_CENTER

	var dark_inst := MeshInstance3D.new()
	dark_inst.mesh = dark_mesh
	dark_inst.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	dark_inst.position = Vector3(0.0, 0.045, 0.40)  # yarısı zemine gömülü (y = -0.045 .. +0.135)
	dark_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	dark_inst.material_override = _make_logo_mat(Color(1.0, 0.66, 0.20), Color(0.42, 0.22, 0.05))
	root.add_child(dark_inst)


func _make_logo_mat(top_tint: Color, side_tint: Color) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = FLOOR_LOGO_SHADER
	mat.set_shader_parameter("base_tint", top_tint)
	mat.set_shader_parameter("side_tint", side_tint)
	mat.set_shader_parameter("logo_origin", FLOOR_LOGO_POS)
	mat.set_shader_parameter("metal_albedo", STEEL_DIFFUSE)
	mat.set_shader_parameter("metal_arm", STEEL_ARM)
	mat.set_shader_parameter("metal_normal", STEEL_NORMAL)
	mat.set_shader_parameter("blood_tex", BLOOD_DECAL)
	mat.set_shader_parameter("scorch_tex", SCORCH_DECAL)
	return mat


func set_logo_active(enabled: bool) -> void:
	_active = enabled
	visible = enabled
	if _vp:
		_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS if enabled else SubViewport.UPDATE_DISABLED


func _process(delta: float) -> void:
	super(delta)
	if not _active or not visible or _cam == null:
		return
	var mp := to_viewport(get_local_mouse_position())
	var from := _cam.project_ray_origin(mp)
	var dir := _cam.project_ray_normal(mp)
	if absf(dir.y) > 0.001:
		var hit := from + dir * (-from.y / dir.y)
		_mouse_target = _mouse_target.lerp(hit, 1.0 - exp(-6.0 * delta))
	_mouse_light.position = _mouse_target + Vector3(0, 8.0, 2.5)
	_mouse_light.look_at(_mouse_target, Vector3.UP)
