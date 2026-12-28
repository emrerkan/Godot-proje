## Scoreboard.gd — TAB skor tablosu (HUD kurar; sınıf adı YOK, HUD preload eder).
## Kullanıcının seçtiği "C" tasarımları (UI-Design/arayuz_once_sonra_ve_skor_tablosu.html):
##   Takım modu    = yatay takım şeritleri (büyük skor + lidere göre çubuk + oyuncu hücreleri)
##   Bireysel mod  = yalnız ilk 5 + ilk 5'te değilse yerel oyuncunun satırı
## Kurallar (kullanıcı): takım sırası SABİT (lobi sırası), KALIN yazı yok, rakip takımın karakteri gizli,
## kart taşıyıcısı yalnız kendi takımında görünür, emoji yok.

extends Control

const TEAM_SIZE := Vector2(1320, 610)
const TEAM_CENTER_Y := 483.0        # 1080'de kutu merkezi: üstte süre çipine, altta minimap'e değmez
const SOLO_SIZE := Vector2(1076, 432)
const BAND_HEIGHT := 107.0
const BAND_GAP := 11
const TEAM_SLOTS := 5               # şerit başına hücre (oyuncu azsa kalanlar boş, genişlik değişmez)
const TOP_COUNT := 5
const SOLO_COLS: Array[float] = [80.0, 0.0, 200.0, 90.0, 90.0, 120.0]   # sıra, oyuncu (esner), karakter, K, Ö, ping
const PING_BAD := 150               # ms — bundan yüksek gecikme kırmızı

var _panel: PanelContainer
var _title: Label
var _line: ColorRect
var _sub: Label
var _body: VBoxContainer
var _title_font: FontVariation
var _caps_font: FontVariation
var _dirty := false


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false


func _ready() -> void:
	_title_font = FontVariation.new()
	_title_font.base_font = UITheme.font_regular
	_title_font.spacing_glyph = 5
	_caps_font = FontVariation.new()
	_caps_font.base_font = UITheme.font_regular
	_caps_font.spacing_glyph = 2

	_panel = PanelContainer.new()
	_panel.clip_contents = true
	var st := UITheme.style(Color(UITheme.SURFACE, 0.9), 10, UITheme.BORDER, 1, 20, 16)
	st.shadow_color = Color(0, 0, 0, 0.5)
	st.shadow_size = 30
	_panel.add_theme_stylebox_override("panel", st)
	add_child(_panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 0)
	_panel.add_child(box)
	_title = UITheme.label("SKOR TABLOSU", 25, UITheme.TEXT, _title_font)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_title)
	box.add_child(_gap(4))
	_line = ColorRect.new()
	_line.color = Color(1, 1, 1, 0.6)
	_line.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	box.add_child(_line)
	box.add_child(_gap(8))
	_sub = UITheme.label("", 17, UITheme.TEXT_DIM, UITheme.font_regular)
	_sub.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED   # metin refresh'te tr() ile kurulur
	_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_sub)
	box.add_child(_gap(10))
	_body = VBoxContainer.new()
	box.add_child(_body)

	# Açıkken veri değişirse yenile (skor RPC'si kill bildiriminden sonra gelebilir)
	GameManager.kill_happened.connect(func(_k: int, _v: int, _m: int) -> void: _queue_refresh())
	GameManager.cards_changed.connect(_queue_refresh)
	TeamManager.score_updated.connect(func(_t: int, _s: int) -> void: _queue_refresh())
	NetworkManager.player_list_updated.connect(_queue_refresh)
	NetworkManager.pings_updated.connect(_queue_refresh)


func set_open(on: bool) -> void:
	visible = on
	if on:
		refresh()


func _queue_refresh() -> void:
	if not visible or _dirty:
		return
	_dirty = true
	_flush.call_deferred()


func _flush() -> void:
	_dirty = false
	if visible:
		refresh()


func refresh() -> void:
	for child in _body.get_children():
		_body.remove_child(child)
		child.queue_free()
	_line.custom_minimum_size = Vector2(_title.get_minimum_size().x + 48.0, 1)
	if GameManager.is_deathmatch():
		_place(SOLO_SIZE, 0.0)
		_build_solo()
	else:
		_build_team()
	_ignore_mouse(self)


## Kutuyu ekran ortasına göre yerleştir (y_off: merkezden kayma)
func _place(box_size: Vector2, y_off: float) -> void:
	_panel.set_anchors_preset(Control.PRESET_CENTER)
	_panel.offset_left = -box_size.x * 0.5
	_panel.offset_right = box_size.x * 0.5
	_panel.offset_top = -box_size.y * 0.5 + y_off
	_panel.offset_bottom = box_size.y * 0.5 + y_off


