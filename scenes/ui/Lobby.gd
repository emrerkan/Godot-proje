## Lobby.gd
## Oda içi bekleme ekranı — "Kart Okuyucu Rafı" (kullanıcı seçimi: UI-Design/lobi_kart_okuyucu_rafi.html): dört takım kartı
## (LobbyTeamCard.gd; karta tıkla = takıma geç), altında takım seçmeyenler şeridi, sağda harita + oda ayarları özeti,
## altta sohbet | başlatma şartları + HAZIRIM/BAŞLAT. Yerleşim 1920×1080 tasarım pikseli × `_k` (UI ölçeği etkisiz, profil gibi);
## düğüm ölçeklenmez, boyut değişince `_rebuild_stage` yeniden kurar. ODA AYARLARI penceresi (taslak) sadece host'ta açılır.
## Arka plan MainMenu ile aynı MenuBackground3D (fenerli askerler; fare feneri kendi takımının rengine döner).

extends Control

# Oda ayarları paneli
const SEGMENT_PICKER := preload("res://scenes/ui/SegmentPicker.gd")
const MUTES := preload("res://scenes/settings/MuteList.gd")
const MUTE_BUTTON := preload("res://scenes/ui/MuteButton.gd")
const ICONS := preload("res://scenes/ui/IconSet.gd")
const VOICE_WAVE := preload("res://scenes/ui/VoiceWave.gd")
const MAP_PREVIEW_BANNER := preload("res://scenes/ui/MapPreviewBanner.gd")
const SETTINGS_CARD_SIZE := Vector2(1620, 840)   # ODA KUR ile aynı yatay kart
var _map_option: MAP_PREVIEW_BANNER   # HARİTA (taslak)
var _size_option: SEGMENT_PICKER
var _play_mode_option: SEGMENT_PICKER
var _mode_option: SEGMENT_PICKER
const NUMBER_STEPPER := preload("res://scenes/ui/NumberStepper.gd")
const TOGGLE_SWITCH := preload("res://scenes/ui/ToggleSwitch.gd")
var _minutes_spin   # NumberStepper (SÜRE, taslak)
var _cards_option   # NumberStepper (KART SAYISI, kartlı modda, taslak)
var _weapon_option: SEGMENT_PICKER   # SİLAH: normal / sadece bıçak (taslak)
var _bot_diff_option: SEGMENT_PICKER # BOTLAR: kolay / orta / zor (taslak)
const BOT_DIFF_NAMES := {"easy": "KOLAY", "medium": "ORTA", "hard": "ZOR"}
var _power_mode_option: SEGMENT_PICKER  # ÖZEL GÜÇ: normal / sınırsız / kapalı (taslak)
const POWER_MODE_NAMES := {"normal": "NORMAL", "unlimited": "SINIRSIZ", "off": "KAPALI"}
var _pw_status: Label
var _pw_input: LineEdit
var _pw_row: HBoxContainer
var _pw_remove: Button
var _settings_hint: Label
var _draft_note: Label
var _save_btn: Button
var _settings_modal: Control
var _settings_card: Control
var _settings_body: HBoxContainer
var _setting_notes: Dictionary = {}   # "size"/"pw" → Label (başlığın sağındaki açıklama)
var _info_popup: PanelContainer
var _info_popup_title: Label
var _info_popup_body: Label
var _info_popup_tween: Tween
var _blur_mat: ShaderMaterial

const TEAM_CARD := preload("res://scenes/ui/LobbyTeamCard.gd")
const MAP_THUMB := preload("res://scenes/ui/MapThumb.gd")
const FRAME_SIZE := Vector2(1920, 1080)
const CARD_STEP := 366.0                          # kart genişliği 312 + ara 54
const PANEL_BG := Color(0.043, 0.055, 0.075, 0.8)
const PANEL_LINE := Color(1, 1, 1, 0.18)
var _k := 1.0                                     # 1920×1080 → mantıksal piksel çarpanı
var _stage: Control
var _semi: FontVariation                          # yarı kalın, dar aralıklı (küçük etiketler)

const MENU_BACKGROUND := preload("res://scenes/ui/MenuBackground3D.gd")
const MENU_OVERLAY := preload("res://scenes/ui/MenuOverlay.gdshader")
var _background: Node = null
var _light_color := UITheme.ACCENT

var _room_name_lbl: Label
var _room_code_lbl: Label
var _invite_btn: Button
var _copy_btn: Button
var _settings_btn: Button

var _cards: Array[TEAM_CARD] = []
var _team_of: Dictionary = {}          # peer → son görülen takım (yeni oturan için takılma animasyonu)
var _dock: Control
var _unassigned_row: HBoxContainer
var _join_hint: Label
var _map_photo: TextureRect
var _map_name: Label
var _lock_lbl: Label
var _rules: VBoxContainer
var _checks: Array[Label] = []         # takım seçildi / takımlar eşit / herkes hazır
var _ready_btn: Button
var _start_btn: Button
var _wait_lbl: Label


func _ready() -> void:
	UITheme.apply(get_tree())
	preload("res://scenes/audio/MenuMusic.gd").play(get_tree())   # menüden süren müzik devam eder (yoksa başlar)
	NetworkManager.player_list_updated.connect(_refresh_player_list)
	NetworkManager.host_migrated.connect(_on_host_migrated)
	NetworkManager.room_settings_changed.connect(_on_settings_changed)
	GameManager.game_started.connect(_on_game_started)

	_semi = UITheme.font_caps.duplicate() as FontVariation
	_semi.spacing_glyph = 1
	_build_ui()


func _process(delta: float) -> void:
	# Fare feneri yavaşça kendi takımının rengine döner
	if _background:
		_background.light_color = (_background.light_color as Color).lerp(_light_color, 1.0 - exp(-3.0 * delta))


# ─────────────────────────────────────────────
#  Yerleşim
# ─────────────────────────────────────────────

func _build_ui() -> void:
	# 3D arka plan (MainMenu ile aynı): fenerli askerler devriyede, fare feneri takım renginde
	_background = MENU_BACKGROUND.new()
	_background.use_labyrinth_floor = true
	add_child(_background)
	var overlay := ColorRect.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var om := ShaderMaterial.new()
	om.shader = MENU_OVERLAY
	overlay.material = om
	add_child(overlay)

	_stage = Control.new()
	add_child(_stage)
	# Ayarlar penceresi en üstte (ODA AYARLARI ile açılır, arka plan bulanıklaşır)
	_build_settings_modal()
	_fit_layout()
	get_viewport().size_changed.connect(_fit_layout)


## Tasarım ekrana orantılı sığar (UI ölçeğinden bağımsız); boyut değişince yeniden kurulur
func _fit_layout() -> void:
	if _stage == null:
		return
	var vp := get_viewport_rect().size
	var k := minf(vp.x / FRAME_SIZE.x, vp.y / FRAME_SIZE.y)
	if k <= 0.0:
		return
	if _chat == null or not is_equal_approx(k, _k):
		_k = k
		_rebuild_stage()
	_stage.size = FRAME_SIZE * _k
	_stage.position = ((vp - _stage.size) * 0.5).round()
	_fit_settings_card()


