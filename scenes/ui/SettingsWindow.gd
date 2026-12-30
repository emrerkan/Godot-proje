## SettingsWindow.gd — AYARLAR penceresi (GRAFİK / KONTROLLER / NİŞANGAH / SES / OYUN). Tam ekran modal, bulanık arka plan.
## Ana menü (operatör kartı → AYARLAR) ve oyun içi ESC menüsü (HUD) `preload(...).new()` ile ekler, `open()` çağırır.
## TASLAK mantığı (lobi oda ayarlarıyla aynı): kontroller sadece `_draft`'ı değiştirir; UYGULA → GameSettings'e yaz +
## kaydet + uygula; KAPAT / ✕ / ESC / dışına tıklama taslağı atar; VARSAYILAN taslağı fabrika ayarına çeker
## (NİŞANGAH sekmesinde yalnız nişangahı, diğer sekmelerde nişangah HARİÇ her şeyi).

extends Control

signal closed
signal applied

const SETTINGS := preload("res://scenes/settings/GameSettings.gd")
const BENCHMARK := preload("res://scenes/benchmark/Benchmark.gd")
const CH_DRAW := preload("res://scenes/ui/CrosshairDraw.gd")
const CH_PREVIEW := preload("res://scenes/ui/CrosshairPreview.gd")
const CARD_SIZE := Vector2(1367, 983)   # UITheme taban 1920×1080'e sığar

## true ise ana menüde sekme içeriği olarak gömülür (bulanık modal/çerçeve/✕ yok)
var embedded := false

var _draft: Dictionary = {}
var _refreshers: Array[Callable] = []   # taslak değişince (profil/varsayılan) kontrolleri günceller
var _pages: Dictionary = {}
var _tab_buttons: Dictionary = {}
var _blur_mat: ShaderMaterial
var _card: PanelContainer
var _embed_wrap: MarginContainer
var _dirty_lbl: Label
var _res_option: OptionButton
var _preset_option: OptionButton
var _suppress_preset := false
var _modal_tween: Tween = null
var _tab := "graphics"
var _row_control_w := 433.0             # satırdaki kontrolün en az genişliği (iki sütunlu NİŞANGAH'ta daha dar)
var _ch_sync: Array[Callable] = []      # taslak her değiştiğinde: önizleme, şekil/renk seçimi, pasif satırlar
var _ch_preview: Control
var _ch_icons: Array[Control] = []
const SHAPE_ICON_ZOOM := 1.4


func _ready() -> void:
	if theme == null and UITheme.theme != null:
		theme = UITheme.theme
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if embedded:
		visible = true
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	else:
		visible = false
		mouse_filter = Control.MOUSE_FILTER_STOP
	_build()


func open() -> void:
	_draft = SETTINGS.get_all()
	_refresh_all()
	_show_tab("graphics")
	if embedded:
		_fit_layout()
		return
	if _modal_tween != null and _modal_tween.is_valid():
		_modal_tween.kill()
	visible = true
	_fit_layout()
	_card.modulate.a = 0.0
	var tw := create_tween().set_parallel(true)
	_modal_tween = tw
	tw.tween_method(func(v: float) -> void: _blur_mat.set_shader_parameter("amount", v), 0.0, 1.0, 0.18)
	tw.tween_property(_card, "modulate:a", 1.0, 0.16)


func close() -> void:
	if embedded or not visible:
		return
	if _modal_tween != null and _modal_tween.is_valid():
		_modal_tween.kill()
	var tw := create_tween().set_parallel(true)
	_modal_tween = tw
	tw.tween_method(func(v: float) -> void: _blur_mat.set_shader_parameter("amount", v), 1.0, 0.0, 0.14)
	tw.tween_property(_card, "modulate:a", 0.0, 0.12)
	tw.chain().tween_callback(func() -> void:
		visible = false
		closed.emit())


func _input(event: InputEvent) -> void:
	if not embedded and visible and event.is_action_pressed("ui_cancel"):
		close()
		get_viewport().set_input_as_handled()


# ─────────────────────────────────────────────
#  Yerleşim
# ─────────────────────────────────────────────

