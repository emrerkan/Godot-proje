## QuestTreeCanvas.gd — Dinamik LiveOps DAG (Görev Ağacı) Tuvali.
## "Sis & Cam" görsel dili: 4 durumlu renk körlüğü dostu düğümler (locked / active / completed / claimed),
## 3 kademeli LiveOps ölçekleme (4×4 standart, 5×5 kompakt, 6+ pan & zoom), 45° pahlı çoklu-ebeveyn
## bağlantıları ve `[VE]` / `◇VEYA◇` birleşme kapıları, klavye/gamepad topoloji odağı.
## Sınıf adı YOK (global class cache'e bağımlı olmasın) — kullanan dosya `preload` eder.

extends Control

signal node_selected(quest_id: String)

const ICONS := preload("res://scenes/ui/IconSet.gd")
const LANG := preload("res://scenes/settings/Lang.gd")

const DONE_COLOR := Color(0.40, 0.82, 0.47)           # #66D178 — sakin yeşil (claimed)
const BAR_FILL := Color(0.93, 0.95, 0.97, 0.92)       # aktif ilerleme çubuğu
const BAR_BG := Color(1.0, 1.0, 1.0, 0.10)
const NODE_RADIUS := 4

const STD_NODE_SIZE := Vector2(192.0, 92.0)
const STD_COL_STEP := 264.0
const STD_ROW_STEP := 136.0

const CMP_NODE_SIZE := Vector2(174.0, 84.0)
const CMP_COL_STEP := 216.0
const CMP_ROW_STEP := 114.0

const WORLD_PAD := Vector2(28.0, 28.0)
const BOTTOM_HUD_CLEARANCE := 46.0
const ZOOM_MIN := 0.50
const ZOOM_MAX := 1.15
const ZOOM_STEP := 0.12
const PAN_THRESHOLD := 6.0
const PULSE_PERIOD := 2.6
const FLASH_TIME := 0.45
const CHAMFER_PX := 7.0
const GATE_OFFSET_STD := 36.0
const AND_GATE_STD := Vector2(36.0, 20.0)
const OR_GATE_STD := Vector2(50.0, 20.0)
const AND_GATE_CMP := Vector2(28.0, 18.0)
const OR_GATE_CMP := Vector2(38.0, 18.0)
const DASH_LEN := 8.0

var _world: Control
var _hud_layer: Control
var _legend_labels: Dictionary = {}       # key → Label
var _fit_btn: Button

var _nodes_by_id: Dictionary = {}         # quest_id → Dictionary
var _node_order: Array[String] = []
var _grid_pos: Dictionary = {}            # quest_id → Vector2i(col, row)
var _occupied: Dictionary = {}            # Vector2i(col, row) → quest_id
var _children_map: Dictionary = {}        # quest_id → Array[String]
var _node_widgets: Dictionary = {}        # quest_id → Dictionary(btn, icon, title, bar, status_lbl, diamond, ...)

var _selected_id: String = ""
var _grid_cols: int = 0
var _grid_rows: int = 0
var _node_size: Vector2 = STD_NODE_SIZE
var _col_step: float = STD_COL_STEP
var _row_step: float = STD_ROW_STEP
var _compact_nodes: bool = false
var _is_large_tree: bool = false

var _zoom: float = 1.0
var _pan: Vector2 = Vector2.ZERO
var _pending_fit: bool = false
var _user_moved_camera: bool = false
var _cam_tween: Tween

var _drag_candidate: bool = false
var _dragging: bool = false
var _drag_start: Vector2 = Vector2.ZERO
var _pan_start: Vector2 = Vector2.ZERO
var _suppress_next_click: bool = false

var _has_completed_nodes: bool = false
var _pulse_time: float = 0.0
var _built: bool = false


func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	set_process(false)
	_build_layers()
	resized.connect(_on_resized)
	_built = true
	if _pending_fit:
		fit_to_view()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and _built:
		_refresh_static_texts()
		_refresh_all_nodes()
		queue_redraw()


func _process(delta: float) -> void:
	if not _has_completed_nodes or not is_visible_in_tree():
		return
	_pulse_time += delta
	var phase: float = 0.5 + 0.5 * sin(_pulse_time * TAU / PULSE_PERIOD)
	for qid: String in _node_order:
		var node_data: Dictionary = _nodes_by_id.get(qid, {})
		if _node_status(node_data) != "completed":
			continue
		var w: Dictionary = _node_widgets.get(qid, {})
		if w.is_empty():
			continue
		var btn: Button = w["btn"] as Button
		if not is_instance_valid(btn):
			continue
		var is_sel: bool = qid == _selected_id
		var alpha: float = lerpf(0.76, 1.0, phase) if is_sel else lerpf(0.56, 1.0, phase)
		var col: Color = Color(UITheme.ACCENT.lightened(0.12 * phase), alpha)
		var sb_norm: StyleBoxFlat = w["sb_norm"] as StyleBoxFlat
		var sb_hover: StyleBoxFlat = w["sb_hover"] as StyleBoxFlat
		sb_norm.border_color = col
		sb_hover.border_color = col.lightened(0.18)
		btn.queue_redraw()


# ─────────────────────────────────────────────
#  Public API
# ─────────────────────────────────────────────

## Yeni bir görev ağacı yükler, düğümleri kurar ve kamerayı ağaca sığdırır.
func set_tree_data(nodes: Array[Dictionary], selected_id: String = "") -> void:
	if not _built:
		_build_layers()
		_built = true
	_kill_cam_tween()
	_ingest_nodes(nodes)
	_choose_tier()
	_selected_id = _resolve_selected_id(selected_id)
	_rebuild_nodes()
	_refresh_all_nodes()
	_wire_focus_neighbors()
	_user_moved_camera = false
	fit_to_view()
	queue_redraw()


## Aynı ağaçta durum/ilerleme/dil değişince kamerayı bozmadan düğümleri ve bağlantıları yeniler.
func refresh_tree_data(nodes: Array[Dictionary], selected_id: String = "") -> void:
	if not _built:
		set_tree_data(nodes, selected_id)
		return

	var incoming_ids: Array[String] = []
	for n: Dictionary in nodes:
		var qid: String = _node_id(n)
		if qid != "":
			incoming_ids.append(qid)

	if incoming_ids != _node_order:
		var had_nodes: bool = not _node_order.is_empty()
		var prev_pan: Vector2 = _pan
		var prev_zoom: float = _zoom
		var prev_user_moved: bool = _user_moved_camera
		_ingest_nodes(nodes)
		_choose_tier()
		_selected_id = _resolve_selected_id(selected_id if selected_id != "" else _selected_id)
		_rebuild_nodes()
		_refresh_all_nodes()
		_wire_focus_neighbors()
		if had_nodes and prev_user_moved:
			_zoom = prev_zoom
			_pan = prev_pan
			_clamp_pan()
			_apply_transform()
		else:
			fit_to_view()
		queue_redraw()
		return

	for n: Dictionary in nodes:
		var qid: String = _node_id(n)
		if qid != "":
			_nodes_by_id[qid] = n
	if selected_id != "" and _nodes_by_id.has(selected_id):
		_selected_id = selected_id
	elif _selected_id == "" or not _nodes_by_id.has(_selected_id):
		_selected_id = _resolve_selected_id("")
	_refresh_all_nodes()
	queue_redraw()


## Ön koşul `[GİT →]` zıplaması veya programatik seçim: düğümü seçer, ekrana getirir ve isteğe bağlı 0.45 sn parlatır.
func select_and_highlight(quest_id: String, flash: bool = false) -> void:
	if not _nodes_by_id.has(quest_id):
		return
	var prev_id: String = _selected_id
	_selected_id = quest_id
	_refresh_all_nodes()
	queue_redraw()
	_ensure_node_visible(quest_id, true)
	if flash:
		_flash_node(quest_id)
	if prev_id != quest_id:
		node_selected.emit(quest_id)