func _rebuild_stage() -> void:
	for c in _stage.get_children():
		_stage.remove_child(c)
		c.queue_free()
	_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cards.clear()
	_checks.clear()
	_team_of.clear()
	_build_top()
	_build_dock()
	for i in NetworkManager.TEAM_COUNT:
		var card := TEAM_CARD.new()
		_stage.add_child(card)
		card.setup(i, _k, _semi)
		card.position = (Vector2(48.0 + CARD_STEP * i, 138.0) * _k).round()
		card.join_requested.connect(func() -> void: NetworkManager.request_change_team(i))
		card.bot_add_requested.connect(_on_add_bot.bind(i))
		card.bot_remove_requested.connect(_on_remove_bot)
		_cards.append(card)
	_build_side()
	_chat = ChatBox.new()
	_chat.mode = ChatBox.Mode.LOBBY
	_chat.ui_k = _k
	_chat.enabled = not _settings_modal.visible
	_stage.add_child(_chat)
	_place(_chat, Rect2(48, 718, 1020, 318))
	_build_launch()
	_update_room_info()
	_refresh_settings()
	_refresh_player_list()


# ── Yerleşim yardımcıları (tasarım pikseli alır) ──

func _place(c: Control, r: Rect2) -> void:
	c.position = (r.position * _k).round()
	c.size = (r.size * _k).round()


func _fs(px: float) -> int:
	return roundi(px * _k)


func _text(text: String, px: float, col: Color = UITheme.TEXT, font: Font = null) -> Label:
	var l := UITheme.label(text, _fs(px), col, font)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return l


func _panel(r: Rect2, mh: float, mv: float) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UITheme.style(PANEL_BG, UITheme.RADIUS, PANEL_LINE, 1, mh * _k, mv * _k))
	_stage.add_child(p)
	_place(p, r)
	return p


## Sol üst + sağ alt köşe braketi
func _corner_brackets(target: Control, color: Color, length: float) -> void:
	var l := length * _k
	var w := maxf(2.0, 2.0 * _k)
	target.draw.connect(func() -> void:
		var e := target.size
		target.draw_rect(Rect2(-1, -1, l, w), color)
		target.draw_rect(Rect2(-1, -1, w, l), color)
		target.draw_rect(Rect2(e.x - l + 1, e.y - w + 1, l, w), color)
		target.draw_rect(Rect2(e.x - w + 1, e.y - l + 1, w, l), color))


func _flat_button(text: String, px: float, pad: float, bg: Color = PANEL_BG) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_override("font", _semi)
	b.add_theme_font_size_override("font_size", _fs(px))
	b.add_theme_stylebox_override("normal", UITheme.style(bg, 4, Color(1, 1, 1, 0.22), 1, pad * _k, 0))
	b.add_theme_stylebox_override("hover", UITheme.style(Color(0.15, 0.165, 0.185, 0.9), 4, Color.WHITE, 1, pad * _k, 0))
	b.add_theme_stylebox_override("pressed", UITheme.style(Color(0.1, 0.115, 0.135, 0.9), 4, Color.WHITE, 1, pad * _k, 0))
	return b


## Üst sıra: solda yalnız oda adı (kullanıcı), sağda oda kodu + düğmeler
func _build_top() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", _fs(10))
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.add_child(row)
	_place(row, Rect2(48, 37, 1824, 54))

	_room_name_lbl = _text("", 36, UITheme.TEXT, UITheme.font_bold)
	_room_name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_room_name_lbl.size_flags_vertical = Control.SIZE_FILL
	_room_name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_room_name_lbl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED   # oda adı kullanıcı metni
	row.add_child(_room_name_lbl)

	var code := PanelContainer.new()
	var cs := UITheme.style(PANEL_BG, 0, Color(1, 1, 1, 0.22), 1, 0, 0)
	cs.content_margin_left = 18.0 * _k
	cs.content_margin_right = 8.0 * _k
	code.add_theme_stylebox_override("panel", cs)
	_corner_brackets(code, UITheme.ACCENT, 10)
	row.add_child(code)
	var cr := HBoxContainer.new()
	cr.add_theme_constant_override("separation", _fs(14))
	code.add_child(cr)
	cr.add_child(_text("ODA KODU", 18, UITheme.TEXT_DIM, _semi))
	_room_code_lbl = _text("", 28, UITheme.ACCENT, UITheme.font_mono)
	_room_code_lbl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	cr.add_child(_room_code_lbl)
	_copy_btn = _flat_button("KOPYALA", 18, 14, Color(1, 1, 1, 0.05))
	_copy_btn.custom_minimum_size = Vector2(148, 38) * _k
	_copy_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_copy_btn.pressed.connect(_on_copy_code)
	cr.add_child(_copy_btn)

	# Steam odasında: Steam arayüzünden arkadaş davet et (LAN'da yok)
	_invite_btn = null
	if RoomManager.is_steam() and SteamManager.is_available:
		_invite_btn = _flat_button("ARKADAŞ DAVET ET", 18, 18)
		_invite_btn.pressed.connect(_on_invite_pressed)
		row.add_child(_invite_btn)
	_settings_btn = _flat_button("ODA AYARLARI", 18, 18)
	_settings_btn.pressed.connect(_open_settings)
	row.add_child(_settings_btn)
	var leave := _flat_button("AYRIL", 18, 18)
	leave.tooltip_text = "Lobiden ayrıl (ESC)"
	leave.pressed.connect(_on_back_pressed)
	row.add_child(leave)


## Kartların altındaki okuyucu şeridi: takım ışıkları + takım seçmeyenler. Takımdayken şeride tıklamak takımdan çıkarır (kullanıcı)
func _build_dock() -> void:
	_dock = _panel(Rect2(48, 646, 1410, 52), 20, 0)
	_dock.draw.connect(_draw_leds)
	_dock.gui_input.connect(_on_dock_input)
	_dock.mouse_entered.connect(_style_dock.bind(true))
	_dock.mouse_exited.connect(_style_dock.bind(false))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", _fs(16))
	_dock.add_child(row)
	row.add_child(_text("İZLEYİCİLER", 18, UITheme.TEXT_DIM, _semi))
	var clip := ScrollContainer.new()   # çok kişi varsa taşmasın
	clip.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	clip.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	clip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	clip.mouse_filter = Control.MOUSE_FILTER_PASS   # tıklama şeride geçsin
	row.add_child(clip)
	_unassigned_row = HBoxContainer.new()
	_unassigned_row.add_theme_constant_override("separation", _fs(10))
	_unassigned_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	clip.add_child(_unassigned_row)
	_join_hint = _text("Katılmak için bir karta tıkla", 18, UITheme.TEXT_DIM)
	row.add_child(_join_hint)


func _on_dock_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT and _get_local_team() >= 0:
		_dock.accept_event()
		NetworkManager.request_change_team(-1)


## Takımdayken şerit tıklanabilir: üzerine gelince kenarı ve yazısı beyazlaşır
func _style_dock(hover: bool) -> void:
	var in_team := _get_local_team() >= 0
	var lit := hover and in_team
	_dock.add_theme_stylebox_override("panel", UITheme.style(PANEL_BG, UITheme.RADIUS, Color.WHITE if lit else PANEL_LINE, 1, 20 * _k, 0))
	_dock.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if in_team else Control.CURSOR_ARROW
	_join_hint.text = "Takımdan çıkmak için buraya tıkla" if in_team else "Katılmak için bir karta tıkla"
	_join_hint.add_theme_color_override("font_color", UITheme.TEXT if lit else UITheme.TEXT_DIM)