# ─────────────────────────────────────────────
#  Takım modu
# ─────────────────────────────────────────────

func _build_team() -> void:
	var local_team: int = int(NetworkManager.players.get(NetworkManager.get_local_id(), {}).get("team_id", -1))
	var teams: Dictionary = {}   # takım → Array[int] oyuncular
	for pid: int in NetworkManager.players:
		var tid: int = int(NetworkManager.players[pid].get("team_id", -1))
		if tid < 0:
			continue
		if not teams.has(tid):
			teams[tid] = []
		teams[tid].append(pid)
	var ids: Array = teams.keys()
	ids.sort()   # SABİT lobi sırası — skora göre yer değişmez

	var best := 0
	for tid: int in ids:
		best = maxi(best, _score(tid))
	var leaders: Array[int] = []
	for tid: int in ids:
		if _score(tid) == best:
			leaders.append(tid)

	var timed := GameManager.is_timed_match()
	_sub.text = _team_summary(local_team, best, leaders, timed)
	# 4 takımda tasarımdaki boy; daha az takımda altta boşluk kalmasın
	var missing := maxi(4 - ids.size(), 0)
	_place(TEAM_SIZE - Vector2(0, missing * (BAND_HEIGHT + BAND_GAP)), TEAM_CENTER_Y - 540.0)

	_body.add_theme_constant_override("separation", BAND_GAP)
	for tid: int in ids:
		_body.add_child(_make_band(tid, teams[tid], tid == local_team, best, leaders, timed))
	var foot := UITheme.label("Sayılar: öldürme / ölüm", 15, UITheme.TEXT_DIM, UITheme.font_regular)
	foot.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_body.add_child(foot)


func _score(tid: int) -> int:
	return int(TeamManager.scores.get(tid, 0))


func _team_summary(local_team: int, best: int, leaders: Array[int], timed: bool) -> String:
	if not timed:
		return tr("Takımında %d / %d kart var") % [GameManager.get_team_cards(local_team), GameManager.get_card_total()]
	if leaders.has(local_team):
		return tr("Takımın önde") if leaders.size() == 1 else tr("Liderlik berabere")
	var diff := best - _score(local_team)
	if leaders.size() == 1:
		return tr("%s takım önde, takımın %d öldürme geride") % [tr(TeamManager.get_team_name(leaders[0])), diff]
	return tr("Takımın %d öldürme geride") % diff


func _make_band(tid: int, peers: Array, own: bool, best: int, leaders: Array[int], timed: bool) -> Control:
	var col: Color = TeamManager.get_color(tid)
	var band := PanelContainer.new()
	band.custom_minimum_size = Vector2(0, BAND_HEIGHT)
	var bs := _left_style(Color(1, 1, 1, 0.1 if own else 0.045), col, 3, 0, 0)
	bs.content_margin_left = 3
	band.add_theme_stylebox_override("panel", bs)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 0)
	band.add_child(row)

	# Sol: takım adı + durum + büyük skor + lidere göre çubuk
	var left := MarginContainer.new()
	left.custom_minimum_size = Vector2(270, 0)
	for m: Array in [["margin_left", 18], ["margin_right", 18], ["margin_top", 8], ["margin_bottom", 12]]:
		left.add_theme_constant_override(m[0], m[1])
	row.add_child(left)
	var lv := VBoxContainer.new()
	lv.alignment = BoxContainer.ALIGNMENT_CENTER
	lv.add_theme_constant_override("separation", 6)
	left.add_child(lv)
	var top := HBoxContainer.new()
	lv.add_child(top)
	var names := VBoxContainer.new()
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	names.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	names.add_theme_constant_override("separation", 2)
	top.add_child(names)
	names.add_child(_text(UITheme.team_tag(tid), 21, col, _caps_font))
	var state := tr("öldürme")
	if timed:
		if leaders.has(tid):
			state = tr("Lider") if leaders.size() == 1 else tr("Berabere")
		else:
			state = tr("%d geride") % (best - _score(tid))
	names.add_child(_text(state, 16, UITheme.TEXT_DIM))
	var score := UITheme.label(str(_score(tid)), 48, UITheme.TEXT, UITheme.font_regular)
	score.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(score)
	if timed:
		var bar := ColorRect.new()
		bar.color = Color(1, 1, 1, 0.14)
		bar.custom_minimum_size = Vector2(0, 6)
		var fill := ColorRect.new()
		fill.color = col
		fill.anchor_bottom = 1.0
		fill.anchor_right = float(_score(tid)) / best if best > 0 else 0.0
		bar.add_child(fill)
		lv.add_child(bar)

	# Sağ: oyuncu hücreleri (öldürmeye göre, eşitse az ölen önde)
	var cells := HBoxContainer.new()
	cells.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cells.add_theme_constant_override("separation", 8)
	var cm := MarginContainer.new()
	cm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for m: Array in [["margin_left", 4], ["margin_right", 12], ["margin_top", 9], ["margin_bottom", 9]]:
		cm.add_theme_constant_override(m[0], m[1])
	cm.add_child(cells)
	row.add_child(cm)
	peers.sort_custom(func(a: int, b: int) -> bool:
		var sa := _stats(a)
		var sb := _stats(b)
		if sa.x != sb.x:
			return sa.x > sb.x
		return sa.y < sb.y if sa.y != sb.y else a < b)
	for i in maxi(TEAM_SLOTS, peers.size()):
		if i < peers.size():
			cells.add_child(_make_cell(peers[i], own))
		else:
			var empty := Control.new()
			empty.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			cells.add_child(empty)
	return band