## Ağacı mevcut tuval alanına sığdırıp ortalar.
func fit_to_view() -> void:
	_kill_cam_tween()
	_user_moved_camera = false
	if size.x < 10.0 or size.y < 10.0:
		_pending_fit = true
		return
	_pending_fit = false
	if _node_order.is_empty():
		_zoom = 1.0
		_pan = Vector2.ZERO
		_apply_transform()
		return

	var bounds: Rect2 = _world_bounds()
	var margin: Vector2 = Vector2(20.0, 18.0)
	var avail_w: float = maxf(size.x - margin.x * 2.0, 64.0)
	var avail_h: float = maxf(size.y - margin.y * 2.0 - BOTTOM_HUD_CLEARANCE, 64.0)

	var content_w: float = maxf(bounds.size.x, 1.0)
	var content_h: float = maxf(bounds.size.y, 1.0)
	var fit_z: float = minf(avail_w / content_w, avail_h / content_h)

	if not _is_large_tree and fit_z >= 1.0:
		_zoom = 1.0
	else:
		_zoom = clampf(fit_z, ZOOM_MIN, 1.0)

	var scaled_size: Vector2 = bounds.size * _zoom
	var target_origin := Vector2(
		(size.x - scaled_size.x) * 0.5,
		(size.y - BOTTOM_HUD_CLEARANCE - scaled_size.y) * 0.5
	)
	_pan = target_origin - bounds.position * _zoom
	_apply_transform()


## İlk klavye/gamepad odak hedefini döndürür.
func get_initial_focus_target() -> Control:
	if _selected_id != "" and _node_widgets.has(_selected_id):
		var sel_btn: Button = _node_widgets[_selected_id]["btn"] as Button
		if is_instance_valid(sel_btn):
			return sel_btn
	for qid: String in _node_order:
		var w: Dictionary = _node_widgets.get(qid, {})
		if w.has("btn") and is_instance_valid(w["btn"]):
			return w["btn"] as Control
	return null


## Ödül alma (claim) FX'i için düğümün ekran/global merkezini döndürür.
func get_node_global_center(quest_id: String) -> Vector2:
	if _node_widgets.has(quest_id):
		var btn: Button = _node_widgets[quest_id]["btn"] as Button
		if is_instance_valid(btn):
			return btn.get_global_transform() * (btn.size * 0.5)
	return get_global_transform() * (size * 0.5)


# ─────────────────────────────────────────────
#  Katman & Alt Kontrol Kurulumu
# ─────────────────────────────────────────────

func _build_layers() -> void:
	if _world != null:
		return
	_world = Control.new()
	_world.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_world)

	_hud_layer = Control.new()
	_hud_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hud_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hud_layer)

	_build_legend_bar()
	_build_zoom_bar()
	_refresh_static_texts()


func _build_legend_bar() -> void:
	var bar := PanelContainer.new()
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	bar.grow_horizontal = Control.GROW_DIRECTION_END
	bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bar.offset_left = 10.0
	bar.offset_right = 10.0
	bar.offset_top = -10.0
	bar.offset_bottom = -10.0
	bar.add_theme_stylebox_override(
		"panel",
		UITheme.style(Color(0.05, 0.06, 0.07, 0.76), NODE_RADIUS, UITheme.BORDER, 1, 10.0, 5.0)
	)
	_hud_layer.add_child(bar)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(row)

	var entries: Array[Array] = [
		["locked", "lock", Color(UITheme.TEXT_DIM, 0.78), "KİLİTLİ"],
		["active", "dot", UITheme.TEXT, "AKTİF"],
		["completed", "diamond", UITheme.ACCENT, "HAZIR"],
		["claimed", "check", DONE_COLOR, "ÖDÜL ALINDI"],
	]
	for e: Array in entries:
		var item := HBoxContainer.new()
		item.add_theme_constant_override("separation", 5)
		item.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(item)

		var col: Color = e[2] as Color
		item.add_child(ICONS.make(String(e[1]), 12.0, col))
		var lbl := UITheme.label("", 12, col, UITheme.font_caps)
		lbl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		item.add_child(lbl)
		_legend_labels[String(e[0])] = {"lbl": lbl, "key": String(e[3])}


func _build_zoom_bar() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	row.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	row.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	row.grow_vertical = Control.GROW_DIRECTION_BEGIN
	row.offset_left = -10.0
	row.offset_right = -10.0
	row.offset_top = -10.0
	row.offset_bottom = -10.0
	_hud_layer.add_child(row)

	var btn_minus := _make_cam_button("-", Vector2(30.0, 28.0), UITheme.font_mono, 15)
	btn_minus.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	btn_minus.pressed.connect(func() -> void: _zoom_around(size * 0.5, -ZOOM_STEP))
	row.add_child(btn_minus)

	_fit_btn = _make_cam_button("", Vector2(68.0, 28.0), UITheme.font_caps, 12)
	_fit_btn.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_fit_btn.pressed.connect(fit_to_view)
	row.add_child(_fit_btn)

	var btn_plus := _make_cam_button("+", Vector2(30.0, 28.0), UITheme.font_mono, 15)
	btn_plus.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	btn_plus.pressed.connect(func() -> void: _zoom_around(size * 0.5, ZOOM_STEP))
	row.add_child(btn_plus)


func _make_cam_button(label_txt: String, min_sz: Vector2, font: Font, font_sz: int) -> Button:
	var b := Button.new()
	b.text = label_txt
	b.custom_minimum_size = min_sz
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_override("font", font)
	b.add_theme_font_size_override("font_size", font_sz)
	var st_norm := UITheme.style(Color(0.05, 0.06, 0.07, 0.78), NODE_RADIUS, Color(1.0, 1.0, 1.0, 0.24), 1, 8.0, 3.0)
	var st_hover := UITheme.style(Color(1.0, 1.0, 1.0, 0.14), NODE_RADIUS, Color(1.0, 1.0, 1.0, 0.65), 1, 8.0, 3.0)
	var st_press := UITheme.style(Color(1.0, 1.0, 1.0, 0.24), NODE_RADIUS, Color.WHITE, 1, 8.0, 3.0)
	b.add_theme_stylebox_override("normal", st_norm)
	b.add_theme_stylebox_override("hover", st_hover)
	b.add_theme_stylebox_override("pressed", st_press)
	b.add_theme_stylebox_override("hover_pressed", st_press)
	b.add_theme_color_override("font_color", UITheme.TEXT_DIM)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_pressed_color", Color.WHITE)
	return b


func _refresh_static_texts() -> void:
	for k: String in _legend_labels:
		var entry: Dictionary = _legend_labels[k]
		var lbl: Label = entry["lbl"] as Label
		if is_instance_valid(lbl):
			lbl.text = tr(String(entry["key"]))
	if is_instance_valid(_fit_btn):
		_fit_btn.text = tr("SIĞDIR")


# ─────────────────────────────────────────────
#  Veri Normalleştirme & Topolojik Fallback
# ─────────────────────────────────────────────

