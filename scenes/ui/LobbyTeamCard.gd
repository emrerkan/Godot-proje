## LobbyTeamCard.gd — lobideki takım kartı ("Kart Okuyucu Rafı", kullanıcı seçimi: UI-Design/lobi_kart_okuyucu_rafi.html).
## Oyundaki erişim kartının şekli takım renginde; oyuncular kartın yuvalarına oturur. Kartın HER yerine tıklamak o takıma geçirir.
## Kurallar (kullanıcı): yuva yüksekliği her formatta aynı, KATIL düğmesi ve takım sembolü yok, hazır = takım rengi, hazır değil = beyaz.
## Kök Control sabit tıklama alanıdır; yükselen/eğilen kısım `_body` (fare kenardayken titremesin).
## Ölçüler 1920×1080 tasarım pikseli × `_k` (Lobby hesaplar) — düğüm ölçeği KULLANILMAZ, yazılar keskin kalır.
## Sınıf adı YOK — kullanan preload eder.

extends Control

signal join_requested
signal bot_add_requested
signal bot_remove_requested(peer_id: int)

const MUTES := preload("res://scenes/settings/MuteList.gd")
const MUTE_BUTTON := preload("res://scenes/ui/MuteButton.gd")
const ICONS := preload("res://scenes/ui/IconSet.gd")
const VOICE_WAVE := preload("res://scenes/ui/VoiceWave.gd")

const CARD := Vector2(312, 490)
const SLOT_H := 54.0
const SLOT_GAP := 7.0
const PAD := 16.0
const SLOTS_TOP := 143.0
const TILT_DEG: Array[float] = [-1.1, -0.35, 0.35, 1.1]
const SINK: Array[float] = [4.0, 0.0, 0.0, 4.0]
const LIFT_MINE := -14.0
const LIFT_HOVER := -8.0
const MOVE_SPEED := 14.0
const SLOT_BG := Color(0.071, 0.086, 0.114, 0.95)

var _k := 1.0
var _team := 0
var _color := Color.WHITE
var _font: FontVariation
var _body: Control
var _count_lbl: Label
var _members: Array[Dictionary] = []
var _team_size := 0
var _mine := false
var _hover := false        # fare kartın kendisinde
var _btn_hover := false    # fare "+ BOT" düğmesinde (kart kalkık kalır, yer önizlemesi gizlenir)
var _slots: Array[Control] = []
var _keys: Array[String] = []


func setup(team_id: int, k: float, font: FontVariation) -> void:
	_team = team_id
	_k = k
	_font = font
	_color = TeamManager.get_color(team_id)
	custom_minimum_size = CARD * _k
	size = CARD * _k
	mouse_entered.connect(_set_hover.bind(true))
	mouse_exited.connect(_set_hover.bind(false))

	_body = Control.new()
	_body.size = CARD * _k
	_body.pivot_offset = _body.size * 0.5
	_body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_body.draw.connect(_draw_body)
	add_child(_body)

	var name_lbl := _label(_body, Rect2(PAD, 36, CARD.x - 70.0, 46), 33, _color, UITheme.font_title)
	name_lbl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	name_lbl.text = UITheme.upper_tr(TeamManager.get_team_name(team_id))
	_count_lbl = _label(_body, Rect2(CARD.x - PAD - 50.0, 103, 50, 26), 19, UITheme.TEXT, UITheme.font_mono)
	_count_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_body.rotation = deg_to_rad(TILT_DEG[_team])
	_body.position.y = SINK[_team] * _k


## members: {id, name, ready, host, bot, me, removable}; fresh: bu yenilemede takıma yeni giren peer'lar (takılma animasyonu)
func refresh(members: Array[Dictionary], team_size: int, can_add_bot: bool, my_name: String, fresh: Array[int]) -> void:
	_members = members
	_team_size = team_size
	_mine = false
	for m in members:
		if bool(m["me"]):
			_mine = true
	_count_lbl.text = "%d/%d" % [members.size(), team_size]
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if is_joinable() else Control.CURSOR_ARROW

	while _slots.size() > team_size:
		(_slots.pop_back() as Control).queue_free()
		_keys.pop_back()
	for i in team_size:
		var filled := i < members.size()
		var first_empty := i == members.size()
		# Yalnız değişen yuva yeniden kurulur (düğmeler boşuna yenilenirse hover sesi tekrar çalar)
		var key := "%s|%s" % [members[i], MUTES.can_mute_voice(int(members[i]["id"]))] if filled else "bos|%s|%s|%s" % [first_empty, can_add_bot and first_empty, my_name if first_empty else ""]
		if i < _slots.size() and _keys[i] == key:
			continue
		var slot := _make_filled(members[i]) if filled else _make_empty(i, first_empty, can_add_bot and first_empty, my_name)
		slot.position = Vector2(PAD, SLOTS_TOP + i * (SLOT_H + SLOT_GAP)) * _k
		_body.add_child(slot)
		if i < _slots.size():
			_slots[i].hide()
			_slots[i].queue_free()
			_slots[i] = slot
			_keys[i] = key
		else:
			_slots.append(slot)
			_keys.append(key)
		if filled and fresh.has(int(members[i]["id"])):
			_play_insert(slot)
	if not _pointer_on_button():
		_btn_hover = false   # düğme fare altındayken silindiyse mouse_exited gelmez
	_update_preview()
	_body.queue_redraw()


