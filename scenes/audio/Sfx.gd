## Sfx.gd (statik — autoload DEĞİL, kullananlar preload eder: `const SFX := preload("res://scenes/audio/Sfx.gd")`)
## Sesler iki kaynaktan: GERÇEK KAYITLAR (`res://audio/sfx/`, hepsi CC0 — kaynaklar audio/sfx/CREDITS.md) ve basit
## bip/çan/çınlama gibi sesler için KOD SENTEZİ (gürültü + filtre + zarf + sinüs → AudioStreamWAV). Kullanıcı: sentez silah/adım/
## patlama için "hiç olmamış" → bunlar kayıt. `FILES` = ad → varyant dosyaları (her çalışta rastgele biri), `SYNTH` = kodla üretilenler.
## `setup(tree)` (UITheme.apply'dan) hepsini WorkerThreadPool'da önceden yükler/üretir — oyun içinde ilk çalışta takılma olmasın.
##
## Çalma:
##   play_ui(tree, ad, db, pitch, bus)   — konumsuz (menü, HUD uyarıları, kulak çınlaması). Polifonik tek oynatıcı / kanal.
##   make_voice(node) + play_voice(...)  — oyuncuya bağlı polifonik 3D ses (atış, şarjör, adım) — oyuncuyla birlikte hareket eder.
##   play_at(tree, ad, konum, ...)       — dünyada tek seferlik 3D ses (patlama, fırlatma).
## 3D dinleyici: SfxListener.gd (yerel oyuncunun üstünde, kamera yönünde — Player.initialize ekler).
## Kanallar: "SFX" ve "UI" (GameSettings._apply_audio kurar; AYARLAR → SES kaydırıcıları).
## Butonlar: setup → SceneTree.node_added ile HER BaseButton'a otomatik hover/tık sesi.

extends RefCounted

const RATE := 22050
const BUS_SFX := &"SFX"
const BUS_UI := &"UI"
const MAX_ONESHOTS := 32          # aynı anda en fazla tek seferlik 3D ses düğümü
const HOVER_MIN_GAP_MS := 45      # fareyle düğme üstlerinde gezerken tık yağmuru olmasın
const IMPACT_STACK_MS := 40       # bu süre içindeki ikinci isabet sesi kısılır
const IMPACT_STACK_CUT_DB := 9.0

