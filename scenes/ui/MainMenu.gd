## MainMenu.gd
## Giriş ekranı (BF1 düzeni): solda oyun kimliği + operatör kartı, sağ üstte gezinme `OYNA | PROFİL | AYARLAR`.
## OYNA alt menüyü açar (HIZLI KATIL / ODALAR / ODA KUR / KOD İLE KATIL); madde üzerine gelince fener oraya tutulur
## (2D: canvas_ui_menu_beam.gdshader lekesi, 3D: MenuBackground3D fareyi bırakıp maddeye kilitlenir).
## Maddeye tıklayınca ekranı kaplamayan cam panel açılır, arka plan bulanıklaşır (BlurBackdrop).
## UI tamamen kodla kurulur; görünüm UITheme temasından gelir. Değerler 1920×1080 tabanına göre (UITheme.BASE_RESOLUTION).
## Arka plan MenuBackground3D: taktik ızgara zeminde fenerli askerler devriye gezer + fareyi takip eden fener
## (üstünde MenuOverlay.gdshader vinyeti).

extends Control

const SETTINGS_PATH := "user://settings.cfg"
const NAME_MAX_LEN := 16
const CALLSIGNS: Array[String] = ["Kurt", "Gölge", "Baykuş", "Şahin", "Kobra", "Tilki", "Atmaca", "Hayalet", "Puma", "Akrep"]

const MENU_BACKGROUND := preload("res://scenes/ui/MenuBackground3D.gd")
const MENU_FLOOR_LOGO_3D := preload("res://scenes/ui/MenuFloorLogo3D.gd")
const MENU_CARDS_3D := preload("res://scenes/ui/MenuCards3D.gd")
const MENU_OVERLAY := preload("res://scenes/ui/MenuOverlay.gdshader")
const MENU_BEAM := preload("res://scenes/ui/canvas_ui_menu_beam.gdshader")
const BLUR_BACKDROP := preload("res://scenes/ui/BlurBackdrop.gdshader")
const UPGRADE_PAGE := preload("res://scenes/ui/UpgradePage.gd")
const PROFILE_STAGE := preload("res://scenes/ui/ProfileStage3D.gd")
const MENU_MUSIC := preload("res://scenes/audio/MenuMusic.gd")
const PROFILE := preload("res://scenes/profile/PlayerProfile.gd")
const SETTINGS_WINDOW := preload("res://scenes/ui/SettingsWindow.gd")
const GAME_SETTINGS := preload("res://scenes/settings/GameSettings.gd")
const SFX := preload("res://scenes/audio/Sfx.gd")
const NUMBER_STEPPER := preload("res://scenes/ui/NumberStepper.gd")
const TOGGLE_SWITCH := preload("res://scenes/ui/ToggleSwitch.gd")
const ICONS := preload("res://scenes/ui/IconSet.gd")
const QUESTS := preload("res://scenes/profile/QuestManager.gd")
const BACKEND := preload("res://scenes/profile/BackendClient.gd")
const QUEST_BADGES := preload("res://scenes/ui/QuestRewardBadges.gd")

## OYNA alt menüsü: [anahtar, metin, panel başlığı] — anahtar = _pages anahtarı
const PLAY_ITEMS := [["quick", "HIZLI KATIL"], ["browse", "ODALAR"], ["create", "ODA KUR"], ["code", "KOD İLE KATIL"]]
## Oyun paneli genişliği sayfaya göre (yükseklik: odalar sabit, diğerleri içerik kadar) — ekranı kaplamasın
const PLAY_CARD_SIZE := {"browse": Vector2(1620, 840), "create": Vector2(1620, 840), "code": Vector2(680, 0)}
const TOAST_TIME := 5.0

const TOP_BAR_H := 76.0
const SECTION_ORDER := {"play": 0, "profile": 1, "settings": 2}

var _settings_window: Control
var _menu_bg_setting := true

# Ana sekmeler (üst bar: OYNA | PROFİL | AYARLAR — modal değil, ana ekranda animasyonlu geçiş)
var _profile_level_lbl: Label
var _profile_xp_lbl: Label
var _profile_page: UPGRADE_PAGE
var _profile_stage: PROFILE_STAGE = null   # PROFİL'in 3D arka planı, ilk açılışta kurulur
var _stage_tween: Tween
var _nav_profile_badge: PanelContainer = null
var _quest_shortcut_wrap: MarginContainer = null
var _quest_shortcut_btn: Button = null
var _quest_shortcut_lbl: Label = null
var _quest_shortcut_cta: Label = null
var _background: Node = null
var _floor_logo_3d: Control = null
var _cards_3d: Control = null
var _use_card_menu := true
var _design_toggle_btn: Button
var _brand_header: Control
var _quit_btn: Button
var _top_bar: Control
var _sub_bar: Control                 # yeni tasarımda PROFİL / AYARLAR üst başlık çubuğu
var _sub_bar_title: Label             # "PROFİL" veya "AYARLAR"
var _nav_strip: ColorRect             # aktif sekme altında kayan beyaz şerit
var _nav_buttons: Dictionary = {}     # "play"/"profile"/"settings" → Button
var _sections: Dictionary = {}        # "play"/"profile"/"settings" → Control
var _page_scrim: ColorRect            # PROFİL / AYARLAR açılınca 3D arka planı hafif koyulaştırır
var _section := "play"
var _section_tween: Tween
var _strip_tween: Tween
var _play_menu_tween: Tween

# Üst gezinme + OYNA alt menüsü
var _nav_play: Button
var _play_menu: VBoxContainer
var _play_open := false
var _play_items: Dictionary = {}    # anahtar → {"button", "beam" (ShaderMaterial), "marker"}
var _rooms_badge: Label             # ODALAR yanında bulunan oda sayısı

# Oyun paneli (bulanık arka plan + cam kart; sayfalar burada)
var _play_modal: Control
var _mic_layer: Control            # mikrofon izni sorusu (açıkken)
static var _mic_asked := false
var _info_popup: PanelContainer = null
var _info_popup_title: Label = null
var _info_popup_body: Label = null
var _info_popup_tween: Tween = null
var _play_blur: ShaderMaterial
var _play_card: PanelContainer
var _play_crumb: Label
var _play_head: HBoxContainer
var _play_box: VBoxContainer
var _transport_bar: Control          # geniş sayfalarda başlık satırında, KOD İLE KATIL'da altında

var _name_input: LineEdit
var _status_lbl: Label
var _pages: Dictionary = {}         # sayfa adı → Control
var _current_tab := ""

# Panel kapalıyken durum mesajları (bağlantı hatası, maçtan atılma) alt ortada bildirim olarak
var _toast: PanelContainer
var _toast_lbl: Label
var _toast_tween: Tween

# Odalar
var _room_list: VBoxContainer
var _room_scroll: ScrollContainer
var _empty_state: Control
var _scan_dot: Label
var _room_count_lbl: Label

# Oda filtreleri (çoklu seçim; hiçbiri seçili değilse = hepsi). Seçimler settings.cfg [room_filter]
const FILTER_KEYS: Array[String] = ["map", "format", "time", "cards", "power", "pw"]
const FILTER_TITLES := {"map": "HARİTA", "format": "FORMAT", "time": "SÜRE", "cards": "KART", "power": "ÖZEL GÜÇ", "pw": "ŞİFRE"}
const TIME_RANGES := [[3, 5], [6, 10], [11, 15], [16, 20], [21, 30]]
const TIME_TEXTS: Array[String] = ["3-5 dk", "6-10 dk", "11-15 dk", "16-20 dk", "21-30 dk"]
var _room_filters: Dictionary = {}      # anahtar → Array (seçili değerler: harita adı / team_size / aralık indeksi / kart sayısı / "on"|"off" / "pw"|"nopw")
var _filter_buttons: Dictionary = {}    # anahtar → Array (_filter_options sırasıyla; harita: MapThumb, diğerleri: Button)
var _filter_map_lbl: Label              # "Hepsi" / "3 seçili"
var _filter_clear_btn: Button
var _filter_empty: Control              # filtre sonrası oda kalmadı

# Oda kur
const MAP_PREVIEW_BANNER := preload("res://scenes/ui/MapPreviewBanner.gd")
const MAP_THUMB := preload("res://scenes/ui/MapThumb.gd")
var _room_name_input: LineEdit
var _password_input: LineEdit
var _map_banner                      # MapPreviewBanner (büyük resim + tüm haritalar)
var _size_buttons: Array[Button] = []   # 2v2v2v2 … 5v5v5v5 (ButtonGroup)
var _weapon_buttons: Array[Button] = []   # NORMAL / SADECE BIÇAK (ButtonGroup)
var _weapon_mode := "normal"
var _power_mode := "normal"                 # ODA KUR: "normal" / "unlimited" / "off" (settings.cfg [room] power_mode)
var _power_mode_buttons: Array[Button] = []
var _players_lbl: Label             # "12 OYUNCU"
var _team_size := 0
var _play_mode := "team"                 # ODA KUR: "team" / "deathmatch"
var _play_mode_buttons: Array[Button] = []
var _win_mode := "cards"                 # ODA KUR: "cards" / "timed"
var _match_minutes := 10
var _mode_buttons: Array[Button] = []
var _minutes_spin               # NumberStepper
var _cards_spin              # ODA KUR: kart sayısı (kartlı modda SÜRE yerine)
var _card_count := 1
var _host_btn: Button
var _create_summary: Label          # sabit alt şerit: "Labirent, 3v3v3v3, …"
var _play_notes: Dictionary = {}    # "play"/"weapon"/"win"/"power" → Label (başlığın sağındaki kısa açıklama)

# Kod ile katıl
var _code_input: LineEdit
var _code_pw_input: LineEdit
var _join_btn: Button

# STEAM | LAN seçici (oyun paneli başlığı altında) + taşımaya göre değişen metinler
var _transport_btns: Dictionary = {}   # RoomManager.Transport → Button
var _transport_hint: Label
var _empty_hint: Label
var _code_info: Label

# Şifre modalı
var _modal: Control
var _modal_room_lbl: Label
var _modal_pw_input: LineEdit
var _modal_status: Label
var _modal_room_ip := ""

# HIZLI KATIL penceresi — arama/bağlanma sürerken _quick_active; her başlatma/iptal _quick_run'ı artırır (eski döngü durur)
const QUICK_SEARCH_LAN := 5.0      # sn — LAN yayını 2 sn'de bir gelir
const QUICK_SEARCH_STEAM := 9.0    # sn — Steam listesi 4 sn'de bir yenilenir
const QUICK_SETTLE := 0.5          # sn — LAN: ilk oda görülünce diğerleri için kısa bekleme (en kalabalığı seçilsin)
const QUICK_TIMEOUT_LAN := 6.0     # sn — cevap vermeyen odadan sıradakine geç
const QUICK_TIMEOUT_STEAM := 15.0
const QUICK_MAX_TRIES := 4
var _quick_layer: Control
var _quick_blur: ShaderMaterial
var _quick_card: PanelContainer
var _quick_title: Label
var _quick_detail: Label
var _quick_retry_btn: Button
var _quick_create_btn: Button
var _quick_cancel_btn: Button
var _quick_active := false
var _quick_run := 0
var _quick_failed := false
var _quick_reason := ""            # host'un ret sebebi (oda dolu, sürüm farkı…)


func _ready() -> void:
	UITheme.apply(get_tree())  # sahne tek başına (F6) çalıştırılırsa da tema gelsin
	NetworkManager.server_created.connect(_on_server_created)
	NetworkManager.joined_server.connect(_on_joined_server)
	NetworkManager.connection_failed.connect(_on_connection_failed)
	NetworkManager.kicked.connect(_on_kicked)
	RoomManager.rooms_updated.connect(_refresh_room_list)
	RoomManager.transport_changed.connect(_update_transport_ui)
	SteamManager.invite_received.connect(_on_steam_invite)

	_load_room_filters()
	_use_card_menu = _load_menu_design()
	_build_ui()
	MENU_MUSIC.play(get_tree()) # karakter seçimine kadar sürer (lobi de çalar, kesilmez)
	_name_input.text = _load_name()
	_show_tab("browse")
	_set_section("play", true, false)
	_apply_menu_design()
	_sync_nav_strip.call_deferred(true)
	_update_listening()
	_refresh_quest_badges()
	var qev := QUESTS.events()
	if not qev.quests_changed.is_connected(_refresh_quest_badges):
		qev.quests_changed.connect(_refresh_quest_badges)
	var bev := BACKEND.events()
	if not bev.synced.is_connected(_on_backend_synced):
		bev.synced.connect(_on_backend_synced)
	BACKEND.sync_on_startup(_name_input.text)
	# Maçtan atılarak dönüldüyse (yükleme süresi aşımı) sebebi göster
	if not GameManager.menu_notice.is_empty():
		_set_status(tr(GameManager.menu_notice), "error")
		GameManager.menu_notice = ""
	# Menü kapalıyken gelen Steam daveti (ya da davetten açılış: +connect_lobby)
	if SteamManager.pending_invite != 0:
		_on_steam_invite.call_deferred(SteamManager.pending_invite)
	_ask_mic_permission()


## Dil değişince (AYARLAR → OYUN → Dil) kodla biçimlenmiş metinleri yeniden yaz — sabit metinleri Control'ler kendisi çevirir
func _notification(what: int) -> void:
	if what != NOTIFICATION_TRANSLATION_CHANGED or _room_list == null:
		return
	_refresh_profile_summary()
	_refresh_quest_badges()
	_refresh_room_list()
	_update_size_options()
	_update_create_summary()


func _exit_tree() -> void:
	var qev := QUESTS.events()
	if qev.quests_changed.is_connected(_refresh_quest_badges):
		qev.quests_changed.disconnect(_refresh_quest_badges)
	var bev := BACKEND.events()
	if bev.synced.is_connected(_on_backend_synced):
		bev.synced.disconnect(_on_backend_synced)


func _on_backend_synced(_ok: bool) -> void:
	_refresh_profile_summary()
	_refresh_quest_badges()
	if _profile_page != null and _profile_page.has_method("refresh"):
		_profile_page.call("refresh")


func _process(_delta: float) -> void:
	# "Taranıyor" göstergesi nabız gibi yanıp söner
	if _scan_dot and _play_modal.visible and _current_tab == "browse":
		_scan_dot.modulate.a = 0.35 + 0.65 * (0.5 + 0.5 * sin(Time.get_ticks_msec() / 260.0))
	if _quick_title:
		_quick_title.modulate.a = (0.55 + 0.45 * (0.5 + 0.5 * sin(Time.get_ticks_msec() / 260.0))) if _quick_active else 1.0


## ESC sırası: hızlı katıl → şifre modalı → oyun paneli → PROFİL/AYARLAR'dan ana ekrana dönüş → OYNA alt menüsünü kapat
func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel"):
		return
	if _mic_layer != null:
		_close_mic_question()   # karar verilmedi → sonraki açılışta yine sorulur
	elif _quick_layer.visible:
		_close_quick_join()
	elif _modal.visible:
		_close_modal()
	elif _play_modal.visible:
		_close_play_panel()
	elif _section != "play":
		_set_section("play", false, false)
	elif _play_open:
		_set_play_open(false)
		_sync_nav_strip(false)
	else:
		return
	get_viewport().set_input_as_handled()


