## HUD.gd
## Oyun içi ekran. UI tamamen kodla kurulur (tscn sadece CanvasLayer), görünüm UITheme paletinden gelir.
##   Üst orta  : hedef (kart) durumu + uyarı bandı (sol üst skor paneli kaldırıldı — skor TAB tablosunda)
##   Sağ üst   : kill feed                         Sağ alt  : minimap (Minimap.gd, başlıksız)
##   Sol alt   : oyuncu kartı (%70 ölçek; karakter, can, mermi + şarjör ilerlemesi)
##   Katmanlar : düşük can vinyeti, ölüm/yeniden doğuş, TAB skor tablosu, ESC menü, oyun sonu.
## Oyun mantığına dokunmaz — sadece GameManager/TeamManager/Player sinyallerini dinler.

extends CanvasLayer

const KILL_FEED_MAX := 5
const RESPAWN_TIME := 3.0  # GameManager._schedule_respawn ile aynı
const PROFILE := preload("res://scenes/profile/PlayerProfile.gd")
const ICONS := preload("res://scenes/ui/IconSet.gd")
const WEAPON_RENDER := preload("res://scenes/ui/WeaponRender.gd")
const MATCH_END := preload("res://scenes/ui/MatchEndOverlay.gd")
const HUD_WIDGETS := preload("res://scenes/ui/TacticalHudWidgets.gd")
const POWER_WHEEL := preload("res://scenes/ui/PowerWheel.gd")
## Güç slotu sol-alt HUD panelinin sağında (27 kenar + 472 panel + 19 boşluk)
const SIDE_COL_X := 518
const SFX := preload("res://scenes/audio/Sfx.gd")
## Kapı kilidi bip aralığı: başta yavaş, açılmaya yaklaştıkça hızlanır (konumsuz — kapının yerini ele vermez)
const UNLOCK_TICK_SLOW := 0.5
const UNLOCK_TICK_FAST := 0.12
var _unlock_tick_t := 0.0

## Yeni güçler (docs/ux/new-powers.md) — PowerupManager.Type indeksleri (enum SONA eklendi, sabit: 7/8/9)
const T_INVIS := 7
const T_SPECIAL := 8
const T_BREAKER := 9
## INFO yoksa (çok erken kare) yedek renkler — asıl kaynak PowerupManager.INFO
const COL_INVIS := Color(0.72, 0.62, 1.0)
const COL_SPECIAL := Color(1.0, 0.12, 0.12)
const COL_BREAKER := Color(0.80, 0.92, 0.36)
const DENY_TEXT := "Sadece tuzaktayken kullanılır"   # PowerupManager.notice — ret geri bildirimi (slot kırmızı flaş + ses)
const PLAYER_SCRIPT := preload("res://scenes/player/Player.gd")
## Özel silah öldürme yöntemi = Player.DAMAGE_SPECIAL (4; bıçak 2 / arkadan 3 ile çakışmaz)
var _kill_special: int = PLAYER_SCRIPT.DAMAGE_SPECIAL

var _root: Control
var _local_player: Node = null
var _unlock_team := -1

# Hedef + uyarı (Alan Wake tarzı sade koyu mesaj kutuları)
var _objective_chip: PanelContainer
var _objective_lbl: Label
var _card_slots: HBoxContainer   # çoklu kart göstergesi (kart başına çizgi)
var _alert_toast: Control        # HUD_WIDGETS.AlanWakeToast (durum uyarıları)
var _tip_toast: Control          # HUD_WIDGETS.AlanWakeToast (oyun içi tavsiyeler)
var _last_obj_tip := ""          # hedef çipi tavsiyesi sadece DEĞİŞİNCE gösterilir
var _time_chip: PanelContainer
var _time_lbl: Label
var _last_minute_warned := false
var _unlock_panel: PanelContainer
var _unlock_lbl: Label
var _unlock_bar: RingProgress


## Dolan çember (kapı kilidi): şarjör halkası gibi, saat yönünde tepeden dolar
class RingProgress extends Control:
	var value := 0.0:
		set(v):
			value = clampf(v, 0.0, 1.0)
			queue_redraw()
	var color := Color.WHITE:
		set(c):
			color = c
			queue_redraw()

	func _draw() -> void:
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.5 - 2.5
		draw_arc(c, r, 0.0, TAU, 48, Color(1, 1, 1, 0.16), 3.0, true)
		if value > 0.0:
			draw_arc(c, r, -PI * 0.5, -PI * 0.5 + TAU * value, maxi(6, int(48.0 * value)), color, 3.0, true)
var _last_unlock := 0.0

# Kill feed
var _kill_feed_root: VBoxContainer

# Oyuncu kartı + güç kutusu + güç çiplerinin ortak tutucusu. Ölüm bandı açıkken SADECE bunun alfası söner:
# çocukların kendi visible/modulate değerlerine dokunulmaz (güçler kapalıysa gizli kalır, slot parlama tween'leri bozulmaz)
const STATUS_FADE_TIME := 0.2
var _status_group: Control
var _sat_sweep: Control          # HUD_WIDGETS.SatelliteSweep (takım uydusu anı)

# Sol-alt HUD kümesi (Karakter adı · Kalp · Mermi · Koşu · Çömelme · Fener)
var _player_card: PanelContainer
var _player_card_style: StyleBoxFlat
var _card_heal_tween: Tween
var _char_lbl: Label
var _team_chip_lbl: Label
var _heart_gauge: Control
var _ammo_strip: Control
var _knife_icon: Control
var _sprint_gauge: Control
var _crouch_gauge: Control
var _flashlight_gauge: Control
var _max_health := 100.0
var _last_health := -1.0

# Katmanlar
var _vignette: TextureRect
var _hit_flash := 0.0
var _heal_vignette: ColorRect
var _heal_pulse_t := -1.0            # 0..HEAL_PULSE_DUR arası aktif; < 0 kapalı
var _heal_pulse_peak := 0.70         # yeşil yoğunluğu (0.70 = %70)
var _last_heal_ms := -100000         # HoT ikincil tiklerini ayırt etmek için
var _blind_rect: ColorRect
var _blind_alpha := 0.0
var _blind_hold := 0.0
var _blind_fade := 1.0
var _death_overlay: Control          # DeathRecap.gd — BF1 tarzı alt bilgi bandı
var _kill_notice: Control            # KillNotice.gd — öldürünce orta altta bildirim
var _duel: Dictionary = {}           # rakip peer → [benim ona leşim, onun bana leşi] (ölüm bandı "SEN – RAKİP")
var _scoreboard_panel: PanelContainer
var _scoreboard_content: GridContainer
var _scoreboard_visible := false
var _sb_title_font: FontVariation   # skor tablosu: kalın OLMAYAN başlık/etiket fontları
var _sb_caps_font: FontVariation
var _sb_title: Label
var _sb_underline: ColorRect
var _pause_panel: Control
var _end_overlay: Control            # MatchEndOverlay.gd — efektli oyun sonu & XP sunumu
var _chat: ChatBox
var _crosshair: Control
var _settings_window: Control

# Güç envanteri
var _powerups: Node = null
var _item_slot: PanelContainer
var _item_icon_holder: CenterContainer
var _item_name: Label
var _item_type := -1                 # slottaki güç (-1 = boş)
var _slot_style: StyleBoxFlat = null
var _slot_col := UITheme.TEXT_DIM
var _deny_t := 0.0                   # tuzak çözücü reddi — slot kenarı kırmızı flaş (sn)
var _armed := false                  # yerel oyuncu özel silahı hazır (Player.special_armed_changed)
var _local_trapped := false          # yerel oyuncu tuzakta (is_trapped poll)
var _trapped_seen_ms := -100000      # son kez tuzakta görüldüğü an — ölüm RPC'si is_trapped'i poll'dan önce sıfırlayabilir

# Durum çipleri (slotun sağı) — görünmezlik / özel silah hazır / tuzak çözücü "Q"
var _chip_box: VBoxContainer
var _chip_invis: Dictionary = {}
var _chip_armed: Dictionary = {}
var _chip_breaker: Dictionary = {}
var _slot_cd_lbl: Label = null       # Sınırsız Güç modu: güç slotunun kendi içindeki bekleme sayacı
var _slot_cd_bar: ProgressBar = null
var _slot_cd_fill: StyleBoxFlat = null
var _power_wheel: Control = null
var _invis_active := false
var _invis_total := 6.0
var _invis_left := 0.0
var _invis_tween: Tween = null


func _ready() -> void:
	UITheme.apply(get_tree())
	if GameManager.state != GameManager.State.CHARACTER_SELECT:
		preload("res://scenes/audio/MenuMusic.gd").stop(get_tree())   # oyun başladı → menü müziği biter (kullanıcı isteği)
	GameManager.game_ended.connect(_on_game_ended)
	GameManager.card_picked_up.connect(_on_card_picked_up)
	GameManager.card_dropped.connect(_on_card_dropped)
	GameManager.kill_happened.connect(_on_kill_happened)
	GameManager.local_player_spawned.connect(_on_local_player_spawned)
	GameManager.warmup_status.connect(_on_warmup_status)
	GameManager.game_started.connect(_on_match_started)

	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.theme = UITheme.theme  # CanvasLayer altında tema root'tan miras alınmaz → doğrudan bağla
	add_child(_root)

	_setup_vignette()
	_sat_sweep = HUD_WIDGETS.SatelliteSweep.new()   # panellerin altında — yazılar okunur kalır
	_root.add_child(_sat_sweep)
	_setup_objective()
	_setup_countdown()
	_setup_kill_feed()
	_setup_player_card()
	_setup_item_slot()
	_setup_chat()
	_setup_minimap()
	_setup_death_overlay()
	_setup_scoreboard()
	_crosshair = preload("res://scenes/ui/Crosshair.gd").new()
	_root.add_child(_crosshair)  # menülerin altında kalsın — menü açıkken zaten gizlenir
	_power_wheel = POWER_WHEEL.new()
	_power_wheel.setup(_powerups)
	_root.add_child(_power_wheel)
	_setup_blind_overlay()       # flaş körlüğü HUD'ı da kapatır, menüleri değil
	_setup_pause_menu()
	_settings_window = preload("res://scenes/ui/SettingsWindow.gd").new()
	_root.add_child(_settings_window)   # pause menüsünün üstünde
	_setup_end_overlay()

	_update_objective()
	if GameManager.state == GameManager.State.CHARACTER_SELECT:
		set_char_select_hidden(true)


## Harita karakter seçimi aşamasındayken HUD gizlenir ve girdi/işlem tüketmez; maç başlayınca etkinleşir
func set_char_select_hidden(hidden: bool) -> void:
	visible = not hidden
	process_mode = Node.PROCESS_MODE_DISABLED if hidden else Node.PROCESS_MODE_INHERIT
	if not hidden:
		preload("res://scenes/audio/MenuMusic.gd").stop(get_tree())
		if _objective_lbl != null:
			_update_objective()


## Dil değişince (ESC → AYARLAR) kodla biçimlenmiş metinleri yeniden yaz — sabit metinleri Control'ler kendisi çevirir
func _notification(what: int) -> void:
	if what != NOTIFICATION_TRANSLATION_CHANGED or _objective_lbl == null:
		return
	if _local_player and is_instance_valid(_local_player) and _team_chip_lbl != null:
		if GameManager.is_deathmatch_cards():
			_team_chip_lbl.text = tr("HERKES TEK")
		else:
			_team_chip_lbl.text = tr("%s TAKIM") % UITheme.team_tag(_local_player.team_id)
	_update_objective()


func _process(delta: float) -> void:
	_update_unlock_ticks(delta)
	_update_time_chip()
	# Menü/oyun sonu açıkken sohbet Enter ile açılmasın
	_chat.enabled = not _pause_panel.visible and not _end_overlay.visible
	_crosshair.allowed = _chat.enabled and _alert_test == null and not POWER_WHEEL.is_open   # test paneli / güç çemberi açıkken fare serbest

	# TAB skor tablosu (sohbete yazarken TAB kanal değiştirir)
	var tab := Input.is_key_pressed(KEY_TAB) and not ChatBox.is_typing \
		and not _pause_panel.visible
	if tab != _scoreboard_visible:
		_scoreboard_visible = tab
		_scoreboard_panel.visible = tab
		if tab:
			_refresh_scoreboard()
			# Oyun sonu ekranı açıkken tablo onun ÜSTÜNDE görünsün
			if _end_overlay.visible:
				_scoreboard_panel.get_parent().move_to_front()

	_update_carrier_bar_position()
	_update_trap_bar_position()
	_update_power_status(delta)

	# Koşu / çömelme / fener siluet göstergeleri
	if _local_player and is_instance_valid(_local_player) and _sprint_gauge:
		var p := _local_player
		_sprint_gauge.call(&"update_state", p.sprint_stamina, p.sprint_locked, p.move_mode == 0)
		_crouch_gauge.call(&"update_state", p.crouch_stamina, p.crouch_locked, p.move_mode == 2)
		_flashlight_gauge.call(&"update_state", p.flashlight_stamina, p.flashlight_locked, p.flashlight_off)

	# Hasar flaşı + düşük can vinyeti
	_hit_flash = maxf(_hit_flash - delta * 2.5, 0.0)
	var low := 0.0
	if _local_player and is_instance_valid(_local_player) and not _local_player.is_dead:
		var ratio: float = _local_player.health / maxf(_local_player.max_health, 1.0)
		if ratio < 0.35:
			low = (0.35 - ratio) / 0.35 * (0.75 + 0.25 * sin(Time.get_ticks_msec() / 180.0))
	_vignette.modulate.a = clampf(maxf(low, _hit_flash), 0.0, 1.0)
	# Sağlık gücü → 4 köşede yumuşak çift-nabızlı yeşil vinyet (%70 yoğunluk)
	if _heal_pulse_t >= 0.0:
		_heal_pulse_t += delta
		var p := _heal_pulse_t / HEAL_PULSE_DUR
		if p >= 1.0:
			_heal_pulse_t = -1.0
			_heal_vignette.modulate.a = 0.0
		else:
			var env: float
			if p < 0.12:
				env = p / 0.12
			elif p < 0.28:
				env = lerpf(1.0, 0.52, (p - 0.12) / 0.16)
			elif p < 0.45:
				env = lerpf(0.52, 0.85, (p - 0.28) / 0.17)
			else:
				var tail := (p - 0.45) / 0.55
				env = 0.85 * pow(1.0 - tail, 1.8)
			_heal_vignette.modulate.a = env * _heal_pulse_peak
	else:
		_heal_vignette.modulate.a = 0.0

	# Flaş körlüğü: tam beyaz bekler, sonra söner
	if _blind_hold > 0.0:
		_blind_hold -= delta
	elif _blind_alpha > 0.0:
		_blind_alpha = maxf(_blind_alpha - delta * _blind_fade, 0.0)
	_blind_rect.color.a = _blind_alpha
	_blind_rect.visible = _blind_alpha > 0.0

	# Ölüm ekranı + geri sayım
	var dead: bool = _local_player != null and is_instance_valid(_local_player) and _local_player.is_dead
	if dead and not _death_overlay.visible and not _end_overlay.visible:
		_death_overlay.visible = true
		_death_overlay.start_countdown(RESPAWN_TIME)
	elif not dead and _death_overlay.visible and _debug_death_t <= 0.0:
		_death_overlay.visible = false
	_debug_death_t = maxf(_debug_death_t - delta, 0.0)
	_update_status_fade(delta)

	# Oyun sonu — lobiye otomatik dönüş geri sayımı (kozmetik; dönüşü GameManager RPC'si yapar)
	if _end_overlay.visible:
		_end_overlay.update_countdown(delta)

	# Kart sendeyse hedef çipi nabız atar
	if GameManager.is_card_carrier(NetworkManager.get_local_id()):
		_objective_chip.modulate.a = 0.75 + 0.25 * sin(Time.get_ticks_msec() / 150.0)
	else:
		_objective_chip.modulate.a = 1.0


