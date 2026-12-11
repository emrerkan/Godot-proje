## QuestPage.gd — PROFİL › GÖREVLER sekmesi (UpgradePage içinde gösterilir).
## Sade "Sis & Cam" v2 görsel dili, sabit ~848 px yükseklik:
##   Sol dikey ray (260 px): SÜRELİ GÖREVLER (GÜNLÜK / HAFTALIK / koşullu ETKİNLİK) +
##                           OPERASYON AĞAÇLARI (dinamik LiveOps) + bağlamsal TÜMÜNÜ AL.
##   Sağ çalışma alanı:
##     - Liste görünümü (daily / weekly / event): 1 Hz UTC geri sayım + akıllı sıralı görev kartları.
##     - Ağaç görünümü (DAG): QuestTreeCanvas + köşe braketli 448 px Detay Paneli (tek MENU_BEAM feneri).
## Sınıf adı YOK (global class cache'e bağımlı olmasın) — kullanan dosya `preload` eder.

extends VBoxContainer

const QUESTS := preload("res://scenes/profile/QuestManager.gd")
const BACKEND := preload("res://scenes/profile/BackendClient.gd")
const BADGES := preload("res://scenes/ui/QuestRewardBadges.gd")
const TREE_CANVAS := preload("res://scenes/ui/QuestTreeCanvas.gd")
const ICONS := preload("res://scenes/ui/IconSet.gd")
const SFX := preload("res://scenes/audio/Sfx.gd")
const LANG := preload("res://scenes/settings/Lang.gd")
const MENU_BEAM := preload("res://scenes/ui/canvas_ui_menu_beam.gdshader")

const DONE_COLOR := Color(0.40, 0.82, 0.47)           # #66D178 — sakin yeşil (claimed)
const BAR_FILL := Color(0.93, 0.95, 0.97, 0.92)       # nötr aktif ilerleme dolgusu
const BAR_BG := Color(1.0, 1.0, 1.0, 0.10)
const BUY_FLASH := Color(1.35, 1.35, 1.35)

const RAIL_W := 260.0
const DETAIL_W := 448.0
const ACTION_W := 218.0
const REWARDS_W := 228.0
const RATIO_W := 100.0
const HEADER_H := 54.0

const BUTTON_STATES: Array[String] = ["normal", "hover", "pressed", "hover_pressed"]
const BUTTON_FONT_COLORS: Array[String] = [
	"font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"
]

# Çevrimdışı salt-okunur şerit
var _offline_banner: PanelContainer
var _offline_tag_lbl: Label
var _offline_msg_lbl: Label
var _offline_retry_btn: Button
var _offline_flash_tw: Tween

# Sol dikey ray
var _split: HBoxContainer
var _rail_panel: PanelContainer
var _rail_scroll: ScrollContainer
var _rail_list: VBoxContainer
var _rail_buttons: Dictionary = {}          # nav_key -> Button
var _rail_daily_timer_lbl: Label
var _rail_weekly_timer_lbl: Label
var _claim_all_wrap: VBoxContainer
var _claim_all_btn: Button
var _claim_all_title_lbl: Label
var _claim_all_xp_lbl: Label
var _claim_all_note: Label

# Sağ çalışma alanı
var _workspace: VBoxContainer

# Liste görünümü
var _list_view: VBoxContainer
var _list_head_icon: Control
var _list_head_title: Label
var _list_all_done_lbl: Label
var _list_reset_wrap: HBoxContainer
var _list_clock_icon: Control
var _list_reset_lbl: Label
var _list_reset_val: Label
var _list_reset_div: ColorRect
var _list_progress_lbl: Label
var _list_scroll: ScrollContainer
var _list_cards_box: VBoxContainer
var _list_claim_buttons: Array[Button] = []

# Ağaç görünümü
var _tree_view: HBoxContainer
var _tree_head_icon: Control
var _tree_head_title: Label
var _tree_head_desc: Label
var _tree_progress_lbl: Label
var _tree_canvas: TREE_CANVAS

# Sağ sabit detay paneli (448 px)
var _detail_panel: PanelContainer
var _detail_beam_mat: ShaderMaterial
var _beam_clock: float = 0.0
var _d_icon: Control
var _d_tree_name: Label
var _d_status_pill: PanelContainer
var _d_status_icon: Control
var _d_status_lbl: Label
var _d_expired_pill: PanelContainer
var _d_expired_lbl: Label
var _d_title: Label
var _d_rules_wrap: VBoxContainer
var _d_desc: Label
var _d_prereq_section: VBoxContainer
var _d_prereq_hdr: Label
var _d_prereq_list: VBoxContainer
var _d_prog_hdr: Label
var _d_bar: ProgressBar
var _d_ratio: Label
var _d_rewards_hdr: Label
var _d_rewards_wrap: VBoxContainer
var _d_hint: Label
var _d_claim_btn: Button
var _d_passive_box: PanelContainer
var _d_passive_icon: Control
var _d_passive_lbl: Label
var _detail_quest_id: String = ""
var _detail_reset_key: String = ""

# Alt bilgi satırı
var _footer_lbl: Label

# Durum
var _active_nav: String = "daily"           # "daily" | "weekly" | "event" | "tree:<id>"
var _nav_order: Array[String] = []
var _selected_node_by_tree: Dictionary = {} # tree_id -> quest_id
var _loaded_tree_id: String = ""
var _current_tree_nodes: Dictionary = {}    # quest_id -> Dictionary
var _current_tree_meta: Dictionary = {}
var _last_daily_key: String = ""
var _last_weekly_key: String = ""
var _timer_acc: float = 0.0
var _built: bool = false
var _pending_focus_rescue: bool = false


func _ready() -> void:
	add_theme_constant_override("separation", 14)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	_build()
	_built = true
	var ev := QUESTS.events()
	if not ev.quests_changed.is_connected(_on_quests_changed):
		ev.quests_changed.connect(_on_quests_changed)
	if not ev.claim_finished.is_connected(_on_claim_finished):
		ev.claim_finished.connect(_on_claim_finished)
	refresh()


func _exit_tree() -> void:
	var ev := QUESTS.events()
	if ev.quests_changed.is_connected(_on_quests_changed):
		ev.quests_changed.disconnect(_on_quests_changed)
	if ev.claim_finished.is_connected(_on_claim_finished):
		ev.claim_finished.disconnect(_on_claim_finished)


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and _built:
		_refresh_static_labels()
		refresh()


func _process(delta: float) -> void:
	if not _built or not is_visible_in_tree():
		return
	# Tek MENU_BEAM feneri — yalnızca ağaç detay paneli görünürken
	if _tree_view.visible and _detail_beam_mat != null:
		_beam_clock += delta
		_detail_beam_mat.set_shader_parameter("dust_clock", _beam_clock)

	# 1 Hz geri sayım (yalnızca görünürken)
	_timer_acc += delta
	if _timer_acc >= 1.0:
		_timer_acc = fmod(_timer_acc, 1.0)
		var cur_d: String = QUESTS.current_reset_key("daily")
		var cur_w: String = QUESTS.current_reset_key("weekly")
		if (_last_daily_key != "" and cur_d != _last_daily_key) or (_last_weekly_key != "" and cur_w != _last_weekly_key):
			refresh()
			return
		_update_rail_timers()
		if _list_view.visible:
			_update_list_timer()


# ─────────────────────────────────────────────
#  Public API (UpgradePage.gd için)
# ─────────────────────────────────────────────

func refresh(jump_to_ready: bool = false) -> void:
	if not _built:
		return

	var focus_owner: Control = get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	var focus_was_inside: bool = _pending_focus_rescue or (focus_owner != null and is_ancestor_of(focus_owner))
	_pending_focus_rescue = false

	_last_daily_key = QUESTS.current_reset_key("daily")
	_last_weekly_key = QUESTS.current_reset_key("weekly")

	var online: bool = QUESTS.is_online()
	_offline_banner.visible = not online
	_refresh_static_labels()

	var trees: Array[Dictionary] = QUESTS.get_trees()
	var daily_qs: Array[Dictionary] = QUESTS.get_standalone_quests("daily")
	var weekly_qs: Array[Dictionary] = QUESTS.get_standalone_quests("weekly")
	var event_qs: Array[Dictionary] = QUESTS.get_standalone_quests("event")

	_nav_order.clear()
	_nav_order.append("daily")
	_nav_order.append("weekly")
	if not event_qs.is_empty():
		_nav_order.append("event")
	for t: Dictionary in trees:
		_nav_order.append(_tree_nav_key(String(t["id"])))

	if jump_to_ready:
		var ready_nav: String = _find_first_ready_nav(daily_qs, weekly_qs, event_qs, trees)
		if ready_nav != "":
			_active_nav = ready_nav
			if _is_tree_nav(ready_nav):
				var ready_tid: String = _nav_to_tree_id(ready_nav)
				var first_done: String = _first_completed_in_tree(ready_tid)
				if first_done != "":
					_selected_node_by_tree[ready_tid] = first_done

	if not _nav_order.has(_active_nav):
		_active_nav = "daily"

	_rebuild_rail(daily_qs, weekly_qs, event_qs, trees, online)
	_refresh_workspace(daily_qs, weekly_qs, event_qs, trees, online)

	if focus_was_inside:
		_rescue_focus()


func cycle_subtab(dir: int) -> void:
	if _nav_order.is_empty():
		return
	var idx: int = _nav_order.find(_active_nav)
	if idx < 0:
		idx = 0
	var next_nav: String = _nav_order[posmod(idx + dir, _nav_order.size())]
	if next_nav == _active_nav:
		return
	_select_nav(next_nav, true)


func get_initial_focus_target() -> Control:
	if not _built:
		return null
	if _list_view.visible:
		for b: Button in _list_claim_buttons:
			if is_instance_valid(b) and b.is_visible_in_tree() and not b.disabled:
				return b
	elif _tree_view.visible and _tree_canvas != null:
		var node_target: Control = _tree_canvas.get_initial_focus_target()
		if node_target != null and node_target.is_visible_in_tree():
			return node_target
	var active_btn: Button = _rail_buttons.get(_active_nav, null) as Button
	if active_btn != null and is_instance_valid(active_btn) and active_btn.is_visible_in_tree():
		return active_btn
	for k: String in _nav_order:
		var rb: Button = _rail_buttons.get(k, null) as Button
		if rb != null and is_instance_valid(rb) and rb.is_visible_in_tree():
			return rb
	return null


