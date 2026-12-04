## WelcomeBack.gd — "Tekrar hoş geldin" diyaloğu (Clash of Clans'taki "Welcome back, Chief" gibi).
## Solda 3D karakter (asset model/hosgeldin-ekrani/karakter_godot.glb), sağda konuşma paneli.
## Her tıklamada sıradaki repliğe geçer (yazı daktilo gibi akar; akarken tıklamak repliği tamamlar),
## son replikten sonra tıklayınca kapanır. ESC her an kapatır.
## MainMenu._ready ekler; şimdilik oyun her açıldığında bir kez gösterilir (maçtan menüye dönüşte tekrar çıkmaz).
## Kullanım: `if WELCOME_BACK.should_show(): add_child(WELCOME_BACK.new())`
##
## Model notu: orijinal Tripo GLB (EXT_meshopt_compression) Godot'da açılmaz → tools/decode_meshopt.py ile çözülmüş
## `karakter_godot.glb` kullanılır, orijinal `kaynak/` altında (.gdignore). Model içe aktarılmamışsa
## (editör henüz görmediyse) GLTFDocument ile çalışma anında yüklenir; o da olmazsa panel modelsiz açılır.

extends Control

const SHARP_VIEWPORT := preload("res://scenes/ui/SharpViewport.gd")
const SFX := preload("res://scenes/audio/Sfx.gd")
const BLUR_BACKDROP := preload("res://scenes/ui/BlurBackdrop.gdshader")
const LOADING := preload("res://scenes/ui/LoadingScreen.gd")

const MODEL_PATH := "res://asset model/hosgeldin-ekrani/karakter_godot.glb"

## Replikler sırayla gösterilir (İngilizceleri LangEN.STRINGS'te)
const LINES: Array[String] = [
	"Bir dakika... Sen de kimsin?",
	"Komutan? Sen misin? Sen Antalya'ya gittiğinden beri...",
	"Sensüzlüüükkkk bir hançeeerrr",
	"Tekrardan hoş geldin usta.",
]

const CHARS_PER_SEC := 38.0
const MODEL_VIEW_SIZE := Vector2(460, 520)
const MODEL_HEIGHT := 1.0           # model bu yüksekliğe ölçeklenir (kamera buna göre ayarlı)
const MODEL_BASE_YAW := deg_to_rad(-70.0)  # GLB yüzü +X'e bakıyor → kameraya hafif 3/4 (panele doğru) çevir

static var _shown_this_session := false
static var _preloaded_model: PackedScene = null   # Main.gd yükleme ekranında doldurur

var _index := -1
var _text_lbl: Label
var _hint_lbl: Label
var _counter_lbl: Label
var _type_tween: Tween
var _blur_mat: ShaderMaterial
var _content: Control
var _opened := false
var _closing := false

# 3D
var _view: TextureRect             # SharpViewport
var _pivot: Node3D                 # modelin döndüğü düğüm
var _model_loading := false
var _time := 0.0


## Oyun açıldıktan sonra ilk menü girişinde true (bir kez)
static func should_show() -> bool:
	return not _shown_this_session


## Main.gd açılış yükleme ekranında modeli önceden yükleyip buraya bırakır
static func set_preloaded_model(ps: PackedScene) -> void:
	_preloaded_model = ps


func _init() -> void:
	_shown_this_session = true


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE   # model yüklenene kadar görünmez ve tıklamayı engellemez
	_build()
	_content.modulate.a = 0.0
	_start_model_load()


# ─────────────────────────────────────────────
#  Yerleşim
# ─────────────────────────────────────────────

