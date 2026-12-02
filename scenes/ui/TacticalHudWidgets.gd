## TacticalHudWidgets.gd — Alan Wake referanslı çerçevesiz HUD bileşenleri (preload ile kullanılır, class_name YOK).
## Bileşenler:
##   - HeartGauge      : Gerçekçi anatomik kalp (3B kas/damar, canlı dalgalı kan seviyesi, <%20 lub-dub nabız)
##   - SilhouetteGauge : Öne eğilmiş koşan asker (3 ince hız çizgili) / silahlı çömelen asker / kısa el feneri
##   - AmmoStrip       : Yan yana mermi dizisi (her atışta hızlı büyüyüp küçülerek eksilir, şarjörde sırayla dolar)
##   - AlanWakeToast   : Keskin köşeli koyu duman mesaj kutusu + satır içi beyaz tuş rozetleri ([F], [Q], [Ctrl]...)

extends RefCounted

const GAUGE_SHADER: Shader = preload("res://scenes/ui/canvas_ui_hud_gauges.gdshader")


## ─────────────────────────────────────────────
##  1) GERÇEKÇİ ANATOMİK KALP (CAN GÖSTERGESİ)
## ─────────────────────────────────────────────
class HeartGauge extends Control:
	var _rect: ColorRect
	var _mat: ShaderMaterial
	var _ratio := 1.0
	var _ghost := 1.0
	var _hit_pulse := 0.0
	var _crit := false
	var _initialized := false

	func _init(px: float = 92.0) -> void:
		custom_minimum_size = Vector2(px, px)
		size = Vector2(px, px)
		pivot_offset = Vector2(px, px) * 0.5
		mouse_filter = Control.MOUSE_FILTER_IGNORE

		_rect = ColorRect.new()
		_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_rect.color = Color.WHITE
		_mat = ShaderMaterial.new()
		_mat.shader = GAUGE_SHADER
		_mat.set_shader_parameter("icon_type", 0)
		_mat.set_shader_parameter("aspect", 1.0)
		_mat.set_shader_parameter("fill_ratio", 1.0)
		_mat.set_shader_parameter("ghost_ratio", 1.0)
		_rect.material = _mat
		add_child(_rect)

	func set_health(current: float, max_hp: float) -> void:
		var next := clampf(current / maxf(max_hp, 1.0), 0.0, 1.0)
		if _initialized and next < _ratio - 0.001:
			_hit_pulse = 1.0
		elif not _initialized or next > _ratio:
			_ghost = next
		_initialized = true
		_ratio = next
		_crit = _ratio > 0.0 and _ratio < 0.20
		_mat.set_shader_parameter("fill_ratio", _ratio)
		_mat.set_shader_parameter("is_crit", 1.0 if _crit else 0.0)

	func flash_heal() -> void:
		_ghost = _ratio
		modulate = Color(1.35, 1.55, 1.35)
		create_tween().tween_property(self, "modulate", Color.WHITE, 0.55)

	func _process(delta: float) -> void:
		if _ghost > _ratio:
			_ghost = maxf(_ratio, _ghost - delta * 0.45)
		else:
			_ghost = _ratio
		if _hit_pulse > 0.0:
			_hit_pulse = maxf(0.0, _hit_pulse - delta * 3.0)

		_mat.set_shader_parameter("ghost_ratio", _ghost)
		_mat.set_shader_parameter("hit_pulse", _hit_pulse)

		# Gerçekçi organik çift vuruşlu kalp kasılması (normalde hafif mikro-atış, <%20'de güçlü nabız)
		var now_ms := float(Time.get_ticks_msec())
		var period := 620.0 if _crit else 1080.0
		var cycle := fmod(now_ms / period, 1.0)
		var amp := 1.0 if _crit else 0.14
		var lub := exp(-pow((cycle - 0.14) / 0.062, 2.0)) * 0.23 * amp
		var dub := exp(-pow((cycle - 0.33) / 0.052, 2.0)) * 0.13 * amp
		var beat := lub + dub + _hit_pulse * 0.08
		if _ratio <= 0.0:
			beat = 0.0
		pivot_offset = size * 0.5
		scale = Vector2(1.0 + beat * 1.05, 1.0 + beat * 0.92)