# ─────────────────────────────────────────────
#  Yerleşim
# ─────────────────────────────────────────────

func _build_ui() -> void:
	# 3D arka plan: ızgara zeminde fenerli askerler devriye gezer + fareyi takip eden fener
	_background = MENU_BACKGROUND.new()
	_background.avoid_logo_zone = _use_card_menu
	_background.use_labyrinth_floor = _use_card_menu
	add_child(_background)
	# Yeni tasarım: tam 1080p keskinlikte zemine kazınmış 3D TACTICAL / DARK logosu (MenuOverlay altında)
	_floor_logo_3d = MENU_FLOOR_LOGO_3D.new()
	add_child(_floor_logo_3d)
	var overlay := ColorRect.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var om := ShaderMaterial.new()
	om.shader = MENU_OVERLAY
	overlay.material = om
	add_child(overlay)

	# Üst bar altındaki içerik alanı (PROFİL / AYARLAR açıkken 3D arka planı hafifçe koyulaştıran örtü)
	_page_scrim = ColorRect.new()
	_page_scrim.anchor_left = 0.0
	_page_scrim.anchor_right = 1.0
	_page_scrim.anchor_top = 0.0
	_page_scrim.anchor_bottom = 1.0
	_page_scrim.offset_top = TOP_BAR_H
	_page_scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_page_scrim.color = Color(UITheme.BG, 0.0)
	add_child(_page_scrim)

	# Yeni ana menü tasarımı: sağ tarafta dikeyde ortalı 3D kartlar + spot ışığı + toz
	_cards_3d = MENU_CARDS_3D.new()
	_cards_3d.item_activated.connect(_on_card_item_activated)
	add_child(_cards_3d)

	# 1) OYNA bölümü: solda kimlik + operatör kartı, OYNA altında alt menü
	var play_sec := _make_section_root()
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 93)
	margin.add_theme_constant_override("margin_right", 93)
	margin.add_theme_constant_override("margin_top", 48)
	margin.add_theme_constant_override("margin_bottom", 60)
	play_sec.add_child(margin)
	var columns := HBoxContainer.new()
	columns.mouse_filter = Control.MOUSE_FILTER_IGNORE
	columns.add_theme_constant_override("separation", 80)
	margin.add_child(columns)
	columns.add_child(_build_brand_column())
	_play_menu = _build_play_menu()
	play_sec.add_child(_play_menu)
	# Sağ alt köşe (operatör/profil kartıyla aynı alt ve kenar hizasında): kırmızı genel cam buton (eski tasarım)
	var quit_btn := Button.new()
	_quit_btn = quit_btn
	quit_btn.text = "OYUNDAN ÇIK"
	quit_btn.focus_mode = Control.FOCUS_NONE
	quit_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	quit_btn.custom_minimum_size = Vector2(220, 62)
	quit_btn.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	quit_btn.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	quit_btn.grow_vertical = Control.GROW_DIRECTION_BEGIN
	quit_btn.offset_right = -93.0
	quit_btn.offset_bottom = -60.0
	quit_btn.add_theme_stylebox_override("normal", UITheme.style(Color(UITheme.DANGER, 0.08), UITheme.RADIUS, Color(UITheme.DANGER, 0.85), 2, 27, 15))
	quit_btn.add_theme_stylebox_override("hover", UITheme.style(Color(UITheme.DANGER, 0.22), UITheme.RADIUS, UITheme.DANGER, 2, 27, 15))
	quit_btn.add_theme_stylebox_override("pressed", UITheme.style(Color(UITheme.DANGER, 0.35), UITheme.RADIUS, UITheme.DANGER, 2, 27, 15))
	quit_btn.add_theme_color_override("font_color", UITheme.DANGER)
	quit_btn.add_theme_color_override("font_hover_color", Color.WHITE)
	quit_btn.add_theme_color_override("font_pressed_color", Color.WHITE)
	quit_btn.pressed.connect(func() -> void:
		NetworkManager.disconnect_all()
		get_tree().quit())
	play_sec.add_child(quit_btn)
	_sections["play"] = play_sec

	# 2) PROFİL bölümü: tam ekran (üst çubuk yok; dönüş soldaki ANA MENÜ ya da ESC)
	var prof_sec := _make_section_root()
	prof_sec.offset_top = 0.0
	prof_sec.visible = false
	_profile_page = UPGRADE_PAGE.new()
	_profile_page.exit_requested.connect(func() -> void: _set_section("play", false, false))
	prof_sec.add_child(_profile_page)
	_profile_page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_sections["profile"] = prof_sec

	# 3) AYARLAR bölümü: modal değil, doğrudan ana ekran üzerinde gömülü SettingsWindow
	var set_sec := _make_section_root()
	set_sec.visible = false
	_settings_window = SETTINGS_WINDOW.new()
	_settings_window.embedded = true
	_settings_window.applied.connect(_on_settings_applied)
	set_sec.add_child(_settings_window)
	_sections["settings"] = set_sec

	# Üst gezinme çubuğu (eski tasarım: OYNA | PROFİL | AYARLAR)
	add_child(_build_top_nav())

	# Yeni tasarım alt sayfa başlık çubuğu (← ANA MENÜ | PROFİL/AYARLAR | ✕)
	add_child(_build_card_sub_bar())

	# Eski / Yeni ana menü tasarımı geçiş butonu (sağ üst köşe, FPS sayacından içeride)
	add_child(_build_design_toggle())

	_build_toast()
	_build_play_modal()
	_build_password_modal()
	_build_quick_layer()


func _make_section_root() -> Control:
	var c := Control.new()
	c.anchor_left = 0.0
	c.anchor_right = 1.0
	c.anchor_top = 0.0
	c.anchor_bottom = 1.0
	c.offset_top = TOP_BAR_H
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(c)
	return c


## OYNA düğmesi: ana ekrandayken alt menüyü aç/kapat; PROFİL/AYARLAR'dan geliyorsa ana ekrana dön
func _on_nav_play_pressed() -> void:
	if _use_card_menu:
		_set_section("play", false, false)
		return
	if _section == "play":
		_set_play_open(not _play_open)
		_sync_nav_strip(false)
	else:
		_set_section("play", false, true)


## Eski / Yeni ana menü tasarımı geçiş butonu (sağ üst köşe)
func _build_design_toggle() -> Button:
	_design_toggle_btn = Button.new()
	_design_toggle_btn.focus_mode = Control.FOCUS_NONE
	_design_toggle_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_design_toggle_btn.tooltip_text = "Eski ve yeni ana menü tasarımı arasında geçiş yap"
	_design_toggle_btn.custom_minimum_size = Vector2(190, 44)
	_design_toggle_btn.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_design_toggle_btn.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_design_toggle_btn.offset_right = -120.0   # sağ üstteki FPS sayacıyla çakışmasın
	_design_toggle_btn.offset_top = 16.0
	_design_toggle_btn.add_theme_font_override("font", UITheme.font_caps)
	_design_toggle_btn.add_theme_font_size_override("font_size", 17)
	_design_toggle_btn.add_theme_stylebox_override("normal", UITheme.style(Color(UITheme.SURFACE, 0.72), UITheme.RADIUS, Color(UITheme.BORDER, 0.9), 1, 16, 8))
	_design_toggle_btn.add_theme_stylebox_override("hover", UITheme.style(Color(UITheme.SURFACE_3, 0.9), UITheme.RADIUS, UITheme.FRAME, 1, 16, 8))
	_design_toggle_btn.add_theme_stylebox_override("pressed", UITheme.style(Color(UITheme.SURFACE_3, 1.0), UITheme.RADIUS, UITheme.ACCENT, 1, 16, 8))
	_design_toggle_btn.add_theme_color_override("font_color", UITheme.TEXT_DIM)
	_design_toggle_btn.add_theme_color_override("font_hover_color", Color.WHITE)
	_design_toggle_btn.add_theme_color_override("font_pressed_color", UITheme.ACCENT)
	_design_toggle_btn.pressed.connect(_toggle_menu_design)
	return _design_toggle_btn


func _toggle_menu_design() -> void:
	_use_card_menu = not _use_card_menu
	_save_menu_design(_use_card_menu)
	_apply_menu_design()


func _apply_menu_design() -> void:
	if _design_toggle_btn:
		_design_toggle_btn.text = "ESKİ TASARIM" if _use_card_menu else "YENİ TASARIM"
		_design_toggle_btn.visible = (_section == "play")
	var show_cards := _use_card_menu and _section == "play"
	var show_sub_bar := _use_card_menu and _section == "settings"   # PROFİL kendi menüsüyle tam ekran
	if _cards_3d:
		_cards_3d.set_cards_active(show_cards)
	if _brand_header:
		_brand_header.visible = not _use_card_menu
	if _floor_logo_3d:
		_floor_logo_3d.set_logo_active(_use_card_menu and _section != "profile")
	if _background and _background.has_method("set_avoid_logo_zone"):
		_background.set_avoid_logo_zone(_use_card_menu)
	if _background and _background.has_method("set_labyrinth_floor"):
		_background.set_labyrinth_floor(_use_card_menu)
	if _top_bar:
		_top_bar.visible = not _use_card_menu and _section != "profile"
	if _sub_bar:
		_sub_bar.visible = show_sub_bar
	if _quit_btn:
		_quit_btn.visible = not _use_card_menu
	if show_cards and _play_open:
		_set_play_open(false)
	if not _use_card_menu:
		_sync_nav_strip.call_deferred(true)


## Yeni tasarım (3D kartlar) için PROFİL / AYARLAR üst başlık barı:
## Solda `← ANA MENÜ` + `ESC` rozeti, ortada başlık + kehribar vurgu çizgisi, sağda `✕`.
func _build_card_sub_bar() -> Control:
	_sub_bar = Control.new()
	_sub_bar.anchor_left = 0.0
	_sub_bar.anchor_right = 1.0
	_sub_bar.anchor_top = 0.0
	_sub_bar.anchor_bottom = 0.0
	_sub_bar.offset_bottom = TOP_BAR_H
	_sub_bar.visible = false

	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.color = Color(UITheme.BG, 0.78)
	_sub_bar.add_child(bg)

	# Alt ince tam genişlik ayırıcı çizgi
	var base_strip := ColorRect.new()
	base_strip.anchor_left = 0.0
	base_strip.anchor_right = 1.0
	base_strip.anchor_top = 1.0
	base_strip.anchor_bottom = 1.0
	base_strip.offset_top = -1.0
	base_strip.offset_bottom = 0.0
	base_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	base_strip.color = Color(UITheme.TEXT, 0.22)
	_sub_bar.add_child(base_strip)

	# Sol: ← ANA MENÜ + ESC rozeti (içerik margin_left=120 ile hizalı)
	var left_row := HBoxContainer.new()
	left_row.anchor_left = 0.0
	left_row.anchor_top = 0.0
	left_row.anchor_bottom = 1.0
	left_row.offset_left = 120.0
	left_row.add_theme_constant_override("separation", 12)
	left_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sub_bar.add_child(left_row)

	var back_btn := Button.new()
	back_btn.text = "←  ANA MENÜ"
	back_btn.focus_mode = Control.FOCUS_NONE
	back_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	back_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	back_btn.custom_minimum_size = Vector2(186, 44)
	back_btn.add_theme_font_override("font", UITheme.font_caps)
	back_btn.add_theme_font_size_override("font_size", 18)
	back_btn.add_theme_stylebox_override("normal", UITheme.style(Color(UITheme.SURFACE, 0.72), UITheme.RADIUS, Color(UITheme.BORDER, 0.9), 1, 18, 8))
	back_btn.add_theme_stylebox_override("hover", UITheme.style(Color(UITheme.SURFACE_3, 0.92), UITheme.RADIUS, UITheme.FRAME, 1, 18, 8))
	back_btn.add_theme_stylebox_override("pressed", UITheme.style(Color(UITheme.SURFACE_3, 1.0), UITheme.RADIUS, UITheme.ACCENT, 1, 18, 8))
	back_btn.add_theme_color_override("font_color", UITheme.TEXT)
	back_btn.add_theme_color_override("font_hover_color", Color.WHITE)
	back_btn.add_theme_color_override("font_pressed_color", UITheme.ACCENT)
	back_btn.pressed.connect(func() -> void: _set_section("play", false, false))
	left_row.add_child(back_btn)

	# Orta: Sayfa başlığı (PROFİL / AYARLAR) + altında kısa kehribar vurgu çizgisi
	var center_box := CenterContainer.new()
	center_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	center_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sub_bar.add_child(center_box)

	_sub_bar_title = UITheme.label("AYARLAR", 28, UITheme.TEXT, UITheme.font_title)
	center_box.add_child(_sub_bar_title)

	var accent_line := ColorRect.new()
	accent_line.anchor_left = 0.5
	accent_line.anchor_right = 0.5
	accent_line.anchor_top = 1.0
	accent_line.anchor_bottom = 1.0
	accent_line.offset_left = -64.0
	accent_line.offset_right = 64.0
	accent_line.offset_top = -3.0
	accent_line.offset_bottom = 0.0
	accent_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	accent_line.color = UITheme.ACCENT
	_sub_bar.add_child(accent_line)

	# Sağ: ✕ kapatma butonu (içerik margin_right=120 ile hizalı, FPS sayacına değmez)
	var close_btn := Button.new()
	close_btn.text = "✕"
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	close_btn.custom_minimum_size = Vector2(44, 44)
	close_btn.anchor_left = 1.0
	close_btn.anchor_right = 1.0
	close_btn.anchor_top = 0.5
	close_btn.anchor_bottom = 0.5
	close_btn.offset_left = -164.0
	close_btn.offset_right = -120.0
	close_btn.offset_top = -22.0
	close_btn.offset_bottom = 22.0
	close_btn.add_theme_font_size_override("font_size", 20)
	close_btn.add_theme_stylebox_override("normal", UITheme.style(Color(UITheme.SURFACE, 0.55), UITheme.RADIUS, Color(UITheme.BORDER, 0.8), 1, 0, 0))
	close_btn.add_theme_stylebox_override("hover", UITheme.style(Color(UITheme.SURFACE_3, 0.9), UITheme.RADIUS, UITheme.FRAME, 1, 0, 0))
	close_btn.add_theme_stylebox_override("pressed", UITheme.style(Color(UITheme.SURFACE_3, 1.0), UITheme.RADIUS, UITheme.ACCENT, 1, 0, 0))
	close_btn.add_theme_color_override("font_color", UITheme.TEXT_DIM)
	close_btn.add_theme_color_override("font_hover_color", Color.WHITE)
	close_btn.pressed.connect(func() -> void: _set_section("play", false, false))
	_sub_bar.add_child(close_btn)

	return _sub_bar


func _on_card_item_activated(key: String) -> void:
	if _play_modal.visible or _modal.visible or _quick_layer.visible:
		return
	match key:
		"quick":
			_start_quick_join()
		"create", "browse", "code":
			_open_play_panel(key)
		"profile":
			_set_section("profile")
		"settings":
			_set_section("settings")
		"quit":
			NetworkManager.disconnect_all()
			get_tree().quit()


