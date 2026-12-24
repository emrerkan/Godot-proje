## TimedScoreBar.gd
## Süreli maçın süre + skor göstergesi (kullanıcı seçimi: UI-Design/ust_skor_cubugu_tasarimlari.html, Takımlı B + Herkes tek D).
##   Takımlı   : üst ortada eğik şerit; süre ortada, solda mavi/kırmızı, sağda yeşil/sarı; kendi takımının altında beyaz çizgi.
##   Herkes tek: süre üst ortada, ilk üç oyuncu sol üstte alt alta (`solo_list` — HUD köşeye ayrıca ekler).
##               Yerel oyuncu ilk üçte değilse GÖSTERİLMEZ (kullanıcı).
## Skorlar sinyal yerine POLL_TIME aralıkla okunur → host migration / geç senkron da kendiliğinden yakalanır. Oyun mantığına dokunmaz.

extends VBoxContainer

const POLL_TIME := 0.15
const TOP_COUNT := 3
const PULSE_SCALE := 1.35


## Takım parçası: takım renginde eğik plaka (`lean` +1 = "/", -1 = ters); mine = altında beyaz çizgi
class Segment extends Control:
	const SKEW := 7.0   # üst kenar +7, alt kenar -7 px kayar (~14°)
	var color := Color.WHITE
	var lean := 1.0:
		set(v):
			if lean != v:
				lean = v
				queue_redraw()
	var mine := false:
		set(v):
			if mine != v:
				mine = v
				queue_redraw()

	func _edge(y: float) -> float:
		return lean * lerpf(SKEW, -SKEW, y / size.y)

	func _strip(y0: float, y1: float, c0: Color, c1: Color) -> void:
		var a := _edge(y0)
		var b := _edge(y1)
		draw_polygon(PackedVector2Array([Vector2(a, y0), Vector2(size.x + a, y0), Vector2(size.x + b, y1), Vector2(b, y1)]),
			PackedColorArray([c0, c0, c1, c1]))

	func _draw() -> void:
		var top := UITheme.BG.lerp(color, 0.12)
		var bottom := UITheme.BG.lerp(color, 0.42)
		_strip(0.0, size.y, Color(top, 0.76), Color(bottom, 0.84))
		_strip(0.0, 3.0, color, color)
		if mine:
			_strip(size.y + 6.0, size.y + 9.0, Color.WHITE, Color.WHITE)


## Süre plakası: aşağı doğru daralan yamuk, takım parçalarından aşağı sarkar
class ClockPlate extends Control:
	func _draw() -> void:
		draw_colored_polygon(PackedVector2Array([Vector2.ZERO, Vector2(size.x, 0), Vector2(size.x - 18.0, size.y), Vector2(18.0, size.y)]),
			Color(UITheme.BG, 0.88))


var _team_row: HBoxContainer
var _left: HBoxContainer
var _right: HBoxContainer
var _team_time: Label
var _solo_chip: PanelContainer
var _solo_time: Label
var solo_list: VBoxContainer         # sol üst liste — HUD _root'a ekler
var _teams: Array[Dictionary] = []   # takım id -> {root, num, score}
var _slots: Array[Dictionary] = []   # {root, rank, name, num}
var _last_kills: Dictionary = {}     # peer_id -> öldürme (artınca sayı büyüyüp iner)
var _poll := 0.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	_build_teams()
	_build_solo()


func _build_teams() -> void:
	_team_row = HBoxContainer.new()
	_team_row.add_theme_constant_override("separation", 0)
	add_child(_team_row)
	_left = _make_side(BoxContainer.ALIGNMENT_END)
	_right = _make_side(BoxContainer.ALIGNMENT_BEGIN)
	var plate := ClockPlate.new()
	plate.custom_minimum_size = Vector2(178, 74)
	_team_time = _make_time(42)
	_team_time.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	plate.add_child(_team_time)
	_team_row.add_child(_left)
	_team_row.add_child(plate)
	_team_row.add_child(_right)
	for t in TeamManager.TEAM_COLORS.size():
		_teams.append(_make_team(t))


## İki yan eşit genişler → süre, takım sayısından bağımsız hep tam ortada
func _make_side(align: BoxContainer.AlignmentMode) -> HBoxContainer:
	var side := HBoxContainer.new()
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	side.alignment = align
	side.add_theme_constant_override("separation", 3)
	return side


func _make_time(font_size: int) -> Label:
	var lbl := UITheme.label("0:00", font_size, UITheme.TEXT, UITheme.font_regular)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	return lbl


func _make_team(t: int) -> Dictionary:
	var root := Segment.new()
	root.color = TeamManager.get_color(t)
	root.custom_minimum_size = Vector2(112, 58)
	root.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var num := UITheme.label("0", 34, UITheme.TEXT, UITheme.font_regular)
	num.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	num.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	num.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(num)
	return {"root": root, "num": num, "score": 0}