func _draw_leds() -> void:
	var mine := _get_local_team()
	for i in NetworkManager.TEAM_COUNT:
		var inset := 18.0 if i == mine else 36.0
		var r := Rect2(Vector2(CARD_STEP * i + inset, -2.0) * _k, Vector2(312.0 - inset * 2.0, 3.0) * _k)
		var col := Color(1, 1, 1, 0.14)
		if i == mine or NetworkManager.get_team_count(i) > 0:
			col = Color(TeamManager.get_color(i), 1.0 if i == mine else 0.7)
			_dock.draw_rect(r.grow(3.0 * _k), Color(col, 0.16))
		_dock.draw_rect(r, col)


## Sağ panel: harita resmi + ODA AYARLARI özeti
func _build_side() -> void:
	var panel := _panel(Rect2(1484, 130, 388, 568), 16, 16)
	_corner_brackets(panel, Color(1, 1, 1, 0.55), 12)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", _fs(14))
	panel.add_child(box)

	var photo := Control.new()
	photo.clip_contents = true
	photo.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(photo)
	_map_photo = TextureRect.new()
	_map_photo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_map_photo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_map_photo.self_modulate = Color(1.3, 1.3, 1.3)   # gece sahneleri panelde koyu kalıyor (MapPreviewBanner ile aynı)
	photo.add_child(_map_photo)
	_map_photo.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var grad := Gradient.new()
	grad.colors = PackedColorArray([Color(0, 0, 0, 0), Color(0.03, 0.04, 0.055, 0.92)])
	var gt := GradientTexture2D.new()
	gt.gradient = grad
	gt.width = 4
	gt.height = 128
	gt.fill_to = Vector2(0, 1)
	var shade := TextureRect.new()
	shade.texture = gt
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	photo.add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	shade.offset_top = -120.0 * _k
	var cap := VBoxContainer.new()
	cap.add_theme_constant_override("separation", 0)
	cap.alignment = BoxContainer.ALIGNMENT_END
	photo.add_child(cap)
	cap.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cap.offset_left = 14.0 * _k
	cap.offset_right = -14.0 * _k
	cap.offset_bottom = -12.0 * _k
	cap.add_child(_text("HARİTA", 18, UITheme.TEXT_DIM, _semi))
	_map_name = _text("", 20, UITheme.TEXT, UITheme.font_bold)
	_map_name.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED   # kodda çevrilip büyütülüyor
	_map_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	cap.add_child(_map_name)

	var head := HBoxContainer.new()
	box.add_child(head)
	head.custom_minimum_size.y = 30.0 * _k
	head.draw.connect(func() -> void: head.draw_rect(Rect2(0, head.size.y - 1.0, head.size.x, 1), Color(1, 1, 1, 0.14)))
	var title := _text("ODA AYARLARI", 18, UITheme.TEXT_DIM, _semi)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	_lock_lbl = _text("ŞİFRELİ", 17, UITheme.TEXT, _semi)
	head.add_child(_lock_lbl)
	_rules = VBoxContainer.new()
	_rules.add_theme_constant_override("separation", _fs(8))
	box.add_child(_rules)


## Sağ alt: üç başlatma şartı + HAZIRIM / OYUNU BAŞLAT
func _build_launch() -> void:
	var panel := _panel(Rect2(1094, 718, 778, 318), 22, 18)
	_corner_brackets(panel, Color(1, 1, 1, 0.55), 12)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", _fs(8))
	panel.add_child(col)
	for i in 3:
		var row := HBoxContainer.new()
		row.custom_minimum_size.y = 32.0 * _k
		row.add_theme_constant_override("separation", _fs(12))
		col.add_child(row)
		var box := Control.new()
		box.custom_minimum_size = Vector2(12, 12) * _k
		box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(box)
		var lbl := _text("", 19, UITheme.TEXT_DIM)
		lbl.set_meta("ok", false)
		row.add_child(lbl)
		box.draw.connect(func() -> void:
			var r := Rect2(Vector2.ZERO, box.size)
			if lbl.get_meta("ok"):
				box.draw_rect(r.grow(3.0 * _k), Color(1, 1, 1, 0.14))
				box.draw_rect(r, Color.WHITE)
			else:
				box.draw_rect(r.grow(-0.5), Color(1, 1, 1, 0.45), false, 1.0))
		lbl.set_meta("box", box)
		_checks.append(lbl)
	var fill := Control.new()
	fill.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(fill)

	var acts := HBoxContainer.new()
	acts.add_theme_constant_override("separation", _fs(14))
	acts.custom_minimum_size.y = 74.0 * _k
	col.add_child(acts)
	_ready_btn = Button.new()
	_ready_btn.pressed.connect(_on_ready_btn_pressed)
	_start_btn = Button.new()
	_start_btn.text = "OYUNU BAŞLAT"
	_start_btn.theme_type_variation = "PrimaryButton"
	_start_btn.pressed.connect(_on_start_btn_pressed)
	for b: Button in [_ready_btn, _start_btn]:
		b.focus_mode = Control.FOCUS_NONE
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.add_theme_font_size_override("font_size", _fs(23))
		b.custom_minimum_size.x = 100.0 * _k   # iki düğme eşit genişlikte paylaşsın
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.clip_text = true
		acts.add_child(b)
	_wait_lbl = _text("", 19, UITheme.TEXT_DIM, _semi)
	_wait_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_wait_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_wait_lbl.size_flags_vertical = Control.SIZE_FILL
	_wait_lbl.custom_minimum_size.x = 100.0 * _k
	_wait_lbl.clip_text = true
	_wait_lbl.add_theme_stylebox_override("normal", UITheme.style(Color(0.04, 0.05, 0.07, 0.55), UITheme.RADIUS, Color(1, 1, 1, 0.14), 1, 0, 0))
	acts.add_child(_wait_lbl)


func _fit_settings_card() -> void:
	if _settings_card == null:
		return
	var vp := get_viewport_rect().size
	_settings_card.custom_minimum_size = SETTINGS_CARD_SIZE.min(vp - Vector2(64, 64))
	_settings_card.reset_size()


## ⚙ Ayarlar penceresi: tam ekran katman (bulanık + karartılmış arka plan, dışına tıklayınca/ESC kapanır)
## + ortada kart. Host düzenler; diğerleri aynı pencereyi salt-okunur görür.
func _build_settings_modal() -> void:
	_settings_modal = Control.new()
	_settings_modal.set_anchors_preset(Control.PRESET_FULL_RECT)
	_settings_modal.mouse_filter = Control.MOUSE_FILTER_STOP
	_settings_modal.visible = false
	add_child(_settings_modal)

	var blur := ColorRect.new()
	blur.set_anchors_preset(Control.PRESET_FULL_RECT)
	blur.mouse_filter = Control.MOUSE_FILTER_STOP
	_blur_mat = ShaderMaterial.new()
	_blur_mat.shader = preload("res://scenes/ui/BlurBackdrop.gdshader")
	blur.material = _blur_mat
	blur.gui_input.connect(func(e: InputEvent) -> void:
		var mb := e as InputEventMouseButton
		if mb and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			_close_settings())
	_settings_modal.add_child(blur)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_settings_modal.add_child(center)
	_settings_card = _build_settings_panel()
	center.add_child(_settings_card)


var _chat: ChatBox = null
var _settings_tween: Tween = null