# ─────────────────────────────────────────────
#  İskelet Kurulumu
# ─────────────────────────────────────────────

func _build() -> void:
	_build_offline_banner()

	_split = HBoxContainer.new()
	_split.add_theme_constant_override("separation", 16)
	_split.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(_split)

	_build_rail()

	_workspace = VBoxContainer.new()
	_workspace.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_workspace.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_split.add_child(_workspace)

	_build_list_view()
	_build_tree_view()

	_footer_lbl = UITheme.label("", 16, UITheme.TEXT_DIM)
	_footer_lbl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_footer_lbl.clip_text = true
	_footer_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	add_child(_footer_lbl)

	_refresh_static_labels()


func _build_offline_banner() -> void:
	_offline_banner = PanelContainer.new()
	_offline_banner.visible = false
	_offline_banner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_offline_banner.add_theme_stylebox_override("panel", _offline_banner_style(false))
	add_child(_offline_banner)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	_offline_banner.add_child(row)

	var tag_panel := PanelContainer.new()
	tag_panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tag_panel.add_theme_stylebox_override(
		"panel",
		UITheme.style(Color(UITheme.DANGER, 0.12), 4, UITheme.DANGER, 1, 8.0, 2.0)
	)
	row.add_child(tag_panel)

	_offline_tag_lbl = UITheme.label("", 13, UITheme.DANGER, UITheme.font_caps)
	_offline_tag_lbl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	tag_panel.add_child(_offline_tag_lbl)

	_offline_msg_lbl = UITheme.label("", 15, UITheme.TEXT)
	_offline_msg_lbl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_offline_msg_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_offline_msg_lbl.custom_minimum_size = Vector2(360.0, 0.0)
	_offline_msg_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_offline_msg_lbl)

	_offline_retry_btn = Button.new()
	_offline_retry_btn.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_offline_retry_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_offline_retry_btn.add_theme_font_override("font", UITheme.font_caps)
	_offline_retry_btn.add_theme_font_size_override("font_size", 13)
	_offline_retry_btn.add_theme_stylebox_override(
		"normal", UITheme.style(Color(1.0, 1.0, 1.0, 0.06), 4, Color(1.0, 1.0, 1.0, 0.36), 1, 14.0, 6.0)
	)
	_offline_retry_btn.add_theme_stylebox_override(
		"hover", UITheme.style(Color(1.0, 1.0, 1.0, 0.16), 4, Color.WHITE, 1, 14.0, 6.0)
	)
	_offline_retry_btn.add_theme_stylebox_override(
		"pressed", UITheme.style(Color(1.0, 1.0, 1.0, 0.24), 4, Color.WHITE, 1, 14.0, 6.0)
	)
	_offline_retry_btn.add_theme_color_override("font_color", UITheme.TEXT)
	_offline_retry_btn.add_theme_color_override("font_hover_color", Color.WHITE)
	_focusable(_offline_retry_btn)
	_offline_retry_btn.pressed.connect(_on_reconnect_pressed)
	row.add_child(_offline_retry_btn)


func _build_rail() -> void:
	_rail_panel = PanelContainer.new()
	_rail_panel.custom_minimum_size = Vector2(RAIL_W, 0.0)
	_rail_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var rail_bg := Color(UITheme.SURFACE.r, UITheme.SURFACE.g, UITheme.SURFACE.b, 0.52)
	_rail_panel.add_theme_stylebox_override(
		"panel", UITheme.style(rail_bg, UITheme.RADIUS, UITheme.BORDER, 1, 12.0, 14.0)
	)
	_split.add_child(_rail_panel)

	var rail_vbox := VBoxContainer.new()
	rail_vbox.add_theme_constant_override("separation", 10)
	rail_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rail_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_rail_panel.add_child(rail_vbox)

	_rail_scroll = ScrollContainer.new()
	_rail_scroll.custom_minimum_size = Vector2.ZERO
	_rail_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_rail_scroll.follow_focus = true
	_rail_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rail_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rail_vbox.add_child(_rail_scroll)

	_rail_list = VBoxContainer.new()
	_rail_list.add_theme_constant_override("separation", 4)
	_rail_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rail_scroll.add_child(_rail_list)

	# Bağlamsal TÜMÜNÜ AL bloğu (yalnız ≥ 2 uygun görev varken görünür)
	_claim_all_wrap = VBoxContainer.new()
	_claim_all_wrap.add_theme_constant_override("separation", 6)
	_claim_all_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_claim_all_wrap.visible = false
	rail_vbox.add_child(_claim_all_wrap)

	var sep := ColorRect.new()
	sep.color = UITheme.BORDER
	sep.custom_minimum_size = Vector2(0.0, 1.0)
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_claim_all_wrap.add_child(sep)

	_claim_all_btn = Button.new()
	_claim_all_btn.text = ""
	_claim_all_btn.custom_minimum_size = Vector2(0.0, 58.0)
	_claim_all_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_claim_all_btn.theme_type_variation = "PrimaryButton"
	_claim_all_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_focusable(_claim_all_btn)
	_claim_all_btn.pressed.connect(_on_claim_all_pressed)
	_claim_all_wrap.add_child(_claim_all_btn)

	var btn_inner := VBoxContainer.new()
	btn_inner.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	btn_inner.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_inner.add_theme_constant_override("separation", 1)
	btn_inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_claim_all_btn.add_child(btn_inner)

	_claim_all_title_lbl = UITheme.label("", 15, UITheme.TEXT, UITheme.font_bold)
	_claim_all_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_claim_all_title_lbl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_claim_all_title_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn_inner.add_child(_claim_all_title_lbl)

	_claim_all_xp_lbl = UITheme.label("", 14, UITheme.ACCENT, UITheme.font_mono)
	_claim_all_xp_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_claim_all_xp_lbl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_claim_all_xp_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn_inner.add_child(_claim_all_xp_lbl)

	_claim_all_note = UITheme.label("", 12, UITheme.TEXT_DIM)
	_claim_all_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_claim_all_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_claim_all_note.custom_minimum_size = Vector2(RAIL_W - 32.0, 0.0)
	_claim_all_note.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_claim_all_note.visible = false
	_claim_all_wrap.add_child(_claim_all_note)


func _build_list_view() -> void:
	_list_view = VBoxContainer.new()
	_list_view.add_theme_constant_override("separation", 12)
	_list_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_workspace.add_child(_list_view)

	# Üst başlık şeridi (54 px)
	var hdr := PanelContainer.new()
	hdr.custom_minimum_size = Vector2(0.0, HEADER_H)
	hdr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_theme_stylebox_override(
		"panel", UITheme.style(Color(1.0, 1.0, 1.0, 0.03), UITheme.RADIUS, UITheme.BORDER, 1, 22.0, 0.0)
	)
	_list_view.add_child(hdr)

	var hrow := HBoxContainer.new()
	hrow.add_theme_constant_override("separation", 14)
	hrow.alignment = BoxContainer.ALIGNMENT_CENTER
	hdr.add_child(hrow)

	_list_head_icon = ICONS.make("clock", 22.0, UITheme.TEXT)
	hrow.add_child(_list_head_icon)

	_list_head_title = UITheme.label("", 19, UITheme.TEXT, UITheme.font_caps)
	_list_head_title.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_list_head_title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hrow.add_child(_list_head_title)

	_list_all_done_lbl = UITheme.label("", 15, DONE_COLOR, UITheme.font_bold)
	_list_all_done_lbl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_list_all_done_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_list_all_done_lbl.visible = false
	hrow.add_child(_list_all_done_lbl)

	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hrow.add_child(sp)

	_list_reset_wrap = HBoxContainer.new()
	_list_reset_wrap.add_theme_constant_override("separation", 8)
	_list_reset_wrap.alignment = BoxContainer.ALIGNMENT_CENTER
	hrow.add_child(_list_reset_wrap)

	_list_clock_icon = ICONS.make("clock", 18.0, UITheme.TEXT_DIM)
	_list_reset_wrap.add_child(_list_clock_icon)

	_list_reset_lbl = UITheme.label("", 14, UITheme.TEXT_DIM, UITheme.font_caps)
	_list_reset_lbl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_list_reset_wrap.add_child(_list_reset_lbl)

	_list_reset_val = UITheme.label("", 19, UITheme.TEXT, UITheme.font_mono)
	_list_reset_val.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_list_reset_wrap.add_child(_list_reset_val)

	_list_reset_div = ColorRect.new()
	_list_reset_div.color = UITheme.BORDER
	_list_reset_div.custom_minimum_size = Vector2(1.0, 22.0)
	_list_reset_div.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_list_reset_div.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hrow.add_child(_list_reset_div)

	_list_progress_lbl = UITheme.label("", 15, UITheme.TEXT_DIM, UITheme.font_mono)
	_list_progress_lbl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_list_progress_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hrow.add_child(_list_progress_lbl)

	# Kaydırılabilir görev kartı listesi
	_list_scroll = ScrollContainer.new()
	_list_scroll.custom_minimum_size = Vector2.ZERO
	_list_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_list_scroll.follow_focus = true
	_list_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list_view.add_child(_list_scroll)

	_list_cards_box = VBoxContainer.new()
	_list_cards_box.add_theme_constant_override("separation", 12)
	_list_cards_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_scroll.add_child(_list_cards_box)


