## KillNotice.gd — Öldürünce ekranın orta altında beliren taktik kill kartı (HUD kurar).
## Akış:
##  1. Alt kenardan Tactical Dark "Sis & Cam" pahlı erişim kartı büyüyerek orta-alta çıkar.
##  2. Öldürülen oyuncunun adı kartın içine el yazısı animasyonuyla (satır satır + kalem ucu + kıvılcım) yazılır.
##  3. Kart küçülerek ekranın alt orta kısmına iskambil yelpazesi şeklinde yerleşir (hover yok).
## Sınıf adı YOK — HUD preload eder.

extends Control

const SFX := preload("res://scenes/audio/Sfx.gd")

# ── Kart Ölçüleri & Renk Paleti (Card.gd / MenuCards3D.gd ile birebir) ──
const CARD_W := 170.0
const CARD_H := 244.0
const CHAMFER := 14.0
const CHAMFER_TR := 38.0

const COL_GLASS := Color(0.055, 0.068, 0.085, 0.88)
const COL_AMBER := Color(1.0, 0.68, 0.25, 0.96)
const COL_AMBER_GLOW := Color(1.0, 0.68, 0.25, 0.30)
const COL_AMBER_SOFT := Color(1.0, 0.72, 0.32, 0.72)
const COL_TEXT_INK := Color(1.0, 0.965, 0.91, 1.0)
const COL_TEXT_GLOW := Color(1.0, 0.68, 0.25, 0.45)
const COL_SPARK_HOT := Color(1.0, 0.96, 0.86, 1.0)

# ── Animasyon Zamanlamaları & Ölçekler ──
const HERO_START_Y := 116.0
const HERO_START_SCALE := 0.37
const HERO_PEAK_Y := -130.0
const HERO_PEAK_SCALE := 0.76
const HERO_HOLD_Y := -118.0
const HERO_HOLD_SCALE := 0.71

const RISE_PEAK_TIME := 0.19
const RISE_SETTLE_TIME := 0.08
const UNDERLINE_TIME := 0.14
const READ_HOLD_TIME := 0.20
const DOCK_MOVE_TIME := 0.30

const DOCK_SCALE := 0.40
const DOCK_BOTTOM := 18.0
const MAX_VISIBLE_CARDS := 7
const EDGE_FLASH_DURATION := 0.22

static var _hand_font: Font = null

var _fx: Control
var _cards_layer: Control

var _settled_cards: Array[Control] = []
var _queue: Array[String] = []
var _is_animating := false
var _kill_counter := 0
var _run_gen := 0

var _edge_flash_t := 99.0
var _sparks: Array[Dictionary] = []
var _pen_active := false
var _pen_global_pos := Vector2.ZERO
var _rng := RandomNumberGenerator.new()


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rng.randomize()
	_ensure_hand_font()

	_fx = Control.new()
	_fx.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fx.z_index = 60
	_fx.draw.connect(_draw_fx)
	add_child(_fx)

	_cards_layer = Control.new()
	_cards_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_cards_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_cards_layer)

	resized.connect(_layout_settled_cards_immediate)
	set_process(false)


static func _ensure_hand_font() -> void:
	if _hand_font != null:
		return
	var sf := SystemFont.new()
	sf.font_names = PackedStringArray([
		"Segoe Script",
		"Ink Free",
		"Segoe Print",
		"Gabriola",
		"Bradley Hand",
		"Comic Sans MS",
		"cursive",
	])
	sf.font_weight = 700
	sf.hinting = TextServer.HINTING_NORMAL
	if UITheme.font_regular != null:
		sf.fallbacks = [UITheme.font_regular]
	_hand_font = sf


## Yeni kill bildirimi kuyruğa alınır ve sırayla oynatılır.
func show_kill(victim_name: String) -> void:
	var clean := victim_name.strip_edges()
	if clean.is_empty():
		clean = tr("HEDEF")
	_queue.append(clean)
	_process_queue()