func _ingest_nodes(nodes: Array[Dictionary]) -> void:
	_nodes_by_id.clear()
	_node_order.clear()
	_grid_pos.clear()
	_occupied.clear()
	_children_map.clear()

	for n: Dictionary in nodes:
		var qid: String = _node_id(n)
		if qid == "" or _nodes_by_id.has(qid):
			continue
		_nodes_by_id[qid] = n
		_node_order.append(qid)
		_children_map[qid] = []

	for qid: String in _node_order:
		for pid: String in _valid_prereqs(qid):
			var ch_arr: Array = _children_map[pid]
			if not ch_arr.has(qid):
				ch_arr.append(qid)

	# Ham koordinatları oku (-1 = eksik)
	var raw_coords: Dictionary = {}
	var any_missing: bool = false
	for qid: String in _node_order:
		var n: Dictionary = _nodes_by_id[qid]
		var c: int = _raw_coord(n, "ui_col")
		var r: int = _raw_coord(n, "ui_row")
		raw_coords[qid] = Vector2i(c, r)
		if c < 0 or r < 0:
			any_missing = true

	# Topolojik derinlik fallback'i (eksik ui_col / ui_row için)
	if any_missing:
		var depths: Dictionary = {}
		var visiting: Dictionary = {}
		for qid: String in _node_order:
			_compute_depth(qid, depths, visiting)

		var used_slots: Dictionary = {}
		for qid: String in _node_order:
			var rc: Vector2i = raw_coords[qid]
			if rc.x >= 0 and rc.y >= 0:
				used_slots[rc] = true

		for qid: String in _node_order:
			var rc: Vector2i = raw_coords[qid]
			var col: int = rc.x if rc.x >= 0 else int(depths.get(qid, 0))
			var row: int = rc.y
			if row < 0:
				row = 0
				while used_slots.has(Vector2i(col, row)):
					row += 1
			var final_slot := Vector2i(col, row)
			used_slots[final_slot] = true
			raw_coords[qid] = final_slot

	if _node_order.is_empty():
		_grid_cols = 0
		_grid_rows = 0
		return

	# Min col/row → 0 normalize et + nadir koordinat çakışmasını çöz
	var min_col: int = 1000000
	var min_row: int = 1000000
	for qid: String in _node_order:
		var p: Vector2i = raw_coords[qid]
		min_col = mini(min_col, p.x)
		min_row = mini(min_row, p.y)

	var max_col: int = 0
	var max_row: int = 0
	for qid: String in _node_order:
		var p: Vector2i = raw_coords[qid]
		var col: int = p.x - min_col
		var row: int = p.y - min_row
		while _occupied.has(Vector2i(col, row)):
			row += 1
		var norm := Vector2i(col, row)
		_grid_pos[qid] = norm
		_occupied[norm] = qid
		max_col = maxi(max_col, col)
		max_row = maxi(max_row, row)

	_grid_cols = max_col + 1
	_grid_rows = max_row + 1


func _compute_depth(qid: String, depths: Dictionary, visiting: Dictionary) -> int:
	if depths.has(qid):
		return int(depths[qid])
	if visiting.has(qid):
		return 0   # döngü koruması
	visiting[qid] = true
	var best: int = 0
	for pid: String in _valid_prereqs(qid):
		best = maxi(best, _compute_depth(pid, depths, visiting) + 1)
	visiting.erase(qid)
	depths[qid] = best
	return best


func _choose_tier() -> void:
	if _grid_cols <= 4 and _grid_rows <= 4:
		_node_size = STD_NODE_SIZE
		_col_step = STD_COL_STEP
		_row_step = STD_ROW_STEP
		_compact_nodes = false
		_is_large_tree = false
	elif _grid_cols <= 5 and _grid_rows <= 5:
		_node_size = CMP_NODE_SIZE
		_col_step = CMP_COL_STEP
		_row_step = CMP_ROW_STEP
		_compact_nodes = true
		_is_large_tree = false
	else:
		_node_size = STD_NODE_SIZE
		_col_step = STD_COL_STEP
		_row_step = STD_ROW_STEP
		_compact_nodes = false
		_is_large_tree = true


func _resolve_selected_id(preferred: String) -> String:
	if preferred != "" and _nodes_by_id.has(preferred):
		return preferred
	for qid: String in _node_order:
		if _node_status(_nodes_by_id[qid]) == "completed":
			return qid
	for qid: String in _node_order:
		if _node_status(_nodes_by_id[qid]) == "active":
			return qid
	return _node_order[0] if not _node_order.is_empty() else ""


# ─────────────────────────────────────────────
#  Düğüm Kartları Kurulumu & Yenileme
# ─────────────────────────────────────────────

func _rebuild_nodes() -> void:
	for qid: String in _node_widgets:
		var w: Dictionary = _node_widgets[qid]
		var tw: Tween = w.get("flash_tw", null) as Tween
		if tw != null and tw.is_valid():
			tw.kill()
	for child: Node in _world.get_children():
		child.queue_free()
	_node_widgets.clear()

	var pad_h: int = 8 if _compact_nodes else 10
	var pad_v: int = 6 if _compact_nodes else 8
	var icon_px: float = 18.0 if _compact_nodes else 22.0
	var title_fs: int = 14 if _compact_nodes else 15
	var stat_fs: int = 12 if _compact_nodes else 13

	for qid: String in _node_order:
		var btn := Button.new()
		btn.position = _node_world_pos(qid)
		btn.size = _node_size
		btn.custom_minimum_size = _node_size
		btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		btn.focus_mode = Control.FOCUS_ALL
		btn.add_theme_stylebox_override("focus", _ring_style())
		btn.pressed.connect(_on_node_pressed.bind(qid))
		btn.focus_entered.connect(_on_node_focus_entered.bind(qid))
		btn.gui_input.connect(_on_node_gui_input.bind(qid, btn))
		_world.add_child(btn)

		var margin := MarginContainer.new()
		margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		margin.add_theme_constant_override("margin_left", pad_h)
		margin.add_theme_constant_override("margin_right", pad_h)
		margin.add_theme_constant_override("margin_top", pad_v)
		margin.add_theme_constant_override("margin_bottom", pad_v)
		margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
		btn.add_child(margin)

		var vbox := VBoxContainer.new()
		vbox.add_theme_constant_override("separation", 4 if _compact_nodes else 6)
		vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
		margin.add_child(vbox)

		var top_row := HBoxContainer.new()
		top_row.add_theme_constant_override("separation", 7 if _compact_nodes else 8)
		top_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
		top_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vbox.add_child(top_row)

		var ic: Control = ICONS.make("star", icon_px, UITheme.TEXT)
		top_row.add_child(ic)

		var title_lbl := UITheme.label("", title_fs, UITheme.TEXT, UITheme.font_bold)
		title_lbl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		title_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		title_lbl.max_lines_visible = 2
		title_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		title_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		title_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
		title_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		top_row.add_child(title_lbl)

		# Tamamlanan düğümlerde sağ üst elmasla metin çakışmasını önleyen boşluk
		var corner_pad := Control.new()
		corner_pad.custom_minimum_size = Vector2(10.0, 0.0)
		corner_pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
		corner_pad.visible = false
		top_row.add_child(corner_pad)

		var bot_row := HBoxContainer.new()
		bot_row.add_theme_constant_override("separation", 8)
		bot_row.alignment = BoxContainer.ALIGNMENT_CENTER
		bot_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vbox.add_child(bot_row)

		var bar := ProgressBar.new()
		bar.min_value = 0.0
		bar.max_value = 1.0
		bar.step = 0.001
		bar.value = 0.0
		bar.show_percentage = false
		bar.custom_minimum_size = Vector2(0.0, 4.0)
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.add_theme_stylebox_override("background", UITheme.style(BAR_BG, 0))
		bar.add_theme_stylebox_override("fill", UITheme.style(BAR_FILL, 0))
		bot_row.add_child(bar)

		var status_lbl := UITheme.label("", stat_fs, UITheme.TEXT_DIM, UITheme.font_mono)
		status_lbl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		status_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		status_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bot_row.add_child(status_lbl)

		# Sağ üst 10 px kehribar elmas (yalnızca `completed` durumunda)
		var diamond: Control = ICONS.make("diamond", 10.0, UITheme.ACCENT)
		diamond.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
		diamond.offset_left = -16.0
		diamond.offset_right = -6.0
		diamond.offset_top = 6.0
		diamond.offset_bottom = 16.0
		diamond.visible = false
		btn.add_child(diamond)

		_node_widgets[qid] = {
			"btn": btn,
			"icon": ic,
			"title": title_lbl,
			"corner_pad": corner_pad,
			"bar": bar,
			"status_lbl": status_lbl,
			"diamond": diamond,
			"sb_norm": StyleBoxFlat.new(),
			"sb_hover": StyleBoxFlat.new(),
			"flash_tw": null,
		}