func _open_settings() -> void:
	_load_draft()
	if _settings_tween != null and _settings_tween.is_valid():
		_settings_tween.kill()
	if _chat != null:
		_chat.enabled = false
	_settings_modal.visible = true
	_fit_settings_card()
	_settings_card.pivot_offset = _settings_card.size * 0.5
	_settings_card.modulate.a = 0.0
	_settings_card.scale = Vector2(0.96, 0.96)
	var tw := create_tween().set_parallel(true)
	_settings_tween = tw
	tw.tween_method(func(v: float) -> void: _blur_mat.set_shader_parameter("amount", v), 0.0, 1.0, 0.18)
	tw.tween_property(_settings_card, "modulate:a", 1.0, 0.16)
	tw.tween_property(_settings_card, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## Kapat = taslağı at (değişiklikler uygulanmaz). Kaydet önce _apply_draft çağırır.
func _close_settings() -> void:
	if not _settings_modal.visible:
		return
	if _settings_tween != null and _settings_tween.is_valid():
		_settings_tween.kill()
	_hide_info_popup()
	_pw_input.text = ""
	var tw := create_tween().set_parallel(true)
	_settings_tween = tw
	tw.tween_method(func(v: float) -> void: _blur_mat.set_shader_parameter("amount", v), 1.0, 0.0, 0.14)
	tw.tween_property(_settings_card, "modulate:a", 0.0, 0.12)
	tw.chain().tween_callback(func() -> void:
		_settings_modal.visible = false
		if _chat != null:
			_chat.enabled = true)


## ODA AYARLARI kartı (ODA KUR ile aynı yatay düzen): solda harita, sağda ayarlar, altta sabit KAPAT/KAYDET.
## TASLAK mantığı — kontroller sadece taslağı değiştirir, [KAYDET] hepsini birlikte uygular,
## [KAPAT]/✕/ESC/dışına tıklama taslağı atar.
func _build_settings_panel() -> Control:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UITheme.style(Color(UITheme.BG, 0.9), 23, UITheme.BORDER, 1, 36, 24))
	UITheme.add_brackets(panel, UITheme.FRAME, 30)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	panel.add_child(box)

	var head := HBoxContainer.new()
	box.add_child(head)
	var title := UITheme.label("ODA AYARLARI", 28, UITheme.TEXT, UITheme.font_bold)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(title)
	var close_x := Button.new()
	close_x.text = "✕"
	close_x.theme_type_variation = "GhostButton"
	close_x.focus_mode = Control.FOCUS_NONE
	close_x.tooltip_text = "Kaydetmeden kapat (ESC)"
	close_x.pressed.connect(_close_settings)
	head.add_child(close_x)

	# Gövde sığmazsa (büyük UI ölçeği) kayar; başlık ve KAYDET sabit kalır
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(scroll)
	_settings_body = HBoxContainer.new()
	_settings_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_settings_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_settings_body.add_theme_constant_override("separation", 42)
	scroll.add_child(_settings_body)

	_map_option = MAP_PREVIEW_BANNER.new()
	_map_option.size_flags_stretch_ratio = 1.06
	_map_option.map_selected.connect(func(_i: int) -> void: _update_draft_ui())
	_settings_body.add_child(_map_option)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 18)
	_settings_body.add_child(col)

	# Takım boyutu: 2v2v2v2 … 5v5v5v5
	var formats: Array[String] = []
	for s in range(NetworkManager.TEAM_SIZE_MIN, NetworkManager.TEAM_SIZE_MAX + 1):
		formats.append(NetworkManager.get_format_text(s))
	_size_option = _make_picker(formats)
	col.add_child(_setting_field("FORMAT", _size_option, "size",
		"Her takımdaki oyuncu sayısını belirler (2v2v2v2 – 5v5v5v5). Bazı küçük haritalarda üst sınır daha düşük olabilir."))

	# Oyun modu + silah yan yana
	var duo := HBoxContainer.new()
	duo.add_theme_constant_override("separation", 20)
	col.add_child(duo)
	_play_mode_option = _make_picker(["TAKIMLI", "HERKES TEK"])
	duo.add_child(_setting_field("OYUN MODU", _play_mode_option, "play",
		"TAKIMLI: 4 takım halinde mücadele edilir.\nHERKES TEK: Herkes tek başına savaşır, takım arkadaşı yoktur."))
	_weapon_option = _make_picker(["NORMAL", "SADECE BIÇAK"])
	duo.add_child(_setting_field("SİLAH", _weapon_option, "weapon",
		"NORMAL: Her operatör kendi silahıyla başlar.\nSADECE BIÇAK: Yalnızca yakın dövüş bıçağı kullanılır (Özel Silah gücü kapalıdır)."))

	# Oyun türü: kartlı / süreli + yanında kart sayısı / süre (yalnız biri görünür)
	var type_row := HBoxContainer.new()
	type_row.add_theme_constant_override("separation", 10)
	_mode_option = _make_picker(["KARTLI", "SÜRELİ"])
	type_row.add_child(_mode_option)
	_minutes_spin = _make_stepper(NetworkManager.MATCH_MINUTES_MIN, NetworkManager.MATCH_MINUTES_MAX,
		NetworkManager.MATCH_MINUTES_DEFAULT, "%d dk")
	_minutes_spin.snap = 5   # düğmeler 5'er dk (elle yazım serbest)
	type_row.add_child(_minutes_spin)
	_cards_option = _make_stepper(NetworkManager.CARD_COUNT_MIN, NetworkManager.CARD_COUNT_MAX,
		NetworkManager.CARD_COUNT_MIN, "%d kart")
	type_row.add_child(_cards_option)
	col.add_child(_setting_field("OYUN TÜRÜ", type_row, "win",
		"KARTLI: Haritadaki kartları toplayıp çıkış kapısını açan kazanır.\nSÜRELİ: Süre dolduğunda en çok öldürmeye sahip taraf kazanır."))

	# Özel güç: normal / sınırsız (B) / kapalı
	var powers: Array[String] = []
	for pm: String in NetworkManager.POWER_MODES:
		powers.append(POWER_MODE_NAMES[pm])
	_power_mode_option = _make_picker(powers)
	col.add_child(_setting_field("ÖZEL GÜÇ", _power_mode_option, "power",
		"NORMAL: Haritada rastgele güçler doğar.\nSINIRSIZ: B tuşuyla istediğin gücü seçersin (her gücün kendi bekleme süresi vardır).\nKAPALI: Maçta özel güç kullanılmaz."))

	# Bot zorluğu (NetworkManager.BOT_DIFFICULTIES sırasıyla: easy / medium / hard)
	var diffs: Array[String] = []
	for d: String in NetworkManager.BOT_DIFFICULTIES:
		diffs.append(BOT_DIFF_NAMES[d])
	_bot_diff_option = _make_picker(diffs)
	col.add_child(_setting_field("BOTLAR", _bot_diff_option, "bots"))

	# Şifre: mevcut durum başlığın sağında; (host) yeni şifre yaz VEYA kaldır işaretle
	_pw_row = HBoxContainer.new()
	_pw_row.add_theme_constant_override("separation", 10)
	col.add_child(_setting_field("ŞİFRE", _pw_row, "pw"))
	_pw_status = _setting_notes["pw"]
	_pw_input = LineEdit.new()
	_pw_input.secret = true
	_pw_input.max_length = 24
	_pw_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pw_input.text_changed.connect(func(t: String) -> void:
		if not t.strip_edges().is_empty():
			_pw_remove.set_pressed_no_signal(false)
		_update_draft_ui())
	_pw_input.text_submitted.connect(func(_t: String) -> void: _on_save_settings())
	_pw_row.add_child(_pw_input)
	_pw_remove = Button.new()
	_pw_remove.text = "Şifreyi kaldır"
	_pw_remove.toggle_mode = true
	_pw_remove.theme_type_variation = "GhostButton"
	_pw_remove.focus_mode = Control.FOCUS_NONE
	_pw_remove.toggled.connect(func(on: bool) -> void:
		if on:
			_pw_input.text = ""
		_update_draft_ui())
	_pw_row.add_child(_pw_remove)

	# Kaydedilecek değişikliklerin özeti
	_draft_note = UITheme.label("", 20, UITheme.TEXT_DIM)
	_draft_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_draft_note.visible = false   # kullanıcı: "Kaydedilince: …" / "Değişiklik yok" yazmasın (KAYDET aktif/pasif mantığı aynen)
	box.add_child(_draft_note)

	# Alt şerit: ipucu | KAPAT (taslağı at) / KAYDET (uygula)
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 17)
	box.add_child(footer)
	_settings_hint = UITheme.label("", 20, UITheme.TEXT_DIM)
	_settings_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_settings_hint.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	footer.add_child(_settings_hint)
	var cancel := Button.new()
	cancel.text = "Kapat"
	cancel.theme_type_variation = "GhostButton"
	cancel.custom_minimum_size = Vector2(183, 72)
	cancel.focus_mode = Control.FOCUS_NONE
	cancel.pressed.connect(_close_settings)
	footer.add_child(cancel)
	_save_btn = Button.new()
	_save_btn.text = "KAYDET"
	_save_btn.theme_type_variation = "PrimaryButton"
	_save_btn.custom_minimum_size = Vector2(360, 72)
	_save_btn.add_theme_font_size_override("font_size", 25)
	_save_btn.focus_mode = Control.FOCUS_NONE
	_save_btn.pressed.connect(_on_save_settings)
	footer.add_child(_save_btn)
	return panel