func _make_cell(pid: int, own: bool) -> Control:
	var data: Dictionary = NetworkManager.players[pid]
	var is_me := pid == NetworkManager.get_local_id()
	var st := _stats(pid)
	var col := UITheme.TEXT_DIM if NetworkManager.is_bot(pid) else UITheme.TEXT
	var cell := PanelContainer.new()
	cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var cs := _left_style(Color(1, 1, 1, 0.15 if is_me else 0.0), Color.WHITE if is_me else Color(1, 1, 1, 0.13), 2 if is_me else 1, 12, 4)
	cell.add_theme_stylebox_override("panel", cs)
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 0)
	cell.add_child(v)
	v.add_child(_name_row(pid, String(data.get("name", "???")), is_me, own, 19, col))
	# Rakip takımın karakteri gizli — satır yine yer kaplar, sayılar aynı hizada kalır
	v.add_child(_text(String(data.get("character", "")) if own else " ", 16, UITheme.TEXT_DIM))
	var kd := HBoxContainer.new()
	kd.add_theme_constant_override("separation", 6)
	kd.add_child(UITheme.label(str(st.x), 22, col, UITheme.font_regular))
	var d := UITheme.label("/ %d" % st.y, 19, UITheme.TEXT_DIM, UITheme.font_regular)
	d.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	kd.add_child(d)
	var ping := _text(_ping_text(pid), 15, _ping_color(pid))
	ping.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ping.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ping.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	kd.add_child(ping)
	v.add_child(kd)
	return cell


# ─────────────────────────────────────────────
#  Bireysel mod (ölüm maçı)
# ─────────────────────────────────────────────

func _build_solo() -> void:
	_body.add_theme_constant_override("separation", 0)
	var rows := GameManager.get_deathmatch_ranking()
	var local_id := NetworkManager.get_local_id()
	var my_i := -1
	for i in rows.size():
		if int(rows[i]["peer_id"]) == local_id:
			my_i = i
	_sub.text = _solo_summary(rows, my_i)

	_body.add_child(_solo_row(["SIRA", "OYUNCU", "KARAKTER", "K", "Ö", "PING"], 28.0, 15, UITheme.TEXT_DIM, _caps_font))
	for i in mini(TOP_COUNT, rows.size()):
		_body.add_child(_player_row(rows[i], local_id))
	if my_i >= TOP_COUNT:
		_body.add_child(_gap(9))
		var sep := ColorRect.new()
		sep.color = Color(1, 1, 1, 0.35)
		sep.custom_minimum_size = Vector2(0, 1)
		_body.add_child(sep)
		_body.add_child(_gap(9))
		_body.add_child(_player_row(rows[my_i], local_id))
	elif rows.size() > TOP_COUNT:
		_body.add_child(_gap(20))
		var more := _text(tr("Diğer %d oyuncu gösterilmez") % (rows.size() - TOP_COUNT), 15, UITheme.TEXT_DIM)
		more.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_body.add_child(more)