func _refresh_all_nodes() -> void:
	var any_completed: bool = false
	for qid: String in _node_order:
		var node_data: Dictionary = _nodes_by_id.get(qid, {})
		var w: Dictionary = _node_widgets.get(qid, {})
		if w.is_empty():
			continue
		var st: String = _node_status(node_data)
		if st == "completed":
			any_completed = true
		var is_sel: bool = qid == _selected_id
		_apply_node_visuals(node_data, w, st, is_sel)

	_has_completed_nodes = any_completed
	set_process(_has_completed_nodes)


func _apply_node_visuals(node_data: Dictionary, w: Dictionary, st: String, is_sel: bool) -> void:
	var btn: Button = w["btn"] as Button
	var ic: Control = w["icon"] as Control
	var title_lbl: Label = w["title"] as Label
	var corner_pad: Control = w["corner_pad"] as Control
	var bar: ProgressBar = w["bar"] as ProgressBar
	var status_lbl: Label = w["status_lbl"] as Label
	var diamond: Control = w["diamond"] as Control

	var cur: int = _node_current(node_data)
	var tgt: int = _node_target(node_data)
	var ratio: float = clampf(float(cur) / float(maxi(tgt, 1)), 0.0, 1.0)

	title_lbl.text = _resolve_node_title(node_data)

	var bg: Color
	var border_col: Color
	var hover_border: Color
	var border_w: int
	var icon_id: String
	var icon_col: Color
	var title_col: Color

	match st:
		"locked":
			bg = Color(0.06, 0.07, 0.08, 0.42)
			border_col = Color(1.0, 1.0, 1.0, 0.65) if is_sel else Color(1.0, 1.0, 1.0, 0.20)
			hover_border = Color(1.0, 1.0, 1.0, 0.80) if is_sel else Color(1.0, 1.0, 1.0, 0.38)
			border_w = 3 if is_sel else 1
			icon_id = "lock"
			icon_col = Color(UITheme.TEXT_DIM, 0.72)
			title_col = Color(UITheme.TEXT_DIM, 0.75)
			bar.visible = false
			status_lbl.text = tr("KİLİTLİ")
			status_lbl.add_theme_color_override("font_color", Color(UITheme.TEXT_DIM, 0.72))
			diamond.visible = false
			corner_pad.visible = false
		"completed":
			bg = Color(UITheme.ACCENT, 0.09)
			border_col = UITheme.ACCENT
			hover_border = UITheme.ACCENT.lightened(0.2)
			border_w = 3 if is_sel else 2
			icon_id = _node_icon_id(node_data)
			icon_col = UITheme.ACCENT
			title_col = UITheme.TEXT
			bar.visible = true
			bar.value = 1.0
			bar.add_theme_stylebox_override("fill", UITheme.style(UITheme.ACCENT, 0))
			status_lbl.text = "%d/%d" % [cur, tgt]
			status_lbl.add_theme_color_override("font_color", UITheme.ACCENT)
			diamond.visible = true
			corner_pad.visible = true
		"claimed":
			bg = Color(DONE_COLOR, 0.06)
			border_col = DONE_COLOR if is_sel else Color(DONE_COLOR, 0.62)
			hover_border = DONE_COLOR.lightened(0.18)
			border_w = 3 if is_sel else 2
			icon_id = "check"
			icon_col = DONE_COLOR
			title_col = Color(UITheme.TEXT, 0.86)
			bar.visible = true
			bar.value = 1.0
			bar.add_theme_stylebox_override("fill", UITheme.style(DONE_COLOR, 0))
			status_lbl.text = tr("ÖDÜL ALINDI")
			status_lbl.add_theme_color_override("font_color", DONE_COLOR)
			diamond.visible = false
			corner_pad.visible = false
		_:  # "active"
			bg = Color(0.06, 0.07, 0.08, 0.56)
			border_col = UITheme.FRAME if is_sel else Color(1.0, 1.0, 1.0, 0.44)
			hover_border = Color.WHITE if is_sel else Color(1.0, 1.0, 1.0, 0.72)
			border_w = 3 if is_sel else 2
			icon_id = _node_icon_id(node_data)
			icon_col = UITheme.TEXT
			title_col = UITheme.TEXT
			bar.visible = true
			bar.value = ratio
			bar.add_theme_stylebox_override("fill", UITheme.style(BAR_FILL, 0))
			status_lbl.text = "%d/%d" % [cur, tgt]
			status_lbl.add_theme_color_override("font_color", UITheme.TEXT_DIM)
			diamond.visible = false
			corner_pad.visible = false

	ic.set("icon_id", icon_id)
	ic.set("color", icon_col)
	title_lbl.add_theme_color_override("font_color", title_col)

	var sb_norm: StyleBoxFlat = UITheme.style(bg, NODE_RADIUS, border_col, border_w)
	var sb_hover: StyleBoxFlat = UITheme.style(bg.lightened(0.05), NODE_RADIUS, hover_border, border_w)
	w["sb_norm"] = sb_norm
	w["sb_hover"] = sb_hover

	btn.add_theme_stylebox_override("normal", sb_norm)
	btn.add_theme_stylebox_override("pressed", sb_norm)
	btn.add_theme_stylebox_override("disabled", sb_norm)
	btn.add_theme_stylebox_override("hover", sb_hover)
	btn.add_theme_stylebox_override("hover_pressed", sb_hover)


func _ring_style() -> StyleBoxFlat:
	var s := UITheme.style(Color.TRANSPARENT, NODE_RADIUS, UITheme.FRAME, 2)
	s.draw_center = false
	s.set_expand_margin_all(3.0)
	return s


func _flash_node(quest_id: String) -> void:
	var w: Dictionary = _node_widgets.get(quest_id, {})
	if w.is_empty():
		return
	var btn: Button = w["btn"] as Button
	if not is_instance_valid(btn):
		return
	var prev: Tween = w.get("flash_tw", null) as Tween
	if prev != null and prev.is_valid():
		prev.kill()
	btn.modulate = Color(1.45, 1.45, 1.45, 1.0)
	var tw: Tween = create_tween()
	tw.tween_property(btn, "modulate", Color.WHITE, FLASH_TIME).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	w["flash_tw"] = tw


# ─────────────────────────────────────────────
#  Klavye / Gamepad Topoloji Odağı
# ─────────────────────────────────────────────

func _wire_focus_neighbors() -> void:
	for qid: String in _node_order:
		var w: Dictionary = _node_widgets.get(qid, {})
		if w.is_empty():
			continue
		var btn: Button = w["btn"] as Button
		var gp: Vector2i = _grid_pos[qid]
		var prereqs: Array[String] = _valid_prereqs(qid)
		var children: Array = _children_map.get(qid, [])

		var left_id: String = _find_horizontal_neighbor(qid, gp, -1, prereqs)
		var right_id: String = _find_horizontal_neighbor(qid, gp, 1, children)
		var up_id: String = _find_vertical_neighbor(qid, gp, -1)
		var down_id: String = _find_vertical_neighbor(qid, gp, 1)

		btn.focus_neighbor_left = _path_to_btn(btn, left_id)
		btn.focus_neighbor_right = _path_to_btn(btn, right_id)
		btn.focus_neighbor_top = _path_to_btn(btn, up_id)
		btn.focus_neighbor_bottom = _path_to_btn(btn, down_id)