## Ölüm bandı (gerçek ölüm ya da U paneli önizlemesi) görünürken kart + güç kutusu söner, bant kapanınca geri gelir.
## Tek kaynak bandın görünürlüğü: doğuş, maç sonu, oyuncunun silinmesi ve migration aynı yoldan geri açar.
func _update_status_fade(delta: float) -> void:
	var target := 0.0 if _death_overlay.visible else 1.0
	if _status_group.modulate.a != target:
		_status_group.modulate.a = move_toward(_status_group.modulate.a, target, delta / STATUS_FADE_TIME)


func _on_reveal_started(_kind: String, _duration: float, own_team: bool) -> void:
	if own_team:
		_sat_sweep.call(&"play")


func _unhandled_key_input(event: InputEvent) -> void:
	# Debug kısayolları (sadece debug derleme): U uyarı test paneli (ESC kapatır), L haritayı aydınlat
	if OS.is_debug_build() and event is InputEventKey and event.pressed and not event.echo \
			and (_alert_test != null or not ChatBox.is_typing):
		var k := (event as InputEventKey).physical_keycode
		if k == KEY_U or (k == KEY_ESCAPE and _alert_test != null):
			_toggle_alert_test()
			get_viewport().set_input_as_handled()
			return
		if k == KEY_L and not ChatBox.is_typing:
			var on: bool = preload("res://scenes/world/SceneLighting.gd").toggle_test_bright(get_tree().current_scene)
			_on_powerup_notice(tr("TEST: harita aydınlatması AÇIK" if on else "TEST: harita aydınlatması KAPALI"), UITheme.SIGNAL)
			get_viewport().set_input_as_handled()
			return
	if event is InputEventKey and event.pressed and not event.echo and not ChatBox.is_typing:
		var k_phys := (event as InputEventKey).physical_keycode
		if k_phys == KEY_B and NetworkManager.is_unlimited_powers() and GameManager.match_live \
				and not _pause_panel.visible and not _end_overlay.visible and _power_wheel != null:
			var dead_now: bool = _local_player != null and is_instance_valid(_local_player) and _local_player.is_dead
			if not dead_now:
				_power_wheel.toggle()
				get_viewport().set_input_as_handled()
				return
	if event is InputEventKey and event.keycode == KEY_ESCAPE and event.pressed and not event.echo:
		# Oyun bitmişse ESC menüsü açılmasın
		if _end_overlay.visible:
			return
		if _power_wheel != null and _power_wheel.visible:
			_power_wheel.close()
			get_viewport().set_input_as_handled()
			return
		_toggle_pause_menu()
		get_viewport().set_input_as_handled()


# ─────────────────────────────────────────────
#  Kurulum
# ─────────────────────────────────────────────

const HEAL_GLOW_INTENSITY := 0.70    # %70 yeşil yoğunluğu
const HEAL_PULSE_DUR := 1.65         # çift nabız toplam süresi (sn)

func _setup_vignette() -> void:
	_vignette = _make_vignette(UITheme.DANGER, 0.55)                # hasar / düşük can
	_heal_vignette = _make_corner_heal_vignette()                   # 4 köşeye odaklı yumuşak yeşil parıltı