func _solo_summary(rows: Array[Dictionary], my_i: int) -> String:
	if my_i < 0:
		return ""
	var rank := int(rows[my_i]["rank"])
	# Kartlı ölüm maçını öldürme değil kart kazandırır → lider/fark yazılmaz
	if not GameManager.is_timed_match():
		return tr("%d oyuncu içinde %d. sıradasın") % [rows.size(), rank]
	if rank == 1:
		return tr("%d oyuncu içinde lidersin") % rows.size()
	var diff := int(rows[0]["kills"]) - int(rows[my_i]["kills"])
	if diff == 0:
		return tr("%d oyuncu içinde %d. sıradasın, liderle öldürmen eşit") % [rows.size(), rank]
	return tr("%d oyuncu içinde %d. sıradasın, lidere %d öldürme var") % [rows.size(), rank, diff]


func _player_row(r: Dictionary, local_id: int) -> Control:
	var pid := int(r["peer_id"])
	return _solo_row([str(int(r["rank"])), String(r["name"]), String(r["character"]), str(int(r["kills"])), str(int(r["deaths"])), _ping_text(pid)],
		44.0, 23, UITheme.TEXT_DIM if NetworkManager.is_bot(pid) else UITheme.TEXT, UITheme.font_regular, pid, pid == local_id)


## pid < 0 → sütun başlığı
func _solo_row(texts: Array[String], height: float, font_size: int, col: Color, font: Font, pid := -1, is_me := false) -> Control:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(0, height)
	var ps := _left_style(Color(1, 1, 1, 0.15 if is_me else 0.0), Color.WHITE, 2 if is_me else 0, 10, 0)
	panel.add_theme_stylebox_override("panel", ps)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 0)
	panel.add_child(row)
	for i in texts.size():
		var c: Control
		if i == 1 and pid >= 0:
			c = _name_row(pid, texts[i], is_me, is_me, font_size, col)
		else:
			var small := pid >= 0 and (i == 0 or i == 2 or i == 5)
			var small_col := _ping_color(pid) if i == 5 else UITheme.TEXT_DIM
			var lbl := UITheme.label(texts[i], font_size - 3 if small else font_size, small_col if small else col, font)
			lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if i >= 3 else HORIZONTAL_ALIGNMENT_LEFT
			c = lbl
		c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		if i == 1:
			c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		else:
			c.custom_minimum_size.x = SOLO_COLS[i]
		row.add_child(c)
	return panel


# ─────────────────────────────────────────────
#  Ortak parçalar
# ─────────────────────────────────────────────

## x = öldürme, y = ölüm
func _stats(pid: int) -> Vector2i:
	var st: Dictionary = GameManager.player_stats.get(pid, {})
	return Vector2i(int(st.get("kills", 0)), int(st.get("deaths", 0)))


## Gecikme metni: "48 ms"; oda sahibi "Host" (sunucu kendi bilgisayarı), bot boş, henüz ölçülmediyse "-"
func _ping_text(pid: int) -> String:
	if NetworkManager.is_bot(pid):
		return ""
	if pid == 1:
		return "Host"
	var ms: int = NetworkManager.get_ping(pid)
	return "%d ms" % ms if ms >= 0 else "-"


func _ping_color(pid: int) -> Color:
	return UITheme.DANGER if NetworkManager.get_ping(pid) > PING_BAD else UITheme.TEXT_DIM


## [kart ikonu] Ad (Sen) — kart yalnız show_card (kendi takımı / kendisi) ise
func _name_row(pid: int, pname: String, is_me: bool, show_card: bool, font_size: int, col: Color) -> Control:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	if show_card and GameManager.is_card_carrier(pid):
		var card := Panel.new()
		card.custom_minimum_size = Vector2(9, 14)
		card.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		card.add_theme_stylebox_override("panel", UITheme.style(Color(1, 1, 1, 0.95), 2))
		h.add_child(card)
	var lbl := _text((tr("%s (Sen)") % pname) if is_me else pname, font_size, col)
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	h.add_child(lbl)
	return h


## Çevrilmiş ya da oyuncudan gelen metin (otomatik çeviri kapalı)
func _text(text: String, font_size: int, col: Color, font: Font = UITheme.font_regular) -> Label:
	var lbl := UITheme.label(text, font_size, col, font)
	lbl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	return lbl


## Düz zemin + yalnız sol kenar çizgisi
func _left_style(bg: Color, line_col: Color, width: int, margin_h: float, margin_v: float) -> StyleBoxFlat:
	var s := UITheme.style(bg, 0, Color.TRANSPARENT, 0, margin_h, margin_v)
	s.border_color = line_col
	s.border_width_left = width
	return s


func _gap(h: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	return c


func _ignore_mouse(node: Node) -> void:
	if node is Control:
		(node as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child in node.get_children():
		_ignore_mouse(child)