const DIR := "res://audio/sfx/"
## Kayıt sesleri: ad → varyantlar (her çalışta rastgele biri — aynı ses art arda tekrar etmesin)
const FILES := {
	"shot_rifle": ["shot_rifle_1.wav", "shot_rifle_2.wav", "shot_rifle_3.wav", "shot_rifle_4.wav"],          # AK-47
	"shot_carbine": ["shot_carbine_1.wav", "shot_carbine_2.wav"],                                            # AR-15
	"shot_smg": ["shot_smg_1.wav", "shot_smg_2.wav", "shot_smg_3.wav"],                                      # Carl Gustav M45
	"shot_marksman": ["shot_marksman_1.wav", "shot_marksman_2.wav", "shot_marksman_3.wav", "shot_marksman_4.wav"],  # SKS
	"shot_sniper": ["shot_sniper_1.wav", "shot_sniper_2.wav", "shot_sniper_3.wav", "shot_sniper_4.wav"],     # Mosin Nagant
	# Nefes (Owlish breath-male): takla ağır, çömelme sakin (zıplamada kullanıcının kendi kaydı "jump")
	"breath_hard": ["breath_hard_1.wav", "breath_hard_2.wav", "breath_hard_3.wav", "breath_hard_4.wav"],
	"breath_soft": ["breath_soft_1.wav", "breath_soft_2.wav", "breath_soft_3.wav", "breath_soft_4.wav"],
	"step": ["walk_1.mp3", "walk_2.mp3", "walk_3.mp3", "walk_4.mp3"],          # kullanıcının yurume-ses.mp3'ünden 4 adım
	"step_soft": ["crouch_step_1.wav", "crouch_step_2.wav", "crouch_step_3.wav", "crouch_step_4.wav"],  # çömelme
	"jump": ["ziplama-ses.mp3"],                                                # kullanıcının kaydı
	"crouch": ["crouch_1.wav"],                     # kullanıcının AI kaydı (çömelmeye geçiş; baştaki sessizlik kesildi)
	"flip": ["flip_1.mp3", "flip_2.mp3"],           # kullanıcının AI kayıtları (takla başı)
	# Bomba: çok katmanlı taktik el bombası patlaması — yakın (2 varyant) / uzaktan boğuk yankılı
	"explosion_near": ["grenade_near_1.wav", "grenade_near_2.wav"],
	"explosion_far": ["grenade_far_1.wav"],
	"flashbang": ["flash_bang_01.ogg", "flash_bang_04.ogg", "flash_bang_10.ogg"],
	"mag_out": ["mag_out.ogg"], "mag_in": ["mag_in.ogg"], "bolt": ["bolt.ogg"],
	"stab": ["knife.wav"], "throw": ["throw.ogg"],
	"ui_click": ["fener-acma-kapama.mp3"],   # kullanıcı: menü tıkı = fener düğmesi
	"flashlight_toggle": ["fener-acma-kapama.mp3"],  # oyun içi el feneri aç/kapa (3D ses)
	# kullanıcı: eski Kenney hover sesi "baloncuk" gibiydi → OYUNDAKİ ATEŞ sesi (kısık smg); yükseltme satın alınca tüfek atışı
	"ui_hover": ["shot_smg_1.wav", "shot_smg_2.wav", "shot_smg_3.wav"],
	"upgrade_buy": ["shot_rifle_1.wav", "shot_rifle_2.wav", "shot_rifle_3.wav", "shot_rifle_4.wav"],
	"card_pickup": ["card_pickup.ogg"], "card_alert": ["card_alert.ogg"],
	# Vuruş geri bildirimi (Kenney, CC0): atanın duyduğu 2D tık / öldürme onayı, 3D gövdeye isabet
	"hit_marker": ["hit_marker_1.ogg", "hit_marker_2.ogg", "hit_marker_3.ogg"],               # Interface tick_001/002/004
	"kill_confirm": ["kill_confirm_bong.ogg"],                             # Interface bong_001 (kullanıcı: metal "çank" yerine bong)
	"flesh_hit": ["flesh_hit_1.ogg", "flesh_hit_2.ogg", "flesh_hit_3.ogg", "flesh_hit_4.ogg"],  # Impact impactPunch_medium + impactSoft_medium
	"metal_hit": ["metal_hit_1.wav", "metal_hit_2.wav", "metal_hit_3.wav", "metal_hit_4.wav"],  # ImpactsGunSFX CC0 (mermi metale çarpma)
	"shell_casing": ["shell_casing_1.ogg", "shell_casing_2.ogg", "shell_casing_3.ogg", "shell_casing_4.ogg", "shell_casing_5.ogg"],  # impactTin_medium + impactMetal_light_004
	"lunge_whoosh": ["lunge_whoosh_1.ogg", "lunge_whoosh_2.ogg"],                             # RPG cloth4/cloth2 (gövde savrulması)
}
## Kodla sentezlenen sesler (bip/çan/çınlama — sentezin iyi yaptığı basit sesler)
const SYNTH: Array[String] = ["tinnitus", "smoke", "unlock_tick", "unlock_tick_enemy", "unlock_reset", "match_win", "match_lose", "xp_tick", "xp_roll", "xp_level_up", "kill_card_pop", "kill_card_write", "kill_card_settle", "foghorn", "power_cut", "crate_break"]

static var _cache: Dictionary = {}   # ad → Array[AudioStream]
static var _mutex := Mutex.new()
static var _setup_done := false
static var _preload_task_id: int = -1
static var _abort_preload := false
static var _poll_tree: SceneTree = null
static var _flat_players: Dictionary = {}   # bus → AudioStreamPlayer (polifonik)
static var _oneshots := 0
static var _last_hover_ms := 0
static var _last_impact_ms := -1000


## Açılışta bir kez (UITheme.apply): sesleri arka planda üret + düğmelere hover/tık sesi bağla
static func setup(tree: SceneTree) -> void:
	if _setup_done:
		return
	_setup_done = true
	_abort_preload = false
	_preload_task_id = WorkerThreadPool.add_task(_preload_all)
	if tree != null:
		_poll_tree = tree
		if tree.root != null and not tree.root.tree_exiting.is_connected(shutdown):
			tree.root.tree_exiting.connect(shutdown, CONNECT_ONE_SHOT)
		if not tree.process_frame.is_connected(_poll_preload):
			tree.process_frame.connect(_poll_preload)
		if not tree.node_added.is_connected(_on_node_added):
			tree.node_added.connect(_on_node_added)