func _build() -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 17)

	if embedded:
		_embed_wrap = MarginContainer.new()
		_embed_wrap.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_embed_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_embed_wrap.add_theme_constant_override("margin_top", 26)
		_embed_wrap.add_theme_constant_override("margin_bottom", 30)
		add_child(_embed_wrap)
		_embed_wrap.add_child(box)
	else:
		var blur := ColorRect.new()
		blur.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_blur_mat = ShaderMaterial.new()
		_blur_mat.shader = preload("res://scenes/ui/BlurBackdrop.gdshader")
		blur.material = _blur_mat
		blur.gui_input.connect(func(e: InputEvent) -> void:
			if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
				close())
		add_child(blur)

		var center := CenterContainer.new()
		center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		center.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(center)
		_card = PanelContainer.new()
		_card.custom_minimum_size = CARD_SIZE
		_card.add_theme_stylebox_override("panel", UITheme.style(Color(UITheme.BG, 0.96), 20, UITheme.BORDER, 1, 40, 30))
		UITheme.add_brackets(_card, UITheme.FRAME, 30)
		center.add_child(_card)
		_card.add_child(box)

		# Başlık (yalnız modal pencerede; ana menüde üst sekme zaten AYARLAR)
		var head := HBoxContainer.new()
		box.add_child(head)
		var tbox := VBoxContainer.new()
		tbox.add_theme_constant_override("separation", 0)
		tbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		head.add_child(tbox)
		tbox.add_child(UITheme.label("SİSTEM", 17, UITheme.TEXT_DIM, UITheme.font_caps))
		tbox.add_child(UITheme.label("AYARLAR", 40, UITheme.TEXT, UITheme.font_title))
		var x := Button.new()
		x.text = "✕"
		x.theme_type_variation = "GhostButton"
		x.focus_mode = Control.FOCUS_NONE
		x.pressed.connect(close)
		head.add_child(x)

	# Sekmeler
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 7)
	box.add_child(tabs)
	var group := ButtonGroup.new()
	for t: Array in [["graphics", "GRAFİK"], ["controls", "KONTROLLER"], ["crosshair", "NİŞANGAH"], ["audio", "SES"], ["game", "OYUN"]]:
		var b := Button.new()
		b.text = t[1]
		b.toggle_mode = true
		b.button_group = group
		b.theme_type_variation = "TabButton"
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(_show_tab.bind(t[0]))
		tabs.add_child(b)
		_tab_buttons[t[0]] = b
	box.add_child(HSeparator.new())

	# Sayfalar (kaydırılabilir)
	var stack := Control.new()
	stack.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(stack)
	_pages["graphics"] = _page(stack, _build_graphics)
	_pages["controls"] = _page(stack, _build_controls)
	_pages["crosshair"] = _build_crosshair_page(stack)
	_pages["audio"] = _page(stack, _build_audio)
	_pages["game"] = _page(stack, _build_game)

	# Alt şerit
	box.add_child(HSeparator.new())
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 17)
	box.add_child(foot)
	var reset := Button.new()
	reset.text = "VARSAYILAN"
	reset.theme_type_variation = "GhostButton"
	reset.focus_mode = Control.FOCUS_NONE
	reset.pressed.connect(func() -> void:
		for k: String in SETTINGS.DEFAULTS:
			if k.begins_with("ch_") == (_tab == "crosshair"):
				_draft[k] = SETTINGS.DEFAULTS[k]
		_refresh_all())
	foot.add_child(reset)
	_dirty_lbl = UITheme.label("", 18, UITheme.ACCENT, UITheme.font_caps)
	_dirty_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_dirty_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_dirty_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	foot.add_child(_dirty_lbl)
	if not embedded:
		var cancel := Button.new()
		cancel.text = "KAPAT"
		cancel.focus_mode = Control.FOCUS_NONE
		cancel.custom_minimum_size = Vector2(200, 0)
		cancel.pressed.connect(close)
		foot.add_child(cancel)
	var apply := Button.new()
	apply.text = "UYGULA"
	apply.theme_type_variation = "PrimaryButton"
	apply.focus_mode = Control.FOCUS_NONE
	apply.custom_minimum_size = Vector2(250, 67)
	apply.pressed.connect(_on_apply)
	foot.add_child(apply)
	_fit_layout()
	get_viewport().size_changed.connect(_fit_layout)