## Maç/raunt başında veya oyuncu ölünce biriken kill kartlarını temizler.
func clear_cards(animated: bool = false) -> void:
	_run_gen += 1
	_queue.clear()
	_is_animating = false
	_kill_counter = 0
	_sparks.clear()
	_edge_flash_t = 99.0
	_pen_active = false
	var old_cards := _cards_layer.get_children()
	_settled_cards.clear()
	for c: Node in old_cards:
		if not is_instance_valid(c):
			continue
		if animated and c is Control:
			var ctrl := c as Control
			var tw := create_tween()
			tw.set_parallel(true)
			tw.tween_property(ctrl, "modulate:a", 0.0, 0.24)
			tw.tween_property(ctrl, "position:y", ctrl.position.y + 42.0, 0.24)\
				.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
			tw.chain().tween_callback(ctrl.queue_free)
		else:
			c.queue_free()
	_fx.queue_redraw()
	set_process(false)


func _process_queue() -> void:
	if _is_animating or _queue.is_empty():
		return
	var next_name: String = _queue.pop_front()
	_animate_kill_card(next_name, _run_gen)


func _animate_kill_card(victim_name: String, gen: int) -> void:
	_is_animating = true
	_kill_counter += 1

	_edge_flash_t = 0.0
	set_process(true)
	_fx.queue_redraw()

	var card := _KillCard.new()
	card.setup(victim_name, _kill_counter, _hand_font)
	card.z_index = 50
	_cards_layer.add_child(card)

	var fast := 0.68 if not _queue.is_empty() else 1.0
	var base_x := size.x * 0.5 - CARD_W * 0.5
	var base_y := size.y - CARD_H

	# Başlangıç: alt kenarın altında küçük ve hafif eğik
	card.position = Vector2(base_x, base_y + HERO_START_Y)
	card.scale = Vector2.ONE * HERO_START_SCALE
	card.rotation = deg_to_rad(-5.0)
	card.modulate.a = 0.0

	# AŞAMA 1: Alt taraftan büyüyerek ekranın orta-altına çıkış + cam parlama geçişi
	SFX.play_ui(get_tree(), "kill_card_pop", -6.0, _rng.randf_range(0.96, 1.05))
	var rise_tw := create_tween()
	rise_tw.set_parallel(true)
	rise_tw.tween_property(card, "position", Vector2(base_x, base_y + HERO_PEAK_Y), RISE_PEAK_TIME * fast)\
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	rise_tw.tween_property(card, "scale", Vector2.ONE * HERO_PEAK_SCALE, RISE_PEAK_TIME * fast)\
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	rise_tw.tween_property(card, "rotation", deg_to_rad(1.2), RISE_PEAK_TIME * fast)\
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	rise_tw.tween_property(card, "modulate:a", 1.0, RISE_PEAK_TIME * 0.75 * fast)
	rise_tw.tween_method(card.set_glint, 0.0, 1.0, 0.52 * fast).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	await rise_tw.finished
	if gen != _run_gen or not is_instance_valid(card):
		return

	var settle_hero_tw := create_tween()
	settle_hero_tw.set_parallel(true)
	settle_hero_tw.tween_property(card, "position", Vector2(base_x, base_y + HERO_HOLD_Y), RISE_SETTLE_TIME * fast)\
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	settle_hero_tw.tween_property(card, "scale", Vector2.ONE * HERO_HOLD_SCALE, RISE_SETTLE_TIME * fast)\
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	settle_hero_tw.tween_property(card, "rotation", 0.0, RISE_SETTLE_TIME * fast)\
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	await settle_hero_tw.finished
	if gen != _run_gen or not is_instance_valid(card):
		return

	# AŞAMA 2: Satır satır el yazısı animasyonu + kalem ucu + kıvılcımlar
	var total_write := clampf(float(victim_name.length()) * 0.040, 0.30, 0.58) * fast
	SFX.play_ui(get_tree(), "kill_card_write", -7.0, _rng.randf_range(0.94, 1.08))
	await _animate_handwriting(card, total_write, gen)
	if gen != _run_gen or not is_instance_valid(card):
		return

	# Altına el yazısı çekiş çizgisi
	var line_tw := create_tween()
	line_tw.tween_method(card.set_underline, 0.0, 1.0, UNDERLINE_TIME * fast)\
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	await line_tw.finished
	if gen != _run_gen or not is_instance_valid(card):
		return

	# Kısa okunma beklemesi
	await get_tree().create_timer(READ_HOLD_TIME * fast).timeout
	if gen != _run_gen or not is_instance_valid(card):
		return

	# AŞAMA 3: Küçülerek ekranın alt orta kısmına iskambil yelpazesi şeklinde yerleşme
	SFX.play_ui(get_tree(), "kill_card_settle", -8.0, _rng.randf_range(0.95, 1.05))
	_settled_cards.append(card)
	_trim_overflow_cards()

	var total := _settled_cards.size()
	var target_idx := total - 1
	var target_tf := _compute_dock_transform(target_idx, total)

	# Mevcut kartlar yeni kart için yumuşakça yer açsın
	_layout_settled_cards_animated(card, DOCK_MOVE_TIME * fast)

	card.z_index = 10 + target_idx
	var dock_tw := create_tween()
	dock_tw.set_parallel(true)
	dock_tw.tween_property(card, "position", target_tf["pos"], DOCK_MOVE_TIME * fast)\
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	dock_tw.tween_property(card, "scale", Vector2.ONE * float(target_tf["scale"]), DOCK_MOVE_TIME * fast)\
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	dock_tw.tween_property(card, "rotation", float(target_tf["rot"]), DOCK_MOVE_TIME * fast)\
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	await dock_tw.finished
	if gen != _run_gen:
		return

	_is_animating = false
	_process_queue()