func _load_menu_design() -> bool:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK:
		return String(cfg.get_value("ui", "menu_design", "cards")) == "cards"
	return true


func _save_menu_design(use_cards: bool) -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value("ui", "menu_design", "cards" if use_cards else "classic")
	cfg.save(SETTINGS_PATH)


## Sekme geçişi (OYNA / PROFİL / AYARLAR): ana ekranda yönlü kayma + solma animasyonu ve kayan üst şerit
func _set_section(sec: String, instant: bool = false, open_play: bool = true) -> void:
	if not _sections.has(sec):
		return
	var prev := _section
	if prev == sec and not instant:
		(_nav_buttons[sec] as Button).set_pressed_no_signal(true)
		return
	_section = sec

	# Ayrılırken: PROFİL'den dönüyorsak operatör kartındaki seviye/XP'yi güncelle
	if prev == "profile" and sec != "profile":
		_refresh_profile_summary()
		_profile_page.close()
		_show_profile_stage(false)
	if prev == "profile" or sec == "play":
		_refresh_quest_badges()

	# Girerken: veri tazele
	if sec == "profile":
		_show_profile_stage(true)
		_profile_page.player_name = _name_input.text.strip_edges()
		_profile_page.open()
	elif sec == "settings":
		_menu_bg_setting = bool(GAME_SETTINGS.get_value("menu_background"))
		_settings_window.open()

	_set_play_open(sec == "play" and open_play and not _use_card_menu)
	_apply_menu_design()
	for k: String in _nav_buttons:
		var active := (k == sec) and (k != "play" or _play_open)
		(_nav_buttons[k] as Button).set_pressed_no_signal(active)
	_sync_nav_strip(instant)

	if _section_tween and _section_tween.is_valid():
		_section_tween.kill()

	var target_scrim := 0.66 if sec == "settings" else 0.0
	if instant:
		for k: String in _sections:
			var node: Control = _sections[k]
			node.visible = (k == sec)
			node.modulate.a = 1.0 if k == sec else 0.0
			node.offset_left = 0.0
			node.offset_right = 0.0
		_page_scrim.color.a = target_scrim
		return

	# Diğer açık kalmış üçüncü bölümleri hemen gizle (hızlı tıklamalarda üst üste binmesin)
	for k: String in _sections:
		if k != sec and k != prev:
			var other: Control = _sections[k]
			other.visible = false
			other.offset_left = 0.0
			other.offset_right = 0.0

	var dir: float = 1.0 if int(SECTION_ORDER.get(sec, 0)) >= int(SECTION_ORDER.get(prev, 0)) else -1.0
	var out_ctrl: Control = _sections.get(prev)
	var in_ctrl: Control = _sections[sec]

	in_ctrl.visible = true
	in_ctrl.modulate.a = 0.0
	in_ctrl.offset_left = 68.0 * dir
	in_ctrl.offset_right = 68.0 * dir

	_section_tween = create_tween().set_parallel(true)
	_section_tween.tween_property(_page_scrim, "color:a", target_scrim, 0.24).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	if out_ctrl and out_ctrl != in_ctrl and out_ctrl.visible:
		_section_tween.tween_property(out_ctrl, "offset_left", -52.0 * dir, 0.18).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
		_section_tween.tween_property(out_ctrl, "offset_right", -52.0 * dir, 0.18).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
		_section_tween.tween_property(out_ctrl, "modulate:a", 0.0, 0.16).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
		_section_tween.chain().tween_callback(func() -> void:
			if _section != prev:
				out_ctrl.visible = false
				out_ctrl.offset_left = 0.0
				out_ctrl.offset_right = 0.0)
	_section_tween.tween_property(in_ctrl, "offset_left", 0.0, 0.28).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_section_tween.tween_property(in_ctrl, "offset_right", 0.0, 0.28).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_section_tween.tween_property(in_ctrl, "modulate:a", 1.0, 0.24).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


## Aktif sekmenin altındaki beyaz şeridi hedef sekme düğmesine kaydırır (ana ekranda OYNA kapalıysa söner)
func _sync_nav_strip(instant: bool = false) -> void:
	if _nav_strip == null or not _nav_buttons.has(_section):
		return
	var btn: Button = _nav_buttons[_section]
	var target_x := btn.position.x
	var target_w := btn.size.x
	if target_w <= 1.0:
		return
	var target_a := 1.0 if (_section != "play" or _play_open) else 0.0
	if _strip_tween and _strip_tween.is_valid():
		_strip_tween.kill()
	if instant:
		_nav_strip.position.x = target_x
		_nav_strip.size.x = target_w
		_nav_strip.modulate.a = target_a
		return
	_strip_tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_strip_tween.tween_property(_nav_strip, "position:x", target_x, 0.24)
	_strip_tween.tween_property(_nav_strip, "size:x", target_w, 0.24)
	_strip_tween.tween_property(_nav_strip, "modulate:a", target_a, 0.18)


func _on_settings_applied() -> void:
	# UI ölçeği değişmiş olabilir → açık modal boyutunu yenile
	_fit_play_card.call_deferred()
	# "Menü 3D arka planı" değiştiyse arka planı hemen yenile (askerler eklensin/kalksın)
	var cur := bool(GAME_SETTINGS.get_value("menu_background"))
	if cur != _menu_bg_setting and _background:
		_menu_bg_setting = cur
		var idx := _background.get_index()
		_background.queue_free()
		_background = MENU_BACKGROUND.new()
		_background.avoid_logo_zone = _use_card_menu
		_background.use_labyrinth_floor = _use_card_menu
		add_child(_background)
		move_child(_background, idx)


## Bulanık tam ekran katman + ortalayıcı. Dışına (bulanık alana) sol tık `on_close`'u çağırır.
## Dönüş: [katman, blur ShaderMaterial, CenterContainer]
func _make_blur_layer(on_close: Callable) -> Array:
	var layer := Control.new()
	layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.visible = false
	add_child(layer)

	var blur := ColorRect.new()
	blur.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	blur.mouse_filter = Control.MOUSE_FILTER_STOP
	var mat := ShaderMaterial.new()
	mat.shader = BLUR_BACKDROP
	blur.material = mat
	blur.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			on_close.call())
	layer.add_child(blur)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(center)
	return [layer, mat, center]


## Panel başlığı: solda küçük kehribar başlık, sağda ✕
func _modal_head(title: Label, on_close: Callable) -> HBoxContainer:
	var head := HBoxContainer.new()
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(title)
	var close := Button.new()
	close.text = "✕"
	close.theme_type_variation = "GhostButton"
	close.focus_mode = Control.FOCUS_NONE
	close.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	close.pressed.connect(on_close)
	head.add_child(close)
	return head


func _fade_layer(layer: Control, mat: ShaderMaterial, card: Control, show: bool) -> void:
	if layer.has_meta("_fade_tw"):
		var prev: Variant = layer.get_meta("_fade_tw")
		if prev is Tween and (prev as Tween).is_valid():
			(prev as Tween).kill()
	var tw := create_tween().set_parallel(true)
	layer.set_meta("_fade_tw", tw)
	if show:
		layer.visible = true   # açılış sesi yok — kullanıcı: sadece düğmenin fener tıkı
		card.modulate.a = 0.0
		tw.tween_method(func(v: float) -> void: mat.set_shader_parameter("amount", v), 0.0, 1.0, 0.18)
		tw.tween_property(card, "modulate:a", 1.0, 0.16)
	else:
		tw.tween_method(func(v: float) -> void: mat.set_shader_parameter("amount", v), 1.0, 0.0, 0.14)
		tw.tween_property(card, "modulate:a", 0.0, 0.12)
		tw.chain().tween_callback(func() -> void: layer.visible = false)


## PROFİL sahnesi menü zemininin yerine geçer: belirirken menü arka planının 3D çizimi durur (iki sahne birden çizilmesin)
func _show_profile_stage(on: bool) -> void:
	if _profile_stage == null:
		if not on:
			return
		_profile_stage = PROFILE_STAGE.new()
		_profile_stage.modulate.a = 0.0
		add_child(_profile_stage)
		move_child(_profile_stage, _floor_logo_3d.get_index() + 1)   # duman/vinyet katmanının altında
		_profile_page.stage = _profile_stage
	_background.process_mode = PROCESS_MODE_DISABLED if on else PROCESS_MODE_INHERIT
	_background.viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED if on else SubViewport.UPDATE_ALWAYS
	_profile_stage.visible = true
	if _stage_tween and _stage_tween.is_valid():
		_stage_tween.kill()
	_stage_tween = create_tween()
	_stage_tween.tween_property(_profile_stage, "modulate:a", 1.0 if on else 0.0, 0.30).set_trans(Tween.TRANS_SINE)
	if not on:
		_stage_tween.tween_callback(_profile_stage.hide)


func _refresh_profile_summary() -> void:
	if _profile_xp_lbl:
		_profile_level_lbl.text = tr("PROFİL SEVİYESİ %d") % PROFILE.profile_level()
		_profile_xp_lbl.text = "◆ %d XP" % PROFILE.get_xp()


func _refresh_quest_badges() -> void:
	var n: int = QUESTS.get_unclaimed_count()
	if _nav_profile_badge != null:
		QUEST_BADGES.update_amber_badge(_nav_profile_badge, n)
	if _cards_3d != null and _cards_3d.has_method("set_profile_badge"):
		_cards_3d.call("set_profile_badge", n)
	if _quest_shortcut_wrap != null:
		if n > 0:
			if _quest_shortcut_lbl != null:
				_quest_shortcut_lbl.text = tr("%d GÖREV ÖDÜLÜ HAZIR") % n
			if _quest_shortcut_cta != null:
				_quest_shortcut_cta.text = tr("GÖREVLERİ AÇ →")
			_quest_shortcut_wrap.visible = true
		else:
			_quest_shortcut_wrap.visible = false


func _open_quests_directly() -> void:
	if _play_modal != null and _play_modal.visible:
		_close_play_panel()
	_set_section("profile")
	if _profile_page != null and _profile_page.has_method("open_quests_tab"):
		_profile_page.call("open_quests_tab", true)


func _build_brand_column() -> Control:
	var col := VBoxContainer.new()
	col.custom_minimum_size = Vector2(600, 0)
	col.add_theme_constant_override("separation", 0)

	# 2D sol üst başlık + açıklama: yalnızca Eski Tasarımda görünür;
	# Yeni Tasarımda yerini zemine kazınmış 3D TACTICAL / DARK logosu alır.
	var brand_header := VBoxContainer.new()
	brand_header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	brand_header.add_theme_constant_override("separation", 0)
	_brand_header = brand_header
	col.add_child(brand_header)

	brand_header.add_child(UITheme.label("TACTICAL", 57, UITheme.TEXT, UITheme.font_title))
	var dark := UITheme.label("DARK", 120, UITheme.ACCENT, UITheme.font_title)
	dark.add_theme_constant_override("line_spacing", -20)
	brand_header.add_child(dark)
	# Logo altı kehribar çizgi (yazısız — kullanıcı isteğiyle etiketler kaldırıldı)
	var bar := ColorRect.new()
	bar.color = UITheme.ACCENT
	bar.custom_minimum_size = Vector2(93, 5)
	bar.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	brand_header.add_child(bar)
	brand_header.add_child(_spacer(23))

	var tagline := UITheme.label("Zifiri karanlıkta yalnızca el fenerin var.\nKartı bul, kapıya ulaştır, takımını zafere taşı.", 23, UITheme.TEXT_DIM)
	tagline.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	brand_header.add_child(tagline)

	var fill := Control.new()
	fill.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(fill)

	# Doğrudan GÖREVLER kısayol şeridi (yalnızca unclaimed > 0 iken görünür; hem 3D kart hem klasik menüde çalışır)
	_quest_shortcut_wrap = MarginContainer.new()
	_quest_shortcut_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_quest_shortcut_wrap.add_theme_constant_override("margin_bottom", 12)
	_quest_shortcut_wrap.visible = false
	col.add_child(_quest_shortcut_wrap)

	_quest_shortcut_btn = Button.new()
	_quest_shortcut_btn.text = ""
	_quest_shortcut_btn.custom_minimum_size = Vector2(0, 44)
	_quest_shortcut_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_quest_shortcut_btn.focus_mode = Control.FOCUS_ALL
	_quest_shortcut_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_quest_shortcut_btn.add_theme_stylebox_override("normal", UITheme.style(Color(0.06, 0.07, 0.08, 0.80), UITheme.RADIUS, Color(UITheme.ACCENT, 0.72), 2, 16, 8))
	_quest_shortcut_btn.add_theme_stylebox_override("hover", UITheme.style(Color(UITheme.ACCENT, 0.14), UITheme.RADIUS, UITheme.ACCENT, 2, 16, 8))
	_quest_shortcut_btn.add_theme_stylebox_override("pressed", UITheme.style(Color(UITheme.ACCENT, 0.24), UITheme.RADIUS, UITheme.ACCENT, 2, 16, 8))
	_quest_shortcut_btn.add_theme_stylebox_override("focus", UITheme.style(Color(0.06, 0.07, 0.08, 0.80), UITheme.RADIUS, UITheme.FRAME, 2, 16, 8))
	_quest_shortcut_btn.pressed.connect(_open_quests_directly)
	_quest_shortcut_wrap.add_child(_quest_shortcut_btn)

	var qs_margin := MarginContainer.new()
	qs_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	qs_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	qs_margin.add_theme_constant_override("margin_left", 16)
	qs_margin.add_theme_constant_override("margin_right", 16)
	_quest_shortcut_btn.add_child(qs_margin)

	var qs_row := HBoxContainer.new()
	qs_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	qs_row.alignment = BoxContainer.ALIGNMENT_CENTER
	qs_row.add_theme_constant_override("separation", 10)
	qs_margin.add_child(qs_row)

	qs_row.add_child(ICONS.make("diamond", 11.0, UITheme.ACCENT))

	_quest_shortcut_lbl = UITheme.label("", 14, UITheme.ACCENT, UITheme.font_caps)
	_quest_shortcut_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_quest_shortcut_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_quest_shortcut_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_quest_shortcut_lbl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_quest_shortcut_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	qs_row.add_child(_quest_shortcut_lbl)

	_quest_shortcut_cta = UITheme.label("", 13, UITheme.TEXT, UITheme.font_caps)
	_quest_shortcut_cta.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_quest_shortcut_cta.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_quest_shortcut_cta.mouse_filter = Control.MOUSE_FILTER_IGNORE
	qs_row.add_child(_quest_shortcut_cta)

	# Operatör kartı: ad + profil özeti (PROFİL butonu üst menüde)
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UITheme.style(UITheme.SURFACE, 20, UITheme.BORDER, 1, 30, 27))
	UITheme.add_brackets(card, UITheme.FRAME, 17)
	col.add_child(card)
	var card_box := VBoxContainer.new()
	card_box.add_theme_constant_override("separation", 13)
	card.add_child(card_box)
	card_box.add_child(UITheme.label("OPERATÖR ADI", 18, UITheme.TEXT_DIM, UITheme.font_caps))

	var name_row := HBoxContainer.new()
	name_row.add_theme_constant_override("separation", 13)
	card_box.add_child(name_row)
	_name_input = LineEdit.new()
	_name_input.placeholder_text = "Oyuncu adı"
	_name_input.max_length = NAME_MAX_LEN
	_name_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_input.add_theme_font_override("font", UITheme.font_bold)
	_name_input.add_theme_font_size_override("font_size", 28)
	_name_input.text_changed.connect(func(_t: String) -> void: _set_status(""))
	name_row.add_child(_name_input)
	var dice := Button.new()
	dice.text = "↻"
	dice.tooltip_text = "Rastgele isim"
	dice.custom_minimum_size = Vector2(77, 0)
	dice.add_theme_font_size_override("font_size", 30)
	dice.pressed.connect(func() -> void: _name_input.text = _random_name())
	name_row.add_child(dice)

	card_box.add_child(_spacer(7))
	var prof_row := HBoxContainer.new()
	prof_row.add_theme_constant_override("separation", 17)
	card_box.add_child(prof_row)
	_profile_level_lbl = UITheme.label("", 17, UITheme.TEXT_DIM, UITheme.font_caps)
	_profile_level_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_profile_level_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	prof_row.add_child(_profile_level_lbl)
	_profile_xp_lbl = UITheme.label("", 27, UITheme.ACCENT, UITheme.font_mono)
	prof_row.add_child(_profile_xp_lbl)
	_refresh_profile_summary()
	return col