func _make_picker(items: Array[String]) -> SEGMENT_PICKER:
	var p := SEGMENT_PICKER.new()
	for t: String in items:
		p.add_item(t)
	p.item_selected.connect(func(_i: int) -> void: _update_draft_ui())
	return p


func _make_stepper(lo: int, hi: int, value: int, fmt: String) -> NUMBER_STEPPER:
	var n := NUMBER_STEPPER.new()
	n.min_value = lo
	n.max_value = hi
	n.value = value
	n.fmt = fmt
	n.control_height = 50.0
	n.value_changed.connect(func(_v: int) -> void: _update_draft_ui())
	return n


## Başlık solda (+ isteğe bağlı 'i' bilgi ikonu), kısa açıklama (`_setting_notes[key]`) sağda, altında kontrol
func _setting_field(caption: String, control: Control, key: String, help_text: String = "") -> Control:
	var field := VBoxContainer.new()
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	field.add_theme_constant_override("separation", 8)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	field.add_child(head)
	var cap := UITheme.label(caption, 18, UITheme.TEXT_DIM, UITheme.font_caps)
	cap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(cap)
	if not help_text.is_empty():
		head.add_child(_make_info_badge(caption, help_text))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(spacer)
	var note := UITheme.label("", 16, UITheme.TEXT_DIM)
	note.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(note)
	_setting_notes[key] = note
	field.add_child(control)
	return field


## Başlık yanı 'i' bilgi düğmesi — fare ile üzerine gelince Oda Kur tarzı kompakt cam panel açar
func _make_info_badge(title_text: String, help_text: String) -> Control:
	var btn := Button.new()
	btn.text = "i"
	btn.focus_mode = Control.FOCUS_NONE
	btn.custom_minimum_size = Vector2(28, 26)
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	btn.mouse_default_cursor_shape = Control.CURSOR_HELP
	btn.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	btn.add_theme_font_override("font", UITheme.font_mono)
	btn.add_theme_font_size_override("font_size", 14)
	btn.add_theme_color_override("font_color", UITheme.TEXT_DIM)
	btn.add_theme_color_override("font_hover_color", UITheme.TEXT)
	btn.add_theme_stylebox_override("normal", UITheme.style(Color(UITheme.SURFACE, 0.72), UITheme.RADIUS, UITheme.BORDER, 1, 4, 2))
	btn.add_theme_stylebox_override("hover", UITheme.style(Color(UITheme.SURFACE_3, 0.92), UITheme.RADIUS, Color(1, 1, 1, 0.35), 1, 4, 2))
	btn.add_theme_stylebox_override("pressed", UITheme.style(Color(UITheme.SURFACE_3, 1.0), UITheme.RADIUS, Color(1, 1, 1, 0.45), 1, 4, 2))
	btn.mouse_entered.connect(func() -> void: _show_info_popup(btn, title_text, help_text))
	btn.mouse_exited.connect(_hide_info_popup)
	btn.hidden.connect(_hide_info_popup)
	return btn


func _ensure_info_popup() -> void:
	if _info_popup != null:
		return
	_info_popup = PanelContainer.new()
	_info_popup.top_level = true
	_info_popup.z_index = 200
	_info_popup.visible = false
	_info_popup.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var st := UITheme.style(Color(UITheme.BG, 0.94), 16, UITheme.BORDER, 1, 18, 14)
	st.shadow_color = Color(0, 0, 0, 0.55)
	st.shadow_size = 18
	_info_popup.add_theme_stylebox_override("panel", st)
	UITheme.add_brackets(_info_popup, UITheme.FRAME, 11)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_info_popup.add_child(vbox)

	_info_popup_title = UITheme.label("", 15, UITheme.ACCENT, UITheme.font_caps)
	_info_popup_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(_info_popup_title)

	var sep := ColorRect.new()
	sep.color = Color(1, 1, 1, 0.12)
	sep.custom_minimum_size = Vector2(0, 1)
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(sep)

	_info_popup_body = UITheme.label("", 15, UITheme.TEXT)
	_info_popup_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info_popup_body.custom_minimum_size = Vector2(320, 0)
	_info_popup_body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(_info_popup_body)

	add_child(_info_popup)


func _show_info_popup(anchor: Control, title_text: String, help_text: String) -> void:
	_ensure_info_popup()
	_info_popup_title.text = tr(title_text)
	_info_popup_body.text = tr(help_text)
	_info_popup.reset_size()
	_info_popup.visible = true
	var rect := anchor.get_global_rect()
	var psize := _info_popup.get_combined_minimum_size()
	var vp := get_viewport_rect().size
	var pos := Vector2(rect.end.x + 12.0, rect.position.y - 6.0)
	if pos.x + psize.x > vp.x - 16.0:
		pos.x = rect.position.x - psize.x - 12.0
	pos.y = clampf(pos.y, 16.0, vp.y - psize.y - 16.0)
	_info_popup.global_position = pos
	if _info_popup_tween:
		_info_popup_tween.kill()
	_info_popup.modulate.a = 0.0
	_info_popup_tween = create_tween()
	_info_popup_tween.tween_property(_info_popup, "modulate:a", 1.0, 0.1)