## Fare gerçekten kartın bir düğmesinin üstünde mi
func _pointer_on_button() -> bool:
	if not is_inside_tree():
		return false
	var c := get_viewport().gui_get_hovered_control()
	return c is Button and is_ancestor_of(c) and not c.is_queued_for_deletion()


func is_joinable() -> bool:
	return not _mine and _members.size() < _team_size


func _gui_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT and is_joinable():
		accept_event()
		join_requested.emit()


func _process(delta: float) -> void:
	var up := (_hover or _btn_hover) and is_joinable()
	var ty := (LIFT_MINE if _mine else (LIFT_HOVER if up else SINK[_team])) * _k
	var tr_rot := 0.0 if _mine or up else deg_to_rad(TILT_DEG[_team])
	if is_equal_approx(_body.position.y, ty) and is_equal_approx(_body.rotation, tr_rot):
		return
	var w := 1.0 - exp(-MOVE_SPEED * delta)
	_body.position.y = lerpf(_body.position.y, ty, w) if absf(_body.position.y - ty) > 0.05 else ty
	_body.rotation = lerpf(_body.rotation, tr_rot, w) if absf(_body.rotation - tr_rot) > 0.0002 else tr_rot


func _set_hover(on: bool) -> void:
	_hover = on
	_update_preview()


## Üzerine gelince ilk boş yuvada oyuncunun kendi adı belirir (nereye oturacağını gösterir)
func _update_preview() -> void:
	var idx := _members.size()
	if idx >= _slots.size():
		return
	var on := _hover and not _btn_hover and is_joinable()
	var slot := _slots[idx]
	if slot.has_meta("ghost"):
		(slot.get_meta("ghost") as Label).visible = on
		(slot.get_meta("empty") as Label).visible = not on
		slot.set_meta("lit", on)
		slot.queue_redraw()


func _play_insert(slot: Control) -> void:
	var y := slot.position.y
	slot.position.y = y - 14.0 * _k
	slot.modulate.a = 0.0
	var tw := slot.create_tween().set_parallel(true)
	tw.tween_property(slot, "position:y", y, 0.42).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(slot, "modulate:a", 1.0, 0.25)


# ─────────────────────────────────────────────
#  Yuvalar
# ─────────────────────────────────────────────

func _slot_base() -> Control:
	var s := Control.new()
	s.size = Vector2(CARD.x - PAD * 2.0, SLOT_H) * _k
	s.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return s


