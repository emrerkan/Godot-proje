extends Button
## Küçük harita resmi düğmesi: resim + kısa ad, seçiliyken beyaz çerçeve ve beyaz ad şeridi.
## ODA KUR harita seçimi (MapPreviewBanner) ve ODALAR harita filtresi kullanır; ayrıca harita resmi önbelleği.
## Kullanım: var t = MAP_THUMB.new(); t.setup(harita_id, ad, 84.0); t.set_on(true)

const PREVIEW_DIR := "res://assets/ui/map_previews"
const THUMB_SIZE := Vector2i(320, 180)
## Dar düğmeye sığan adlar (tam ad ipucunda yazar); yeni haritada yoksa tam ad kullanılır
const SHORT_NAMES := {
	"maze_v3": "Labirent", "embassy_v3": "Elçilik", "quantum_v3": "Kuantum", "desert_v3": "Uçak Enkazı",
	"desert_v3_1": "Çöl Karakolu", "forest_v3": "Radar Üssü", "forest_v3_1": "Kereste", "hospital_v3": "Hastane",
	"subway_v3": "Metro", "warehouse_v3": "Depo", "port_v3": "Liman",
}
# Önizlemeler koyu gece sahneleri → küçükken seçilsin diye parlatılır
const TINT := Color(1.45, 1.45, 1.45)
const TINT_LIT := Color(1.9, 1.9, 1.9)

static var _full: Dictionary = {}     # harita id → Texture2D (yoksa null)
static var _small: Dictionary = {}    # harita id → Texture2D

var on := false
var _img: TextureRect
var _shade: ColorRect
var _lbl: Label
var _frame: Panel


## Büyük önizleme resmi
static func full_texture(map_id: String) -> Texture2D:
	if not _full.has(map_id):
		var path := "%s/%s.png" % [PREVIEW_DIR, map_id]
		_full[map_id] = load(path) as Texture2D if ResourceLoader.exists(path) else null
	return _full[map_id]


## Küçültülmüş resim: kaynak 1152 px ve mipmap'siz, doğrudan küçük çizilince tırtıklı görünüyor
static func small_texture(map_id: String) -> Texture2D:
	if not _small.has(map_id):
		var tex := full_texture(map_id)
		var img: Image = tex.get_image() if tex != null else null
		if img == null or img.is_empty() or (img.is_compressed() and img.decompress() != OK):
			_small[map_id] = tex
		else:
			img.resize(THUMB_SIZE.x, THUMB_SIZE.y, Image.INTERPOLATE_TRILINEAR)
			img.generate_mipmaps()
			_small[map_id] = ImageTexture.create_from_image(img)
	return _small[map_id]


func setup(map_id: String, full_name: String, height: float, font_size: int = 15) -> void:
	tooltip_text = full_name
	focus_mode = Control.FOCUS_NONE
	clip_contents = true
	custom_minimum_size = Vector2(0, height)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	for s: String in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		add_theme_stylebox_override(s, StyleBoxEmpty.new())

	_img = TextureRect.new()
	_img.texture = small_texture(map_id)
	_img.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_add_layer(_img, Control.PRESET_FULL_RECT)

	var strip := float(font_size) + 9.0
	_shade = ColorRect.new()
	_add_layer(_shade, Control.PRESET_BOTTOM_WIDE)
	_shade.offset_top = -strip

	_lbl = UITheme.label(SHORT_NAMES.get(map_id, full_name), font_size, UITheme.TEXT, UITheme.font_bold)
	_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_lbl.clip_text = true
	_add_layer(_lbl, Control.PRESET_BOTTOM_WIDE)
	_lbl.offset_top = -strip

	_frame = Panel.new()
	_add_layer(_frame, Control.PRESET_FULL_RECT)
	mouse_entered.connect(_refresh)
	mouse_exited.connect(_refresh)
	_refresh()


func set_on(value: bool) -> void:
	if on != value:
		on = value
		_refresh()


func _add_layer(c: Control, preset: Control.LayoutPreset) -> void:
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(c)
	c.set_anchors_and_offsets_preset(preset)


func _refresh() -> void:
	var hover := is_hovered()
	_img.self_modulate = TINT_LIT if on or hover else TINT
	_shade.color = Color(0.92, 0.94, 0.95) if on else Color(0.03, 0.04, 0.055, 0.78)
	_lbl.add_theme_color_override("font_color", UITheme.BG if on else UITheme.TEXT)
	var edge := Color.WHITE if on else (Color(1, 1, 1, 0.7) if hover else Color(1, 1, 1, 0.16))
	_frame.add_theme_stylebox_override("panel", UITheme.style(Color.TRANSPARENT, 0, edge, 2 if on else 1))
