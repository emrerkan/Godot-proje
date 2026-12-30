## Crosshair.gd
## Fare imlecinin yerine çizilen nişangah (HUD ekler). Oyun mantığına dokunmaz.
## - 4 çizgi arası boşluk = silahın gerçek saçılma konisi: oyuncuya ekran mesafesi × tan(spread_degrees)
##   (uzağa nişan aldıkça açılır; Sniper'da spread 0 → sıkı nokta)
## - Atışta kısa "tepme" açılması (ammo_changed'de mermi azalınca)
## - Şarjör değişirken etrafında dolan halka (weapon.reload_time), mermi bitince kırmızı
## - Son mermilerde (TacticalHudWidgets.AmmoWarning kritik) sadece ALT çentik kırmızı; kehribar aşaması yok (nişangah zaten kehribar)
## Şekil/renk/saçılma/tepme oyuncunun ayarı (AYARLAR > NİŞANGAH, GameSettings "ch_*"); çizim CrosshairDraw.gd. Bıçak modunda yalnız
## renk uygulanır, özel silah nişangahı hep kırmızı.
## Görünmediği durumlarda (menü, sohbet, ölüm, oyun sonu) normal fare imleci geri gelir.
## SANAL NİŞANGAH (fare hassasiyeti için): görünürken fare kilitlenir (CAPTURED), nişangah fare hareketi ×
## `mouse_sensitivity` kadar kayar (GameSettings.cursor_pos). Player._get_aim_target bu konumu kullanır.
## Gizlenince fare serbest kalır ve sistem imleci nişangahın olduğu yere taşınır (zıplama olmasın).

extends Control

const SETTINGS := preload("res://scenes/settings/GameSettings.gd")
const HUD_WIDGETS := preload("res://scenes/ui/TacticalHudWidgets.gd")

const DRAW := preload("res://scenes/ui/CrosshairDraw.gd")

const KICK := 11.7       # px, 1920×1080 tuval

## Özel silah hazırken (Player.special_armed_changed): saçılmasız sabit halka + 4 çentik (⊕), kırmızı-eflatun — docs/ux/new-powers.md §3.6
## Renk = PowerupManager.INFO[SPECIAL_GUN].color ile aynı
const SPECIAL_COLOR := Color(1.0, 0.12, 0.12)
const SPECIAL_RING_R := 15.0
const SPECIAL_TICK_END := 24.0

## HUD her kare ayarlar: menü/oyun sonu açıkken false
var allowed := true
var _armed := false

var _player: Node = null
var _kick := 0.0
var _last_ammo := -1
var _reload_t := -1.0      # 0..1 dolum, -1 = şarjör değişmiyor
var _reload_time := 1.0
var _empty := false
var _critical := false     # son mermiler — alt çentik kırmızı
var _gap := 7.0
var _conf: Dictionary = {}
var _conf_rev := -1

var _hit_t := -1.0             # geçen süre, <0 = yok
var _hit_dur := DRAW.HIT_TIME
var _hit_kill := false


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	GameManager.local_player_spawned.connect(_on_local_player_spawned)


func _exit_tree() -> void:
	SETTINGS.cursor_active = false
	SETTINGS.cursor_hold = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _input(event: InputEvent) -> void:
	if SETTINGS.cursor_active and event is InputEventMouseMotion:
		var rel: Vector2 = (event as InputEventMouseMotion).relative
		var rect := get_viewport().get_visible_rect()
		SETTINGS.cursor_pos = (SETTINGS.cursor_pos + rel * float(SETTINGS.get_value("mouse_sensitivity"))).clamp(
			rect.position, rect.end - Vector2.ONE)


func _set_cursor_active(on: bool) -> void:
	if on == SETTINGS.cursor_active:
		return
	if on:
		if not SETTINGS.cursor_hold:   # skor tablosu kapandı → nişangah bırakıldığı yerden sürer
			SETTINGS.cursor_pos = get_viewport().get_mouse_position()
		SETTINGS.cursor_hold = false
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	else:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		get_viewport().warp_mouse(SETTINGS.cursor_pos)
	SETTINGS.cursor_active = on


func _on_local_player_spawned(player: Node) -> void:
	_player = player
	_armed = false
	_critical = false
	player.ammo_changed.connect(_on_ammo_changed)
	if player.has_signal("special_armed_changed"):
		if not player.is_connected("special_armed_changed", _on_special_armed_changed):
			player.connect("special_armed_changed", _on_special_armed_changed)
		_armed = bool(player.get("special_armed"))


## HUD çağırır (Player.hit_confirmed): tekrar isabet animasyonu baştan başlatır; öldürme işareti normal isabetle ezilmez
func show_hit(killed: bool) -> void:
	if not killed and _hit_kill and _hit_t >= 0.0 and _hit_t < _hit_dur:
		return
	_hit_kill = killed
	_hit_dur = DRAW.hit_duration(killed)
	_hit_t = 0.0
	queue_redraw()