static func _on_node_added(n: Node) -> void:
	if n is BaseButton:
		_hook_button(n as BaseButton)


static func _poll_preload() -> void:
	if _preload_task_id == -1:
		_disconnect_poll()
		return
	if WorkerThreadPool.is_task_completed(_preload_task_id):
		WorkerThreadPool.wait_for_task_completion(_preload_task_id)
		_preload_task_id = -1
		_disconnect_poll()


static func _disconnect_poll() -> void:
	if _poll_tree != null and is_instance_valid(_poll_tree):
		if _poll_tree.process_frame.is_connected(_poll_preload):
			_poll_tree.process_frame.disconnect(_poll_preload)
	_poll_tree = null


## Kapanışta arka plan ses yükleme görevini temizce bekleyip serbest bırakır (segfault / 0xC0000005 önlemi)
static func shutdown() -> void:
	_abort_preload = true
	if _preload_task_id != -1:
		WorkerThreadPool.wait_for_task_completion(_preload_task_id)
		_preload_task_id = -1
	if _poll_tree != null and is_instance_valid(_poll_tree):
		if _poll_tree.node_added.is_connected(_on_node_added):
			_poll_tree.node_added.disconnect(_on_node_added)
	_disconnect_poll()
	_mutex.lock()
	_cache.clear()
	_mutex.unlock()
	_flat_players.clear()
	_setup_done = false


static func _preload_all() -> void:
	for n: String in FILES:
		if _abort_preload:
			return
		_ensure_loaded(n)
	for n: String in SYNTH:
		if _abort_preload:
			return
		_ensure_loaded(n)


static func _ensure_loaded(sound: String) -> Array:
	_mutex.lock()
	var existing: Variant = _cache.get(sound, null)
	_mutex.unlock()
	if existing is Array and not (existing as Array).is_empty():
		return existing as Array
	var loaded: Array = []
	if FILES.has(sound):
		for f: String in FILES[sound]:
			if _abort_preload:
				break
			var s: AudioStream = load(DIR + f)
			if s != null:
				loaded.append(s)
	if loaded.is_empty():
		loaded.append(_to_wav(_synth(sound)))
	_mutex.lock()
	if not _cache.has(sound) or (_cache[sound] as Array).is_empty():
		_cache[sound] = loaded
	var result: Array = _cache[sound]
	_mutex.unlock()
	return result


## Karakterin silah sesi (WEAPON_CONFIGS'e göre): Tank ağır tüfek, Visioner karabina, Runner SMG, Medic yarı otomatik, Sniper sürgülü
static func shot_for(character: String) -> String:
	match character:
		"Visioner": return "shot_carbine"
		"Runner": return "shot_smg"
		"Medic": return "shot_marksman"
		"Sniper": return "shot_sniper"
	return "shot_rifle"


## Sesin bir varyantı (kayıtsa rastgele, sentezse tek)
static func stream(sound: String) -> AudioStream:
	var list: Array = _ensure_loaded(sound)
	return list.pick_random()


# ─────────────────────────────────────────────
#  Çalma
# ─────────────────────────────────────────────

static func play_ui(tree: SceneTree, sound: String, volume_db: float = 0.0, pitch: float = 1.0, bus: StringName = BUS_UI) -> void:
	var p: AudioStreamPlayer = _flat_players.get(bus)
	if p == null or not is_instance_valid(p):
		p = AudioStreamPlayer.new()
		var poly := AudioStreamPolyphonic.new()
		poly.polyphony = 16
		p.stream = poly
		p.bus = bus
		p.process_mode = Node.PROCESS_MODE_ALWAYS   # duraklatma menüsünde de çalsın
		tree.root.add_child(p)
		_flat_players[bus] = p
	if not p.playing:
		p.play()
	var pb := p.get_stream_playback() as AudioStreamPlaybackPolyphonic
	if pb != null:
		pb.play_stream(stream(sound), 0.0, volume_db, pitch)