## Tüm UI ölçeklerinde (%80–%120) ve ekran boyutlarında ayar modalını / yan boşlukları ekrana sığdırır
func _fit_layout() -> void:
	var vp := get_viewport_rect().size
	if _embed_wrap != null:
		var side := clampi(int((vp.x - 1360.0) * 0.5), 48, 260)
		_embed_wrap.add_theme_constant_override("margin_left", side)
		_embed_wrap.add_theme_constant_override("margin_right", side)
	if _card != null:
		var target_w := minf(CARD_SIZE.x, maxf(640.0, vp.x - 64.0))
		var target_h := minf(CARD_SIZE.y, maxf(480.0, vp.y - 64.0))
		_card.custom_minimum_size = Vector2(target_w, target_h)
		_card.reset_size()


func _page(parent: Control, builder: Callable) -> Control:
	var scroll := ScrollContainer.new()
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	parent.add_child(scroll)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 10)
	scroll.add_child(col)
	builder.call(col)
	return scroll


func _show_tab(which: String) -> void:
	_tab = which
	for k: String in _pages:
		(_pages[k] as Control).visible = k == which
		(_tab_buttons[k] as Button).set_pressed_no_signal(k == which)


# ─────────────────────────────────────────────
#  Sayfalar
# ─────────────────────────────────────────────

func _build_graphics(col: VBoxContainer) -> void:
	_section(col, "GÖRÜNTÜ")
	_preset_option = _option(col, "Kalite profili", "Aşağıdaki ayarları tek seferde seçer", ["Özel", "Düşük", "Orta", "Yüksek", "Ultra"],
		func() -> int: return _current_preset_index(),
		func(i: int) -> void:
			if i > 0:
				var p: Dictionary = SETTINGS.PRESETS[["Düşük", "Orta", "Yüksek", "Ultra"][i - 1]]
				for k: String in p:
					_draft[k] = p[k]
				_refresh_all())
	_option(col, "Ekran modu", "Kenarlıksız: alt-tab hızlı · Tam ekran: en düşük gecikme",
		["Pencereli", "Kenarlıksız tam ekran", "Tam ekran (özel)"],
		func() -> int: return int(_draft["window_mode"]),
		func(i: int) -> void:
			_draft["window_mode"] = i
			_refresh_all())
	var res_list := SETTINGS.available_resolutions()
	var res_names: Array[String] = []
	for r in res_list:
		res_names.append("%d × %d" % [r.x, r.y])
	_res_option = _option(col, "Çözünürlük", "Pencere boyutu (tam ekranda ekranın kendi çözünürlüğü kullanılır)", res_names,
		func() -> int:
			var cur: Vector2i = _draft["resolution"]
			var idx := res_list.find(cur)
			return idx if idx >= 0 else res_list.size() - 1,
		func(i: int) -> void: _draft["resolution"] = res_list[i])
	_refreshers.append(func() -> void: _res_option.disabled = int(_draft["window_mode"]) != SETTINGS.WindowMode.WINDOWED)
	_option(col, "Dikey senkron (VSync)", "Ekran yırtılmasını önler, FPS'i ekran yenilemesine kilitler",
		["Kapalı", "Açık", "Uyarlamalı"],
		func() -> int: return int(_draft["vsync"]),
		func(i: int) -> void: _draft["vsync"] = i)
	var fps_names: Array[String] = []
	for f in SETTINGS.FPS_LIMITS:
		fps_names.append("Sınırsız" if f == 0 else "%d FPS" % f)
	_option(col, "FPS sınırı", "Isınmayı ve fan sesini azaltır", fps_names,
		func() -> int: return maxi(SETTINGS.FPS_LIMITS.find(int(_draft["max_fps"])), 0),
		func(i: int) -> void: _draft["max_fps"] = SETTINGS.FPS_LIMITS[i])

	_section(col, "KALİTE")
	_slider(col, "3D çözünürlük ölçeği", "Düşürmek FPS'i en çok artıran ayar (arayüz net kalır)", 50, 100, 5,
		func() -> float: return float(_draft["render_scale"]) * 100.0,
		func(v: float) -> void: _draft["render_scale"] = v / 100.0,
		func(v: float) -> String: return "%d%%" % int(v), true)
	_option(col, "Kenar yumuşatma", "MSAA en net ama en pahalı · FXAA ucuz",
		["Kapalı", "FXAA", "MSAA 2×", "MSAA 4×"],
		func() -> int: return int(_draft["aa"]),
		func(i: int) -> void:
			_draft["aa"] = i
			_mark_custom())
	_option(col, "Gölgeler", "El feneri ve lamba gölgeleri", ["Kapalı", "Düşük", "Orta", "Yüksek"],
		func() -> int: return int(_draft["shadows"]),
		func(i: int) -> void:
			_draft["shadows"] = i
			_mark_custom())
	_check(col, "Menü 3D arka planı", "Ana menü ve lobide devriye gezen askerler (kapalı = daha hafif)",
		func() -> bool: return bool(_draft["menu_background"]),
		func(b: bool) -> void:
			_draft["menu_background"] = b
			_mark_custom())
	_slider(col, "Arayüz ölçeği", "Menü ve HUD boyutu", 80, 120, 10,
		func() -> float: return roundf((float(_draft["ui_scale"]) + SETTINGS.UI_SCALE_LABEL_OFFSET) * 100.0),
		func(v: float) -> void: _draft["ui_scale"] = roundf(v - SETTINGS.UI_SCALE_LABEL_OFFSET * 100.0) / 100.0,
		func(v: float) -> String: return "%d%%" % int(roundf(v)))

	# Sistem testi yalnızca ana menü ayarlarında görünür (oyun içi ESC menüsünde kapalı)
	if embedded:
		_section(col, "SİSTEM TESTİ")
		var bench_btn := Button.new()
		bench_btn.text = "TESTİ BAŞLAT"
		bench_btn.focus_mode = Control.FOCUS_NONE
		bench_btn.custom_minimum_size = Vector2(250, 56)
		bench_btn.pressed.connect(func() -> void:
			if GameManager.state != GameManager.State.MENU:
				return
			bench_btn.disabled = true
			if BENCHMARK.start_in_game(get_tree()) == null:
				bench_btn.disabled = false)
		_refreshers.append(func() -> void:
			var running := get_tree() != null and get_tree().root.get_node_or_null("Benchmark") != null
			bench_btn.disabled = running or GameManager.state != GameManager.State.MENU)
		_row(col, "Performans testi (Benchmark)",
			"En ağır haritada 4 kalite profilini ölçer (~3 dk · ESC ile iptal)", bench_btn)