func _make_filled(m: Dictionary) -> Control:
	var s := _slot_base()
	var w := CARD.x - PAD * 2.0
	var is_ready: bool = m["ready"]
	var me: bool = m["me"]
	s.draw.connect(_draw_filled.bind(s, is_ready, me))
	# Tek satır: [taç] ad [BOT etiketi] … HAZIR/BEKLİYOR (kullanıcı: SEN/OYUNCU yazılmaz, yalnız botta etiket)
	var name_x := 26.0
	if m["host"]:   # oda sahibi: adın başında kehribar taç
		var crown := ICONS.make("crown", 20.0 * _k, UITheme.ACCENT)
		s.add_child(crown)
		crown.position = Vector2(name_x, (SLOT_H - 20.0) * 0.5) * _k
		name_x += 26.0
	var right := w - 12.0   # sağdan sola yerleşir
	if m["removable"]:
		var x := _button(s, Rect2(w - 38.0, 12, 30, 30), "×", 21, 0.0)
		x.tooltip_text = "Botu çıkar"
		x.pressed.connect(func() -> void: bot_remove_requested.emit(int(m["id"])))
		right = w - 44.0
	var state := "HAZIR" if is_ready else "BEKLİYOR"
	var state_w := _text_width(tr(state), 17)
	var st := _label(s, Rect2(right - state_w, 0, state_w, SLOT_H), 17, _color.lerp(Color.WHITE, 0.12) if is_ready else Color.WHITE, _font)
	st.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	st.text = state
	right -= state_w + 8.0
	var name_lbl := _label(s, Rect2(name_x, 0, right - name_x, SLOT_H), 20, UITheme.TEXT, _font)
	name_lbl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED   # oyuncu adı çevrilmesin
	name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_lbl.text = m["name"]
	if m["bot"]:
		var tag_w := _text_width(tr("BOT"), 14) + 12.0
		var name_w := minf(_text_width(String(m["name"]), 20), right - name_x - tag_w - 8.0)
		name_lbl.size.x = name_w * _k
		var tag := _label(s, Rect2(name_x + name_w + 8.0, (SLOT_H - 22.0) * 0.5, tag_w, 22), 14, UITheme.TEXT_DIM, _font)
		tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tag.add_theme_stylebox_override("normal", UITheme.style(Color(1, 1, 1, 0.06), 3, Color(1, 1, 1, 0.35), 1, 0, 0))
		tag.text = "BOT"
	if MUTES.can_mute(int(m["id"])):
		_add_mute(s, int(m["id"]), name_lbl, right * _k)
	elif me:
		var wave := VOICE_WAVE.make(int(m["id"]), 18.0 * _k)
		s.add_child(wave)
		wave.position = Vector2(right - 16.0, (SLOT_H - 18.0) * 0.5) * _k
		name_lbl.size.x -= 22.0 * _k
	return s


## Susturma: fare satırın üstündeyken sağda düğmeler (ses + yazı) susturulmuşsa durum yazısının solunda (`right`, px) kırmızı işaret hep durur hep durur, konuşunca dalga çıkar
func _add_mute(s: Control, pid: int, name_lbl: Label, right: float) -> void:
	var w := s.size.x
	var marks: Dictionary = {}
	for kind: String in ["text", "voice"]:
		marks[kind] = ICONS.make("chat_off" if kind == "text" else "mic_off", 20.0 * _k, UITheme.DANGER)
		s.add_child(marks[kind])
	var wave := VOICE_WAVE.make(pid, 18.0 * _k)
	s.add_child(wave)
	var kinds: Array[String] = ["text"]
	if MUTES.can_mute_voice(pid):
		kinds.push_front("voice")
	var act := Control.new()   # düğmenin arkası "HAZIR" yazısını yumuşakça örter
	act.mouse_filter = Control.MOUSE_FILTER_IGNORE
	act.size = Vector2((92.0 + 46.0 * (kinds.size() - 1)) * _k, s.size.y)
	act.position.x = w - act.size.x
	act.modulate.a = 0.0
	act.draw.connect(func() -> void:
		var e := act.size - Vector2(2, 2)
		var cut := 12.0 * _k
		var bg := Color(0.09, 0.11, 0.137)
		act.draw_polygon(PackedVector2Array([Vector2(0, 2), Vector2(32.0 * _k, 2), Vector2(e.x - cut, 2), Vector2(e.x, 2.0 + cut), e, Vector2(32.0 * _k, e.y), Vector2(0, e.y)]),
			PackedColorArray([Color(bg, 0.0), bg, bg, bg, bg, bg, Color(bg, 0.0)])))
	s.add_child(act)
	var show_act := func(on: bool) -> void: act.modulate.a = 1.0 if on else 0.0
	s.mouse_filter = Control.MOUSE_FILTER_PASS   # tıklama karta geçer (takıma katıl)
	s.mouse_entered.connect(show_act.bind(true))
	s.mouse_exited.connect(show_act.bind(false))
	for i in kinds.size():
		var b := MUTE_BUTTON.make(pid, Vector2(42, 40) * _k, 24.0 * _k, kinds[i])
		act.add_child(b)
		b.position = Vector2(40 + 46 * i, 7) * _k
		b.mouse_entered.connect(func() -> void:
			show_act.call(true)
			_set_btn_hover(true))
		b.mouse_exited.connect(func() -> void:
			show_act.call(false)
			_set_btn_hover(false))
	var name_w := name_lbl.size.x
	var sync := func() -> void:
		var used := 0.0
		for kind: String in marks:
			marks[kind].visible = MUTES.is_muted(kind, pid)
			if marks[kind].visible:
				used += 25.0 * _k
				marks[kind].position = Vector2(right + 5.0 * _k - used, (SLOT_H - 20.0) * 0.5 * _k)
		wave.position = Vector2(right - 16.0 * _k - used, (SLOT_H - 18.0) * 0.5 * _k)
		name_lbl.size.x = name_w - used - (22.0 * _k if kinds.has("voice") else 0.0)
	sync.call()
	MUTES.events().changed.connect(sync)
	s.tree_exiting.connect(func() -> void:
		if MUTES.events().changed.is_connected(sync):
			MUTES.events().changed.disconnect(sync))