func _build() -> void:
	# Bulanık arka plan (menünün geri kalanı tıklanamaz)
	var blur := ColorRect.new()
	blur.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	blur.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_blur_mat = ShaderMaterial.new()
	_blur_mat.shader = BLUR_BACKDROP
	_blur_mat.set_shader_parameter("amount", 0.0)
	blur.material = _blur_mat
	add_child(blur)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	# [3D karakter][konuşma paneli] — alttan hizalı, karakter panelin solundan taşar (CoC düzeni)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", -40)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(row)
	_content = row

	_view = SHARP_VIEWPORT.new()
	_view.custom_minimum_size = MODEL_VIEW_SIZE
	_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_view.size_flags_vertical = Control.SIZE_SHRINK_END
	row.add_child(_view)
	_build_3d_scene()

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(820, 300)
	card.size_flags_vertical = Control.SIZE_SHRINK_END
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var st := UITheme.style(UITheme.SURFACE_2, UITheme.RADIUS, UITheme.BORDER, 1, 56, 40)
	st.shadow_color = Color(0, 0, 0, 0.5)
	st.shadow_size = 40
	card.add_theme_stylebox_override("panel", st)
	UITheme.add_brackets(card)
	row.add_child(card)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 22)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(box)

	var head := HBoxContainer.new()
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(head)
	var title := UITheme.label("TEKRAR HOŞ GELDİN", 20, UITheme.ACCENT, UITheme.font_caps)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	_counter_lbl = UITheme.label("", 20, UITheme.TEXT_DIM, UITheme.font_mono)
	_counter_lbl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	head.add_child(_counter_lbl)

	_text_lbl = UITheme.label("", 36, UITheme.TEXT, UITheme.font_bold)
	_text_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text_lbl.custom_minimum_size = Vector2(700, 140)
	_text_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_text_lbl.visible_characters_behavior = TextServer.VC_CHARS_AFTER_SHAPING  # satır kırılımı baştan sabit, kelime zıplamaz
	box.add_child(_text_lbl)

	_hint_lbl = UITheme.label("", 18, UITheme.TEXT_DIM, UITheme.font_caps)
	_hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	box.add_child(_hint_lbl)


func _build_3d_scene() -> void:
	var vp: SubViewport = _view.get("viewport")
	vp.own_world_3d = true        # menü arka planının dünyasıyla karışmasın
	vp.transparent_bg = true
	vp.msaa_3d = Viewport.MSAA_4X

	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_CLEAR_COLOR
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.55, 0.6, 0.68)
	e.ambient_light_energy = 0.45
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = e
	vp.add_child(env)

	# Ana ışık: sıcak, ön-sol üstten (el feneri/sodyum lamba havası); dolgu: soğuk, sağdan; arka kontur
	var key := DirectionalLight3D.new()
	key.light_color = Color(1.0, 0.88, 0.72)
	key.light_energy = 1.2
	key.rotation_degrees = Vector3(-30, -35, 0)
	vp.add_child(key)
	var fill := DirectionalLight3D.new()
	fill.light_color = Color(0.6, 0.72, 0.95)
	fill.light_energy = 0.45
	fill.rotation_degrees = Vector3(-10, 55, 0)
	vp.add_child(fill)
	var rim := DirectionalLight3D.new()
	rim.light_color = Color(1, 1, 1)
	rim.light_energy = 0.85
	rim.rotation_degrees = Vector3(-20, 170, 0)
	vp.add_child(rim)

	_pivot = Node3D.new()
	vp.add_child(_pivot)

	# Kamera +Z'den modele bakar
	var cam := Camera3D.new()
	cam.fov = 30.0
	cam.near = 0.05
	cam.far = 20.0
	cam.position = Vector3(0, 0.05, 2.25)
	vp.add_child(cam)
	cam.current = true


# ─────────────────────────────────────────────
#  Model yükleme (menüyü dondurmasın diye arka planda)
# ─────────────────────────────────────────────

func _start_model_load() -> void:
	if _preloaded_model != null:
		var ps := _preloaded_model
		_preloaded_model = null
		_place_model(ps.instantiate() as Node3D)
		return
	if ResourceLoader.exists(MODEL_PATH):
		if ResourceLoader.load_threaded_request(MODEL_PATH) == OK:
			_model_loading = true
			return
	_load_model_runtime()


func _poll_model_load() -> void:
	var st := ResourceLoader.load_threaded_get_status(MODEL_PATH)
	if st == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		return
	_model_loading = false
	if st == ResourceLoader.THREAD_LOAD_LOADED:
		var ps := ResourceLoader.load_threaded_get(MODEL_PATH) as PackedScene
		if ps:
			_place_model(ps.instantiate() as Node3D)
			return
	_load_model_runtime()


## İçe aktarılmamış GLB'yi doğrudan dosyadan oku (editör dosyayı henüz görmediyse)
func _load_model_runtime() -> void:
	var abs_path := ProjectSettings.globalize_path(MODEL_PATH)
	if not FileAccess.file_exists(abs_path):
		push_warning("WelcomeBack: model bulunamadı: %s" % MODEL_PATH)
		_open()
		return
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(abs_path, state) != OK:
		push_warning("WelcomeBack: model okunamadı: %s" % MODEL_PATH)
		_open()
		return
	_place_model(doc.generate_scene(state) as Node3D)