func _build_controls(col: VBoxContainer) -> void:
	_section(col, "FARE")
	_slider(col, "Fare hassasiyeti", "Oyun içi nişangahın fare hareketine göre hızı", 0.2, 3.0, 0.05,
		func() -> float: return float(_draft["mouse_sensitivity"]),
		func(v: float) -> void: _draft["mouse_sensitivity"] = v,
		func(v: float) -> String: return "%.2f×" % v)
	_slider(col, "Ekran sarsıntısı", "Patlamalarda kamera sarsıntısı (0 = kapalı)", 0, 100, 5,
		func() -> float: return float(_draft["camera_shake"]) * 100.0,
		func(v: float) -> void: _draft["camera_shake"] = v / 100.0,
		func(v: float) -> String: return "%d%%" % int(v))

	_section(col, "TUŞLAR")
	for k: Array in [["W A S D", "Hareket"], ["Shift", "Koş"], ["Space", "Zıpla"],
			["Ctrl", "Çömel"], ["Ctrl + Space", "Takla"], ["F", "Feneri kapat / aç"],
			["Sol tık", "Ateş"], ["V / Sağ tık", "Bıçakla"],
			["R", "Şarjör değiştir"], ["Q", "Özel gücü kullan"], ["E", "Çıkış terminalini kullan"], ["Enter / T", "Sohbet / takım sohbeti"],
			["C", "Basılı tut: konuş"], ["TAB", "Skor tablosu"], ["ESC", "Menü"]]:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 23)
		col.add_child(row)
		var key := PanelContainer.new()
		key.custom_minimum_size = Vector2(223, 0)  # "V / Right click" (EN) sığsın
		key.add_theme_stylebox_override("panel", UITheme.style(Color(1, 1, 1, 0.06), 7, UITheme.BORDER, 1, 17, 7))
		var kl := UITheme.label(k[0], 20, UITheme.TEXT, UITheme.font_mono)
		kl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		key.add_child(kl)
		row.add_child(key)
		var dl := UITheme.label(k[1], 22, UITheme.TEXT_DIM)
		dl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(dl)
	col.add_child(UITheme.label("Tuş atama (değiştirme) ileride eklenecek.", 18, Color(UITheme.TEXT_DIM, 0.7)))