## Üst gezinme çubuğu (tam genişlik + alt şerit + kayan aktif sekme çizgisi): ortada PROFİL, solunda OYNA, sağında AYARLAR
func _build_top_nav() -> Control:
	_top_bar = Control.new()
	_top_bar.anchor_left = 0.0
	_top_bar.anchor_right = 1.0
	_top_bar.anchor_top = 0.0
	_top_bar.anchor_bottom = 0.0
	_top_bar.offset_bottom = TOP_BAR_H
	_top_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top_bar.resized.connect(func() -> void: _sync_nav_strip.call_deferred(true))

	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.color = Color(UITheme.BG, 0.72)
	_top_bar.add_child(bg)

	var nav := HBoxContainer.new()
	nav.set_anchors_preset(Control.PRESET_FULL_RECT)
	nav.alignment = BoxContainer.ALIGNMENT_CENTER
	nav.mouse_filter = Control.MOUSE_FILTER_IGNORE
	nav.add_theme_constant_override("separation", 12)
	_top_bar.add_child(nav)

	_nav_play = _nav_button("OYNA", _on_nav_play_pressed)
	var btn_prof := _nav_button("PROFİL", func() -> void: _set_section("profile"))
	var btn_set := _nav_button("AYARLAR", func() -> void: _set_section("settings"))
	_nav_buttons["play"] = _nav_play
	_nav_buttons["profile"] = btn_prof
	_nav_buttons["settings"] = btn_set

	# Klasik üst bar PROFİL sağ üst köşe kehribar bildirim rozeti (210×74 boyutunu ve _sync_nav_strip'i bozmaz)
	_nav_profile_badge = QUEST_BADGES.make_amber_badge(0)
	_nav_profile_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_nav_profile_badge.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_nav_profile_badge.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_nav_profile_badge.grow_vertical = Control.GROW_DIRECTION_END
	_nav_profile_badge.offset_left = -10.0
	_nav_profile_badge.offset_right = -10.0
	_nav_profile_badge.offset_top = 10.0
	_nav_profile_badge.offset_bottom = 10.0
	btn_prof.add_child(_nav_profile_badge)

	nav.add_child(_nav_play)
	nav.add_child(_nav_divider())
	nav.add_child(btn_prof)
	nav.add_child(_nav_divider())
	nav.add_child(btn_set)

	# Üst barın altında tam genişlik şerit
	var base_strip := ColorRect.new()
	base_strip.anchor_left = 0.0
	base_strip.anchor_right = 1.0
	base_strip.anchor_top = 1.0
	base_strip.anchor_bottom = 1.0
	base_strip.offset_top = -2.0
	base_strip.offset_bottom = 0.0
	base_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	base_strip.color = Color(UITheme.TEXT, 0.24)
	_top_bar.add_child(base_strip)

	# Aktif sekmenin altında yumuşak kayan parlak beyaz gösterge şeridi
	_nav_strip = ColorRect.new()
	_nav_strip.anchor_top = 1.0
	_nav_strip.anchor_bottom = 1.0
	_nav_strip.offset_top = -3.0
	_nav_strip.offset_bottom = 0.0
	_nav_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_nav_strip.color = Color.WHITE
	_top_bar.add_child(_nav_strip)
	return _top_bar


## OYNA alt menüsü: OYNA sekmesinin hemen altında sola yaslı açılır (HIZLI KATIL / ODALAR / ODA KUR / KOD İLE KATIL)
func _build_play_menu() -> VBoxContainer:
	var menu := VBoxContainer.new()
	menu.anchor_left = 0.5
	menu.anchor_right = 0.5
	menu.anchor_top = 0.0
	menu.anchor_bottom = 0.0
	menu.offset_left = -332.0   # OYNA sekmesiyle hizalı (PROFİL merkez, OYNA solu)
	menu.offset_right = 160.0
	menu.offset_top = 28.0      # play_sec zaten TOP_BAR_H altında başlar
	menu.mouse_filter = Control.MOUSE_FILTER_IGNORE
	menu.add_theme_constant_override("separation", 10)
	menu.visible = false
	for item: Array in PLAY_ITEMS:
		menu.add_child(_build_play_item(item[0], item[1]))
	return menu


func _nav_button(text: String, on_press: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.toggle_mode = true
	b.theme_type_variation = "TabButton"
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(210, 74)   # üç sekme eşit genişlik → PROFİL tam ekran ortasında
	b.size_flags_vertical = Control.SIZE_EXPAND_FILL
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_size_override("font_size", 25)
	# Alt çizgiyi kayan _nav_strip çizer; düğme sadece seçili/hover zemin vurgusu verir
	var sb_norm := UITheme.style(Color.TRANSPARENT, 0, Color.TRANSPARENT, 0, 24, 16)
	var sb_hover := UITheme.style(Color(1, 1, 1, 0.05), 0, Color.TRANSPARENT, 0, 24, 16)
	var sb_sel := UITheme.style(Color(1, 1, 1, 0.09), 0, Color.TRANSPARENT, 0, 24, 16)
	b.add_theme_stylebox_override("normal", sb_norm)
	b.add_theme_stylebox_override("hover", sb_hover)
	b.add_theme_stylebox_override("pressed", sb_sel)
	b.add_theme_stylebox_override("hover_pressed", sb_sel)
	b.pressed.connect(on_press)
	return b


func _nav_divider() -> Label:
	var l := UITheme.label("|", 24, Color(UITheme.TEXT_DIM, 0.28))
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return l


## Alt menü maddesi: [• işareti][metin][oda sayısı] — arkasında fener lekesi (show_behind_parent ColorRect)
func _build_play_item(key: String, text: String) -> Control:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_BEGIN
	row.add_theme_constant_override("separation", 14)

	var marker: Control = ICONS.make("dot", 22.0, UITheme.TEXT)
	marker.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	marker.modulate.a = 0.0
	row.add_child(marker)

	var b := Button.new()
	b.text = text
	b.flat = true
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_override("font", UITheme.font_caps)
	b.add_theme_font_size_override("font_size", 40)
	b.add_theme_color_override("font_color", Color(UITheme.TEXT_DIM, 0.85))
	for state: String in ["font_hover_color", "font_focus_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(state, Color.WHITE)
	b.add_theme_color_override("font_pressed_color", UITheme.ACCENT)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.pressed.connect(_start_quick_join if key == "quick" else _open_play_panel.bind(key))
	row.add_child(b)

	# Fener lekesi: yazıdan geniş, sağa doğru yumuşak taşar; tıklamaları engellemez
	var beam := ColorRect.new()
	beam.show_behind_parent = true
	beam.mouse_filter = Control.MOUSE_FILTER_IGNORE
	beam.set_anchors_preset(Control.PRESET_FULL_RECT)
	beam.offset_left = -67
	beam.offset_right = 180
	beam.offset_top = -34
	beam.offset_bottom = 34
	var mat := ShaderMaterial.new()
	mat.shader = MENU_BEAM
	mat.set_shader_parameter("spot_center", Vector2(0.38, 0.5))
	beam.material = mat
	b.add_child(beam)

	if key == "browse":
		_rooms_badge = UITheme.label("", 22, UITheme.ACCENT, UITheme.font_mono)
		_rooms_badge.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		row.add_child(_rooms_badge)

	_play_items[key] = {"button": b, "beam": mat, "marker": marker}
	b.mouse_entered.connect(func() -> void:
		if not b.has_focus():
			b.grab_focus()
		else:
			_set_item_lit(key, true))
	b.mouse_exited.connect(_set_item_lit.bind(key, false))
	b.focus_entered.connect(_set_item_lit.bind(key, true))
	b.focus_exited.connect(_set_item_lit.bind(key, false))
	return row


## Fener maddeye döner / maddeden ayrılır: 2D leke + işaret + 3D arka plan feneri maddeye kilitlenir
func _set_item_lit(key: String, lit: bool) -> void:
	var item: Dictionary = _play_items[key]
	var b: Button = item["button"]
	# Fare hâlâ üstündeyse odak kaybı söndürmesin (ve tersi)
	if not lit and (b.has_focus() or b.is_hovered()):
		return
	var prev_tw: Tween = item.get("tween")
	if prev_tw and prev_tw.is_valid():
		prev_tw.kill()
	var mat: ShaderMaterial = item["beam"]
	var tw := create_tween().set_parallel(true).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	item["tween"] = tw
	# Parametre hiç atanmadıysa get_shader_parameter null döner → son değer sözlükte tutulur
	tw.tween_method(func(v: float) -> void:
		item["level"] = v
		mat.set_shader_parameter("intensity", v),
		float(item.get("level", 0.0)), 1.0 if lit else 0.0, 0.22 if lit else 0.35)
	tw.tween_property(item["marker"], "modulate:a", 1.0 if lit else 0.0, 0.18)
	if _background and _background.has_method("focus_light"):
		if lit:
			_background.focus_light(b.get_global_rect().get_center())
		else:
			_background.release_light()


func _set_play_open(open: bool) -> void:
	if _play_open == open:
		if _nav_play:
			_nav_play.set_pressed_no_signal(open)
		return
	_play_open = open
	if _nav_play:
		_nav_play.set_pressed_no_signal(open)
	_update_listening()
	if _play_menu_tween and _play_menu_tween.is_valid():
		_play_menu_tween.kill()
	if open:
		_refresh_room_list()
		_play_menu.visible = true
		_play_menu.modulate.a = 1.0
		# Maddeler sırayla belirir (yukarıdan aşağı, kısa gecikmeyle)
		_play_menu_tween = create_tween().set_parallel(true)
		var i := 0
		for row: Control in _play_menu.get_children():
			row.modulate.a = 0.0
			_play_menu_tween.tween_property(row, "modulate:a", 1.0, 0.18).set_delay(0.045 * i)
			i += 1
		(_play_items["quick"]["button"] as Button).grab_focus()
	else:
		for key: String in _play_items:
			(_play_items[key]["button"] as Button).release_focus()
		if _background and _background.has_method("release_light"):
			_background.release_light()
		if _play_menu.visible:
			_play_menu_tween = create_tween()
			_play_menu_tween.tween_property(_play_menu, "modulate:a", 0.0, 0.14)
			_play_menu_tween.tween_callback(func() -> void:
				if not _play_open:
					_play_menu.visible = false)


## Oda keşfi: OYNA alt menüsü ya da oyun paneli açıkken dinle (liste panel açılmadan dolsun, ODALAR sayacı canlı)
func _update_listening() -> void:
	if _play_open or _quick_active or (_play_modal and _play_modal.visible):
		RoomManager.start_listening()
	else:
		RoomManager.stop_listening()


# ─────────────────────────────────────────────
#  Oyun paneli (Odalar / Oda Kur / Kod ile Katıl)
# ─────────────────────────────────────────────

func _build_play_modal() -> void:
	var parts := _make_blur_layer(_close_play_panel)
	_play_modal = parts[0]
	_play_blur = parts[1]

	_play_card = PanelContainer.new()
	_play_card.add_theme_stylebox_override("panel", UITheme.style(Color(UITheme.BG, 0.9), 23, UITheme.BORDER, 1, 36, 24))
	UITheme.add_brackets(_play_card, UITheme.FRAME, 30)
	(parts[2] as Control).add_child(_play_card)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	_play_card.add_child(box)
	_play_box = box
	_play_crumb = UITheme.label("", 28, UITheme.TEXT, UITheme.font_bold)
	_play_head = _modal_head(_play_crumb, _close_play_panel)
	_play_head.add_theme_constant_override("separation", 28)
	box.add_child(_play_head)
	_transport_bar = _build_transport_bar()
	_play_head.add_child(_transport_bar)
	_play_head.move_child(_transport_bar, 1)

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.follow_focus = true
	box.add_child(scroll)

	var pages_box := VBoxContainer.new()
	pages_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pages_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(pages_box)
	_pages["browse"] = _build_browse_page()
	_pages["create"] = _build_create_page()
	_pages["code"]   = _build_code_page()
	for key: String in _pages:
		(_pages[key] as Control).size_flags_horizontal = Control.SIZE_EXPAND_FILL
		(_pages[key] as Control).size_flags_vertical = Control.SIZE_EXPAND_FILL
		pages_box.add_child(_pages[key])

	_status_lbl = UITheme.label("", 20, UITheme.TEXT_DIM)
	_status_lbl.custom_minimum_size = Vector2(0, 26)
	_status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	# Sabit alt şerit: kaydırma alanının DIŞINDA → ODAYI KUR hiçbir ölçekte aşağıda kalmaz
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 28)
	box.add_child(foot)
	var foot_text := VBoxContainer.new()
	foot_text.add_theme_constant_override("separation", 2)
	foot_text.alignment = BoxContainer.ALIGNMENT_CENTER
	foot_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(foot_text)
	_create_summary = UITheme.label("", 20, UITheme.TEXT)
	_create_summary.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_create_summary.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED   # parçaları tr() ile kurulur
	foot_text.add_child(_create_summary)
	foot_text.add_child(_status_lbl)
	_host_btn = Button.new()
	_host_btn.text = "ODAYI KUR"
	_host_btn.theme_type_variation = "PrimaryButton"
	_host_btn.custom_minimum_size = Vector2(360, 72)
	_host_btn.add_theme_font_size_override("font_size", 25)
	_host_btn.pressed.connect(_on_host_pressed)
	foot.add_child(_host_btn)
	_update_create_summary()
	get_viewport().size_changed.connect(_fit_play_card)
	_update_transport_ui()


## STEAM (İNTERNET) | LAN (YEREL) — oda listesi, oda kurma ve kodla katılma bu seçime göre çalışır
func _build_transport_bar() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	for t: int in [RoomManager.Transport.STEAM, RoomManager.Transport.LAN]:
		var b := Button.new()
		b.text = "STEAM (İNTERNET)" if t == RoomManager.Transport.STEAM else "LAN (YEREL)"
		b.theme_type_variation = "TabButton"
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(230, 46)
		b.pressed.connect(func() -> void:
			RoomManager.set_transport(t)
			_update_transport_ui())
		row.add_child(b)
		_transport_btns[t] = b
	_transport_hint = UITheme.label("", 18, UITheme.TEXT_DIM)
	_transport_hint.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_transport_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_transport_hint)
	return row


