## MapPreviewBanner.gd — Oda Kur paneli için sinematik harita önizleme banner'ı (Alternatif 2).
## Önceden render edilmiş karaktersiz harita görsellerini (res://assets/ui/map_previews/<id>.png) gösterir;
## sol/sağ oklar, nokta şeridi ve açılır 11 haritalı küçük görsel çekmecesi ile tek tıkla seçim sağlar.
extends VBoxContainer

signal map_selected(index: int)
signal drawer_toggled(open: bool)

const PREVIEW_DIR := "res://assets/ui/map_previews"
const BANNER_HEIGHT := 185.0

var selected: int = 0

var _textures: Array[Texture2D] = []
var _photo: TextureRect
var _photo_tween: Tween
var _name_lbl: Label
var _cap_lbl: Label
var _index_lbl: Label
var _dots: Array[Button] = []
var _drawer_btn: Button
var _drawer_panel: PanelContainer
var _thumb_cards: Array[PanelContainer] = []


func _init() -> void:
	add_theme_constant_override("separation", 8)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL


func _ready() -> void:
	_load_textures()
	_build_banner()
	_build_controls_bar()
	_build_drawer()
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


func set_drawer_open(open: bool) -> void:
	if _drawer_panel == null:
		return
	_drawer_panel.visible = open
	if _drawer_btn != null:
		var count := NetworkManager.MAPS.size()
		_drawer_btn.text = (tr("HARİTALARI GİZLE ▴") if open else tr("TÜM HARİTALAR (%d) ▾") % count)
	drawer_toggled.emit(open)


func _load_textures() -> void:
	_textures.clear()
	for m: Dictionary in NetworkManager.MAPS:
		var id := String(m["id"])
		var path := "%s/%s.png" % [PREVIEW_DIR, id]
		var tex: Texture2D = null
		if ResourceLoader.exists(path):
			tex = load(path) as Texture2D
		elif FileAccess.file_exists(path):
			var img := Image.load_from_file(ProjectSettings.globalize_path(path))
			if img != null and not img.is_empty():
				tex = ImageTexture.create_from_image(img)
		_textures.append(tex)


func _build_banner() -> void:
	var frame := PanelContainer.new()
	frame.custom_minimum_size = Vector2(0, BANNER_HEIGHT)
	frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	frame.clip_contents = true
	var st := UITheme.style(Color(0.03, 0.04, 0.055, 1.0), 6, UITheme.BORDER, 1, 0, 0)
	frame.add_theme_stylebox_override("panel", st)
	add_child(frame)

	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.clip_contents = true
	frame.add_child(root)

	# Harita görseli
	_photo = TextureRect.new()
	_photo.set_anchors_preset(Control.PRESET_FULL_RECT)
	_photo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_photo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_photo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_photo)

	# Okunaklılık için üst + alt koyu vinyet gradyanı
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.32, 0.62, 1.0])
	grad.colors = PackedColorArray([
		Color(0.03, 0.04, 0.055, 0.62),
		Color(0.03, 0.04, 0.055, 0.08),
		Color(0.03, 0.04, 0.055, 0.35),
		Color(0.03, 0.04, 0.055, 0.92),
	])
	var gtex := GradientTexture2D.new()
	gtex.gradient = grad
	gtex.fill_from = Vector2(0.5, 0.0)
	gtex.fill_to = Vector2(0.5, 1.0)
	gtex.height = 128
	var vignette := TextureRect.new()
	vignette.texture = gtex
	vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	vignette.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	vignette.stretch_mode = TextureRect.STRETCH_SCALE
	vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(vignette)

	# Üst + alt katmanlar: tek tam-ekran VBoxContainer (alt satırın asla kırpılmaması için)
	var overlay := VBoxContainer.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(overlay)

	# Üst rozet satırı (sol: sıra, sağ: max format)
	var top_margin := MarginContainer.new()
	top_margin.add_theme_constant_override("margin_left", 12)
	top_margin.add_theme_constant_override("margin_right", 12)
	top_margin.add_theme_constant_override("margin_top", 10)
	top_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(top_margin)

	var top_row := HBoxContainer.new()
	top_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_margin.add_child(top_row)

	var idx_badge := _make_badge(Color(1, 1, 1, 0.22))
	_index_lbl = UITheme.label("", 14, UITheme.TEXT, UITheme.font_mono)
	idx_badge.add_child(_index_lbl)
	top_row.add_child(idx_badge)

	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_row.add_child(sp)

	var cap_badge := _make_badge(Color(UITheme.ACCENT, 0.65))
	_cap_lbl = UITheme.label("", 14, UITheme.ACCENT, UITheme.font_mono)
	cap_badge.add_child(_cap_lbl)
	top_row.add_child(cap_badge)

	var mid_sp := Control.new()
	mid_sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mid_sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(mid_sp)

	# Alt bilgi satırı (sadece harita adı)
	var bot_margin := MarginContainer.new()
	bot_margin.add_theme_constant_override("margin_left", 58)
	bot_margin.add_theme_constant_override("margin_right", 58)
	bot_margin.add_theme_constant_override("margin_bottom", 12)
	bot_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(bot_margin)

	_name_lbl = UITheme.label("", 24, UITheme.TEXT, UITheme.font_bold)
	_name_lbl.clip_text = true
	_name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bot_margin.add_child(_name_lbl)

	# Sol / Sağ gezinme okları
	var prev_btn := _make_nav_btn("‹")
	prev_btn.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	prev_btn.offset_left = 10
	prev_btn.offset_right = 46
	prev_btn.offset_top = -28
	prev_btn.offset_bottom = 28
	prev_btn.pressed.connect(func() -> void: select(selected - 1, true))
	root.add_child(prev_btn)

	var next_btn := _make_nav_btn("›")
	next_btn.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	next_btn.offset_left = -46
	next_btn.offset_right = -10
	next_btn.offset_top = -28
	next_btn.offset_bottom = 28
	next_btn.pressed.connect(func() -> void: select(selected + 1, true))
	root.add_child(next_btn)