## ─────────────────────────────────────────────
##  2) SİLUET DOLULUK GÖSTERGESİ (KOŞU / ÇÖMELME / FENER)
## ─────────────────────────────────────────────
class SilhouetteGauge extends Control:
	const TYPE_RUNNER := 1
	const TYPE_CROUCH := 2
	const TYPE_FLASHLIGHT := 3

	var _icon_type := TYPE_RUNNER
	var _rect: ColorRect
	var _mat: ShaderMaterial
	var _ratio := 1.0
	var _locked := false
	var _active := false
	var _blink := 1.0

	func _init(kind: int, draw_size: Vector2) -> void:
		_icon_type = kind
		custom_minimum_size = draw_size
		size = draw_size
		mouse_filter = Control.MOUSE_FILTER_IGNORE

		_rect = ColorRect.new()
		_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_rect.color = Color.WHITE
		_mat = ShaderMaterial.new()
		_mat.shader = GAUGE_SHADER
		_mat.set_shader_parameter("icon_type", kind)
		_mat.set_shader_parameter("aspect", draw_size.x / maxf(draw_size.y, 1.0))
		_mat.set_shader_parameter("fill_ratio", 1.0)
		_rect.material = _mat
		add_child(_rect)

	func update_state(value: float, locked: bool, active: bool) -> void:
		_ratio = clampf(value, 0.0, 1.0)
		_locked = locked
		_active = active
		_mat.set_shader_parameter("fill_ratio", _ratio)
		_mat.set_shader_parameter("is_locked", 1.0 if locked else 0.0)
		_mat.set_shader_parameter("is_active", 1.0 if active else 0.0)

	func _process(_delta: float) -> void:
		if _locked:
			_blink = 0.45 + 0.55 * absf(sin(float(Time.get_ticks_msec()) / 140.0))
			_mat.set_shader_parameter("blink_alpha", _blink)
		elif _blink != 1.0:
			_blink = 1.0
			_mat.set_shader_parameter("blink_alpha", 1.0)
		if _icon_type == TYPE_RUNNER or _icon_type == TYPE_FLASHLIGHT:
			queue_redraw()

	func _draw() -> void:
		if _icon_type == TYPE_RUNNER:
			# Koşan askerin arkasındaki 3 ince hız çizgisi (dış kontur şişirmesi olmadan keskin 1.5 px)
			var w := size.x
			var h := size.y
			var now_ms := float(Time.get_ticks_msec())
			var lines := [
				[0.08, 0.23, 0.28, 0.00],
				[0.02, 0.21, 0.46, 0.35],
				[0.07, 0.19, 0.64, 0.70],
			]
			for ln: Array in lines:
				var y_norm: float = ln[2]
				var filled := (1.0 - y_norm) <= _ratio
				var drift := 0.0
				if _active and not _locked:
					drift = fmod(now_ms / 95.0 + float(ln[3]), 1.0) * 5.0
				var alpha := (_blink * 0.72) if _locked else (0.90 if filled else 0.26)
				var col := Color(1.0, 0.33, 0.29, alpha) if _locked else Color(0.96, 0.97, 0.98, alpha)
				var y := h * y_norm
				draw_line(
					Vector2(w * float(ln[0]) - drift, y),
					Vector2(w * float(ln[1]) - drift, y),
					col, 1.5, true
				)
		elif _icon_type == TYPE_FLASHLIGHT and not _active:
			# Fener açıkken (_active == flashlight_off == false) mercek önünde 3 zarif ışık çizgisi
			var w := size.x
			var h := size.y
			var ray_col := Color(1.0, 0.96, 0.86, 0.55)
			draw_line(Vector2(w + 3.0, h * 0.32), Vector2(w + 11.0, h * 0.20), ray_col, 1.6, true)
			draw_line(Vector2(w + 4.0, h * 0.50), Vector2(w + 13.0, h * 0.50), ray_col, 1.6, true)
			draw_line(Vector2(w + 3.0, h * 0.68), Vector2(w + 11.0, h * 0.80), ray_col, 1.6, true)