## Oyuncuya bağlı polifonik 3D ses kaynağı (göğüs yüksekliğinde)
static func make_voice(parent: Node3D) -> AudioStreamPlayer3D:
	var v := AudioStreamPlayer3D.new()
	var poly := AudioStreamPolyphonic.new()
	poly.polyphony = 12
	v.stream = poly
	v.bus = BUS_SFX
	v.position.y = 1.3
	v.unit_size = 8.0
	v.max_distance = 60.0
	v.attenuation_filter_cutoff_hz = 6000.0   # uzaktaki sesler boğuklaşsın
	parent.add_child(v)
	return v


static func play_voice(voice: AudioStreamPlayer3D, sound: String, volume_db: float = 0.0, pitch_var: float = 0.05,
		pitch: float = 1.0) -> void:
	if voice == null or not voice.is_inside_tree():
		return
	if not voice.playing:
		voice.play()
	var pb := voice.get_stream_playback() as AudioStreamPlaybackPolyphonic
	if pb != null:
		pb.play_stream(stream(sound), 0.0, volume_db, pitch + randf_range(-pitch_var, pitch_var))


## Gövde isabeti / ölüm sesi: aynı anda birkaç oyuncu vurulursa (bomba) sonrakiler kısılır, sesler üst üste yığılmasın
static func play_impact(voice: AudioStreamPlayer3D, sound: String, volume_db: float = 0.0, pitch: float = 1.0) -> void:
	var now := Time.get_ticks_msec()
	if now - _last_impact_ms < IMPACT_STACK_MS:
		volume_db -= IMPACT_STACK_CUT_DB
	_last_impact_ms = now
	play_voice(voice, sound, volume_db, 0.05, pitch)


## Dünyada tek seferlik 3D ses (bittiğinde silinir)
static func play_at(tree: SceneTree, sound: String, pos: Vector3, volume_db: float = 0.0,
		unit_size: float = 10.0, max_distance: float = 70.0, pitch_var: float = 0.04) -> void:
	if _oneshots >= MAX_ONESHOTS or tree.current_scene == null:
		return
	var p := AudioStreamPlayer3D.new()
	p.stream = stream(sound)
	p.bus = BUS_SFX
	p.volume_db = volume_db
	p.unit_size = unit_size
	p.max_distance = max_distance
	p.attenuation_filter_cutoff_hz = 6000.0
	p.pitch_scale = 1.0 + randf_range(-pitch_var, pitch_var)
	tree.current_scene.add_child(p)
	p.global_position = pos
	_oneshots += 1
	p.tree_exited.connect(func() -> void:
		_oneshots = maxi(0, _oneshots - 1), CONNECT_ONE_SHOT)
	p.finished.connect(p.queue_free, CONNECT_ONE_SHOT)
	p.play()


static func _hook_button(b: BaseButton) -> void:
	b.mouse_entered.connect(func() -> void:
		if b.disabled or not b.is_inside_tree():
			return
		var now := Time.get_ticks_msec()
		if now - _last_hover_ms < HOVER_MIN_GAP_MS:
			return
		_last_hover_ms = now
		play_ui(b.get_tree(), "ui_hover", -24.0, randf_range(0.97, 1.03)))   # ateş sesi: menüde kısık
	b.pressed.connect(func() -> void:
		if b.is_inside_tree():
			play_ui(b.get_tree(), "ui_click", -8.0))


# ─────────────────────────────────────────────
#  Sentez — her ses katmanlardan kurulur
# ─────────────────────────────────────────────