## Solda önizleme (nişangah ortada sabit), sağda kaydırılabilir ayarlar
func _build_crosshair_page(parent: Control) -> Control:
	var h := HBoxContainer.new()
	h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	h.add_theme_constant_override("separation", 30)
	parent.add_child(h)

	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.05
	left.add_theme_constant_override("separation", 12)
	h.add_child(left)
	_ch_preview = CH_PREVIEW.new()
	_ch_preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_ch_preview.custom_minimum_size = Vector2(0, 260)
	left.add_child(_ch_preview)
	_ch_sync.append(func() -> void: _ch_preview.conf = CH_DRAW.config(_draft))

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	h.add_child(scroll)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 8)
	scroll.add_child(col)
	var old_w := _row_control_w
	_row_control_w = 0.0
	_build_crosshair(col)
	_row_control_w = old_w
	# Kaydırınca / pencere boyutu değişince şekil örnekleri yeniden piksele oturtulur (net kalsın)
	var redraw_icons := func(_v: float = 0.0) -> void:
		for ic in _ch_icons:
			ic.queue_redraw()
	scroll.get_v_scroll_bar().value_changed.connect(redraw_icons)
	get_viewport().size_changed.connect(redraw_icons)
	return h


func _build_crosshair(col: VBoxContainer) -> void:
	_section(col, "ŞEKİL")
	var grid := GridContainer.new()
	grid.columns = 6
	grid.add_theme_constant_override("h_separation", 8)
	col.add_child(grid)
	for shape_name: String in CH_DRAW.SHAPES:
		grid.add_child(_shape_button(shape_name))

	_section(col, "RENK")
	var sw_row := HBoxContainer.new()
	sw_row.add_theme_constant_override("separation", 11)
	var sw_wrap := MarginContainer.new()   # seçili kutunun çerçevesi kaydırma alanında kırpılmasın
	for side: String in ["left", "top", "right", "bottom"]:
		sw_wrap.add_theme_constant_override("margin_" + side, 6)
	sw_wrap.add_child(sw_row)
	col.add_child(sw_wrap)
	for c: Color in CH_DRAW.COLORS:
		var b := Button.new()
		b.custom_minimum_size = Vector2(34, 44)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL   # renkler satırı doldurur
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(_set_crosshair_color.bind(c))
		sw_row.add_child(b)
		_ch_sync.append(func() -> void:
			var on: bool = (_draft["ch_color"] as Color).to_html(false) == c.to_html(false)
			var sb := UITheme.style(c, 4, Color.WHITE if on else Color(1, 1, 1, 0.25), 3 if on else 1)
			if on:
				sb.shadow_color = Color.BLACK   # beyaz/sarı renkte de seçili çerçeve ayırt edilsin
				sb.shadow_size = 1
				sb.expand_margin_left = 4
				sb.expand_margin_right = 4
				sb.expand_margin_top = 4
				sb.expand_margin_bottom = 4
			for state: String in ["normal", "hover", "pressed"]:
				b.add_theme_stylebox_override(state, sb))
	_section(col, "ÇİZGİLER")
	_ch_check(col, "ch_lines", "Çizgiler")
	_ch_check(col, "ch_top", "Üst çizgi", "", "ch_lines")
	_ch_slider(col, "ch_len", "Uzunluk", "ch_lines")
	_ch_slider(col, "ch_thick", "Kalınlık", "ch_lines")
	_ch_slider(col, "ch_gap", "Orta boşluk", "ch_lines")
	_section(col, "MERKEZ")
	_ch_check(col, "ch_dot", "Nokta")
	_ch_slider(col, "ch_dot_size", "Nokta boyutu", "ch_dot")
	_ch_check(col, "ch_ring", "Halka")
	_ch_slider(col, "ch_ring_size", "Halka boyutu", "ch_ring")
	_section(col, "GÖRÜNÜRLÜK")
	_ch_slider(col, "ch_outline", "Siyah kontur")
	_ch_slider(col, "ch_alpha", "Opaklık")
	_section(col, "HAREKET")
	_ch_check(col, "ch_spread", "Saçılmayı göster", "Merminin sapabileceği alan kadar açılır")
	_ch_check(col, "ch_kick", "Ateş tepmesi", "Her atışta kısa süre açılır")