func _build_tree_view() -> void:
	_tree_view = HBoxContainer.new()
	_tree_view.add_theme_constant_override("separation", 16)
	_tree_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tree_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tree_view.visible = false
	_workspace.add_child(_tree_view)

	# Sol kolon: ağaç başlığı + tuval
	var left_col := VBoxContainer.new()
	left_col.add_theme_constant_override("separation", 12)
	left_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tree_view.add_child(left_col)

	var hdr := PanelContainer.new()
	hdr.custom_minimum_size = Vector2(0.0, HEADER_H)
	hdr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_theme_stylebox_override(
		"panel", UITheme.style(Color(1.0, 1.0, 1.0, 0.03), UITheme.RADIUS, UITheme.BORDER, 1, 22.0, 0.0)
	)
	left_col.add_child(hdr)

	var hrow := HBoxContainer.new()
	hrow.add_theme_constant_override("separation", 12)
	hrow.alignment = BoxContainer.ALIGNMENT_CENTER
	hdr.add_child(hrow)

	_tree_head_icon = ICONS.make("damage", 22.0, UITheme.TEXT)
	hrow.add_child(_tree_head_icon)

	_tree_head_title = UITheme.label("", 19, UITheme.TEXT, UITheme.font_caps)
	_tree_head_title.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_tree_head_title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hrow.add_child(_tree_head_title)

	_tree_head_desc = UITheme.label("", 14, UITheme.TEXT_DIM)
	_tree_head_desc.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_tree_head_desc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tree_head_desc.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_tree_head_desc.clip_text = true
	_tree_head_desc.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	hrow.add_child(_tree_head_desc)

	_tree_progress_lbl = UITheme.label("", 15, UITheme.TEXT_DIM, UITheme.font_mono)
	_tree_progress_lbl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_tree_progress_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hrow.add_child(_tree_progress_lbl)

	var canvas_shell := PanelContainer.new()
	canvas_shell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	canvas_shell.size_flags_vertical = Control.SIZE_EXPAND_FILL
	canvas_shell.add_theme_stylebox_override(
		"panel", UITheme.style(Color(0.06, 0.07, 0.08, 0.42), UITheme.RADIUS, UITheme.BORDER, 1, 0.0, 0.0)
	)
	left_col.add_child(canvas_shell)

	_tree_canvas = TREE_CANVAS.new()
	_tree_canvas.custom_minimum_size = Vector2.ZERO
	_tree_canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tree_canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tree_canvas.node_selected.connect(_on_tree_node_selected)
	canvas_shell.add_child(_tree_canvas)

	_build_detail_panel()


func _build_detail_panel() -> void:
	_detail_panel = PanelContainer.new()
	_detail_panel.custom_minimum_size = Vector2(DETAIL_W, 0.0)
	_detail_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_detail_panel.add_theme_stylebox_override(
		"panel", UITheme.style(Color(0.06, 0.07, 0.08, 0.62), UITheme.RADIUS, UITheme.BORDER, 1, 24.0, 22.0)
	)
	UITheme.add_brackets(_detail_panel, UITheme.FRAME, 17.0)
	_tree_view.add_child(_detail_panel)

	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 12)
	outer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	outer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_detail_panel.add_child(outer)

	# Üst başlık: 56×56 tek MENU_BEAM fenerli ikon kutusu + ağaç adı + durum hapı
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 16)
	outer.add_child(head)

	var icon_box := PanelContainer.new()
	icon_box.custom_minimum_size = Vector2(56.0, 56.0)
	icon_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon_box.clip_contents = true
	icon_box.add_theme_stylebox_override("panel", UITheme.style(UITheme.SURFACE_2, 0, UITheme.BORDER, 1))
	head.add_child(icon_box)

	var beam_rect := ColorRect.new()
	beam_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_detail_beam_mat = ShaderMaterial.new()
	_detail_beam_mat.shader = MENU_BEAM
	_detail_beam_mat.set_shader_parameter("spot_center", Vector2(0.42, 0.38))
	_detail_beam_mat.set_shader_parameter("spot_radius", Vector2(0.95, 0.95))
	_detail_beam_mat.set_shader_parameter("light_alpha", 0.7)
	_detail_beam_mat.set_shader_parameter("hot_strength", 0.45)
	_detail_beam_mat.set_shader_parameter("spill_strength", 0.55)
	_detail_beam_mat.set_shader_parameter("dust_cell_px", 8.0)
	_detail_beam_mat.set_shader_parameter("dust_drift_px", Vector2(2.0, -4.0))
	_detail_beam_mat.set_shader_parameter("dust_clock", 0.0)
	_detail_beam_mat.set_shader_parameter("intensity", 1.0)
	beam_rect.material = _detail_beam_mat
	icon_box.add_child(beam_rect)

	_d_icon = ICONS.make("star", 34.0, UITheme.TEXT)
	icon_box.add_child(_d_icon)

	var meta := VBoxContainer.new()
	meta.add_theme_constant_override("separation", 5)
	meta.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	meta.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(meta)

	_d_tree_name = UITheme.label("", 14, UITheme.TEXT_DIM, UITheme.font_caps)
	_d_tree_name.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_d_tree_name.clip_text = true
	_d_tree_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	meta.add_child(_d_tree_name)

	_d_status_pill = PanelContainer.new()
	_d_status_pill.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_d_status_pill.add_theme_stylebox_override(
		"panel", UITheme.style(Color.TRANSPARENT, 4, UITheme.BORDER, 1, 8.0, 2.0)
	)
	meta.add_child(_d_status_pill)

	var pill_row := HBoxContainer.new()
	pill_row.add_theme_constant_override("separation", 6)
	pill_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_d_status_pill.add_child(pill_row)

	_d_status_icon = ICONS.make("lock", 13.0, UITheme.TEXT_DIM)
	pill_row.add_child(_d_status_icon)

	_d_status_lbl = UITheme.label("", 12, UITheme.TEXT_DIM, UITheme.font_caps)
	_d_status_lbl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	pill_row.add_child(_d_status_lbl)

	# Süresi dolmuş alınabilir uyarı şeridi (yalnızca nadir süreli ağaç ödüllerinde görünür)
	_d_expired_pill = PanelContainer.new()
	_d_expired_pill.visible = false
	_d_expired_pill.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_d_expired_pill.add_theme_stylebox_override(
		"panel", UITheme.style(Color(UITheme.ACCENT, 0.14), 4, UITheme.ACCENT, 1, 9.0, 3.0)
	)
	outer.add_child(_d_expired_pill)
	_d_expired_lbl = UITheme.label("", 12, UITheme.ACCENT, UITheme.font_caps)
	_d_expired_lbl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_d_expired_pill.add_child(_d_expired_lbl)

	# Orta kaydırılabilir gövde (çoklu ön koşul/ödülde dahi ~848 px sabit yüksekliği asla şişirmez)
	var d_scroll := ScrollContainer.new()
	d_scroll.custom_minimum_size = Vector2.ZERO
	d_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	d_scroll.follow_focus = true
	d_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	d_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(d_scroll)

	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	d_scroll.add_child(body)

	_d_title = UITheme.label("", 28, UITheme.TEXT, UITheme.font_bold)
	_d_title.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_d_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_d_title.custom_minimum_size = Vector2(390.0, 0.0)
	body.add_child(_d_title)

	_d_rules_wrap = VBoxContainer.new()
	_d_rules_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(_d_rules_wrap)

	_d_desc = UITheme.label("", 17, UITheme.TEXT_DIM)
	_d_desc.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_d_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_d_desc.custom_minimum_size = Vector2(390.0, 0.0)
	body.add_child(_d_desc)

	var sep := ColorRect.new()
	sep.color = UITheme.BORDER
	sep.custom_minimum_size = Vector2(0.0, 1.0)
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(sep)

	# Ön koşullar bloğu
	_d_prereq_section = VBoxContainer.new()
	_d_prereq_section.add_theme_constant_override("separation", 6)
	_d_prereq_section.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_d_prereq_section.visible = false
	body.add_child(_d_prereq_section)

	_d_prereq_hdr = UITheme.label("", 13, Color(UITheme.TEXT_DIM, 0.78), UITheme.font_caps)
	_d_prereq_hdr.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_d_prereq_section.add_child(_d_prereq_hdr)

	_d_prereq_list = VBoxContainer.new()
	_d_prereq_list.add_theme_constant_override("separation", 6)
	_d_prereq_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_d_prereq_section.add_child(_d_prereq_list)

	# İlerleme bloğu
	var prog_sec := VBoxContainer.new()
	prog_sec.add_theme_constant_override("separation", 6)
	prog_sec.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(prog_sec)

	_d_prog_hdr = UITheme.label("", 13, Color(UITheme.TEXT_DIM, 0.78), UITheme.font_caps)
	_d_prog_hdr.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	prog_sec.add_child(_d_prog_hdr)

	var prog_row := HBoxContainer.new()
	prog_row.add_theme_constant_override("separation", 12)
	prog_row.alignment = BoxContainer.ALIGNMENT_CENTER
	prog_sec.add_child(prog_row)

	_d_bar = ProgressBar.new()
	_d_bar.min_value = 0.0
	_d_bar.max_value = 1.0
	_d_bar.step = 0.001
	_d_bar.value = 0.0
	_d_bar.show_percentage = false
	_d_bar.custom_minimum_size = Vector2(0.0, 10.0)
	_d_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_d_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_d_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	prog_row.add_child(_d_bar)

	_d_ratio = UITheme.label("", 17, UITheme.TEXT, UITheme.font_mono)
	_d_ratio.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_d_ratio.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_d_ratio.custom_minimum_size = Vector2(90.0, 0.0)
	prog_row.add_child(_d_ratio)

	# Ödüller bloğu
	var rew_sec := VBoxContainer.new()
	rew_sec.add_theme_constant_override("separation", 6)
	rew_sec.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(rew_sec)

	_d_rewards_hdr = UITheme.label("", 13, Color(UITheme.TEXT_DIM, 0.78), UITheme.font_caps)
	_d_rewards_hdr.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	rew_sec.add_child(_d_rewards_hdr)

	_d_rewards_wrap = VBoxContainer.new()
	_d_rewards_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rew_sec.add_child(_d_rewards_wrap)

	# Alt sabit durum notu + 64 px eylem alanı
	_d_hint = UITheme.label("", 14, UITheme.TEXT_DIM)
	_d_hint.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_d_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_d_hint.custom_minimum_size = Vector2(390.0, 0.0)
	outer.add_child(_d_hint)

	_d_claim_btn = Button.new()
	_d_claim_btn.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_d_claim_btn.custom_minimum_size = Vector2(0.0, 64.0)
	_d_claim_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_d_claim_btn.theme_type_variation = "PrimaryButton"
	_d_claim_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_focusable(_d_claim_btn)
	_d_claim_btn.pressed.connect(_on_detail_claim_pressed)
	_d_claim_btn.visible = false
	outer.add_child(_d_claim_btn)

	_d_passive_box = PanelContainer.new()
	_d_passive_box.custom_minimum_size = Vector2(0.0, 64.0)
	_d_passive_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_d_passive_box.visible = false
	outer.add_child(_d_passive_box)

	var passive_row := HBoxContainer.new()
	passive_row.add_theme_constant_override("separation", 8)
	passive_row.alignment = BoxContainer.ALIGNMENT_CENTER
	passive_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_d_passive_box.add_child(passive_row)

	_d_passive_icon = ICONS.make("check", 18.0, DONE_COLOR)
	passive_row.add_child(_d_passive_icon)

	_d_passive_lbl = UITheme.label("", 17, DONE_COLOR, UITheme.font_bold)
	_d_passive_lbl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_d_passive_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	passive_row.add_child(_d_passive_lbl)


