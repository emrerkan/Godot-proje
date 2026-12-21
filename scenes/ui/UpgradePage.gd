## UpgradePage.gd — PROFİL ekranı ("ana menü çizgisi", 2026-12 tasarımı). Tam ekran; pencere/üst sekme yok.
##   Solda eğik menü kartı (GENEL BAKIŞ / KARAKTER / GÜÇ / GÖREVLER / İSTATİSTİK + ANA MENÜ) ve operatör kartı,
##   ortada ProfileStage3D'deki operatör ya da güç nesnesi, sağda seçili sekmenin kartı.
## Kurallar (kullanıcı): yönlendirme düğmesi yok ("Sıradaki", "Maça gir"); Genel Bakış'ta XP toplamları yok; mutlak stat sayısı
##   yazılmaz, yüzde yazılır; kehribar yalnız XP / ödül / birincil düğme; seçim beyaz; kilitli düğüme tıklayınca ret sesi.
## Yerleşim 1920×1080 mutlak koordinatla kurulur, `_fit` çerçeveyi ekrana ORANTILI sığdırır (UI ölçeği bu ekranda etkisiz).
## Klavye: Q/E sekme · A/D operatör, güç veya grup · oklar gez · Enter eylem · F tümünü al. Gamepad: LB/RB, LT/RT, yön, A, X.
## Veri/kurallar PlayerProfile, PowerTrees, MatchStats, QuestManager'da; bu dosya sadece arayüz. Çizimler ProfileKit.gd.
## MainMenu: `open()` girişte, `close()` çıkışta, `open_quests_tab()` kısayol, `stage` = arka plan sahnesi, `exit_requested` → ana menü.

extends Control

signal exit_requested

const PROFILE := preload("res://scenes/profile/PlayerProfile.gd")
const POWER_TREES := preload("res://scenes/profile/PowerTrees.gd")
const MATCH_STATS := preload("res://scenes/profile/MatchStats.gd")
const QUESTS := preload("res://scenes/profile/QuestManager.gd")
const BACKEND := preload("res://scenes/profile/BackendClient.gd")
const QUEST_BADGES := preload("res://scenes/ui/QuestRewardBadges.gd")
const WEAPON_RENDER := preload("res://scenes/ui/WeaponRender.gd")
const ICONS := preload("res://scenes/ui/IconSet.gd")
const KIT := preload("res://scenes/ui/ProfileKit.gd")
const SFX := preload("res://scenes/audio/Sfx.gd")
const MENU_BEAM := preload("res://scenes/ui/canvas_ui_menu_beam.gdshader")

const FRAME_SIZE := Vector2(1920, 1080)
const TABS: Array[String] = ["home", "char", "power", "quests", "stats"]
const TAB_NAMES := {"home": "GENEL BAKIŞ", "char": "KARAKTER", "power": "GÜÇ", "quests": "GÖREVLER", "stats": "İSTATİSTİK"}
const TAB_ZOOM := {"home": 1.0, "char": 1.07, "power": 1.07, "quests": 1.03, "stats": 1.03}
const ROLES := {"Tank": "Ön Hat", "Visioner": "Keşif", "Runner": "Hızlı Sızma", "Sniper": "Uzun Menzil", "Medic": "Destek"}
const CHAR_COLORS := {"Tank": Color(0.92, 0.35, 0.25), "Visioner": Color(0.25, 0.58, 1.0), "Runner": Color(0.85, 0.38, 0.96),
	"Sniper": Color(0.96, 0.84, 0.18), "Medic": Color(0.25, 0.90, 0.38)}   # CharacterSelect ile aynı
const STAT_WHAT := {"health": "Toplam can", "speed": "Hareket hızı", "damage": "Mermi hasarı",
	"weapon": "Şarjör değiştirme", "stamina": "Koşu ve çömelme süresi"}
const TREE_LINE := {"bomb": "ALAN HASARI", "heal": "İYİLEŞTİRME", "sat": "KONUM İSTİHBARATI",
	"flash": "KÖRLEŞTİRME", "smoke": "GÖRÜŞ KESME", "trap": "PUSU"}

const NAV_RECT := Rect2(84, 64, 372, 640)
const OP_RECT := Rect2(84, 776, 500, 236)
const CARD_TOP := 70.0
const CARD_RIGHT := 1868.0
const CARD_H := 942.0
const CARD_W := 780.0
const CARD_W_WIDE := 924.0        # GÜÇ / GÖREVLER / İSTATİSTİK
const PAD := 42.0                 # kart içi sol/sağ boşluk
const NODE_SIZE := Vector2(182, 80)
const NODE_SIZE_BIG := Vector2(240, 96)
const NODE_GAP_MIN := 30.0

var stage: Control = null:        # ProfileStage3D (MainMenu kurar; testlerde yok)
	set(v):
		stage = v
		_sync_stage()

var player_name := ""             # MainMenu'deki ad kutusu (girişte verilir)

var _frame: Control
var _nav_buttons := {}            # sekme → Button
var _nav_beam: ColorRect
var _nav_tween: Tween
var _nav_badge: PanelContainer
var _name_lbl: Label
var _level_lbl: Label
var _xp_lbl: Label
var _level_bar: Control
var _left_lbl: Label
var _xp_shown := -1
var _xp_tween: Tween
var _card: Control
var _body: Control
var _hints: HBoxContainer

var _tab := "home"
var _character := "Tank"
var _stat := "health"
var _tree := "bomb"
var _nodes := {}                  # ağaç → seçili düğüm
var _group := "timed"             # "timed" ya da görev ağacı id
var _quest := ""                  # seçili görev: "id|reset_key"
var _w := {}                      # açık sekmenin güncellenen parçaları
var _action := {}                 # {btn, main, sub, done, done_lbl, note, note_main, note_sub}
var _numbers := {}                # sayaç animasyonu: anahtar → son gösterilen değer
var _active := false
var _trigger_down := false
var _timer := 0.0
var _day_key := ""


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(640, 360)
	_frame = Control.new()
	_frame.size = FRAME_SIZE
	_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_frame)
	resized.connect(_fit)
	_character = _main_character()
	_build()
	_fit()
	QUESTS.events().quests_changed.connect(_on_quests_changed)


func _exit_tree() -> void:
	var ev := QUESTS.events()
	if ev.quests_changed.is_connected(_on_quests_changed):
		ev.quests_changed.disconnect(_on_quests_changed)


## Dil değişince tüm metinler kodla yazıldığı için ekran yeniden kurulur
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and _card != null:
		_build.call_deferred()


func _fit() -> void:
	var k := minf(size.x / FRAME_SIZE.x, size.y / FRAME_SIZE.y)
	if k <= 0.0:
		return
	_frame.scale = Vector2(k, k)
	_frame.position = ((size - FRAME_SIZE * k) * 0.5).round()


# ─────────────────────────────────────────────
#  MainMenu arayüzü
# ─────────────────────────────────────────────

## PROFİL'e her girişte: en çok oynanan operatörle Genel Bakış
func open() -> void:
	_active = true
	_character = _main_character()
	_numbers.clear()
	if stage != null:
		stage.call("set_active", true)
	_update_operator_card(false)
	_update_badge()
	_show_tab("home")


func close() -> void:
	_active = false
	if stage != null:
		stage.call("set_active", false)


## Görev ödülü kısayolu: GÖREVLER sekmesi, istenirse ödülü hazır ilk grup/görev seçili
func open_quests_tab(jump_to_ready: bool = true) -> void:
	if jump_to_ready:
		for g: String in _quest_groups():
			for q: Dictionary in _quests_in(g):
				if q["status"] == "completed":
					_open_quest(g, _qkey(q))
					return
	_show_tab("quests")


## Veri değişti (sunucu eşitlemesi, ödül): seçim korunur
func refresh() -> void:
	if _card == null:
		return
	_update_operator_card(true)
	_update_badge()
	if _tab == "quests":
		_fill_quests()
	elif _tab == "home":
		_fill_daily()
	elif _tab == "stats":
		_fill_overall(false)
	_update_page(false)


func _on_quests_changed() -> void:
	refresh()


func _sync_stage() -> void:
	if stage == null:
		return
	if _tab == "power":
		stage.call("show_power", _tree)
	else:
		stage.call("show_operator", _character)
	stage.call("set_zoom", float(TAB_ZOOM[_tab]))


func _burst() -> void:
	if stage != null:
		stage.call("burst")


# ─────────────────────────────────────────────
#  Küçük yardımcılar
# ─────────────────────────────────────────────

func _is_tr() -> bool:
	return TranslationServer.get_locale().begins_with("tr")


## 12500 → "12.500" (EN: "12,500")
func _fmt(v: int) -> String:
	var s := str(absi(v))
	var out := ""
	while s.length() > 3:
		out = ("." if _is_tr() else ",") + s.right(3) + out
		s = s.left(s.length() - 3)
	return ("-" if v < 0 else "") + s + out


func _xp(v: int) -> String:
	return _fmt(v) + " XP"


func _fmt_kd(v: float) -> String:
	var s := "%.2f" % v
	return s.replace(".", ",") if _is_tr() else s


func _pct(v: int) -> String:
	return tr("%%%d") % v


func _plus_pct(v: int) -> String:
	return tr("+%%%d") % v


func _counts(c: String) -> Dictionary:
	return MATCH_STATS.get_by_character().get(c, {"matches": 0, "wins": 0, "kills": 0, "deaths": 0})


func _main_character() -> String:
	var best: String = PROFILE.CHARACTERS[0]
	var n := 0
	for c: String in PROFILE.CHARACTERS:
		var m := int(_counts(c)["matches"])
		if m > n:
			n = m
			best = c
	return best