func _set_crosshair_color(c: Color) -> void:
	_draft["ch_color"] = c
	_update_dirty()


func _shape_button(shape_name: String) -> Button:
	var shape: Dictionary = CH_DRAW.SHAPES[shape_name]
	var b := Button.new()
	b.custom_minimum_size = Vector2(0, 126)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(func() -> void:
		_draft.merge(shape, true)
		_refresh_all())
	var icon := Control.new()
	icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.draw.connect(func() -> void:
		if _draft.is_empty():
			return
		var conf := CH_DRAW.config(_draft.merged(shape, true))
		CH_DRAW.draw(icon, Vector2(icon.size.x * 0.5, 49.0), conf, conf["ch_gap"], false, false, -1.0, SHAPE_ICON_ZOOM))
	b.add_child(icon)
	_ch_icons.append(icon)
	var l := UITheme.label(shape_name, 18, UITheme.TEXT)
	l.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	l.offset_top = -31
	l.offset_bottom = -6
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(l)
	_ch_sync.append(func() -> void:
		var on := true
		for k: String in shape:
			on = on and _draft[k] == shape[k]
		var frame := Color.WHITE if on else Color(1, 1, 1, 0.1)
		b.add_theme_stylebox_override("normal", UITheme.style(Color(1, 1, 1, 0.05), 4, frame, 1))
		b.add_theme_stylebox_override("hover", UITheme.style(Color(1, 1, 1, 0.12), 4, frame, 1))
		b.add_theme_stylebox_override("pressed", UITheme.style(Color(1, 1, 1, 0.18), 4, frame, 1))
		icon.queue_redraw())
	return b


func _ch_check(col: VBoxContainer, key: String, title: String, desc := "", needs := "") -> void:
	var c := _check(col, title, desc,
		func() -> bool: return bool(_draft[key]),
		func(b: bool) -> void: _draft[key] = b)
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		c.add_theme_stylebox_override(state, UITheme.style(Color(1, 1, 1, 0.05), 4, UITheme.BORDER, 1, 8, 4))
	c.custom_minimum_size = Vector2(60, 32)
	var row := c.get_parent().get_parent() as Control
	_ch_sync.append(func() -> void:
		var off: bool = not needs.is_empty() and not _draft[needs]
		# Son kalan parça kapatılamaz: nişangah tamamen kaybolmasın
		var last: bool = key in CH_DRAW.PARTS and _draft[key] \
			and CH_DRAW.PARTS.filter(func(p: String) -> bool: return _draft[p]).size() == 1
		c.disabled = off or last
		c.tooltip_text = "En az bir parça açık kalmalı" if last else ""
		row.modulate.a = 0.42 if off else 1.0)


func _ch_slider(col: VBoxContainer, key: String, title: String, needs := "") -> void:
	var rng: Array = CH_DRAW.RANGES[key]
	var pct := key == "ch_alpha"
	var m := 100.0 if pct else 1.0
	var s := _slider(col, title, "", rng[0] * m, rng[1] * m, rng[2] * m,
		func() -> float: return float(_draft[key]) * m,
		func(v: float) -> void: _draft[key] = v / m,
		func(v: float) -> String: return "%d%%" % int(roundf(v)) if pct else String.num(v, 1).trim_suffix(".0") + " px")
	(s.get_parent() as Control).custom_minimum_size.x = 320
	var row := s.get_parent().get_parent().get_parent() as Control
	_ch_sync.append(func() -> void:
		var off: bool = not needs.is_empty() and not _draft[needs]
		s.editable = not off
		row.modulate.a = 0.42 if off else 1.0)


