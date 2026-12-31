## PowerWheel.gd
## Sınırsız Güç modu (B tuşu) — Alternatif 1: Taktik Çember (Radial Wheel).
## "Sis & Cam" görsel dili (UITheme + IconSet), 1920×1080 taban çözünürlük.
## B ile açılır/kapanır; tıklama veya 1–9 tuşlarıyla güç seçilir (host yetkili PowerupManager.request_pick_power).

class_name PowerWheel
extends Control

const ICONS := preload("res://scenes/ui/IconSet.gd")
const SFX := preload("res://scenes/audio/Sfx.gd")
const SETTINGS := preload("res://scenes/settings/GameSettings.gd")
const POWER_TREES := preload("res://scenes/profile/PowerTrees.gd")

## Açıkken Player ateş/bıçak girişlerini engeller (WASD hareketi serbest kalır)
static var is_open := false

const WHEEL_RADIUS := 284.0
const HUB_RADIUS := 130.0
const NODE_SIZE := Vector2(168.0, 114.0)

var _powerups: Node = null
var _nodes: Array[Dictionary] = []   # {panel, style, type, color, base_pos, idx, knife_blocked}
var _hovered_idx := -1
var _deny_flash := 0.0
var _open_tween: Tween = null

# Merkez hub içeriği
var _hub_box: VBoxContainer
var _hub_kicker: Label
var _hub_icon_holder: CenterContainer
var _hub_title: Label
var _hub_timer: Label
var _hub_desc: Label
var _hub_pill: PanelContainer
var _hub_pill_lbl: Label
var _last_cd_text := ""
var _last_hub_mode := ""


func setup(powerups: Node) -> void:
	_powerups = powerups
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_build_hub()
	_build_nodes()
	resized.connect(_layout_wheel)
	call_deferred("_layout_wheel")


func _exit_tree() -> void:
	is_open = false


func open() -> void:
	if _powerups == null or not NetworkManager.is_unlimited_powers():
		return
	if visible:
		return
	visible = true
	is_open = true
	_hovered_idx = -1
	_deny_flash = 0.0
	_layout_wheel()
	_refresh_node_states()
	_refresh_hub(true)
	# Nişangah kapanınca imleç çemberin tam merkezine yerleşsin (her güce eşit mesafe)
	var center := get_viewport_rect().size * 0.5
	SETTINGS.cursor_pos = center
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_viewport().warp_mouse(center)
	if _open_tween:
		_open_tween.kill()
	modulate.a = 0.0
	_open_tween = create_tween()
	_open_tween.tween_property(self, "modulate:a", 1.0, 0.12)


func close() -> void:
	if not visible and not is_open:
		return
	visible = false
	is_open = false
	_hovered_idx = -1


func toggle() -> void:
	if visible:
		close()
	else:
		open()


func _process(delta: float) -> void:
	if not visible:
		return
	if _deny_flash > 0.0:
		_deny_flash = maxf(_deny_flash - delta * 2.8, 0.0)
	_refresh_node_states()
	_refresh_hub(false)
	queue_redraw()


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_RIGHT:
			close()
			get_viewport().set_input_as_handled()
			return
	if event is InputEventKey:
		var k := event as InputEventKey
		if not k.pressed or k.echo:
			return
		var code := k.physical_keycode
		if code == KEY_ESCAPE or code == KEY_B:
			close()
			get_viewport().set_input_as_handled()
			return
		if code >= KEY_1 and code <= KEY_9:
			var idx := code - KEY_1
			if idx < _nodes.size():
				_try_select(idx)
			get_viewport().set_input_as_handled()
			return


func _build_hub() -> void:
	_hub_box = VBoxContainer.new()
	_hub_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_hub_box.add_theme_constant_override("separation", 5)
	_hub_box.custom_minimum_size = Vector2(HUB_RADIUS * 1.72, HUB_RADIUS * 1.72)
	_hub_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hub_box)

	_hub_kicker = UITheme.label("", 13, UITheme.SIGNAL, UITheme.font_caps)
	_hub_kicker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hub_box.add_child(_hub_kicker)

	_hub_icon_holder = CenterContainer.new()
	_hub_icon_holder.custom_minimum_size = Vector2(46, 46)
	_hub_icon_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hub_box.add_child(_hub_icon_holder)

	_hub_timer = UITheme.label("", 34, UITheme.ACCENT, UITheme.font_mono)
	_hub_timer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hub_box.add_child(_hub_timer)

	_hub_title = UITheme.label("", 16, UITheme.TEXT, UITheme.font_bold)
	_hub_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hub_box.add_child(_hub_title)

	_hub_desc = UITheme.label("", 13, UITheme.TEXT_DIM)
	_hub_desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hub_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hub_desc.custom_minimum_size.x = HUB_RADIUS * 1.55
	_hub_box.add_child(_hub_desc)

	_hub_pill = PanelContainer.new()
	_hub_pill.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_hub_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hub_pill.add_theme_stylebox_override("panel", UITheme.style(Color(UITheme.ACCENT, 0.14), 4, Color(UITheme.ACCENT, 0.55), 1, 10, 3))
	_hub_pill_lbl = UITheme.label("", 13, UITheme.ACCENT, UITheme.font_mono)
	_hub_pill.add_child(_hub_pill_lbl)
	_hub_box.add_child(_hub_pill)


