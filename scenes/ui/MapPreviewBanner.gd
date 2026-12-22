extends VBoxContainer
## ODA KUR harita seçimi: üstte seçili haritanın büyük resmi, altta bütün haritalar küçük resim olarak hep açık.
## Resimler önceden çizilmiş karaktersiz önizlemeler (res://assets/ui/map_previews/<id>.png).

signal map_selected(index: int)

const MAP_THUMB := preload("res://scenes/ui/MapThumb.gd")
const PHOTO_MIN_H := 300.0
const THUMB_H := 84.0
const COLUMNS := 6

var selected: int = 0

var _photo: TextureRect
var _photo_tween: Tween
var _name_lbl: Label
var _cap_lbl: Label
var _thumbs: Array[MAP_THUMB] = []


func _init() -> void:
	add_theme_constant_override("separation", 10)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL


func _ready() -> void:
	_build_photo()
	_build_grid()
	_refresh_view(false)


func select(index: int, emit := false) -> void:
	var count := NetworkManager.MAPS.size()
	if count <= 0:
		return
	var next := posmod(index, count)
	var changed := next != selected
	selected = next
	if is_node_ready():
		_refresh_view(changed)
	if emit:
		map_selected.emit(selected)


## Salt okunur (lobide oda sahibi olmayanlar): küçük resimler tıklanmaz
func set_disabled(value: bool) -> void:
	for th in _thumbs:
		th.disabled = value
		th.mouse_filter = Control.MOUSE_FILTER_IGNORE if value else Control.MOUSE_FILTER_STOP


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		_refresh_view(false)


func _build_photo() -> void:
	var root := Control.new()
	root.custom_minimum_size = Vector2(0, PHOTO_MIN_H)
	root.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.clip_contents = true
	add_child(root)

	_photo = TextureRect.new()
	_photo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_photo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_photo.self_modulate = Color(1.3, 1.3, 1.3)   # gece sahneleri panelde koyu kalıyordu
	root.add_child(_photo)
	_photo.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	# Ad okunsun diye alt kenar koyulaşır
	var grad := Gradient.new()
	grad.colors = PackedColorArray([Color(0, 0, 0, 0), Color(0.03, 0.04, 0.055, 0.9)])
	var gtex := GradientTexture2D.new()
	gtex.gradient = grad
	gtex.width = 4
	gtex.height = 128
	gtex.fill_from = Vector2(0.5, 0.0)
	gtex.fill_to = Vector2(0.5, 1.0)
	var shade := TextureRect.new()
	shade.texture = gtex
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	root.add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	shade.offset_top = -130

	var row := HBoxContainer.new()
	root.add_child(row)
	row.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	row.offset_left = 24
	row.offset_right = -24
	row.offset_top = -62
	row.offset_bottom = -14
	_name_lbl = UITheme.label("", 32, UITheme.TEXT, UITheme.font_bold)
	_name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_lbl.size_flags_vertical = Control.SIZE_SHRINK_END
	_name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(_name_lbl)
	_cap_lbl = UITheme.label("", 18, UITheme.TEXT_DIM, UITheme.font_caps)
	_cap_lbl.size_flags_vertical = Control.SIZE_SHRINK_END
	row.add_child(_cap_lbl)


func _build_grid() -> void:
	var grid := GridContainer.new()
	grid.columns = COLUMNS
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	add_child(grid)
	for i in NetworkManager.MAPS.size():
		var m: Dictionary = NetworkManager.MAPS[i]
		var t := MAP_THUMB.new()
		t.setup(String(m["id"]), String(m["name"]), THUMB_H)
		t.pressed.connect(func() -> void: select(i, true))
		grid.add_child(t)
		_thumbs.append(t)


func _refresh_view(animate: bool) -> void:
	if NetworkManager.MAPS.is_empty():
		return
	var m: Dictionary = NetworkManager.MAPS[selected]
	_name_lbl.text = String(m["name"])
	_cap_lbl.text = tr("EN FAZLA %s") % NetworkManager.get_format_text(int(m.get("max_team", 5)))
	_photo.texture = MAP_THUMB.full_texture(String(m["id"]))
	if _photo_tween and _photo_tween.is_valid():
		_photo_tween.kill()
	_photo.modulate.a = 1.0
	if animate:
		_photo.modulate.a = 0.25
		_photo_tween = create_tween()
		_photo_tween.tween_property(_photo, "modulate:a", 1.0, 0.22).set_ease(Tween.EASE_OUT)
	for i in _thumbs.size():
		_thumbs[i].set_on(i == selected)