## Metinler `tr()` ile verilir; otomatik çeviri kapalı (oyuncu adı, sayı, biçimli metin ikinci kez çevrilmesin)
func _lbl(text: String, x: float, y: float, px: int, col: Color = UITheme.TEXT, font: Font = null,
		w: float = 0.0, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT, parent: Control = null) -> Label:
	var l := UITheme.label(text, px, col, font)
	l.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.position = Vector2(x, y)
	if w > 0.0:
		l.custom_minimum_size.x = w
		l.size.x = w
		l.horizontal_alignment = align
		l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	(parent if parent != null else _body).add_child(l)
	return l


func _caps(text: String, x: float, y: float, w: float = 0.0, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT,
		parent: Control = null) -> Label:
	return _lbl(text, x, y, 17, UITheme.TEXT_DIM, UITheme.font_caps, w, align, parent)


func _line(x: float, y: float, w: float, h: float = 1.0, col: Color = Color(1, 1, 1, 0.18), parent: Control = null) -> ColorRect:
	var r := ColorRect.new()
	r.color = col
	r.position = Vector2(x, y)
	r.size = Vector2(w, h)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	(parent if parent != null else _body).add_child(r)
	return r


func _bar(x: float, y: float, w: float, h: float = 6.0, parent: Control = null) -> KIT.Bar:
	var b := KIT.Bar.new()
	b.position = Vector2(x, y)
	b.size = Vector2(w, h)
	(parent if parent != null else _body).add_child(b)
	return b


func _icon(id: String, x: float, y: float, px: float, col: Color, parent: Control) -> void:
	var ic := ICONS.make(id, px, col)
	ic.position = Vector2(x, y)
	parent.add_child(ic)


## Boş, fareye kapalı taşıyıcı
func _box(x: float, y: float) -> Control:
	var c := Control.new()
	c.position = Vector2(x, y)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_body.add_child(c)
	return c


func _clear(box: Node) -> void:
	for c in box.get_children():
		box.remove_child(c)
		c.queue_free()


## Boş stilli tıklanabilir alan. Gezinme kendi seçim durumumuzla (Q/E, A/D, ok) → Godot odağı kullanılmaz.
func _hit(rect: Rect2, on_press: Callable, parent: Control = null, btn: Button = null) -> Button:
	var b := btn if btn != null else Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	for s: String in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		b.add_theme_stylebox_override(s, StyleBoxEmpty.new())
	b.position = rect.position
	b.size = rect.size
	b.pressed.connect(on_press)
	(parent if parent != null else _body).add_child(b)
	return b


## Seçilebilir satır görünümü: seçili = beyaz çerçeve + açık zemin; `edge` seçili değilken kenar
func _row_style(b: Button, on: bool, edge: Color = Color.TRANSPARENT) -> void:
	var st := UITheme.style(Color(1, 1, 1, 0.12 if on else (0.025 if edge.a > 0.0 else 0.0)), UITheme.RADIUS,
		Color.WHITE if on else edge, 1)
	var hv := st if on else UITheme.style(Color(1, 1, 1, 0.07), UITheme.RADIUS, edge, 1)
	b.add_theme_stylebox_override("normal", st)
	for s: String in ["hover", "pressed", "hover_pressed"]:
		b.add_theme_stylebox_override(s, hv)