func _build_nodes() -> void:
	for n: Dictionary in _nodes:
		(n["panel"] as Control).queue_free()
	_nodes.clear()
	if _powerups == null:
		return
	var order: Array = _powerups.PICK_ORDER
	var info_all: Dictionary = _powerups.INFO
	var cds: Dictionary = _powerups.PICK_COOLDOWNS
	for i in order.size():
		var ptype: int = int(order[i])
		var info: Dictionary = info_all.get(ptype, {})
		if info.is_empty():
			continue
		var col: Color = info["color"]
		var cd_sec: int = int(roundf(float(cds.get(ptype, 15.0))))
		var panel := PanelContainer.new()
		panel.custom_minimum_size = NODE_SIZE
		panel.size = NODE_SIZE
		panel.pivot_offset = NODE_SIZE * 0.5
		panel.mouse_filter = Control.MOUSE_FILTER_STOP
		panel.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		var st := UITheme.style(Color(UITheme.BG, 0.88), 14, UITheme.BORDER, 1, 10, 8)
		panel.add_theme_stylebox_override("panel", st)

		var vbox := VBoxContainer.new()
		vbox.alignment = BoxContainer.ALIGNMENT_CENTER
		vbox.add_theme_constant_override("separation", 4)
		vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.add_child(vbox)

		var top_row := HBoxContainer.new()
		top_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var key_lbl := UITheme.label(str(i + 1), 13, UITheme.TEXT_DIM, UITheme.font_mono)
		key_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		key_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		top_row.add_child(key_lbl)
		var cd_lbl := UITheme.label("%ds" % cd_sec, 13, UITheme.ACCENT, UITheme.font_mono)
		cd_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		top_row.add_child(cd_lbl)
		vbox.add_child(top_row)

		var ic_holder := CenterContainer.new()
		ic_holder.custom_minimum_size = Vector2(40, 40)
		ic_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var icon_id: String = ICONS.power_icon_id(ptype)
		if not icon_id.is_empty():
			var ic: Control = ICONS.make(icon_id, 36.0, col)
			ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
			ic_holder.add_child(ic)
		else:
			var gl := UITheme.label(String(info["glyph"]), 30, col, UITheme.font_bold)
			gl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			ic_holder.add_child(gl)
		vbox.add_child(ic_holder)

		var name_lbl := UITheme.label(tr(String(info["name"])), 12, UITheme.TEXT, UITheme.font_caps)
		name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vbox.add_child(name_lbl)

		var idx := _nodes.size()
		panel.mouse_entered.connect(_on_node_hover.bind(idx))
		panel.mouse_exited.connect(_on_node_unhover.bind(idx))
		panel.gui_input.connect(_on_node_gui_input.bind(idx))
		add_child(panel)

		_nodes.append({
			"panel": panel, "style": st, "type": ptype, "color": col,
			"cd": cd_sec, "info": info, "idx": idx,
		})


func _layout_wheel() -> void:
	var c := size * 0.5
	if _hub_box != null:
		_hub_box.position = c - _hub_box.custom_minimum_size * 0.5
	var count := _nodes.size()
	if count == 0:
		return
	for i in count:
		var angle := -PI * 0.5 + (float(i) * TAU / float(count))
		var pos := c + Vector2(cos(angle), sin(angle)) * WHEEL_RADIUS - NODE_SIZE * 0.5
		var panel: PanelContainer = _nodes[i]["panel"]
		panel.position = pos


func _on_node_hover(idx: int) -> void:
	if _hovered_idx != idx:
		_hovered_idx = idx
		SFX.play_ui(get_tree(), "ui_hover", -24.0, 0.05)
		_refresh_node_states()
		_refresh_hub(true)
		queue_redraw()