func _hide_info_popup() -> void:
	if _info_popup == null:
		return
	if _info_popup_tween:
		_info_popup_tween.kill()
	_info_popup.visible = false


## Pencere açılırken taslağı mevcut ayarlardan doldur
func _load_draft() -> void:
	var map_id: String = NetworkManager.get_map_info()["id"]
	for i in NetworkManager.MAPS.size():
		if NetworkManager.MAPS[i]["id"] == map_id:
			_map_option.select(i)
	_size_option.select(NetworkManager.get_team_size() - NetworkManager.TEAM_SIZE_MIN)
	_pw_input.text = NetworkManager.get_room_password()
	_pw_remove.set_pressed_no_signal(false)
	_power_mode_option.select(NetworkManager.POWER_MODES.find(NetworkManager.get_power_mode()))
	_weapon_option.select(1 if NetworkManager.get_weapon_mode() == "knife" else 0)
	_bot_diff_option.select(NetworkManager.BOT_DIFFICULTIES.find(NetworkManager.get_bot_difficulty()))
	var is_host := NetworkManager.is_host()
	_weapon_option.disabled = not is_host
	_bot_diff_option.disabled = not is_host
	_map_option.set_disabled(not is_host)
	_size_option.disabled = not is_host
	_power_mode_option.disabled = not is_host
	_play_mode_option.select(1 if NetworkManager.is_deathmatch() else 0)
	_play_mode_option.disabled = not is_host
	_mode_option.select(1 if NetworkManager.get_win_mode() == "timed" else 0)
	_minutes_spin.set_value_no_signal(NetworkManager.get_match_minutes())
	_mode_option.disabled = not is_host
	_cards_option.set_value_no_signal(NetworkManager.get_card_count())
	_cards_option.set_disabled(not is_host)
	_minutes_spin.set_disabled(not is_host)
	_pw_row.visible = is_host
	_save_btn.visible = is_host
	_settings_hint.text = "Değişiklikler KAYDET'e basınca uygulanır" if is_host else "Sadece oda sahibi değiştirebilir"
	_update_draft_ui()


## Taslak ile mevcut ayar farkı → özet metni + KAYDET aktif/pasif
func _update_draft_ui() -> void:
	var has_pw: bool = NetworkManager.room_settings.get("has_password", false)
	_pw_status.text = "Şifreli" if has_pw else "Açık oda"
	_pw_status.add_theme_color_override("font_color", UITheme.ACCENT if has_pw else UITheme.TEXT_DIM)
	_pw_remove.disabled = not has_pw
	var changes: PackedStringArray = []
	var new_map: Dictionary = NetworkManager.MAPS[_map_option.selected]
	# Haritanın kaldırmadığı formatlar seçilemez; seçili format sınırı aşıyorsa sınıra çekilir
	var map_max := NetworkManager.get_map_max_team(new_map["id"])
	for i in _size_option.item_count:
		_size_option.set_item_disabled(i, NetworkManager.TEAM_SIZE_MIN + i > map_max)
	if NetworkManager.TEAM_SIZE_MIN + _size_option.selected > map_max:
		_size_option.select(map_max - NetworkManager.TEAM_SIZE_MIN)
	if new_map["id"] != NetworkManager.get_map_info()["id"]:
		changes.append(tr("harita → %s") % tr(new_map["name"]))
	var new_size := NetworkManager.TEAM_SIZE_MIN + _size_option.selected
	if new_size != NetworkManager.get_team_size():
		changes.append(tr("format → %s") % NetworkManager.get_format_text(new_size))
		var overflow := 0
		for tid in NetworkManager.TEAM_COUNT:
			overflow += maxi(NetworkManager.get_team_count(tid) - new_size, 0)
		if overflow > 0:
			changes.append(tr("%d oyuncu takımından çıkar") % overflow)
	var cur_pm: String = NetworkManager.get_play_mode()
	var new_pm := "deathmatch" if _play_mode_option.selected == 1 else "team"
	if new_pm != cur_pm:
		changes.append(tr("mod → herkes tek") if new_pm == "deathmatch" else tr("mod → takımlı"))
	var cur_mode: String = NetworkManager.get_win_mode()
	var new_mode := "timed" if _mode_option.selected == 1 else "cards"
	var new_minutes: int = _minutes_spin.get_value()
	_minutes_spin.visible = new_mode == "timed"
	_cards_option.visible = new_mode == "cards"
	_cards_option.set_disabled((not NetworkManager.is_host()) or new_pm == "deathmatch")
	if new_pm == "deathmatch":
		_cards_option.set_value_no_signal(1)
	var new_cards: int = _cards_option.get_value()
	if new_mode == "cards" and new_pm != "deathmatch" and new_cards != NetworkManager.get_card_count():
		changes.append(tr("kart sayısı → %d") % new_cards)
	if new_mode != cur_mode:
		if new_mode == "timed":
			changes.append(tr("tür → süreli, %d dk") % new_minutes)
		else:
			changes.append(tr("tür → kartlı"))
	elif new_mode == "timed" and new_minutes != NetworkManager.get_match_minutes():
		changes.append(tr("süre → %d dk") % new_minutes)
	var new_weapon := "knife" if _weapon_option.selected == 1 else "normal"
	if new_weapon != NetworkManager.get_weapon_mode():
		changes.append(tr("silah → sadece bıçak") if new_weapon == "knife" else tr("silah → normal"))
	var new_diff: String = NetworkManager.BOT_DIFFICULTIES[_bot_diff_option.selected]
	if new_diff != NetworkManager.get_bot_difficulty():
		changes.append(tr("botlar → %s") % tr(BOT_DIFF_NAMES[new_diff]))
	# Özel güç her silah modunda seçilebilir (bıçakta özel silah doğmaz/seçilmez — PowerupManager)
	_power_mode_option.disabled = not NetworkManager.is_host()
	var new_pow: String = NetworkManager.POWER_MODES[_power_mode_option.selected]
	if new_pow != NetworkManager.get_power_mode():
		changes.append(tr("özel güç → %s") % tr(POWER_MODE_NAMES[new_pow]))
	_setting_notes["size"].text = tr("%d oyuncu") % (new_size * NetworkManager.TEAM_COUNT)
	var cur_pw := NetworkManager.get_room_password()
	var new_pw := _pw_input.text.strip_edges()
	if _pw_remove.button_pressed and has_pw:
		changes.append(tr("şifre kaldırılacak"))
	elif not new_pw.is_empty() and new_pw != cur_pw:
		changes.append(tr("şifre değişecek") if has_pw else tr("şifre eklenecek"))
	_save_btn.disabled = changes.is_empty()
	if not NetworkManager.is_host():
		_draft_note.text = ""
	elif changes.is_empty():
		_draft_note.text = "Değişiklik yok"
		_draft_note.add_theme_color_override("font_color", Color(UITheme.TEXT_DIM, 0.7))
	else:
		_draft_note.text = tr("Kaydedilince: %s") % ", ".join(changes)
		_draft_note.add_theme_color_override("font_color", UITheme.ACCENT)