func _animate_handwriting(card: _KillCard, total_dur: float, gen: int) -> void:
	var line_count := card.get_line_count()
	if line_count <= 0:
		return
	var total_chars := maxi(1, card.get_total_chars())
	_pen_active = true
	set_process(true)

	for i in line_count:
		var chars := card.get_line_chars(i)
		var line_dur := maxf(0.11, total_dur * (float(chars) / float(total_chars)))
		var elapsed := 0.0
		var spark_acc := 0.0
		while elapsed < line_dur:
			if gen != _run_gen or not is_instance_valid(card):
				_pen_active = false
				return
			var dt := get_process_delta_time()
			elapsed += dt
			var p := clampf(elapsed / line_dur, 0.0, 1.0)
			var eased := 2.0 * p * p if p < 0.5 else 1.0 - pow(-2.0 * p + 2.0, 2.0) * 0.5
			_pen_global_pos = card.update_line_progress(i, eased, elapsed)
			_fx.queue_redraw()

			spark_acc += dt
			if spark_acc >= 0.045 and p > 0.05 and p < 0.96:
				spark_acc = 0.0
				_spawn_spark(_pen_global_pos)

			await get_tree().process_frame
		if gen != _run_gen or not is_instance_valid(card):
			_pen_active = false
			return
		card.finish_line(i)

	_pen_active = false
	_fx.queue_redraw()


func _trim_overflow_cards() -> void:
	while _settled_cards.size() > MAX_VISIBLE_CARDS:
		var oldest: Control = _settled_cards.pop_front()
		if is_instance_valid(oldest):
			var tw := create_tween()
			tw.set_parallel(true)
			tw.tween_property(oldest, "modulate:a", 0.0, 0.28)
			tw.tween_property(oldest, "position:y", oldest.position.y + 34.0, 0.28)\
				.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
			tw.chain().tween_callback(oldest.queue_free)


func _compute_dock_transform(index: int, total: int) -> Dictionary:
	var center_idx := float(total - 1) * 0.5
	var offset := float(index) - center_idx
	var spread_x := minf(45.0, 240.0 / maxf(float(total), 1.0))
	var x := size.x * 0.5 - CARD_W * 0.5 + offset * spread_x
	var arc_y := absf(offset) * absf(offset) * 3.1
	var y := size.y - CARD_H - (DOCK_BOTTOM - arc_y)
	var rot := deg_to_rad(offset * 6.5)
	return {"pos": Vector2(x, y), "scale": DOCK_SCALE, "rot": rot}