func _on_node_unhover(idx: int) -> void:
	if _hovered_idx == idx:
		_hovered_idx = -1
		_refresh_node_states()
		_refresh_hub(true)
		queue_redraw()


func _on_node_gui_input(event: InputEvent, idx: int) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			_try_select(idx)
			get_viewport().set_input_as_handled()


func _is_cooling() -> bool:
	return _powerups != null and float(_powerups.pick_cd_remaining) > 0.01


func _is_knife_blocked(ptype: int) -> bool:
	return ptype == _powerups.Type.SPECIAL_GUN and NetworkManager.get_weapon_mode() == "knife"


func _try_select(idx: int) -> void:
	if _powerups == null or idx < 0 or idx >= _nodes.size():
		return
	var ptype: int = _nodes[idx]["type"]
	if _is_cooling() or _is_knife_blocked(ptype):
		_deny_flash = 1.0
		SFX.play_ui(get_tree(), "unlock_reset", -8.0, 1.0)
		queue_redraw()
		return
	SFX.play_ui(get_tree(), "ui_click", -8.0, 0.04)
	_powerups.request_pick_power(ptype)
	close()


func _refresh_node_states() -> void:
	var cooling := _is_cooling()
	for n: Dictionary in _nodes:
		var panel: PanelContainer = n["panel"]
		var st: StyleBoxFlat = n["style"]
		var col: Color = n["color"]
		var idx: int = n["idx"]
		var locked := cooling or _is_knife_blocked(int(n["type"]))
		var hov := idx == _hovered_idx and not locked
		panel.modulate.a = 0.40 if locked else 1.0
		panel.mouse_default_cursor_shape = Control.CURSOR_FORBIDDEN if locked else Control.CURSOR_POINTING_HAND
		var target_scale := Vector2(1.09, 1.09) if hov else Vector2.ONE
		panel.scale = panel.scale.lerp(target_scale, 0.35)
		panel.z_index = 5 if hov else 1
		st.border_color = col if hov else UITheme.BORDER
		st.bg_color = Color(0.11, 0.13, 0.16, 0.96) if hov else Color(UITheme.BG, 0.88)
		st.shadow_color = Color(col, 0.38) if hov else Color(0, 0, 0, 0.0)
		st.shadow_size = 16 if hov else 0


func _refresh_hub(force: bool) -> void:
	if _powerups == null:
		return
	var cooling := _is_cooling()
	if cooling:
		var rem: float = float(_powerups.pick_cd_remaining)
		var txt := "%.1fs" % rem
		if force or _last_hub_mode != "cool" or txt != _last_cd_text:
			_last_hub_mode = "cool"
			_last_cd_text = txt
			_hub_kicker.visible = true
			_hub_kicker.text = tr("YENİDEN DOLUM")
			_hub_kicker.add_theme_color_override("font_color", UITheme.TEXT_DIM)
			_hub_icon_holder.visible = false
			_hub_timer.visible = true
			_hub_timer.text = txt
			_hub_timer.add_theme_color_override("font_color", UITheme.ACCENT)
			_hub_title.visible = true
			var last_t: int = int(_powerups.pick_last_type)
			var last_info: Dictionary = _powerups.INFO.get(last_t, {})
			if not last_info.is_empty():
				_hub_title.text = tr(String(last_info["name"]))
				_hub_title.add_theme_color_override("font_color", Color(last_info["color"]))
			else:
				_hub_title.text = ""
			_hub_desc.visible = false
			_hub_pill.visible = false
	elif _hovered_idx >= 0 and _hovered_idx < _nodes.size():
		var mode_key := "hov_%d" % _hovered_idx
		if force or _last_hub_mode != mode_key:
			_last_hub_mode = mode_key
			var n: Dictionary = _nodes[_hovered_idx]
			var info: Dictionary = n["info"]
			var col: Color = n["color"]
			var ptype: int = int(n["type"])
			_hub_kicker.visible = false
			_hub_timer.visible = false
			_hub_icon_holder.visible = true
			for ch in _hub_icon_holder.get_children():
				ch.queue_free()
			var icon_id: String = ICONS.power_icon_id(ptype)
			if not icon_id.is_empty():
				_hub_icon_holder.add_child(ICONS.make(icon_id, 42.0, col))
			else:
				_hub_icon_holder.add_child(UITheme.label(String(info["glyph"]), 36, col, UITheme.font_bold))
			_hub_title.visible = true
			_hub_title.text = tr(String(info["name"]))
			_hub_title.add_theme_color_override("font_color", col)
			_hub_desc.visible = true
			if _is_knife_blocked(ptype):
				_hub_desc.text = tr("Bıçak modunda kullanılamaz")
			elif ptype == _powerups.Type.HEAL:
				# Açıklama biçim dizgisi ("+%d can"): oyuncunun güç ağacındaki iyileştirme miktarı
				var heal: float = POWER_TREES.mods_for(NetworkManager.get_local_id())["heal_amount"]
				_hub_desc.text = tr(String(info["desc"])) % int(heal)
			else:
				_hub_desc.text = tr(String(info["desc"]))
			_hub_pill.visible = true
			_hub_pill_lbl.text = tr("BEKLEME: %d sn") % int(n["cd"])
	else:
		var equipped: int = _powerups.get_item(NetworkManager.get_local_id())
		var eq_info: Dictionary = _powerups.INFO.get(equipped, {}) if equipped >= 0 else {}
		var idle_key := "idle_%d" % equipped
		if force or _last_hub_mode != idle_key:
			_last_hub_mode = idle_key
			_hub_kicker.visible = false
			_hub_desc.visible = false
			_hub_pill.visible = false
			if eq_info.is_empty():
				# Slot boşken sol alt güç slotuyla birebir aynı sade "— / BOŞ" görünümü
				_hub_icon_holder.visible = false
				_hub_timer.visible = true
				_hub_timer.text = "—"
				_hub_timer.add_theme_color_override("font_color", UITheme.TEXT_DIM)
				_hub_title.visible = true
				_hub_title.text = tr("BOŞ")
				_hub_title.add_theme_color_override("font_color", UITheme.TEXT_DIM)
			else:
				var eq_col: Color = eq_info["color"]
				_hub_timer.visible = false
				_hub_icon_holder.visible = true
				for ch in _hub_icon_holder.get_children():
					ch.queue_free()
				var icon_id: String = ICONS.power_icon_id(equipped)
				if not icon_id.is_empty():
					_hub_icon_holder.add_child(ICONS.make(icon_id, 46.0, eq_col))
				else:
					_hub_icon_holder.add_child(UITheme.label(String(eq_info["glyph"]), 40, eq_col, UITheme.font_bold))
				_hub_title.visible = true
				_hub_title.text = tr(String(eq_info["name"]))
				_hub_title.add_theme_color_override("font_color", eq_col)