## KAYDET: taslağı tek seferde uygula, pencereyi kapat
func _on_save_settings() -> void:
	if not NetworkManager.is_host() or _save_btn.disabled:
		return
	var new_map: String = NetworkManager.MAPS[_map_option.selected]["id"]
	if new_map != NetworkManager.get_map_info()["id"]:
		NetworkManager.set_map(new_map)
	var new_size := NetworkManager.TEAM_SIZE_MIN + _size_option.selected
	if new_size != NetworkManager.get_team_size():
		NetworkManager.set_team_size(new_size)
	var new_pm := "deathmatch" if _play_mode_option.selected == 1 else "team"
	if new_pm != NetworkManager.get_play_mode():
		NetworkManager.set_play_mode(new_pm)
	var new_mode := "timed" if _mode_option.selected == 1 else "cards"
	if new_mode != NetworkManager.get_win_mode():
		NetworkManager.set_win_mode(new_mode)
	var new_minutes: int = _minutes_spin.get_value()
	if new_mode == "timed" and new_minutes != NetworkManager.get_match_minutes():
		NetworkManager.set_match_minutes(new_minutes)
	var new_cards: int = _cards_option.get_value()
	if new_mode == "cards" and new_pm != "deathmatch" and new_cards != NetworkManager.get_card_count():
		NetworkManager.set_card_count(new_cards)
	var new_weapon := "knife" if _weapon_option.selected == 1 else "normal"
	if new_weapon != NetworkManager.get_weapon_mode():
		NetworkManager.set_weapon_mode(new_weapon)
	var new_diff: String = NetworkManager.BOT_DIFFICULTIES[_bot_diff_option.selected]
	if new_diff != NetworkManager.get_bot_difficulty():
		NetworkManager.set_bot_difficulty(new_diff)
	var new_pow: String = NetworkManager.POWER_MODES[_power_mode_option.selected]
	if new_pow != NetworkManager.get_power_mode():
		NetworkManager.set_power_mode(new_pow)
	var pw := _pw_input.text.strip_edges()
	if _pw_remove.button_pressed:
		NetworkManager.set_room_password("")
	elif not pw.is_empty() and pw != NetworkManager.get_room_password():
		NetworkManager.set_room_password(pw)
	_close_settings()


func _on_settings_changed() -> void:
	_refresh_settings()
	_refresh_player_list()
	# Pencere açıkken ayarlar başka yerden değişirse (ör. host devri) farkı yeniden hesapla
	if _settings_modal and _settings_modal.visible:
		_update_draft_ui()


## Sağ paneldeki harita + oda ayarları özeti (pencere taslağına dokunmaz)
func _refresh_settings() -> void:
	if _rules == null:
		return
	var m := NetworkManager.get_map_info()
	_map_photo.texture = MAP_THUMB.full_texture(String(m["id"]))
	_map_name.text = UITheme.upper_tr(tr(String(m["name"])))
	_lock_lbl.visible = NetworkManager.room_settings.get("has_password", false)
	for c in _rules.get_children():
		_rules.remove_child(c)
		c.queue_free()
	var has_bots := false
	for pid: int in NetworkManager.players:
		if NetworkManager.is_bot(pid):
			has_bots = true
	_add_rule("Oyuncu", "%d / %d" % [NetworkManager.players.size(), NetworkManager.get_max_players()])
	_add_rule("Format", NetworkManager.get_format_text())
	_add_rule("Oyun modu", _mode_text())
	_add_rule("Güçler", POWER_MODE_NAMES[NetworkManager.get_power_mode()])
	_add_rule("Silah", "SADECE BIÇAK" if NetworkManager.get_weapon_mode() == "knife" else "NORMAL")
	if has_bots:
		_add_rule("Botlar", BOT_DIFF_NAMES[NetworkManager.get_bot_difficulty()])


func _add_rule(cap: String, value: String) -> void:
	var row := HBoxContainer.new()
	row.custom_minimum_size.y = 30.0 * _k
	var c := _text(cap, 19, UITheme.TEXT_DIM)
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(c)
	row.add_child(_text(value, 19, UITheme.TEXT, _semi))
	_rules.add_child(row)


## "TAKIMLI / 2 KARTLI", "HERKES TEK / 30 DK" (kullanıcının yazım biçimi)
func _mode_text() -> String:
	var timed := NetworkManager.get_win_mode() == "timed"
	if NetworkManager.is_deathmatch():
		return tr("HERKES TEK / %d DK") % NetworkManager.get_match_minutes() if timed else tr("HERKES TEK / 1 KARTLI")
	return tr("TAKIMLI / %d DK") % NetworkManager.get_match_minutes() if timed \
		else tr("TAKIMLI / %d KARTLI") % NetworkManager.get_card_count()


## Odanın kayıtlı güç ayarı (alan yoksa açık say)
func _current_powers() -> bool:
	return bool(NetworkManager.room_settings.get("powers", true))


# ─────────────────────────────────────────────
#  Botlar
# ─────────────────────────────────────────────

## Bot ekle/çıkar: sadece host ve maç dışında
func _can_edit_bots() -> bool:
	return NetworkManager.is_host() and not NetworkManager.is_game_running()


func _on_add_bot(team_id: int) -> void:
	if not _can_edit_bots():
		return
	NetworkManager.add_bot(team_id)   # dolu ise 0 döner, liste yayını _refresh_player_list'i tetikler


func _on_remove_bot(peer_id: int) -> void:
	if not _can_edit_bots():
		return
	NetworkManager.remove_bot(peer_id)


# ─────────────────────────────────────────────
#  Girdi
# ─────────────────────────────────────────────

## Steam overlay davet penceresi. Overlay kapalıysa (oyun Steam dışından açılınca olabilir) kodu paylaşmayı söyler.
func _on_invite_pressed() -> void:
	if SteamManager.open_invite_dialog():
		return
	DisplayServer.clipboard_set(RoomManager.room_code)
	_invite_btn.text = "Steam arayüzü kapalı — kod kopyalandı"
	await get_tree().create_timer(2.5).timeout
	if is_instance_valid(_invite_btn):
		_invite_btn.text = "ARKADAŞ DAVET ET"


func _on_copy_code() -> void:
	DisplayServer.clipboard_set(RoomManager.room_code)
	_copy_btn.text = "KOPYALANDI"
	await get_tree().create_timer(1.5).timeout
	if is_instance_valid(_copy_btn):
		_copy_btn.text = "KOPYALA"


func _on_ready_btn_pressed() -> void:
	NetworkManager.set_ready(not _is_local_ready())


func _on_start_btn_pressed() -> void:
	if NetworkManager.is_host():
		GameManager.start_game()


func _on_game_started() -> void:
	pass  # GameManager sahne geçişini halleder


func _on_host_migrated() -> void:
	_update_room_info()
	_refresh_settings()
	_refresh_player_list()


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.keycode == KEY_ESCAPE and event.pressed and not event.echo:
		# Ayarlar açıksa ESC sadece pencereyi kapatır
		if _settings_modal and _settings_modal.visible:
			_close_settings()
		else:
			_on_back_pressed()
		get_viewport().set_input_as_handled()


func _on_back_pressed() -> void:
	NetworkManager.disconnect_all()
	get_tree().change_scene_to_file("res://scenes/main/Main.tscn")


# ─────────────────────────────────────────────
#  Durum
# ─────────────────────────────────────────────

func _get_local_team() -> int:
	return NetworkManager.players.get(NetworkManager.get_local_id(), {}).get("team_id", -1)


func _is_local_ready() -> bool:
	return NetworkManager.players.get(NetworkManager.get_local_id(), {}).get("is_ready", false)