## Yatay seçici şerit (operatör / güç / görev grubu). items: [id, metin, ikon ("" = yok), rozet sayısı]
func _strip(items: Array, y: float, w: float, on_pick: Callable, parent: Control = null) -> Dictionary:
	var out := {}
	_line(PAD, y + 46, w, 1, Color(1, 1, 1, 0.18), parent)
	# Eşit genişlik; en uzun ad sığmıyorsa (EN güç adları) genişlik içeriğe göre dağıtılır
	var gap := 4.0
	var need: Array = items.map(func(it: Array) -> float:
		return UITheme.font_caps.get_string_size(String(it[1]), HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x \
			+ (29.0 if String(it[2]) != "" else 0.0) + (48.0 if int(it[3]) > 0 else 0.0) + 8.0)
	var free := w - gap * (items.size() - 1)
	var even := free / items.size()
	var extra: float = (free - need.reduce(func(a: float, b: float) -> float: return a + b, 0.0)) / items.size()
	var x := PAD
	for i in items.size():
		var it: Array = items[i]
		var bw: float = even if need.max() <= even else float(need[i]) + extra
		var b := _hit(Rect2(x, y, bw, 46), on_pick.bind(String(it[0])), parent)
		x += bw + gap
		var row := HBoxContainer.new()
		row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_theme_constant_override("separation", 9)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(row)
		var ic: Control = null
		if String(it[2]) != "":
			ic = ICONS.make(String(it[2]), 20, KIT.IDLE_TEXT)
			row.add_child(ic)
		var l := _lbl(String(it[1]), 0, 0, 17, KIT.IDLE_TEXT, UITheme.font_caps, 0, HORIZONTAL_ALIGNMENT_LEFT, row)
		l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(QUEST_BADGES.make_amber_badge(int(it[3])))
		out[String(it[0])] = {"btn": b, "lbl": l, "icon": ic, "under": _line(0, 44, bw, 2, Color.WHITE, b)}
	return out


func _select_strip(strip: Dictionary, id: String) -> void:
	for k: String in strip:
		var s: Dictionary = strip[k]
		var on := k == id
		var col: Color = Color.WHITE if on else KIT.IDLE_TEXT
		(s["lbl"] as Label).add_theme_color_override("font_color", col)
		if s["icon"] != null:
			(s["icon"] as Control).set("color", col)
		(s["under"] as Control).visible = on
		(s["btn"] as Button).add_theme_stylebox_override("normal", UITheme.style(Color(1, 1, 1, 0.07 if on else 0.0), 0))
		(s["btn"] as Button).add_theme_stylebox_override("hover", UITheme.style(Color(1, 1, 1, 0.07 if on else 0.04), 0))


func _char_items() -> Array:
	return PROFILE.CHARACTERS.map(func(c: String) -> Array: return [c, c.to_upper(), "", 0])


## Sayı eski değerden yeniye sayarak gider
func _count_to(l: Label, key: String, to: float, show_fn: Callable) -> void:
	var from: float = _numbers.get(key, to)
	_numbers[key] = to
	_stop_count(l)
	if is_equal_approx(from, to) or not is_inside_tree():
		l.text = show_fn.call(to)
		return
	l.text = show_fn.call(from)
	var tw := l.create_tween()
	l.set_meta("tw", tw)
	tw.tween_method(func(v: float) -> void: l.text = show_fn.call(v), from, to, 0.4) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _stop_count(l: Label) -> void:
	if l.has_meta("tw"):
		(l.get_meta("tw") as Tween).kill()


## Ret: ses + kısa sallanma
func _deny(c: Control) -> void:
	SFX.play_ui(get_tree(), "unlock_reset", -8.0, 1.0)
	if c == null:
		return
	if not c.has_meta("home_x"):
		c.set_meta("home_x", c.position.x)
	var x: float = c.get_meta("home_x")
	var tw := c.create_tween()
	for d: float in [-6.0, 5.0, -3.0, 0.0]:
		tw.tween_property(c, "position:x", x + d, 0.05)


# ─────────────────────────────────────────────
#  Kurulum: menü kartı, operatör kartı, sağ kart
# ─────────────────────────────────────────────

func _build() -> void:
	_clear(_frame)
	_numbers.clear()
	_xp_shown = -1
	_build_nav()
	_build_operator_card()
	_card = KIT.Plate.new()
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame.add_child(_card)
	_body = Control.new()
	_body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.add_child(_body)
	_hints = HBoxContainer.new()
	_hints.add_theme_constant_override("separation", 26)
	_hints.alignment = BoxContainer.ALIGNMENT_CENTER
	_hints.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hints.position = Vector2(0, 1044)
	_hints.size = Vector2(FRAME_SIZE.x, 28)
	_frame.add_child(_hints)
	_show_tab(_tab)


## Menü kartının eğikliği (ana menüdeki 3D kartla aynı duruş): -6° yatık + 10° yana dönük, 1300 px perspektif
static func _tilt(p: Vector2) -> Vector2:
	var c := NAV_RECT.size * 0.5
	var r := (p - c).rotated(deg_to_rad(-6.0))
	var a := deg_to_rad(10.0)
	return c + Vector2(r.x * cos(a), r.y) * (1300.0 / (1300.0 + r.x * sin(a)))


func _build_nav() -> void:
	var plate := KIT.Plate.new()
	plate.cuts = Vector4(8, 74, 8, 44)
	plate.edge = KIT.GOLD
	plate.tick_at = Vector2(44, 40)
	plate.project = _tilt
	plate.position = NAV_RECT.position
	plate.size = NAV_RECT.size
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame.add_child(plate)

	_nav_beam = ColorRect.new()
	_nav_beam.size = Vector2(380, 104)
	_nav_beam.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var m := ShaderMaterial.new()
	m.shader = MENU_BEAM
	m.set_shader_parameter("spot_center", Vector2(0.42, 0.5))
	m.set_shader_parameter("spot_radius", Vector2(0.5, 0.5))
	m.set_shader_parameter("light_alpha", 0.42)
	m.set_shader_parameter("intensity", 1.0)
	_nav_beam.material = m
	_frame.add_child(_nav_beam)

	_nav_buttons.clear()
	for i in TABS.size():
		_nav_buttons[TABS[i]] = _nav_item(tr(TAB_NAMES[TABS[i]]), 86.0 + i * 80.0, 36, _on_nav.bind(TABS[i]))
	_nav_item(tr("ANA MENÜ"), 552.0, 24, func() -> void: exit_requested.emit())

	var q: Button = _nav_buttons["quests"]
	_nav_badge = QUEST_BADGES.make_amber_badge(0)
	q.add_child(_nav_badge)
	_nav_badge.position = Vector2(UITheme.font_bold.get_string_size(q.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 36).x + 14.0, 14.0)
	_update_badge()


func _nav_item(text: String, y: float, px: int, on_press: Callable) -> Button:
	var at := Vector2(44, y)
	var b := _hit(Rect2(NAV_RECT.position + _tilt(at), Vector2(296, 72 if px > 30 else 52)), on_press, _frame)
	b.rotation = (_tilt(at + Vector2(200, 0)) - _tilt(at)).angle()
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.text = text
	b.add_theme_font_override("font", UITheme.font_bold)
	b.add_theme_font_size_override("font_size", px)
	b.add_theme_color_override("font_color", KIT.IDLE_TEXT)
	b.add_theme_color_override("font_hover_color", Color(0.90, 0.93, 0.96))
	b.add_theme_color_override("font_pressed_color", Color.WHITE)
	return b


func _on_nav(tab: String) -> void:
	if tab != _tab:
		_show_tab(tab)


func _build_operator_card() -> void:
	var p := Panel.new()
	p.position = OP_RECT.position
	p.size = OP_RECT.size
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_theme_stylebox_override("panel", UITheme.style(UITheme.SURFACE, 12, UITheme.BORDER, 1))
	UITheme.add_brackets(p, UITheme.FRAME, 17)
	_frame.add_child(p)
	_caps(tr("OPERATÖR ADI"), 27, 25, 0, HORIZONTAL_ALIGNMENT_LEFT, p)
	_name_lbl = _lbl("", 27, 52, 30, UITheme.TEXT, UITheme.font_bold, 446, HORIZONTAL_ALIGNMENT_LEFT, p)
	_level_lbl = _caps("", 27, 115, 0, HORIZONTAL_ALIGNMENT_LEFT, p)
	_xp_lbl = _lbl("", 223, 106, 25, UITheme.ACCENT, UITheme.font_mono, 250, HORIZONTAL_ALIGNMENT_RIGHT, p)
	_level_bar = _bar(27, 155, 446, 6, p)
	_left_lbl = _lbl("", 27, 170, 17, UITheme.TEXT_DIM, null, 446, HORIZONTAL_ALIGNMENT_LEFT, p)
	_update_operator_card(false)


func _update_operator_card(animate: bool) -> void:
	_name_lbl.text = player_name if not player_name.is_empty() else tr("Operatör")
	var total: int = PROFILE.get_total_xp()
	var lv: int = PROFILE.profile_level()
	var base: int = PROFILE.xp_for_level(lv)
	var need: int = PROFILE.xp_for_level(lv + 1)
	_level_lbl.text = tr("PROFİL SEVİYESİ %d") % lv
	_level_bar.call("go", clampf(float(total - base) / maxf(need - base, 1.0), 0.0, 1.0), animate)
	_left_lbl.text = tr("Sonraki seviyeye %s") % _xp(maxi(need - total, 0))
	var xp: int = PROFILE.get_xp()
	if _xp_tween != null and _xp_tween.is_valid():
		_xp_tween.kill()
	if animate and _xp_shown >= 0 and _xp_shown != xp:
		_xp_tween = create_tween()
		_xp_tween.tween_method(_show_xp, float(_xp_shown), float(xp), 0.45)
	else:
		_show_xp(float(xp))


func _show_xp(v: float) -> void:
	_xp_shown = roundi(v)
	_xp_lbl.text = "◆ " + _xp(_xp_shown)


func _update_badge() -> void:
	QUEST_BADGES.update_amber_badge(_nav_badge, QUESTS.get_unclaimed_count())


func _show_tab(tab: String) -> void:
	_tab = tab
	for t: String in _nav_buttons:
		(_nav_buttons[t] as Button).add_theme_color_override("font_color", Color.WHITE if t == tab else KIT.IDLE_TEXT)
	# Fener lekesi seçili maddeye kayar
	var nb: Button = _nav_buttons[tab]
	var to := nb.position + Vector2(-44, -16).rotated(nb.rotation)
	if _nav_tween != null and _nav_tween.is_valid():
		_nav_tween.kill()
	_nav_beam.rotation = nb.rotation
	if _nav_beam.position == Vector2.ZERO:
		_nav_beam.position = to
	else:
		_nav_tween = create_tween()
		_nav_tween.tween_property(_nav_beam, "position", to, 0.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

	var w := CARD_W if tab in ["home", "char"] else CARD_W_WIDE
	_card.position = Vector2(CARD_RIGHT - w, CARD_TOP)
	_card.size = Vector2(w, CARD_H)
	_card.queue_redraw()
	_clear(_body)
	_w = {}
	_action = {}
	match tab:
		"home": _build_home()
		"char": _build_char()
		"power": _build_power()
		"quests": _build_quests()
		"stats": _build_stats()
	_update_page(true)
	_build_hints()
	_sync_stage()
	_body.modulate.a = 0.0
	_body.position.x = 16.0
	var tw := create_tween().set_parallel(true)
	tw.tween_property(_body, "modulate:a", 1.0, 0.18)
	tw.tween_property(_body, "position:x", 0.0, 0.24).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _update_page(entering: bool) -> void:
	match _tab:
		"home": _update_home()
		"char": _update_char(entering)
		"power": _update_power()
		"quests": _update_quests()
		"stats": _update_stats(entering)


## Kart başlığı: renk çizgisi (operatörde), büyük ad, küçük alt satır
func _header(with_tint: bool) -> void:
	var x := PAD + (24.0 if with_tint else 0.0)
	if with_tint:
		_w["tint"] = _line(PAD, 86, 5, 72, Color.WHITE)
	_w["title"] = _lbl("", x, 74, 52, UITheme.TEXT, UITheme.font_bold)
	_w["sub"] = _caps("", x, 138)


func _set_operator_header(sub: String) -> void:
	(_w["tint"] as ColorRect).color = CHAR_COLORS[_character]
	(_w["title"] as Label).text = _character.to_upper()
	(_w["sub"] as Label).text = sub
	if _w.get("weapon_of", "") == _character:
		return
	_w["weapon_of"] = _character
	if _w.has("weapon"):
		(_w["weapon"] as Node).queue_free()
	var r: Control = WEAPON_RENDER.make_rect(_character, Vector2(230, 92))
	r.position = Vector2(508, 76)
	r.size = Vector2(230, 92)
	_body.add_child(r)
	_w["weapon"] = r


# ─────────────────────────────────────────────
#  Sağ alttaki tek eylem (YÜKSELT / AÇ / ÖDÜLÜ AL) ve bitmiş/bekleyen halleri
# ─────────────────────────────────────────────

func _build_action(x: float, y: float, on_press: Callable) -> void:
	var btn := Button.new()
	btn.theme_type_variation = "PrimaryButton"
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.position = Vector2(x, y)
	btn.size = Vector2(300, 74)
	btn.pressed.connect(on_press)
	_body.add_child(btn)
	var lines := _two_lines(btn)
	# Tamamlandı: yeşil tik + yazı. Bekleme: düğme değil, iki satır bilgi.
	var done := HBoxContainer.new()
	done.position = Vector2(x, y)
	done.size = Vector2(300, 74)
	done.alignment = BoxContainer.ALIGNMENT_END
	done.add_theme_constant_override("separation", 12)
	done.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_body.add_child(done)
	done.add_child(ICONS.make("check", 26, UITheme.SUCCESS))
	var done_lbl := _lbl("", 0, 0, 22, UITheme.SUCCESS, UITheme.font_bold, 0, HORIZONTAL_ALIGNMENT_LEFT, done)
	done_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var note := _box(x, y)
	note.size = Vector2(300, 74)
	var nl := _two_lines(note)
	_action = {"btn": btn, "main": lines[0], "sub": lines[1], "done": done, "done_lbl": done_lbl,
		"note": note, "note_main": nl[0], "note_sub": nl[1]}


func _two_lines(parent: Control) -> Array:
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 1)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(box)
	var a := _lbl("", 0, 0, 23, UITheme.TEXT, UITheme.font_bold, 0, HORIZONTAL_ALIGNMENT_LEFT, box)
	var b := _lbl("", 0, 0, 18, UITheme.ACCENT, UITheme.font_mono, 0, HORIZONTAL_ALIGNMENT_LEFT, box)
	a.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return [a, b]


## kind: "go" (yapılabilir), "soft" (sönük; basınca ret sesi), "done", "note"
func _set_action(kind: String, main: String, sub: String = "") -> void:
	var btn: Button = _action["btn"]
	btn.visible = kind in ["go", "soft"]
	(_action["done"] as Control).visible = kind == "done"
	(_action["note"] as Control).visible = kind == "note"
	var changed: bool = _action.get("kind", "") != kind
	_action["kind"] = kind
	if changed:
		_build_hints()
	if kind == "done":
		(_action["done_lbl"] as Label).text = main
		return
	var pre := "note_" if kind == "note" else ""
	var a: Label = _action[pre + "main"]
	var b: Label = _action[pre + "sub"]
	a.text = main
	b.text = sub
	b.visible = not sub.is_empty()
	var soft := kind != "go"
	a.add_theme_color_override("font_color", UITheme.TEXT_DIM if soft else UITheme.TEXT)
	b.add_theme_color_override("font_color", UITheme.TEXT_DIM if soft else UITheme.ACCENT)
	if kind == "note":
		return
	b.add_theme_font_size_override("font_size", 15 if soft else 18)
	btn.set_meta("glow_off", soft)
	for s: String in ["normal", "hover", "pressed", "hover_pressed"]:
		if soft:
			btn.add_theme_stylebox_override(s, UITheme.style(Color(1, 1, 1, 0.05), UITheme.RADIUS, UITheme.BORDER, 1))
		else:
			btn.remove_theme_stylebox_override(s)


func _set_price_action(main: String, cost: int) -> void:
	var xp: int = PROFILE.get_xp()
	if xp >= cost:
		_set_action("go", main, _xp(cost))
	else:
		_set_action("soft", tr("XP YETERSİZ"), tr("Fiyat %s, %s eksik") % [_xp(cost), _fmt(cost - xp)])


# ─────────────────────────────────────────────
#  GENEL BAKIŞ
# ─────────────────────────────────────────────

func _build_home() -> void:
	_header(true)
	_w["strip"] = _strip(_char_items(), 186, CARD_W - PAD * 2.0, _pick_character)
	_caps(tr("ÖLDÜRME / ÖLÜM"), PAD, 266)
	_w["kd"] = _lbl("", PAD - 3, 280, 104, UITheme.TEXT, UITheme.font_bold)
	_w["nums"] = []
	for d: Array in [["matches", "MAÇ", 408.0], ["rate", "KAZANMA", 530.0]]:
		var c := _caps(tr(d[1]), float(d[2]), 318)
		_w[d[0]] = _lbl("", float(d[2]), 342, 40, UITheme.TEXT, UITheme.font_mono)
		_w["nums"].append_array([c, _w[d[0]]])

	_caps(tr("SON MAÇLAR"), PAD, 446)
	_build_recent(Rect2(PAD, 486, 330, 326))
	_w["letters"] = _lbl("", PAD, 822, 16, UITheme.TEXT_DIM)
	_w["legend"] = _legend(PAD, 850)

	_caps(tr("GÜNLÜK GÖREVLER"), 408, 446)
	_lbl(tr("Botlu maç sayılmaz"), 408, 470, 16, UITheme.TEXT_DIM)
	_w["daily"] = _box(408, 518)
	_fill_daily()


func _build_recent(r: Rect2) -> void:
	var chart := KIT.Recent.new()
	chart.position = r.position
	chart.size = r.size
	_body.add_child(chart)
	_w["chart"] = chart
	_w["empty"] = _lbl("", r.position.x, r.get_center().y - 12.0, 19, UITheme.TEXT_DIM, null, r.size.x, HORIZONTAL_ALIGNMENT_CENTER)


## Öldürme/ölüm renk açıklaması
func _legend(x: float, y: float) -> Control:
	var h := HBoxContainer.new()
	h.position = Vector2(x, y)
	h.add_theme_constant_override("separation", 8)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_body.add_child(h)
	for d: Array in [[KIT.KILL_COLOR, "Öldürme"], [KIT.DEATH_COLOR, "Ölüm"]]:
		var sw := ColorRect.new()
		sw.color = d[0]
		sw.custom_minimum_size = Vector2(14, 10)
		sw.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		sw.mouse_filter = Control.MOUSE_FILTER_IGNORE
		h.add_child(sw)
		_lbl(tr(d[1]) + "  ", 0, 0, 16, UITheme.TEXT_DIM, null, 0, HORIZONTAL_ALIGNMENT_LEFT, h)
	return h


func _pick_character(c: String) -> void:
	if c == _character:
		return
	_character = c
	_update_page(false)
	_sync_stage()


func _update_home() -> void:
	_select_strip(_w["strip"], _character)
	var r := _counts(_character)
	var n := int(r["matches"])
	if n == 0:
		_set_operator_header(tr("HENÜZ OYNANMADI"))
	elif _main_character() == _character:
		_set_operator_header(tr("EN ÇOK OYNADIĞIN OPERATÖR"))
	else:
		_set_operator_header(UITheme.upper_tr(tr(String(ROLES[_character]))))
	_update_kd(r)
	for l: Label in _w["nums"]:
		l.visible = n > 0
	(_w["matches"] as Label).text = str(n)
	(_w["rate"] as Label).text = _pct(MATCH_STATS.win_rate(int(r["wins"]), n))
	var recent: Array = MATCH_STATS.get_recent(MATCH_STATS.RECENT_MAX).filter(
		func(m: Dictionary) -> bool: return m["character"] == _character)
	_show_recent(recent.slice(0, 8), true)
	(_w["legend"] as Control).visible = not recent.is_empty()
	(_w["empty"] as Label).text = "" if not recent.is_empty() else tr("%s ile henüz maç yok") % _character


func _update_kd(r: Dictionary) -> void:
	var l: Label = _w["kd"]
	var px := 120 if _tab == "stats" else 104
	l.add_theme_font_size_override("font_size", px if int(r["matches"]) > 0 else 52)
	if int(r["matches"]) > 0:
		l.add_theme_color_override("font_color", UITheme.TEXT)
		_count_to(l, "kd", MATCH_STATS.kd(int(r["kills"]), int(r["deaths"])), _fmt_kd)
	else:
		_numbers.erase("kd")
		_stop_count(l)
		l.add_theme_color_override("font_color", Color(KIT.IDLE_TEXT, 0.5))
		l.text = "—"


## En yeni maç sağda. Sonuç yalnız renkle değil harfle de ayrılır; açıklama sadece görünen sonuçları yazar.
func _show_recent(list: Array, animate: bool) -> void:
	var words := {"win": tr("G galibiyet"), "loss": tr("Y yenilgi"), "draw": tr("B beraberlik"), "abandoned": tr("A ayrıldın")}
	var rows := []
	var used := {}
	for m: Dictionary in list:
		var w := String(words[m["result"]])
		used[m["result"]] = true
		rows.push_front({"kills": m["kills"], "deaths": m["deaths"], "result": m["result"], "letter": w.left(1),
			"tip": tr("%s: %d öldürme, %d ölüm · %s") % [m["character"], m["kills"], m["deaths"], w.substr(2)]})
	_w["chart"].show_matches(rows, animate)
	var keys := PackedStringArray()
	for k: String in words:
		if used.has(k):
			keys.append(words[k])
	(_w["letters"] as Label).text = " · ".join(keys)


func _fill_daily() -> void:
	var box: Control = _w["daily"]
	_clear(box)
	var y := 0.0
	for q: Dictionary in QUESTS.get_standalone_quests("daily"):
		if bool(q["expired_claimable"]) or y > 290.0:
			continue
		var b := _hit(Rect2(-10, y - 8, 350, 62), _open_quest.bind("timed", _qkey(q)), box)
		b.add_theme_stylebox_override("hover", UITheme.style(Color(1, 1, 1, 0.07), UITheme.RADIUS))
		var st := String(q["status"])
		var right := "+" + _xp(int(q["xp_reward"]))
		if st == "completed":
			right = tr("HAZIR")
		elif st == "claimed":
			right = tr("ÖDÜL ALINDI")
		var rw := UITheme.font_mono.get_string_size(right, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x + 2.0
		_lbl(_short_desc(q), 10, 7, 17, UITheme.TEXT, null, 320.0 - rw, HORIZONTAL_ALIGNMENT_LEFT, b)
		_lbl(right, 340.0 - rw, 7, 16, UITheme.ACCENT if st == "completed" else UITheme.TEXT_DIM, UITheme.font_mono, rw, HORIZONTAL_ALIGNMENT_RIGHT, b)
		_bar(10, 38, 330, 4, b).go(_ratio(q), false)
		y += 72.0


## "PvP maçlarda 3 bıçak öldürmesi yap" → "3 bıçak öldürmesi yap" (kural başlıkta zaten yazıyor)
func _short_desc(q: Dictionary) -> String:
	var s := String(q["desc"]).replace("PvP maçlarda ", "").replace(" in PvP matches", "")
	return s.left(1).to_upper() + s.substr(1)


# ─────────────────────────────────────────────
#  KARAKTER
# ─────────────────────────────────────────────

func _build_char() -> void:
	_header(true)
	_w["level"] = _lbl("", 0, 137, 18, UITheme.ACCENT, UITheme.font_mono)
	_w["strip"] = _strip(_char_items(), 186, CARD_W - PAD * 2.0, _pick_character)
	var rows := {}
	for i in PROFILE.STATS.size():
		var s: String = PROFILE.STATS[i]
		var b := _hit(Rect2(PAD, 251 + i * 101.0, CARD_W - PAD * 2.0, 96), _pick_stat.bind(s))
		_icon(s, 21, 30, 36, Color(0.87, 0.90, 0.93), b)
		_lbl(tr(PROFILE.STAT_INFO[s]["name"]), 85, 12, 21, UITheme.TEXT, UITheme.font_bold, 0, HORIZONTAL_ALIGNMENT_LEFT, b)
		var v := _lbl("", 495, 8, 27, UITheme.TEXT, UITheme.font_mono, 180, HORIZONTAL_ALIGNMENT_RIGHT, b)
		var bar := _bar(85, 50, 590, 6, b)
		_lbl(tr(STAT_WHAT[s]), 85, 62, 17, UITheme.TEXT_DIM, null, 0, HORIZONTAL_ALIGNMENT_LEFT, b)
		rows[s] = {"btn": b, "val": v, "bar": bar}
	_w["rows"] = rows
	_line(PAD, 800, CARD_W - PAD * 2.0)
	_w["next_name"] = _caps("", PAD, 826)
	var h := HBoxContainer.new()
	h.position = Vector2(PAD, 846)
	h.add_theme_constant_override("separation", 14)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_body.add_child(h)
	_w["now"] = _lbl("", 0, 0, 38, UITheme.TEXT, UITheme.font_bold, 0, HORIZONTAL_ALIGNMENT_LEFT, h)
	_w["arrow"] = _lbl("→", 0, 0, 28, KIT.IDLE_TEXT, null, 0, HORIZONTAL_ALIGNMENT_LEFT, h)
	(_w["arrow"] as Label).size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_w["then"] = _lbl("", 0, 0, 38, UITheme.TEXT, UITheme.font_bold, 0, HORIZONTAL_ALIGNMENT_LEFT, h)
	_build_action(438, 826, _buy_stat)


func _pick_stat(s: String) -> void:
	_stat = s
	_update_page(false)


func _update_char(entering: bool) -> void:
	_select_strip(_w["strip"], _character)
	_set_operator_header(UITheme.upper_tr(tr(String(ROLES[_character]))))
	var sub: Label = _w["sub"]
	var lv_lbl: Label = _w["level"]
	lv_lbl.text = tr("SV %d") % PROFILE.upgrade_count(_character)
	lv_lbl.position.x = sub.position.x + sub.get_combined_minimum_size().x + 18.0
	var levels: Dictionary = PROFILE.get_levels(_character)
	for s: String in PROFILE.STATS:
		var r: Dictionary = _w["rows"][s]
		var lv := int(levels[s])
		var on := s == _stat
		_row_style(r["btn"], on)
		var val: Label = r["val"]
		_count_to(val, "stat.%s.%s" % [_character, s], PROFILE.stat_percent(s, lv),
			func(v: float) -> String: return _plus_pct(roundi(v)))
		val.add_theme_color_override("font_color", UITheme.TEXT if lv > 0 else KIT.IDLE_TEXT)
		var bar: KIT.Bar = r["bar"]
		bar.fill = Color.WHITE if on else Color(0.69, 0.73, 0.78)
		bar.next = float(lv + 1) / PROFILE.MAX_LEVEL if on and lv < PROFILE.MAX_LEVEL else 0.0
		bar.go(float(lv) / PROFILE.MAX_LEVEL, true, 0.0 if entering else -1.0)
	var sel := int(levels[_stat])
	var maxed: bool = sel >= PROFILE.MAX_LEVEL
	(_w["next_name"] as Label).text = tr(PROFILE.STAT_INFO[_stat]["name"])
	(_w["now"] as Label).text = _plus_pct(PROFILE.stat_percent(_stat, sel))
	(_w["arrow"] as Label).visible = not maxed
	(_w["then"] as Label).visible = not maxed
	if maxed:
		_set_action("done", tr("MAKS"))
	else:
		(_w["then"] as Label).text = _plus_pct(PROFILE.stat_percent(_stat, sel + 1))
		_set_price_action(tr("YÜKSELT"), PROFILE.next_cost(_character))


func _buy_stat() -> void:
	if int(PROFILE.get_levels(_character)[_stat]) >= PROFILE.MAX_LEVEL:
		return
	if not PROFILE.buy(_character, _stat):
		_deny(_action["btn"])
		return
	SFX.play_ui(get_tree(), "upgrade_buy", -8.0)   # kullanıcı: yükseltmede ateş sesi
	_burst()
	_update_operator_card(true)
	_update_page(false)


# ─────────────────────────────────────────────
#  Ağaç tuvali (güç ağaçları ve görev zincirleri ortak)
# ─────────────────────────────────────────────

## items: [{id, name, icon, col, row, req: [id], mode, state}] → id → NodeButton. Tek satırlı ağaçta düğümler büyür.
func _build_canvas(box: Control, items: Array, area: Vector2, on_pick: Callable) -> Dictionary:
	_clear(box)
	var cols := 1
	var rows := {}
	for it: Dictionary in items:
		cols = maxi(cols, int(it["col"]) + 1)
		rows[int(it["row"])] = true
	var flat := rows.size() == 1
	var ns := NODE_SIZE_BIG if flat else NODE_SIZE
	ns.x = minf(ns.x, (area.x - NODE_GAP_MIN * (cols - 1)) / cols)
	var step := Vector2((area.x - ns.x) / maxf(cols - 1, 1.0), (area.y - ns.y) * 0.5)
	var pos := {}
	for it: Dictionary in items:
		pos[it["id"]] = Vector2(float(it["col"]) * step.x, (1.0 if flat else float(it["row"])) * step.y).round()
	var links := KIT.Links.new()
	links.size = area
	links.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(links)
	var out := {}
	for it: Dictionary in items:
		var id := String(it["id"])
		var st := String(it["state"])
		for r: String in it["req"]:
			if pos.has(r):
				links.lines.append([pos[r] + Vector2(ns.x, ns.y * 0.5), pos[id] + Vector2(0, ns.y * 0.5), st])
		var b: KIT.NodeButton = _hit(Rect2(pos[id], ns), on_pick.bind(id), box, KIT.NodeButton.new())
		b.state = st
		b.set_meta("cell", Vector2(float(it["col"]), float(it["row"])))
		var h := HBoxContainer.new()
		h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 10)
		h.alignment = BoxContainer.ALIGNMENT_CENTER
		h.add_theme_constant_override("separation", 9)
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(h)
		var ic := "check" if st == "owned" else ("lock" if st == "locked" else String(it.get("icon", "")))
		if ic != "":
			h.add_child(ICONS.make(ic, 19, KIT.IDLE_TEXT if st == "locked" else KIT.STATE_COLORS[st]))
		var l := _lbl(String(it["name"]), 0, 0, 18, KIT.IDLE_TEXT if st == "locked" else UITheme.TEXT, UITheme.font_bold,
			0, HORIZONTAL_ALIGNMENT_LEFT, h)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		# Uzun ad iki satıra iner (düğümden taşmasın)
		if UITheme.font_bold.get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x > ns.x - 50.0:
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			l.add_theme_font_size_override("font_size", 16)
		out[id] = b
	# Birden çok ön koşul: bağların birleştiği yerde VE / VEYA
	for it: Dictionary in items:
		if (it["req"] as Array).size() < 2:
			continue
		var tag := PanelContainer.new()
		tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tag.add_theme_stylebox_override("panel", UITheme.style(Color(0.05, 0.06, 0.07, 0.96), 4, Color(1, 1, 1, 0.34), 1, 6, 1))
		box.add_child(tag)
		_lbl(tr("VEYA") if it["mode"] == "any" else tr("VE"), 0, 0, 13, UITheme.TEXT_DIM, UITheme.font_bold, 0, HORIZONTAL_ALIGNMENT_LEFT, tag)
		tag.position = (pos[it["id"]] + Vector2((ns.x - step.x) * 0.5, ns.y * 0.5) - tag.get_combined_minimum_size() * 0.5).round()
	return out


## Kilitliye tıklama: ret sesi, sallanma; ön koşulları kısa süre parlar
func _refuse_node(nodes: Dictionary, id: String, reqs: Array) -> void:
	_deny(nodes.get(id))
	for r: String in reqs:
		if nodes.has(r):
			_flash(nodes[r])


func _flash(c: Control) -> void:
	c.modulate = Color(1.7, 1.7, 1.7)
	c.create_tween().tween_property(c, "modulate", Color.WHITE, 0.8)


## Ok tuşu: o yöndeki en yakın düğüm ("" = yok)
func _near(nodes: Dictionary, from: String, dir: Vector2) -> String:
	if not nodes.has(from):
		return ""
	var at: Vector2 = (nodes[from] as Control).get_meta("cell")
	var best := ""
	var best_d := INF
	for id: String in nodes:
		var d: Vector2 = (nodes[id] as Control).get_meta("cell") - at
		var along := d.dot(dir)
		if along <= 0.0:
			continue
		var score := along + absf(d.dot(Vector2(dir.y, dir.x))) * 1.2
		if score < best_d:
			best_d = score
			best = id
	return best


func _build_detail(on_press: Callable) -> void:
	_line(PAD, 690, CARD_W_WIDE - PAD * 2.0)
	_w["d_name"] = _lbl("", PAD, 728, 34, UITheme.TEXT, UITheme.font_bold, 510)
	var d := _lbl("", PAD, 778, 19, UITheme.TEXT_DIM, null, 510)
	d.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_w["d_desc"] = d
	_build_action(582, 768, on_press)


# ─────────────────────────────────────────────
#  GÜÇ
# ─────────────────────────────────────────────

func _build_power() -> void:
	_header(false)
	var items := []
	for t: String in POWER_TREES.TREE_ORDER:
		items.append([t, tr(POWER_TREES.TREES[t]["short"]), t, 0])
	_w["strip"] = _strip(items, 186, CARD_W_WIDE - PAD * 2.0, _pick_tree)
	_w["canvas"] = _box(PAD, 292)
	_build_detail(_buy_node)
	_w["effect"] = _lbl("", PAD, 846, 22, UITheme.TEXT, UITheme.font_bold, 840)


func _pick_tree(t: String) -> void:
	if t == _tree:
		return
	_tree = t
	_update_page(false)
	_sync_stage()


func _node_state(n: Dictionary) -> String:
	if PROFILE.has_power(_tree, n["id"]):
		return "owned"
	return "open" if n["req"] == "" or PROFILE.has_power(_tree, n["req"]) else "locked"


## Önceki seçim geçerliyse korunur; yoksa ilk açılabilir, o da yoksa son düğüm
func _selected_node() -> String:
	if not _nodes.has(_tree):
		var nodes: Array = POWER_TREES.TREES[_tree]["nodes"]
		_nodes[_tree] = nodes[-1]["id"]
		for n: Dictionary in nodes:
			if _node_state(n) == "open":
				_nodes[_tree] = n["id"]
				break
	return _nodes[_tree]


func _update_power() -> void:
	_select_strip(_w["strip"], _tree)
	(_w["title"] as Label).text = tr(POWER_TREES.TREES[_tree]["name"])
	(_w["sub"] as Label).text = "%s · %s" % [tr(TREE_LINE[_tree]), tr("TÜM OPERATÖRLERDE GEÇERLİ")]
	var defs: Array = POWER_TREES.TREES[_tree]["nodes"]
	# Ağaç ya da düğüm durumu değişmediyse yalnız seçim güncellenir
	var sig := _tree
	for n: Dictionary in defs:
		sig += "/" + _node_state(n)
	if _w.get("sig", "") != sig:
		_w["sig"] = sig
		var items := []
		for n: Dictionary in defs:
			items.append({"id": n["id"], "name": tr(n["name"]), "col": n["pos"].x, "row": n["pos"].y,
				"req": [] if n["req"] == "" else [n["req"]], "state": _node_state(n)})
		_w["nodes"] = _build_canvas(_w["canvas"], items, Vector2(CARD_W_WIDE - PAD * 2.0, 340), _pick_node)
	var sel := _selected_node()
	for id: String in _w["nodes"]:
		(_w["nodes"][id] as KIT.NodeButton).selected = id == sel
	var def: Dictionary = POWER_TREES.get_node_def(_tree, sel)
	var owned := _node_state(def) == "owned"
	(_w["d_name"] as Label).text = tr(def["name"])
	(_w["d_desc"] as Label).text = tr(def["desc"])
	var eff: Label = _w["effect"]
	eff.text = _node_effect(def)
	eff.add_theme_color_override("font_color", UITheme.SUCCESS if owned else UITheme.TEXT)
	if owned:
		var all_done := defs.all(func(n: Dictionary) -> bool: return PROFILE.has_power(_tree, n["id"]))
		_set_action("done", tr("AĞAÇ TAMAMLANDI") if all_done else tr("AÇIK"))
	else:
		_set_price_action(tr("AÇ"), PROFILE.power_cost(_tree))


## "Patlama alanı %15 artar" — önceki değer, bu düğümden önce tanımlı ve sahip olunan / zincirdeki düğümlerden hesaplanır
func _node_effect(def: Dictionary) -> String:
	var chain := {}
	var cur := String(def["req"])
	while cur != "":
		chain[cur] = true
		cur = String(POWER_TREES.get_node_def(_tree, cur).get("req", ""))
	var ids: Array[String] = []
	for m: Dictionary in POWER_TREES.TREES[_tree]["nodes"]:
		if m["id"] == def["id"]:
			break
		if chain.has(m["id"]) or PROFILE.has_power(_tree, m["id"]):
			ids.append(m["id"])
	var before: Dictionary = POWER_TREES.mods({_tree: ids})
	var out := PackedStringArray()
	for key: String in def["set"]:
		if POWER_TREES.LABELS.has(key):
			var t: String = POWER_TREES.change_text(key, float(before[key]), float(def["set"][key]))
			if t != "":
				out.append(t)
	return " · ".join(out)


func _pick_node(id: String) -> void:
	var def: Dictionary = POWER_TREES.get_node_def(_tree, id)
	if _node_state(def) == "locked":
		_refuse_node(_w["nodes"], id, [def["req"]])
		return
	_nodes[_tree] = id
	_update_page(false)


func _buy_node() -> void:
	var id := _selected_node()
	if PROFILE.has_power(_tree, id):
		return
	if not PROFILE.buy_power(_tree, id):
		_deny(_action["btn"])
		return
	SFX.play_ui(get_tree(), "upgrade_buy", -8.0)
	_burst()
	_update_operator_card(true)
	_update_page(false)
	_flash(_w["nodes"][id])


# ─────────────────────────────────────────────
#  GÖREVLER
# ─────────────────────────────────────────────

func _qkey(q: Dictionary) -> String:
	return "%s|%s" % [q["id"], q["reset_key"]]


func _ratio(q: Dictionary) -> float:
	if String(q["status"]) in ["completed", "claimed"]:
		return 1.0
	return clampf(float(q["current_value"]) / maxf(float(q["target_value"]), 1.0), 0.0, 1.0)


func _progress(q: Dictionary) -> String:
	return "%s / %s" % [_fmt(int(q["current_value"])), _fmt(int(q["target_value"]))]


func _quest_groups() -> Array[String]:
	var out: Array[String] = ["timed"]
	for t: Dictionary in QUESTS.get_trees():
		out.append(String(t["id"]))
	return out


func _quests_in(group: String) -> Array:
	if group != "timed":
		return QUESTS.get_tree_nodes(group)
	var out := []
	for cat: String in ["daily", "event", "weekly"]:
		out.append_array(QUESTS.get_standalone_quests(cat))
	return out


func _open_quest(group: String, key: String) -> void:
	_group = group
	_quest = key
	_show_tab("quests")


func _build_quests() -> void:
	_header(false)
	(_w["title"] as Label).text = tr("GÖREVLER")
	var all := Button.new()      # ikincil düğme: kehribar çerçeve tek birincil eylemde (ÖDÜLÜ AL) kalsın
	all.focus_mode = Control.FOCUS_NONE
	all.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	all.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	all.add_theme_font_size_override("font_size", 17)
	for s: String in ["normal", "hover", "pressed"]:
		var idle := s == "normal"
		all.add_theme_stylebox_override(s, UITheme.style(Color(1, 1, 1, 0.08 if idle else 0.18), UITheme.RADIUS,
			Color(1, 1, 1, 0.36 if idle else 0.9), 1, 18, 10))
	all.pressed.connect(_on_header_button)
	_body.add_child(all)
	_w["all"] = all
	_w["quest_box"] = _box(0, 186)
	_build_detail(_claim_selected)
	_w["chips"] = _box(PAD, 846)
	_fill_quests()


## Grup şeridi + görev listesi/ağacı (veri ya da grup değişince baştan)
func _fill_quests() -> void:
	var box: Control = _w["quest_box"]
	_clear(box)
	if not _quest_groups().has(_group):
		_group = "timed"
	var timed_ready := 0
	for cat: String in ["daily", "weekly", "event"]:
		timed_ready += QUESTS.get_unclaimed_count(cat)
	var items := [["timed", tr("SÜRELİ"), "", timed_ready]]
	for t: Dictionary in QUESTS.get_trees():
		items.append([t["id"], String(t["name"]), "", int(t["unclaimed_nodes"])])
	_w["strip"] = _strip(items, 0, CARD_W_WIDE - PAD * 2.0, _pick_group, box)
	_w["q_rows"] = {}
	_w["q_nodes"] = {}
	_w["heads"] = {}
	if _group == "timed":
		_fill_timed(box)
	else:
		_fill_chain(box)
	_day_key = QUESTS.current_reset_key("daily")


func _fill_timed(box: Control) -> void:
	for side: Array in [[PAD, ["daily", "event"]], [PAD + 429.0, ["weekly"]]]:
		var sc := ScrollContainer.new()
		sc.position = Vector2(side[0], 62)
		sc.size = Vector2(411, 430)
		sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		box.add_child(sc)
		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", 7)
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sc.add_child(col)
		for cat: String in side[1]:
			var list: Array = QUESTS.get_standalone_quests(cat)
			if list.is_empty():
				continue
			var head := Control.new()
			head.custom_minimum_size = Vector2(0, 38 if cat == "event" else 26)
			head.mouse_filter = Control.MOUSE_FILTER_IGNORE
			col.add_child(head)
			var hy := head.custom_minimum_size.y - 25.0
			_caps(tr({"daily": "GÜNLÜK", "event": "ETKİNLİK", "weekly": "HAFTALIK"}[cat]), 0, hy, 0, HORIZONTAL_ALIGNMENT_LEFT, head)
			_w["heads"][cat] = _lbl("", 111, hy, 16, UITheme.TEXT_DIM, null, 290, HORIZONTAL_ALIGNMENT_RIGHT, head)
			for q: Dictionary in list:
				_quest_row(col, q)
	_update_times()


func _quest_row(col: Control, q: Dictionary) -> void:
	var st := String(q["status"])
	var hot := st == "completed"
	var b := _hit(Rect2(), _pick_quest.bind(_qkey(q)), col)
	b.custom_minimum_size = Vector2(0, 66)
	_icon("check" if st == "claimed" else String(q["icon_id"]), 14, 18, 30,
		UITheme.SUCCESS if st == "claimed" else Color(0.87, 0.90, 0.93), b)
	_lbl(String(q["title"]), 60, 8, 18, UITheme.TEXT, UITheme.font_bold, 210, HORIZONTAL_ALIGNMENT_LEFT, b)
	_lbl("+" + _xp(int(q["xp_reward"])), 274, 9, 16, UITheme.ACCENT if hot else UITheme.TEXT_DIM, UITheme.font_mono,
		122, HORIZONTAL_ALIGNMENT_RIGHT, b)
	var right := _progress(q)
	if hot:
		right = tr("HAZIR")
	elif st == "claimed":
		right = ""
	_lbl(right, 286, 34, 16, UITheme.ACCENT if hot else UITheme.TEXT, UITheme.font_mono, 110, HORIZONTAL_ALIGNMENT_RIGHT, b)
	_bar(60, 43, 220, 5, b).go(_ratio(q), false)
	_w["q_rows"][_qkey(q)] = {"btn": b, "edge": Color(UITheme.ACCENT, 0.7) if hot else Color(1, 1, 1, 0.16)}


func _fill_chain(box: Control) -> void:
	var area := Control.new()
	area.position = Vector2(PAD, 106)
	area.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(area)
	var items := []
	for q: Dictionary in _quests_in(_group):
		items.append({"id": q["id"], "name": q["title"], "icon": q["icon_id"], "col": q["ui_col"], "row": q["ui_row"],
			"req": q["prereq_quest_ids"], "mode": q["prereq_mode"],
			"state": {"claimed": "owned", "completed": "ready", "active": "open"}.get(q["status"], "locked")})
	_w["q_nodes"] = _build_canvas(area, items, Vector2(CARD_W_WIDE - PAD * 2.0, 340), _pick_quest_node)


func _pick_group(g: String) -> void:
	if g == _group:
		return
	_group = g
	# Deferred değil: şerit düğmesi kendi sinyali içinde silinir, _clear queue_free kullandığı için güvenli
	_fill_quests()
	_update_page(false)


func _pick_quest(key: String) -> void:
	_quest = key
	_update_page(false)


func _pick_quest_node(id: String) -> void:
	for q: Dictionary in _quests_in(_group):
		if q["id"] != id:
			continue
		if q["status"] == "locked":
			_refuse_node(_w["q_nodes"], id, q["prereq_quest_ids"])
		else:
			_pick_quest(_qkey(q))
		return


## Seçili görev; grupta yoksa: önce ödülü hazır, sonra süren, sonra alınmış
func _selected_quest() -> Dictionary:
	var best := {}
	var rank := {"completed": 0, "active": 1, "claimed": 2, "locked": 3}
	for q: Dictionary in _quests_in(_group):
		if _qkey(q) == _quest and q["status"] != "locked":
			return q
		if best.is_empty() or int(rank[q["status"]]) < int(rank[best["status"]]):
			best = q
	if not best.is_empty():
		_quest = _qkey(best)
	return best


func _update_quests() -> void:
	_select_strip(_w["strip"], _group)
	var text := tr("GÜNLÜK, HAFTALIK VE ETKİNLİK")
	for t: Dictionary in QUESTS.get_trees():
		if t["id"] == _group:
			text = tr("BOTLU MAÇLAR") if t["category"] == "bot_training" else tr("SADECE PvP MAÇLAR")
	var online: bool = QUESTS.is_online()
	var sub: Label = _w["sub"]
	sub.text = text if online else tr("ÇEVRİMDIŞI · ÖDÜL ALMAK İÇİN BAĞLANTI GEREKLİ")
	sub.add_theme_color_override("font_color", UITheme.TEXT_DIM if online else UITheme.DANGER)

	var all: Button = _w["all"]
	var ready_list: Array = QUESTS.get_claim_all_eligible()
	all.visible = not online or ready_list.size() > 1
	if online:
		var total := 0
		for q: Dictionary in ready_list:
			total += int(q["xp_reward"])
		all.text = tr("TÜMÜNÜ AL · +%s") % _xp(total)
	else:
		all.text = tr("YENİDEN BAĞLAN")
	all.size = all.get_combined_minimum_size().max(Vector2(0, 44))
	all.position = Vector2(CARD_W_WIDE - PAD - all.size.x, 92)

	var q := _selected_quest()
	var key := "" if q.is_empty() else _qkey(q)
	for k: String in _w["q_rows"]:
		_row_style(_w["q_rows"][k]["btn"], k == key, _w["q_rows"][k]["edge"])
	for id: String in _w["q_nodes"]:
		(_w["q_nodes"][id] as KIT.NodeButton).selected = not q.is_empty() and id == q["id"]
	_clear(_w["chips"])
	if q.is_empty():
		(_w["d_name"] as Label).text = tr("Bu kategoride aktif görev yok")
		(_w["d_desc"] as Label).text = ""
		_set_action("note", "")
	else:
		(_w["d_name"] as Label).text = q["title"]
		(_w["d_desc"] as Label).text = q["desc"]
		_fill_chips(q)
		var reward := _xp(int(q["xp_reward"]))
		match String(q["status"]):
			"completed":
				if online:
					_set_action("go", tr("ÖDÜLÜ AL"), "+" + reward)
				else:
					_set_action("soft", tr("BAĞLANTI GEREKLİ"))
			"claimed":
				_set_action("done", tr("ÖDÜL ALINDI"))
			_:
				_set_action("note", _progress(q), tr("Ödül +%s") % reward)
	_build_hints()


## Kural çipleri + XP dışı ödüller (unvan, süreli boost) + süresi dolan ödülün kalan günü
func _fill_chips(q: Dictionary) -> void:
	var box: Control = _w["chips"]
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(row)
	row.add_child(QUEST_BADGES.make_rule_chips(q["filters"]))
	var extra: Array = q["rewards"].filter(func(r: Variant) -> bool: return r is Dictionary and r.get("type", "") != "xp")
	if not extra.is_empty():
		row.add_child(QUEST_BADGES.make_reward_chips(extra, false, q["status"] == "claimed"))
	if bool(q["expired_claimable"]):
		_caps(tr("SÜRESİ DOLDU · %d GÜN İÇİNDE AL") % int(q["days_left_to_claim"]), 0, 0, 0, HORIZONTAL_ALIGNMENT_LEFT, row) \
			.add_theme_color_override("font_color", UITheme.ACCENT)
	for c: Control in row.get_children():
		if c is HFlowContainer:
			c.custom_minimum_size.x = 840.0 if row.get_child_count() == 1 else 410.0   # akış kabı HBox içinde daralıp alt alta dizilmesin


func _claim_selected() -> void:
	var q := _selected_quest()
	if q.is_empty() or q["status"] != "completed":
		return
	if not QUESTS.is_online() or not QUESTS.request_claim(q["id"], q["reset_key"]):
		_deny(_action["btn"])
		return
	SFX.play_ui(get_tree(), "upgrade_buy", -8.0)   # ekran quests_changed ile yenilenir
	_burst()


func _on_header_button() -> void:
	if not QUESTS.is_online():
		BACKEND.reconnect()
		refresh()
	elif int(QUESTS.request_claim_all().get("claimed_count", 0)) > 0:
		SFX.play_ui(get_tree(), "upgrade_buy", -8.0)
		_burst()


func _left_text(sec: int) -> String:
	@warning_ignore_start("integer_division")
	if sec >= 86400:
		return tr("%d gün %d sa") % [sec / 86400, (sec % 86400) / 3600]
	if sec >= 3600:
		return tr("%d sa %d dk") % [sec / 3600, (sec % 3600) / 60]
	return tr("%d dk") % maxi(sec / 60, 1)
	@warning_ignore_restore("integer_division")


func _update_times() -> void:
	for cat: String in _w.get("heads", {}):
		var sec: int = QUESTS.seconds_until_reset(cat)
		var l: Label = _w["heads"][cat]
		if sec < 0:
			l.text = ""
			continue
		var all_done: bool = QUESTS.get_standalone_quests(cat).all(func(q: Dictionary) -> bool: return q["status"] == "claimed")
		l.text = (tr("Yeni görevler %s sonra") if all_done else tr("%s kaldı")) % _left_text(sec)


func _process(delta: float) -> void:
	if not _active or _tab != "quests":
		return
	_timer += delta
	if _timer < 1.0:
		return
	_timer = 0.0
	if QUESTS.current_reset_key("daily") != _day_key:   # gece yarısı (UTC) yeni görevler
		refresh()
	else:
		_update_times()


# ─────────────────────────────────────────────
#  İSTATİSTİK
# ─────────────────────────────────────────────

func _build_stats() -> void:
	_w["kd_cap"] = _caps("", PAD, 76)
	_w["kd"] = _lbl("", PAD - 4, 82, 120, UITheme.TEXT, UITheme.font_bold)
	_w["nums"] = {}
	for d: Array in [["matches", "MAÇ", 648, 76], ["rate", "KAZANMA", 770, 76], ["kills", "ÖLDÜRME", 648, 154], ["deaths", "ÖLÜM", 770, 154]]:
		_caps(tr(d[1]), d[2], d[3])
		_w["nums"][d[0]] = _lbl("", d[2], d[3] + 21, 31, UITheme.TEXT, UITheme.font_mono)

	_caps(tr("OPERATÖRLER"), PAD, 248)
	_legend(221, 248)
	_caps(tr("K/D"), 672, 248)
	_caps(tr("KAZANMA"), 770, 248)
	var rows := {}
	for i in PROFILE.CHARACTERS.size():
		var c: String = PROFILE.CHARACTERS[i]
		var b := _hit(Rect2(28, 285 + i * 52.0, CARD_W_WIDE - 56.0, 50), _pick_character.bind(c))
		_line(14, 14, 4, 22, CHAR_COLORS[c], b)
		_lbl(c.to_upper(), 30, 13, 18, UITheme.TEXT, UITheme.font_bold, 0, HORIZONTAL_ALIGNMENT_LEFT, b)
		var k := _bar(193, 16, 434, 6, b)
		var d := _bar(193, 27, 434, 6, b)
		k.fill = KIT.KILL_COLOR
		d.fill = KIT.DEATH_COLOR
		rows[c] = {"btn": b, "k": k, "d": d,
			"kd": _lbl("", 644, 13, 18, UITheme.TEXT, UITheme.font_mono, 0, HORIZONTAL_ALIGNMENT_LEFT, b),
			"rate": _lbl("", 742, 13, 18, UITheme.TEXT, UITheme.font_mono, 0, HORIZONTAL_ALIGNMENT_LEFT, b)}
	_w["rows"] = rows

	_caps(tr("SON 20 MAÇ · TÜM OPERATÖRLER"), PAD, 566)
	_w["letters"] = _lbl("", 482, 567, 16, UITheme.TEXT_DIM, null, 400, HORIZONTAL_ALIGNMENT_RIGHT)
	_build_recent(Rect2(PAD, 598, CARD_W_WIDE - PAD * 2.0, 158))
	_w["star"] = _lbl("", PAD, 763, 16, UITheme.TEXT_DIM)

	_line(PAD, 798, CARD_W_WIDE - PAD * 2.0)
	_caps(tr("EN İYİ MAÇ"), PAD, 820)
	_w["best"] = _lbl("", PAD, 844, 26, UITheme.TEXT, UITheme.font_bold)
	_w["best_sub"] = _lbl("", PAD, 878, 18, UITheme.TEXT_DIM, null, 262)
	_line(318, 820, 1, 88)
	_w["insights"] = _box(345, 818)
	_fill_overall(true)


## Seçili operatörün sayıları ve tablo
func _update_stats(entering: bool) -> void:
	var r := _counts(_character)
	var n := int(r["matches"])
	(_w["kd_cap"] as Label).text = "%s · %s" % [_character.to_upper(), tr("ÖLDÜRME / ÖLÜM")]
	_update_kd(r)
	(_w["nums"]["matches"] as Label).text = str(n)
	(_w["nums"]["rate"] as Label).text = _pct(MATCH_STATS.win_rate(int(r["wins"]), n)) if n > 0 else "—"
	(_w["nums"]["kills"] as Label).text = _fmt(int(r["kills"]))
	(_w["nums"]["deaths"] as Label).text = _fmt(int(r["deaths"]))
	var top := 1
	for c: String in PROFILE.CHARACTERS:
		top = maxi(top, maxi(int(_counts(c)["kills"]), int(_counts(c)["deaths"])))
	var few := false
	for c: String in PROFILE.CHARACTERS:
		var a := _counts(c)
		var row: Dictionary = _w["rows"][c]
		var m := int(a["matches"])
		var thin: bool = m > 0 and m < MATCH_STATS.MIN_MATCHES
		few = few or thin
		_row_style(row["btn"], c == _character)
		(row["k"] as KIT.Bar).go(float(a["kills"]) / top, true, 0.0 if entering else -1.0)
		(row["d"] as KIT.Bar).go(float(a["deaths"]) / top, true, 0.0 if entering else -1.0)
		(row["kd"] as Label).text = _fmt_kd(MATCH_STATS.kd(int(a["kills"]), int(a["deaths"]))) if m > 0 else "—"
		(row["rate"] as Label).text = "—" if m == 0 else _pct(MATCH_STATS.win_rate(int(a["wins"]), m)) + (" *" if thin else "")
	(_w["star"] as Label).text = tr("* 5 maçtan az, analize girmez") if few else ""


## Tüm operatörlere ait alt bölümler (operatör seçimi değiştirmez)
func _fill_overall(animate: bool) -> void:
	var recent: Array = MATCH_STATS.get_recent(20)
	_show_recent(recent, animate)
	(_w["empty"] as Label).text = tr("Henüz maç yok") if recent.is_empty() else ""
	var best: Dictionary = MATCH_STATS.get_best_match()
	(_w["best"] as Label).text = String(best.get("character", "—")).to_upper()
	(_w["best_sub"] as Label).text = tr("İlk maçından sonra görünür") if best.is_empty() \
		else tr("%d öldürme, %d ölüm") % [int(best["kills"]), int(best["deaths"])]
	_fill_insights()


## MatchStats.insights() cümleleri: "etiket: değer" → sol soluk, sağ beyaz. En iyi maç solda ayrı gösterildiği için atlanır.
func _fill_insights() -> void:
	var box: Control = _w["insights"]
	_clear(box)
	var y := 0.0
	for it: Dictionary in MATCH_STATS.insights():
		var key := String(it["text"])
		if key.begins_with("En iyi maç") or y > 80.0:
			continue
		var s: String = tr(key) if (it["args"] as Array).is_empty() else tr(key) % it["args"]
		if _is_tr():
			s = s.replace(".", ",")
		var cut := s.find(": ")
		if cut > 0:
			_lbl(s.left(cut), 0, y, 18, UITheme.TEXT_DIM, null, 0, HORIZONTAL_ALIGNMENT_LEFT, box)
			_lbl(s.substr(cut + 2), 217, y, 18, UITheme.TEXT, null, 320, HORIZONTAL_ALIGNMENT_RIGHT, box)
		else:
			_lbl(s, 0, y, 18, UITheme.TEXT, null, 537, HORIZONTAL_ALIGNMENT_LEFT, box)
		y += 30.0
	if y == 0.0:
		_lbl(tr("Analiz en az 5 maçtan sonra görünür"), 0, 30, 18, UITheme.TEXT_DIM, null, 537, HORIZONTAL_ALIGNMENT_LEFT, box)


# ─────────────────────────────────────────────
#  Klavye / gamepad
# ─────────────────────────────────────────────

func _build_hints() -> void:
	_clear(_hints)
	var list := [["Q", "E", "sekme"], ["A", "D", {"power": "güç", "quests": "grup"}.get(_tab, "operatör")]]
	var go: bool = _action.get("kind", "") == "go"
	match _tab:
		"char":
			list.append(["↑", "↓", "özellik"])
			if go:
				list.append(["Enter", "yükselt"])
		"power":
			list.append(["←", "→", "↑", "↓", "gez"])
			if go:
				list.append(["Enter", "aç"])
		"quests":
			list.append(["←", "→", "↑", "↓", "görev"])
			if go:
				list.append(["Enter", "ödülü al"])
			if (_w["all"] as Control).visible:
				list.append(["F", "tümünü al" if QUESTS.is_online() else "yeniden bağlan"])
	for l: Array in list:
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 5)
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_hints.add_child(h)
		for i in l.size() - 1:
			var cap := PanelContainer.new()
			cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
			cap.custom_minimum_size.x = 24
			cap.add_theme_stylebox_override("panel", UITheme.style(Color(0, 0, 0, 0.4), 4, Color(1, 1, 1, 0.34), 1, 6, 0))
			h.add_child(cap)
			var kl := _lbl(l[i], 0, 0, 15, UITheme.TEXT_DIM, UITheme.font_bold, 0, HORIZONTAL_ALIGNMENT_LEFT, cap)
			kl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_lbl(tr(l[-1]), 0, 0, 16, UITheme.TEXT_DIM, null, 0, HORIZONTAL_ALIGNMENT_LEFT, h)