func _update_transport_ui() -> void:
	if _transport_btns.is_empty():
		return
	var steam := RoomManager.is_steam()
	for t: int in _transport_btns:
		(_transport_btns[t] as Button).set_pressed_no_signal(t == RoomManager.transport)
	var sb: Button = _transport_btns[RoomManager.Transport.STEAM]
	sb.disabled = not SteamManager.is_available
	if not SteamManager.is_available:
		_transport_hint.text = tr(SteamManager.unavailable_reason) if not SteamManager.unavailable_reason.is_empty() else ""
	elif steam:
		_transport_hint.text = tr("İnternet üzerinden — port açmak gerekmez")
	else:
		_transport_hint.text = tr("Aynı yerel ağ ya da VPN")
	if _empty_hint:
		_empty_hint.text = tr("Steam'deki TacticalDark odaları burada otomatik belirir.") if steam \
			else tr("Aynı ağdaki odalar burada otomatik belirir.")
	if _code_info:
		_code_info.text = tr("Oda sahibinden 6 haneli Steam oda kodunu iste.") if steam \
			else tr("Oda sahibinden 7 haneli oda kodunu iste. Yerel test için IP adresi de yazabilirsin.")


func _open_play_panel(which: String) -> void:
	_show_tab(which)
	_fit_play_card()
	# Sarılan metnin boyu yerleşimden sonra belli olur → kısa kart (KOD) bir kare sonra yeniden ölçülür
	if not get_tree().process_frame.is_connected(_fit_play_card):
		get_tree().process_frame.connect(_fit_play_card, CONNECT_ONE_SHOT)
	if _cards_3d:
		_cards_3d.set_input_blocked(true)
	if not _play_modal.visible:
		_fade_layer(_play_modal, _play_blur, _play_card, true)
	_update_listening()
	# İlk alana odak — klavyeyle doğrudan yazılabilsin
	match which:
		"create":
			_room_name_input.grab_focus()
		"code": _code_input.grab_focus()


func _close_play_panel() -> void:
	if not _play_modal.visible:
		return
	_fade_layer(_play_modal, _play_blur, _play_card, false)
	if _cards_3d:
		_cards_3d.set_input_blocked(false)
	_set_status("")
	# Alt menü açık kalır; odak geri gelsin (klavyeyle gezinme kopmasın)
	if _play_open:
		(_play_items[_current_tab]["button"] as Button).grab_focus()
	_update_listening.call_deferred()


## ODALAR: solda bütün filtreler hep açık, sağda oda listesi
func _build_browse_page() -> Control:
	var page := HBoxContainer.new()
	page.add_theme_constant_override("separation", 26)
	page.add_child(_build_filter_column())
	page.add_child(VSeparator.new())

	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 12)
	page.add_child(right)

	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 10)
	right.add_child(bar)
	_scan_dot = UITheme.label("●", 17, UITheme.SUCCESS)
	bar.add_child(_scan_dot)
	_room_count_lbl = UITheme.label("", 18, UITheme.TEXT_DIM, UITheme.font_caps)
	_room_count_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(_room_count_lbl)
	_filter_clear_btn = Button.new()
	_filter_clear_btn.text = "FİLTRELERİ TEMİZLE"
	_filter_clear_btn.theme_type_variation = "GhostButton"
	_filter_clear_btn.focus_mode = Control.FOCUS_NONE
	_filter_clear_btn.pressed.connect(_clear_room_filters)
	bar.add_child(_filter_clear_btn)
	var refresh := Button.new()
	refresh.text = "↻  Yenile"
	refresh.theme_type_variation = "GhostButton"
	refresh.pressed.connect(_on_refresh_pressed.bind(refresh))
	bar.add_child(refresh)
	bar.custom_minimum_size.y = refresh.get_combined_minimum_size().y

	var stack := Control.new()
	stack.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(stack)

	_room_scroll = ScrollContainer.new()
	_room_scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	_room_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	stack.add_child(_room_scroll)
	_room_list = VBoxContainer.new()
	_room_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_room_list.add_theme_constant_override("separation", 10)
	_room_scroll.add_child(_room_list)

	# Boş durum
	var empty := CenterContainer.new()
	empty.set_anchors_preset(Control.PRESET_FULL_RECT)
	stack.add_child(empty)
	_empty_state = empty
	# Filtre sonrası oda kalmadı
	var fe := CenterContainer.new()
	fe.set_anchors_preset(Control.PRESET_FULL_RECT)
	fe.visible = false
	stack.add_child(fe)
	_filter_empty = fe
	var fe_box := VBoxContainer.new()
	fe_box.add_theme_constant_override("separation", 17)
	fe.add_child(fe_box)
	var fe_lbl := UITheme.label("Filtreye uyan oda yok", 28, UITheme.TEXT, UITheme.font_bold)
	fe_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	fe_box.add_child(fe_lbl)
	var fe_btn := Button.new()
	fe_btn.text = "FİLTRELERİ TEMİZLE"
	fe_btn.theme_type_variation = "GhostButton"
	fe_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	fe_btn.pressed.connect(_clear_room_filters)
	fe_box.add_child(fe_btn)
	var empty_box := VBoxContainer.new()
	empty_box.add_theme_constant_override("separation", 10)
	empty.add_child(empty_box)
	var icon := UITheme.label("◎", 73, Color(UITheme.ACCENT, 0.5))
	icon.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	empty_box.add_child(icon)
	var e1 := UITheme.label("Henüz oda bulunamadı", 28, UITheme.TEXT, UITheme.font_bold)
	e1.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	empty_box.add_child(e1)
	var e2 := UITheme.label("Aynı ağdaki odalar burada otomatik belirir.", 22, UITheme.TEXT_DIM)
	_empty_hint = e2
	e2.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	empty_box.add_child(e2)
	empty_box.add_child(_spacer(13))
	var e_btns := HBoxContainer.new()
	e_btns.alignment = BoxContainer.ALIGNMENT_CENTER
	e_btns.add_theme_constant_override("separation", 17)
	empty_box.add_child(e_btns)
	var go_create := Button.new()
	go_create.text = "Oda Kur"
	go_create.theme_type_variation = "PrimaryButton"
	go_create.pressed.connect(_open_play_panel.bind("create"))
	e_btns.add_child(go_create)
	var go_code := Button.new()
	go_code.text = "Kod ile Katıl"
	go_code.pressed.connect(_open_play_panel.bind("code"))
	e_btns.add_child(go_code)
	return page


## ODA KUR: solda harita, sağda ayarlar; özet + ODAYI KUR panelin sabit alt şeridinde (_build_play_modal)
func _build_create_page() -> Control:
	var root := HBoxContainer.new()
	root.add_theme_constant_override("separation", 42)
	_map_banner = MAP_PREVIEW_BANNER.new()
	_map_banner.map_selected.connect(func(_i: int) -> void:
		_update_size_options()
		_update_create_summary())
	_map_banner.size_flags_stretch_ratio = 1.06
	root.add_child(_map_banner)
	var page := VBoxContainer.new()
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.alignment = BoxContainer.ALIGNMENT_BEGIN
	page.add_theme_constant_override("separation", 32)
	root.add_child(page)

	# Oda adı + şifre yan yana
	var id_row := HBoxContainer.new()
	id_row.add_theme_constant_override("separation", 20)
	page.add_child(id_row)
	_room_name_input = LineEdit.new()
	_room_name_input.max_length = 32
	_room_name_input.text_submitted.connect(func(_t: String) -> void: _on_host_pressed())
	_room_name_input.focus_entered.connect(func() -> void:
		_room_name_input.placeholder_text = tr("%s'nin Odası") % _get_player_name(tr("Oyuncu")))
	var name_field := _field("ODA ADI", _room_name_input)
	name_field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_room_name_input.custom_minimum_size.y = 50
	id_row.add_child(name_field)
	_password_input = LineEdit.new()
	_password_input.placeholder_text = "Herkese açık"
	_password_input.secret = true
	_password_input.text_submitted.connect(func(_t: String) -> void: _on_host_pressed())
	var pw_field := _field("ŞİFRE  (OPSİYONEL)", _password_input, _make_reveal_button(_password_input, 92))
	pw_field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_password_input.custom_minimum_size.y = 50
	id_row.add_child(pw_field)

	# Format (bölümlü düğmeler). Lobby ODA AYARLARI ile aynı kural: harita takım boyutunu sınırlar
	var seg := HBoxContainer.new()
	seg.add_theme_constant_override("separation", 10)
	var group := ButtonGroup.new()
	for s in range(NetworkManager.TEAM_SIZE_MIN, NetworkManager.TEAM_SIZE_MAX + 1):
		var b := Button.new()
		b.text = NetworkManager.get_format_text(s)
		b.toggle_mode = true
		b.button_group = group
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size.y = 46
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_override("font", UITheme.font_mono)
		b.toggled.connect(func(on: bool) -> void:
			if on:
				_select_size(s))
		seg.add_child(b)
		_size_buttons.append(b)
	_players_lbl = UITheme.label("", 18, UITheme.TEXT_DIM, UITheme.font_caps)
	page.add_child(_caption_field("FORMAT", _players_lbl, seg,
		"Her takımdaki oyuncu sayısını belirler (2v2v2v2 – 5v5v5v5). Bazı küçük haritalarda üst sınır daha düşük olabilir."))

	# Oyun modu + silah yan yana
	var duo := HBoxContainer.new()
	duo.add_theme_constant_override("separation", 20)
	page.add_child(duo)

	# Oyun modu: TAKIMLI / HERKES TEK
	var pm_row := HBoxContainer.new()
	pm_row.add_theme_constant_override("separation", 10)
	var pm_group := ButtonGroup.new()
	var pm_defs: Array[Array] = [["team", "TAKIMLI"], ["deathmatch", "HERKES TEK"]]
	for pi in pm_defs.size():
		var pb := Button.new()
		pb.text = pm_defs[pi][1]
		pb.toggle_mode = true
		pb.button_group = pm_group
		pb.focus_mode = Control.FOCUS_NONE
		pb.custom_minimum_size.y = 46
		pb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var pm_id: String = pm_defs[pi][0]
		pb.toggled.connect(func(on: bool) -> void:
			if on:
				_select_play_mode(pm_id))
		pm_row.add_child(pb)
		_play_mode_buttons.append(pb)
	duo.add_child(_caption_field("OYUN MODU", _make_note("play"), pm_row,
		"TAKIMLI: 4 takım halinde mücadele edilir.\nHERKES TEK: Herkes tek başına savaşır, takım arkadaşı yoktur."))

	# Silah modu: NORMAL / SADECE BIÇAK
	var weapon_seg := HBoxContainer.new()
	weapon_seg.add_theme_constant_override("separation", 10)
	var weapon_group := ButtonGroup.new()
	for wi in 2:
		var wb := Button.new()
		wb.text = "SADECE BIÇAK" if wi == 1 else "NORMAL"
		wb.toggle_mode = true
		wb.button_group = weapon_group
		wb.focus_mode = Control.FOCUS_NONE
		wb.custom_minimum_size.y = 46
		wb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		wb.toggled.connect(func(on: bool) -> void:
			if on:
				_select_weapon("knife" if wi == 1 else "normal"))
		weapon_seg.add_child(wb)
		_weapon_buttons.append(wb)
	duo.add_child(_caption_field("SİLAH", _make_note("weapon"), weapon_seg,
		"NORMAL: Her operatör kendi silahıyla başlar.\nSADECE BIÇAK: Yalnızca yakın dövüş bıçağı kullanılır (Özel Silah gücü kapalıdır)."))

	# Oyun türü: KARTLI / SÜRELİ + süre/kart
	var mode_row := HBoxContainer.new()
	mode_row.add_theme_constant_override("separation", 10)
	var mode_group := ButtonGroup.new()
	var mode_defs: Array[Array] = [["cards", "KARTLI"], ["timed", "SÜRELİ"]]
	for mi in mode_defs.size():
		var mb := Button.new()
		mb.text = mode_defs[mi][1]
		mb.toggle_mode = true
		mb.button_group = mode_group
		mb.focus_mode = Control.FOCUS_NONE
		mb.custom_minimum_size.y = 46
		mb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var mode_id: String = mode_defs[mi][0]
		mb.toggled.connect(func(on: bool) -> void:
			if on:
				_select_mode(mode_id))
		mode_row.add_child(mb)
		_mode_buttons.append(mb)
	_minutes_spin = NUMBER_STEPPER.new()
	_minutes_spin.min_value = NetworkManager.MATCH_MINUTES_MIN
	_minutes_spin.max_value = NetworkManager.MATCH_MINUTES_MAX
	_minutes_spin.fmt = "%d dk"
	_minutes_spin.snap = 5   # düğmeler 5'er dk (elle yazım serbest)
	_minutes_spin.value = NetworkManager.MATCH_MINUTES_DEFAULT
	_minutes_spin.control_height = 50.0
	_minutes_spin.value_changed.connect(func(v: int) -> void:
		_match_minutes = v
		_update_create_summary())
	mode_row.add_child(_minutes_spin)
	_cards_spin = NUMBER_STEPPER.new()
	_cards_spin.min_value = NetworkManager.CARD_COUNT_MIN
	_cards_spin.max_value = NetworkManager.CARD_COUNT_MAX
	_cards_spin.fmt = "%d kart"
	_cards_spin.value = NetworkManager.CARD_COUNT_MIN
	_cards_spin.control_height = 50.0
	_cards_spin.value_changed.connect(func(v: int) -> void:
		_card_count = v
		_update_create_summary())
	mode_row.add_child(_cards_spin)
	page.add_child(_caption_field("OYUN TÜRÜ", _make_note("win"), mode_row,
		"KARTLI: Haritadaki kartları toplayıp çıkış kapısını açan kazanır.\nSÜRELİ: Süre dolduğunda en çok öldürmeye sahip taraf kazanır."))

	# Özel güç modu (Lobby ODA AYARLARI ile aynı; oda kurulduktan sonra da ⚙ ile değişir)
	var powers_seg := HBoxContainer.new()
	powers_seg.add_theme_constant_override("separation", 10)
	var powers_group := ButtonGroup.new()
	var power_labels := ["NORMAL", "SINIRSIZ", "KAPALI"]
	for pi in NetworkManager.POWER_MODES.size():
		var pb := Button.new()
		pb.text = power_labels[pi]
		pb.toggle_mode = true
		pb.button_group = powers_group
		pb.focus_mode = Control.FOCUS_NONE
		pb.custom_minimum_size.y = 46
		pb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var pm_id: String = NetworkManager.POWER_MODES[pi]
		pb.tooltip_text = tr("B tuşuyla istediğin gücü seç (her gücün kendi bekleme süresi var)") if pm_id == "unlimited" \
			else (tr("Kapalıyken yerde güç çıkmaz, başlangıç güçleri verilmez") if pm_id == "off" else tr("Haritada rastgele güçler doğar"))
		pb.toggled.connect(func(on: bool) -> void:
			if on:
				_select_power_mode(pm_id))
		powers_seg.add_child(pb)
		_power_mode_buttons.append(pb)
	page.add_child(_caption_field("ÖZEL GÜÇ", _make_note("power"), powers_seg,
		"NORMAL: Haritada rastgele güçler doğar.\nSINIRSIZ: B tuşuyla istediğin gücü seçersin (her gücün kendi bekleme süresi vardır).\nKAPALI: Maçta özel güç kullanılmaz."))
	for f: Control in duo.get_children():
		f.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for b: Button in _size_buttons + _play_mode_buttons + _weapon_buttons + _mode_buttons + _power_mode_buttons:
		b.custom_minimum_size.y = 50
		b.add_theme_font_size_override("font_size", 19)
		_tighten_button(b, 6)
	_load_room_prefs()
	return root