func _find_horizontal_neighbor(qid: String, gp: Vector2i, dir: int, preferred: Array) -> String:
	var best_id: String = ""
	var best_score: int = 100000000
	for other: String in _node_order:
		if other == qid:
			continue
		var op: Vector2i = _grid_pos[other]
		var dc: int = (op.x - gp.x) * dir
		if dc <= 0:
			continue
		var dr: int = absi(op.y - gp.y)
		var bonus: int = 0 if preferred.has(other) else 25
		var score: int = dc * 100 + dr * 12 + bonus
		if score < best_score:
			best_score = score
			best_id = other
	return best_id


func _find_vertical_neighbor(qid: String, gp: Vector2i, dir: int) -> String:
	var best_id: String = ""
	var best_dr: int = 1000000
	for other: String in _node_order:
		if other == qid:
			continue
		var op: Vector2i = _grid_pos[other]
		if op.x != gp.x:
			continue
		var dr: int = (op.y - gp.y) * dir
		if dr > 0 and dr < best_dr:
			best_dr = dr
			best_id = other
	return best_id


func _path_to_btn(from_btn: Button, target_id: String) -> NodePath:
	if target_id == "" or not _node_widgets.has(target_id):
		return NodePath()
	var target_btn: Button = _node_widgets[target_id]["btn"] as Button
	if not is_instance_valid(target_btn):
		return NodePath()
	return from_btn.get_path_to(target_btn)


# ─────────────────────────────────────────────
#  Girdi, Pan & Zoom
# ─────────────────────────────────────────────

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_zoom_around(mb.position, ZOOM_STEP)
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_zoom_around(mb.position, -ZOOM_STEP)
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_begin_drag(mb.position)
				accept_event()
			else:
				_end_drag()
				accept_event()
	elif event is InputEventMouseMotion and _drag_candidate:
		var mm := event as InputEventMouseMotion
		if _update_drag(mm.position):
			accept_event()


func _on_node_gui_input(event: InputEvent, _quest_id: String, btn: Button) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_zoom_around(get_local_mouse_position(), ZOOM_STEP)
			btn.accept_event()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_zoom_around(get_local_mouse_position(), -ZOOM_STEP)
			btn.accept_event()
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_begin_drag(get_local_mouse_position())
			else:
				if _dragging:
					_suppress_next_click = true
				_end_drag()
	elif event is InputEventMouseMotion and _drag_candidate:
		if _update_drag(get_local_mouse_position()):
			btn.accept_event()


func _begin_drag(local_pos: Vector2) -> void:
	_kill_cam_tween()
	_suppress_next_click = false
	_drag_candidate = true
	_dragging = false
	_drag_start = local_pos
	_pan_start = _pan


func _update_drag(local_pos: Vector2) -> bool:
	var delta: Vector2 = local_pos - _drag_start
	if not _dragging and delta.length() >= PAN_THRESHOLD:
		_dragging = true
		_user_moved_camera = true
	if _dragging:
		_pan = _pan_start + delta
		_clamp_pan()
		_apply_transform()
		return true
	return false


func _end_drag() -> void:
	_drag_candidate = false
	_dragging = false


func _zoom_around(anchor: Vector2, delta_zoom: float) -> void:
	_kill_cam_tween()
	var old_zoom: float = _zoom
	var new_zoom: float = clampf(_zoom + delta_zoom, ZOOM_MIN, ZOOM_MAX)
	if is_equal_approx(old_zoom, new_zoom):
		return
	var world_pt: Vector2 = (anchor - _pan) / old_zoom
	_zoom = new_zoom
	_pan = anchor - world_pt * _zoom
	_user_moved_camera = true
	_clamp_pan()
	_apply_transform()


func _clamp_pan() -> void:
	if _node_order.is_empty() or size.x < 10.0 or size.y < 10.0:
		return
	var bounds: Rect2 = _world_bounds()
	var scaled_min: Vector2 = bounds.position * _zoom
	var scaled_max: Vector2 = bounds.end * _zoom
	var keep_visible: float = 84.0
	var usable_h: float = maxf(size.y - BOTTOM_HUD_CLEARANCE, 64.0)

	var min_x: float = keep_visible - scaled_max.x
	var max_x: float = size.x - keep_visible - scaled_min.x
	if min_x <= max_x:
		_pan.x = clampf(_pan.x, min_x, max_x)
	else:
		_pan.x = (size.x - (scaled_max.x - scaled_min.x)) * 0.5 - scaled_min.x

	var min_y: float = keep_visible - scaled_max.y
	var max_y: float = usable_h - keep_visible - scaled_min.y
	if min_y <= max_y:
		_pan.y = clampf(_pan.y, min_y, max_y)
	else:
		_pan.y = (usable_h - (scaled_max.y - scaled_min.y)) * 0.5 - scaled_min.y