func _build_controls_bar() -> void:
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 8)
	bar.alignment = BoxContainer.ALIGNMENT_CENTER
	add_child(bar)

	var dots_row := HBoxContainer.new()
	dots_row.add_theme_constant_override("separation", 5)
	dots_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dots_row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.add_child(dots_row)

	_dots.clear()
	for i in NetworkManager.MAPS.size():
		var dot := Button.new()
		dot.focus_mode = Control.FOCUS_NONE
		dot.custom_minimum_size = Vector2(20, 8)
		dot.tooltip_text = String(NetworkManager.MAPS[i]["name"])
		dot.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		var idx := i
		dot.pressed.connect(func() -> void: select(idx, true))
		dots_row.add_child(dot)
		_dots.append(dot)

	_drawer_btn = Button.new()
	_drawer_btn.focus_mode = Control.FOCUS_NONE
	_drawer_btn.theme_type_variation = "GhostButton"
	_drawer_btn.text = tr("TÜM HARİTALAR (%d) ▾") % NetworkManager.MAPS.size()
	_drawer_btn.custom_minimum_size = Vector2(180, 30)
	_drawer_btn.add_theme_font_size_override("font_size", 14)
	_drawer_btn.add_theme_font_override("font", UITheme.font_caps)
	_drawer_btn.pressed.connect(func() -> void: set_drawer_open(not _drawer_panel.visible))
	bar.add_child(_drawer_btn)


func _build_drawer() -> void:
	_drawer_panel = PanelContainer.new()
	_drawer_panel.visible = false
	_drawer_panel.add_theme_stylebox_override("panel", UITheme.style(Color(0.035, 0.042, 0.052, 0.94), 6, UITheme.BORDER, 1, 10, 10))
	add_child(_drawer_panel)

	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_drawer_panel.add_child(grid)

	_thumb_cards.clear()
	for i in NetworkManager.MAPS.size():
		var m: Dictionary = NetworkManager.MAPS[i]
		var card := PanelContainer.new()
		card.custom_minimum_size = Vector2(0, 82)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.clip_contents = true
		grid.add_child(card)
		_thumb_cards.append(card)

		var holder := Control.new()
		holder.set_anchors_preset(Control.PRESET_FULL_RECT)
		holder.clip_contents = true
		card.add_child(holder)

		var img := TextureRect.new()
		img.set_anchors_preset(Control.PRESET_FULL_RECT)
		img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		img.texture = _textures[i] if i < _textures.size() else null
		img.mouse_filter = Control.MOUSE_FILTER_IGNORE
		holder.add_child(img)

		# Alt metin şeridi
		var shade := ColorRect.new()
		shade.color = Color(0.03, 0.04, 0.055, 0.78)
		shade.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
		shade.offset_top = -24
		shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
		holder.add_child(shade)

		var lbl := UITheme.label(String(m["name"]), 13, UITheme.TEXT, UITheme.font_bold)
		lbl.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
		lbl.offset_top = -23
		lbl.offset_left = 7
		lbl.offset_right = -7
		lbl.clip_text = true
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		holder.add_child(lbl)

		var max_t := int(m.get("max_team", 5))
		var badge := _make_badge(Color(UITheme.ACCENT, 0.5), 5, 1)
		badge.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		badge.offset_right = -5
		badge.offset_top = 5
		badge.offset_left = -46
		badge.offset_bottom = 24
		var b_lbl := UITheme.label("%dv%d" % [max_t, max_t], 11, UITheme.ACCENT, UITheme.font_mono)
		b_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		badge.add_child(b_lbl)
		holder.add_child(badge)

		# Tıklama düğmesi (şeffaf kaplama)
		var hit := Button.new()
		hit.set_anchors_preset(Control.PRESET_FULL_RECT)
		hit.flat = true
		hit.focus_mode = Control.FOCUS_NONE
		hit.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		var idx := i
		hit.pressed.connect(func() -> void:
			select(idx, true)
			set_drawer_open(false))
		holder.add_child(hit)