func _input(event: InputEvent) -> void:
	if _active and is_visible_in_tree() and _handle_input(event):
		get_viewport().set_input_as_handled()


func _handle_input(event: InputEvent) -> bool:
	if event is InputEventKey:
		var k := event as InputEventKey
		if not k.pressed or k.ctrl_pressed or k.alt_pressed or k.meta_pressed:
			return false
		match k.keycode:
			KEY_LEFT: return _move(Vector2.LEFT)
			KEY_RIGHT: return _move(Vector2.RIGHT)
			KEY_UP: return _move(Vector2.UP)
			KEY_DOWN: return _move(Vector2.DOWN)
		if k.echo:
			return false
		match k.keycode:
			KEY_Q: return _cycle_tab(-1)
			KEY_E: return _cycle_tab(1)
			KEY_A, KEY_PAGEUP: return _cycle_strip(-1)
			KEY_D, KEY_PAGEDOWN: return _cycle_strip(1)
			KEY_F: return _press_header()
			KEY_ENTER, KEY_KP_ENTER, KEY_SPACE: return _press_action()
	elif event is InputEventJoypadButton and (event as InputEventJoypadButton).pressed:
		match (event as InputEventJoypadButton).button_index:
			JOY_BUTTON_LEFT_SHOULDER: return _cycle_tab(-1)
			JOY_BUTTON_RIGHT_SHOULDER: return _cycle_tab(1)
			JOY_BUTTON_DPAD_LEFT: return _move(Vector2.LEFT)
			JOY_BUTTON_DPAD_RIGHT: return _move(Vector2.RIGHT)
			JOY_BUTTON_DPAD_UP: return _move(Vector2.UP)
			JOY_BUTTON_DPAD_DOWN: return _move(Vector2.DOWN)
			JOY_BUTTON_A: return _press_action()
			JOY_BUTTON_X: return _press_header()
	elif event is InputEventJoypadMotion:
		var j := event as InputEventJoypadMotion
		if j.axis == JOY_AXIS_TRIGGER_LEFT or j.axis == JOY_AXIS_TRIGGER_RIGHT:
			if j.axis_value > 0.6 and not _trigger_down:
				_trigger_down = true
				return _cycle_strip(1 if j.axis == JOY_AXIS_TRIGGER_RIGHT else -1)
			if j.axis_value < 0.3:
				_trigger_down = false
	return false