func _draw() -> void:
	if not visible:
		return
	var c := size * 0.5
	# Hafif karanlık cam arka plan
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.016, 0.024, 0.032, 0.44))
	# Dış kesikli çember (taktik halka)
	var outer_r := WHEEL_RADIUS + 4.0
	var segs := 36
	for s in segs:
		var a0 := float(s) * TAU / float(segs)
		var a1 := a0 + (TAU / float(segs)) * 0.52
		draw_arc(c, outer_r, a0, a1, 4, Color(1, 1, 1, 0.14), 1.5, true)
	# Merkez hub dairesi
	draw_circle(c, HUB_RADIUS, Color(UITheme.BG, 0.92))
	draw_arc(c, HUB_RADIUS, 0.0, TAU, 64, Color(1, 1, 1, 0.16), 2.0, true)

	# Durum halkası (ret flaşı / bekleme geri sayımı / hover rengi / hazır fosfor yeşili)
	if _deny_flash > 0.01:
		draw_arc(c, HUB_RADIUS + 3.0, 0.0, TAU, 64, Color(UITheme.DANGER, _deny_flash * 0.9), 4.0, true)
	elif _is_cooling():
		var total := maxf(float(_powerups.pick_cd_total), 0.1)
		var ratio := clampf(float(_powerups.pick_cd_remaining) / total, 0.0, 1.0)
		draw_arc(c, HUB_RADIUS + 3.0, -PI * 0.5, -PI * 0.5 + TAU * ratio, maxi(8, int(64.0 * ratio)), UITheme.ACCENT, 4.5, true)
	elif _hovered_idx >= 0 and _hovered_idx < _nodes.size():
		var col: Color = _nodes[_hovered_idx]["color"]
		draw_arc(c, HUB_RADIUS + 3.0, 0.0, TAU, 64, Color(col, 0.72), 3.5, true)
	else:
		var eq_type: int = _powerups.get_item(NetworkManager.get_local_id()) if _powerups != null else -1
		var eq_info: Dictionary = _powerups.INFO.get(eq_type, {}) if (_powerups != null and eq_type >= 0) else {}
		var ring_col: Color = Color(eq_info["color"], 0.6) if not eq_info.is_empty() else Color(1, 1, 1, 0.28)
		draw_arc(c, HUB_RADIUS + 3.0, 0.0, TAU, 64, ring_col, 2.5, true)