func _ensure_node_visible(quest_id: String, animate: bool) -> void:
	if not _grid_pos.has(quest_id) or size.x < 10.0 or size.y < 10.0:
		return
	var wp: Vector2 = _node_world_pos(quest_id)
	var rect_c := Rect2(_w2c(wp), _node_size * _zoom)
	var pad := Vector2(28.0, 24.0)
	var usable_h: float = maxf(size.y - BOTTOM_HUD_CLEARANCE, 64.0)

	var shift := Vector2.ZERO
	if rect_c.position.x < pad.x:
		shift.x = pad.x - rect_c.position.x
	elif rect_c.end.x > size.x - pad.x:
		shift.x = (size.x - pad.x) - rect_c.end.x

	if rect_c.position.y < pad.y:
		shift.y = pad.y - rect_c.position.y
	elif rect_c.end.y > usable_h - pad.y:
		shift.y = (usable_h - pad.y) - rect_c.end.y

	if shift.length_squared() < 1.0:
		return

	var target_pan: Vector2 = _pan + shift
	_kill_cam_tween()
	if animate:
		_cam_tween = create_tween()
		_cam_tween.tween_method(_set_pan, _pan, target_pan, 0.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	else:
		_set_pan(target_pan)


func _set_pan(v: Vector2) -> void:
	_pan = v
	_clamp_pan()
	_apply_transform()


func _apply_transform() -> void:
	if _world != null:
		_world.position = _pan
		_world.scale = Vector2(_zoom, _zoom)
	queue_redraw()


func _kill_cam_tween() -> void:
	if _cam_tween != null and _cam_tween.is_valid():
		_cam_tween.kill()
	_cam_tween = null


func _on_resized() -> void:
	if _pending_fit or not _user_moved_camera:
		fit_to_view()
	else:
		_clamp_pan()
		_apply_transform()


func _on_node_pressed(quest_id: String) -> void:
	if _suppress_next_click:
		_suppress_next_click = false
		return
	_selected_id = quest_id
	_refresh_all_nodes()
	queue_redraw()
	node_selected.emit(quest_id)


func _on_node_focus_entered(quest_id: String) -> void:
	_ensure_node_visible(quest_id, true)


# ─────────────────────────────────────────────
#  3 Katmanlı 45° Pahlı DAG Bağlantıları & Kapılar (`_draw`)
# ─────────────────────────────────────────────

func _draw() -> void:
	if _node_order.is_empty():
		return

	var pass1_edges: Array[Dictionary] = []   # kilitli / pasif opsiyonel (kesikli)
	var pass2_edges: Array[Dictionary] = []   # aktif / tamamlanan / alınan (dolu)
	var pass3_edges: Array[Dictionary] = []   # seçili düğüme bağlı ata/çocuk hatları (vurgulu)
	var gates: Array[Dictionary] = []         # `[VE]` ve `◇VEYA◇` birleşme kapıları

	for child_id: String in _node_order:
		var prereqs: Array[String] = _valid_prereqs(child_id)
		if prereqs.is_empty():
			continue

		var child_data: Dictionary = _nodes_by_id[child_id]
		var child_st: String = _node_status(child_data)
		var child_gp: Vector2i = _grid_pos[child_id]
		var child_pos: Vector2 = _node_world_pos(child_id)
		var child_left := Vector2(child_pos.x, child_pos.y + _node_size.y * 0.5)

		if prereqs.size() == 1:
			var parent_id: String = prereqs[0]
			var parent_gp: Vector2i = _grid_pos[parent_id]
			var parent_pos: Vector2 = _node_world_pos(parent_id)
			var parent_right := Vector2(parent_pos.x + _node_size.x, parent_pos.y + _node_size.y * 0.5)

			var raw_pts: PackedVector2Array = _route_edge(parent_gp, parent_right, child_gp, child_left)
			var pts: PackedVector2Array = _chamfer_polyline(raw_pts, CHAMFER_PX)
			var highlighted: bool = _selected_id != "" and (child_id == _selected_id or parent_id == _selected_id)
			var edge_style: Dictionary = _single_edge_style(child_st, highlighted)
			var edge := {"pts": pts, "col": edge_style["col"], "w": edge_style["w"], "dashed": edge_style["dashed"]}
			_push_edge(edge, highlighted, pass1_edges, pass2_edges, pass3_edges)
		else:
			# Çoklu ebeveyn: birleşme kapısı (`all` → `[VE]`, `any` → `◇VEYA◇`)
			var mode: String = _node_prereq_mode(child_data)
			var is_or: bool = mode == "any"
			var gate_info: Dictionary = _compute_gate_geom(child_gp, child_left, is_or)
			var gate_center: Vector2 = gate_info["center"]
			var gate_sz: Vector2 = gate_info["size"]
			var gate_left_x: float = gate_center.x - gate_sz.x * 0.5
			var gate_right_x: float = gate_center.x + gate_sz.x * 0.5

			# Ebeveynleri Y sırasına göre diz (çapraz geçişi azalt)
			var sorted_prereqs: Array[String] = prereqs.duplicate()
			sorted_prereqs.sort_custom(func(a: String, b: String) -> bool:
				return _node_world_pos(a).y < _node_world_pos(b).y
			)

			var any_parent_done: bool = false
			for pid: String in sorted_prereqs:
				if _is_done_status(_node_status(_nodes_by_id[pid])):
					any_parent_done = true
					break

			var pin_ys: Array[float] = []
			var count_p: int = sorted_prereqs.size()
			var any_branch_highlighted: bool = false

			for idx: int in range(count_p):
				var pid: String = sorted_prereqs[idx]
				var p_st: String = _node_status(_nodes_by_id[pid])
				var p_gp: Vector2i = _grid_pos[pid]
				var p_pos: Vector2 = _node_world_pos(pid)
				var p_right := Vector2(p_pos.x + _node_size.x, p_pos.y + _node_size.y * 0.5)

				var pin_y: float = gate_center.y
				if count_p == 2:
					pin_y = gate_center.y + (-5.0 if idx == 0 else 5.0)
				elif count_p > 2:
					pin_y = gate_center.y + lerpf(-6.5, 6.5, float(idx) / float(count_p - 1))
				pin_ys.append(pin_y)

				var entry_pt: Vector2
				if is_or:
					# Elmas/altıgen kapının sol eğik kenarına veya ucuna temiz giriş
					var dy_ratio: float = absf(pin_y - gate_center.y) / maxf(gate_sz.y * 0.5, 1.0)
					var bevel_in: float = clampf(dy_ratio * (gate_sz.y * 0.5), 0.0, gate_sz.y * 0.45)
					entry_pt = Vector2(gate_left_x + bevel_in, pin_y)
				else:
					entry_pt = Vector2(gate_left_x, pin_y)

				var raw_branch: PackedVector2Array = _route_edge(p_gp, p_right, child_gp, entry_pt)
				var branch_pts: PackedVector2Array = _chamfer_polyline(raw_branch, CHAMFER_PX)

				var branch_hl: bool = _selected_id != "" and (child_id == _selected_id or pid == _selected_id)
				if branch_hl:
					any_branch_highlighted = true
				var b_style: Dictionary = _branch_edge_style(p_st, child_st, is_or, any_parent_done, branch_hl)
				var branch_edge := {
					"pts": branch_pts,
					"col": b_style["col"],
					"w": b_style["w"],
					"dashed": b_style["dashed"],
				}
				_push_edge(branch_edge, branch_hl, pass1_edges, pass2_edges, pass3_edges)

			# Kapı çıkış gövdesi: kapının sağından çocuğun sol ortasına
			var trunk_hl: bool = (_selected_id == child_id) or any_branch_highlighted
			var t_style: Dictionary = _single_edge_style(child_st, trunk_hl)
			var trunk_pts := PackedVector2Array([Vector2(gate_right_x, gate_center.y), child_left])
			var trunk_edge := {
				"pts": trunk_pts,
				"col": t_style["col"],
				"w": t_style["w"],
				"dashed": t_style["dashed"],
			}
			_push_edge(trunk_edge, trunk_hl, pass1_edges, pass2_edges, pass3_edges)

			gates.append({
				"center": gate_center,
				"size": gate_sz,
				"is_or": is_or,
				"child_st": child_st,
				"highlighted": trunk_hl,
				"pin_ys": pin_ys,
			})

	# Pass 1 → Pass 2 → Pass 3
	for e: Dictionary in pass1_edges:
		_draw_edge(e)
	for e: Dictionary in pass2_edges:
		_draw_edge(e)
	for e: Dictionary in pass3_edges:
		_draw_edge(e)
	for g: Dictionary in gates:
		_draw_gate(g)


func _push_edge(
		edge: Dictionary,
		highlighted: bool,
		pass1: Array[Dictionary],
		pass2: Array[Dictionary],
		pass3: Array[Dictionary]
) -> void:
	if highlighted:
		pass3.append(edge)
	elif bool(edge["dashed"]):
		pass1.append(edge)
	else:
		pass2.append(edge)


func _draw_edge(edge: Dictionary) -> void:
	var pts: PackedVector2Array = edge["pts"]
	if pts.size() < 2:
		return
	var col: Color = edge["col"]
	var w: float = maxf(1.2, float(edge["w"]) * clampf(_zoom, 0.72, 1.15))
	var dashed: bool = bool(edge["dashed"])
	var dash_px: float = maxf(5.0, DASH_LEN * _zoom)

	for i: int in range(pts.size() - 1):
		var a: Vector2 = _w2c(pts[i])
		var b: Vector2 = _w2c(pts[i + 1])
		if dashed:
			draw_dashed_line(a, b, col, w, dash_px, true, true)
		else:
			draw_line(a, b, col, w, true)


func _draw_gate(g: Dictionary) -> void:
	var c_w: Vector2 = g["center"]
	var sz_w: Vector2 = g["size"]
	var is_or: bool = bool(g["is_or"])
	var child_st: String = String(g["child_st"])
	var highlighted: bool = bool(g["highlighted"])
	var pin_ys: Array = g["pin_ys"]

	var c: Vector2 = _w2c(c_w)
	var hw: float = sz_w.x * 0.5 * _zoom
	var hh: float = sz_w.y * 0.5 * _zoom

	var stroke_col: Color
	var text_col: Color
	match child_st:
		"claimed":
			stroke_col = DONE_COLOR
			text_col = DONE_COLOR
		"completed":
			stroke_col = UITheme.ACCENT
			text_col = UITheme.ACCENT
		"active":
			stroke_col = Color(1.0, 1.0, 1.0, 0.90 if highlighted else 0.65)
			text_col = UITheme.TEXT
		_:
			stroke_col = Color(1.0, 1.0, 1.0, 0.78 if highlighted else 0.34)
			text_col = UITheme.TEXT if highlighted else Color(UITheme.TEXT_DIM, 0.85)

	var fill_col := Color(0.055, 0.065, 0.075, 0.94)
	var line_w: float = (2.0 if highlighted else 1.5)

	var poly := PackedVector2Array()
	if is_or:
		# 45° sivri altıgen/elmas kanal (`◇VEYA◇`)
		var tip: float = minf(hh, hw * 0.45)
		poly = PackedVector2Array([
			Vector2(c.x - hw, c.y),
			Vector2(c.x - hw + tip, c.y - hh),
			Vector2(c.x + hw - tip, c.y - hh),
			Vector2(c.x + hw, c.y),
			Vector2(c.x + hw - tip, c.y + hh),
			Vector2(c.x - hw + tip, c.y + hh),
		])
	else:
		# Pahlı dikdörtgen kilit bloğu (`[VE]`)
		var ch: float = minf(4.0 * _zoom, minf(hw, hh) * 0.45)
		poly = PackedVector2Array([
			Vector2(c.x - hw + ch, c.y - hh),
			Vector2(c.x + hw - ch, c.y - hh),
			Vector2(c.x + hw, c.y - hh + ch),
			Vector2(c.x + hw, c.y + hh - ch),
			Vector2(c.x + hw - ch, c.y + hh),
			Vector2(c.x - hw + ch, c.y + hh),
			Vector2(c.x - hw, c.y + hh - ch),
			Vector2(c.x - hw, c.y - hh + ch),
		])

	draw_colored_polygon(poly, fill_col)
	var outline: PackedVector2Array = poly.duplicate()
	outline.append(poly[0])
	draw_polyline(outline, stroke_col, line_w, true)

	# `[VE]` kapısında sol kenar giriş pinleri (3×3 px)
	if not is_or:
		var pin_sz: float = maxf(2.0, 3.0 * _zoom)
		for py_var: Variant in pin_ys:
			var py_c: float = _w2c(Vector2(c_w.x, float(py_var))).y
			var pin_rect := Rect2(
				Vector2(c.x - hw - pin_sz * 0.5, py_c - pin_sz * 0.5),
				Vector2(pin_sz, pin_sz)
			)
			draw_rect(pin_rect, stroke_col, true)

	# Kapı etiketi (`tr("VE")` / `tr("VEYA")`, mono 11 px)
	var label_txt: String = tr("VEYA") if is_or else tr("VE")
	var fsize: int = maxi(9, roundi(11.0 * _zoom))
	var f: Font = UITheme.font_mono
	var tsize: Vector2 = f.get_string_size(label_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize)
	var tx: float = c.x - tsize.x * 0.5
	var ty: float = c.y + (f.get_ascent(fsize) - f.get_descent(fsize)) * 0.5
	draw_string(f, Vector2(tx, ty), label_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, text_col)


# ─────────────────────────────────────────────
#  Kenar Yönlendirme, Pah Kırımı & Stil Hesabı
# ─────────────────────────────────────────────

func _compute_gate_geom(child_gp: Vector2i, child_left: Vector2, is_or: bool) -> Dictionary:
	var gap: float = _col_gap()
	var gate_sz: Vector2
	var offset_x: float
	if _compact_nodes:
		gate_sz = OR_GATE_CMP if is_or else AND_GATE_CMP
		offset_x = gap * 0.5
	else:
		gate_sz = OR_GATE_STD if is_or else AND_GATE_STD
		offset_x = GATE_OFFSET_STD
		# Kapı çok dar bir aralıkla çakışmasın (güvenlik)
		if _occupied.has(Vector2i(child_gp.x - 1, child_gp.y)) and offset_x > gap * 0.55:
			offset_x = gap * 0.5
	return {
		"center": Vector2(child_left.x - offset_x, child_left.y),
		"size": gate_sz,
	}


func _route_edge(p_gp: Vector2i, a: Vector2, c_gp: Vector2i, b: Vector2) -> PackedVector2Array:
	var gap: float = _col_gap()

	# Nadir durum: aynı sütun veya geriye dönük kenar → yarı-satır koridorundan dolaş
	if c_gp.x <= p_gp.x:
		var corr_back: float = _corridor_y(p_gp.y, c_gp.y)
		var out_x: float = a.x + minf(18.0, gap * 0.35)
		var in_x: float = b.x - minf(18.0, gap * 0.35)
		return PackedVector2Array([
			a, Vector2(out_x, a.y), Vector2(out_x, corr_back),
			Vector2(in_x, corr_back), Vector2(in_x, b.y), b,
		])

	# Aynı satır ve neredeyse yatay hizalı
	if p_gp.y == c_gp.y and absf(a.y - b.y) < 1.5:
		if _is_row_clear(p_gp.y, p_gp.x, c_gp.x):
			return PackedVector2Array([a, b])
		# Arada düğüm var → boş yarı-satır koridoruna sap
		var corr_y: float = _corridor_y(p_gp.y, c_gp.y)
		var exit_x: float = a.x + minf(20.0, gap * 0.32)
		var enter_x: float = b.x - minf(16.0, gap * 0.28)
		if enter_x < exit_x:
			var mid_x: float = (a.x + b.x) * 0.5
			exit_x = mid_x
			enter_x = mid_x
		return PackedVector2Array([
			a, Vector2(exit_x, a.y), Vector2(exit_x, corr_y),
			Vector2(enter_x, corr_y), Vector2(enter_x, b.y), b,
		])

	# Bitişik sütun (c_col == p_col + 1)
	if c_gp.x == p_gp.x + 1:
		var mid_x: float = (a.x + b.x) * 0.5
		return PackedVector2Array([a, Vector2(mid_x, a.y), Vector2(mid_x, b.y), b])

	# Sütun atlayan ve farklı satırda kenarlar
	if _is_row_clear(p_gp.y, p_gp.x, c_gp.x):
		var turn_x: float = b.x - minf(18.0, gap * 0.28)
		if turn_x <= a.x + 6.0:
			turn_x = (a.x + b.x) * 0.5
		return PackedVector2Array([a, Vector2(turn_x, a.y), Vector2(turn_x, b.y), b])

	if _is_row_clear(c_gp.y, p_gp.x, c_gp.x):
		var turn_x2: float = a.x + minf(20.0, gap * 0.32)
		if turn_x2 >= b.x - 6.0:
			turn_x2 = (a.x + b.x) * 0.5
		return PackedVector2Array([a, Vector2(turn_x2, a.y), Vector2(turn_x2, b.y), b])

	# Her iki satırda da ara düğüm var → yarı-satır koridoru
	var corr_skip: float = _corridor_y(p_gp.y, c_gp.y)
	var ex_x: float = a.x + minf(20.0, gap * 0.32)
	var en_x: float = b.x - minf(16.0, gap * 0.28)
	return PackedVector2Array([
		a, Vector2(ex_x, a.y), Vector2(ex_x, corr_skip),
		Vector2(en_x, corr_skip), Vector2(en_x, b.y), b,
	])


func _is_row_clear(row: int, col_from: int, col_to: int) -> bool:
	for c: int in range(col_from + 1, col_to):
		if _occupied.has(Vector2i(c, row)):
			return false
	return true


func _corridor_y(p_row: int, c_row: int) -> float:
	var half_gap: float = (_row_step - _node_size.y) * 0.5
	if p_row == c_row:
		if p_row > 0:
			return WORLD_PAD.y + float(p_row) * _row_step - half_gap
		return WORLD_PAD.y + _node_size.y + half_gap
	var upper: int = mini(p_row, c_row)
	return WORLD_PAD.y + float(upper) * _row_step + _node_size.y + half_gap


## Her 90° köşeyi `chamfer` px 45° pah kırımıyla yumuşatır.
func _chamfer_polyline(pts: PackedVector2Array, chamfer: float) -> PackedVector2Array:
	if pts.size() < 3:
		return pts
	var cleaned := PackedVector2Array()
	for p: Vector2 in pts:
		if cleaned.is_empty() or cleaned[cleaned.size() - 1].distance_squared_to(p) > 0.25:
			cleaned.append(p)
	if cleaned.size() < 3:
		return cleaned

	var out := PackedVector2Array()
	out.append(cleaned[0])
	for i: int in range(1, cleaned.size() - 1):
		var prev_p: Vector2 = cleaned[i - 1]
		var cur_p: Vector2 = cleaned[i]
		var next_p: Vector2 = cleaned[i + 1]
		var v_in: Vector2 = cur_p - prev_p
		var v_out: Vector2 = next_p - cur_p
		var len_in: float = v_in.length()
		var len_out: float = v_out.length()
		if len_in < 1.0 or len_out < 1.0:
			out.append(cur_p)
			continue
		var d_in: Vector2 = v_in / len_in
		var d_out: Vector2 = v_out / len_out
		if absf(d_in.dot(d_out)) < 0.99:
			var d: float = minf(chamfer, minf(len_in * 0.45, len_out * 0.45))
			out.append(cur_p - d_in * d)
			out.append(cur_p + d_out * d)
		else:
			out.append(cur_p)
	out.append(cleaned[cleaned.size() - 1])
	return out


func _single_edge_style(child_st: String, highlighted: bool) -> Dictionary:
	match child_st:
		"claimed":
			return {
				"col": DONE_COLOR if highlighted else Color(DONE_COLOR, 0.82),
				"w": 3.4 if highlighted else 2.8,
				"dashed": false,
			}
		"completed":
			return {
				"col": UITheme.ACCENT if highlighted else Color(UITheme.ACCENT, 0.85),
				"w": 3.0 if highlighted else 2.2,
				"dashed": false,
			}
		"active":
			return {
				"col": Color(1.0, 1.0, 1.0, 0.90) if highlighted else Color(1.0, 1.0, 1.0, 0.50),
				"w": 2.8 if highlighted else 2.0,
				"dashed": false,
			}
		_:  # "locked"
			return {
				"col": Color(1.0, 1.0, 1.0, 0.72) if highlighted else Color(1.0, 1.0, 1.0, 0.22),
				"w": 2.4 if highlighted else 1.8,
				"dashed": true,
			}


func _branch_edge_style(
		parent_st: String,
		child_st: String,
		is_or: bool,
		any_parent_done: bool,
		highlighted: bool
) -> Dictionary:
	var parent_done: bool = _is_done_status(parent_st)

	# OR kapısı: bir kol tamamlandıysa o kol dolu, diğer opsiyonel kol α 0.22 soluk kesikli
	if is_or and any_parent_done and not parent_done:
		return {
			"col": Color(1.0, 1.0, 1.0, 0.56) if highlighted else Color(1.0, 1.0, 1.0, 0.22),
			"w": 2.2 if highlighted else 1.6,
			"dashed": true,
		}

	if parent_done:
		if child_st == "claimed":
			return {
				"col": DONE_COLOR if highlighted else Color(DONE_COLOR, 0.85),
				"w": 3.4 if highlighted else 2.8,
				"dashed": false,
			}
		if child_st == "completed":
			return {
				"col": UITheme.ACCENT if highlighted else Color(UITheme.ACCENT, 0.85),
				"w": 3.0 if highlighted else 2.2,
				"dashed": false,
			}
		# Ebeveyn tamamlandı (claimed veya completed), çocuk henüz aktif veya kilitli (AND'de diğer kol bekleniyor)
		var base_col: Color = DONE_COLOR if parent_st == "claimed" else UITheme.ACCENT
		return {
			"col": base_col if highlighted else Color(base_col, 0.78),
			"w": 2.8 if highlighted else 2.2,
			"dashed": false,
		}

	# Ebeveyn henüz tamamlanmamış → kesikli
	return {
		"col": Color(1.0, 1.0, 1.0, 0.72) if highlighted else Color(1.0, 1.0, 1.0, 0.22),
		"w": 2.4 if highlighted else 1.8,
		"dashed": true,
	}


# ─────────────────────────────────────────────
#  Geometri & Sözlük Yardımcıları
# ─────────────────────────────────────────────

func _w2c(world_pt: Vector2) -> Vector2:
	return world_pt * _zoom + _pan


func _col_gap() -> float:
	return _col_step - _node_size.x


func _node_world_pos(qid: String) -> Vector2:
	var gp: Vector2i = _grid_pos.get(qid, Vector2i.ZERO)
	return Vector2(WORLD_PAD.x + float(gp.x) * _col_step, WORLD_PAD.y + float(gp.y) * _row_step)


func _world_bounds() -> Rect2:
	if _node_order.is_empty():
		return Rect2(Vector2.ZERO, Vector2.ONE)
	var min_x: float = 1e9
	var min_y: float = 1e9
	var max_x: float = -1e9
	var max_y: float = -1e9
	for qid: String in _node_order:
		var p: Vector2 = _node_world_pos(qid)
		min_x = minf(min_x, p.x)
		min_y = minf(min_y, p.y)
		max_x = maxf(max_x, p.x + _node_size.x)
		max_y = maxf(max_y, p.y + _node_size.y)
	return Rect2(Vector2(min_x, min_y), Vector2(max_x - min_x, max_y - min_y))


func _node_id(n: Dictionary) -> String:
	var qid: String = String(n.get("id", ""))
	if qid == "":
		qid = String(n.get("quest_id", ""))
	return qid


func _node_status(n: Dictionary) -> String:
	var st: String = String(n.get("status", n.get("state", "locked"))).to_lower()
	if st in ["locked", "active", "completed", "claimed"]:
		return st
	return "locked"


func _is_done_status(st: String) -> bool:
	return st == "completed" or st == "claimed"


func _node_current(n: Dictionary) -> int:
	if n.has("current_value"):
		return int(n["current_value"])
	return int(n.get("current", 0))


func _node_target(n: Dictionary) -> int:
	var t: int = int(n["target_value"]) if n.has("target_value") else int(n.get("target", 1))
	return maxi(t, 1)


func _node_icon_id(n: Dictionary) -> String:
	var ic: String = String(n.get("icon_id", ""))
	return ic if ic != "" else "star"


func _node_prereq_mode(n: Dictionary) -> String:
	return String(n.get("prereq_mode", "all")).to_lower()


func _raw_coord(n: Dictionary, key: String) -> int:
	if not n.has(key) or n[key] == null:
		return -1
	var v: int = int(n[key])
	return v if v >= 0 else -1


func _valid_prereqs(qid: String) -> Array[String]:
	var out: Array[String] = []
	var n: Dictionary = _nodes_by_id.get(qid, {})
	var raw: Variant = n.get("prereq_quest_ids", n.get("prereqs", []))
	if raw is Array:
		for item: Variant in raw as Array:
			var pid: String = String(item)
			if pid != "" and pid != qid and _nodes_by_id.has(pid) and not out.has(pid):
				out.append(pid)
	return out


func _resolve_node_title(n: Dictionary) -> String:
	var i18n_raw: Variant = n.get("i18n", null)
	if i18n_raw is Dictionary:
		var d: Dictionary = i18n_raw as Dictionary
		var loc: String = LANG.current()
		var loc_entry: Variant = d.get(loc, null)
		if loc_entry is Dictionary and String((loc_entry as Dictionary).get("title", "")) != "":
			return String((loc_entry as Dictionary)["title"])
		var en_entry: Variant = d.get("en", null)
		if en_entry is Dictionary and String((en_entry as Dictionary).get("title", "")) != "":
			return String((en_entry as Dictionary)["title"])
		var tr_entry: Variant = d.get("tr", null)
		if tr_entry is Dictionary and String((tr_entry as Dictionary).get("title", "")) != "":
			return String((tr_entry as Dictionary)["title"])
	var plain: String = String(n.get("title", ""))
	if plain != "":
		return plain
	return _node_id(n)