static func _synth(sound: String) -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(sound)   # deterministik: her açılışta aynı ses
	match sound:
		"tinnitus":
			# Kulak çınlaması: iki yakın frekans (hafif vuru), yavaş söner
			var b := _buf(4.0)
			_tone(b, 0.0, 0.5, 3700.0, 3700.0, 0.0, 0.08, 1.3)
			_tone(b, 0.0, 0.3, 3712.0, 3712.0, 0.0, 0.08, 1.3)
			return _finish(b, 0.5, 1.0)
		"smoke":
			# Yumuşak tıslama (sert "pof" yok) — sis kutusundan çıkan gaz
			var b := _buf(2.3)
			_noise(b, rng, 0.0, 0.7, 0.25, 0.8, 3200.0, 900.0)
			return _finish(b, 0.45, 1.0)
		"foghorn":
			# Liman sis düdüğü (MapMoments olayı): iki uzun, pes, uzaktan gelen ses
			var b := _buf(5.0)
			for k in 2:
				_tone(b, 2.1 * k, 0.6, 92.0, 86.0, 0.5, 0.35, 0.9, 0.5, 0.3)
				_tone(b, 2.1 * k, 0.35, 116.0, 110.0, 0.5, 0.35, 0.8, 0.4, 0.2)
			return _finish(b, 0.6, 1.6)
		"power_cut":
			# Elektrik kutusu vuruldu: cızırtılı ark + 100 Hz uğultunun pesleşerek sönmesi
			var b := _buf(1.3)
			for k in 6:
				_noise(b, rng, [0.0, 0.05, 0.13, 0.19, 0.34, 0.52][k], 0.8 - 0.1 * k, 0.001, 0.018, 7000.0, 1500.0)
			_tone(b, 0.0, 0.5, 100.0, 34.0, 0.35, 0.004, 0.3, 0.6, 0.45)
			return _finish(b, 0.6, 1.5)
		"crate_break":
			# Ahşap kasa kırıldı: tok gövde darbesi + art arda çatırtı + yere düşen tahtalar
			var b := _buf(0.95)
			_tone(b, 0.0, 0.7, 170.0, 85.0, 0.04, 0.001, 0.06, 0.4, 0.2)
			_noise(b, rng, 0.0, 0.9, 0.001, 0.045, 2600.0, 250.0)
			for k in 7:
				_noise(b, rng, 0.02 + 0.03 * k + rng.randf() * 0.02, 0.75 - 0.07 * k, 0.0005, 0.009, 5200.0, 700.0)
			for k in 5:
				var s := 0.3 + 0.11 * k + rng.randf() * 0.05
				var f := rng.randf_range(280.0, 620.0)
				_tone(b, s, 0.26 - 0.035 * k, f, f * 0.93, 0.03, 0.001, 0.022, 0.5, 0.25)
				_noise(b, rng, s, 0.2 - 0.025 * k, 0.001, 0.014, 2400.0, 300.0)
			return _finish(b, 0.7, 1.4)
		"unlock_tick":
			# Kripto / kart okuma zamanlayıcısı (kendi takım): keskin mekanik "tik" + kısa karanlık veri doğrulama nabzı
			var b := _buf(0.085)
			# Keskin saat/röle "tik" darbesi
			_noise(b, rng, 0.0, 0.95, 0.0003, 0.0042, 4400.0, 1550.0)
			_tone(b, 0.0, 0.52, 285.0, 135.0, 0.008, 0.0005, 0.009, 0.30, 0.12)
			# Kriptografik okuma / doğrulama mikro çift darbesi (16 ms aralıklı adım)
			_tone(b, 0.003, 0.34, 620.0, 620.0, 0.0, 0.0008, 0.011, 0.28, 0.16)
			_tone(b, 0.019, 0.30, 880.0, 880.0, 0.0, 0.0008, 0.013, 0.22, 0.12)
			_lowpass_inplace(b, 3800.0)
			return _finish(b, 0.50, 1.65)
		"unlock_tick_enemy":
			# Rakip kilit açıyor: koyu mekanik "tik" + acil alçak gerilim veri uyarısı
			var b := _buf(0.095)
			_noise(b, rng, 0.0, 0.85, 0.0003, 0.005, 3100.0, 900.0)
			_tone(b, 0.0, 0.65, 130.0, 68.0, 0.018, 0.001, 0.024, 0.45, 0.22)
			_tone(b, 0.004, 0.32, 390.0, 390.0, 0.0, 0.001, 0.013, 0.35, 0.20)
			_tone(b, 0.021, 0.30, 310.0, 310.0, 0.0, 0.001, 0.016, 0.38, 0.22)
			_lowpass_inplace(b, 2300.0)
			return _finish(b, 0.54, 2.0)
		"unlock_reset":
			# Kilit sıfırlandı / red: ağır koyu güç kesilmesi + kilit kapanma darbesi
			var b := _buf(0.36)
			_tone(b, 0.0, 0.90, 128.0, 40.0, 0.11, 0.002, 0.14, 0.45, 0.22)
			_noise(b, rng, 0.0, 0.65, 0.001, 0.035, 1200.0, 140.0, 240.0)
			_lowpass_inplace(b, 1500.0)
			return _finish(b, 0.55, 2.2)
		"match_win":
			# Sert/dark taktik zafer stingi: derin sub darbesi + metalik kilit + boğuk kalın beşli/oktav pirinç akoru (D2-A2-D3)
			var b := _buf(2.5)
			# İlk darbe: tok sub düşüşü + koyu hava/darbe gürültüsü + keskin metalik klik
			_tone(b, 0.0, 0.95, 115.0, 38.0, 0.075, 0.002, 0.38, 0.35, 0.15)
			_noise(b, rng, 0.0, 0.85, 0.001, 0.09, 1400.0, 120.0, 220.0)
			_noise(b, rng, 0.0, 0.55, 0.0005, 0.016, 4200.0, 1400.0)
			# İkinci vurgulu oturuş (0.18 sn): sert beşli/oktav gövdesi (hafif detune → sinematik ağırlık)
			_tone(b, 0.18, 0.72, 73.4, 73.4, 0.0, 0.012, 1.05, 0.55, 0.32)      # D2
			_tone(b, 0.18, 0.38, 73.9, 73.9, 0.0, 0.02, 0.95, 0.45, 0.25)       # D2 detune
			_tone(b, 0.19, 0.56, 110.0, 110.0, 0.0, 0.015, 0.95, 0.48, 0.28)    # A2 (beşli)
			_tone(b, 0.21, 0.42, 146.8, 146.8, 0.0, 0.018, 0.85, 0.35, 0.18)    # D3 (oktav)
			_tone(b, 0.23, 0.24, 220.0, 220.0, 0.0, 0.025, 0.65, 0.20, 0.10)    # A3 (soğuk üst tını)
			_noise(b, rng, 0.18, 0.42, 0.002, 0.06, 1800.0, 320.0, 420.0)
			_lowpass_inplace(b, 2400.0)
			return _finish(b, 0.68, 2.4)
		"match_lose":
			# Sert/dark yenilgi stingi: ağır çöken sub + karanlık yarım ton inişi (Eb2 → D2) + güç kesilmesi uğultusu
			var b := _buf(2.7)
			# Ağır çöküş darbesi
			_tone(b, 0.0, 0.95, 92.0, 32.0, 0.14, 0.003, 0.55, 0.42, 0.22)
			_noise(b, rng, 0.0, 0.80, 0.002, 0.14, 950.0, 80.0, 160.0)
			# Karanlık minör/yarım ton inen bas katmanı (Eb2 -> D2 + pes Bb1 -> A1)
			_tone(b, 0.04, 0.62, 77.8, 73.4, 0.45, 0.03, 1.15, 0.58, 0.34)      # Eb2 -> D2
			_tone(b, 0.06, 0.48, 58.3, 55.0, 0.55, 0.05, 1.25, 0.50, 0.28)      # Bb1 -> A1
			_tone(b, 0.16, 0.34, 155.6, 138.6, 0.65, 0.04, 0.85, 0.35, 0.20)    # Eb3 -> C#3 (karanlık gerilim)
			_noise(b, rng, 0.12, 0.35, 0.03, 0.42, 520.0, 60.0, 140.0)
			_lowpass_inplace(b, 1650.0)
			return _finish(b, 0.68, 2.6)
		"xp_tick":
			# Maç sonu satır gelişi: sert mekanik taktik mühür / mandal oturuşu (ince çan yok)
			var b := _buf(0.11)
			_tone(b, 0.0, 0.82, 185.0, 88.0, 0.018, 0.001, 0.028, 0.32, 0.14)
			_tone(b, 0.0, 0.28, 410.0, 320.0, 0.015, 0.001, 0.022, 0.18, 0.08)
			_noise(b, rng, 0.0, 0.72, 0.0005, 0.011, 2600.0, 680.0, 900.0)
			return _finish(b, 0.46, 1.75)
		"xp_roll":
			# XP çubuğu dolarken tok mekanik sayaç tıkı (arcade bipi değil)
			var b := _buf(0.04)
			_tone(b, 0.0, 0.72, 230.0, 120.0, 0.008, 0.0005, 0.009, 0.25, 0.0)
			_noise(b, rng, 0.0, 0.65, 0.0004, 0.0045, 2900.0, 950.0)
			return _finish(b, 0.30, 1.6)
		"xp_level_up":
			# Seviye atlama (çan/arpej YOK): çift mekanik sürgü kilidi + kısa koyu nefes yükselişi + tek ağır sub/bas darbesi
			var b := _buf(1.85)
			# Çift mekanik mandal/sürgü oturması (0.00 ve 0.055 sn)
			_noise(b, rng, 0.0, 0.72, 0.0005, 0.012, 3400.0, 1100.0)
			_tone(b, 0.0, 0.50, 195.0, 110.0, 0.018, 0.001, 0.028, 0.28, 0.10)
			_noise(b, rng, 0.055, 0.65, 0.0005, 0.010, 4000.0, 1400.0)
			_tone(b, 0.055, 0.45, 240.0, 140.0, 0.016, 0.001, 0.024, 0.22, 0.08)
			# Kısa koyu yükselme (0.05 -> 0.16 sn)
			_tone(b, 0.05, 0.36, 52.0, 108.0, 0.09, 0.07, 0.07, 0.45, 0.22)
			_noise(b, rng, 0.05, 0.32, 0.08, 0.06, 900.0, 140.0)
			# Tek ağır rütbe darbesi + koyu sabit güç tabanı (0.16 sn, melodi/çan yok)
			_tone(b, 0.16, 1.0, 138.0, 42.0, 0.07, 0.002, 0.42, 0.40, 0.18)
			_noise(b, rng, 0.16, 0.80, 0.001, 0.075, 1900.0, 160.0, 260.0)
			_tone(b, 0.17, 0.58, 65.4, 65.4, 0.0, 0.035, 0.72, 0.55, 0.30)      # C2 koyu bas gövde
			_tone(b, 0.17, 0.36, 65.9, 65.9, 0.0, 0.04, 0.68, 0.48, 0.24)       # detune ağırlık
			_tone(b, 0.18, 0.34, 98.0, 98.0, 0.0, 0.045, 0.58, 0.38, 0.16)      # G2 (alçak beşli güç)
			_lowpass_inplace(b, 1550.0)
			return _finish(b, 0.68, 2.55)
		"kill_card_pop":
			# Kill kartı çıkışı: kısa taktik kart kayması + ince cam tınısı
			var b := _buf(0.16)
			_noise(b, rng, 0.0, 0.45, 0.012, 0.032, 3400.0, 900.0, 1400.0)
			_tone(b, 0.015, 0.55, 1180.0, 620.0, 0.045, 0.002, 0.032, 0.18, 0.06)
			return _finish(b, 0.46, 1.0)
		"kill_card_write":
			# Kill kartı el yazısı: cam yüzeyde kalem/uç çizik dokusu
			var b := _buf(0.38)
			_noise(b, rng, 0.0, 0.85, 0.025, 0.14, 3200.0, 1450.0)
			# Harf hareketi gibi kesikli organik kalem baskısı
			for i in b.size():
				var t := float(i) / RATE
				var pulse := 0.52 + 0.48 * sin(t * 48.0)
				b[i] *= pulse
			return _finish(b, 0.34, 1.0)
		"kill_card_settle":
			# Kill kartı alt ortaya yerleşmesi: yumuşak taktik oturma tıkı
			var b := _buf(0.12)
			_tone(b, 0.0, 0.65, 520.0, 240.0, 0.045, 0.002, 0.032, 0.12, 0.0)
			_noise(b, rng, 0.0, 0.28, 0.002, 0.014, 2400.0, 700.0)
			return _finish(b, 0.40, 1.0)
	push_warning("Sfx: bilinmeyen ses '%s'" % sound)
	return _buf(0.05)