# ─────────────────────────────────────────────
#  Sol Dikey Ray & Bağlamsal TÜMÜNÜ AL
# ─────────────────────────────────────────────

func _rebuild_rail(
		daily_qs: Array[Dictionary],
		weekly_qs: Array[Dictionary],
		event_qs: Array[Dictionary],
		trees: Array[Dictionary],
		online: bool
) -> void:
	for ch: Node in _rail_list.get_children():
		_rail_list.remove_child(ch)
		ch.queue_free()
	_rail_buttons.clear()
	_rail_daily_timer_lbl = null
	_rail_weekly_timer_lbl = null

	_rail_list.add_child(_make_rail_group_title(tr("SÜRELİ GÖREVLER")))

	var d_stats: Dictionary = _count_stats(daily_qs)
	var d_sec: int = QUESTS.seconds_until_reset("daily")
	var d_entry: Dictionary = _make_rail_item(
		"daily", "clock", tr("GÜNLÜK"), _fmt_hms(d_sec),
		int(d_stats["done"]), daily_qs.size(), int(d_stats["ready"])
	)
	_rail_list.add_child(d_entry["btn"] as Control)
	_rail_buttons["daily"] = d_entry["btn"]
	_rail_daily_timer_lbl = d_entry["sub_lbl"] as Label

	var w_stats: Dictionary = _count_stats(weekly_qs)
	var w_sec: int = QUESTS.seconds_until_reset("weekly")
	var w_entry: Dictionary = _make_rail_item(
		"weekly", "damage", tr("HAFTALIK"), _fmt_weekly_short(w_sec),
		int(w_stats["done"]), weekly_qs.size(), int(w_stats["ready"])
	)
	_rail_list.add_child(w_entry["btn"] as Control)
	_rail_buttons["weekly"] = w_entry["btn"]
	_rail_weekly_timer_lbl = w_entry["sub_lbl"] as Label

	if not event_qs.is_empty():
		var e_stats: Dictionary = _count_stats(event_qs)
		var e_sub: String = _event_rail_sub(event_qs)
		var e_entry: Dictionary = _make_rail_item(
			"event", "star", tr("ETKİNLİK"), e_sub,
			int(e_stats["done"]), event_qs.size(), int(e_stats["ready"])
		)
		_rail_list.add_child(e_entry["btn"] as Control)
		_rail_buttons["event"] = e_entry["btn"]

	if not trees.is_empty():
		var sep_pad := MarginContainer.new()
		sep_pad.add_theme_constant_override("margin_left", 6)
		sep_pad.add_theme_constant_override("margin_right", 6)
		sep_pad.add_theme_constant_override("margin_top", 8)
		sep_pad.add_theme_constant_override("margin_bottom", 4)
		var sep := HSeparator.new()
		sep.add_theme_stylebox_override("separator", UITheme.style(UITheme.BORDER, 0))
		sep_pad.add_child(sep)
		_rail_list.add_child(sep_pad)

		_rail_list.add_child(_make_rail_group_title(tr("OPERASYON AĞAÇLARI")))

		for t: Dictionary in trees:
			var tid: String = String(t["id"])
			var nav_key: String = _tree_nav_key(tid)
			var t_title: String = QUESTS.localize(t.get("i18n", {}) as Dictionary, "name")
			if t_title.is_empty():
				t_title = String(t.get("name", tid))
			var t_entry: Dictionary = _make_rail_item(
				nav_key,
				String(t.get("icon_id", "damage")),
				t_title,
				"",
				int(t.get("done_nodes", 0)),
				int(t.get("total_nodes", 0)),
				int(t.get("unclaimed_nodes", 0))
			)
			_rail_list.add_child(t_entry["btn"] as Control)
			_rail_buttons[nav_key] = t_entry["btn"]

	_update_rail_timers()
	_refresh_claim_all(online)


func _make_rail_group_title(title_txt: String) -> Control:
	var pad := MarginContainer.new()
	pad.add_theme_constant_override("margin_left", 10)
	pad.add_theme_constant_override("margin_right", 8)
	pad.add_theme_constant_override("margin_top", 6)
	pad.add_theme_constant_override("margin_bottom", 4)
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var lbl := UITheme.label(title_txt, 12, Color(UITheme.TEXT_DIM, 0.70), UITheme.font_caps)
	lbl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pad.add_child(lbl)
	return pad


func _make_rail_item(
		nav_key: String,
		icon_id: String,
		title_txt: String,
		sub_txt: String,
		done_cnt: int,
		total_cnt: int,
		ready_cnt: int
) -> Dictionary:
	var is_active: bool = nav_key == _active_nav

	var btn := Button.new()
	btn.text = ""
	btn.custom_minimum_size = Vector2(0.0, 56.0)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_focusable(btn)

	var st_norm: StyleBoxFlat
	var st_hover: StyleBoxFlat
	if is_active:
		st_norm = UITheme.style(Color(1.0, 1.0, 1.0, 0.07), 0, Color(1.0, 1.0, 1.0, 0.14), 1, 0.0, 0.0)
		st_hover = UITheme.style(Color(1.0, 1.0, 1.0, 0.09), 0, Color(1.0, 1.0, 1.0, 0.22), 1, 0.0, 0.0)
	else:
		st_norm = UITheme.style(Color.TRANSPARENT, 0, Color.TRANSPARENT, 0, 0.0, 0.0)
		st_hover = UITheme.style(Color(1.0, 1.0, 1.0, 0.05), 0, Color.TRANSPARENT, 0, 0.0, 0.0)
	btn.add_theme_stylebox_override("normal", st_norm)
	btn.add_theme_stylebox_override("pressed", st_norm)
	btn.add_theme_stylebox_override("hover", st_hover)
	btn.add_theme_stylebox_override("hover_pressed", st_hover)
	btn.pressed.connect(_select_nav.bind(nav_key, false))

	# Seçili öğe sol beyaz 3 px şerit
	if is_active:
		var accent_bar := ColorRect.new()
		accent_bar.color = Color.WHITE
		accent_bar.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
		accent_bar.offset_right = 3.0
		accent_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		btn.add_child(accent_bar)

	var pad := MarginContainer.new()
	pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pad.add_theme_constant_override("margin_left", 13)
	pad.add_theme_constant_override("margin_right", 10)
	pad.add_theme_constant_override("margin_top", 8)
	pad.add_theme_constant_override("margin_bottom", 8)
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(pad)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pad.add_child(box)

	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 8)
	top_row.alignment = BoxContainer.ALIGNMENT_CENTER
	top_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(top_row)

	var fg: Color = Color.WHITE if is_active else UITheme.TEXT_DIM
	var ic: Control = ICONS.make(icon_id, 18.0, fg)
	top_row.add_child(ic)

	var title_lbl := UITheme.label(title_txt, 15, fg, UITheme.font_caps)
	title_lbl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_lbl.clip_text = true
	title_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_row.add_child(title_lbl)

	if ready_cnt > 0:
		var dot_row := HBoxContainer.new()
		dot_row.add_theme_constant_override("separation", 4)
		dot_row.alignment = BoxContainer.ALIGNMENT_CENTER
		dot_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		top_row.add_child(dot_row)
		dot_row.add_child(BADGES.make_diamond_dot(9.0))
		var r_lbl := UITheme.label("9+" if ready_cnt > 9 else str(ready_cnt), 13, UITheme.ACCENT, UITheme.font_mono)
		r_lbl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		r_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		dot_row.add_child(r_lbl)

	var sub_row := HBoxContainer.new()
	sub_row.add_theme_constant_override("separation", 6)
	sub_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(sub_row)

	var indent := Control.new()
	indent.custom_minimum_size = Vector2(20.0, 0.0)
	indent.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sub_row.add_child(indent)

	var sub_lbl := UITheme.label(sub_txt, 12, Color(UITheme.TEXT_DIM, 0.78), UITheme.font_mono)
	sub_lbl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	sub_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sub_lbl.clip_text = true
	sub_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sub_row.add_child(sub_lbl)

	var cnt_lbl := UITheme.label("%d/%d" % [done_cnt, total_cnt], 12, Color(UITheme.TEXT_DIM, 0.78), UITheme.font_mono)
	cnt_lbl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	cnt_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sub_row.add_child(cnt_lbl)

	return {"btn": btn, "sub_lbl": sub_lbl}


func _refresh_claim_all(online: bool) -> void:
	var eligible: Array[Dictionary] = QUESTS.get_claim_all_eligible()
	var show_block: bool = eligible.size() >= 2
	_claim_all_wrap.visible = show_block
	if not show_block:
		return

	var total_xp: int = 0
	for q: Dictionary in eligible:
		total_xp += int(q.get("xp_reward", 0))

	if online:
		_claim_all_title_lbl.text = "%s (%d)" % [tr("TÜMÜNÜ AL"), eligible.size()]
		_claim_all_title_lbl.add_theme_color_override("font_color", UITheme.TEXT)
		_claim_all_xp_lbl.add_theme_color_override("font_color", UITheme.ACCENT)
	else:
		_claim_all_title_lbl.text = tr("BAĞLANTI GEREKLİ")
		_claim_all_title_lbl.add_theme_color_override("font_color", UITheme.TEXT_DIM)
		_claim_all_xp_lbl.add_theme_color_override("font_color", Color(UITheme.TEXT_DIM, 0.80))
	_claim_all_xp_lbl.text = "+%d XP" % total_xp
	_claim_all_xp_lbl.visible = total_xp > 0
	_set_soft(_claim_all_btn, not online)

	var timed_excl: int = QUESTS.get_timed_excluded_count()
	_claim_all_note.visible = timed_excl > 0
	if timed_excl > 0:
		_claim_all_note.text = tr("Süreli boost içeren %d görev ayrı alınır") % timed_excl