func _draw_hit_marker(c: Vector2, extra_inner: float = 0.0) -> void:
	if _hit_t >= 0.0:
		DRAW.draw_hit(self, c, _hit_t, _hit_kill, extra_inner)


func _refresh_conf() -> void:
	if _conf_rev != SETTINGS.revision or _conf.is_empty():
		_conf = DRAW.config(SETTINGS.get_all())
		_conf_rev = SETTINGS.revision


func _on_special_armed_changed(armed: bool) -> void:
	_armed = armed


func _on_ammo_changed(current: int, total: int, reloading: bool) -> void:
	if reloading:
		_reload_t = 0.0
		if _player and is_instance_valid(_player) and _player.current_weapon:
			_reload_time = maxf(_player.current_weapon.reload_time, 0.05)
	else:
		_reload_t = -1.0
		if _last_ammo >= 0 and current < _last_ammo:
			_refresh_conf()
			if _conf["ch_kick"]:
				_kick = KICK
	_empty = current <= 0 and not reloading
	_critical = not reloading and HUD_WIDGETS.AmmoWarning.level(current, total) == HUD_WIDGETS.AmmoWarning.CRITICAL
	_last_ammo = current if not reloading else total


func _process(delta: float) -> void:
	var alive: bool = _player != null and is_instance_valid(_player) and not _player.is_dead and not _player.is_trapped
	var show := allowed and alive and not ChatBox.is_typing
	visible = show
	_set_cursor_active(show and DisplayServer.window_is_focused())
	if not show:
		return

	if _hit_t >= 0.0:
		_hit_t += delta
		if _hit_t >= _hit_dur:
			_hit_t = -1.0
	_kick = maxf(_kick - delta * 66.7, 0.0)
	if _reload_t >= 0.0:
		_reload_t = minf(_reload_t + delta / _reload_time, 1.0)

	# Saçılma konisinin fare mesafesindeki genişliği (oyuncu kapattıysa sabit boşluk)
	_refresh_conf()
	var min_gap: float = _conf["ch_gap"]
	var target := min_gap
	var cam := get_viewport().get_camera_3d()
	if _conf["ch_spread"] and cam and _player.current_weapon:
		var p_screen := cam.unproject_position((_player as Node3D).global_position)
		var dist := p_screen.distance_to(SETTINGS.aim_screen_position(get_viewport()))
		target = dist * tan(deg_to_rad(float(_player.current_weapon.spread_degrees)))
	_gap = lerpf(_gap, clampf(target, min_gap, DRAW.MAX_GAP), 1.0 - exp(-14.0 * delta))
	queue_redraw()


func _draw() -> void:
	if not visible:
		return
	_refresh_conf()
	var c := SETTINGS.aim_screen_position(get_viewport()) - global_position
	var outline := Color(0, 0, 0, 0.75)
	if _armed:
		_draw_special(c, outline)
		_draw_hit_marker(c, SPECIAL_TICK_END - DRAW.HIT_INNER + 2.0)
		return
	if NetworkManager.get_weapon_mode() == "knife":
		# Yakın dövüş nişanı: saçılma/tepme/şarjör halkası yok — küçük sabit nokta + ince halka
		draw_arc(c, 13.0, 0.0, TAU, 32, outline, 5.0, true)
		draw_arc(c, 13.0, 0.0, TAU, 32, Color(UITheme.TEXT, 0.9), 2.0, true)
		draw_circle(c, 3.8, outline)
		draw_circle(c, 2.2, _conf["ch_color"])
		_draw_hit_marker(c, 8.0)   # halkanın dışından başlasın
		return
	var g := _gap + _kick
	_draw_hit_marker(c, DRAW.hit_extra(_conf, g))
	DRAW.draw(self, c, _conf, g, _empty, _critical, _reload_t)


## Özel silah nişangahı: sabit halka (saçılma/tepme/şarjör halkası yok) + dışa 4 çentik + nokta; halka 1.2 Hz yavaş nefes
func _draw_special(c: Vector2, outline: Color) -> void:
	var breathe := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 1000.0 * TAU * 1.2)
	var ring_col := Color(SPECIAL_COLOR, lerpf(0.7, 1.0, breathe))
	draw_arc(c, SPECIAL_RING_R, 0.0, TAU, 40, outline, 7.0, true)
	draw_arc(c, SPECIAL_RING_R, 0.0, TAU, 40, ring_col, 3.0, true)
	for dir: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
		var a := c + dir * SPECIAL_RING_R
		var b := c + dir * SPECIAL_TICK_END
		draw_line(a, b, outline, 7.0, true)
		draw_line(a, b, SPECIAL_COLOR, 3.0, true)
	draw_circle(c, 4.3, outline)
	draw_circle(c, 2.5, SPECIAL_COLOR)