func _click() -> bool:
	SFX.play_ui(get_tree(), "ui_click", -8.0)
	return true


func _cycle(list: Array, cur: Variant, dir: int) -> Variant:
	return list[posmod(list.find(cur) + dir, list.size())]


func _cycle_tab(dir: int) -> bool:
	_show_tab(_cycle(TABS, _tab, dir))
	return _click()


func _cycle_strip(dir: int) -> bool:
	match _tab:
		"power": _pick_tree(_cycle(POWER_TREES.TREE_ORDER, _tree, dir))
		"quests": _pick_group(_cycle(_quest_groups(), _group, dir))
		_: _pick_character(_cycle(PROFILE.CHARACTERS, _character, dir))
	return _click()


func _move(dir: Vector2) -> bool:
	var step := int(dir.x + dir.y)
	match _tab:
		"char":
			_pick_stat(_cycle(PROFILE.STATS, _stat, step))
		"power":
			var id := _near(_w["nodes"], _selected_node(), dir)
			if id == "":
				return true
			_pick_node(id)
			if _selected_node() != id:
				return true          # kilitli: ret sesi çaldı
		"quests":
			if _group == "timed":
				var order: Array = _w["q_rows"].keys()
				if order.is_empty():
					return true
				_pick_quest(_cycle(order, _quest, step))
				var row: Control = _w["q_rows"][_quest]["btn"]
				(row.get_parent().get_parent() as ScrollContainer).ensure_control_visible(row)
			else:
				var to := _near(_w["q_nodes"], String(_selected_quest().get("id", "")), dir)
				if to == "":
					return true
				_pick_quest_node(to)
				if String(_selected_quest().get("id", "")) != to:
					return true
		_:
			_pick_character(_cycle(PROFILE.CHARACTERS, _character, step))
	return _click()


func _press_action() -> bool:
	if not _action.is_empty() and (_action["btn"] as Button).visible:
		(_action["btn"] as Button).pressed.emit()
	return true


func _press_header() -> bool:
	if _tab != "quests" or not (_w["all"] as Button).visible:
		return false
	_on_header_button()
	return _click()