func _make_empty(index: int, first: bool, with_bot: bool, my_name: String) -> Control:
	var s := _slot_base()
	s.set_meta("lit", false)
	s.draw.connect(_draw_empty.bind(s))
	var dim := Color(UITheme.TEXT_DIM, 0.6)
	var num := _label(s, Rect2(14, 0, 30, SLOT_H), 18, dim, UITheme.font_mono)
	num.text = "%02d" % (index + 1)
	var empty := _label(s, Rect2(46, 0, 140, SLOT_H), 18, dim, _font)
	empty.text = "BOŞ"
	if first:
		var ghost := _label(s, Rect2(46, 0, 145 if with_bot else 222, SLOT_H), 20, Color.WHITE, _font)
		ghost.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		ghost.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		ghost.text = my_name
		ghost.visible = false
		s.set_meta("ghost", ghost)
		s.set_meta("empty", empty)
	if with_bot:
		var b := _button(s, Rect2(CARD.x - PAD * 2.0 - 85.0, 9, 76, 36), "+ BOT", 17, 0.22)
		b.tooltip_text = "Bu takıma bot ekle"
		b.pressed.connect(func() -> void: bot_add_requested.emit())
		b.mouse_entered.connect(_set_btn_hover.bind(true))
		b.mouse_exited.connect(_set_btn_hover.bind(false))
	return s


func _set_btn_hover(on: bool) -> void:
	_btn_hover = on
	_update_preview()


# ─────────────────────────────────────────────
#  Çizim
# ─────────────────────────────────────────────

func _draw_body() -> void:
	var c := _body
	var sz := c.size
	var edge := (3.0 if _mine else 2.2) * _k
	var pts := card_outline(sz, edge)
	var sh := StyleBoxFlat.new()   # yumuşak gölge: kart arka plandan ayrılsın
	sh.draw_center = false
	sh.set_corner_radius_all(int(26.0 * _k))
	sh.corner_radius_top_right = int(60.0 * _k)
	sh.corner_detail = 1
	sh.shadow_color = Color(0, 0, 0, 0.45)
	sh.shadow_size = int(16.0 * _k)
	sh.shadow_offset = Vector2(0, 10) * _k
	c.draw_style_box(sh, Rect2(Vector2.ZERO, sz))
	c.draw_colored_polygon(pts, Color(0.055, 0.067, 0.086, 0.9 if _mine else 0.84))
	# Cam yansıması
	c.draw_colored_polygon(PackedVector2Array([Vector2(sz.x * 0.1, sz.y * 0.21), Vector2(sz.x * 0.73, sz.y * 0.05),
		Vector2(sz.x * 0.9, sz.y * 0.19), Vector2(sz.x * 0.1, sz.y * 0.48)]), Color(1, 1, 1, 0.035))
	var closed := pts.duplicate()
	closed.append(pts[0])
	closed.append(pts[1])   # köşe birleşimi kapansın
	c.draw_polyline(closed, Color(_color, 0.34 if _mine else 0.15), edge * 4.0, true)
	c.draw_polyline(closed, _color, edge, true)
	_bar(c, Rect2(Vector2(36, 22) * _k, Vector2(81, 7) * _k), _color)
	# Doluluk çizgileri: hazır = takım rengi, hazır değil = beyaz, boş = soluk
	if _team_size <= 0:
		return
	var x0 := PAD * _k
	var gap := 5.0 * _k
	var pw := ((CARD.x - PAD * 2.0 - 58.0) * _k - gap * (_team_size - 1)) / _team_size
	for i in _team_size:
		var col := Color(1, 1, 1, 0.16)
		if i < _members.size():
			col = _color if _members[i]["ready"] else Color.WHITE
		_bar(c, Rect2(x0 + i * (pw + gap), 113.0 * _k, pw, 6.0 * _k), col)


## Dolu çubuk: kart eğik olduğu için draw_rect kenarı basamak yapıyordu → kenar yumuşatmalı çizgi
func _bar(c: Control, r: Rect2, col: Color) -> void:
	if r.size.x >= r.size.y:
		var y := r.get_center().y
		c.draw_line(Vector2(r.position.x, y), Vector2(r.end.x, y), col, r.size.y, true)
	else:
		var x := r.get_center().x
		c.draw_line(Vector2(x, r.position.y), Vector2(x, r.end.y), col, r.size.x, true)