func _update_rail_timers() -> void:
	if _rail_daily_timer_lbl != null and is_instance_valid(_rail_daily_timer_lbl):
		var d_sec: int = QUESTS.seconds_until_reset("daily")
		_rail_daily_timer_lbl.text = _fmt_hms(d_sec)
		_rail_daily_timer_lbl.add_theme_color_override(
			"font_color", UITheme.ACCENT if d_sec >= 0 and d_sec < 3600 else Color(UITheme.TEXT_DIM, 0.78)
		)
	if _rail_weekly_timer_lbl != null and is_instance_valid(_rail_weekly_timer_lbl):
		var w_sec: int = QUESTS.seconds_until_reset("weekly")
		_rail_weekly_timer_lbl.text = _fmt_weekly_short(w_sec)
		_rail_weekly_timer_lbl.add_theme_color_override(
			"font_color", UITheme.ACCENT if w_sec >= 0 and w_sec < 3600 else Color(UITheme.TEXT_DIM, 0.78)
		)


# ─────────────────────────────────────────────
#  Sağ Çalışma Alanı (Liste veya Ağaç)
# ─────────────────────────────────────────────

func _refresh_workspace(
		daily_qs: Array[Dictionary],
		weekly_qs: Array[Dictionary],
		event_qs: Array[Dictionary],
		trees: Array[Dictionary],
		online: bool
) -> void:
	var is_tree: bool = _is_tree_nav(_active_nav)
	_list_view.visible = not is_tree
	_tree_view.visible = is_tree

	if is_tree:
		_footer_lbl.text = tr("Ön koşul tamamlandığında sonraki düğüm hemen açılır · Kilitli düğüme tıklayarak ön koşulları gör")
		var tid: String = _nav_to_tree_id(_active_nav)
		var tree_meta: Dictionary = {}
		for t: Dictionary in trees:
			if String(t["id"]) == tid:
				tree_meta = t
				break
		_refresh_tree_view(tid, tree_meta)
	else:
		_footer_lbl.text = tr("Botlu maçlarda PvP görevleri sayılmaz · Erken çıkılan maçlarda görev ilerlemesi işlenmez")
		var qs: Array[Dictionary]
		match _active_nav:
			"weekly":
				qs = weekly_qs
			"event":
				qs = event_qs
			_:
				qs = daily_qs
		_refresh_list_view(_active_nav, qs, online)


func _refresh_list_view(cat: String, raw_qs: Array[Dictionary], online: bool) -> void:
	match cat:
		"weekly":
			_tint_icon(_list_head_icon, "damage", UITheme.TEXT)
			_list_head_title.text = tr("HAFTALIK GÖREVLER")
		"event":
			_tint_icon(_list_head_icon, "star", UITheme.TEXT)
			_list_head_title.text = tr("ETKİNLİK GÖREVLERİ")
		_:
			_tint_icon(_list_head_icon, "clock", UITheme.TEXT)
			_list_head_title.text = tr("GÜNLÜK GÖREVLER")

	_update_list_timer()

	# Akıllı sıralama: expired_claimable -> completed -> active -> claimed
	var qs: Array[Dictionary] = raw_qs.duplicate()
	qs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ea: bool = bool(a.get("expired_claimable", false))
		var eb: bool = bool(b.get("expired_claimable", false))
		if ea != eb:
			return ea
		if ea and eb:
			var da: int = int(a.get("days_left_to_claim", 0))
			var db: int = int(b.get("days_left_to_claim", 0))
			if da != db:
				return da < db
		var ra: int = _status_rank(String(a.get("status", "active")))
		var rb: int = _status_rank(String(b.get("status", "active")))
		if ra != rb:
			return ra < rb
		var sa: int = int(a.get("sort_order", 100))
		var sb: int = int(b.get("sort_order", 100))
		if sa != sb:
			return sa < sb
		return String(a.get("id", "")) < String(b.get("id", ""))
	)

	var stats: Dictionary = _count_stats(qs)
	var done_cnt: int = int(stats["done"])
	var claimed_cnt: int = int(stats["claimed"])
	_list_progress_lbl.text = "%d / %d %s" % [done_cnt, qs.size(), tr("BİTTİ")]

	var all_claimed: bool = not qs.is_empty() and claimed_cnt == qs.size()
	_list_all_done_lbl.visible = all_claimed
	if all_claimed:
		_list_all_done_lbl.text = "·  %s" % tr("Tüm görevler tamamlandı")

	for ch: Node in _list_cards_box.get_children():
		_list_cards_box.remove_child(ch)
		ch.queue_free()
	_list_claim_buttons.clear()

	if qs.is_empty():
		var empty_box := PanelContainer.new()
		empty_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		empty_box.add_theme_stylebox_override(
			"panel", UITheme.style(Color(1.0, 1.0, 1.0, 0.025), UITheme.RADIUS, UITheme.BORDER, 1, 24.0, 36.0)
		)
		var empty_lbl := UITheme.label(tr("Bu kategoride aktif görev yok"), 18, UITheme.TEXT_DIM)
		empty_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty_lbl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		empty_box.add_child(empty_lbl)
		_list_cards_box.add_child(empty_box)
		return

	for q: Dictionary in qs:
		_list_cards_box.add_child(_build_quest_card(q, online))