func _refresh_view(animate: bool) -> void:
	if NetworkManager.MAPS.is_empty():
		return
	var m: Dictionary = NetworkManager.MAPS[selected]
	var max_t := int(m.get("max_team", 5))

	_name_lbl.text = String(m["name"])
	_index_lbl.text = "%02d / %02d" % [selected + 1, NetworkManager.MAPS.size()]
	_cap_lbl.text = tr("MAX %s") % NetworkManager.get_format_text(max_t)

	var tex: Texture2D = _textures[selected] if selected < _textures.size() else null
	if animate and _photo.texture != tex:
		if _photo_tween and _photo_tween.is_valid():
			_photo_tween.kill()
		_photo.texture = tex
		_photo.modulate.a = 0.25
		_photo_tween = create_tween()
		_photo_tween.tween_property(_photo, "modulate:a", 1.0, 0.22).set_ease(Tween.EASE_OUT)
	else:
		_photo.texture = tex
		_photo.modulate.a = 1.0

	# Nokta şeridi güncelle
	for i in _dots.size():
		var active := i == selected
		var dot := _dots[i]
		dot.custom_minimum_size = Vector2(34 if active else 18, 7)
		var bg := UITheme.ACCENT if active else Color(1, 1, 1, 0.22)
		var st := UITheme.style(bg, 3, Color.TRANSPARENT, 0, 0, 0)
		var hv := UITheme.style(UITheme.ACCENT if active else Color(1, 1, 1, 0.48), 3, Color.TRANSPARENT, 0, 0, 0)
		dot.add_theme_stylebox_override("normal", st)
		dot.add_theme_stylebox_override("hover", hv)
		dot.add_theme_stylebox_override("pressed", st)

	# Çekmece kart kenarlığı güncelle
	for i in _thumb_cards.size():
		var active := i == selected
		var border_col := UITheme.ACCENT if active else Color(1, 1, 1, 0.16)
		var bw := 2 if active else 1
		_thumb_cards[i].add_theme_stylebox_override("panel", UITheme.style(Color(0.05, 0.06, 0.08, 1.0), 5, border_col, bw, 0, 0))


func _make_badge(border_col: Color, pad_x := 9, pad_y := 3) -> PanelContainer:
	var p := PanelContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_theme_stylebox_override("panel", UITheme.style(Color(0.035, 0.045, 0.06, 0.80), 4, border_col, 1, pad_x, pad_y))
	return p


func _make_nav_btn(glyph: String) -> Button:
	var b := Button.new()
	b.text = glyph
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_size_override("font_size", 26)
	var normal := UITheme.style(Color(0.04, 0.05, 0.07, 0.72), 4, Color(1, 1, 1, 0.25), 1, 0, 0)
	var hover := UITheme.style(Color(UITheme.ACCENT, 0.90), 4, UITheme.ACCENT, 1, 0, 0)
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", hover)
	b.add_theme_color_override("font_color", UITheme.TEXT)
	b.add_theme_color_override("font_hover_color", UITheme.ACCENT_TEXT)
	b.add_theme_color_override("font_pressed_color", UITheme.ACCENT_TEXT)
	return b