## Oyundaki kartın dış çizgisi: sağ üst büyük kesik, diğer köşeler küçük pah
static func card_outline(sz: Vector2, edge: float) -> PackedVector2Array:
	var e := edge * 0.5
	var a := minf(sz.x, sz.y) * 0.082
	var b := minf(sz.x, sz.y) * 0.2
	var r := sz - Vector2(e, e)
	return PackedVector2Array([Vector2(a + e, e), Vector2(r.x - b, e), Vector2(r.x, e + b), Vector2(r.x, r.y - a),
		Vector2(r.x - a, r.y), Vector2(a + e, r.y), Vector2(e, r.y - a), Vector2(e, a + e)])


func _slot_shape(sz: Vector2, inset: float) -> PackedVector2Array:
	var tr_cut := 12.0 * _k
	var bl_cut := 10.0 * _k
	var r := sz - Vector2(inset, inset)
	return PackedVector2Array([Vector2(inset, inset), Vector2(r.x - tr_cut, inset), Vector2(r.x, inset + tr_cut), r,
		Vector2(inset + bl_cut, r.y), Vector2(inset, r.y - bl_cut)])


func _draw_filled(s: Control, is_ready: bool, me: bool) -> void:
	var bw := maxf(1.0, (2.0 if me else 1.0) * _k)
	var pts := _slot_shape(s.size, bw * 0.5)
	var cols := PackedColorArray()
	for p in pts:
		var t := lerpf(0.30, 0.11, p.x / s.size.x)
		cols.append(SLOT_BG.lerp(Color(_color, 0.95), t) if is_ready else SLOT_BG)
	s.draw_polygon(pts, cols)
	var line := Color(1, 1, 1, 0.24)
	if me:
		line = _color if is_ready else Color.WHITE
	elif is_ready:
		line = Color(_color, 0.6)
	var closed := pts.duplicate()
	closed.append(pts[0])
	closed.append(pts[1])
	s.draw_polyline(closed, line, bw, true)
	var pin := _color if is_ready else Color.WHITE
	var pr := Rect2(Vector2(12, 9) * _k, Vector2(4, 36) * _k)
	if is_ready:
		_bar(s, pr.grow(3.0 * _k), Color(pin, 0.2))
	_bar(s, pr, pin)


func _draw_empty(s: Control) -> void:
	var lit: bool = s.get_meta("lit")
	var r := Rect2(Vector2.ZERO, s.size).grow(-0.5)
	s.draw_rect(r, Color(_color, 0.2) if lit else Color(0.02, 0.027, 0.043, 0.46))
	if lit:
		s.draw_rect(r, _color, false, maxf(1.0, _k))
		return
	var col := Color(1, 1, 1, 0.2)
	var p := [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]
	for i in 4:
		s.draw_dashed_line(p[i], p[(i + 1) % 4], col, maxf(1.0, _k), 4.0 * _k, true, true)


# ─────────────────────────────────────────────
#  Yardımcılar
# ─────────────────────────────────────────────

## Yazının tasarım pikseli cinsinden genişliği (kırpılmasın diye 1 px pay)
func _text_width(text: String, fs: int) -> float:
	return _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, roundi(fs * _k)).x / _k + 2.0


func _label(parent: Control, r: Rect2, fs: int, col: Color, font: Font) -> Label:
	var l := UITheme.label("", roundi(fs * _k), col, font)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.clip_text = true
	parent.add_child(l)
	l.position = r.position * _k
	l.size = r.size * _k
	return l


func _button(parent: Control, r: Rect2, text: String, fs: int, border_a: float) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_override("font", _font)
	b.add_theme_font_size_override("font_size", roundi(fs * _k))
	b.add_theme_color_override("font_color", UITheme.TEXT_DIM)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_stylebox_override("normal", UITheme.style(Color(1, 1, 1, 0.05 if border_a > 0.0 else 0.0), 3, Color(1, 1, 1, border_a), 1, 0, 0))
	b.add_theme_stylebox_override("hover", UITheme.style(Color(1, 1, 1, 0.16), 3, Color(1, 1, 1, 0.9), 1, 0, 0))
	b.add_theme_stylebox_override("pressed", UITheme.style(Color(1, 1, 1, 0.1), 3, Color(1, 1, 1, 0.9), 1, 0, 0))
	parent.add_child(b)
	b.position = r.position * _k
	b.size = r.size * _k
	return b