func _build_quest_card(q: Dictionary, online: bool) -> Control:
	var qid: String = String(q.get("id", ""))
	var rkey: String = String(q.get("reset_key", ""))
	var st: String = String(q.get("status", "active"))
	var cur: int = int(q.get("current_value", 0))
	var tgt: int = maxi(1, int(q.get("target_value", 1)))
	var ratio: float = clampf(float(cur) / float(tgt), 0.0, 1.0)
	var pct: int = clampi(roundi(ratio * 100.0), 0, 100)
	var expired: bool = bool(q.get("expired_claimable", false))

	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var sb: StyleBoxFlat
	match st:
		"completed":
			sb = UITheme.style(Color(UITheme.ACCENT, 0.07), UITheme.RADIUS, UITheme.ACCENT, 2, 22.0, 16.0)
			sb.border_width_left = 5
		"claimed":
			sb = UITheme.style(Color(DONE_COLOR, 0.045), UITheme.RADIUS, Color(DONE_COLOR, 0.50), 2, 22.0, 16.0)
		_:
			sb = UITheme.style(Color(1.0, 1.0, 1.0, 0.03), UITheme.RADIUS, Color(1.0, 1.0, 1.0, 0.22), 1, 22.0, 16.0)
	card.add_theme_stylebox_override("panel", sb)

	var card_vbox := VBoxContainer.new()
	card_vbox.add_theme_constant_override("separation", 10)
	card_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_child(card_vbox)

	# Süresi dolmuş 7 günlük ödül penceresi şeridi
	if expired:
		var days_left: int = maxi(1, int(q.get("days_left_to_claim", 1)))
		var exp_pill := PanelContainer.new()
		exp_pill.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		exp_pill.add_theme_stylebox_override(
			"panel", UITheme.style(Color(UITheme.ACCENT, 0.14), 4, UITheme.ACCENT, 1, 10.0, 3.0)
		)
		var exp_row := HBoxContainer.new()
		exp_row.add_theme_constant_override("separation", 6)
		exp_row.alignment = BoxContainer.ALIGNMENT_CENTER
		exp_pill.add_child(exp_row)
		exp_row.add_child(BADGES.make_diamond_dot(9.0))
		var exp_lbl := UITheme.label(
			tr("SÜRESİ DOLDU · %d GÜN İÇİNDE AL") % days_left, 12, UITheme.ACCENT, UITheme.font_caps
		)
		exp_lbl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		exp_row.add_child(exp_lbl)
		card_vbox.add_child(exp_pill)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 20)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card_vbox.add_child(row)

	# 56×56 ikon kutusu — iGPU koruması: MENU_BEAM shader YOK, sade SURFACE_2 + 1 px kenar
	var icon_border: Color = Color(UITheme.ACCENT, 0.70) if st == "completed" \
		else (Color(DONE_COLOR, 0.45) if st == "claimed" else UITheme.BORDER)
	var icon_box := PanelContainer.new()
	icon_box.custom_minimum_size = Vector2(56.0, 56.0)
	icon_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon_box.add_theme_stylebox_override("panel", UITheme.style(UITheme.SURFACE_2, 0, icon_border, 1))
	row.add_child(icon_box)

	var ic_col: Color = UITheme.ACCENT if st == "completed" \
		else (DONE_COLOR if st == "claimed" else UITheme.TEXT)
	var ic_id: String = "check" if st == "claimed" else String(q.get("icon_id", "star"))
	icon_box.add_child(ICONS.make(ic_id, 30.0, ic_col))

	# Orta kolon: başlık + kural rozetleri + açıklama + ilerleme çubuğu
	var mid := VBoxContainer.new()
	mid.add_theme_constant_override("separation", 6)
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(mid)

	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 10)
	title_row.alignment = BoxContainer.ALIGNMENT_BEGIN
	title_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.add_child(title_row)

	var title_txt: String = QUESTS.localize(q.get("i18n", {}) as Dictionary, "title")
	if title_txt.is_empty():
		title_txt = String(q.get("title", qid))
	var title_col: Color = Color(UITheme.TEXT, 0.78) if st == "claimed" else UITheme.TEXT
	var title_lbl := UITheme.label(title_txt, 20, title_col, UITheme.font_bold)
	title_lbl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	title_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title_row.add_child(title_lbl)

	var rule_chips: HFlowContainer = BADGES.make_rule_chips(q.get("filters", {}) as Dictionary)
	if rule_chips.get_child_count() > 0:
		rule_chips.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rule_chips.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		title_row.add_child(rule_chips)
	else:
		rule_chips.free()

	var desc_txt: String = QUESTS.localize(q.get("i18n", {}) as Dictionary, "desc")
	if desc_txt.is_empty():
		desc_txt = String(q.get("desc", ""))
	if not desc_txt.is_empty():
		var desc_lbl := UITheme.label(desc_txt, 16, UITheme.TEXT_DIM)
		desc_lbl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc_lbl.custom_minimum_size = Vector2(260.0, 0.0)
		mid.add_child(desc_lbl)

	var prog_row := HBoxContainer.new()
	prog_row.add_theme_constant_override("separation", 14)
	prog_row.alignment = BoxContainer.ALIGNMENT_CENTER
	mid.add_child(prog_row)

	var bar := ProgressBar.new()
	bar.min_value = 0.0
	bar.max_value = 1.0
	bar.step = 0.001
	bar.value = ratio
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0.0, 8.0)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_apply_bar_style(bar, st)
	prog_row.add_child(bar)

	var ratio_col: Color = UITheme.ACCENT if st == "completed" \
		else (DONE_COLOR if st == "claimed" else UITheme.TEXT)
	var ratio_lbl := UITheme.label("%d / %d" % [cur, tgt], 17, ratio_col, UITheme.font_mono)
	ratio_lbl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	ratio_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ratio_lbl.custom_minimum_size = Vector2(RATIO_W, 0.0)
	prog_row.add_child(ratio_lbl)

	# Ödül rozetleri (liste satırı için compact=true → sağa yaslı VBoxContainer)
	var rewards_col := VBoxContainer.new()
	rewards_col.custom_minimum_size = Vector2(REWARDS_W, 0.0)
	rewards_col.alignment = BoxContainer.ALIGNMENT_CENTER
	rewards_col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(rewards_col)

	var rew_chips: Control = BADGES.make_reward_chips(q.get("rewards", []) as Array, true, st == "claimed")
	rew_chips.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rewards_col.add_child(rew_chips)

	# Sağ eylem yuvası (sabit 218 px)
	var action_slot := VBoxContainer.new()
	action_slot.custom_minimum_size = Vector2(ACTION_W, 0.0)
	action_slot.alignment = BoxContainer.ALIGNMENT_CENTER
	action_slot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(action_slot)

	match st:
		"completed":
			var claim_btn := Button.new()
			claim_btn.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
			claim_btn.custom_minimum_size = Vector2(ACTION_W, 56.0)
			claim_btn.theme_type_variation = "PrimaryButton"
			claim_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			claim_btn.text = tr("ÖDÜLÜ AL") if online else tr("BAĞLANTI GEREKLİ")
			_focusable(claim_btn)
			_set_soft(claim_btn, not online)
			claim_btn.pressed.connect(_on_claim_single_pressed.bind(qid, rkey, claim_btn))
			action_slot.add_child(claim_btn)
			_list_claim_buttons.append(claim_btn)
		"claimed":
			var done_box := PanelContainer.new()
			done_box.custom_minimum_size = Vector2(ACTION_W, 56.0)
			done_box.add_theme_stylebox_override(
				"panel", UITheme.style(Color(DONE_COLOR, 0.08), UITheme.RADIUS, Color(DONE_COLOR, 0.72), 2, 12.0, 0.0)
			)
			var done_row := HBoxContainer.new()
			done_row.add_theme_constant_override("separation", 8)
			done_row.alignment = BoxContainer.ALIGNMENT_CENTER
			done_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
			done_box.add_child(done_row)
			done_row.add_child(ICONS.make("check", 16.0, DONE_COLOR))
			var done_lbl := UITheme.label(tr("ÖDÜL ALINDI"), 15, DONE_COLOR, UITheme.font_bold)
			done_lbl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
			done_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			done_row.add_child(done_lbl)
			action_slot.add_child(done_box)
		_:  # "active" — sahte buton YOK, ortalı %N + DEVAM bilgi kutusu
			var info_box := PanelContainer.new()
			info_box.custom_minimum_size = Vector2(ACTION_W, 56.0)
			info_box.add_theme_stylebox_override(
				"panel", UITheme.style(Color(1.0, 1.0, 1.0, 0.02), UITheme.RADIUS, Color(1.0, 1.0, 1.0, 0.08), 1, 10.0, 4.0)
			)
			var info_col := VBoxContainer.new()
			info_col.alignment = BoxContainer.ALIGNMENT_CENTER
			info_col.add_theme_constant_override("separation", 1)
			info_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
			info_box.add_child(info_col)
			var pct_lbl := UITheme.label(tr("%%%d") % pct, 19, UITheme.TEXT_DIM, UITheme.font_mono)
			pct_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			pct_lbl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
			pct_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			info_col.add_child(pct_lbl)
			var st_lbl := UITheme.label(tr("DEVAM"), 11, Color(UITheme.TEXT_DIM, 0.68), UITheme.font_caps)
			st_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			st_lbl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
			st_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			info_col.add_child(st_lbl)
			action_slot.add_child(info_box)

	return card


func _update_list_timer() -> void:
	if _is_tree_nav(_active_nav):
		return
	var sec: int = QUESTS.seconds_until_reset(_active_nav)
	var show_timer: bool = sec >= 0
	_list_reset_wrap.visible = show_timer
	_list_reset_div.visible = show_timer
	if not show_timer:
		return
	var urgent: bool = sec < 3600
	_list_reset_val.text = _fmt_hms(sec) if _active_nav == "daily" else _fmt_weekly_long(sec)
	_list_reset_val.add_theme_color_override("font_color", UITheme.ACCENT if urgent else UITheme.TEXT)
	_tint_icon(_list_clock_icon, "clock", UITheme.ACCENT if urgent else UITheme.TEXT_DIM)


# ─────────────────────────────────────────────
#  Ağaç Görünümü & Detay Paneli
# ─────────────────────────────────────────────

func _refresh_tree_view(tree_id: String, tree_meta: Dictionary) -> void:
	_current_tree_meta = tree_meta
	var nodes: Array[Dictionary] = QUESTS.get_tree_nodes(tree_id)

	_current_tree_nodes.clear()
	var done_cnt: int = 0
	for n: Dictionary in nodes:
		var nid: String = String(n.get("id", ""))
		_current_tree_nodes[nid] = n
		var nst: String = String(n.get("status", "locked"))
		if nst == "completed" or nst == "claimed":
			done_cnt += 1

	var t_name: String = QUESTS.localize(tree_meta.get("i18n", {}) as Dictionary, "name")
	if t_name.is_empty():
		t_name = String(tree_meta.get("name", tree_id))
	var t_desc: String = QUESTS.localize(tree_meta.get("i18n", {}) as Dictionary, "desc")
	if t_desc.is_empty():
		t_desc = String(tree_meta.get("desc", ""))

	_tint_icon(_tree_head_icon, String(tree_meta.get("icon_id", "damage")), UITheme.TEXT)
	_tree_head_title.text = t_name
	_tree_head_desc.text = ("·  %s" % t_desc) if not t_desc.is_empty() else ""
	_tree_head_desc.visible = not t_desc.is_empty()
	_tree_progress_lbl.text = "%d / %d %s" % [done_cnt, nodes.size(), tr("BİTTİ")]

	var sel_id: String = String(_selected_node_by_tree.get(tree_id, ""))
	if sel_id.is_empty() or not _current_tree_nodes.has(sel_id):
		sel_id = _pick_default_tree_node(nodes)
		_selected_node_by_tree[tree_id] = sel_id

	if _loaded_tree_id != tree_id:
		_loaded_tree_id = tree_id
		_tree_canvas.set_tree_data(nodes, sel_id)
	else:
		_tree_canvas.refresh_tree_data(nodes, sel_id)

	_refresh_detail_panel()