# ─────────────────────────────────────────────
#  Sentez yapı taşları
# ─────────────────────────────────────────────

static func _buf(seconds: float) -> PackedFloat32Array:
	var b := PackedFloat32Array()
	b.resize(int(seconds * RATE))
	return b


## Tek kutuplu filtre katsayısı (kesim frekansı → karışım oranı)
static func _coef(fc: float) -> float:
	return 1.0 - exp(-TAU * fc / RATE)


## Filtreli gürültü katmanı: `start` sn'de başlar, `attack` sn'de yükselir, `tau` ile üstel söner.
## lp/hp = alçak/yüksek geçiren kesim (0 = yok); lp_end > 0 ise alçak geçiren kesim lp'den lp_end'e kapanır (patlama gövdesi).
static func _noise(b: PackedFloat32Array, rng: RandomNumberGenerator, start: float, amp: float, attack: float,
		tau: float, lp: float, hp: float, lp_end: float = -1.0) -> void:
	var i0 := int(start * RATE)
	var i1 := mini(b.size(), i0 + int(tau * 7.0 * RATE) + int(attack * RATE))
	var a_hp := _coef(hp) if hp > 0.0 else 0.0
	# Alçak geçiren beyaz gürültünün gücünü düşürür → katmanlar dengeli kalsın diye telafi kazancı
	var gain := 1.0
	if lp > 0.0:
		var a := _coef(lp)
		gain = minf(sqrt((2.0 - a) / a), 6.0)
	var y_lp := 0.0
	var y_hp := 0.0
	for i in range(i0, i1):
		var t := float(i - i0) / RATE
		var x := rng.randf() * 2.0 - 1.0
		if lp > 0.0:
			var fc := lp if lp_end < 0.0 else lp_end + (lp - lp_end) * exp(-t / maxf(tau, 0.001))
			y_lp += _coef(fc) * (x - y_lp)
			x = y_lp * gain
		if hp > 0.0:
			y_hp += a_hp * (x - y_hp)
			x -= y_hp
		var env := exp(-maxf(t - attack, 0.0) / tau) * (minf(t / attack, 1.0) if attack > 0.0 else 1.0)
		b[i] += x * env * amp