func _build_audio(col: VBoxContainer) -> void:
	_section(col, "SES SEVİYELERİ")
	for b: Array in [["Master", "Ana ses"], ["Music", "Müzik"], ["SFX", "Efektler (silah, patlama, adım)"], ["UI", "Arayüz"], ["Voice", "Konuşma"]]:
		var key: String = "vol_" + b[0]
		_slider(col, b[1], "", 0, 100, 5,
			func() -> float: return float(_draft[key]) * 100.0,
			func(v: float) -> void: _draft[key] = v / 100.0,
			func(v: float) -> String: return "%d%%" % int(v))

	_section(col, "SESLİ SOHBET")
	_check(col, "Sesli sohbet", "Kapalıyken kimseyi duymazsın, sen de duyulmazsın",
		func() -> bool: return bool(_draft["voice_on"]),
		func(b: bool) -> void: _draft["voice_on"] = b)
	_check(col, "Mikrofonumu kullan", "C'ye basılı tutarken konuşursun; ses kaydedilmez",
		func() -> bool: return String(_draft["voice_mic"]) == "on",
		func(b: bool) -> void: _draft["voice_mic"] = "on" if b else "off")
	var devices: Array[String] = ["Default"]
	for d in AudioServer.get_input_device_list():
		if d != "Default":
			devices.append(d)
	var pick := _option(col, "Mikrofon", "LAN odaları için; Steam odasında Steam'in ses ayarındaki mikrofon kullanılır", ["Sistem varsayılanı"] + devices.slice(1),
		func() -> int: return maxi(devices.find(String(_draft["mic_device"])), 0),
		func(i: int) -> void: _draft["mic_device"] = devices[i])
	pick.clip_text = true   # uzun aygıt adı satırı taşırmasın


func _build_game(col: VBoxContainer) -> void:
	_section(col, "DİL")
	var lang_codes: Array[String] = ["", "tr", "en"]   # "" = sistem dili (Lang.resolve)
	# Dil adları kendi dilinde kalır (LangEN: "Türkçe" → "Türkçe", "English" → "English")
	_option(col, "Dil", "Arayüz dili (UYGULA ile anında değişir)", ["Sistem dili", "Türkçe", "English"],
		func() -> int: return maxi(lang_codes.find(String(_draft["language"])), 0),
		func(i: int) -> void: _draft["language"] = lang_codes[i])

	_section(col, "EKRAN")
	_check(col, "FPS göster", "Sağ üst köşede kare hızı",
		func() -> bool: return bool(_draft["show_fps"]),
		func(b: bool) -> void: _draft["show_fps"] = b)


# ─────────────────────────────────────────────
#  Satır yardımcıları
# ─────────────────────────────────────────────

func _section(col: VBoxContainer, title: String) -> void:
	if col.get_child_count() > 0:
		var sp := Control.new()
		sp.custom_minimum_size = Vector2(0, 10)
		col.add_child(sp)
	col.add_child(UITheme.label(title, 17, UITheme.TEXT_DIM, UITheme.font_caps))


func _row(col: VBoxContainer, title: String, desc: String, control: Control) -> void:
	var row := PanelContainer.new()
	row.add_theme_stylebox_override("panel", UITheme.style(Color(1, 1, 1, 0.03), 7, Color(1, 1, 1, 0.06), 1, 23, 12))
	col.add_child(row)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 27)
	row.add_child(h)
	var txt := VBoxContainer.new()
	txt.add_theme_constant_override("separation", 0)
	txt.alignment = BoxContainer.ALIGNMENT_CENTER
	txt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(txt)
	txt.add_child(UITheme.label(title, 23, UITheme.TEXT))
	if not desc.is_empty():
		txt.add_child(UITheme.label(desc, 18, UITheme.TEXT_DIM))
	control.custom_minimum_size.x = maxf(control.custom_minimum_size.x, _row_control_w)
	control.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(control)