func _refresh_detail_panel() -> void:
	var tid: String = _nav_to_tree_id(_active_nav)
	var sel_id: String = String(_selected_node_by_tree.get(tid, ""))
	if sel_id.is_empty() or not _current_tree_nodes.has(sel_id):
		_detail_quest_id = ""
		_detail_reset_key = ""
		return

	var q: Dictionary = _current_tree_nodes[sel_id]
	var st: String = String(q.get("status", "locked"))
	var cur: int = int(q.get("current_value", 0))
	var tgt: int = maxi(1, int(q.get("target_value", 1)))
	var ratio: float = clampf(float(cur) / float(tgt), 0.0, 1.0)
	var online: bool = QUESTS.is_online()

	_detail_quest_id = String(q.get("id", ""))
	_detail_reset_key = String(q.get("reset_key", ""))

	var t_name: String = QUESTS.localize(_current_tree_meta.get("i18n", {}) as Dictionary, "name")
	if t_name.is_empty():
		t_name = String(_current_tree_meta.get("name", tid))
	_d_tree_name.text = t_name

	var ic_col: Color
	var pill_bg: Color
	var pill_border: Color
	var pill_icon: String
	var pill_txt: String
	var q_icon: String = String(q.get("icon_id", "star"))
	match st:
		"completed":
			ic_col = UITheme.ACCENT
			pill_bg = Color(UITheme.ACCENT, 0.12)
			pill_border = UITheme.ACCENT
			pill_icon = "diamond"
			pill_txt = tr("ÖDÜL HAZIR")
		"claimed":
			ic_col = DONE_COLOR
			pill_bg = Color(DONE_COLOR, 0.08)
			pill_border = Color(DONE_COLOR, 0.60)
			pill_icon = "check"
			pill_txt = tr("ÖDÜL ALINDI")
		"active":
			ic_col = UITheme.TEXT
			pill_bg = Color.TRANSPARENT
			pill_border = Color(1.0, 1.0, 1.0, 0.40)
			pill_icon = q_icon
			pill_txt = tr("AKTİF")
		_:  # "locked"
			ic_col = UITheme.TEXT_DIM
			pill_bg = Color.TRANSPARENT
			pill_border = UITheme.BORDER
			pill_icon = "lock"
			pill_txt = tr("KİLİTLİ")

	_tint_icon(_d_icon, q_icon, ic_col)
	_d_status_pill.add_theme_stylebox_override("panel", UITheme.style(pill_bg, 4, pill_border, 1, 8.0, 2.0))
	_tint_icon(_d_status_icon, pill_icon, ic_col)
	_d_status_lbl.text = pill_txt
	_d_status_lbl.add_theme_color_override("font_color", ic_col)

	var expired: bool = bool(q.get("expired_claimable", false))
	_d_expired_pill.visible = expired
	if expired:
		var d_left: int = maxi(1, int(q.get("days_left_to_claim", 1)))
		_d_expired_lbl.text = tr("SÜRESİ DOLDU · %d GÜN İÇİNDE AL") % d_left

	var title_txt: String = QUESTS.localize(q.get("i18n", {}) as Dictionary, "title")
	if title_txt.is_empty():
		title_txt = String(q.get("title", sel_id))
	_d_title.text = title_txt

	for ch: Node in _d_rules_wrap.get_children():
		_d_rules_wrap.remove_child(ch)
		ch.queue_free()
	var rules: HFlowContainer = BADGES.make_rule_chips(q.get("filters", {}) as Dictionary)
	if rules.get_child_count() > 0:
		rules.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_d_rules_wrap.add_child(rules)
		_d_rules_wrap.visible = true
	else:
		rules.free()
		_d_rules_wrap.visible = false

	var desc_txt: String = QUESTS.localize(q.get("i18n", {}) as Dictionary, "desc")
	if desc_txt.is_empty():
		desc_txt = String(q.get("desc", ""))
	_d_desc.text = desc_txt

	# Ön koşullar bloğu
	var prereqs: Array = q.get("prereq_quest_ids", []) as Array
	for ch: Node in _d_prereq_list.get_children():
		_d_prereq_list.remove_child(ch)
		ch.queue_free()

	if prereqs.is_empty():
		_d_prereq_section.visible = false
	else:
		_d_prereq_section.visible = true
		var pmode: String = String(q.get("prereq_mode", "all"))
		if prereqs.size() == 1:
			_d_prereq_hdr.text = tr("ÖN KOŞUL")
		elif pmode == "any":
			_d_prereq_hdr.text = tr("ÖN KOŞULLAR · BİRİ YETERLİ (VEYA)")
		else:
			_d_prereq_hdr.text = tr("ÖN KOŞULLAR · TÜMÜ GEREKLİ (VE)")

		for pid_v: Variant in prereqs:
			var pid: String = String(pid_v)
			var pview: Dictionary = _current_tree_nodes.get(pid, {}) as Dictionary
			if pview.is_empty():
				pview = QUESTS.get_quest_view(pid)
			if pview.is_empty():
				continue
			_d_prereq_list.add_child(_build_prereq_row(pview))

	# İlerleme çubuğu
	_d_bar.value = ratio
	_apply_bar_style(_d_bar, st)
	_d_ratio.text = "%d / %d" % [cur, tgt]
	var r_col: Color = UITheme.ACCENT if st == "completed" \
		else (DONE_COLOR if st == "claimed" else UITheme.TEXT)
	_d_ratio.add_theme_color_override("font_color", r_col)

	# Ödüller (detay paneli için compact=false → yatay saran HFlowContainer)
	for ch: Node in _d_rewards_wrap.get_children():
		_d_rewards_wrap.remove_child(ch)
		ch.queue_free()
	var d_rews: Control = BADGES.make_reward_chips(q.get("rewards", []) as Array, false, st == "claimed")
	d_rews.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_d_rewards_wrap.add_child(d_rews)

	# Alt durum notu + 64 px eylem alanı
	match st:
		"completed":
			_d_hint.text = tr("Hedefe ulaşıldı! Ödülünü şimdi alabilirsin.")
			_d_claim_btn.visible = true
			_d_claim_btn.text = tr("ÖDÜLÜ AL") if online else tr("BAĞLANTI GEREKLİ")
			_set_soft(_d_claim_btn, not online)
			_d_passive_box.visible = false
		"claimed":
			_d_hint.text = tr("Ödül hesabına işlendi.")
			_d_claim_btn.visible = false
			_d_passive_box.visible = true
			_d_passive_box.add_theme_stylebox_override(
				"panel", UITheme.style(Color(DONE_COLOR, 0.08), UITheme.RADIUS, Color(DONE_COLOR, 0.72), 2, 16.0, 0.0)
			)
			_tint_icon(_d_passive_icon, "check", DONE_COLOR)
			_d_passive_lbl.text = tr("ÖDÜL ALINDI")
			_d_passive_lbl.add_theme_color_override("font_color", DONE_COLOR)
		"locked":
			_d_hint.text = tr("Ön koşul görevler tamamlandığında bu düğüm otomatik aktif olur.")
			_d_claim_btn.visible = false
			_d_passive_box.visible = true
			_d_passive_box.add_theme_stylebox_override(
				"panel", UITheme.style(Color(1.0, 1.0, 1.0, 0.06), UITheme.RADIUS, UITheme.BORDER, 1, 16.0, 0.0)
			)
			_tint_icon(_d_passive_icon, "lock", Color(UITheme.TEXT_DIM, 0.80))
			_d_passive_lbl.text = tr("KİLİTLİ")
			_d_passive_lbl.add_theme_color_override("font_color", Color(UITheme.TEXT_DIM, 0.80))
		_:  # "active" — buton gizli, durum metni yeterli
			_d_hint.text = tr("Bu görev aktif — uygun maçların sonunda otomatik ilerler.")
			_d_claim_btn.visible = false
			_d_passive_box.visible = false


func _build_prereq_row(pview: Dictionary) -> Control:
	var pid: String = String(pview.get("id", ""))
	var pst: String = String(pview.get("status", "locked"))
	var met: bool = pst == "completed" or pst == "claimed"
	var pcur: int = int(pview.get("current_value", 0))
	var ptgt: int = maxi(1, int(pview.get("target_value", 1)))
	var ptitle: String = QUESTS.localize(pview.get("i18n", {}) as Dictionary, "title")
	if ptitle.is_empty():
		ptitle = String(pview.get("title", pid))

	var row_panel := PanelContainer.new()
	row_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var border_col: Color = Color(DONE_COLOR, 0.45) if met else UITheme.BORDER
	row_panel.add_theme_stylebox_override(
		"panel", UITheme.style(Color(1.0, 1.0, 1.0, 0.03), 4, border_col, 1, 10.0, 7.0)
	)

	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	row_panel.add_child(h)

	h.add_child(ICONS.make("check" if met else "lock", 15.0, DONE_COLOR if met else UITheme.TEXT_DIM))

	var t_lbl := UITheme.label(ptitle, 14, Color(UITheme.TEXT, 0.88) if met else UITheme.TEXT)
	t_lbl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	t_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	t_lbl.clip_text = true
	t_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	h.add_child(t_lbl)

	var ratio_lbl := UITheme.label("(%d/%d)" % [pcur, ptgt], 13, DONE_COLOR if met else UITheme.TEXT_DIM, UITheme.font_mono)
	ratio_lbl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	h.add_child(ratio_lbl)

	var jump_btn := Button.new()
	jump_btn.text = tr("GİT →")
	jump_btn.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	jump_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	jump_btn.add_theme_font_override("font", UITheme.font_caps)
	jump_btn.add_theme_font_size_override("font_size", 12)
	jump_btn.add_theme_stylebox_override(
		"normal", UITheme.style(Color(1.0, 1.0, 1.0, 0.06), 4, Color(1.0, 1.0, 1.0, 0.36), 1, 10.0, 4.0)
	)
	jump_btn.add_theme_stylebox_override(
		"hover", UITheme.style(Color(1.0, 1.0, 1.0, 0.18), 4, Color.WHITE, 1, 10.0, 4.0)
	)
	jump_btn.add_theme_stylebox_override(
		"pressed", UITheme.style(Color(1.0, 1.0, 1.0, 0.28), 4, Color.WHITE, 1, 10.0, 4.0)
	)
	jump_btn.add_theme_color_override("font_color", UITheme.TEXT)
	jump_btn.add_theme_color_override("font_hover_color", Color.WHITE)
	_focusable(jump_btn)
	jump_btn.pressed.connect(_on_prereq_jump_pressed.bind(pid))
	h.add_child(jump_btn)

	return row_panel


# ─────────────────────────────────────────────
#  Etkileşim & Sinyal İşleyicileri
# ─────────────────────────────────────────────

func _select_nav(nav_key: String, focus_rail: bool) -> void:
	if _active_nav == nav_key:
		return
	_active_nav = nav_key
	refresh()
	if focus_rail:
		var rb: Button = _rail_buttons.get(_active_nav, null) as Button
		if rb != null and is_instance_valid(rb) and rb.is_visible_in_tree():
			rb.grab_focus()


func _on_tree_node_selected(quest_id: String) -> void:
	if not _is_tree_nav(_active_nav):
		return
	var tid: String = _nav_to_tree_id(_active_nav)
	_selected_node_by_tree[tid] = quest_id
	_refresh_detail_panel()


func _on_prereq_jump_pressed(prereq_id: String) -> void:
	if _current_tree_nodes.has(prereq_id):
		var tid: String = _nav_to_tree_id(_active_nav)
		_selected_node_by_tree[tid] = prereq_id
		_tree_canvas.select_and_highlight(prereq_id, true)
		_refresh_detail_panel()
		var target: Control = _tree_canvas.get_initial_focus_target()
		if target != null and target.is_visible_in_tree():
			target.grab_focus()
		return

	# Farklı ağaçtaki ön koşul (LiveOps çapraz ağaç desteği)
	var pview: Dictionary = QUESTS.get_quest_view(prereq_id)
	var other_tid: String = String(pview.get("tree_id", ""))
	if not other_tid.is_empty():
		_active_nav = _tree_nav_key(other_tid)
		_selected_node_by_tree[other_tid] = prereq_id
		refresh()
		_tree_canvas.select_and_highlight(prereq_id, true)


func _on_claim_single_pressed(quest_id: String, reset_key: String, btn: Button) -> void:
	if not QUESTS.is_online():
		_deny_offline(btn)
		return
	_pending_focus_rescue = (btn != null and btn.has_focus())
	var ok: bool = QUESTS.request_claim(quest_id, reset_key)
	if ok:
		SFX.play_ui(get_tree(), "upgrade_buy", -8.0)