func _layout_settled_cards_animated(skip_card: Control, dur: float) -> void:
	var total := _settled_cards.size()
	for i in total:
		var c: Control = _settled_cards[i]
		if not is_instance_valid(c) or c == skip_card:
			continue
		var tf := _compute_dock_transform(i, total)
		c.z_index = 10 + i
		var tw := create_tween()
		tw.set_parallel(true)
		tw.tween_property(c, "position", tf["pos"], dur).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.tween_property(c, "scale", Vector2.ONE * float(tf["scale"]), dur).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.tween_property(c, "rotation", float(tf["rot"]), dur).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _layout_settled_cards_immediate() -> void:
	var total := _settled_cards.size()
	for i in total:
		var c: Control = _settled_cards[i]
		if not is_instance_valid(c):
			continue
		var tf := _compute_dock_transform(i, total)
		c.z_index = 10 + i
		c.position = tf["pos"]
		c.scale = Vector2.ONE * float(tf["scale"])
		c.rotation = float(tf["rot"])


func _spawn_spark(pos: Vector2) -> void:
	_sparks.append({
		"pos": pos,
		"vel": Vector2(_rng.randf_range(-52.0, 52.0), _rng.randf_range(-95.0, -32.0)),
		"t": 0.0,
		"life": _rng.randf_range(0.22, 0.44),
		"radius": _rng.randf_range(1.6, 3.0),
		"hot": _rng.randf() > 0.4,
	})
	set_process(true)


func _process(delta: float) -> void:
	var alive := false
	if _edge_flash_t < EDGE_FLASH_DURATION:
		_edge_flash_t += delta
		alive = true

	var i := _sparks.size() - 1
	while i >= 0:
		var sp: Dictionary = _sparks[i]
		sp["t"] = float(sp["t"]) + delta
		if float(sp["t"]) >= float(sp["life"]):
			_sparks.remove_at(i)
		else:
			var vel: Vector2 = sp["vel"]
			sp["pos"] = Vector2(sp["pos"]) + vel * delta
			sp["vel"] = vel * (1.0 - minf(1.0, delta * 3.8))
			alive = true
		i -= 1

	_fx.queue_redraw()
	if not alive and not _pen_active:
		set_process(false)


func _draw_fx() -> void:
	# 1. Alt ekran kenarında kısa kehribar parıltısı
	if _edge_flash_t < EDGE_FLASH_DURATION:
		var u := _edge_flash_t / EDGE_FLASH_DURATION
		var a := (1.0 - u) * (1.0 - u) * 0.22
		var band_h := 110.0
		var y0 := size.y - band_h
		var pts := PackedVector2Array([
			Vector2(0.0, y0), Vector2(size.x, y0),
			Vector2(size.x, size.y), Vector2(0.0, size.y),
		])
		var c0 := Color(COL_AMBER.r, COL_AMBER.g, COL_AMBER.b, 0.0)
		var c1 := Color(COL_AMBER.r, COL_AMBER.g, COL_AMBER.b, a)
		_fx.draw_polygon(pts, PackedColorArray([c0, c0, c1, c1]))

	# 2. Kalem ucundan sıçrayan sıcak kıvılcımlar
	for sp: Dictionary in _sparks:
		var u := float(sp["t"]) / float(sp["life"])
		var a := (1.0 - u) * 0.95
		var r := float(sp["radius"]) * (1.0 - u * 0.65)
		var pos: Vector2 = sp["pos"]
		var col: Color = COL_SPARK_HOT if bool(sp["hot"]) else COL_AMBER
		_fx.draw_circle(pos, r * 2.1, Color(COL_AMBER.r, COL_AMBER.g, COL_AMBER.b, a * 0.28))
		_fx.draw_circle(pos, r, Color(col.r, col.g, col.b, a))


	# 3. Yazım sırasında parlayan kalem ucu (kartın ve metnin üstünde)
	if _pen_active:
		_fx.draw_circle(_pen_global_pos, 9.0, Color(COL_AMBER.r, COL_AMBER.g, COL_AMBER.b, 0.28))
		_fx.draw_circle(_pen_global_pos, 4.4, COL_AMBER)
		_fx.draw_circle(_pen_global_pos, 2.3, Color.WHITE)