## Başlığın sağında seçili ayarın kısa açıklaması
func _make_note(key: String) -> Label:
	var l := UITheme.label("", 16, UITheme.TEXT_DIM)
	_play_notes[key] = l
	return l


## Düğmenin yatay iç boşluğunu daraltır (yan yana çok seçenek sığsın)
func _tighten_button(b: Button, margin_h: float) -> void:
	for n: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var sb := get_theme_stylebox(n, "Button").duplicate() as StyleBox
		sb.content_margin_left = margin_h
		sb.content_margin_right = margin_h
		sb.content_margin_top = 4
		sb.content_margin_bottom = 4
		b.add_theme_stylebox_override(n, sb)


## Alt şerit özeti + başlık yanı açıklamalar. Kurulum sırasında eksik parçayla da çağrılır
func _update_create_summary() -> void:
	if _create_summary == null or _team_size <= 0:
		return
	var dm := _play_mode == "deathmatch"
	var timed := _win_mode == "timed"
	_play_notes["play"].text = "Herkes tek başına" if dm else "4 takım yarışır"
	_play_notes["weapon"].text = "Yalnız yakın dövüş" if _weapon_mode == "knife" else "Herkes kendi silahıyla"
	_play_notes["win"].text = "Süre bitince en çok öldüren kazanır" if timed else "Kartları topla, çıkışı aç"
	_play_notes["power"].text = {"unlimited": "B tuşuyla istediğin gücü seç", "off": "Maçta özel güç yok"}.get(
		_power_mode, "Haritada rastgele güçler doğar")
	var parts: PackedStringArray = [
		tr(String(NetworkManager.MAPS[_map_banner.selected]["name"])),
		NetworkManager.get_format_text(_team_size),
		tr("herkes tek") if dm else tr("takımlı"),
		(tr("%d dk") % _match_minutes) if timed else (tr("%d kart") % (1 if dm else _card_count)),
	]
	if _weapon_mode == "knife":
		parts.append(tr("sadece bıçak"))
	if _power_mode != "normal":
		parts.append(tr("sınırsız güç") if _power_mode == "unlimited" else tr("özel güç kapalı"))
	_create_summary.text = ", ".join(parts)


func _build_code_page() -> Control:
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 23)
	var info := UITheme.label("Oda sahibinden 7 haneli oda kodunu iste. Yerel test için IP adresi de yazabilirsin.", 22, UITheme.TEXT_DIM)
	_code_info = info
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(info)
	page.add_child(_spacer(7))

	_code_input = LineEdit.new()
	_code_input.placeholder_text = "ABCD234"
	_code_input.max_length = 15
	_code_input.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_code_input.add_theme_font_override("font", UITheme.font_mono)
	_code_input.add_theme_font_size_override("font_size", 47)
	_code_input.text_changed.connect(_on_code_text_changed)
	_code_input.text_submitted.connect(func(_t: String) -> void: _on_join_code_pressed())
	page.add_child(_field("ODA KODU", _code_input))

	_code_pw_input = LineEdit.new()
	_code_pw_input.placeholder_text = "Oda şifreliyse"
	_code_pw_input.secret = true
	_code_pw_input.text_submitted.connect(func(_t: String) -> void: _on_join_code_pressed())
	page.add_child(_field("ŞİFRE", _code_pw_input, _make_reveal_button(_code_pw_input)))

	page.add_child(_spacer(13))
	_join_btn = Button.new()
	_join_btn.text = "KATIL"
	_join_btn.theme_type_variation = "PrimaryButton"
	_join_btn.custom_minimum_size = Vector2(0, 83)
	_join_btn.add_theme_font_size_override("font_size", 27)
	_join_btn.pressed.connect(_on_join_code_pressed)
	page.add_child(_join_btn)
	return page


func _build_password_modal() -> void:
	_modal = ColorRect.new()
	(_modal as ColorRect).color = Color(0, 0, 0, 0.65)
	_modal.set_anchors_preset(Control.PRESET_FULL_RECT)
	_modal.mouse_filter = Control.MOUSE_FILTER_STOP
	_modal.visible = false
	add_child(_modal)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_modal.add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(633, 0)
	var card_style := UITheme.style(UITheme.SURFACE_2, 27, Color(UITheme.ACCENT, 0.3), 1, 40, 37)
	card_style.shadow_color = Color(0, 0, 0, 0.5)
	card_style.shadow_size = 50
	card.add_theme_stylebox_override("panel", card_style)
	center.add_child(card)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 20)
	card.add_child(box)
	box.add_child(UITheme.label("🔒  ŞİFRELİ ODA", 20, UITheme.ACCENT, UITheme.font_caps))
	_modal_room_lbl = UITheme.label("", 33, UITheme.TEXT, UITheme.font_bold)
	_modal_room_lbl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED   # oda adı kullanıcı metni
	box.add_child(_modal_room_lbl)

	_modal_pw_input = LineEdit.new()
	_modal_pw_input.placeholder_text = "Oda şifresi"
	_modal_pw_input.secret = true
	_modal_pw_input.text_submitted.connect(func(_t: String) -> void: _on_modal_join())
	box.add_child(_modal_pw_input)

	_modal_status = UITheme.label("", 20, UITheme.DANGER)
	box.add_child(_modal_status)

	var btns := HBoxContainer.new()
	btns.add_theme_constant_override("separation", 17)
	btns.alignment = BoxContainer.ALIGNMENT_END
	box.add_child(btns)
	var cancel := Button.new()
	cancel.text = "Vazgeç"
	cancel.theme_type_variation = "GhostButton"
	cancel.pressed.connect(_close_modal)
	btns.add_child(cancel)
	var join := Button.new()
	join.text = "KATIL"
	join.theme_type_variation = "PrimaryButton"
	join.custom_minimum_size = Vector2(200, 0)
	join.pressed.connect(_on_modal_join)
	btns.add_child(join)


## Alt ortada cam bildirim — panel kapalıyken gelen durum mesajları (bağlantı hatası, maçtan atılma) burada görünür
func _build_toast() -> void:
	_toast = PanelContainer.new()
	_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast.add_theme_stylebox_override("panel", UITheme.style(UITheme.SURFACE_2, UITheme.RADIUS, UITheme.BORDER, 1, 33, 17))
	_toast.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_toast.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_toast.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_toast.offset_bottom = -67
	_toast.modulate.a = 0.0
	add_child(_toast)
	_toast_lbl = UITheme.label("", 23, UITheme.TEXT)
	_toast.add_child(_toast_lbl)


func _show_toast(text: String, col: Color) -> void:
	_toast_lbl.text = text
	_toast_lbl.add_theme_color_override("font_color", col)
	# Genişlik metne göre değişir — ortada kalsın
	_toast.reset_size()
	_toast.offset_left = -_toast.size.x * 0.5
	_toast.offset_right = _toast.size.x * 0.5
	if _toast_tween:
		_toast_tween.kill()
	_toast_tween = create_tween()
	_toast_tween.tween_property(_toast, "modulate:a", 1.0, 0.2)
	_toast_tween.tween_interval(TOAST_TIME)
	_toast_tween.tween_property(_toast, "modulate:a", 0.0, 0.6)


func _build_room_row(code: String, room: Dictionary) -> Control:
	var has_pw: bool = room.get("has_password", false)
	var room_ip: String = room.get("ip", "")
	var count: int = room.get("player_count", 0)
	var room_name: String = room.get("room_name", code)
	# Oda özellikleri (RoomManager broadcast — eski sürüm host'larda alanlar yoksa varsayılan)
	var team_size: int = int(room.get("team_size", NetworkManager.TEAM_SIZE_MAX))
	var max_players: int = int(room.get("max_players", NetworkManager.MAX_PLAYERS))
	var map_name: String = room.get("map_name", "Labirent")
	var in_game: bool = room.get("state", "lobby") == "game"
	var full := count >= max_players

	var row := PanelContainer.new()
	row.add_theme_stylebox_override("panel", UITheme.style(UITheme.SURFACE_2, UITheme.RADIUS, UITheme.BORDER, 1, 10, 10))

	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 22)
	row.add_child(h)

	var img := TextureRect.new()
	img.custom_minimum_size = Vector2(150, 88)
	img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	img.self_modulate = MAP_THUMB.TINT
	for m: Dictionary in NetworkManager.MAPS:
		if m["name"] == map_name:
			img.texture = MAP_THUMB.small_texture(String(m["id"]))
	h.add_child(img)

	var info := VBoxContainer.new()
	info.add_theme_constant_override("separation", 1)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(info)
	var name_lbl := UITheme.label(room_name, 24, UITheme.TEXT, UITheme.font_bold)
	name_lbl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED   # oda adı kullanıcı metni
	info.add_child(name_lbl)
	info.add_child(UITheme.label(map_name, 18, UITheme.TEXT))
	var detail := UITheme.label(_room_detail_text(room, team_size, code), 18, UITheme.TEXT_DIM)
	detail.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	info.add_child(detail)
	for l: Label in info.get_children():
		l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS

	# Doluluk + durum
	var cap_box := VBoxContainer.new()
	cap_box.add_theme_constant_override("separation", 1)
	cap_box.custom_minimum_size = Vector2(120, 0)
	cap_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(cap_box)
	cap_box.add_child(UITheme.label("%d / %d" % [count, max_players], 22,
		UITheme.DANGER if full else UITheme.TEXT, UITheme.font_bold))
	cap_box.add_child(UITheme.label("Oyunda" if in_game else "Beklemede", 18,
		UITheme.DANGER if in_game else UITheme.SUCCESS))
	for l: Label in cap_box.get_children():
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

	var btn := Button.new()
	# Oyun sürerken katılım yok (host da reddeder) — bitince tekrar denenebilir
	btn.text = "OYUNDA" if in_game else ("DOLU" if full else "KATIL")
	btn.disabled = full or in_game
	btn.tooltip_text = "Oyun devam ediyor — bitince katılabilirsin" if in_game else ""
	btn.theme_type_variation = "PrimaryButton"
	btn.custom_minimum_size = Vector2(150, 56)
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.pressed.connect(_on_room_join_btn.bind(code, room_name, room_ip, has_pw))
	h.add_child(btn)
	return row


## "3v3v3v3, 2 kart, sınırsız güç, şifreli   KOD ABC1234" (eski sürüm host'larda olmayan alan → varsayılan)
func _room_detail_text(room: Dictionary, team_size: int, code: String) -> String:
	var wm := str(room.get("win_mode", "cards"))
	var parts: PackedStringArray = [NetworkManager.get_format_text(team_size)]
	if wm == "deathmatch" or str(room.get("play_mode", "team")) == "deathmatch":
		parts.append(tr("herkes tek"))
	if wm in ["timed", "deathmatch"]:
		parts.append(tr("%d dk") % int(room.get("match_minutes", 10)))
	else:
		parts.append(tr("%d kart") % int(room.get("card_count", 1)))
	if str(room.get("weapon_mode", "normal")) == "knife":
		parts.append(tr("sadece bıçak"))
	var pm := str(room.get("power_mode", ""))
	if pm == "unlimited":
		parts.append(tr("sınırsız güç"))
	elif pm == "off" or not bool(room.get("powers", true)):
		parts.append(tr("özel güç kapalı"))
	if bool(room.get("has_password", false)):
		parts.append(tr("şifreli"))
	return ", ".join(parts) + "     " + (tr("KOD  %s") % code)


# ─────────────────────────────────────────────
#  Küçük yardımcılar
# ─────────────────────────────────────────────

func _spacer(h: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


func _field(caption: String, input: LineEdit, trailing: Control = null) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	box.add_child(UITheme.label(caption, 18, UITheme.TEXT_DIM, UITheme.font_caps))
	input.custom_minimum_size.y = 73
	input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	input.text_changed.connect(func(_t: String) -> void: _set_status(""))
	if trailing:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 13)
		row.add_child(input)
		row.add_child(trailing)
		box.add_child(row)
	else:
		box.add_child(input)
	return box


## Başlık solda (+ isteğe bağlı 'i' bilgi ikonu), bilgi etiketi sağda; altında kontrol
func _caption_field(caption: String, info: Label, control: Control, help_text: String = "") -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	var cap := UITheme.label(caption, 18, UITheme.TEXT_DIM, UITheme.font_caps)
	cap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(cap)
	if not help_text.is_empty():
		head.add_child(_make_info_badge(caption, help_text))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(spacer)
	info.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(info)
	box.add_child(head)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(control)
	return box


## Başlık yanı 'i' bilgi düğmesi (genel buton tipi) — fare ile üzerine gelince Oda Kur tarzı kompakt cam panel açar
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
	# Boyut hesaplandıktan sonra butonun sağına/üstüne hizala, ekrandan taşmasın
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


func _select_play_mode(mode: String) -> void:
	_play_mode = "deathmatch" if mode == "deathmatch" else "team"
	var idx := 1 if _play_mode == "deathmatch" else 0
	for i in _play_mode_buttons.size():
		_play_mode_buttons[i].set_pressed_no_signal(i == idx)
	_sync_cards_spin()
	_update_create_summary()


func _select_mode(mode: String) -> void:
	_win_mode = "timed" if mode == "timed" else "cards"
	var idx := 1 if _win_mode == "timed" else 0
	# set_pressed_no_signal ButtonGroup'taki diğer düğmeyi BIRAKMAZ → tümünü açıkça ayarla
	for i in _mode_buttons.size():
		_mode_buttons[i].set_pressed_no_signal(i == idx)
	_minutes_spin.visible = _win_mode == "timed"
	_sync_cards_spin()
	_update_create_summary()


func _sync_cards_spin() -> void:
	_cards_spin.visible = _win_mode == "cards"
	var locked_dm := _play_mode == "deathmatch"
	_cards_spin.set_disabled(locked_dm)
	_cards_spin.set_value_no_signal(1 if locked_dm else _card_count)


## Silah modu: "normal" / "knife". Özel güç her iki modda da seçilebilir (bıçakta özel silah doğmaz/seçilmez)
func _select_weapon(mode: String) -> void:
	_weapon_mode = "knife" if mode == "knife" else "normal"
	var idx := 1 if _weapon_mode == "knife" else 0
	for i in _weapon_buttons.size():
		_weapon_buttons[i].set_pressed_no_signal(i == idx)
	_update_create_summary()