func _on_detail_claim_pressed() -> void:
	if _detail_quest_id.is_empty():
		return
	if not QUESTS.is_online():
		_deny_offline(_d_claim_btn)
		return
	_pending_focus_rescue = _d_claim_btn.has_focus()
	var ok: bool = QUESTS.request_claim(_detail_quest_id, _detail_reset_key)
	if ok:
		SFX.play_ui(get_tree(), "upgrade_buy", -8.0)
		_flash(_detail_panel, 0.30)


func _on_claim_all_pressed() -> void:
	if not QUESTS.is_online():
		_deny_offline(_claim_all_btn)
		return
	_pending_focus_rescue = _claim_all_btn.has_focus()
	var res: Dictionary = QUESTS.request_claim_all()
	if int(res.get("claimed_count", 0)) > 0:
		SFX.play_ui(get_tree(), "upgrade_buy", -8.0)


func _on_reconnect_pressed() -> void:
	BACKEND.reconnect()
	refresh()
	if not QUESTS.is_online():
		_deny_offline(_offline_retry_btn)


func _on_quests_changed() -> void:
	refresh()


func _on_claim_finished(_quest_id: String, _reset_key: String, ok: bool, _rewards: Array, error_code: String) -> void:
	if not ok and error_code == "offline":
		_offline_banner.visible = true
		_flash_offline_banner()


# ─────────────────────────────────────────────
#  Odak Kurtarma, Çevrimdışı Geri Bildirim & Yardımcılar
# ─────────────────────────────────────────────

func _rescue_focus() -> void:
	if not is_inside_tree() or not is_visible_in_tree():
		return
	var owner: Control = get_viewport().gui_get_focus_owner()
	if owner != null and is_instance_valid(owner) and is_ancestor_of(owner) and owner.is_visible_in_tree():
		if not (owner is BaseButton and (owner as BaseButton).disabled):
			return

	if _list_view.visible:
		for b: Button in _list_claim_buttons:
			if is_instance_valid(b) and b.is_visible_in_tree() and not b.disabled:
				b.grab_focus()
				return
		if _claim_all_wrap.visible and _claim_all_btn.is_visible_in_tree():
			_claim_all_btn.grab_focus()
			return
	elif _tree_view.visible:
		if _d_claim_btn.is_visible_in_tree() and not _d_claim_btn.disabled:
			_d_claim_btn.grab_focus()
			return
		var node_btn: Control = _tree_canvas.get_initial_focus_target()
		if node_btn != null and node_btn.is_visible_in_tree():
			node_btn.grab_focus()
			return

	var rb: Button = _rail_buttons.get(_active_nav, null) as Button
	if rb != null and is_instance_valid(rb) and rb.is_visible_in_tree():
		rb.grab_focus()


func _deny_offline(btn: Button = null) -> void:
	SFX.play_ui(get_tree(), "unlock_reset", -8.0, 1.0)
	if btn != null and is_instance_valid(btn):
		_flash(btn, 0.30)
	_flash_offline_banner()


func _flash_offline_banner() -> void:
	if not is_inside_tree():
		return
	if _offline_flash_tw != null and _offline_flash_tw.is_valid():
		_offline_flash_tw.kill()
	_offline_banner.add_theme_stylebox_override("panel", _offline_banner_style(true))
	_offline_banner.modulate = BUY_FLASH
	_offline_flash_tw = create_tween()
	_offline_flash_tw.tween_property(_offline_banner, "modulate", Color.WHITE, 0.30)
	_offline_flash_tw.tween_callback(func() -> void:
		if is_instance_valid(_offline_banner):
			_offline_banner.add_theme_stylebox_override("panel", _offline_banner_style(false))
	)


func _offline_banner_style(flashed: bool) -> StyleBoxFlat:
	if flashed:
		return UITheme.style(Color(1.0, 1.0, 1.0, 0.14), UITheme.RADIUS, Color.WHITE, 2, 18.0, 10.0)
	return UITheme.style(Color(UITheme.DANGER, 0.10), UITheme.RADIUS, Color(UITheme.DANGER, 0.55), 1, 18.0, 10.0)


func _flash(target: CanvasItem, duration: float) -> void:
	if not is_inside_tree():
		return
	target.modulate = BUY_FLASH
	create_tween().tween_property(target, "modulate", Color.WHITE, duration)


func _refresh_static_labels() -> void:
	if not _built:
		return
	_offline_tag_lbl.text = tr("ÇEVRİMDIŞI")
	_offline_msg_lbl.text = tr("Kayıtlı önbellek salt-okunur gösteriliyor — ödül almak için bağlantı gerekli.")
	_offline_retry_btn.text = tr("YENİDEN BAĞLAN")
	_list_reset_lbl.text = tr("YENİLENME")
	_d_prog_hdr.text = tr("İLERLEME")
	_d_rewards_hdr.text = tr("ÖDÜLLER")


func _ring_style() -> StyleBoxFlat:
	var s := UITheme.style(Color.TRANSPARENT, 0, UITheme.FRAME, 2)
	s.draw_center = false
	s.set_expand_margin_all(3.0)
	return s


func _focusable(c: Control) -> void:
	c.focus_mode = Control.FOCUS_ALL
	if c is Button:
		(c as Button).add_theme_stylebox_override("focus", _ring_style())


func _set_soft(btn: Button, soft: bool) -> void:
	btn.set_meta("glow_off", soft)
	if soft:
		var st := UITheme.style(Color(1.0, 1.0, 1.0, 0.05), UITheme.RADIUS, UITheme.BORDER, 1, 16.0, 10.0)
		for s: String in BUTTON_STATES:
			btn.add_theme_stylebox_override(s, st)
		for c: String in BUTTON_FONT_COLORS:
			btn.add_theme_color_override(c, UITheme.TEXT_DIM)
	else:
		for s: String in BUTTON_STATES:
			btn.remove_theme_stylebox_override(s)
		for c: String in BUTTON_FONT_COLORS:
			btn.remove_theme_color_override(c)


func _apply_bar_style(bar: ProgressBar, st: String) -> void:
	bar.add_theme_stylebox_override("background", UITheme.style(BAR_BG, 0, UITheme.BORDER, 1))
	var fill_col: Color = UITheme.ACCENT if st == "completed" \
		else (Color(DONE_COLOR, 0.72) if st == "claimed" else BAR_FILL)
	bar.add_theme_stylebox_override("fill", UITheme.style(fill_col, 0))


func _tint_icon(ic: Control, icon_id: String, col: Color) -> void:
	ic.set("icon_id", icon_id)
	ic.set("color", col)


func _tree_nav_key(tree_id: String) -> String:
	return "tree:" + tree_id


func _is_tree_nav(nav_key: String) -> bool:
	return nav_key.begins_with("tree:")


func _nav_to_tree_id(nav_key: String) -> String:
	return nav_key.substr(5) if nav_key.begins_with("tree:") else ""


func _status_rank(st: String) -> int:
	match st:
		"completed":
			return 0
		"active":
			return 1
		"claimed":
			return 2
		_:
			return 3


func _count_stats(qs: Array[Dictionary]) -> Dictionary:
	var done_cnt: int = 0
	var ready_cnt: int = 0
	var claimed_cnt: int = 0
	for q: Dictionary in qs:
		var st: String = String(q.get("status", "active"))
		if st == "completed":
			done_cnt += 1
			ready_cnt += 1
		elif st == "claimed":
			done_cnt += 1
			claimed_cnt += 1
	return {"done": done_cnt, "ready": ready_cnt, "claimed": claimed_cnt}


func _find_first_ready_nav(
		daily_qs: Array[Dictionary],
		weekly_qs: Array[Dictionary],
		event_qs: Array[Dictionary],
		trees: Array[Dictionary]
) -> String:
	if int(_count_stats(daily_qs)["ready"]) > 0:
		return "daily"
	if int(_count_stats(weekly_qs)["ready"]) > 0:
		return "weekly"
	if int(_count_stats(event_qs)["ready"]) > 0:
		return "event"
	for t: Dictionary in trees:
		if int(t.get("unclaimed_nodes", 0)) > 0:
			return _tree_nav_key(String(t["id"]))
	return ""


func _first_completed_in_tree(tree_id: String) -> String:
	for n: Dictionary in QUESTS.get_tree_nodes(tree_id):
		if String(n.get("status", "")) == "completed":
			return String(n.get("id", ""))
	return ""


func _pick_default_tree_node(nodes: Array[Dictionary]) -> String:
	for n: Dictionary in nodes:
		if String(n.get("status", "")) == "completed":
			return String(n.get("id", ""))
	for n: Dictionary in nodes:
		if String(n.get("status", "")) == "active":
			return String(n.get("id", ""))
	return String(nodes[0].get("id", "")) if not nodes.is_empty() else ""


func _event_rail_sub(event_qs: Array[Dictionary]) -> String:
	var min_days: int = 999
	for q: Dictionary in event_qs:
		if bool(q.get("expired_claimable", false)):
			min_days = mini(min_days, maxi(1, int(q.get("days_left_to_claim", 1))))
	if min_days < 999:
		return ("%dd" % min_days) if LANG.current() == "en" else ("%dg" % min_days)
	return ""


func _fmt_hms(sec: int) -> String:
	var s: int = maxi(0, sec)
	var h: int = s / 3600
	var m: int = (s % 3600) / 60
	var rem: int = s % 60
	return "%02d:%02d:%02d" % [h, m, rem]


func _fmt_weekly_short(sec: int) -> String:
	var s: int = maxi(0, sec)
	if s < 3600:
		return _fmt_hms(s)
	var d: int = s / 86400
	var h: int = (s % 86400) / 3600
	var m: int = (s % 3600) / 60
	if d > 0:
		return ("%dd %02dh" % [d, h]) if LANG.current() == "en" else ("%dg %02ds" % [d, h])
	return ("%dh %02dm" % [h, m]) if LANG.current() == "en" else ("%ds %02dd" % [h, m])


func _fmt_weekly_long(sec: int) -> String:
	var s: int = maxi(0, sec)
	if s < 3600:
		return _fmt_hms(s)
	var d: int = s / 86400
	var h: int = (s % 86400) / 3600
	var m: int = (s % 3600) / 60
	if d > 0:
		return ("%dd %02dh %02dm" % [d, h, m]) if LANG.current() == "en" else ("%dg %02ds %02dd" % [d, h, m])
	return _fmt_hms(s)