# ═════════════════════════════════════════════════════════════════════════════
#  İç Sınıf: Tekil Tactical Dark Kill Kartı
	# 3. Yazım sırasında parlayan kalem ucu (kartın ve metnin üstünde)
	if _pen_active:
		_fx.draw_circle(_pen_global_pos, 9.0, Color(COL_AMBER.r, COL_AMBER.g, COL_AMBER.b, 0.28))
		_fx.draw_circle(_pen_global_pos, 4.4, COL_AMBER)
		_fx.draw_circle(_pen_global_pos, 2.3, Color.WHITE)


# ═════════════════════════════════════════════════════════════════════════════
class _KillCard extends Control:
	var _kill_no := 1
	var _time_str := ""
	var _lines: Array[String] = []
	var _line_clips: Array[Control] = []
	var _line_labels: Array[Label] = []
	var _line_full_widths: Array[float] = []
	var _text_root: Control

	var _glint_t := -1.0
	var _underline_t := 0.0

	var _outer_poly: PackedVector2Array
	var _outer_loop: PackedVector2Array
	var _inner_loop: PackedVector2Array
	var _shadow_poly: PackedVector2Array

	func _init() -> void:
		custom_minimum_size = Vector2(CARD_W, CARD_H)
		size = Vector2(CARD_W, CARD_H)
		pivot_offset = Vector2(CARD_W * 0.5, CARD_H) # alt-orta pivot
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_build_polys()

	func _build_polys() -> void:
		var w := CARD_W
		var h := CARD_H
		var c := CHAMFER
		var tr_c := CHAMFER_TR
		_outer_poly = PackedVector2Array([
			Vector2(c, 2.0),
			Vector2(w - tr_c, 2.0),
			Vector2(w - 2.0, tr_c),
			Vector2(w - 2.0, h - c),
			Vector2(w - c, h - 2.0),
			Vector2(c, h - 2.0),
			Vector2(2.0, h - c),
			Vector2(2.0, c),
		])
		_outer_loop = _outer_poly.duplicate()
		_outer_loop.append(_outer_poly[0])

		_inner_loop = PackedVector2Array([
			Vector2(c + 3.0, 6.0),
			Vector2(w - tr_c - 2.0, 6.0),
			Vector2(w - 6.0, tr_c + 2.0),
			Vector2(w - 6.0, h - c - 2.0),
			Vector2(w - c - 2.0, h - 6.0),
			Vector2(c + 2.0, h - 6.0),
			Vector2(6.0, h - c - 2.0),
			Vector2(6.0, c + 2.0),
		])
		_inner_loop.append(_inner_loop[0])

		_shadow_poly = PackedVector2Array()
		for p: Vector2 in _outer_poly:
			_shadow_poly.append(p + Vector2(0.0, 7.0))

	func setup(victim_name: String, kill_no: int, hand_font: Font) -> void:
		_kill_no = kill_no
		var dt := Time.get_time_dict_from_system()
		_time_str = "%02d:%02d" % [int(dt.get("minute", 0)), int(dt.get("second", 0))]
		_lines = _split_name_to_lines(victim_name, 8)

		# Satır sayısına göre başlangıç font boyutu + gerçek piksel genişliğine göre taşma önleyici ölçekleme
		var font_size := 27
		if _lines.size() >= 3:
			font_size = 20
		elif _lines.size() == 2:
			font_size = 23

		var max_line_w := 124.0
		var widest := 0.0
		for line: String in _lines:
			var sz := hand_font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
			widest = maxf(widest, sz.x)
		if widest > max_line_w and widest > 0.0:
			font_size = maxi(12, int(floorf(float(font_size) * (max_line_w / widest))))

		# Hafif eğik el yazısı kapsayıcısı (kartın orta alanında)
		_text_root = Control.new()
		_text_root.position = Vector2(0.0, 56.0)
		_text_root.size = Vector2(CARD_W, 118.0)
		_text_root.pivot_offset = _text_root.size * 0.5
		_text_root.rotation = deg_to_rad(-4.0)
		_text_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_text_root)

		var line_h := float(font_size) * 1.24
		var total_h := line_h * float(_lines.size())
		var start_y := (_text_root.size.y - total_h) * 0.5

		for idx in _lines.size():
			var txt: String = _lines[idx]
			var measured := hand_font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
			var pad_x := 10.0
			var pad_y := 8.0
			var full_w := measured.x + pad_x * 2.0
			var full_h := line_h + pad_y * 2.0

			var clip := Control.new()
			clip.clip_contents = true
			clip.position = Vector2((CARD_W - full_w) * 0.5, start_y + float(idx) * line_h - pad_y)
			clip.size = Vector2(0.0, full_h) # yazıldıkça genişler
			clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_text_root.add_child(clip)

			var lbl := Label.new()
			lbl.text = txt
			lbl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
			lbl.add_theme_font_override("font", hand_font)
			lbl.add_theme_font_size_override("font_size", font_size)
			lbl.add_theme_color_override("font_color", COL_TEXT_INK)
			lbl.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.85))
			lbl.add_theme_constant_override("outline_size", 4)
			lbl.add_theme_color_override("font_shadow_color", COL_TEXT_GLOW)
			lbl.add_theme_constant_override("shadow_offset_x", 0)
			lbl.add_theme_constant_override("shadow_offset_y", 0)
			lbl.add_theme_constant_override("shadow_outline_size", 6)
			lbl.position = Vector2(pad_x, pad_y)
			lbl.size = Vector2(measured.x + 12.0, line_h + 6.0)
			lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			clip.add_child(lbl)

			_line_clips.append(clip)
			_line_labels.append(lbl)
			_line_full_widths.append(full_w)

	func get_line_count() -> int:
		return _lines.size()

	func get_total_chars() -> int:
		var total := 0
		for l: String in _lines:
			total += l.length()
		return total

	func get_line_chars(idx: int) -> int:
		return _lines[idx].length() if idx >= 0 and idx < _lines.size() else 0

	func set_glint(t: float) -> void:
		_glint_t = t
		queue_redraw()

	func set_underline(t: float) -> void:
		_underline_t = clampf(t, 0.0, 1.0)
		queue_redraw()

	## Aktif satırı soldan sağa açar ve kalem ucunun ekran (global) konumunu döndürür.
	func update_line_progress(idx: int, eased: float, elapsed: float) -> Vector2:
		if idx < 0 or idx >= _line_clips.size():
			return global_position + size * 0.5
		var clip: Control = _line_clips[idx]
		var full_w: float = _line_full_widths[idx]
		var cur_w := full_w * eased
		clip.size.x = cur_w

		var wobble_y := sin(elapsed * 28.0) * (clip.size.y * 0.12)
		var pt_in_text_root := Vector2(clip.position.x + maxf(8.0, cur_w - 6.0), clip.position.y + clip.size.y * 0.52 + wobble_y)
		# _text_root'un hafif -4 derece dönüşünü kart-yerel koordinata çevir
		var rel := pt_in_text_root - _text_root.pivot_offset
		var pen_local := _text_root.position + _text_root.pivot_offset + rel.rotated(_text_root.rotation)
		return get_global_transform() * pen_local

	## Satır bitince clip_contents kapatılır → eğik harf uçlarında sıfır kesilme!
	func finish_line(idx: int) -> void:
		if idx < 0 or idx >= _line_clips.size():
			return
		var clip: Control = _line_clips[idx]
		clip.size.x = _line_full_widths[idx]
		clip.clip_contents = false

	func _draw() -> void:
		# 1. Yumuşak gölge + füme cam gövde
		draw_colored_polygon(_shadow_poly, Color(0.0, 0.0, 0.0, 0.45))
		draw_colored_polygon(_outer_poly, COL_GLASS)

		# 2. Sabit diyagonal cam yansıması (Card.gd shader hissi)
		var diag := PackedVector2Array([
			Vector2(18.0, 52.0), Vector2(124.0, 12.0),
			Vector2(154.0, 46.0), Vector2(18.0, 118.0),
		])
		draw_colored_polygon(diag, Color(1.0, 1.0, 1.0, 0.045))

		# 3. Çıkış anı cam parlama süpürmesi
		if _glint_t >= 0.0 and _glint_t < 1.0:
			var gx := lerpf(-40.0, CARD_W + 40.0, _glint_t)
			var ga := sin(_glint_t * PI) * 0.18
			var g_poly := PackedVector2Array([
				Vector2(clampf(gx - 18.0, 8.0, CARD_W - 8.0), 14.0),
				Vector2(clampf(gx + 14.0, 8.0, CARD_W - 8.0), 14.0),
				Vector2(clampf(gx - 12.0, 8.0, CARD_W - 8.0), CARD_H - 14.0),
				Vector2(clampf(gx - 42.0, 8.0, CARD_W - 8.0), CARD_H - 14.0),
			])
			draw_colored_polygon(g_poly, Color(1.0, 0.88, 0.68, ga))

		# 4. İç kehribar parıltı + ana dış kehribar çerçeve
		draw_polyline(_inner_loop, COL_AMBER_GLOW, 1.1, true)
		draw_polyline(_outer_loop, Color(COL_AMBER.r, COL_AMBER.g, COL_AMBER.b, 0.24), 5.4, true)
		draw_polyline(_outer_loop, COL_AMBER, 2.3, true)

		# 5. Üst-sol imzalı yatay erişim şeridi (MenuCards3D & Card.gd)
		draw_rect(Rect2(19.0, 17.0, 46.0, 6.5), Color(COL_AMBER.r, COL_AMBER.g, COL_AMBER.b, 0.22))
		draw_rect(Rect2(20.0, 18.0, 44.0, 4.5), COL_AMBER)

		# 6. Üst meta: K-01 kodu + mini kafatası ikonu
		var mono_f: Font = UITheme.font_mono if UITheme.font_mono != null else UITheme.font_regular
		if mono_f != null:
			draw_string(mono_f, Vector2(16.0, 44.0), "K-%02d" % _kill_no, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, COL_AMBER_SOFT)
		_draw_mini_skull(Vector2(CARD_W - 24.0, 40.0), 7.5)

		# 7. El yazısı alt çekiş çizgisi (organik hafif kavisli)
		if _underline_t > 0.0:
			var steps := 18
			var max_k := maxi(1, int(ceilf(float(steps) * _underline_t)))
			var pts := PackedVector2Array()
			for k in range(max_k + 1):
				var t := minf(_underline_t, float(k) / float(steps))
				var ux := lerpf(24.0, CARD_W - 24.0, t)
				var uy := 178.0 - sin(t * PI) * 5.0 - t * 4.0
				pts.append(Vector2(ux, uy))
			if pts.size() >= 2:
				draw_polyline(pts, Color(COL_AMBER.r, COL_AMBER.g, COL_AMBER.b, 0.32), 5.0, true)
				draw_polyline(pts, COL_AMBER, 2.1, true)

		# 8. Alt meta: ayırıcı çizgi + ELENDİ + saat
		draw_line(Vector2(14.0, CARD_H - 30.0), Vector2(CARD_W - 14.0, CARD_H - 30.0), Color(1.0, 1.0, 1.0, 0.12), 1.0, true)
		if mono_f != null:
			draw_string(mono_f, Vector2(15.0, CARD_H - 14.0), tr("ELENDİ"), HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(1.0, 1.0, 1.0, 0.54))
			draw_string(mono_f, Vector2(CARD_W - 15.0 - 34.0, CARD_H - 14.0), _time_str, HORIZONTAL_ALIGNMENT_RIGHT, 34.0, 9, COL_AMBER_SOFT)

	func _draw_mini_skull(center: Vector2, r: float) -> void:
		var s := r / 10.0
		var head := PackedVector2Array([
			Vector2(-4, -9), Vector2(4, -9), Vector2(8, -4), Vector2(8, 2),
			Vector2(5, 5), Vector2(5, 9), Vector2(-5, 9), Vector2(-5, 5),
			Vector2(-8, 2), Vector2(-8, -4),
		])
		for i in head.size():
			head[i] = center + head[i] * s
		var loop := head.duplicate()
		loop.append(head[0])
		draw_polyline(loop, COL_AMBER, 1.4, true)
		draw_circle(center + Vector2(-3.0, -1.5) * s, 1.6 * s, COL_AMBER)
		draw_circle(center + Vector2(3.0, -1.5) * s, 1.6 * s, COL_AMBER)
		for tx: float in [-2.0, 0.0, 2.0]:
			draw_line(center + Vector2(tx, 6.0) * s, center + Vector2(tx, 9.0) * s, COL_AMBER, 1.1, true)

	## Uzun isimleri kart içine sığacak şekilde akıllı 1-3 satıra böler.
	static func _split_name_to_lines(raw_name: String, max_per_line: int) -> Array[String]:
		var clean := raw_name.strip_edges()
		if clean.length() <= max_per_line:
			return [clean]

		# 1. Boşluk varsa kelimelerden böl
		if clean.contains(" "):
			var words := clean.split(" ", false)
			var lines: Array[String] = []
			var cur := ""
			for w: String in words:
				if cur.is_empty():
					cur = w
				elif cur.length() + 1 + w.length() <= max_per_line + 1:
					cur += " " + w
				else:
					lines.append(cur)
					cur = w
			if not cur.is_empty():
				lines.append(cur)
			var flat: Array[String] = []
			for l: String in lines:
				if l.length() > max_per_line + 2:
					flat.append_array(_chunk_word(l, max_per_line))
				else:
					flat.append(l)
			return flat.slice(0, 3)

		# 2. Alt çizgi / tire varsa ortaya en yakın yerden 2 satıra böl
		if clean.length() <= max_per_line * 2 + 2:
			var mid := float(clean.length()) * 0.5
			var best_idx := -1
			var best_dist := 999.0
			for i in range(1, clean.length() - 1):
				var ch := clean.substr(i, 1)
				if ch == "_" or ch == "-":
					var d := absf(float(i) - mid)
					if d < best_dist:
						best_dist = d
						best_idx = i
			if best_idx != -1:
				var p1 := clean.substr(0, best_idx + 1)
				var p2 := clean.substr(best_idx + 1)
				if p1.length() <= max_per_line + 2 and p2.length() <= max_per_line + 2:
					return [p1, p2]

			# 3. CamelCase (KızılŞahin, ÇelikYumruk) büyük harf geçişinden böl
			var uppers := "ABCÇDEFGĞHIİJKLMNOÖPRSŞTUÜVYZ"
			for i in range(2, clean.length() - 1):
				var ch := clean.substr(i, 1)
				var prev := clean.substr(i - 1, 1)
				if uppers.contains(ch) and not uppers.contains(prev):
					var p1 := clean.substr(0, i)
					var p2 := clean.substr(i)
					if p1.length() <= max_per_line + 2 and p2.length() <= max_per_line + 2:
						return [p1, p2]

		return _chunk_word(clean, max_per_line).slice(0, 3)

	static func _chunk_word(s: String, max_len: int) -> Array[String]:
		var count := ceili(float(s.length()) / float(max_len))
		var chunk_sz := ceili(float(s.length()) / float(count))
		var out: Array[String] = []
		var i := 0
		while i < s.length():
			out.append(s.substr(i, chunk_sz))
			i += chunk_sz
		return out