func _update_room_info() -> void:
	_room_name_lbl.text = NetworkManager.room_name if not NetworkManager.room_name.is_empty() else tr("Oda")
	_room_code_lbl.text = RoomManager.room_code if not RoomManager.room_code.is_empty() else "-------"


func _refresh_player_list() -> void:
	if _cards.is_empty():
		return
	var local_id := NetworkManager.get_local_id()
	var local_team := _get_local_team()
	var is_host := NetworkManager.is_host()
	var my_name := String(NetworkManager.players.get(local_id, {}).get("name", ""))

	# Takımlara dağıt
	var per_team: Array = []
	for i in NetworkManager.TEAM_COUNT:
		per_team.append([] as Array[Dictionary])
	var unassigned: Array[int] = []
	var fresh: Array[int] = []
	var seen: Dictionary = {}
	var ready_count := 0
	for pid: int in NetworkManager.players:
		var data: Dictionary = NetworkManager.players[pid]
		var tid: int = data.get("team_id", -1)
		var bot := NetworkManager.is_bot(pid)
		var is_ready: bool = data.get("is_ready", false)
		if is_ready:
			ready_count += 1
		seen[pid] = tid
		if tid < 0 or tid >= NetworkManager.TEAM_COUNT:
			unassigned.append(pid)
			continue
		if not _team_of.is_empty() and int(_team_of.get(pid, -1)) != tid:
			fresh.append(pid)
		(per_team[tid] as Array[Dictionary]).append({"id": pid, "name": String(data.get("name", "???")), "ready": is_ready or bot,
			"host": pid == 1, "bot": bot, "me": pid == local_id, "removable": bot and _can_edit_bots()})
	_team_of = seen

	# Bot ekleme: sadece host, maç dışında, oda dolu değilken
	var can_add_bot := _can_edit_bots() and NetworkManager.players.size() < NetworkManager.get_max_players()
	for i in _cards.size():
		_cards[i].refresh(per_team[i], NetworkManager.get_team_size(), can_add_bot, my_name, fresh)
	_dock.queue_redraw()

	# İzleyiciler (takım seçmeyenler)
	for child in _unassigned_row.get_children():
		child.queue_free()
	for pid in unassigned:
		var is_me := pid == local_id
		var chip := PanelContainer.new()
		chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		chip.mouse_filter = Control.MOUSE_FILTER_PASS
		chip.add_theme_stylebox_override("panel", UITheme.style(Color(1, 1, 1, 0.06), 4,
			Color(1, 1, 1, 0.9 if is_me else 0.36), 1, 14 * _k, 3 * _k))
		var chip_lbl := _text(String(NetworkManager.players[pid].get("name", "???")), 19, UITheme.TEXT, _semi)
		chip_lbl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED   # oyuncu adı çevrilmesin
		if is_me or MUTES.can_mute(pid):
			var chip_row := HBoxContainer.new()
			chip_row.add_theme_constant_override("separation", _fs(8))
			if pid == 1:   # oda sahibi
				chip_row.add_child(ICONS.make("crown", 20.0 * _k, UITheme.ACCENT))
			chip_row.add_child(chip_lbl)
			if is_me or MUTES.can_mute_voice(pid):
				chip_row.add_child(VOICE_WAVE.make(pid, 18.0 * _k))
			if MUTES.can_mute_voice(pid):
				chip_row.add_child(MUTE_BUTTON.make(pid, Vector2(34, 28) * _k, 20.0 * _k, "voice"))
			if not is_me:
				chip_row.add_child(MUTE_BUTTON.make(pid, Vector2(34, 28) * _k, 20.0 * _k))
			chip.add_child(chip_row)
		else:
			chip.add_child(chip_lbl)
		_unassigned_row.add_child(chip)
	_style_dock(_dock.get_global_rect().has_point(_dock.get_global_mouse_position()))

	# Başlatma şartları
	var total := NetworkManager.players.size()
	var balanced := NetworkManager._are_teams_balanced()
	var all_ready := ready_count == total and total > 0
	_set_check(0, unassigned.is_empty(), tr("Herkes takım seçmeli"))
	_set_check(1, balanced, tr("En az 2 oyuncu olmalı") if NetworkManager.is_deathmatch() else tr("Takımlar eşit olmalı"))
	_set_check(2, all_ready, tr("Herkes hazır olmalı (%d / %d)") % [ready_count, total])

	# Düğmeler
	var can_start := balanced and unassigned.is_empty() and all_ready
	_settings_btn.visible = is_host
	_start_btn.visible = is_host
	_start_btn.disabled = not can_start
	_wait_lbl.visible = not is_host
	_wait_lbl.text = "ODA SAHİBİ BAŞLATACAK" if can_start else "ŞARTLAR BEKLENİYOR"
	_wait_lbl.add_theme_color_override("font_color", UITheme.TEXT if can_start else UITheme.TEXT_DIM)
	_style_ready_button(_is_local_ready(), local_team)
	_refresh_settings()   # oyuncu sayısı + bot satırı

	# El feneri ışığı kendi takımının rengine döner
	_light_color = TeamManager.get_color(local_team).lerp(UITheme.ACCENT, 0.35) if local_team >= 0 else UITheme.ACCENT


func _set_check(index: int, ok: bool, text: String) -> void:
	var lbl := _checks[index]
	lbl.text = text
	lbl.add_theme_color_override("font_color", UITheme.TEXT if ok else UITheme.TEXT_DIM)
	lbl.set_meta("ok", ok)
	(lbl.get_meta("box") as Control).queue_redraw()


func _style_ready_button(ready_flag: bool, local_team: int) -> void:
	if ready_flag:
		# Hazırken BEYAZ (kullanıcı: takım rengi değil)
		_ready_btn.text = "HAZIRSIN"
		_ready_btn.tooltip_text = "Tıkla: hazır durumunu iptal et"
		_ready_btn.theme_type_variation = ""
		_ready_btn.add_theme_stylebox_override("normal", UITheme.style(Color(1, 1, 1, 0.13), UITheme.RADIUS, Color.WHITE, 2))
		_ready_btn.add_theme_stylebox_override("hover", UITheme.style(Color(1, 1, 1, 0.2), UITheme.RADIUS, Color.WHITE, 2))
		_ready_btn.add_theme_stylebox_override("pressed", UITheme.style(Color(1, 1, 1, 0.08), UITheme.RADIUS, Color.WHITE, 2))
		for key: String in ["font_color", "font_hover_color", "font_pressed_color"]:
			_ready_btn.add_theme_color_override(key, Color.WHITE)
	else:
		_ready_btn.text = "HAZIRIM"
		_ready_btn.tooltip_text = "" if local_team >= 0 else "Maç başlamadan önce bir takım seçmelisin"
		for key: String in ["normal", "hover", "pressed"]:
			_ready_btn.remove_theme_stylebox_override(key)
		for key: String in ["font_color", "font_hover_color", "font_pressed_color"]:
			_ready_btn.remove_theme_color_override(key)
		# Host'ta da client'ta da aynı birincil görünüm (kehribar çerçeve + fener/toz — kullanıcı isteği)
		_ready_btn.theme_type_variation = "PrimaryButton"
		preload("res://scenes/ui/ButtonGlow.gd").attach(_ready_btn)   # "HAZIRSIN" düz varyasyondan dönüşte; düz iken kendini gizler