## ─────────────────────────────────────────────
##  3) YAN YANA MERMİ DİZİSİ (ATIŞTA HIZLI BÜYÜYÜP KÜÇÜLME)
## ─────────────────────────────────────────────
class AmmoStrip extends Control:
	const POP_DURATION := 0.14
	static var _bullet_tex: ImageTexture = null

	var _max_ammo := 30
	var _current := 30
	var _reloading := false
	var _reload_elapsed := 0.0
	var _reload_duration := 1.5
	var _popping: Array[Dictionary] = []  # {index: int, t: float}

	func _init() -> void:
		custom_minimum_size = Vector2(336, 36)
		size = Vector2(336, 36)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		_ensure_bullet_texture()

	## 4x süper-örneklemeli, simetrik, kenarları pürüzsüz mermi dokusu (tek kez üretilir)
	static func _ensure_bullet_texture() -> void:
		if _bullet_tex != null or DisplayServer.get_name() == "headless":
			return
		var w := 48
		var h := 144
		var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
		var aa := 0.032
		for y in range(h):
			var ny := (float(y) + 0.5) / float(h)
			var hw := 0.0
			if ny < 0.34:
				hw = 0.36 * pow(ny / 0.34, 0.56)
			elif ny < 0.43:
				hw = lerpf(0.36, 0.45, (ny - 0.34) / 0.09)
			elif ny < 0.90:
				hw = 0.45
			elif ny < 0.945:
				hw = 0.35
			else:
				hw = 0.47
			var edge_y := clampf(minf(ny * 40.0, (1.0 - ny) * 40.0), 0.0, 1.0)
			for x in range(w):
				var nx := (float(x) + 0.5) / float(w)
				var dx := absf(nx - 0.5)
				var alpha := clampf((hw - dx + aa * 0.5) / aa, 0.0, 1.0) * edge_y
				if alpha > 0.002:
					img.set_pixel(x, y, Color(1.0, 1.0, 1.0, alpha))
		img.generate_mipmaps()
		_bullet_tex = ImageTexture.create_from_image(img)

	func set_ammo(current: int, total: int, reloading: bool, reload_time: float = 1.5) -> void:
		var prev_current := _current
		var prev_total := _max_ammo
		_max_ammo = maxi(total, 1)
		_reloading = reloading
		if reloading:
			_reload_elapsed = 0.0
			_reload_duration = maxf(reload_time, 0.1)
			_current = 0
			_popping.clear()
		else:
			if prev_total == _max_ammo and current < prev_current:
				for idx in range(current, prev_current):
					_popping.append({"index": idx, "t": 0.0})
			elif prev_total != _max_ammo:
				_popping.clear()
			_current = clampi(current, 0, _max_ammo)
		queue_redraw()

	func _process(delta: float) -> void:
		var dirty := false
		if _reloading:
			_reload_elapsed = minf(_reload_elapsed + delta, _reload_duration)
			var ratio := _reload_elapsed / maxf(_reload_duration, 0.1)
			var next_shown := clampi(int(floor(ratio * float(_max_ammo))), 0, _max_ammo)
			if next_shown != _current:
				_current = next_shown
				dirty = true
			else:
				dirty = true
		if not _popping.is_empty():
			for i in range(_popping.size() - 1, -1, -1):
				var entry: Dictionary = _popping[i]
				entry["t"] = float(entry["t"]) + delta / POP_DURATION
				if float(entry["t"]) >= 1.0:
					_popping.remove_at(i)
			dirty = true
		if dirty:
			queue_redraw()

	func _draw() -> void:
		if _bullet_tex == null:
			return
		var mag := _max_ammo
		var bh := 34.0 if mag <= 12 else 28.0
		var bw := 11.0 if mag <= 12 else (7.0 if mag <= 30 else 6.0)
		var gap := 5.0 if mag <= 12 else (3.0 if mag <= 30 else 2.0)
		var step := bw + gap
		var top_y := roundf(size.y - bh)

		var pop_map: Dictionary = {}
		for entry: Dictionary in _popping:
			pop_map[int(entry["index"])] = float(entry["t"])

		var full_col := Color(0.96, 0.97, 0.98, 0.72) if _reloading else Color(0.96, 0.97, 0.98, 0.98)
		var empty_col := Color(1.0, 1.0, 1.0, 0.13)

		for i in range(mag):
			var bx := roundf(float(i) * step)
			if i < _current:
				draw_texture_rect(_bullet_tex, Rect2(bx, top_y, bw, bh), false, full_col)
			elif pop_map.has(i):
				var t: float = pop_map[i]
				var sc := (1.0 + (t / 0.35) * 0.48) if t < 0.35 else maxf(0.0, 1.48 * (1.0 - (t - 0.35) / 0.65))
				var alpha := clampf(1.0 - t * 0.85, 0.0, 1.0)
				if sc > 0.02 and alpha > 0.01:
					var pw := bw * sc
					var ph := bh * sc
					var cx := bx + bw * 0.5
					var cy := top_y + bh * 0.5
					draw_texture_rect(_bullet_tex, Rect2(cx - pw * 0.5, cy - ph * 0.5, pw, ph), false, Color(1.0, 1.0, 1.0, alpha))
			else:
				draw_texture_rect(_bullet_tex, Rect2(bx, top_y, bw, bh), false, empty_col)