func _select_power_mode(mode: String) -> void:
	_power_mode = mode if NetworkManager.POWER_MODES.has(mode) else "normal"
	var idx := NetworkManager.POWER_MODES.find(_power_mode)
	for i in _power_mode_buttons.size():
		_power_mode_buttons[i].set_pressed_no_signal(i == idx)
	_update_create_summary()


func _select_size(size: int) -> void:
	_team_size = size
	_players_lbl.text = tr("%d OYUNCU") % (size * 4)
	var b := _size_buttons[size - NetworkManager.TEAM_SIZE_MIN]
	if not b.button_pressed:
		b.set_pressed_no_signal(true)
	_update_create_summary()


## Seçili haritanın kaldıramadığı formatlar kapanır (ör. Karantina Hastanesi en fazla 3v3v3v3); seçim sığmıyorsa kırpılır
func _update_size_options() -> void:
	var map_max := NetworkManager.get_map_max_team(NetworkManager.MAPS[_map_banner.selected]["id"])
	for i in _size_buttons.size():
		_size_buttons[i].disabled = NetworkManager.TEAM_SIZE_MIN + i > map_max
	_select_size(mini(_team_size, map_max))


## Son kurulan odanın harita/format seçimi hatırlanır (user://settings.cfg [room])
func _load_room_prefs() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	var map_id: String = cfg.get_value("room", "map", NetworkManager.MAPS[0]["id"])
	_map_banner.select(0)
	for i in NetworkManager.MAPS.size():
		if NetworkManager.MAPS[i]["id"] == map_id:
			_map_banner.select(i)
	_team_size = clampi(int(cfg.get_value("room", "team_size", NetworkManager.TEAM_SIZE_MAX)),
		NetworkManager.TEAM_SIZE_MIN, NetworkManager.TEAM_SIZE_MAX)
	var saved_pm := str(cfg.get_value("room", "power_mode", ""))
	if not NetworkManager.POWER_MODES.has(saved_pm):
		saved_pm = "normal" if bool(cfg.get_value("room", "powers", true)) else "off"
	_select_power_mode(saved_pm)
	_select_weapon(str(cfg.get_value("room", "weapon_mode", "normal")))
	var pm: String = str(cfg.get_value("room", "play_mode", "team"))
	var wm: String = str(cfg.get_value("room", "win_mode", "cards"))
	if wm == "deathmatch":
		pm = "deathmatch"
		wm = "timed"
	_play_mode = "deathmatch" if pm == "deathmatch" else "team"
	_win_mode = "timed" if wm == "timed" else "cards"
	_match_minutes = clampi(int(cfg.get_value("room", "match_minutes", NetworkManager.MATCH_MINUTES_DEFAULT)),
		NetworkManager.MATCH_MINUTES_MIN, NetworkManager.MATCH_MINUTES_MAX)
	_card_count = clampi(int(cfg.get_value("room", "card_count", 1)), NetworkManager.CARD_COUNT_MIN, NetworkManager.CARD_COUNT_MAX)
	_select_play_mode(_play_mode)
	_select_mode(_win_mode)
	_minutes_spin.set_value_no_signal(_match_minutes)
	_sync_cards_spin()
	_update_size_options()


func _save_room_prefs(map_id: String, size: int) -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value("room", "map", map_id)
	cfg.set_value("room", "team_size", size)
	cfg.set_value("room", "power_mode", _power_mode)
	cfg.set_value("room", "powers", _power_mode != "off")
	cfg.set_value("room", "weapon_mode", _weapon_mode)
	cfg.set_value("room", "play_mode", _play_mode)
	cfg.set_value("room", "win_mode", _win_mode)
	cfg.set_value("room", "match_minutes", _match_minutes)
	cfg.set_value("room", "card_count", _card_count)
	cfg.save(SETTINGS_PATH)


func _make_reveal_button(target: LineEdit, width: float = 127.0) -> Button:
	var b := Button.new()
	b.text = "Göster"
	b.toggle_mode = true
	b.theme_type_variation = "GhostButton"
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(width, 0)
	b.toggled.connect(func(on: bool) -> void:
		target.secret = not on
		b.text = "Gizle" if on else "Göster")
	return b


## Durum: panel açıkken panelin altında, kapalıyken alt ortada bildirim (boş metin bildirimi tetiklemez)
func _set_status(text: String, kind: String = "info") -> void:
	if _status_lbl == null:
		return
	_status_lbl.text = text
	# ODA KUR'da boş satır yer tutmaz: özet, düğmeyle aynı hizada ortalanır
	_status_lbl.visible = _current_tab != "create" or not text.is_empty()
	var col := UITheme.TEXT_DIM
	match kind:
		"error": col = UITheme.DANGER
		"ok":    col = UITheme.SUCCESS
		"busy":  col = UITheme.ACCENT
	_status_lbl.add_theme_color_override("font_color", col)
	if not text.is_empty() and not _play_modal.visible:
		_show_toast(text, col)


func _set_busy(busy: bool) -> void:
	_host_btn.disabled = busy
	_join_btn.disabled = busy


## Geçerli oyuncu adını döner; boşsa hata gösterip "" döner (fallback verilirse onu döner).
func _get_player_name(fallback: String = "") -> String:
	var n := _name_input.text.strip_edges()
	if n.is_empty() and fallback.is_empty():
		# Ad kutusu bulanık panelin arkasında kalmasın — paneli kapat, ada odaklan
		_close_play_panel()
		_set_status("Önce bir operatör adı gir.", "error")
		_name_input.grab_focus()
	return n if not n.is_empty() else fallback


func _random_name() -> String:
	return "%s_%d" % [CALLSIGNS.pick_random(), randi_range(10, 99)]


func _load_name() -> String:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK:
		var saved: String = cfg.get_value("player", "name", "")
		if not saved.is_empty():
			return saved
	return _random_name()


func _save_name(player_name: String) -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value("player", "name", player_name)
	cfg.save(SETTINGS_PATH)


# ─────────────────────────────────────────────
#  Sayfalar
# ─────────────────────────────────────────────

func _show_tab(which: String) -> void:
	_play_crumb.text = _play_item_text(which)
	var wide := which != "code"
	var bar_home: Node = _play_head if wide else _play_box
	if _transport_bar.get_parent() != bar_home:
		_transport_bar.reparent(bar_home, false)
		bar_home.move_child(_transport_bar, 1)
	_transport_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_play_crumb.size_flags_horizontal = Control.SIZE_FILL if wide else Control.SIZE_EXPAND_FILL
	_host_btn.visible = which == "create"
	_create_summary.visible = which == "create"
	if _current_tab == which:
		_fit_play_card()
		return
	_current_tab = which
	for key: String in _pages:
		(_pages[key] as Control).visible = (key == which)
	_fit_play_card()
	_set_status("")
	if which == "browse":
		_refresh_room_list()


## Oyun modal kartını her UI ölçeğinde (%80–%120) ve ekran boyutunda taşmayacak şekilde sığdırır
func _fit_play_card() -> void:
	if _play_card == null or _current_tab.is_empty() or not PLAY_CARD_SIZE.has(_current_tab):
		return
	var vp := get_viewport_rect().size
	var max_w := maxf(480.0, vp.x - 64.0)
	var max_h := maxf(400.0, vp.y - 64.0)
	var base_sz: Vector2 = PLAY_CARD_SIZE[_current_tab]
	var target_w := minf(base_sz.x, max_w)
	var target_h := minf(base_sz.y, max_h)
	if base_sz.y <= 0.0:
		var active_page := _pages.get(_current_tab) as Control
		var page_h := active_page.get_combined_minimum_size().y if active_page != null else 560.0
		# Başlık satırı + durum etiketi + panel üst/alt iç boşluğu (~136 px)
		target_h = minf(page_h + 250.0, max_h)   # + STEAM/LAN çubuğu
	_play_card.custom_minimum_size = Vector2(target_w, target_h)
	_play_card.reset_size()


func _play_item_text(key: String) -> String:
	for item: Array in PLAY_ITEMS:
		if item[0] == key:
			return item[1]
	return ""


# ─────────────────────────────────────────────
#  Odalar
# ─────────────────────────────────────────────

## Yenile: dinlemeyi baştan kurar (liste temizlenir, odalar yayın aralığı ≤2 sn içinde tekrar gelir) + görsel geri bildirim
func _on_refresh_pressed(btn: Button) -> void:
	RoomManager.refresh()
	_refresh_room_list()
	btn.disabled = true
	btn.text = "↻  Taranıyor…"
	await get_tree().create_timer(2.2).timeout
	if is_instance_valid(btn):
		btn.disabled = false
		btn.text = "↻  Yenile"


func _refresh_room_list() -> void:
	for child in _room_list.get_children():
		child.queue_free()
	var rooms := RoomManager.discovered_rooms
	var shown: Array[String] = []
	for code: String in rooms:
		if _room_matches_filters(rooms[code]):
			shown.append(code)
	var filtering := _has_room_filters()
	_empty_state.visible = rooms.is_empty()
	_room_scroll.visible = not shown.is_empty()
	if _filter_empty:
		_filter_empty.visible = not rooms.is_empty() and shown.is_empty()
	if _rooms_badge:
		if rooms.is_empty():
			_rooms_badge.text = ""
		else:
			_rooms_badge.text = ("%d / %d" % [shown.size(), rooms.size()]) if filtering else str(rooms.size())
	if not RoomManager.is_listening():
		_room_count_lbl.text = "DİNLEME PORTU MEŞGUL · TEKRAR DENENİYOR..."
	elif rooms.is_empty():
		_room_count_lbl.text = tr("TARANIYOR...")
	elif filtering:
		_room_count_lbl.text = tr("%d / %d ODA") % [shown.size(), rooms.size()]
	else:
		_room_count_lbl.text = tr("%d ODA BULUNDU") % rooms.size()
	for code: String in shown:
		_room_list.add_child(_build_room_row(code, rooms[code]))
	_update_filter_ui()


# ─────────────────────────────────────────────
#  Oda filtreleri
# ─────────────────────────────────────────────

## Dışarıdan da çağrılabilir: listeyi mevcut filtrelerle yeniden süzer
func _apply_room_filters() -> void:
	_refresh_room_list()


func _has_room_filters() -> bool:
	for key: String in FILTER_KEYS:
		if not (_room_filters.get(key, []) as Array).is_empty():
			return true
	return false


func _clear_room_filters() -> void:
	for key: String in FILTER_KEYS:
		_room_filters[key] = []
	_save_room_filters()
	_apply_room_filters()


func _load_room_filters() -> void:
	var cfg := ConfigFile.new()
	var ok := cfg.load(SETTINGS_PATH) == OK
	for key: String in FILTER_KEYS:
		var arr: Array = []
		if ok:
			var v: Variant = cfg.get_value("room_filter", key, [])
			if v is Array:
				arr = (v as Array).duplicate()
		_room_filters[key] = arr


func _save_room_filters() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	for key: String in FILTER_KEYS:
		cfg.set_value("room_filter", key, _room_filters.get(key, []))
	cfg.save(SETTINGS_PATH)


## Oda bu filtrelere uyuyor mu? (kategoriler VE; kategori içi VEYA; süre+kart birleşik)
func _room_matches_filters(room: Dictionary) -> bool:
	var f_map: Array = _room_filters.get("map", [])
	if not f_map.is_empty() and not (str(room.get("map_name", "Labirent")) in f_map):
		return false
	var f_fmt: Array = _room_filters.get("format", [])
	if not f_fmt.is_empty() and not (int(room.get("team_size", NetworkManager.TEAM_SIZE_MAX)) in f_fmt):
		return false
	var f_pow: Array = _room_filters.get("power", [])
	if not f_pow.is_empty():
		var r_pm := str(room.get("power_mode", ""))
		var r_pow_key := "unlimited" if r_pm == "unlimited" \
			else ("on" if (r_pm == "normal" or (r_pm.is_empty() and bool(room.get("powers", true)))) else "off")
		if not (r_pow_key in f_pow):
			return false
	var f_pw: Array = _room_filters.get("pw", [])
	if not f_pw.is_empty() and not (("pw" if bool(room.get("has_password", false)) else "nopw") in f_pw):
		return false
	var f_time: Array = _room_filters.get("time", [])
	var f_cards: Array = _room_filters.get("cards", [])
	if not f_time.is_empty() or not f_cards.is_empty():
		var ok := false
		var wm_f := str(room.get("win_mode", "cards"))
		if wm_f == "timed" or wm_f == "deathmatch":
			var mins := int(room.get("match_minutes", 10))
			for idx in f_time:
				var r: Array = TIME_RANGES[int(idx)]
				if mins >= int(r[0]) and mins <= int(r[1]):
					ok = true
		else:
			ok = int(room.get("card_count", 1)) in f_cards
		if not ok:
			return false
	return true


## Kategori seçenekleri: [[değer, metin], …]
func _filter_options(key: String) -> Array:
	var out: Array = []
	match key:
		"map":
			for m: Dictionary in NetworkManager.MAPS:
				out.append([str(m["name"]), tr(str(m["name"]))])
		"format":
			for s in range(2, 6):
				out.append([s, NetworkManager.get_format_text(s)])
		"time":
			for i in TIME_TEXTS.size():
				out.append([i, tr(TIME_TEXTS[i])])
		"cards":
			for n in range(1, 4):
				out.append([n, tr("%d kart") % n])
		"power":
			out.append(["on", tr("NORMAL")])
			out.append(["unlimited", tr("SINIRSIZ")])
			out.append(["off", tr("KAPALI")])
		"pw":
			out.append(["pw", tr("ŞİFRELİ")])
			out.append(["nopw", tr("ŞİFRESİZ")])
	return out


## Sol sütun: her kategori başlık + yan yana açık seçenekler (açılır liste yok)
func _build_filter_column() -> Control:
	var col := VBoxContainer.new()
	col.custom_minimum_size.x = 440
	col.add_theme_constant_override("separation", 11)
	for key: String in FILTER_KEYS:
		var opts := _filter_options(key)
		var btns: Array = []
		var holder: Container
		var info := UITheme.label("", 16, UITheme.TEXT_DIM)
		if key == "map":
			var grid := GridContainer.new()
			grid.columns = 4
			grid.add_theme_constant_override("h_separation", 6)
			grid.add_theme_constant_override("v_separation", 6)
			holder = grid
			_filter_map_lbl = info
		else:
			holder = HBoxContainer.new()
			holder.add_theme_constant_override("separation", 6)
		for i in opts.size():
			var b: Button
			if key == "map":
				var t := MAP_THUMB.new()
				t.setup(String(NetworkManager.MAPS[i]["id"]), String(NetworkManager.MAPS[i]["name"]), 60, 14)
				b = t
			else:
				b = Button.new()
				b.toggle_mode = true
				b.focus_mode = Control.FOCUS_NONE
				b.custom_minimum_size.y = 42
				b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				b.add_theme_font_size_override("font_size", 16)
				_tighten_button(b, 4)
			b.pressed.connect(_on_filter_pressed.bind(key, i))
			holder.add_child(b)
			btns.append(b)
		_filter_buttons[key] = btns
		var field := _caption_field(FILTER_TITLES[key], info, holder)
		field.add_theme_constant_override("separation", 6)
		col.add_child(field)
	return col