## Modeli MODEL_HEIGHT yüksekliğe ölçekleyip merkezler; ilk karesi çizilince yazıyla eşzamanlı açar
func _place_model(model: Node3D) -> void:
	if model == null or not is_instance_valid(_pivot):
		_open()
		return
	_pivot.add_child(model)
	var box := _mesh_bounds(model)
	if box.size.y > 0.0001:
		var s := MODEL_HEIGHT / box.size.y
		model.scale = Vector3.ONE * s
		model.rotation.y = MODEL_BASE_YAW
		var center_local := box.get_center() * s
		model.position = -center_local.rotated(Vector3.UP, MODEL_BASE_YAW)
	# Yükleme perdesi hâlâ açıksa perdenin arkasına hazır yerleş (menü araya girmesin),
	# perde açılmaya başladığı an yazıyı başlat
	if not is_inside_tree():
		return
	if LOADING.is_open(get_tree()):
		_blur_mat.set_shader_parameter("amount", 1.0)
		_content.modulate.a = 1.0
		mouse_filter = Control.MOUSE_FILTER_STOP
		while is_inside_tree() and LOADING.is_open(get_tree()):
			await get_tree().process_frame
		if is_inside_tree():
			_open(true)
		return
	# SubViewport'un modeli en az bir kare çizmesini bekle → yazı ve model aynı anda belirsin
	await get_tree().process_frame
	if not is_inside_tree():
		return
	await get_tree().process_frame
	if is_inside_tree():
		_open(false)


func _mesh_bounds(root: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null:
			continue
		var a: AABB = mi.global_transform * mi.mesh.get_aabb()
		if first:
			box = a
			first = false
		else:
			box = box.merge(a)
	return box


# ─────────────────────────────────────────────
#  Akış
# ─────────────────────────────────────────────

func _open(already_visible: bool = false) -> void:
	if _opened or _closing:
		return
	_opened = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	if not already_visible:
		_content.modulate.a = 0.0
		var tw := create_tween().set_parallel(true)
		tw.tween_method(func(v: float) -> void: _blur_mat.set_shader_parameter("amount", v), 0.0, 1.0, 0.25)
		tw.tween_property(_content, "modulate:a", 1.0, 0.25)
		if is_instance_valid(_pivot):
			_pivot.scale = Vector3.ONE * 0.85
			tw.tween_property(_pivot, "scale", Vector3.ONE, 0.35) \
				.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_next()


func _next() -> void:
	# Replik hâlâ akıyorsa önce tamamla
	if _type_tween and _type_tween.is_running():
		_type_tween.kill()
		_text_lbl.visible_ratio = 1.0
		return
	_index += 1
	if _index >= LINES.size():
		_close()
		return
	_text_lbl.text = LINES[_index]
	_text_lbl.visible_ratio = 0.0
	_counter_lbl.text = "%d/%d" % [_index + 1, LINES.size()]
	_hint_lbl.text = "Kapatmak için tıkla" if _index == LINES.size() - 1 else "Devam etmek için tıkla"
	var dur := maxf(0.25, float(tr(LINES[_index]).length()) / CHARS_PER_SEC)
	_type_tween = create_tween()
	_type_tween.tween_property(_text_lbl, "visible_ratio", 1.0, dur)
	# Karakter her replikte hafifçe "konuşur" gibi zıplar
	if is_instance_valid(_pivot):
		var t := create_tween()
		t.tween_property(_pivot, "position:y", 0.03, 0.09).set_ease(Tween.EASE_OUT)
		t.tween_property(_pivot, "position:y", 0.0, 0.16).set_ease(Tween.EASE_IN)


func _close() -> void:
	if _closing:
		return
	_closing = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tw := create_tween().set_parallel(true)
	tw.tween_method(func(v: float) -> void: _blur_mat.set_shader_parameter("amount", v), 1.0, 0.0, 0.2)
	tw.tween_property(_content, "modulate:a", 0.0, 0.18)
	tw.chain().tween_callback(queue_free)


func _gui_input(event: InputEvent) -> void:
	if not _opened or _closing:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		SFX.play_ui(get_tree(), "ui_click", -8.0)
		_next()
		accept_event()


func _unhandled_input(event: InputEvent) -> void:
	if not _opened or _closing:
		return
	if event.is_action_pressed("ui_cancel"):
		_close()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_accept"):
		_next()
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if _model_loading:
		_poll_model_load()
	_time += delta
	if is_instance_valid(_pivot):
		# Hafif nefes/salınım + fareye doğru çok az dönüş
		var mx := clampf((get_local_mouse_position().x / maxf(size.x, 1.0)) - 0.5, -0.5, 0.5)
		var target_yaw := sin(_time * 0.6) * 0.12 + mx * 0.35
		_pivot.rotation.y = lerpf(_pivot.rotation.y, target_yaw, minf(1.0, delta * 4.0))
		_pivot.rotation.x = sin(_time * 1.1) * 0.015