## Sinüs katmanı: f0'dan f1'e `sweep_tau` ile üstel kayan frekans (f1 <= 0 → sabit), attack + üstel sönüm,
## h2/h3 = 2. ve 3. harmonik payı (çan/bip tınısı)
static func _tone(b: PackedFloat32Array, start: float, amp: float, f0: float, f1: float, sweep_tau: float,
		attack: float, tau: float, h2: float = 0.0, h3: float = 0.0) -> void:
	var i0 := int(start * RATE)
	var i1 := mini(b.size(), i0 + int(tau * 7.0 * RATE) + int(attack * RATE))
	var phase := 0.0
	for i in range(i0, i1):
		var t := float(i - i0) / RATE
		var f := f0 if (f1 <= 0.0 or sweep_tau <= 0.0) else f1 + (f0 - f1) * exp(-t / sweep_tau)
		phase += TAU * f / RATE
		var s := sin(phase) + h2 * sin(2.0 * phase) + h3 * sin(3.0 * phase)
		var env := exp(-maxf(t - attack, 0.0) / tau) * (minf(t / attack, 1.0) if attack > 0.0 else 1.0)
		b[i] += s * env * amp


## Tek kutuplu alçak geçiren filtre (sentez çıkışını koyulaştırır, dijital tizliği keser)
static func _lowpass_inplace(b: PackedFloat32Array, cutoff: float) -> void:
	var a := _coef(cutoff)
	var y := 0.0
	for i in b.size():
		y += a * (b[i] - y)
		b[i] = y


## Yumuşak doyum (tanh — atışa "yumruk" verir) + tepe normalizasyonu + son 5 ms'de kısma (tık olmasın)
static func _finish(b: PackedFloat32Array, peak: float, drive: float) -> PackedFloat32Array:
	var norm := tanh(drive)
	var mx := 0.0
	for i in b.size():
		b[i] = tanh(b[i] * drive) / norm
		mx = maxf(mx, absf(b[i]))
	var k := peak / mx if mx > 0.0 else 1.0
	var fade := int(0.005 * RATE)
	var n := b.size()
	for i in n:
		var f := minf(1.0, float(n - 1 - i) / fade)
		b[i] *= k * f
	return b


static func _to_wav(b: PackedFloat32Array) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(b.size() * 2)
	for i in b.size():
		data.encode_s16(i * 2, int(clampf(b[i], -1.0, 1.0) * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = data
	return w