func _option(col: VBoxContainer, title: String, desc: String, items: Array, getter: Callable, setter: Callable) -> OptionButton:
	var ob := OptionButton.new()
	ob.focus_mode = Control.FOCUS_NONE
	for it in items:
		ob.add_item(str(it))
	ob.item_selected.connect(func(i: int) -> void:
		setter.call(i)
		_update_dirty())
	_refreshers.append(func() -> void: ob.select(clampi(int(getter.call()), 0, ob.item_count - 1)))
	_row(col, title, desc, ob)
	return ob


func _slider(col: VBoxContainer, title: String, desc: String, mn: float, mx: float, step: float,
		getter: Callable, setter: Callable, fmt: Callable, custom_on_change := false) -> HSlider:
	var wrap := HBoxContainer.new()
	wrap.add_theme_constant_override("separation", 17)
	var s := HSlider.new()
	s.min_value = mn
	s.max_value = mx
	s.step = step
	s.focus_mode = Control.FOCUS_NONE
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_style_slider(s)
	wrap.add_child(s)
	var val := UITheme.label("", 22, UITheme.TEXT, UITheme.font_mono)
	val.custom_minimum_size = Vector2(93, 0)
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	wrap.add_child(val)
	s.value_changed.connect(func(v: float) -> void:
		val.text = fmt.call(v)
		if _suppress_preset:
			return
		setter.call(v)
		if custom_on_change:
			_mark_custom()
		_update_dirty())
	_refreshers.append(func() -> void:
		s.set_value_no_signal(float(getter.call()))
		val.text = fmt.call(s.value))
	_row(col, title, desc, wrap)
	return s


func _check(col: VBoxContainer, title: String, desc: String, getter: Callable, setter: Callable) -> CheckButton:
	var c := CheckButton.new()
	c.focus_mode = Control.FOCUS_NONE
	c.toggled.connect(func(b: bool) -> void:
		setter.call(b)
		_update_dirty())
	_refreshers.append(func() -> void: c.set_pressed_no_signal(bool(getter.call())))
	_row(col, title, desc, c)
	return c


func _style_slider(s: HSlider) -> void:
	var track := UITheme.style(Color(1, 1, 1, 0.12), 3)
	track.content_margin_top = 3
	track.content_margin_bottom = 3
	var fill := UITheme.style(Color(1, 1, 1, 0.85), 3)
	fill.content_margin_top = 3
	fill.content_margin_bottom = 3
	s.add_theme_stylebox_override("slider", track)
	s.add_theme_stylebox_override("grabber_area", fill)
	s.add_theme_stylebox_override("grabber_area_highlight", fill)


# ─────────────────────────────────────────────
#  Durum
# ─────────────────────────────────────────────

func _refresh_all() -> void:
	_suppress_preset = true
	for r in _refreshers:
		r.call()
	_suppress_preset = false
	_update_dirty()


## Elle değiştirilen kalite ayarı profili "Özel" yapar (seçili profil gerçeği yansıtsın)
func _mark_custom() -> void:
	if _preset_option:
		_preset_option.select(_current_preset_index())


func _current_preset_index() -> int:
	var names := ["Düşük", "Orta", "Yüksek", "Ultra"]
	for i in names.size():
		var p: Dictionary = SETTINGS.PRESETS[names[i]]
		var match_all := true
		for k: String in p:
			if not is_equal_approx(float(_draft[k]), float(p[k])):
				match_all = false
				break
		if match_all:
			return i + 1
	return 0


func _update_dirty() -> void:
	for f in _ch_sync:
		f.call()
	var cur := SETTINGS.get_all()
	var dirty := false
	for k: String in _draft:
		if str(_draft[k]) != str(cur.get(k)):
			dirty = true
			break
	_dirty_lbl.text = "● KAYDEDİLMEMİŞ DEĞİŞİKLİKLER" if dirty else ""


func _on_apply() -> void:
	SETTINGS.set_all(_draft)
	SETTINGS.save()
	SETTINGS.apply_all(get_tree())
	_update_dirty()
	applied.emit()
	if not embedded:
		close()