func _on_filter_pressed(key: String, idx: int) -> void:
	var value: Variant = _filter_options(key)[idx][0]
	var sel: Array = _room_filters.get(key, [])
	if value in sel:
		sel.erase(value)
	else:
		sel.append(value)
	_room_filters[key] = sel
	_save_room_filters()
	_apply_room_filters()


## Seçili seçenekler beyaz + harita sayısı + FİLTRELERİ TEMİZLE görünürlüğü
func _update_filter_ui() -> void:
	for key: String in _filter_buttons:
		var sel: Array = _room_filters.get(key, [])
		var opts := _filter_options(key)
		for i in opts.size():
			var b: Button = _filter_buttons[key][i]
			if b is MAP_THUMB:
				(b as MAP_THUMB).set_on(opts[i][0] in sel)
			else:
				b.text = opts[i][1]
				b.set_pressed_no_signal(opts[i][0] in sel)
	if _filter_map_lbl:
		var n := (_room_filters.get("map", []) as Array).size()
		_filter_map_lbl.text = tr("Hepsi") if n == 0 else tr("%d seçili") % n
	if _filter_clear_btn:
		_filter_clear_btn.visible = _has_room_filters()


func _on_room_join_btn(room_code: String, room_name: String, room_ip: String, has_password: bool) -> void:
	var player_name := _get_player_name()
	if player_name.is_empty():
		return
	if has_password:
		_modal_room_ip = room_ip
		_modal_room_lbl.text = room_name
		_modal_pw_input.text = ""
		_modal_status.text = ""
		_modal.visible = true
		_modal_pw_input.grab_focus()
	else:
		_save_name(player_name)
		_set_status(tr("Bağlanıyor: %s ...") % room_name, "busy")
		NetworkManager.join_server(room_ip, player_name, "")


func _on_modal_join() -> void:
	var player_name := _get_player_name()
	if player_name.is_empty():
		_close_modal()
		return
	_save_name(player_name)
	_modal_status.add_theme_color_override("font_color", UITheme.ACCENT)
	_modal_status.text = "Bağlanıyor..."
	NetworkManager.join_server(_modal_room_ip, player_name, _modal_pw_input.text)


func _close_modal() -> void:
	_modal.visible = false


# ─────────────────────────────────────────────
#  Hızlı katıl
# ─────────────────────────────────────────────

## Mikrofon izni: karar verilene kadar her açılışta bir kez (maçtan menüye dönüşte değil). İzin yoksa mikrofon hiç açılmaz.
func _ask_mic_permission() -> void:
	if _mic_asked or String(GAME_SETTINGS.get_value("voice_mic")) != "" or OS.get_cmdline_args().has("--sysbench"):
		return
	_mic_asked = true
	var parts := _make_blur_layer(func() -> void: pass)   # dışına tıklamak karar sayılmaz
	_mic_layer = parts[0]
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(760, 0)
	card.add_theme_stylebox_override("panel", UITheme.style(Color(UITheme.BG, 0.9), 23, UITheme.BORDER, 1, 40, 34))
	UITheme.add_brackets(card, UITheme.FRAME, 30)
	(parts[2] as Control).add_child(card)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	card.add_child(box)
	box.add_child(UITheme.label("SESLİ SOHBET", 20, UITheme.TEXT_DIM, UITheme.font_caps))
	box.add_child(UITheme.label("Mikrofonunu kullanalım mı?", 32, UITheme.TEXT, UITheme.font_bold))
	for t: String in ["C tuşuna basılı tuttuğun sürece konuşursun. Takım modunda seni yalnız takımın, herkes tek modunda herkes duyar.",
			"Sesin canlı iletilir, hiçbir yere kaydedilmez. LAN odasında mikrofon açık kalır ama C'ye basmadıkça sesin gönderilmez.",
			"Kararını AYARLAR → SES bölümünden değiştirebilirsin."]:
		var l := UITheme.label(t, 21, UITheme.TEXT_DIM)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(l)
	var btns := HBoxContainer.new()
	btns.add_theme_constant_override("separation", 17)
	btns.alignment = BoxContainer.ALIGNMENT_END
	box.add_child(btns)
	for b: Array in [["HAYIR", "GhostButton", "off"], ["İZİN VER", "PrimaryButton", "on"]]:
		_quick_button(btns, b[0], b[1], func() -> void:
			GAME_SETTINGS.save_key("voice_mic", b[2])
			_close_mic_question())
	_fade_layer(_mic_layer, parts[1], card, true)


func _close_mic_question() -> void:
	_mic_layer.queue_free()
	_mic_layer = null


func _build_quick_layer() -> void:
	# Arama sürerken dışına yanlışlıkla tıklamak iptal etmesin — VAZGEÇ ya da ESC
	var parts := _make_blur_layer(func() -> void:
		if not _quick_active:
			_close_quick_join())
	_quick_layer = parts[0]
	_quick_blur = parts[1]
	_quick_card = PanelContainer.new()
	_quick_card.custom_minimum_size = Vector2(680, 0)
	_quick_card.add_theme_stylebox_override("panel", UITheme.style(Color(UITheme.BG, 0.9), 23, UITheme.BORDER, 1, 40, 34))
	UITheme.add_brackets(_quick_card, UITheme.FRAME, 30)
	(parts[2] as Control).add_child(_quick_card)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	_quick_card.add_child(box)
	box.add_child(UITheme.label("HIZLI KATIL", 20, UITheme.TEXT_DIM, UITheme.font_caps))
	_quick_title = UITheme.label("", 32, UITheme.TEXT, UITheme.font_bold)
	box.add_child(_quick_title)
	_quick_detail = UITheme.label("", 20, UITheme.TEXT_DIM)
	_quick_detail.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED   # oda adı içerebilir
	_quick_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_quick_detail.custom_minimum_size = Vector2(0, 58)
	box.add_child(_quick_detail)

	var btns := HBoxContainer.new()
	btns.add_theme_constant_override("separation", 17)
	btns.alignment = BoxContainer.ALIGNMENT_END
	box.add_child(btns)
	_quick_cancel_btn = _quick_button(btns, "Vazgeç", "GhostButton", _close_quick_join)
	_quick_create_btn = _quick_button(btns, "ODA KUR", "GhostButton", func() -> void:
		_close_quick_join()
		_open_play_panel("create"))
	_quick_retry_btn = _quick_button(btns, "TEKRAR DENE", "PrimaryButton", _start_quick_join)


func _quick_button(parent: Control, text: String, variation: String, on_press: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.theme_type_variation = variation
	b.custom_minimum_size = Vector2(170, 56)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.pressed.connect(on_press)
	parent.add_child(b)
	return b


## Seçili ağda (STEAM / LAN) uygun oda bulup girer. Oda girişi reddeder ya da cevap vermezse sıradakini dener.
func _start_quick_join() -> void:
	if _quick_active:
		return
	var player_name := _get_player_name()
	if player_name.is_empty():
		return
	_save_name(player_name)
	_quick_run += 1
	var run := _quick_run
	var tree := get_tree()
	var steam := RoomManager.is_steam()
	_quick_active = true
	_quick_reason = ""
	_set_quick_view(true, "Oda aranıyor…", tr("Steam odalarına bakılıyor.") if steam else tr("Yerel ağdaki odalara bakılıyor."))
	if _cards_3d:
		_cards_3d.set_input_blocked(true)
	if not _quick_layer.visible:
		_fade_layer(_quick_layer, _quick_blur, _quick_card, true)
	_quick_cancel_btn.grab_focus()
	_update_listening()

	var tried: Dictionary = {}
	var search_end := Time.get_ticks_msec() + int((QUICK_SEARCH_STEAM if steam else QUICK_SEARCH_LAN) * 1000.0)
	var settle_end := 0
	while tried.size() < QUICK_MAX_TRIES:
		await tree.process_frame
		if run != _quick_run:
			return
		var now := Time.get_ticks_msec()
		var rooms := RoomManager.quick_join_candidates(tried)
		if rooms.is_empty():
			if now > search_end:
				break
			continue
		if settle_end == 0:
			settle_end = now + (0 if steam else int(QUICK_SETTLE * 1000.0))
		if now < settle_end:
			continue

		var room: Dictionary = rooms[0]
		tried[String(room["room_code"])] = true
		_set_quick_view(true, "Odaya giriliyor…", "%s, %s, %d / %d" % [room.get("room_name", ""),
			tr(str(room.get("map_name", "Labirent"))), int(room.get("player_count", 0)),
			int(room.get("max_players", NetworkManager.MAX_PLAYERS))])
		_quick_failed = false
		NetworkManager.join_server(String(room.get("ip", "")), player_name, "")
		var deadline := now + int((QUICK_TIMEOUT_STEAM if steam else QUICK_TIMEOUT_LAN) * 1000.0)
		while not _quick_failed and Time.get_ticks_msec() < deadline:
			await tree.process_frame
			if run != _quick_run:   # girildi (_on_joined_server) ya da vazgeçildi
				return
		NetworkManager.cancel_join()
		_set_quick_view(true, "Oda aranıyor…", tr("O odaya girilemedi, başka oda aranıyor."))

	# Uygun oda yok
	var detail := tr("Şu an açık oda yok. Kendi odanı kurabilirsin.")
	if not _quick_reason.is_empty():
		detail = tr(_quick_reason)
	elif not tried.is_empty():
		detail = tr("Bulunan odalar cevap vermedi.")
	elif not RoomManager.discovered_rooms.is_empty():
		detail = tr("Açık odalar dolu, oyunda, şifreli ya da farklı sürümde.")
	_quick_active = false
	_update_listening()
	_set_quick_view(false, "Uygun oda bulunamadı", detail)
	_quick_retry_btn.grab_focus()


func _set_quick_view(searching: bool, title: String, detail: String) -> void:
	_quick_title.text = title
	_quick_detail.text = detail
	_quick_cancel_btn.text = "Vazgeç" if searching else "Kapat"
	_quick_create_btn.visible = not searching
	_quick_retry_btn.visible = not searching


## Pencereyi kapatır; arama/bağlanma sürüyorsa iptal eder
func _close_quick_join() -> void:
	if not _quick_layer.visible:
		return
	_quick_run += 1
	if _quick_active:
		_quick_active = false
		NetworkManager.cancel_join()
	_fade_layer(_quick_layer, _quick_blur, _quick_card, false)
	if _cards_3d:
		_cards_3d.set_input_blocked(false)
	if _play_open:
		(_play_items["quick"]["button"] as Button).grab_focus()
	_update_listening()


# ─────────────────────────────────────────────
#  Oda kur / Kod ile katıl
# ─────────────────────────────────────────────

func _on_host_pressed() -> void:
	var player_name := _get_player_name()
	if player_name.is_empty():
		return
	var r_name := _room_name_input.text.strip_edges()
	if r_name.is_empty():
		r_name = tr("%s'nin Odası") % player_name
	_save_name(player_name)
	var map_id: String = NetworkManager.MAPS[_map_banner.selected]["id"]
	var size := _team_size
	_save_room_prefs(map_id, size)
	_set_busy(true)
	_set_status("Sunucu oluşturuluyor...", "busy")
	var ok := NetworkManager.create_server(player_name, r_name, _password_input.text, {"map": map_id, "team_size": size,
		"powers": _power_mode != "off", "power_mode": _power_mode, "weapon_mode": _weapon_mode,
		"play_mode": _play_mode, "win_mode": _win_mode, "match_minutes": _match_minutes, "card_count": _card_count})
	if not ok:
		_set_busy(false)
		_set_status("Sunucu oluşturulamadı (Steam bağlantısı ya da port meşgul)", "error")


func _on_code_text_changed(new_text: String) -> void:
	# Kodu yazarken otomatik büyük harfe çevir (IP girilirse dokunma)
	if new_text.contains("."):
		return
	var upper := new_text.to_upper()
	if upper != new_text:
		var caret := _code_input.caret_column
		_code_input.text = upper
		_code_input.caret_column = caret


func _on_join_code_pressed() -> void:
	var player_name := _get_player_name()
	if player_name.is_empty():
		return
	var code := _code_input.text.strip_edges().to_upper()
	if code.is_empty():
		_set_status("Oda kodunu gir.", "error")
		_code_input.grab_focus()
		return
	var ip := RoomManager.get_ip_for_code(code)
	if ip.to_lower() == "localhost":
		ip = "127.0.0.1"  # kod kutusu otomatik büyük harfe çevirir
	if not NetworkManager.is_valid_address(ip):
		_set_status("Geçersiz oda kodu. Steam kodu 6, yerel ağ kodu 7 haneli olmalı ya da bir IP adresi gir.", "error")
		_code_input.select_all()
		_code_input.grab_focus()
		return
	_save_name(player_name)
	_set_busy(true)
	_set_status("Bağlanıyor...", "busy")
	NetworkManager.join_server(ip, player_name, _code_pw_input.text)


# ─────────────────────────────────────────────
#  Ağ olayları
# ─────────────────────────────────────────────

## Steam arkadaş daveti ("Oyuna katıl") — şifreliyse şifre penceresi açılır
func _on_steam_invite(lobby_id: int) -> void:
	SteamManager.take_pending_invite()
	if lobby_id == 0 or _get_player_name().is_empty():
		return
	_close_quick_join()
	_set_status("Steam daveti açılıyor...", "busy")
	var info: Dictionary = await SteamManager.fetch_lobby_info(lobby_id)
	if not is_inside_tree():
		return
	var r_name := String(info.get("room_name", tr("Steam odası")))
	_on_room_join_btn(String(info.get("room_code", "")), r_name, "steam:%d" % lobby_id, bool(info.get("has_password", false)))


func _on_server_created() -> void:
	get_tree().change_scene_to_file.call_deferred("res://scenes/ui/Lobby.tscn")


func _on_joined_server() -> void:
	_quick_run += 1
	_quick_active = false
	RoomManager.stop_listening()
	get_tree().change_scene_to_file.call_deferred("res://scenes/ui/Lobby.tscn")


func _on_connection_failed() -> void:
	if _quick_active:
		_quick_failed = true   # hızlı katıl döngüsü sıradaki odaya geçer
		return
	_set_busy(false)
	_set_status("Bağlantı başarısız! Oda kapanmış ya da kod hatalı olabilir.", "error")
	if _modal.visible:
		_modal_status.add_theme_color_override("font_color", UITheme.DANGER)
		_modal_status.text = "Bağlantı başarısız!"


func _on_kicked(reason: String) -> void:
	if _quick_active:
		_quick_failed = true
		_quick_reason = reason
		return
	_set_busy(false)
	if _modal.visible:
		# Muhtemelen yanlış şifre — modal açık kalsın, tekrar denensin
		_modal_status.add_theme_color_override("font_color", UITheme.DANGER)
		_modal_status.text = reason
		_modal_pw_input.select_all()
		_modal_pw_input.grab_focus()
	_set_status(reason, "error")