func _make_corner_heal_vignette() -> ColorRect:
	var sh := Shader.new()
	sh.code = """
shader_type canvas_item;
uniform vec3 glow_color : source_color = vec3(0.133, 0.827, 0.502);
uniform float corner_alpha = 0.42;

void fragment() {
	vec2 uv = UV;
	float d0 = length(uv - vec2(0.0, 0.0));
	float d1 = length(uv - vec2(1.0, 0.0));
	float d2 = length(uv - vec2(0.0, 1.0));
	float d3 = length(uv - vec2(1.0, 1.0));
	float g = 0.0;
	g += smoothstep(0.40, 0.0, d0) * smoothstep(0.40, 0.0, d0);
	g += smoothstep(0.40, 0.0, d1) * smoothstep(0.40, 0.0, d1);
	g += smoothstep(0.40, 0.0, d2) * smoothstep(0.40, 0.0, d2);
	g += smoothstep(0.40, 0.0, d3) * smoothstep(0.40, 0.0, d3);
	float a = clamp(g, 0.0, 1.0) * corner_alpha;
	COLOR = vec4(glow_color, a);
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = sh
	var r := ColorRect.new()
	r.material = mat
	r.color = Color.WHITE
	r.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.modulate.a = 0.0
	_root.add_child(r)
	return r


func _make_vignette(color: Color, edge_alpha: float) -> TextureRect:
	var grad := Gradient.new()
	grad.set_color(0, Color(color, 0.0))
	grad.set_color(1, Color(color, edge_alpha))
	grad.add_point(0.55, Color(color, 0.0))
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 1.0)
	var v := TextureRect.new()
	v.texture = tex
	v.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	v.stretch_mode = TextureRect.STRETCH_SCALE
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.modulate.a = 0.0
	_root.add_child(v)
	return v


## Flaş bombası körlüğü — PowerupManager.flashed(strength)
func _setup_blind_overlay() -> void:
	_blind_rect = ColorRect.new()
	_blind_rect.color = Color(0.97, 0.98, 1.0, 0.0)
	_blind_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_blind_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_blind_rect.visible = false
	_root.add_child(_blind_rect)


func _on_flashed(strength: float) -> void:
	# Kulak çınlaması — körlüğün gücüyle (sırtı dönük/uzak: daha kısık)
	SFX.play_ui(get_tree(), "tinnitus", linear_to_db(clampf(strength, 0.05, 1.0)) - 3.0, 1.0, SFX.BUS_SFX)
	# Tam etki: ~2.3 s bembeyaz + ~2.5 s sönme; uzak/sırtı dönük: kısa ve yarı saydam
	_blind_alpha = maxf(_blind_alpha, clampf(strength * 1.25, 0.0, 1.0))
	_blind_hold = maxf(_blind_hold, 0.3 + 2.0 * strength)
	_blind_fade = 1.0 / (0.8 + 1.7 * strength)


func _setup_objective() -> void:
	var col := VBoxContainer.new()
	col.set_anchors_preset(Control.PRESET_CENTER_TOP)
	col.offset_left = -433
	col.offset_right = 433
	col.offset_top = 27
	col.offset_bottom = 27
	col.add_theme_constant_override("separation", 17)
	_root.add_child(col)

	var wrap := CenterContainer.new()
	col.add_child(wrap)
	_objective_chip = PanelContainer.new()
	wrap.add_child(_objective_chip)
	var obj_box := VBoxContainer.new()
	obj_box.add_theme_constant_override("separation", 8)
	_objective_chip.add_child(obj_box)
	_objective_lbl = UITheme.label("", 22, UITheme.ACCENT, UITheme.font_caps)
	_objective_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	obj_box.add_child(_objective_lbl)
	# Çoklu kart: "KARTLAR" altında kart başına bir çizgi (alınmış = beyaz, yerde = soluk gri), ortalı
	_card_slots = HBoxContainer.new()
	_card_slots.alignment = BoxContainer.ALIGNMENT_CENTER
	_card_slots.add_theme_constant_override("separation", 12)
	_card_slots.visible = false
	obj_box.add_child(_card_slots)
	_build_time_chip(col)

	# Kapı kilidi ilerlemesi (biri kilit bölgesindeyken herkese görünür)
	var unlock_wrap := CenterContainer.new()
	col.add_child(unlock_wrap)
	_unlock_panel = PanelContainer.new()
	_unlock_panel.visible = false
	UITheme.add_brackets(_unlock_panel, UITheme.FRAME, 12.0, 2.0, -4.0)
	unlock_wrap.add_child(_unlock_panel)
	# Yazı + hemen yanında dolan çember (saniye yazılmaz — kullanıcı)
	var urow := HBoxContainer.new()
	urow.add_theme_constant_override("separation", 14)
	_unlock_panel.add_child(urow)
	_unlock_lbl = UITheme.label("", 20, UITheme.ACCENT, UITheme.font_caps)
	_unlock_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	urow.add_child(_unlock_lbl)
	_unlock_bar = RingProgress.new()
	_unlock_bar.custom_minimum_size = Vector2(30, 30)
	_unlock_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	urow.add_child(_unlock_bar)
	_build_carrier_bar()
	GameManager.door_unlock_changed.connect(_on_door_unlock_changed)
	GameManager.cards_changed.connect(_update_objective)

	# Oyun içi uyarı ve tavsiye kutuları (Alan Wake tarzı düz koyu duman + satır içi beyaz tuş rozetleri)
	var alert_wrap := CenterContainer.new()
	col.add_child(alert_wrap)
	_alert_toast = HUD_WIDGETS.AlanWakeToast.new(23)
	alert_wrap.add_child(_alert_toast)

	var tip_wrap := CenterContainer.new()
	col.add_child(tip_wrap)
	_tip_toast = HUD_WIDGETS.AlanWakeToast.new(20)
	tip_wrap.add_child(_tip_toast)
	_ignore_mouse_recursive(col)


func _setup_kill_feed() -> void:
	_kill_feed_root = VBoxContainer.new()
	_kill_feed_root.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_kill_feed_root.offset_left = -680
	_kill_feed_root.offset_right = -27
	_kill_feed_root.offset_top = 27
	_kill_feed_root.add_theme_constant_override("separation", 10)
	_kill_feed_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_kill_feed_root)


func _setup_player_card() -> void:
	_status_group = Control.new()
	_status_group.set_anchors_preset(Control.PRESET_FULL_RECT)
	_status_group.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_status_group)

	# Sol-alt HUD paneli: koyu saydam cam + beyaz köşeli parantezler (┌ ┐ └ ┘), üstte karakter adı + takım
	var card := PanelContainer.new()
	card.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	card.offset_left = 27
	card.offset_bottom = -27
	card.offset_top = -184
	card.offset_right = 499
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_player_card_style = UITheme.style(Color(UITheme.BG, 0.56), UITheme.RADIUS, UITheme.BORDER, 1, 18, 12)
	card.add_theme_stylebox_override("panel", _player_card_style)
	UITheme.add_brackets(card, UITheme.FRAME, 15.0, 2.5, -5.0)
	_status_group.add_child(card)
	_player_card = card

	var body := Control.new()
	body.custom_minimum_size = Vector2(436, 130)
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(body)

	# Üst satır: kalp ikonunun tam üstünde karakter adı + sağda takım etiketi
	var top := HBoxContainer.new()
	top.position = Vector2(4, 0)
	top.size = Vector2(428, 24)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(top)
	_char_lbl = UITheme.label("—", 19, UITheme.TEXT, UITheme.font_caps)
	_char_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(_char_lbl)
	_team_chip_lbl = UITheme.label("", 14, UITheme.TEXT_DIM, UITheme.font_caps)
	_team_chip_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(_team_chip_lbl)

	# 1) Gerçekçi anatomik kalp (karakter adının tam altında — kırmızı sıvı dolumu + <%20 lub-dub nabız)
	_heart_gauge = HUD_WIDGETS.HeartGauge.new(90.0)
	_heart_gauge.position = Vector2(2, 32)
	body.add_child(_heart_gauge)

	# 2) Üst sağ: yan yana mermi dizisi (4x süper-örneklemeli keskin doku, atışta büyüyüp küçülerek eksilir)
	_ammo_strip = HUD_WIDGETS.AmmoStrip.new()
	_ammo_strip.position = Vector2(108, 34)
	body.add_child(_ammo_strip)

	# Sadece bıçak modu: mermi dizisi yerine beyaz bıçak silueti
	_knife_icon = WEAPON_RENDER.make_rect("knife", Vector2(124, 38))
	_knife_icon.size = Vector2(124, 38)
	_knife_icon.position = Vector2(108, 32)
	_knife_icon.visible = false
	body.add_child(_knife_icon)

	# 3) Alt sağ sıra: Koşan Asker (3 ince hız çizgisi) · Silahlı Çömelen Asker · Kısa El Feneri
	_sprint_gauge = HUD_WIDGETS.SilhouetteGauge.new(HUD_WIDGETS.SilhouetteGauge.TYPE_RUNNER, Vector2(66, 54))
	_sprint_gauge.position = Vector2(104, 74)
	body.add_child(_sprint_gauge)

	_crouch_gauge = HUD_WIDGETS.SilhouetteGauge.new(HUD_WIDGETS.SilhouetteGauge.TYPE_CROUCH, Vector2(62, 54))
	_crouch_gauge.position = Vector2(184, 74)
	body.add_child(_crouch_gauge)

	_flashlight_gauge = HUD_WIDGETS.SilhouetteGauge.new(HUD_WIDGETS.SilhouetteGauge.TYPE_FLASHLIGHT, Vector2(66, 36))
	_flashlight_gauge.position = Vector2(262, 83)
	body.add_child(_flashlight_gauge)

	_ignore_mouse_recursive(card)


## Tek slotluk güç envanteri — oyuncu kartının sağında. PowerupManager (Map'te kardeş node) sinyallerini dinler.
func _setup_item_slot() -> void:
	_item_slot = PanelContainer.new()
	_item_slot.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_item_slot.offset_left = SIDE_COL_X
	_item_slot.offset_top = -27
	_item_slot.offset_bottom = -27
	_item_slot.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_item_slot.custom_minimum_size = Vector2(173, 173)
	_status_group.add_child(_item_slot)

	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 3)
	_item_slot.add_child(box)
	var head := HBoxContainer.new()
	box.add_child(head)
	var cap := UITheme.label("GÜÇ", 15, UITheme.TEXT_DIM, UITheme.font_caps)
	cap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(cap)
	var key := PanelContainer.new()
	key.add_theme_stylebox_override("panel", UITheme.style(Color(1, 1, 1, 0.08), 7, UITheme.BORDER, 1, 8, 0))
	key.add_child(UITheme.label("Q", 17, UITheme.TEXT, UITheme.font_bold))
	head.add_child(key)
	_item_icon_holder = CenterContainer.new()
	_item_icon_holder.custom_minimum_size = Vector2(56, 56) if NetworkManager.is_unlimited_powers() else Vector2(64, 64)
	box.add_child(_item_icon_holder)
	_item_name = UITheme.label("BOŞ", 15, UITheme.TEXT_DIM, UITheme.font_caps)
	_item_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_item_name)
	if NetworkManager.is_unlimited_powers():
		# Sınırsız Güç modu: yan çip yerine süre sayacı + ince dolum barı doğrudan güç slotunun içinde
		var cd_box := VBoxContainer.new()
		cd_box.add_theme_constant_override("separation", 3)
		var cd_sep := ColorRect.new()
		cd_sep.color = Color(1, 1, 1, 0.12)
		cd_sep.custom_minimum_size = Vector2(0, 1)
		cd_box.add_child(cd_sep)
		_slot_cd_lbl = UITheme.label("HAZIR", 14, UITheme.SIGNAL, UITheme.font_mono)
		_slot_cd_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cd_box.add_child(_slot_cd_lbl)
		_slot_cd_bar = ProgressBar.new()
		_slot_cd_bar.show_percentage = false
		_slot_cd_bar.max_value = 1.0
		_slot_cd_bar.value = 1.0
		_slot_cd_bar.custom_minimum_size = Vector2(0, 5)
		_slot_cd_fill = UITheme.style(UITheme.SIGNAL, 2)
		_slot_cd_bar.add_theme_stylebox_override("fill", _slot_cd_fill)
		_slot_cd_bar.add_theme_stylebox_override("background", UITheme.style(Color(1, 1, 1, 0.1), 2))
		cd_box.add_child(_slot_cd_bar)
		box.add_child(cd_box)
	_ignore_mouse_recursive(_item_slot)

	_powerups = get_parent().get_node_or_null("PowerupManager")
	if _powerups:
		_powerups.inventory_changed.connect(_on_item_changed)
		_powerups.notice.connect(_on_powerup_notice)
		_powerups.tip.connect(_show_tip)
		_powerups.flashed.connect(_on_flashed)
		_powerups.reveal_started.connect(_on_reveal_started)
		_powerups.trap_rescue_changed.connect(_on_trap_rescue_changed)
		if _powerups.TEST_MODE:
			_setup_test_hint()
	_build_status_chips()
	_on_item_changed(-1)
	_build_trap_bar()
	# Güçler oda kuralıyla kapalıysa envanter slotu ve güç durum çipleri hiç görünmez
	if not NetworkManager.powers_enabled():
		_item_slot.visible = false
		_chip_box.visible = false


## Test modu (debug build) tuş hatırlatıcısı — skor panelinin altında
func _setup_test_hint() -> void:
	var chip := PanelContainer.new()
	chip.position = Vector2(27, 27)   # skor paneli kaldırıldı → sol üst köşe
	chip.add_theme_stylebox_override("panel", UITheme.style(Color(UITheme.BG, 0.62), 17, Color(UITheme.ACCENT, 0.5), 1, 17, 10))
	_root.add_child(chip)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 3)
	chip.add_child(box)
	box.add_child(UITheme.label("TEST MODU", 15, UITheme.ACCENT, UITheme.font_caps))
	var lines: Array[String] = ["1 Bomba   2 Sağlık", "3 Uydu", "6 Flaş   8 Sis bombası", "9 Tuzak   0 Düşman tuzağı", "7 Kart/kapı göster   L Haritayı aydınlat", "4 Görünmezlik   - Özel silah   = Tuzak çözücü", "5 Önüne güç doğur   Q Kullan   U HUD test"]
	if not NetworkManager.powers_enabled():
		lines = ["7 Kart/kapı göster   L Haritayı aydınlat   U HUD test"]
	for line: String in lines:
		box.add_child(UITheme.label(line, 18, UITheme.TEXT_DIM))
	_ignore_mouse_recursive(chip)


func _on_item_changed(item_type: int) -> void:
	var picked := item_type >= 0 and item_type != _item_type
	_item_type = item_type
	if item_type >= 0 and _powerups != null and picked:
		# Alındığında kısa parlama
		_item_slot.modulate = Color(1.6, 1.6, 1.6)
		create_tween().tween_property(_item_slot, "modulate", Color.WHITE, 0.4)
	_refresh_slot()


## Güç bilgisi (PowerupManager.INFO) — kayıt yoksa boş sözlük
func _power_info(item_type: int) -> Dictionary:
	if _powerups == null:
		return {}
	var all: Dictionary = _powerups.INFO
	return all.get(item_type, {})


## Slot görünümü: tip + özel silah hazır + tuzakta durumuna göre (docs/ux/new-powers.md §3.2)
func _refresh_slot() -> void:
	var col := UITheme.TEXT_DIM
	var info := _power_info(_item_type) if _item_type >= 0 else {}
	for ch in _item_icon_holder.get_children():
		ch.queue_free()
	if info.is_empty():
		var dash := UITheme.label("—", 42, UITheme.TEXT_DIM, UITheme.font_bold)
		dash.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_item_icon_holder.add_child(dash)
		_item_name.text = "BOŞ"
	else:
		col = info["color"]
		var icon_id: String = ICONS.power_icon_id(_item_type)
		if not icon_id.is_empty():
			_item_icon_holder.add_child(ICONS.make(icon_id, 54.0, col))
		else:
			var gl := UITheme.label(info["glyph"], 48, col, UITheme.font_bold)
			gl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			_item_icon_holder.add_child(gl)
		_item_name.text = "HAZIR" if (_item_type == T_SPECIAL and _armed) else info["name"]
	_ignore_mouse_recursive(_item_icon_holder)
	_slot_col = col
	_item_name.add_theme_color_override("font_color", col)
	_slot_style = UITheme.style(Color(UITheme.BG, 0.62), 23, Color(col, 0.6) if not info.is_empty() else UITheme.BORDER, 1, 17, 13)
	if not info.is_empty():
		_slot_style.shadow_color = Color(col, 0.3)
		_slot_style.shadow_size = 17
	_item_slot.add_theme_stylebox_override("panel", _slot_style)
	_refresh_chips()


## Tek nefes yardımcısı (0..1, hz kez/sn) — HUD animasyonları buradan geçer; "hareketi azalt" ayarı gelince tek yerden statiğe çekilir
func _pulse(hz: float) -> float:
	return 0.5 + 0.5 * sin(Time.get_ticks_msec() / 1000.0 * TAU * hz)


func _on_powerup_notice(text: String, color: Color) -> void:
	_show_banner(text, color)
	if text == DENY_TEXT or text == tr(DENY_TEXT):
		_deny_t = 0.3
		SFX.play_ui(get_tree(), "unlock_reset", -8.0, 1.0)


## Durum çipleri — slotun sağında, aşağıdan yukarı dizilir (görünmezlik / özel silah hazır / tuzak çözücü)
func _build_status_chips() -> void:
	_chip_box = VBoxContainer.new()
	_chip_box.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_chip_box.offset_left = SIDE_COL_X + 173 + 14   # güç slotu (173 px) + boşluk
	_chip_box.offset_top = -27
	_chip_box.offset_bottom = -27
	_chip_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_chip_box.alignment = BoxContainer.ALIGNMENT_END
	_chip_box.add_theme_constant_override("separation", 8)
	_chip_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_status_group.add_child(_chip_box)
	var ci := _power_info(T_INVIS)
	var cs := _power_info(T_SPECIAL)
	var cb := _power_info(T_BREAKER)
	# Görünüm sırası (üstten alta): özel silah, tuzak çözücü, görünmezlik
	_chip_armed = _make_chip("special", cs.get("color", COL_SPECIAL), false)
	_chip_breaker = _make_chip("breaker", cb.get("color", COL_BREAKER), false)
	_chip_invis = _make_chip("invis", ci.get("color", COL_INVIS), true)
	(_chip_armed["text"] as Label).text = "SOL TIK ATEŞ · Q VAZGEÇ"
	(_chip_breaker["text"] as Label).text = "Q · TUZAĞI ÇÖZ"
	for c: Dictionary in [_chip_armed, _chip_breaker, _chip_invis]:
		_chip_box.add_child(c["panel"])


## Çip: cam panel + güç renkli kenar, IconSet vektör ikon 22 px + metin 17 px caps; with_bar → altında 5 px eriyen bar
func _make_chip(icon_id: String, color: Color, with_bar: bool) -> Dictionary:
	var panel := PanelContainer.new()
	panel.visible = false
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	panel.custom_minimum_size = Vector2(210, 42)
	var st := UITheme.style(Color(UITheme.BG, 0.62), 14, Color(color, 0.7), 1, 16, 8)
	panel.add_theme_stylebox_override("panel", st)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 5)
	panel.add_child(box)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	box.add_child(row)
	var g: Control = ICONS.make(icon_id, 22.0, color)
	g.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(g)
	var t := UITheme.label("", 17, UITheme.TEXT, UITheme.font_caps)
	t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(t)
	var d := {"panel": panel, "glyph": g, "text": t, "style": st, "color": color, "bar": null, "fill": null}
	if with_bar:
		var bar := ProgressBar.new()
		bar.show_percentage = false
		bar.max_value = 1.0
		bar.value = 1.0
		bar.custom_minimum_size = Vector2(0, 6)
		var fill := UITheme.style(color, 3)
		bar.add_theme_stylebox_override("fill", fill)
		bar.add_theme_stylebox_override("background", UITheme.style(Color(1, 1, 1, 0.1), 3))
		box.add_child(bar)
		d["bar"] = bar
		d["fill"] = fill
	_ignore_mouse_recursive(panel)
	return d


## Slot tipi / özel silah / tuzak durumuna göre özel silah + tuzak çözücü çiplerini aç-kapa (görünmezlik çipi sinyalle yönetilir)
func _refresh_chips() -> void:
	if _chip_armed.is_empty():
		return
	var dead: bool = _local_player != null and is_instance_valid(_local_player) and _local_player.is_dead
	(_chip_armed["panel"] as Control).visible = _armed and not dead
	(_chip_breaker["panel"] as Control).visible = _item_type == T_BREAKER and _local_trapped and not dead


func _update_power_status(delta: float) -> void:
	if _chip_invis.is_empty():
		return
	var valid: bool = _local_player != null and is_instance_valid(_local_player)
	var dead: bool = valid and _local_player.is_dead
	var trapped: bool = valid and bool(_local_player.is_trapped)
	if trapped:
		_trapped_seen_ms = Time.get_ticks_msec()
	if trapped != _local_trapped:
		_local_trapped = trapped
		_refresh_chips()
	if dead:
		if _power_wheel != null and _power_wheel.visible:
			_power_wheel.close()
		# Ölüm her şeyi ANINDA bitirir — çip/hazır durumu kalıntısı kalmasın
		if _armed:
			_armed = false
			_refresh_slot()
		if _invis_active or (_chip_invis["panel"] as Control).visible:
			_invis_active = false
			_hide_invis_chip()
		_refresh_chips()

	if _slot_cd_lbl != null and _powerups != null:
		var rem: float = float(_powerups.pick_cd_remaining)
		var tot: float = maxf(float(_powerups.pick_cd_total), 0.1)
		if rem > 0.01:
			_slot_cd_lbl.text = "%.1fs" % rem
			_slot_cd_lbl.add_theme_color_override("font_color", UITheme.ACCENT)
			_slot_cd_fill.bg_color = UITheme.ACCENT
			_slot_cd_bar.value = clampf(1.0 - (rem / tot), 0.0, 1.0)
		else:
			_slot_cd_lbl.text = tr("HAZIR")
			_slot_cd_lbl.add_theme_color_override("font_color", UITheme.SIGNAL)
			_slot_cd_fill.bg_color = UITheme.SIGNAL
			_slot_cd_bar.value = 1.0

	if _deny_t > 0.0:
		_deny_t = maxf(_deny_t - delta, 0.0)

	# Slot kenarı: ret flaşı > nefes (hazır / tuzakta çözücü) > sabit
	if _slot_style != null and _item_type >= 0:
		var breathe: bool = (_item_type == T_SPECIAL and _armed) or (_item_type == T_BREAKER and _local_trapped)
		if _deny_t > 0.0:
			_slot_style.border_color = Color(UITheme.DANGER, 0.95)
		elif breathe:
			_slot_style.border_color = Color(_slot_col, lerpf(0.6, 1.0, _pulse(1.2)))
		else:
			_slot_style.border_color = Color(_slot_col, 0.6)

	# Çipler nefes alır (kenar alfa; hızlı yanıp sönme yok)
	if (_chip_armed["panel"] as Control).visible:
		(_chip_armed["style"] as StyleBoxFlat).border_color = Color(_chip_armed["color"], lerpf(0.55, 1.0, _pulse(1.2)))
	if (_chip_breaker["panel"] as Control).visible:
		(_chip_breaker["style"] as StyleBoxFlat).border_color = Color(_chip_breaker["color"], lerpf(0.55, 1.0, _pulse(1.2)))

	# Görünmezlik geri sayımı
	if _invis_active:
		_invis_left = maxf(_invis_left - delta, 0.0)
		(_chip_invis["text"] as Label).text = tr("GÖRÜNMEZ · %.1f sn") % _invis_left
		(_chip_invis["bar"] as ProgressBar).value = _invis_left / maxf(_invis_total, 0.1)
		var st: StyleBoxFlat = _chip_invis["style"]
		if _invis_left <= 1.5:
			st.border_color = Color(_chip_invis["color"], lerpf(0.4, 1.0, _pulse(2.0)))
		else:
			st.border_color = Color(_chip_invis["color"], 0.7)


func _hide_invis_chip() -> void:
	if _invis_tween and _invis_tween.is_valid():
		_invis_tween.kill()
	(_chip_invis["panel"] as Control).visible = false


## Yerel oyuncu görünmezlik durumu (Player.invisibility_changed): açılış = geri sayım çipi; kapanış = bozuldu / süre doldu
func _on_invis_changed(active: bool, duration: float) -> void:
	if _chip_invis.is_empty():
		return
	var dead: bool = _local_player != null and is_instance_valid(_local_player) and _local_player.is_dead
	var col: Color = _chip_invis["color"]
	var panel := _chip_invis["panel"] as Control
	var lbl := _chip_invis["text"] as Label
	var glyph := _chip_invis["glyph"] as Control
	var bar := _chip_invis["bar"] as ProgressBar
	if _invis_tween and _invis_tween.is_valid():
		_invis_tween.kill()
	if active:
		_invis_active = true
		_invis_total = maxf(duration, 0.1)
		_invis_left = _invis_total
		glyph.set("color", col)
		lbl.add_theme_color_override("font_color", UITheme.TEXT)
		bar.visible = true
		bar.value = 1.0
		(_chip_invis["style"] as StyleBoxFlat).border_color = Color(col, 0.7)
		lbl.text = tr("GÖRÜNMEZ · %.1f sn") % _invis_left
		panel.visible = true
		_show_banner("GÖRÜNMEZSİN", col)
		_show_tip("Ateş edersen görünür olursun")
		return
	var was_active := _invis_active
	_invis_active = false
	if not was_active or dead:
		panel.visible = false
		return
	var broken := _invis_left > 0.3
	var end_col: Color = UITheme.DANGER if broken else UITheme.TEXT_DIM
	lbl.text = "GÖRÜNÜRLÜK BOZULDU" if broken else "GÖRÜNMEZLİK BİTTİ"
	lbl.add_theme_color_override("font_color", end_col)
	glyph.set("color", end_col)
	(_chip_invis["style"] as StyleBoxFlat).border_color = Color(end_col, 0.8)
	bar.visible = false
	panel.visible = true
	_invis_tween = create_tween()
	_invis_tween.tween_interval(1.2 if broken else 1.0)
	_invis_tween.tween_callback(func() -> void: panel.visible = false)


## Yerel oyuncu özel silahı hazırladı / bıraktı / attı (Player.special_armed_changed)
func _on_special_armed_changed(armed: bool) -> void:
	var was := _armed
	_armed = armed
	_refresh_slot()
	if armed == was:
		return
	var col: Color = _power_info(T_SPECIAL).get("color", COL_SPECIAL)
	if armed:
		_show_banner("ÖZEL SİLAH HAZIR", col)
		_show_tip("Tek atış, duvarlardan geçer")
		return
	# Atıştan sonra da false gelir (slot RTT kadar SPECIAL kalır) → atış (sol tık basılı) vazgeçme sayılmaz
	var dead: bool = _local_player != null and is_instance_valid(_local_player) and _local_player.is_dead
	if not dead and _item_type == T_SPECIAL and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_show_banner("Vazgeçtin  ·  silah slotta", Color(col, 0.7))


## Yeni yerel oyuncu node'u: önceki maçtan kalan durum çipi/hazır bayrağı sıfırlanır, sinyaller bağlanır
func _reset_power_status(player: Node) -> void:
	_armed = false
	_local_trapped = false
	_invis_active = false
	if not _chip_invis.is_empty():
		_hide_invis_chip()
		(_chip_armed["panel"] as Control).visible = false
		(_chip_breaker["panel"] as Control).visible = false
	if player.has_signal("invisibility_changed") and not player.is_connected("invisibility_changed", _on_invis_changed):
		player.connect("invisibility_changed", _on_invis_changed)
	if player.has_signal("special_armed_changed") and not player.is_connected("special_armed_changed", _on_special_armed_changed):
		player.connect("special_armed_changed", _on_special_armed_changed)
	_armed = bool(player.get("special_armed")) if player.has_signal("special_armed_changed") else false
	if _item_slot != null:
		_refresh_slot()


func _setup_chat() -> void:
	# Sol-alt HUD kümesinin üstünde; kapalıyken sadece son mesajlar görünür ve solar (Enter / T ile açılır)
	_chat = ChatBox.new()
	_chat.mode = ChatBox.Mode.GAME
	_chat.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_chat.offset_left = 27
	_chat.offset_right = 693
	_chat.offset_top = -555
	_chat.offset_bottom = -205  # sol-alt HUD paneli (184 px) üstü
	_chat.grow_vertical = Control.GROW_DIRECTION_BEGIN  # içerik büyürse yukarı uzasın, HUD'a binmesin
	_chat.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_chat)


func _setup_minimap() -> void:
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	# Minimap harita oranına göre kendi boyutunu belirler → sağ alt köşeden sola/yukarı büyüsün
	box.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	box.offset_left = -27
	box.offset_top = -27
	box.offset_right = -27
	box.offset_bottom = -27
	box.add_theme_constant_override("separation", 7)
	_root.add_child(box)
	var minimap := Control.new()
	minimap.set_script(load("res://scenes/ui/Minimap.gd"))
	box.add_child(minimap)
	_ignore_mouse_recursive(box)


func _setup_death_overlay() -> void:
	_kill_notice = preload("res://scenes/ui/KillNotice.gd").new()
	_root.add_child(_kill_notice)
	_death_overlay = preload("res://scenes/ui/DeathRecap.gd").new()
	_root.add_child(_death_overlay)
	# Silah resimlerini şimdiden çiz (ölüm/öldürme anında takılma olmasın; önbellekli, ikinci maçta anında)
	preload("res://scenes/ui/WeaponRender.gd").prewarm(get_tree())


## Öldürme yöntemi → DeathRecap/KillNotice anahtarı. Bomba ve tuzak aynı hasar türünü (1) kullanır:
## kurban o an tuzaktaysa tuzak sayılır (sadece yerel kurbanda bilinir).
func _method_key(method: int, victim_trapped: bool) -> String:
	if method == GameManager.KILL_BACKSTAB:
		return "backstab"
	if method == GameManager.KILL_KNIFE:
		return "knife"
	if method == _kill_special:
		return "special"
	if method == PLAYER_SCRIPT.DAMAGE_EXPLOSION:
		return "trap" if victim_trapped else "bomb"
	return "bullet"


## Ölüm bandı verisi (yerel oyuncu öldü)
func _present_death(killer_peer_id: int, method: int, kd: Dictionary) -> void:
	if _kill_notice and _kill_notice.has_method("clear_cards"):
		_kill_notice.clear_cards(true)
	var local_id := NetworkManager.get_local_id()
	var info := {
		"self_kill": killer_peer_id == local_id,
		"killer_name": kd.get("name", "???"),
		"killer_team": kd.get("team_id", -1),
		"killer_char": kd.get("character", ""),
		"method_key": _method_key(method, _local_trapped or Time.get_ticks_msec() - _trapped_seen_ms < 1000 or killer_peer_id == local_id),
		"special_color": _power_info(T_SPECIAL).get("color", COL_SPECIAL),
	}
	if info["self_kill"]:
		info["killer_team"] = _get_local_team()
	var st: Dictionary = GameManager.player_stats.get(killer_peer_id, {})
	info["kills"] = st.get("kills", 0)
	info["deaths"] = st.get("deaths", 0)
	var killer_node: Node = GameManager.active_players.get(killer_peer_id)
	info["killer_hp"] = ceili(killer_node.health) if is_instance_valid(killer_node) and not killer_node.is_dead else -1
	var d: Array = _duel.get(killer_peer_id, [0, 0])
	info["duel_me"] = d[0]
	info["duel_them"] = d[1]
	_death_overlay.present(info)


## Öldürme bildirimi (yerel oyuncu öldürdü) — kullanıcı: sadece kafatası + kurban adı (başlık/XP/silah yok)
func _present_kill(_victim_peer_id: int, _method: int, vname: String, _vcol: Color) -> void:
	_kill_notice.show_kill(vname)


func _setup_scoreboard() -> void:
	# Panel ekranın ORTA kutusuna sabit: soldan/sağdan %22, yukarıdan/aşağıdan %30 boşluk
	# (oyuncu sayısından bağımsız — sığmazsa içeride kaydırma güvenliği var).
	# Skor tablosunda KALIN yazı yok (kullanıcı) → embolden'sız, sadece harf aralıklı varyasyonlar.
	_sb_title_font = FontVariation.new()
	_sb_title_font.base_font = UITheme.font_regular
	_sb_title_font.spacing_glyph = 8
	_sb_caps_font = FontVariation.new()
	_sb_caps_font.base_font = UITheme.font_regular
	_sb_caps_font.spacing_glyph = 3
	var holder := Control.new()
	holder.set_anchors_preset(Control.PRESET_FULL_RECT)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(holder)

	_scoreboard_panel = PanelContainer.new()
	_scoreboard_panel.anchor_left = 0.22
	_scoreboard_panel.anchor_right = 0.78
	_scoreboard_panel.anchor_top = 0.3
	_scoreboard_panel.anchor_bottom = 0.7
	_scoreboard_panel.offset_left = 0.0
	_scoreboard_panel.offset_right = 0.0
	_scoreboard_panel.offset_top = 0.0
	_scoreboard_panel.offset_bottom = 0.0
	_scoreboard_panel.clip_contents = true
	var st := UITheme.style(Color(UITheme.SURFACE, 0.78), 10, UITheme.BORDER, 1, 18, 12)
	st.shadow_color = Color(0, 0, 0, 0.5)
	st.shadow_size = 30
	_scoreboard_panel.add_theme_stylebox_override("panel", st)
	_scoreboard_panel.visible = false
	holder.add_child(_scoreboard_panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	_scoreboard_panel.add_child(box)
	var title := UITheme.label("SKOR TABLOSU", 26, UITheme.TEXT, _sb_title_font)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	_sb_title = title
	# Başlığın altında kısa çizgi: yazıdan biraz taşar, paneli boydan boya kaplamaz; altında boşluk
	box.add_child(_vspace(2))
	var line_wrap := CenterContainer.new()
	box.add_child(line_wrap)
	_sb_underline = ColorRect.new()
	_sb_underline.color = Color(1, 1, 1, 0.55)
	_sb_underline.custom_minimum_size = Vector2(title.get_minimum_size().x + 48.0, 1)
	line_wrap.add_child(_sb_underline)
	box.add_child(_vspace(10))

	# Takımlar yan yana tek satırda (1×4, lobi sırası); sığmazsa dikey kaydırma
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	box.add_child(scroll)

	_scoreboard_content = GridContainer.new()
	_scoreboard_content.columns = 4
	_scoreboard_content.add_theme_constant_override("h_separation", 14)
	_scoreboard_content.add_theme_constant_override("v_separation", 10)
	_scoreboard_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_scoreboard_content)
	_ignore_mouse_recursive(holder)
	scroll.mouse_filter = Control.MOUSE_FILTER_PASS


func _setup_pause_menu() -> void:
	_pause_panel = ColorRect.new()
	(_pause_panel as ColorRect).color = Color(0, 0, 0, 0.6)
	_pause_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_pause_panel.visible = false
	_root.add_child(_pause_panel)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause_panel.add_child(center)
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(533, 0)
	var st := UITheme.style(UITheme.SURFACE_2, 23, Color(UITheme.ACCENT, 0.25), 1, 43, 40)
	st.shadow_color = Color(0, 0, 0, 0.5)
	st.shadow_size = 50
	card.add_theme_stylebox_override("panel", st)
	UITheme.add_brackets(card, UITheme.FRAME, 27)
	center.add_child(card)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 17)
	card.add_child(box)
	box.add_child(UITheme.label("DURAKLATILDI", 18, UITheme.ACCENT, UITheme.font_caps))
	box.add_child(UITheme.label("MENÜ", 43, UITheme.TEXT, UITheme.font_title))
	var hint := UITheme.label("Oyun arka planda devam ediyor.", 20, UITheme.TEXT_DIM)
	box.add_child(hint)
	box.add_child(_vspace(10))

	var resume := _menu_button("DEVAM ET", "PrimaryButton")
	resume.pressed.connect(_toggle_pause_menu)
	box.add_child(resume)
	# Ayarlar (grafik/kontrol/ses) — pencere menünün üstünde açılır, kapanınca menüye döner
	var settings_btn := _menu_button("AYARLAR", "")
	settings_btn.pressed.connect(func() -> void: _settings_window.open())
	box.add_child(settings_btn)
	var leave := _menu_button("ANA MENÜYE DÖN", "")
	leave.pressed.connect(_on_leave_pressed)
	box.add_child(leave)
	var quit := _menu_button("OYUNDAN ÇIK", "GhostButton")
	quit.add_theme_color_override("font_color", UITheme.DANGER)
	quit.add_theme_color_override("font_hover_color", UITheme.DANGER.lightened(0.2))
	quit.pressed.connect(func() -> void:
		NetworkManager.disconnect_all()
		get_tree().quit())
	box.add_child(quit)


func _setup_end_overlay() -> void:
	_end_overlay = MATCH_END.new()
	_root.add_child(_end_overlay)


# ─────────────────────────────────────────────
#  Yardımcılar
# ─────────────────────────────────────────────

func _menu_button(text: String, variation: String) -> Button:
	var b := Button.new()
	b.text = text
	b.theme_type_variation = variation
	b.custom_minimum_size = Vector2(0, 73)
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	return b


func _vspace(h: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	return c


## translate_first false: ilk sütun oyuncu adı — otomatik çeviri kapalı (adı bir anahtara denk gelmesin)
func _score_columns_row(a: String, b: String, c: String, d: String, color: Color, font: Font, font_size: int, translate_first := true) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var widths := [0.0, 70.0, 26.0, 26.0]
	var texts := [a, b, c, d]
	for i in range(4):
		var lbl := UITheme.label(texts[i], font_size, color, font)
		if i == 0:
			lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			if not translate_first:
				lbl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		else:
			lbl.custom_minimum_size = Vector2(widths[i], 0)
			lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER if i > 1 else HORIZONTAL_ALIGNMENT_LEFT
		row.add_child(lbl)
	return row


func _get_local_team() -> int:
	return NetworkManager.players.get(NetworkManager.get_local_id(), {}).get("team_id", -1)


func _ignore_mouse_recursive(node: Node) -> void:
	if node is Control:
		(node as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child in node.get_children():
		_ignore_mouse_recursive(child)


# ─────────────────────────────────────────────
#  Oyuncu kartı
# ─────────────────────────────────────────────

func _on_local_player_spawned(player: Node) -> void:
	_local_player = player
	_reset_power_status(player)
	player.health_changed.connect(_on_health_changed)
	player.ammo_changed.connect(_on_ammo_changed)
	player.healed.connect(_on_healed)
	# İsabet onayı (host sadece atana yollar, hasar gerçekten işlendikten sonra) → nişangah X + ses
	if player.has_signal("hit_confirmed") and not player.is_connected("hit_confirmed", _on_hit_confirmed):
		player.connect("hit_confirmed", _on_hit_confirmed)
	_max_health = maxf(player.max_health, 1.0)
	_last_health = player.health
	_on_health_changed(player.health)

	var team_id: int = player.team_id
	_char_lbl.text = UITheme.upper_tr(String(player.character_type))
	_char_lbl.add_theme_color_override("font_color", TeamManager.get_color(team_id))
	_team_chip_lbl.text = tr("DEATHMATCH · HERKES TEK") if GameManager.is_deathmatch() else (tr("%s TAKIM") % UITheme.team_tag(team_id))
	_update_objective()

	# Bıçak modu: mermi dizisi gizli, yerine beyaz bıçak silueti
	var knife_mode := NetworkManager.get_weapon_mode() == "knife"
	_ammo_strip.visible = not knife_mode
	_knife_icon.visible = knife_mode
	# Başlangıç ammo göstergesini karakter silahına göre ayarla
	if player.current_weapon:
		_on_ammo_changed(player.current_weapon.current_ammo, player.current_weapon.max_ammo, false)


const HIT_SOUND_MIN_GAP_MS := 60   # tam otomatikte isabet sesi yağmuru olmasın
var _last_hit_sound_ms := -100000


func _on_hit_confirmed(killed: bool) -> void:
	if _crosshair != null and is_instance_valid(_crosshair):
		_crosshair.call(&"show_hit", killed)
	var now := Time.get_ticks_msec()
	if killed:
		SFX.play_ui(get_tree(), "kill_confirm", 0.0, randf_range(0.97, 1.03), SFX.BUS_SFX)
		_last_hit_sound_ms = now
	elif now - _last_hit_sound_ms >= HIT_SOUND_MIN_GAP_MS:
		SFX.play_ui(get_tree(), "hit_marker", -6.0, randf_range(0.97, 1.03), SFX.BUS_SFX)
		_last_hit_sound_ms = now


func _on_health_changed(new_health: float) -> void:
	if _last_health >= 0.0 and new_health < _last_health:
		# Hasar büyüdükçe kırmızı güçlenir (mermi ~0.5, yakın bomba 1.0)
		_hit_flash = maxf(_hit_flash, clampf(0.4 + (_last_health - new_health) / 50.0, 0.4, 1.0))
	_last_health = new_health
	if _heart_gauge != null:
		_heart_gauge.call(&"set_health", new_health, _max_health)


func _on_healed(_amount: float) -> void:
	var now_ms := Time.get_ticks_msec()
	var is_hot_tick := (now_ms - _last_heal_ms) < 1300
	_last_heal_ms = now_ms

	_heal_pulse_t = 0.0
	_heal_pulse_peak = HEAL_GLOW_INTENSITY * (0.55 if is_hot_tick else 1.0)
	_hit_flash = 0.0  # kırmızı flaş yeşili bastırmasın

	if _heart_gauge != null:
		_heart_gauge.call(&"flash_heal")
	_flash_player_card_heal()
	if not is_hot_tick:
		_spawn_slot_heal_ring()
		_spawn_heal_crosses()


## Sol-alt oyuncu kartı kenar parıltısı + yumuşak yeşil parıltı taraması
func _flash_player_card_heal() -> void:
	if _player_card == null or _player_card_style == null:
		return
	if _card_heal_tween != null and _card_heal_tween.is_valid():
		_card_heal_tween.kill()
	_player_card_style.border_color = Color(0.20, 0.83, 0.60, 0.60 * HEAL_GLOW_INTENSITY)
	_card_heal_tween = create_tween()
	_card_heal_tween.tween_property(_player_card_style, "border_color", UITheme.BORDER, 0.65).set_ease(Tween.EASE_OUT)

	# Kart üzerinde soldan sağa geçen ince beyaz-yeşil parıltı şeridi (_root üstünde, PanelContainer düzenini bozmadan)
	var clip := Control.new()
	clip.size = _player_card.size
	clip.global_position = _player_card.global_position
	clip.clip_contents = true
	clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(clip)

	var grad := Gradient.new()
	grad.set_color(0, Color(0.35, 1.0, 0.65, 0.0))
	grad.set_color(1, Color(0.35, 1.0, 0.65, 0.0))
	grad.add_point(0.5, Color(0.75, 1.0, 0.88, 0.34 * HEAL_GLOW_INTENSITY))
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.width = 128
	tex.height = 4
	var sweep := TextureRect.new()
	sweep.texture = tex
	sweep.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	sweep.stretch_mode = TextureRect.STRETCH_SCALE
	sweep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var w := _player_card.size.x
	var h := _player_card.size.y
	sweep.size = Vector2(w * 0.45, h)
	sweep.position = Vector2(-w * 0.45, 0.0)
	clip.add_child(sweep)
	var tw := sweep.create_tween()
	tw.tween_property(sweep, "position:x", w, 0.68).set_ease(Tween.EASE_OUT)
	tw.tween_callback(clip.queue_free)


## Q güç slotundan dışa yayılan yeşil halka dalgası
func _spawn_slot_heal_ring() -> void:
	if _item_slot == null or not _item_slot.visible:
		return
	var ring := Panel.new()
	ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ring.size = _item_slot.size
	ring.global_position = _item_slot.global_position
	ring.pivot_offset = ring.size * 0.5
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0, 0, 0, 0)
	st.border_color = Color(0.20, 0.83, 0.60, 0.85 * HEAL_GLOW_INTENSITY)
	st.set_border_width_all(2)
	st.set_corner_radius_all(23)
	ring.add_theme_stylebox_override("panel", st)
	_root.add_child(ring)

	ring.scale = Vector2(0.90, 0.90)
	var tw := ring.create_tween().set_parallel(true)
	tw.tween_property(ring, "scale", Vector2(1.52, 1.52), 0.70).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.tween_property(ring, "modulate:a", 0.0, 0.70).set_ease(Tween.EASE_OUT)
	tw.chain().tween_callback(ring.queue_free)

	# Slot üzerinde hafif dokunsal parlama
	_item_slot.modulate = Color(1.0, 1.25, 1.12)
	create_tween().tween_property(_item_slot, "modulate", Color.WHITE, 0.30)


## Yan kenarlarda aşağıdan yükselip sönen hafif yeşil + kıvılcımları (ortayı kapatmadan)
const HEAL_CROSS_COUNT := 6
const HEAL_COLOR := Color(0.43, 0.96, 0.68)

func _spawn_heal_crosses() -> void:
	var rect := _root.get_rect()
	for i in HEAL_CROSS_COUNT:
		var l := UITheme.label("+", randi_range(20, 30), HEAL_COLOR, UITheme.font_bold)
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		l.add_theme_color_override("font_outline_color", Color(0.0, 0.25, 0.12, 0.55))
		l.add_theme_constant_override("outline_size", 4)
		# Sadece sol/sağ kenar şeritleri (%2..%13 ve %87..%98)
		var side := (i % 2) == 0
		var x := randf_range(0.02, 0.13) if side else randf_range(0.87, 0.98)
		l.position = Vector2(rect.size.x * x, rect.size.y * randf_range(0.32, 0.86))
		l.modulate.a = 0.0
		_root.add_child(l)
		var rise := randf_range(75.0, 135.0)
		var dur := randf_range(0.95, 1.35)
		var delay := randf_range(0.0, 0.32)
		var tw := l.create_tween().set_parallel(true)
		tw.tween_property(l, "position:y", l.position.y - rise, dur).set_delay(delay).set_ease(Tween.EASE_OUT)
		tw.tween_property(l, "modulate:a", 0.78 * HEAL_GLOW_INTENSITY, 0.18).set_delay(delay)
		tw.tween_property(l, "modulate:a", 0.0, dur * 0.65).set_delay(delay + dur * 0.35)
		tw.chain().tween_callback(l.queue_free)


func _on_ammo_changed(current: int, total: int, reloading: bool) -> void:
	if _ammo_strip == null:
		return
	var reload_time := 1.5
	if _local_player and is_instance_valid(_local_player) and _local_player.current_weapon:
		reload_time = _local_player.current_weapon.reload_time
	_ammo_strip.call(&"set_ammo", current, total, reloading, reload_time)


# ─────────────────────────────────────────────
#  Skor + skor tablosu
# ─────────────────────────────────────────────

func _refresh_scoreboard() -> void:
	for child in _scoreboard_content.get_children():
		child.queue_free()

	var local_id := NetworkManager.get_local_id()
	var local_team := _get_local_team()
	# Dil değişmiş olabilir → çizgi başlık genişliğini izlesin
	_sb_underline.custom_minimum_size.x = _sb_title.get_minimum_size().x + 48.0

	if GameManager.is_deathmatch():
		_scoreboard_content.columns = 1
		_build_deathmatch_scoreboard(local_id)
		_ignore_mouse_recursive(_scoreboard_content)
		return
	_scoreboard_content.columns = 4

	# Oyuncuları takımlara göre grupla
	var teams: Dictionary = {}  # team_id -> Array[int]
	for pid in NetworkManager.players:
		var tid: int = NetworkManager.players[pid].get("team_id", -1)
		if tid < 0:
			continue
		if not teams.has(tid):
			teams[tid] = []
		teams[tid].append(int(pid))

	# Takımlar SABİT lobi sırasında (Mavi, Kırmızı, Yeşil, Sarı) — skora göre yer değiştirmez (kullanıcı)
	var team_ids: Array = teams.keys()
	team_ids.sort()

	for tid: int in team_ids:
		var team_color: Color = TeamManager.get_color(tid)
		var team_peers: Array = teams[tid]
		var group := VBoxContainer.new()
		group.add_theme_constant_override("separation", 2)
		group.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		group.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		_scoreboard_content.add_child(group)

		# Takım başlığı (sütun etiketleri K / Ö de burada — ayrı başlık satırı yok)
		var header := PanelContainer.new()
		var hs := UITheme.style(Color(team_color, 0.14), 6, Color.TRANSPARENT, 0, 10, 3)
		hs.border_width_left = 4
		hs.border_color = team_color
		header.add_theme_stylebox_override("panel", hs)
		group.add_child(header)
		var hrow := HBoxContainer.new()
		hrow.add_theme_constant_override("separation", 6)
		header.add_child(hrow)
		var tname := UITheme.label(UITheme.team_tag(tid), 15, team_color, _sb_caps_font)
		tname.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tname.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		hrow.add_child(tname)
		var tkills := UITheme.label(tr("%d KILL") % TeamManager.scores.get(tid, 0), 14, UITheme.TEXT, _sb_caps_font)
		tkills.custom_minimum_size = Vector2(70, 0)
		hrow.add_child(tkills)
		for col_text: String in ["K", "Ö"]:
			var cl := UITheme.label(col_text, 15, UITheme.TEXT_DIM, _sb_caps_font)
			cl.custom_minimum_size = Vector2(26, 0)
			cl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			hrow.add_child(cl)

		# Oyuncuları kill'e göre sırala
		team_peers.sort_custom(func(a: int, b: int) -> bool:
			var ka: int = GameManager.player_stats.get(a, {"kills": 0})["kills"]
			var kb: int = GameManager.player_stats.get(b, {"kills": 0})["kills"]
			return ka > kb
		)

		for pid: int in team_peers:
			var data: Dictionary = NetworkManager.players[pid]
			var stats: Dictionary = GameManager.player_stats.get(pid, {"kills": 0, "deaths": 0})
			var is_me: bool = pid == local_id
			var player_name: String = data.get("name", "???")
			# Kart taşıyıcısı sadece kendi takımında gösterilir (adın önünde küçük kart dikdörtgeni)
			var show_card: bool = GameManager.is_card_carrier(pid) and tid == local_team
			if is_me:
				player_name = tr("%s  (Sen)") % player_name
			var row_panel := PanelContainer.new()
			row_panel.add_theme_stylebox_override("panel",
				UITheme.style(Color(1, 1, 1, 0.05) if is_me else Color.TRANSPARENT, 4, Color.TRANSPARENT, 0, 10, 1))
			# Rakip takımların karakter seçimi gizli (kullanıcı) — sadece kendi takımın görünür
			var char_text: String = String(data.get("character", "—")) if tid == local_team else "—"
			var score_row := _score_columns_row(player_name, char_text,
				str(stats.get("kills", 0)), str(stats.get("deaths", 0)),
				UITheme.TEXT if is_me else Color(UITheme.TEXT, 0.8), UITheme.font_regular, 15, false)
			if NetworkManager.is_bot(pid):
				# Bot satırı: adın yanında küçük soluk "BOT" etiketi
				var bot_tag := UITheme.label("BOT", 14, UITheme.TEXT_DIM, _sb_caps_font)
				bot_tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
				score_row.add_child(bot_tag)
				score_row.move_child(bot_tag, 1)
			if show_card:
				var card_icon := Panel.new()
				card_icon.custom_minimum_size = Vector2(9, 13)
				card_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
				card_icon.add_theme_stylebox_override("panel", StyleBoxFlat.new())
				_set_card_icon(card_icon, true)
				score_row.add_child(card_icon)
				score_row.move_child(card_icon, 0)
			row_panel.add_child(score_row)
			group.add_child(row_panel)
	_ignore_mouse_recursive(_scoreboard_content)


## Deathmatch bireysel TAB skor tablosu: yukarıdan aşağıya tek liste, lobi takım rengi + karakter + K/Ö + MVP
func _build_deathmatch_scoreboard(local_id: int) -> void:
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 3)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scoreboard_content.add_child(list)

	# Sütun başlıkları
	var hdr := PanelContainer.new()
	var hs := UITheme.style(Color(UITheme.ACCENT, 0.12), 6, Color.TRANSPARENT, 0, 14, 5)
	hs.border_width_left = 4
	hs.border_color = UITheme.ACCENT
	hdr.add_theme_stylebox_override("panel", hs)
	list.add_child(hdr)
	var hrow := HBoxContainer.new()
	hrow.add_theme_constant_override("separation", 10)
	hdr.add_child(hrow)
	var h_rank := UITheme.label("#", 14, UITheme.TEXT_DIM, _sb_caps_font)
	h_rank.custom_minimum_size = Vector2(36, 0)
	h_rank.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hrow.add_child(h_rank)
	var h_player := UITheme.label("OYUNCU", 14, UITheme.TEXT_DIM, _sb_caps_font)
	h_player.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hrow.add_child(h_player)
	var h_char := UITheme.label("KARAKTER", 14, UITheme.TEXT_DIM, _sb_caps_font)
	h_char.custom_minimum_size = Vector2(130, 0)
	hrow.add_child(h_char)
	for col_t: String in ["K", "Ö"]:
		var cl := UITheme.label(col_t, 14, UITheme.TEXT_DIM, _sb_caps_font)
		cl.custom_minimum_size = Vector2(40, 0)
		cl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		hrow.add_child(cl)
	var h_mvp := UITheme.label("DURUM", 14, UITheme.TEXT_DIM, _sb_caps_font)
	h_mvp.custom_minimum_size = Vector2(82, 0)
	h_mvp.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hrow.add_child(h_mvp)

	var rows := GameManager.get_deathmatch_ranking()
	var dm_cards := GameManager.is_deathmatch_cards()
	var mvps := [] if dm_cards else GameManager.get_deathmatch_mvps()
	var mvp_map: Dictionary = {}
	for m: Dictionary in mvps:
		mvp_map[int(m["peer_id"])] = int(m["rank"])

	var glyphs: Array = UITheme.TEAM_GLYPHS
	for r: Dictionary in rows:
		var pid: int = int(r["peer_id"])
		var tid: int = int(r["team_id"])
		var rk: int = int(r["rank"])
		var is_me: bool = pid == local_id
		var tcol: Color = TeamManager.get_color(tid)
		var glyph: String = glyphs[tid] if tid >= 0 and tid < glyphs.size() else "○"

		var row_panel := PanelContainer.new()
		var rs := UITheme.style(Color(UITheme.ACCENT, 0.12) if is_me else Color(1, 1, 1, 0.025), 5, Color.TRANSPARENT, 0, 14, 4)
		if is_me:
			rs.border_width_left = 3
			rs.border_color = UITheme.ACCENT
		row_panel.add_theme_stylebox_override("panel", rs)
		list.add_child(row_panel)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		row_panel.add_child(row)

		var rk_lbl := UITheme.label("#%d" % rk, 16, UITheme.ACCENT if mvp_map.has(pid) else UITheme.TEXT_DIM, UITheme.font_mono)
		rk_lbl.custom_minimum_size = Vector2(36, 0)
		rk_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		row.add_child(rk_lbl)

		var pname: String = String(r["name"])
		if is_me:
			pname = tr("%s  (Sen)") % pname
		var name_lbl := UITheme.label("%s  %s" % [glyph, pname], 16, tcol, UITheme.font_bold if is_me else UITheme.font_regular)
		name_lbl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		row.add_child(name_lbl)

		if NetworkManager.is_bot(pid):
			var bot_tag := UITheme.label("BOT", 14, UITheme.TEXT_DIM, _sb_caps_font)
			bot_tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			row.add_child(bot_tag)

		var char_name: String = String(r["character"])
		var char_lbl := UITheme.label(char_name if not char_name.is_empty() else "—", 15, Color(UITheme.TEXT, 0.8), UITheme.font_regular)
		char_lbl.custom_minimum_size = Vector2(130, 0)
		row.add_child(char_lbl)

		var k_lbl := UITheme.label(str(int(r["kills"])), 16, UITheme.TEXT, UITheme.font_mono)
		k_lbl.custom_minimum_size = Vector2(40, 0)
		k_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		row.add_child(k_lbl)

		var d_lbl := UITheme.label(str(int(r["deaths"])), 16, UITheme.TEXT_DIM, UITheme.font_mono)
		d_lbl.custom_minimum_size = Vector2(40, 0)
		d_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		row.add_child(d_lbl)

		var mvp_text := "—"
		var mvp_col := Color(UITheme.TEXT_DIM, 0.45)
		if dm_cards:
			if is_me and GameManager.is_card_carrier(pid):
				mvp_text = tr("KART")
				mvp_col = UITheme.SUCCESS
		elif mvp_map.has(pid):
			mvp_text = tr("%d. MVP") % int(mvp_map[pid])
			mvp_col = UITheme.ACCENT
		var mvp_lbl := UITheme.label(mvp_text, 15, mvp_col, _sb_caps_font)
		mvp_lbl.custom_minimum_size = Vector2(82, 0)
		mvp_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(mvp_lbl)


# ─────────────────────────────────────────────
#  Kart / hedef + uyarı bandı
# ─────────────────────────────────────────────

## Isınma (diğer oyuncuların yüklemesi bekleniyor): GameManager._load_status_rpc → n/N + kalan süre
var _warmup_text := ""
## Herkes hazır → maç başlangıcına geri sayım (ekran ortasında büyük sayı, saniye değişince "vurur")
var _countdown_box: Control
var _countdown_num: Label
var _countdown_shown := -1


func _setup_countdown() -> void:
	_countdown_box = VBoxContainer.new()
	_countdown_box.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_countdown_box.offset_top = -283
	_countdown_box.offset_bottom = -283
	_countdown_box.offset_left = -333
	_countdown_box.offset_right = 333
	_countdown_box.add_theme_constant_override("separation", 0)
	_countdown_box.visible = false
	_root.add_child(_countdown_box)
	var cap := UITheme.label("MAÇ BAŞLIYOR", 22, UITheme.TEXT_DIM, UITheme.font_caps)
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_countdown_box.add_child(cap)
	_countdown_num = UITheme.label("", 107, UITheme.TEXT, UITheme.font_mono)
	_countdown_num.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_countdown_num.add_theme_constant_override("outline_size", 10)
	_countdown_num.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
	_countdown_box.add_child(_countdown_num)


func _on_warmup_status(loaded: int, total: int, seconds_left: int, countdown: int) -> void:
	if countdown >= 0:
		_warmup_text = tr("ISINMA  ·  TÜM OYUNCULAR HAZIR  ·  MAÇ %d SN İÇİNDE BAŞLIYOR") % countdown
	else:
		_warmup_text = tr("ISINMA  ·  %d/%d OYUNCU HAZIR  ·  EN FAZLA %d:%02d") % [loaded, total, seconds_left / 60, seconds_left % 60]
	_update_objective()
	_show_countdown(countdown)


func _show_countdown(n: int) -> void:
	if _countdown_box == null:
		return
	_countdown_box.visible = n > 0
	if n <= 0 or n == _countdown_shown:
		return
	_countdown_shown = n
	_countdown_num.text = str(n)
	# Son 3 saniye kehribar
	_countdown_num.add_theme_color_override("font_color", UITheme.ACCENT if n <= 3 else UITheme.TEXT)
	_countdown_num.pivot_offset = _countdown_num.size * 0.5
	_countdown_num.scale = Vector2(1.35, 1.35)
	_countdown_num.modulate.a = 0.4
	var tw := create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(_countdown_num, "scale", Vector2.ONE, 0.35)
	tw.tween_property(_countdown_num, "modulate:a", 1.0, 0.2)


func _on_match_started() -> void:
	var was_warmup := not _warmup_text.is_empty()   # migration'da da game_started gelir — orada bant yok
	_warmup_text = ""
	_show_countdown(0)
	_update_objective()
	if was_warmup:
		if _kill_notice and _kill_notice.has_method("clear_cards"):
			_kill_notice.clear_cards()
		_show_banner("MAÇ BAŞLADI", UITheme.SUCCESS)


## Süreli (kartsız) maç mı? GameManager alanı/fonksiyonu henüz yoksa false
func _is_timed() -> bool:
	return GameManager.has_method("is_timed_match") and bool(GameManager.call("is_timed_match"))


## Üst orta KALAN SÜRE çipini kur (hedef çipinin altında, col içinde)
func _build_time_chip(col: VBoxContainer) -> void:
	var tw := CenterContainer.new()
	col.add_child(tw)
	_time_chip = PanelContainer.new()
	_time_chip.visible = false
	_time_chip.add_theme_stylebox_override("panel", UITheme.style(Color(UITheme.BG, 0.62), 17, Color(1, 1, 1, 0.18), 1, 27, 8))
	tw.add_child(_time_chip)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 14)
	_time_chip.add_child(hb)
	hb.add_child(UITheme.label("KALAN SÜRE", 18, UITheme.TEXT_DIM, UITheme.font_caps))
	_time_lbl = UITheme.label("0:00", 28, UITheme.TEXT, UITheme.font_mono)
	hb.add_child(_time_lbl)


func _update_time_chip() -> void:
	if _time_chip == null:
		return
	var left: float = float(GameManager.get("match_time_left")) if "match_time_left" in GameManager else -1.0
	var show := _is_timed() and GameManager.match_live and left >= 0.0
	_time_chip.visible = show
	if not show:
		return
	var secs := ceili(left)
	_time_lbl.text = "%d:%02d" % [secs / 60, secs % 60]
	var col := UITheme.TEXT
	if left <= 10.0:
		col = UITheme.DANGER
		_time_chip.modulate.a = 0.85 + 0.15 * sin(Time.get_ticks_msec() / 120.0)
	elif left <= 60.0:
		col = UITheme.ACCENT
		_time_chip.modulate.a = 1.0
	else:
		_time_chip.modulate.a = 1.0
	_time_lbl.add_theme_color_override("font_color", col)
	if left <= 60.0 and not _last_minute_warned:
		_last_minute_warned = true
		_show_banner("SON 1 DAKİKA", UITheme.ACCENT)


func _update_objective() -> void:
	var local_id := NetworkManager.get_local_id()
	var local_team := _get_local_team()
	var text := ""
	var col := UITheme.ACCENT
	var show_slots := false
	var tip := ""
	if not GameManager.match_live:
		text = _warmup_text if not _warmup_text.is_empty() else tr("ISINMA  ·  OYUNCULAR BEKLENİYOR")
		col = UITheme.TEXT
	elif GameManager.is_deathmatch() and _is_timed():
		var dm_rows := GameManager.get_deathmatch_ranking()
		if dm_rows.is_empty():
			text = tr("DEATHMATCH · HERKES TEK")
		else:
			var leader: Dictionary = dm_rows[0]
			var my_rk := dm_rows.size()
			var my_k := 0
			for r: Dictionary in dm_rows:
				if int(r["peer_id"]) == local_id:
					my_rk = int(r["rank"])
					my_k = int(r["kills"])
					break
			text = tr("LİDER: %s (%d)  ·  SEN: #%d (%d)") % [String(leader["name"]), int(leader["kills"]), my_rk, my_k]
	elif _is_timed():
		text = tr("EN ÇOK ÖLDÜREN TAKIM KAZANIR")
	elif GameManager.get_card_total() > 1:
		var total: int = GameManager.get_card_total()
		var mine: int = GameManager.get_team_cards(local_team)
		var enemy_all := -1
		for t_id: int in range(4):
			if t_id != local_team and GameManager.get_team_cards(t_id) >= total:
				enemy_all = t_id
		# Çoklu kartın TÜM durumları aynı görünüm: çerçevesiz, beyaz, kalın değil + altta kart çizgileri (kullanıcı)
		col = UITheme.TEXT
		show_slots = true
		_update_card_slots(total)
		if mine >= total:
			text = tr("TÜM KARTLAR SİZDE")
			tip = "Kartları çıkışa götürün"
		elif enemy_all >= 0:
			text = tr("%s TAKIMI TÜM KARTLARI TOPLADI") % UITheme.upper_tr(TeamManager.get_team_name(enemy_all))
			tip = "Taşıyıcıları durdur"
		else:
			text = tr("KARTLAR")
	elif GameManager.get_card_carriers().is_empty():
		text = tr("KART YERDE")
	elif GameManager.is_card_carrier(local_id):
		text = tr("KART SENDE")
		col = UITheme.SUCCESS
	else:
		var carrier_peer: int = GameManager.get_card_carriers()[0]
		var cdata: Dictionary = NetworkManager.players.get(carrier_peer, {})
		var tid: int = cdata.get("team_id", -1)
		col = TeamManager.get_color(tid)
		if GameManager.is_deathmatch():
			text = tr("KART %s OYUNCUSUNDA") % UITheme.upper_tr(String(cdata.get("name", "?")))
		elif tid == local_team:
			text = tr("KART TAKIMINDA")
		else:
			text = tr("KART %s TAKIMINDA") % UITheme.upper_tr(TeamManager.get_team_name(tid))
	# Tavsiye çipte yazmaz → sağ ortada, sadece durum değişince
	if tip != _last_obj_tip:
		_last_obj_tip = tip
		_show_tip(tip)
	_objective_lbl.text = text
	_objective_lbl.add_theme_color_override("font_color", col)
	_card_slots.visible = show_slots
	if show_slots:
		# Kart göstergesi çerçevesiz (kullanıcı); okunurluk için yazıya hafif kontur
		_objective_chip.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
		_objective_lbl.add_theme_constant_override("outline_size", 6)
		_objective_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
		_objective_lbl.add_theme_font_override("font", _plain_caps_font())
		_objective_lbl.add_theme_font_size_override("font_size", 19)
	else:
		_objective_chip.add_theme_stylebox_override("panel", UITheme.style(Color(UITheme.BG, 0.62), 30, Color(col, 0.5), 1, 30, 12))
		_objective_lbl.remove_theme_constant_override("outline_size")
		_objective_lbl.add_theme_font_override("font", UITheme.font_caps)
		_objective_lbl.add_theme_font_size_override("font_size", 22)


## ── Uyarı test paneli (debug) ──
const ALERT_TEST_PATH := "res://scenes/ui/AlertTestPanel.gd"
var _alert_test: Control = null


func _toggle_alert_test() -> void:
	if _alert_test != null:
		_alert_test.queue_free()
		_alert_test = null
		if _kill_feed_root != null:
			_kill_feed_root.z_index = 0
		ChatBox.is_typing = false
		return
	if not OS.is_debug_build():
		return
	var script: GDScript = load(ALERT_TEST_PATH) as GDScript
	if script == null:
		return
	_alert_test = script.new()
	_alert_test.hud = self
	_root.add_child(_alert_test)
	if _kill_feed_root != null:
		_kill_feed_root.z_index = 10   # sadece U uyarı test paneli açıkken üstte görünsün
	# Panel açıkken oyuncu hareket/ateş etmesin (tıklamalar ateşe dönmesin) — sohbet kilidini kullanır
	ChatBox.is_typing = true


## Test: hedef çipini verilen görünümle çiz (bir sonraki gerçek olay eski haline döndürür)
func debug_objective(text: String, col: Color, cards_mode := false, taken := 0, total := 0) -> void:
	_objective_lbl.text = tr(text)
	_objective_lbl.add_theme_color_override("font_color", col)
	_card_slots.visible = cards_mode
	if cards_mode:
		_objective_chip.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
		_objective_lbl.add_theme_constant_override("outline_size", 6)
		_objective_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
		_objective_lbl.add_theme_font_override("font", _plain_caps_font())
		_objective_lbl.add_theme_font_size_override("font_size", 19)
		_update_card_slots(total)
		for i in range(total):
			_set_card_icon(_card_slots.get_child(i) as Panel, i < taken)
	else:
		_objective_chip.add_theme_stylebox_override("panel", UITheme.style(Color(UITheme.BG, 0.62), 30, Color(col, 0.5), 1, 30, 12))
		_objective_lbl.remove_theme_constant_override("outline_size")
		_objective_lbl.add_theme_font_override("font", UITheme.font_caps)
		_objective_lbl.add_theme_font_size_override("font_size", 22)


## Test: kapı kilidi panelini göster, çember kilit süresince 0→1 dolar, sonra kapanır
## U test paneli: ölüm bandını oyuncu ölmeden gösterir (geri sayım kadar açık kalır)
var _debug_death_t := 0.0
func debug_death(info: Dictionary) -> void:
	var base := {"killer_name": "BOT 3", "killer_team": 1, "duel_me": 1, "duel_them": 2}
	base.merge(info, true)
	_death_overlay.present(base)
	_death_overlay.visible = true
	_death_overlay.start_countdown(RESPAWN_TIME)
	_debug_death_t = RESPAWN_TIME + 0.5


## U test paneli: öldürme bildirimi
func debug_kill(victim_name: String) -> void:
	_kill_notice.show_kill(victim_name)


## U test paneli: sağ üst kill feed satırı (her silah/yöntem için gerçek çizimi tetikler)
func debug_kill_feed(icon_key: String, kchar := "") -> void:
	var local_id := NetworkManager.get_local_id()
	var ld: Dictionary = NetworkManager.players.get(local_id, {})
	var kname: String = String(ld.get("name", "SEN"))
	var kteam: int = int(ld.get("team_id", 0))
	if kteam < 0:
		kteam = 0
	var vteam: int = 1 - kteam
	var vname: String = ("BOT (%s)" % kchar) if not kchar.is_empty() else "BOT 5"
	_add_kill_feed_row(
		kname, TeamManager.get_color(kteam),
		vname, TeamManager.get_color(vteam),
		Color(UITheme.ACCENT, 0.8), icon_key, kchar
	)


func debug_unlock(text: String, col: Color) -> void:
	_unlock_lbl.text = text
	_unlock_lbl.add_theme_color_override("font_color", col)
	_unlock_bar.color = col
	_unlock_bar.value = 0.0
	_unlock_panel.add_theme_stylebox_override("panel", UITheme.style(Color(UITheme.BG, 0.62), 17, Color(col, 0.6), 1, 22, 10))
	_unlock_panel.visible = true
	var tw := create_tween()
	tw.tween_property(_unlock_bar, "value", 1.0, GameManager.DOOR_UNLOCK_TIME)
	tw.tween_interval(0.4)
	tw.tween_callback(_debug_unlock_end)


func _debug_unlock_end() -> void:
	if _last_unlock <= 0.0 or _last_unlock >= 1.0:   # gerçek kilit sürmüyorsa
		_unlock_panel.visible = false


## Kalın OLMAYAN, harf aralıklı büyük harf fontu (kart göstergesi + skor tablosu)
var _plain_caps: FontVariation
func _plain_caps_font() -> FontVariation:
	if _plain_caps == null:
		_plain_caps = FontVariation.new()
		_plain_caps.base_font = UITheme.font_regular
		_plain_caps.spacing_glyph = 3
	return _plain_caps


## Kart başına bir çizgi: alınmış kartlar (kimde olursa olsun) beyaz, yerdekiler soluk gri; alınanlar solda
func _update_card_slots(total: int) -> void:
	var taken := 0
	for cn: Variant in GameManager.cards.values():
		if cn != null and is_instance_valid(cn) and int(cn.carrier_peer) != -1:
			taken += 1
	while _card_slots.get_child_count() < total:
		# Küçük dikey kart: dolu dikdörtgen, ince kenar, hafif yuvarlatılmış
		var card := Panel.new()
		card.custom_minimum_size = Vector2(20, 30)   # eski: 14×20; çizgi hali (34×4) istenirse geri dönülür
		card.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_theme_stylebox_override("panel", StyleBoxFlat.new())
		_card_slots.add_child(card)
	while _card_slots.get_child_count() > total:
		var extra := _card_slots.get_child(_card_slots.get_child_count() - 1)
		_card_slots.remove_child(extra)
		extra.queue_free()
	for i in range(total):
		_set_card_icon(_card_slots.get_child(i) as Panel, i < taken)


## Kart ikonu: alınmış = beyaz dolu, yerde = soluk gri
func _set_card_icon(card: Panel, taken: bool) -> void:
	var sb := card.get_theme_stylebox("panel") as StyleBoxFlat
	sb.bg_color = Color(1, 1, 1, 0.95) if taken else Color(0.7, 0.7, 0.7, 0.22)
	sb.border_color = Color(1, 1, 1, 1.0) if taken else Color(0.8, 0.8, 0.8, 0.4)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(maxi(2, roundi(card.custom_minimum_size.y * 0.2)))   # köşeler yüksekliğin ~%20'si kadar yuvarlak


## Tavsiye: Alan Wake tarzı düz koyu duman kutusu + cümle düzeni beyaz yazı (+ varsa [F]/[Q] tuş rozeti)
func _show_tip(text: String) -> void:
	if text.is_empty() or _tip_toast == null:
		return
	var shown := tr(text)
	if not shown.ends_with(".") and not shown.ends_with("!"):
		shown += "."
	_tip_toast.call(&"show_message", shown, 3.0)


func _show_banner(text: String, _color: Color) -> void:
	if text.is_empty() or _alert_toast == null:
		return
	_alert_toast.call(&"show_message", tr(text), 2.5)


func _on_card_picked_up(carrier_peer_id: int, _carrier_pos: Vector3, carrier_team_id: int) -> void:
	_update_objective()
	var local_id := NetworkManager.get_local_id()
	if GameManager.is_deathmatch():
		SFX.play_ui(get_tree(), "card_pickup" if carrier_peer_id == local_id else "card_alert", -2.0)
		if carrier_peer_id == local_id:
			_show_banner("KARTI ALDIN!", UITheme.SUCCESS)
		else:
			var cname: String = UITheme.upper_tr(String(NetworkManager.players.get(carrier_peer_id, {}).get("name", "?")))
			_show_banner(tr("%s KARTI ALDI!") % cname, TeamManager.get_color(carrier_team_id))
		return
	var team_name := UITheme.upper_tr(TeamManager.get_team_name(carrier_team_id))
	# Kendi takımın aldıysa yükselen çan, rakip aldıysa inen uyarı
	SFX.play_ui(get_tree(), "card_pickup" if carrier_team_id == _get_local_team() else "card_alert", -2.0)
	var total: int = GameManager.get_card_total()
	if total > 1:
		var held: int = GameManager.get_team_cards(carrier_team_id)
		if carrier_peer_id == NetworkManager.get_local_id():
			_show_banner(tr("KART ALINDI · %d/%d") % [held, total], UITheme.SUCCESS)
		else:
			_show_banner(tr("%s TAKIM KARTI ALDI!") % team_name + "  ·  %d/%d" % [held, total], TeamManager.get_color(carrier_team_id))
	elif carrier_peer_id == NetworkManager.get_local_id():
		_show_banner("KARTI ALDIN!", UITheme.SUCCESS)   # tavsiye ("Kapıya koş…") hedef çipinden sağ ortada
	else:
		_show_banner(tr("%s TAKIM KARTI ALDI!") % team_name, TeamManager.get_color(carrier_team_id))


## Taşıyıcının kendi kilit barı: karakterin başının üstünde onu takip eder (yerdeki dolan yay kaldırıldı — kullanıcı:
## "yerde durmasın, karakterin ekranında dolan bir bar olsun"). Takım/rakipler üstteki _unlock_panel'i görür.
const CARRIER_BAR_HEAD := 2.8     # bar bu yüksekliğin ekran izdüşümünde (m)
var _carrier_bar: PanelContainer
var _carrier_bar_fill: RingProgress
var _carrier_bar_lbl: Label

func _build_carrier_bar() -> void:
	_carrier_bar = PanelContainer.new()
	_carrier_bar.visible = false
	_carrier_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_carrier_bar.add_theme_stylebox_override("panel", UITheme.style(Color(UITheme.BG, 0.7), 7, Color(UITheme.SUCCESS, 0.7), 1, 13, 8))
	_root.add_child(_carrier_bar)
	# Yazı + yanında dolan çember (saniye yok)
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	_carrier_bar.add_child(box)
	_carrier_bar_lbl = UITheme.label("KİLİT AÇILIYOR", 18, UITheme.SUCCESS, UITheme.font_caps)
	_carrier_bar_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	box.add_child(_carrier_bar_lbl)
	_carrier_bar_fill = RingProgress.new()
	_carrier_bar_fill.color = UITheme.SUCCESS
	_carrier_bar_fill.custom_minimum_size = Vector2(26, 26)
	_carrier_bar_fill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	box.add_child(_carrier_bar_fill)


func _update_carrier_bar_position() -> void:
	if _carrier_bar == null or not _carrier_bar.visible or _local_player == null or not is_instance_valid(_local_player):
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var head: Vector3 = (_local_player as Node3D).global_position + Vector3(0, CARRIER_BAR_HEAD, 0)
	var sp := cam.unproject_position(head)
	_carrier_bar.position = (sp - Vector2(_carrier_bar.size.x * 0.5, _carrier_bar.size.y)).round()


## Kilit açılırken bip: taşıyıcının takımı tiz (yükselen perde), rakipler kalın uyarı bipi — ikisi de hızlanır
func _update_unlock_ticks(delta: float) -> void:
	if _last_unlock <= 0.0 or _last_unlock >= 1.0 or _end_overlay.visible:
		_unlock_tick_t = 0.0
		return
	_unlock_tick_t -= delta
	if _unlock_tick_t > 0.0:
		return
	_unlock_tick_t = lerpf(UNLOCK_TICK_SLOW, UNLOCK_TICK_FAST, _last_unlock)
	var is_mine_tick := (GameManager.get_unlocking_peer() == NetworkManager.get_local_id()) if GameManager.is_deathmatch() else (_unlock_team == _get_local_team())
	if is_mine_tick:
		SFX.play_ui(get_tree(), "unlock_tick", -6.0, 1.0 + _last_unlock * 0.5)
	else:
		SFX.play_ui(get_tree(), "unlock_tick_enemy", -6.0)


## Kapı kilidi: taşıyıcıya karakter üstü bar, takımına "KORU", rakiplere "DURDUR" + kalan süre (üst panel)
func _on_door_unlock_changed(ratio: float, unlock_team_id: int) -> void:
	var was := _last_unlock
	_last_unlock = ratio
	_unlock_team = unlock_team_id
	_carrier_bar.visible = false
	if ratio <= 0.0 or ratio >= 1.0:
		_unlock_panel.visible = false
		if ratio <= 0.0 and was > 0.0:
			SFX.play_ui(get_tree(), "unlock_reset", -4.0)
		# Taşıyıcı çemberden çıktıysa (hâlâ kart sendeyse) uyar
		var reset_mine := GameManager.is_card_carrier(NetworkManager.get_local_id()) and (GameManager.is_deathmatch() or unlock_team_id == _get_local_team())
		if ratio <= 0.0 and was > 0.0 and reset_mine:
			_show_banner("KİLİT SIFIRLANDI", UITheme.DANGER)
		return
	var tid: int = unlock_team_id
	var col := UITheme.ACCENT
	var text := ""
	if GameManager.is_deathmatch():
		var upeer := GameManager.get_unlocking_peer()
		if upeer == NetworkManager.get_local_id():
			_carrier_bar_fill.value = ratio
			_carrier_bar.visible = true
			_unlock_panel.visible = false
			_update_carrier_bar_position()
			return
		var uname: String = UITheme.upper_tr(String(NetworkManager.players.get(upeer, {}).get("name", "?")))
		text = tr("%s KAPIYI AÇIYOR") % uname
		col = UITheme.DANGER
	elif tid == _get_local_team() and GameManager.is_card_carrier(NetworkManager.get_local_id()):
		_carrier_bar_fill.value = ratio
		_carrier_bar.visible = true
		_unlock_panel.visible = false
		_update_carrier_bar_position()
		return
	elif tid == _get_local_team():
		text = tr("%s TAKIM KAPIYI AÇIYOR") % UITheme.upper_tr(TeamManager.get_team_name(tid))
		col = TeamManager.get_color(tid)
	else:
		text = tr("%s TAKIM KAPIYI AÇIYOR") % UITheme.upper_tr(TeamManager.get_team_name(tid))
		col = UITheme.DANGER
	_unlock_lbl.text = text
	_unlock_lbl.add_theme_color_override("font_color", col)
	_unlock_bar.color = col
	_unlock_bar.value = ratio
	_unlock_panel.add_theme_stylebox_override("panel", UITheme.style(Color(UITheme.BG, 0.62), 17, Color(col, 0.6), 1, 22, 10))
	_unlock_panel.visible = true


## Tuzağa yakalanan oyuncunun kurtarılma barı — carrier-bar kalıbının ikinci kopyası, farkı: hedef
## _local_player değil, trapped_peer'ın Player node'u (sadece kendisi/takımı görür).
const TRAP_BAR_HEAD := 2.8
var _trap_bar: PanelContainer
var _trap_bar_fill: ProgressBar
var _trap_bar_lbl: Label
var _trap_bar_target: Node3D = null
var _trap_panel_sb: StyleBoxFlat
var _trap_fill_sb: StyleBoxFlat
var _self_rescue_time := 3.0  # PowerupManager.TRAP_SELF_RESCUE_TIME

func _build_trap_bar() -> void:
	_trap_bar = PanelContainer.new()
	_trap_bar.visible = false
	_trap_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_trap_bar.custom_minimum_size = Vector2(283, 0)
	_trap_panel_sb = UITheme.style(Color(UITheme.BG, 0.7), 7, Color(UITheme.DANGER, 0.7), 1, 13, 8)
	_trap_bar.add_theme_stylebox_override("panel", _trap_panel_sb)
	if _powerups != null:
		_self_rescue_time = float(_powerups.get_script().get_script_constant_map().get("TRAP_SELF_RESCUE_TIME", 3.0))
	_root.add_child(_trap_bar)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 7)
	_trap_bar.add_child(box)
	_trap_bar_lbl = UITheme.label("", 18, UITheme.DANGER, UITheme.font_caps)
	_trap_bar_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_trap_bar_lbl)
	_trap_bar_fill = ProgressBar.new()
	_trap_bar_fill.show_percentage = false
	_trap_bar_fill.max_value = 1.0
	_trap_bar_fill.custom_minimum_size = Vector2(0, 15)
	_trap_fill_sb = UITheme.style(UITheme.DANGER, 3)
	_trap_bar_fill.add_theme_stylebox_override("fill", _trap_fill_sb)
	_trap_bar_fill.add_theme_stylebox_override("background", UITheme.style(Color(1, 1, 1, 0.1), 3))
	box.add_child(_trap_bar_fill)


func _update_trap_bar_position() -> void:
	if _trap_bar == null or not _trap_bar.visible or _trap_bar_target == null or not is_instance_valid(_trap_bar_target):
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var head: Vector3 = _trap_bar_target.global_position + Vector3(0, TRAP_BAR_HEAD, 0)
	var sp := cam.unproject_position(head)
	_trap_bar.position = (sp - Vector2(_trap_bar.size.x * 0.5, _trap_bar.size.y)).round()


## Bar rengi: arkadaş kurtarması DANGER, kendi kendini çözme tuzak çözücü limonu (etiket metni de farklı → renk körü güvenli)
func _set_trap_bar_color(col: Color) -> void:
	_trap_panel_sb.border_color = Color(col, 0.7)
	_trap_fill_sb.bg_color = col
	_trap_bar_lbl.add_theme_color_override("font_color", col)


func _on_trap_rescue_changed(trapped_peer: int, ratio: float, rescuer_peer: int) -> void:
	if ratio <= 0.0 or ratio >= 1.0:
		_trap_bar.visible = false
		_trap_bar_target = null
		return
	var tid: int = NetworkManager.players.get(trapped_peer, {}).get("team_id", -1)
	if GameManager.is_deathmatch():
		if trapped_peer != NetworkManager.get_local_id():
			_trap_bar.visible = false
			_trap_bar_target = null
			return
	elif tid != _get_local_team():
		_trap_bar.visible = false
		_trap_bar_target = null
		return
	var pl: Variant = GameManager.active_players.get(trapped_peer)
	if pl == null or not is_instance_valid(pl):
		_trap_bar.visible = false
		_trap_bar_target = null
		return
	_trap_bar_target = pl as Node3D
	var is_local_trapped := trapped_peer == NetworkManager.get_local_id()
	var trapped_name: String = tr("SEN") if is_local_trapped else NetworkManager.players.get(trapped_peer, {}).get("name", "?")
	if rescuer_peer == trapped_peer:
		# Tuzak çözücü: kendi kendini çözüyor (3 sn, limon)
		_set_trap_bar_color(_power_info(T_BREAKER).get("color", COL_BREAKER))
		var left := (1.0 - ratio) * _self_rescue_time
		if is_local_trapped:
			_trap_bar_lbl.text = tr("ÇÖZÜLÜYOR · %.1f sn") % left
		else:
			_trap_bar_lbl.text = tr("%s KENDİNİ ÇÖZÜYOR · %.1f sn") % [trapped_name, left]
	else:
		_set_trap_bar_color(UITheme.DANGER)
		_trap_bar_lbl.text = tr("KURTARILIYOR · %s · %.1f sn") % [trapped_name, (1.0 - ratio) * _powerups.trap_rescue_time(trapped_peer)]
	_trap_bar_fill.value = ratio
	_trap_bar.visible = true
	_update_trap_bar_position()


func _on_card_dropped(_drop_pos: Vector3, carrier_team_id: int) -> void:
	_update_objective()
	if GameManager.is_deathmatch():
		_show_banner("KART DÜŞTÜ!", UITheme.ACCENT)
		return
	var team_name := UITheme.upper_tr(TeamManager.get_team_name(carrier_team_id))
	var drop_text := tr("%s TAKIM KARTI DÜŞÜRDÜ!") % team_name
	if GameManager.get_card_total() > 1:
		drop_text += "  ·  %d/%d" % [GameManager.get_team_cards(carrier_team_id), GameManager.get_card_total()]
	_show_banner(drop_text, TeamManager.get_color(carrier_team_id))


# ─────────────────────────────────────────────
#  Kill feed
# ─────────────────────────────────────────────

func _on_kill_happened(killer_peer_id: int, victim_peer_id: int, method: int) -> void:
	var local_id := NetworkManager.get_local_id()
	var kd: Dictionary = NetworkManager.players.get(killer_peer_id, {})
	var vd: Dictionary = NetworkManager.players.get(victim_peer_id, {})
	var kname: String = kd.get("name", "???")
	var vname: String = vd.get("name", "???")
	var kcol: Color = TeamManager.get_color(kd.get("team_id", -1))
	var vcol: Color = TeamManager.get_color(vd.get("team_id", -1))
	if GameManager.is_deathmatch():
		_update_objective()

	# İkili skor (ölüm bandındaki "SEN – RAKİP")
	if killer_peer_id != victim_peer_id:
		if killer_peer_id == local_id:
			var d: Array = _duel.get(victim_peer_id, [0, 0])
			d[0] += 1
			_duel[victim_peer_id] = d
		elif victim_peer_id == local_id:
			var d: Array = _duel.get(killer_peer_id, [0, 0])
			d[1] += 1
			_duel[killer_peer_id] = d

	var border := Color.TRANSPARENT
	if victim_peer_id == local_id:
		border = Color(UITheme.DANGER, 0.8)
		_present_death(killer_peer_id, method, kd)
	elif killer_peer_id == local_id:
		border = Color(UITheme.ACCENT, 0.8)
		_present_kill(victim_peer_id, method, vname, vcol)

	var icon_key := "bullet"
	var kchar := ""
	if method == GameManager.KILL_KNIFE or method == GameManager.KILL_BACKSTAB:
		icon_key = "knife"
	elif method == _kill_special:
		icon_key = "special"
	elif method == PLAYER_SCRIPT.DAMAGE_EXPLOSION:
		icon_key = "trap" if killer_peer_id == victim_peer_id else "bomb"
	else:
		# Hangi karakter/silahla öldürüldüyse o silahın 3D modelinden beyaz silueti (CS:GO kill feed tarzı)
		kchar = String(kd.get("character", ""))
		if kchar == "":
			var k_node: Node = GameManager.active_players.get(killer_peer_id)
			if is_instance_valid(k_node) and k_node.get("character_type") != null:
				kchar = String(k_node.character_type)

	_add_kill_feed_row(kname, kcol, vname, vcol, border, icon_key, kchar)

	if _scoreboard_visible:
		_refresh_scoreboard()


func _add_kill_feed_row(kname: String, kcol: Color, vname: String, vcol: Color, border: Color, icon_key: String, kchar := "") -> void:
	# Maksimum KILL_FEED_MAX satır — en eskiyi hemen çıkar
	while _kill_feed_root.get_child_count() >= KILL_FEED_MAX:
		var old := _kill_feed_root.get_child(0)
		_kill_feed_root.remove_child(old)
		old.queue_free()

	var row := PanelContainer.new()
	row.size_flags_horizontal = Control.SIZE_SHRINK_END
	row.add_theme_stylebox_override("panel", UITheme.style(Color(UITheme.BG, 0.78), 13, border, 1, 20, 6))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 16)
	row.add_child(h)
	var k_lbl := UITheme.label(kname, 22, kcol, UITheme.font_bold)
	k_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	k_lbl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED   # oyuncu adları çevrilmesin
	h.add_child(k_lbl)
	match icon_key:
		"knife":
			var knife_pic := WEAPON_RENDER.make_rect("knife", Vector2(120, 42))
			knife_pic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			h.add_child(knife_pic)
		"special":
			h.add_child(_kf_icon("special", 36.0, Vector2(40, 38), _power_info(T_SPECIAL).get("color", COL_SPECIAL)))
		"bomb", "trap":
			h.add_child(_kf_icon(icon_key, 36.0, Vector2(40, 38), UITheme.TEXT))
		_:
			if kchar in WEAPON_RENDER.KEYS:
				var gun_pic := WEAPON_RENDER.make_rect(kchar, Vector2(144, 48))
				gun_pic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
				h.add_child(gun_pic)
			else:
				h.add_child(_kf_icon("weapon", 60.0, Vector2(64, 38), Color(UITheme.TEXT, 0.92)))
	var v_lbl := UITheme.label(vname, 22, vcol, UITheme.font_bold)
	v_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	v_lbl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	h.add_child(v_lbl)
	_ignore_mouse_recursive(row)
	_kill_feed_root.add_child(row)

	row.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(row, "modulate:a", 1.0, 0.15)
	tw.tween_interval(4.0)
	tw.tween_property(row, "modulate:a", 0.0, 0.6)
	tw.tween_callback(row.queue_free)


## Kill feed ikonu: yatay tüfek/bıçak ikonlarını satır yüksekliğini şişirmeden büyük ve ortalı çizer
func _kf_icon(icon_id: String, draw_px: float, box_size: Vector2, col: Color) -> Control:
	var holder := Control.new()
	holder.custom_minimum_size = box_size
	holder.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ic: Control = ICONS.make(icon_id, draw_px, col)
	ic.position = (box_size - Vector2(draw_px, draw_px)) * 0.5
	holder.add_child(ic)
	return holder


# ─────────────────────────────────────────────
#  Menü / oyun sonu
# ─────────────────────────────────────────────

func _toggle_pause_menu() -> void:
	if _power_wheel != null and _power_wheel.visible:
		_power_wheel.close()
	_pause_panel.visible = not _pause_panel.visible


func _on_leave_pressed() -> void:
	_pause_panel.hide()
	GameManager.return_to_menu()


func _on_game_ended(winning_team: int) -> void:
	if _power_wheel != null and _power_wheel.visible:
		_power_wheel.close()
	_pause_panel.hide()
	if _settings_window != null:
		_settings_window.close()
	_scoreboard_panel.hide()
	_scoreboard_visible = false
	_death_overlay.hide()
	var local_id := NetworkManager.get_local_id()
	var stats: Dictionary = GameManager.player_stats.get(local_id, {"kills": 0, "deaths": 0})
	if GameManager.is_deathmatch_cards():
		var wpid: int = GameManager.winning_peer_id
		var dm_mvps: Array[Dictionary] = []
		if wpid >= 0 and NetworkManager.players.has(wpid):
			var wp: Dictionary = NetworkManager.players[wpid]
			var wst: Dictionary = GameManager.player_stats.get(wpid, {})
			dm_mvps.append({
				"peer_id": wpid, "name": String(wp.get("name", "?")),
				"team_id": int(wp.get("team_id", 0)), "character": String(wp.get("character", "")),
				"kills": int(wst.get("kills", 0)), "deaths": int(wst.get("deaths", 0)),
				"rank": 1, "xp": GameManager.XP_DM_MVP_1,
			})
		var is_winner := wpid >= 0 and local_id == wpid
		SFX.play_ui(get_tree(), "match_win" if is_winner else "match_lose", -2.0)
		_end_overlay.present(
			-1, is_winner, UITheme.ACCENT, str(GameManager.get("end_reason")),
			stats, GameManager.match_xp, GameManager.match_xp_breakdown,
			GameManager.match_start_xp, GameManager.match_start_total_xp,
			GameManager.RETURN_TO_LOBBY_DELAY, false, dm_mvps, 1 if is_winner else 0,
			GameManager.last_match_quest_deltas)
		return
	if GameManager.is_deathmatch():
		var dm_mvps := GameManager.get_deathmatch_mvps()
		var dm_rows := GameManager.get_deathmatch_ranking()
		var my_rank := dm_rows.size()
		for r: Dictionary in dm_rows:
			if int(r["peer_id"]) == local_id:
				my_rank = int(r["rank"])
				break
		var is_mvp := false
		for m: Dictionary in dm_mvps:
			if int(m["peer_id"]) == local_id:
				is_mvp = true
				break
		SFX.play_ui(get_tree(), "match_win" if is_mvp else "match_lose", -2.0)
		_end_overlay.present(
			-1, is_mvp, UITheme.ACCENT, str(GameManager.get("end_reason")),
			stats, GameManager.match_xp, GameManager.match_xp_breakdown,
			GameManager.match_start_xp, GameManager.match_start_total_xp,
			GameManager.RETURN_TO_LOBBY_DELAY, false, dm_mvps, my_rank,
			GameManager.last_match_quest_deltas)
		return
	var won := winning_team == _get_local_team()
	SFX.play_ui(get_tree(), "match_win" if won else "match_lose", -2.0)
	var team_color := TeamManager.get_color(winning_team)
	_end_overlay.present(
		winning_team, won, team_color, str(GameManager.get("end_reason")),
		stats, GameManager.match_xp, GameManager.match_xp_breakdown,
		GameManager.match_start_xp, GameManager.match_start_total_xp,
		GameManager.RETURN_TO_LOBBY_DELAY, false, [], 0,
		GameManager.last_match_quest_deltas)


## Sadece editör test paneli (AlertTestPanel): gerçek profili değiştirmeden maç sonu XP efektlerini önizler
func debug_end_screen(won: bool, level_up: bool) -> void:
	if _alert_test != null:
		_toggle_alert_test()
	SFX.play_ui(get_tree(), "match_win" if won else "match_lose", -2.0)
	var breakdown: Array[Dictionary] = [
		{"reason": "Düşman öldürüldü", "amount": 300, "count": 3},
		{"reason": "Kart taşıyıcısı öldürüldü", "amount": 250, "count": 1},
		{"reason": "Kart alındı", "amount": 150, "count": 1},
		{"reason": "Hayatta kalma", "amount": 50, "count": 5},
		{"reason": "Maç tamamlandı", "amount": 100, "count": 1},
	]
	if won:
		breakdown.append({"reason": "Zafer", "amount": 300, "count": 1})
	var total := 0
	for b: Dictionary in breakdown:
		total += int(b["amount"])
	var start_total := 850 if level_up else 400
	var start_spend := 350
	var win_team := 0 if won else 1
	var sample_deltas: Array[Dictionary] = [
		{
			"quest_id": "daily_card_pickup_2",
			"title_i18n": {"tr": "Kart Avcısı", "en": "Card Hunter"},
			"category": "daily",
			"tree_id": "",
			"tree_name_i18n": {},
			"icon_id": "card",
			"prev_value": 1,
			"new_value": 2,
			"target_value": 2,
			"delta": 1,
			"status_after": "completed",
			"newly_completed": true,
			"newly_unlocked": false,
		},
		{
			"quest_id": "combat_a1",
			"title_i18n": {"tr": "Yakın Temas", "en": "Close Quarters"},
			"category": "career",
			"tree_id": "combat_ops",
			"tree_name_i18n": {"tr": "ÇATIŞMA", "en": "COMBAT OPS"},
			"icon_id": "knife",
			"prev_value": 0,
			"new_value": 0,
			"target_value": 15,
			"delta": 0,
			"status_after": "active",
			"newly_completed": false,
			"newly_unlocked": true,
		},
		{
			"quest_id": "combat_root",
			"title_i18n": {"tr": "İlk Temas", "en": "First Contact"},
			"category": "career",
			"tree_id": "combat_ops",
			"tree_name_i18n": {"tr": "ÇATIŞMA", "en": "COMBAT OPS"},
			"icon_id": "damage",
			"prev_value": 14,
			"new_value": 18,
			"target_value": 25,
			"delta": 4,
			"status_after": "active",
			"newly_completed": false,
			"newly_unlocked": false,
		},
	]
	_end_overlay.present(
		win_team, won, TeamManager.get_color(win_team), "",
		{"kills": 4, "deaths": 2}, total, breakdown,
		start_spend, start_total, GameManager.RETURN_TO_LOBBY_DELAY, true, [], 0,
		sample_deltas)