func _build_solo() -> void:
	_solo_chip = PanelContainer.new()
	_solo_chip.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_solo_chip.add_theme_stylebox_override("panel", _glass(false, 24, 5))
	add_child(_solo_chip)
	_solo_time = _make_time(34)
	_solo_time.custom_minimum_size.x = 84
	_solo_chip.add_child(_solo_time)
	solo_list = VBoxContainer.new()
	solo_list.visible = false
	solo_list.custom_minimum_size.x = 290
	solo_list.mouse_filter = Control.MOUSE_FILTER_IGNORE
	solo_list.add_theme_constant_override("separation", 6)
	for i in TOP_COUNT:
		var first := i == 0   # birinci biraz büyük
		var box := PanelContainer.new()
		box.custom_minimum_size.y = 58 if first else 46
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		solo_list.add_child(box)
		var hb := HBoxContainer.new()
		hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hb.add_theme_constant_override("separation", 12)
		box.add_child(hb)
		var rank := UITheme.label("", 17, UITheme.TEXT_DIM, UITheme.font_regular)
		var nm := UITheme.label("", 23 if first else 20, UITheme.TEXT, UITheme.font_regular)
		nm.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED   # oyuncu adı
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nm.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		nm.clip_text = true
		var num := UITheme.label("", 36 if first else 27, UITheme.TEXT, UITheme.font_regular)
		for lbl: Label in [rank, nm, num]:
			lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			hb.add_child(lbl)
		_slots.append({"root": box, "rank": rank, "name": nm, "num": num})


func _glass(mine: bool, margin_h: float, margin_v: float) -> StyleBoxFlat:
	var border := UITheme.FRAME if mine else Color(1, 1, 1, 0.2)
	return UITheme.style(Color(UITheme.BG, 0.66), 8, border, 2 if mine else 1, margin_h, margin_v)


func set_shown(on: bool) -> void:
	visible = on
	solo_list.visible = on and GameManager.is_deathmatch()


## HUD her kare çağırır (sadece süreli maç sürerken)
func update_bar(delta: float, time_left: float) -> void:
	var solo := GameManager.is_deathmatch()
	_solo_chip.visible = solo
	_team_row.visible = not solo
	var lbl := _solo_time if solo else _team_time
	var secs := ceili(maxf(time_left, 0.0))
	lbl.text = "%d:%02d" % [secs / 60, secs % 60]
	var col := UITheme.TEXT
	var alpha := 1.0
	if time_left <= 10.0:
		col = UITheme.DANGER
		alpha = 0.85 + 0.15 * sin(Time.get_ticks_msec() / 120.0)
	elif time_left <= 60.0:
		col = UITheme.ACCENT
	lbl.add_theme_color_override("font_color", col)
	lbl.modulate.a = alpha

	_poll -= delta
	if _poll > 0.0:
		return
	_poll = POLL_TIME
	if solo:
		_refresh_solo()
	else:
		_refresh_teams()


func _refresh_teams() -> void:
	# Sadece oyuncusu olan takımlar; sıra sabit, ilk yarı solda (4 takımda mavi+kırmızı | yeşil+sarı)
	var playing: Array[int] = []
	for t in _teams.size():
		for pid in NetworkManager.players:
			if int(NetworkManager.players[pid].get("team_id", -1)) == t:
				playing.append(t)
				break
	var left_count := ceili(playing.size() / 2.0)
	var local: Dictionary = NetworkManager.players.get(NetworkManager.get_local_id(), {})
	var my_team := int(local.get("team_id", -1))
	for t in _teams.size():
		var d := _teams[t]
		var root: Segment = d["root"]
		var idx := playing.find(t)
		root.visible = idx >= 0
		if idx < 0:
			continue
		var side := _left if idx < left_count else _right
		if root.get_parent() != side:
			if root.get_parent() != null:
				root.get_parent().remove_child(root)
			side.add_child(root)
			for k in playing:   # aynı yandaki sıra hep takım sırası
				var r: Control = _teams[k]["root"]
				if r.get_parent() == side:
					side.move_child(r, -1)
		root.lean = 1.0 if side == _left else -1.0
		root.mine = t == my_team
		var score := int(TeamManager.scores.get(t, 0))
		var num: Label = d["num"]
		num.text = str(score)
		if score > int(d["score"]):
			_pulse(num)
		d["score"] = score


func _refresh_solo() -> void:
	var rows := GameManager.get_deathmatch_ranking()
	var local_id := NetworkManager.get_local_id()
	for i in _slots.size():
		var slot := _slots[i]
		var box: PanelContainer = slot["root"]
		box.visible = i < rows.size()
		if not box.visible:
			continue
		var r := rows[i]
		var pid := int(r["peer_id"])
		(slot["rank"] as Label).text = str(r["rank"])
		(slot["name"] as Label).text = String(r["name"])
		var num: Label = slot["num"]
		num.text = str(r["kills"])
		if int(r["kills"]) > int(_last_kills.get(pid, r["kills"])):
			_pulse(num)
		var mine := pid == local_id
		if not box.has_meta("mine") or bool(box.get_meta("mine")) != mine:
			box.set_meta("mine", mine)
			box.add_theme_stylebox_override("panel", _glass(mine, 16, 2))
	for r in rows:
		_last_kills[int(r["peer_id"])] = int(r["kills"])


## Sayı artınca kısa büyüyüp inme
func _pulse(num: Label) -> void:
	num.pivot_offset = num.size * 0.5
	var tw := num.create_tween()
	tw.tween_property(num, "scale", Vector2.ONE * PULSE_SCALE, 0.12)
	tw.tween_property(num, "scale", Vector2.ONE, 0.25)