## ─────────────────────────────────────────────
##  4) ALAN WAKE TARZI OYUN İÇİ MESAJ KUTUSU + KÖŞE BRAKETLERİ + TUŞ ROZETİ
## ─────────────────────────────────────────────
class AlanWakeToast extends PanelContainer:
	var _row: HBoxContainer
	var _tween: Tween = null
	var _font_size := 22

	func _init(font_size: int = 22) -> void:
		_font_size = font_size
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		modulate.a = 0.0

		# Yarı saydam koyu duman kutusu + ince kenar + TacticalDark beyaz köşe braketleri (┌ ┐ └ ┘)
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.047, 0.059, 0.075, 0.80)
		sb.set_corner_radius_all(2)
		sb.corner_detail = 1
		sb.set_border_width_all(1)
		sb.border_color = UITheme.BORDER
		sb.content_margin_left = 26.0
		sb.content_margin_right = 26.0
		sb.content_margin_top = 11.0
		sb.content_margin_bottom = 11.0
		add_theme_stylebox_override("panel", sb)
		UITheme.add_brackets(self, UITheme.FRAME, 12.0, 2.0, -4.0)

		_row = HBoxContainer.new()
		_row.alignment = BoxContainer.ALIGNMENT_CENTER
		_row.add_theme_constant_override("separation", 6)
		_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_row)

	## Metin içindeki [F], [Q], [Ctrl], [Shift], [Space], [R], [V] kalıplarını içi dolu beyaz tuş rozetine çevirir.
	func show_message(text: String, hold_sec: float = 2.8) -> void:
		if text.is_empty():
			return
		for ch in _row.get_children():
			ch.queue_free()

		var parts := _parse_tokens(text)
		for part: Dictionary in parts:
			if part["type"] == "key":
				_row.add_child(_make_keycap(String(part["text"])))
			else:
				var lbl := UITheme.label(String(part["text"]), _font_size, Color(0.96, 0.97, 0.98, 0.97), UITheme.font_regular)
				lbl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
				lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
				lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
				_row.add_child(lbl)

		if _tween and _tween.is_valid():
			_tween.kill()
		modulate.a = 0.0
		_tween = create_tween()
		_tween.tween_property(self, "modulate:a", 1.0, 0.18)
		_tween.tween_interval(hold_sec)
		_tween.tween_property(self, "modulate:a", 0.0, 0.55)

	func _make_keycap(key_text: String) -> PanelContainer:
		var cap := PanelContainer.new()
		cap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.965, 0.973, 0.980, 1.0)
		sb.corner_radius_top_left = 7
		sb.corner_radius_top_right = 7
		sb.corner_radius_bottom_left = 3
		sb.corner_radius_bottom_right = 3
		sb.corner_detail = 4
		sb.content_margin_left = 8.0
		sb.content_margin_right = 8.0
		sb.content_margin_top = 2.0
		sb.content_margin_bottom = 2.0
		cap.add_theme_stylebox_override("panel", sb)

		var lbl := UITheme.label(key_text, maxi(14, _font_size - 6), Color(0.05, 0.06, 0.08, 1.0), UITheme.font_bold)
		lbl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cap.add_child(lbl)
		return cap

	func _parse_tokens(raw: String) -> Array[Dictionary]:
		var out: Array[Dictionary] = []
		var pos := 0
		while pos < raw.length():
			var open := raw.find("[", pos)
			if open == -1:
				var tail := raw.substr(pos)
				if not tail.is_empty():
					out.append({"type": "text", "text": tail})
				break
			var close := raw.find("]", open + 1)
			if close == -1:
				out.append({"type": "text", "text": raw.substr(pos)})
				break
			if open > pos:
				out.append({"type": "text", "text": raw.substr(pos, open - pos)})
			var token := raw.substr(open + 1, close - open - 1).strip_edges()
			if not token.is_empty():
				out.append({"type": "key", "text": token})
			pos = close + 1
		return out
