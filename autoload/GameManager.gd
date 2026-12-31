## GameManager.gd
## Oyun durumunu, sahne geçişlerini, spawn'ı ve kart/kapı mekaniğini yönetir. (3D)

extends Node

signal game_started
signal game_ended(winning_team: int)
signal local_player_spawned(player: Node)
signal card_picked_up(carrier_peer_id: int, carrier_pos: Vector3, carrier_team_id: int)
signal card_dropped(drop_pos: Vector3, carrier_team_id: int)
## method = öldüren hasarın kaynağı (Player.DAMAGE_*: 0 mermi, 1 patlama/tuzak, 2 bıçak, 3 arkadan bıçak)
signal kill_happened(killer_peer_id: int, victim_peer_id: int, method: int)
signal xp_gained(amount: int, reason: String)  # yerel oyuncu XP kazandı (HUD "+100 XP")
signal door_unlock_changed(ratio: float, team_id: int)  # kapı kilidi ilerlemesi + kilidi açan takım (-1 yok) (Door.gd + HUD)
signal cards_changed  # kart alındı / düştü / doğdu (HUD + Minimap)
## ısınma: kaç oyuncu yüklendi (HUD hedef çipi); countdown >= 0 → herkes hazır, maç bu kadar sn sonra başlıyor
signal warmup_status(loaded: int, total: int, seconds_left: int, countdown: int)

## ─── Kapı kilidi ───
## Kart taşıyıcısı çıkış terminalinde (E, TERMINAL_RANGE) DOOR_UNLOCK_TIME sn çalışırsa kazanır; kart taşıyan takım
## arkadaşlarının hepsi çemberde (DOOR_UNLOCK_RADIUS) olmalı. Çalışan oyuncu hareket/ateş ederse de sıfırlanır.
## Çıkar / ölür / kartı düşürürse ilerleme SIFIRLANIR. Host hesaplar (_update_door_unlock), _door_unlock_rpc ile yayar.
const DOOR_UNLOCK_TIME := 5.0
const DOOR_UNLOCK_TIME_DM := 3.5
const DOOR_UNLOCK_RADIUS := 3.0
const TERMINAL_RANGE := 2.0            # E bu mesafeden çalışır (m)
const TERMINAL_HOST_TOLERANCE := 0.8   # host doğrulaması: gecikmeli konum payı
const TERMINAL_START_RATIO := 0.001
const DOOR_SYNC_INTERVAL := 0.1
const TIMER_SYNC_INTERVAL := 5.0
var match_time_left: float = -1.0      # tüm peer'larda: süreli maçta kalan sn, değilse -1 (HUD okur)
var end_reason: String = ""            # "time" = süre doldu, "card" = kapı açıldı, "" = diğer
var winning_peer_id: int = -1          # Kartlı Ölüm Maçı'nda kapıyı açarak (veya tek kalarak) kazanan peer
var _timer_sync_left := 0.0            # host
var door_unlock := 0.0                # 0..1 (tüm peer'larda, host'tan gelir)
var _unlock_peer := -1                # terminalde çalışan oyuncu (her mod, tüm peer'lar; -1 yok)
var _terminal_peer := -1              # sadece host: terminali kullanan (request_terminal)
var _door_sync_timer := 0.0

## ─── XP (kalıcı profil — PlayerProfile) ───
## Her peer KENDİ XP'sini, zaten herkese yayılan olaylardan yerelde hesaplar (kill/kart RPC'leri, maç sonu).
## Profil yerel olduğu için ek ağ trafiği yok. Steam sürümünde sunucu doğrulaması gerekecek (bkz docs/PROJE_GECMISI.md).
const PROFILE := preload("res://scenes/profile/PlayerProfile.gd")
## Yükleme perdesi (açılış Main.gd, karakter seçimi, harita/migration). Perde, sahnenin ilk ağır kareleri
## (gölgelendirici derleme, SubViewport önizlemeleri) geçene kadar bu kadar kare daha açık kalır.
const LOADING := preload("res://scenes/ui/LoadingScreen.gd")
const CHAR_SELECT_SETTLE_FRAMES := 6
const MAP_SETTLE_FRAMES := 6
const CHAR_PREP_LOADING_TIME := 1.6   # karakter seçimi sonrası "Karakterler hazırlanıyor" yükleme perdesi (sn)
const XP_KILL := 100
const XP_CARRIER_KILL_BONUS := 150    # kart taşıyıcısını öldürmek
# Bıçak bonusları XP_KILL'in ÜSTÜNE eklenir. Normal silah modu: toplam 200 (önden) / 300 (arkadan)
const XP_KNIFE_BONUS := 100
const XP_BACKSTAB_BONUS := 200
# SADECE BIÇAK modu: herkes bıçaklı, bonus küçük (toplam 140 / 180)
const XP_KNIFE_BONUS_KNIFE_MODE := 40
const XP_BACKSTAB_BONUS_KNIFE_MODE := 80
# Bot bulunan maçta kazanılan TÜM maç içi/sonu XP bot zorluğuna göre kısılır (görev ödülleri hariç)
const BOT_XP_MULT := {"easy": 0.25, "medium": 0.4, "hard": 0.6}
const KILL_KNIFE := 2                 # = Player.DAMAGE_MELEE
const KILL_BACKSTAB := 3              # = Player.DAMAGE_BACKSTAB
const KILL_SPECIAL := 4               # = Player.DAMAGE_SPECIAL
const XP_CARD_PICKUP := 150
const XP_CARRY := 25                  # kart sendeyken her XP_CARRY_INTERVAL
const XP_CARRY_INTERVAL := 10.0
const XP_SURVIVE := 10                # hayattayken her XP_SURVIVE_INTERVAL
const XP_SURVIVE_INTERVAL := 15.0
const XP_HEAL_ALLY := 75              # Medic takım arkadaşını iyileştirdi (PowerupManager)
const XP_POWERUP := 25                # yerden güç aldı (PowerupManager)
const XP_TRAP_RESCUE := 75            # tuzaktaki takım arkadaşını kurtardı (PowerupManager)
const XP_MATCH := 100                 # maçı bitirdi
const XP_WIN := 300                   # kazanan takım
const XP_DM_MVP_1 := 300              # Deathmatch 1. MVP
const XP_DM_MVP_2 := 200              # Deathmatch 2. MVP
const XP_DM_MVP_3 := 150              # Deathmatch 3. MVP (ve eşitlikteki MVP'ler)
const RETURN_TO_LOBBY_DELAY := 9.0    # maç bitince lobiye otomatik dönüş (HUD oyun sonu XP animasyonu + bekleme)
## ─── Yükleme bekleme + ISINMA (CS tarzı) ───
## Herkes haritayı yükleyip kendi oyuncusunu doğurunca host'a bildirir (_peer_loaded) ve perdesi kalkar: yüklenen oyuncu
## haritada serbestçe dolaşır (ısınma — hasar yok, kart/kapı/güç yok, XP yok; HUD hedef çipi "n/N oyuncu hazır · süre").
## HERKES yüklenince ısınma hemen bitmez: MATCH_COUNTDOWN sn geri sayım (herkes hazırlansın), sonra _match_go_rpc ile aynı
## anda başlar: herkes kendi spawn'ına ışınlanır (can/mermi/dayanıklılık dolu).
## LOAD_WAIT_MAX sn sonunda yüklenemeyenler atılır, geri sayım kalanlarla başlar.
const LOAD_WAIT_MAX := 120.0
const LOAD_STATUS_INTERVAL := 0.5
const MATCH_COUNTDOWN := 10.0
var _countdown_left := -1.0           # host: < 0 = geri sayım başlamadı
var match_live := false               # tüm peer'larda: maç gerçekten başladı mı (Player/PowerupManager okur)
var is_benchmark := false             # Benchmark.gd: true iken XP ve profil istatistiği (terk dahil) kaydedilmez
var menu_notice := ""                 # ana menüde gösterilecek tek seferlik mesaj (yükleme süresi aşımıyla atılma)
var _local_loaded := false
var _expected_loaders: Array = []     # host: maç başında odadaki peer'lar
var _loaded_peers: Dictionary = {}    # host: yüklenmiş peer'lar
var _load_wait_left := 0.0            # host
var _load_status_timer := 0.0         # host

var match_xp := 0                     # bu maçta kazanılan (oyun sonu ekranı)
var match_xp_breakdown: Array[Dictionary] = []   # [{reason, amount, count}] — oyun sonunda kalem kalem gösterilir
var match_start_xp := 0               # maç başındaki harcanabilir profil XP'si (oyun sonu sayaç animasyonu)
var match_start_total_xp := 0         # maç başındaki toplam XP (seviye çubuğu animasyonu)
var _match_xp_snapshot_taken := false
var _xp_survive_timer := 0.0
var _xp_carry_timer := 0.0
var _match_xp_closed := false
## İstatistik (profil → İSTATİSTİK sekmesi): maç başına TEK kayıt. XP bayrağıyla aynı yerlerde sıfırlanır,
## restore_from_migration SIFIRLAMAZ (aynı maç sürüyor).
const MATCH_STATS := preload("res://scenes/profile/MatchStats.gd")
var _match_stats_recorded := false
## Görev olay toplayıcı: maç içi olayları biriktirir, yalnızca normal maç sonunda işler.
const EVENT_COLLECTOR := preload("res://scenes/profile/MatchEventCollector.gd")
const BACKEND := preload("res://scenes/profile/BackendClient.gd")
var last_match_quest_deltas: Array[Dictionary] = []

enum State { MENU, LOBBY, CHARACTER_SELECT, IN_GAME, ENDED }

var state: State = State.MENU
var _session_gen: int = 0  # menüye dönüş/yeni maçta artar — eski await'leri iptal eder
var player_scene: PackedScene = null
var map_scene: PackedScene = null
var char_select_scene: PackedScene = null
var card_scene: PackedScene = null
var door_scene: PackedScene = null
var _char_select_layer: CanvasLayer = null
var _map_root_orig_name: String = ""

## ─── Karakter seçimi süre sınırı ───
## Host sayar, her saniye herkese yollar. Süre dolunca seçmeyen insandan verilen karakteri KENDİSİ seçmesi istenir
## (profil yükseltmeleri de gelsin diye); CHAR_FORCE_GRACE sn içinde cevap yoksa host yükseltmesiz atar.
const CHAR_SELECT_TIME := 40.0
const CHAR_FORCE_GRACE := 3.0
var char_select_time_left := -1.0       # tüm peer'larda (CharacterSelect okur), < 0 = sayaç yok
var char_select_locked := false         # host: maça geçiş ilan edildi → yeni seçim / ikinci ilan yok
var _char_sync_left := 0.0              # host
var _char_grace_left := -1.0            # host
var _forced_picks: Dictionary = {}      # host: peer_id -> süre dolunca istenen karakter

## peer_id -> Player node referansı
var active_players: Dictionary = {}

## Kart durumu
var cards: Dictionary = {}   # card_id:int -> Card node (tüm peer'larda; Card.carrier_peer = taşıyan peer, -1 yerde)
var door_instance: Node = null
var _unlock_team := -1       # kilidi açılan takım (host hesaplar, herkese _door_unlock_rpc ile gider)

## Kişisel istatistikler: peer_id -> {kills, deaths}
var player_stats: Dictionary = {}

## Migration: restore sırasında kullanılacak geçici pozisyonlar
var _pending_card_positions := PackedVector3Array()
var _pending_door_pos: Vector3 = Vector3.ZERO
var broken_props: Array = []             # patlamış variller (Breakables: mesh adları) — migration'da taşınır
var _pending_positions: Dictionary = {}  # oyuncu adı → son konum (migration)
var _migrated_stats: Dictionary = {}     # oyuncu adı → {kills, deaths} (migration)

## ─── Botlar (SADECE host simüle eder) ───
## Bot id'leri gerçek ENet peer DEĞİL (NetworkManager.BOT_ID_BASE + n) → bot id'sine ASLA rpc_id atılmaz,
## bot düğümlerinin yetkisi 1 (host). Bot yoksa aşağıdaki dalların hiçbiri çalışmaz (botsuz maç birebir aynı).
## Scriptler çalışma anında yüklenir (preload değil): bot scriptinde hata olsa bile autoload ayrıştırılır, botsuz maç etkilenmez.
const BOT_NAV_PATH := "res://scenes/bots/BotNav.gd"
const BOT_BRAIN_PATH := "res://scenes/bots/BotBrain.gd"
var _bot_nav: RefCounted = null          # host: harita başına bir kez kurulur (grid yoksa null → BotBrain düz çizgi)


func _ready() -> void:
	player_scene      = preload("res://scenes/player/Player.tscn")
	map_scene         = preload("res://scenes/world/Map.tscn")
	char_select_scene = preload("res://scenes/ui/CharacterSelect.tscn")
	card_scene        = preload("res://scenes/world/Card.tscn")
	door_scene        = preload("res://scenes/world/Door.tscn")
	TeamManager.team_won.connect(_on_team_won)


# ─────────────────────────────────────────────
# Oyun Başlatma
# ─────────────────────────────────────────────

func start_game() -> void:
	if not NetworkManager.is_host():
		return
	if NetworkManager.has_unassigned_players():
		push_warning("Maç başlatılmadı: takım seçmemiş oyuncu var")
		return
	_start_game_rpc.rpc()


@rpc("authority", "call_local", "reliable")
func _start_game_rpc() -> void:
	var gen := _session_gen
	_cleanup_char_select_overlay()
	state = State.CHARACTER_SELECT
	active_players.clear()
	cards.clear()
	door_instance = null
	door_unlock = 0.0
	_unlock_team = -1
	player_stats.clear()
	_bot_nav = null
	match_live = false
	_local_loaded = false
	_reset_previous_match()   # harita yüklenmeden ÖNCE, her peer'da (Breakables _ready'de broken_props okur)
	# Harita doğrudan karakter seçiminden önce yüklenir → operatör seçimi gerçek harita içinde yapılır ve seçim bitince
	# ikinci bir harita yükleme ekranı girmeden doğrudan ısınma/maç başlar.
	var map_title := String(NetworkManager.get_map_info().get("name", "Operatörler hazırlanıyor"))
	LOADING.open(get_tree(), "YÜKLENİYOR", map_title)
	await get_tree().process_frame   # perde çizilsin
	await get_tree().process_frame
	if gen != _session_gen or state != State.CHARACTER_SELECT:
		return
	get_tree().change_scene_to_packed(_get_map_scene())
	await get_tree().process_frame
	if gen != _session_gen or state != State.CHARACTER_SELECT:
		return
	var scene := get_tree().current_scene
	if scene != null:
		_set_scene_hud_hidden(scene, true)
	await get_tree().process_frame
	await _wait_map_ready()
	if gen != _session_gen or state != State.CHARACTER_SELECT:
		return
	scene = get_tree().current_scene
	if scene == null:
		return
	_set_scene_hud_hidden(scene, true)
	_map_root_orig_name = String(scene.name)
	scene.name = "CharacterSelectStage"
	var layer := CanvasLayer.new()
	layer.name = "CharacterSelectLayer"
	layer.layer = 10
	scene.add_child(layer)
	var cs_ui: Node = char_select_scene.instantiate()
	layer.add_child(cs_ui)
	_char_select_layer = layer
	LOADING.close(get_tree(), CHAR_SELECT_SETTLE_FRAMES)
	if NetworkManager.is_host() and not char_select_locked:
		char_select_time_left = CHAR_SELECT_TIME   # süre host'un ekranı açılınca başlar
		_char_sync_left = 0.0


## Önceki maçtan (bitiş / migration sonrası lobi) kalmış olabilecek durum. Migration'da ÇAĞRILMAZ:
## restore_from_migration skoru, broken_props'u ve konumları anlık görüntüden taşır.
func _reset_previous_match() -> void:
	TeamManager.reset()
	broken_props.clear()
	match_time_left = -1.0
	end_reason = ""
	winning_peer_id = -1
	_unlock_peer = -1
	_terminal_peer = -1
	_door_sync_timer = 0.0
	_reset_match_xp(false)
	_match_stats_recorded = false
	last_match_quest_deltas.clear()
	_pending_positions.clear()      # geri dönmeyen oyuncunun eski konumu yeni maçta kullanılmasın
	_pending_card_positions = PackedVector3Array()
	_migrated_stats.clear()
	char_select_locked = false
	reset_char_select_timer()


func reset_char_select_timer() -> void:
	char_select_time_left = -1.0
	_char_grace_left = -1.0
	_forced_picks.clear()


## Karakter seçimindeyken oda sahibi değişti: maç henüz yok, herkes lobiye döner (NetworkManager çağırır)
func abort_char_select_to_lobby() -> void:
	reset_char_select_timer()
	_cleanup_char_select_overlay()
	state = State.LOBBY
	get_tree().change_scene_to_file.call_deferred("res://scenes/ui/Lobby.tscn")


func _process_char_select(delta: float) -> void:
	if char_select_time_left < 0.0:
		return
	char_select_time_left = maxf(char_select_time_left - delta, 0.0)
	if not NetworkManager.is_host() or char_select_locked:
		return
	if _char_grace_left >= 0.0:
		_char_grace_left -= delta
		if _char_grace_left <= 0.0:
			_assign_missing_characters()
		return
	if char_select_time_left <= 0.0:
		_force_character_picks()
		return
	_char_sync_left -= delta
	if _char_sync_left <= 0.0:
		_char_sync_left = 1.0
		if multiplayer.get_peers().size() > 0:
			_char_time_rpc.rpc(char_select_time_left)


@rpc("authority", "call_remote", "reliable")
func _char_time_rpc(seconds_left: float) -> void:
	if state == State.CHARACTER_SELECT:
		char_select_time_left = seconds_left


## Karakteri henüz olmayan, takımdaki insan oyuncular
func _players_without_character() -> Array[int]:
	var out: Array[int] = []
	for pid: int in NetworkManager.players:
		var p: Dictionary = NetworkManager.players[pid]
		if NetworkManager.is_bot(pid) or int(p.get("team_id", -1)) < 0:
			continue
		if String(p.get("character", "")).is_empty():
			out.append(pid)
	return out


## Takımında boş rastgele karakter. `reserved`: aynı turda başkasına ayrılanlar (peer_id -> karakter). Ölüm maçında kilit yok.
func _random_free_character(peer_id: int, reserved: Dictionary) -> String:
	var all := PROFILE.CHARACTERS
	if is_deathmatch():
		return all[randi() % all.size()]
	var team := _team_of(peer_id)
	var taken: Array[String] = []
	for pid: int in NetworkManager.players:
		if pid == peer_id or NetworkManager.is_bot(pid) or _team_of(pid) != team:
			continue
		var c := String(NetworkManager.players[pid].get("character", ""))
		if c.is_empty():
			c = String(reserved.get(pid, ""))
		if not c.is_empty():
			taken.append(c)
	var free: Array[String] = []
	for c: String in all:
		if not taken.has(c):
			free.append(c)
	if free.is_empty():
		return all[randi() % all.size()]
	return free[randi() % free.size()]


## Host: süre doldu → seçmeyenlerden karakteri kendilerinin seçmesini iste
func _force_character_picks() -> void:
	var pending := _players_without_character()
	if pending.is_empty():
		check_all_characters_selected()
		return
	var picks: Dictionary = {}
	for pid: int in pending:
		picks[pid] = _random_free_character(pid, picks)
	_forced_picks = picks.duplicate()
	_char_grace_left = CHAR_FORCE_GRACE
	if multiplayer.get_peers().size() > 0:
		_char_time_rpc.rpc(0.0)
	for pid: int in pending:
		if pid != 1 and multiplayer.get_peers().has(pid):
			_force_select_rpc.rpc_id(pid, picks[pid])
	# Host en son: seçimi son eksikse maça geçiş hemen tetiklenir
	if picks.has(1):
		_select_forced_character(picks[1])


@rpc("authority", "reliable")
func _force_select_rpc(char_name: String) -> void:
	if state == State.CHARACTER_SELECT:
		_select_forced_character(char_name)


## Yerel oyuncu adına seçim. Ekran açıksa normal ONAYLA yolu (takla dahil), henüz yükleniyorsa doğrudan istek.
func _select_forced_character(char_name: String) -> void:
	var me: Dictionary = NetworkManager.players.get(NetworkManager.get_local_id(), {})
	if not String(me.get("character", "")).is_empty():
		return  # kendi seçimi süreyle aynı anda ulaşmış
	if _char_select_layer != null and is_instance_valid(_char_select_layer):
		for ch in _char_select_layer.get_children():
			if ch.has_method("force_pick"):
				ch.call("force_pick", char_name)
				return
	NetworkManager.request_select_character(char_name)


## Host: cevap vermeyenlere yükseltmesiz ata (lobiden gelen güç ağacı korunur)
func _assign_missing_characters() -> void:
	_char_grace_left = CHAR_FORCE_GRACE   # bir atama reddedilirse tekrar dene
	var picks := _forced_picks.duplicate()
	for pid: int in _players_without_character():
		var pick := _random_free_character(pid, {})
		var wanted := String(picks.get(pid, ""))
		if not wanted.is_empty() and _is_character_free(pid, wanted):
			pick = wanted
		var powers: Dictionary = NetworkManager.players[pid].get("powers", {})
		NetworkManager._apply_character_selection(pid, pick, {}, powers)
	check_all_characters_selected()


func _is_character_free(peer_id: int, char_name: String) -> bool:
	if is_deathmatch():
		return true
	var team := _team_of(peer_id)
	for pid: int in NetworkManager.players:
		if pid == peer_id or NetworkManager.is_bot(pid) or _team_of(pid) != team:
			continue
		if String(NetworkManager.players[pid].get("character", "")) == char_name:
			return false
	return true


func _cleanup_char_select_overlay() -> void:
	if get_tree() != null and get_tree().root != null:
		get_tree().root.disable_3d = false
	if _char_select_layer != null and is_instance_valid(_char_select_layer):
		for ch in _char_select_layer.get_children():
			if ch.has_method("teardown_stage"):
				ch.call("teardown_stage")
		if _char_select_layer.get_parent() != null:
			_char_select_layer.get_parent().remove_child(_char_select_layer)
		_char_select_layer.queue_free()
	_char_select_layer = null
	var cs := get_tree().current_scene
	if cs != null and not _map_root_orig_name.is_empty():
		cs.name = _map_root_orig_name
	_map_root_orig_name = ""


func _set_scene_hud_hidden(scene: Node, hidden: bool) -> void:
	if scene == null:
		return
	var hud := scene.get_node_or_null("HUD")
	if hud == null:
		return
	if hud.has_method("set_char_select_hidden"):
		hud.call("set_char_select_hidden", hidden)
	elif "visible" in hud:
		hud.set("visible", not hidden)


## Tüm oyuncular karakter seçimini tamamladığında host tarafından çağrılır
func check_all_characters_selected() -> void:
	if not NetworkManager.is_host():
		return
	if state != State.CHARACTER_SELECT or char_select_locked:
		return  # locked: host'un takla beklemesinde state hâlâ CHARACTER_SELECT — ikinci ilan olmasın
	var has_bots := false
	for pid: int in NetworkManager.players:
		var p: Dictionary = NetworkManager.players[pid]
		if NetworkManager.is_bot(pid):
			has_bots = true
			continue  # botun karakterini host aşağıda atar, seçim beklenmez
		if p.get("team_id", -1) < 0:
			continue  # takım seçmemiş (spectator)
		if (p.get("character", "") as String).is_empty():
			return
	if has_bots:
		# İnsanlar seçti → botlara takımlarındaki boş karakterlerden rastgele (liste yayını _begin_actual_game_rpc'den önce gider)
		NetworkManager.assign_bot_characters()
	char_select_locked = true
	reset_char_select_timer()
	_begin_actual_game_rpc.rpc()


@rpc("authority", "call_local", "reliable")
func _begin_actual_game_rpc() -> void:
	var gen := _session_gen
	reset_char_select_timer()
	# Onaylanan karakterin geriye takla (BackFlip) animasyonu bitmeden yükleme ekranına geçme
	if _char_select_layer != null and is_instance_valid(_char_select_layer):
		for ch in _char_select_layer.get_children():
			if ch.has_method("wait_confirm_anim"):
				await ch.call("wait_confirm_anim")
				break
	if gen != _session_gen or state == State.LOBBY or state == State.MENU:
		return  # takla sürerken menüye / lobiye dönüldü

	# Takla bitti → haritaya geçmeden önce 1-2 saniyelik "Karakterler hazırlanıyor" yükleme perdesi göster
	var map_title := String(NetworkManager.get_map_info().get("name", ""))
	var prep_start := Time.get_ticks_msec() / 1000.0
	if not is_benchmark:
		LOADING.open(get_tree(), "KARAKTERLER HAZIRLANIYOR", map_title)
		LOADING.set_progress(get_tree(), 0.08)
		await get_tree().process_frame
		await get_tree().process_frame
		if gen != _session_gen or state == State.LOBBY or state == State.MENU:
			LOADING.close(get_tree(), 0)
			return

	# Karakter seçim katmanını kaldır ve harita kök adını ("ImportedMap" / "Map") tüm peer'larda senkron geri yükle
	_cleanup_char_select_overlay()
	state = State.IN_GAME
	_reset_match_xp(true)
	_match_stats_recorded = false
	EVENT_COLLECTOR.abandon()
	last_match_quest_deltas.clear()
	door_unlock = 0.0
	match_live = false
	_local_loaded = false
	if NetworkManager.is_host():
		# Botlar "yüklendim" demez → bekleme listesine girmez (yoksa maç LOAD_WAIT_MAX'a kadar başlamazdı)
		_expected_loaders = []
		for pid: int in NetworkManager.players.keys():
			if not NetworkManager.is_bot(pid):
				_expected_loaders.append(pid)
		_loaded_peers.clear()
		_load_wait_left = LOAD_WAIT_MAX
		_load_status_timer = 0.0
		_countdown_left = -1.0

	# Harita zaten karakter seçiminde yüklendiyse sahne değiştirilmez; doğrudan oyuncu/bot doğurulur.
	# (İzleyici veya doğrudan çağrı yedek yolu da korunur.)
	var scene := get_tree().current_scene
	var map_in_tree := scene != null and (scene.has_signal("map_ready") or scene.get_node_or_null("SpawnPoints") != null)
	var map_was_ready := map_in_tree and (not scene.has_signal("map_ready") or bool(scene.get("is_map_ready")))
	if not map_in_tree:
		LOADING.open(get_tree(), "KARAKTERLER HAZIRLANIYOR", "Harita hazırlanıyor")
		get_tree().change_scene_to_packed(_get_map_scene())
		await get_tree().process_frame
		await get_tree().process_frame
		await _wait_map_ready()
	elif not map_was_ready:
		LOADING.open(get_tree(), "KARAKTERLER HAZIRLANIYOR", "Harita hazırlanıyor")
		await _wait_map_ready()

	if gen != _session_gen or state != State.IN_GAME:
		return  # yüklerken atıldı / menüye dönüldü
	scene = get_tree().current_scene
	if scene != null:
		_set_scene_hud_hidden(scene, false)
		var cam_ctrl := scene.get_node_or_null("Camera3D") as Camera3D
		if cam_ctrl != null:
			cam_ctrl.make_current()
	_spawn_local_player()
	if NetworkManager.is_host():
		_spawn_bots()  # harita hazır (map_ready sonrası) → BotNav + bot oyuncular

	# Kısa hazırlık perdesini yumuşak ilerleme çubuğuyla tamamla (~1.6 sn)
	if not is_benchmark:
		while true:
			if gen != _session_gen or state != State.IN_GAME:
				return
			var elapsed := Time.get_ticks_msec() / 1000.0 - prep_start
			var ratio := clampf(elapsed / CHAR_PREP_LOADING_TIME, 0.08, 1.0)
			LOADING.set_progress(get_tree(), ratio)
			if elapsed >= CHAR_PREP_LOADING_TIME:
				break
			await get_tree().process_frame

	_local_loaded = true
	LOADING.close(get_tree(), MAP_SETTLE_FRAMES)
	if NetworkManager.is_host():
		_on_peer_loaded(1)
	else:
		_peer_loaded.rpc_id(1)


## Client → host: haritam yüklendi, oyuncum doğdu
@rpc("any_peer", "reliable")
func _peer_loaded() -> void:
	if NetworkManager.is_host():
		_on_peer_loaded(multiplayer.get_remote_sender_id())


func _on_peer_loaded(peer_id: int) -> void:
	if state != State.IN_GAME:
		return
	if match_live:
		_match_go_rpc.rpc_id(peer_id)  # maç başladıktan sonra yetişen (süre sınırında) — ona da başlat
		return
	_loaded_peers[peer_id] = true
	_send_load_status()
	_check_all_loaded()


## Host: beklenenlerden odada kalan herkes yüklendiyse geri sayımı başlat (yüklerken ayrılan beklenmez)
func _check_all_loaded() -> void:
	if not NetworkManager.is_host() or match_live or state != State.IN_GAME or _countdown_left >= 0.0:
		return
	for pid: int in _expected_loaders:
		if NetworkManager.players.has(pid) and not _loaded_peers.has(pid):
			return
	_start_countdown()


func _start_countdown() -> void:
	_countdown_left = MATCH_COUNTDOWN
	_load_status_timer = LOAD_STATUS_INTERVAL
	_send_load_status()


## Host: geri sayım bitti → maç herkeste aynı anda başlar
func _go_all() -> void:
	if multiplayer.get_peers().is_empty():
		_match_go_rpc()  # herkes ayrıldı — RPC'siz (bağlı peer yokken rpc hata verir)
	else:
		_match_go_rpc.rpc()


## Host her LOAD_STATUS_INTERVAL'de + her yüklenmede: n/N ve kalan süre → herkesin perdesi
func _send_load_status() -> void:
	var total := 0
	var loaded := 0
	for pid: int in _expected_loaders:
		if NetworkManager.players.has(pid):
			total += 1
			if _loaded_peers.has(pid):
				loaded += 1
	var countdown := ceili(_countdown_left) if _countdown_left >= 0.0 else -1
	if multiplayer.get_peers().is_empty():
		_load_status_rpc(loaded, total, ceili(_load_wait_left), countdown)
	else:
		_load_status_rpc.rpc(loaded, total, ceili(_load_wait_left), countdown)


@rpc("authority", "call_local", "unreliable_ordered")
func _load_status_rpc(loaded: int, total: int, seconds_left: int, countdown: int) -> void:
	if match_live or not _local_loaded:
		return  # kendi yüklemesi bitmeyenin perdesi "Harita hazırlanıyor" kalır
	warmup_status.emit(loaded, total, seconds_left, countdown)


## Süre doldu: yüklenemeyenleri at, maçı kalanlarla başlat
func _load_timeout() -> void:
	for pid: int in _expected_loaders:
		if pid == 1 or not NetworkManager.players.has(pid) or _loaded_peers.has(pid):
			continue
		if NetworkManager.is_bot(pid):
			continue  # gerçek peer değil — rpc_id atılamaz (zaten listeye girmez, güvenlik)
		var pname: String = NetworkManager.players[pid].get("name", "?")
		NetworkManager._chat_system("%s yüklemeyi zamanında bitiremedi, oyundan atıldı", [pname])
		# Client RPC'yi alınca kendi bağlantısını kapatır → host normal peer_disconnected alır. Tamamen donmuş client'ı
		# ENet zaman aşımı (NetworkManager._relax_timeout, 15-30 s) düşürür. Host'tan disconnect_peer YAPILMAZ:
		# kibar kesme donmuş peer'da "Unable to send packet" spamı, zorla kesme SceneMultiplayer'ı habersiz bırakıyordu.
		_kicked_from_match.rpc_id(pid, "Harita yüklemesi çok uzun sürdü — oyundan atıldın")
	_start_countdown()


## Host → yüklemeyi bitiremeyen client: menüye dön, sebebi ana menüde göster
@rpc("authority", "reliable")
func _kicked_from_match(reason: String) -> void:
	menu_notice = reason
	LOADING.close(get_tree(), 0)
	return_to_menu()


## Maç başlıyor (tüm peer'lar aynı anda): perde kapanır, başlangıç gücü, host kart/kapı
@rpc("authority", "call_local", "reliable")
func _match_go_rpc() -> void:
	if match_live or state != State.IN_GAME or not _local_loaded:
		return
	match_live = true
	if not is_benchmark:
		_begin_quest_match()
	LOADING.close(get_tree(), 0)  # zaman aşımı sınırında yetişen peer'ın perdesi hâlâ açık olabilir
	# Isınmadan maça: YALNIZCA HOST tüm aktif oyuncuları (insan + bot) spawn'ına ışınlar
	# (_apply_respawn yalnızca host yetkili — istemciler kendi kendine dirilemez/ışınlanamaz)
	if NetworkManager.is_host():
		for pid: int in active_players:
			var pl: Variant = active_players[pid]
			if pl == null or not is_instance_valid(pl):
				continue
			var pteam: int = NetworkManager.players.get(pid, {}).get("team_id", 0)
			var ppos := get_spawn_position(pid, pteam)
			pl.respawn(ppos)
	# Maç başı karaktere özel tek seferlik güç — Deathmatch'te başlangıç gücü verilmez
	var powerups := get_tree().current_scene.get_node_or_null("PowerupManager")
	if not is_deathmatch() and powerups and powerups.has_method("grant_starting_items"):
		powerups.grant_starting_items()
	if is_timed_match():
		match_time_left = float(NetworkManager.get_match_minutes()) * 60.0
		_timer_sync_left = TIMER_SYNC_INTERVAL
	else:
		match_time_left = -1.0
		if NetworkManager.is_host():
			_spawn_card_and_door()
	emit_signal("game_started")


## İçe aktarılan haritalar (ImportedMap) çarpışma + zemine oturtma için birkaç fizik karesi ister — spawn noktaları,
## kart/kapı ve oyuncu doğmadan önce `map_ready` beklenir. Labirent (Map.gd) bu sinyali taşımaz → beklemeden geçer.
func _wait_map_ready() -> void:
	var scene := get_tree().current_scene
	if scene and scene.has_signal("map_ready") and not bool(scene.get("is_map_ready")):
		await scene.map_ready


## Oda ayarlarında seçili harita (NetworkManager.MAPS) — yüklenemezse varsayılan Map.tscn
func _get_map_scene() -> PackedScene:
	var path: String = NetworkManager.get_map_info()["scene"]
	if ResourceLoader.exists(path):
		var scene := load(path) as PackedScene
		if scene:
			return scene
	return map_scene


func _spawn_local_player() -> void:
	var local_id := NetworkManager.get_local_id()
	var player_data: Dictionary = NetworkManager.players.get(local_id, {})
	var team_id: int = player_data.get("team_id", 0)
	var spawn_pos: Vector3 = get_spawn_position(local_id, team_id)
	# Host migration sonrası: kaldığın yerden devam (konum isimle saklanır — peer id'ler değişir)
	var my_name: String = player_data.get("name", "")
	if _pending_positions.has(my_name):
		spawn_pos = _pending_positions[my_name]
		_pending_positions.erase(my_name)

	var player: CharacterBody3D = player_scene.instantiate()
	player.name = "Player_%d" % local_id
	player.set_multiplayer_authority(local_id)
	get_tree().current_scene.add_child(player)
	var character: String = player_data.get("character", "Visioner")
	player.global_position = spawn_pos
	player.initialize(local_id, team_id, character)

	active_players[local_id] = player
	emit_signal("local_player_spawned", player)
	_notify_player_spawned.rpc(local_id, team_id, spawn_pos)
	# Mevcut oyuncuları talep et (migration / geç katılım için)
	if not NetworkManager.is_host():
		_request_active_players.rpc_id(1)


@rpc("any_peer", "call_local", "reliable")
func _notify_player_spawned(peer_id: int, team_id: int, pos: Vector3) -> void:
	var s := multiplayer.get_remote_sender_id()
	if s != 0 and s != 1 and s != peer_id:
		return
	if not NetworkManager.players.has(peer_id):
		return
	if peer_id == NetworkManager.get_local_id():
		return
	if active_players.has(peer_id):
		return
	var player: CharacterBody3D = player_scene.instantiate()
	player.name = "Player_%d" % peer_id
	# Bot gerçek peer değil → yetkilisi host (1). Geç katılan / migration client'ı da _request_active_players ile buradan geçer.
	player.set_multiplayer_authority(1 if NetworkManager.is_bot(peer_id) else peer_id)
	var character: String = NetworkManager.players.get(peer_id, {}).get("character", "Visioner")
	get_tree().current_scene.add_child(player)
	player.global_position = pos
	player.initialize(peer_id, team_id, character)
	active_players[peer_id] = player
	if match_live and not is_benchmark and NetworkManager.is_bot(peer_id):
		EVENT_COLLECTOR.mark_has_bots()


## Client, bağlandıktan sonra host'tan mevcut aktif oyuncuları (ve varsa kart/kapı objelerini) talep eder
@rpc("any_peer", "reliable")
func _request_active_players() -> void:
	if not NetworkManager.is_host():
		return
	var requester := multiplayer.get_remote_sender_id()
	if requester <= 0 or not NetworkManager.players.has(requester):
		return
	for pid in active_players:
		var p: Node = active_players[pid]
		if not is_instance_valid(p):
			continue
		var pteam: int = NetworkManager.players.get(pid, {}).get("team_id", 0)
		_notify_player_spawned.rpc_id(requester, pid, pteam, p.global_position)
	# Migration / geç yükleme sonrası kart ve kapı objelerini kaçıran client'a mevcut konumlarıyla gönder
	if not is_timed_match() and door_instance != null and is_instance_valid(door_instance):
		var cpos := PackedVector3Array()
		var cids := cards.keys()
		cids.sort()
		for cid: int in cids:
			var c: Variant = cards[cid]
			if c != null and is_instance_valid(c):
				cpos.append((c as Node3D).global_position)
		if not cpos.is_empty():
			_spawn_objects_rpc.rpc_id(requester, cpos, (door_instance as Node3D).global_position)


# ─────────────────────────────────────────────
# Botlar (host)
# ─────────────────────────────────────────────

## Host: harita hazırken (map_ready sonrası, yerel oyuncudan sonra) BotNav'ı kurar ve her bot için oyuncu doğurur.
## Bot düğümü insan oyuncuyla AYNI sahne/isim ("Player_<id>") → RPC yolları tüm peer'larda eşleşir; yetkilisi 1.
## Isınmada doğar; BotBrain match_live'ı kendisi okur (ısınmada ateş etmez / kart aramaz). _match_go_rpc spawn'a ışınlar.
func _spawn_bots() -> void:
	if not NetworkManager.is_host():
		return
	var ids: Array[int] = NetworkManager.get_bot_ids()
	if ids.is_empty():
		return
	_setup_bot_nav()
	var brain_script: Script = null
	if ResourceLoader.exists(BOT_BRAIN_PATH):
		brain_script = load(BOT_BRAIN_PATH) as Script
	if brain_script == null:
		push_warning("BotBrain.gd yüklenemedi — botlar hareketsiz doğacak")
	var scene := get_tree().current_scene
	for bot_id: int in ids:
		if active_players.has(bot_id):
			continue
		var data: Dictionary = NetworkManager.players.get(bot_id, {})
		var team_id: int = int(data.get("team_id", -1))
		if team_id < 0:
			continue
		var character: String = data.get("character", "")
		if character.is_empty():
			character = "Visioner"  # _notify_player_spawned ile aynı yedek
		var pos: Vector3 = get_spawn_position(bot_id, team_id)
		var player: CharacterBody3D = player_scene.instantiate()
		player.name = "Player_%d" % bot_id
		player.set_multiplayer_authority(1)
		scene.add_child(player)
		player.global_position = pos
		player.initialize(bot_id, team_id, character)
		active_players[bot_id] = player
		if brain_script:
			var brain: Node = brain_script.new()
			player.add_child(brain)
			brain.setup(player, _bot_nav)
		# Diğer peer'lar botu uzak oyuncu olarak doğurur (host'ta call_local active_players'ta olduğu için döner)
		if multiplayer.get_peers().size() > 0:
			_notify_player_spawned.rpc(bot_id, team_id, pos)


## Host: haritanın geçilebilirlik ızgarasından yol bulucu (harita başına bir kez). Grid yoksa/boşsa null.
func _setup_bot_nav() -> void:
	_bot_nav = null
	var scene := get_tree().current_scene
	if scene == null or not scene.has_method("get_nav_grid"):
		return
	var grid: Dictionary = scene.get_nav_grid()
	if grid.is_empty() or not ResourceLoader.exists(BOT_NAV_PATH):
		return
	var nav_script := load(BOT_NAV_PATH) as Script
	if nav_script == null:
		return
	var nav: RefCounted = nav_script.new()
	nav.build(grid)
	_bot_nav = nav


# ─────────────────────────────────────────────
# Kart + Kapı Spawn
# ─────────────────────────────────────────────

func _spawn_card_and_door() -> void:
	# Aday noktalar haritada (Map.tscn → CardPoints / DoorPoints Marker3D'leri) — labirent duvarına denk gelmesin diye
	# rastgele koordinat yerine editörde yerleştirilmiş noktalardan biri seçilir.
	# Adillik: bir takımın doğma noktasına çok yakın aday elenir (Çöl haritasında kapı sarı takımın dibinde çıkıyordu).
	# Hiç aday kalmazsa en uzak olanlar kullanılır (haritada her zaman bir kart/kapı olsun).
	var card_points := _fair_points(_get_marker_positions("CardPoints"), CARD_MIN_FROM_SPAWN)
	var door_points := _fair_points(_get_marker_positions("DoorPoints"), DOOR_MIN_FROM_SPAWN)
	var door_pos: Vector3 = door_points.pick_random() if not door_points.is_empty() else Vector3(-44.5, 0.0, -34.5)
	# Kart-kapı ayrımı: seçilen kapının hemen dibindeki kart adayları elenir (yeterli aday kalmazsa kademeli gevşetilir)
	var filtered_cards := _filter_away_from_door(card_points, door_pos, maxi(get_card_total(), 1))
	_spawn_objects_rpc.rpc(_pick_card_positions(filtered_cards, maxi(get_card_total(), 1)), door_pos)


const DOOR_MIN_FROM_SPAWN := 25.0   # kapı: hiçbir takımın spawn'ına bundan yakın olmasın (m)
const CARD_MIN_FROM_SPAWN := 15.0
const CARD_MIN_FROM_DOOR := 22.0    # kart: seçilen çıkış kapısına en az bu kadar uzak doğsun (m)
const CARD_MIN_SPACING := 15.0      # kartlar arası en az (m); yetmezse kademeli düşer


## Seçilen kapı konumuna çok yakın kart adaylarını eler; en az max(need * 2, 4) aday kalacak şekilde eşiği kademeli gevşetir
func _filter_away_from_door(candidates: Array[Vector3], door_pos: Vector3, need: int) -> Array[Vector3]:
	if candidates.size() <= need:
		return candidates
	var min_pool := mini(candidates.size(), maxi(need * 2, 4))
	var dist := CARD_MIN_FROM_DOOR
	while dist >= 6.0:
		var out: Array[Vector3] = []
		for p: Vector3 in candidates:
			if Vector2(p.x - door_pos.x, p.z - door_pos.z).length() >= dist:
				out.append(p)
		if out.size() >= min_pool:
			return out
		dist *= 0.75
	return candidates


## n kart noktası: aralık şartıyla rastgele; yetmezse aralığı %70'e düşür; aday n'den azsa aynı noktayı ±1.5 m ofsetle kullan
func _pick_card_positions(candidates: Array[Vector3], n: int) -> PackedVector3Array:
	var pool: Array[Vector3] = candidates.duplicate()
	pool.shuffle()
	var chosen := PackedVector3Array()
	if pool.is_empty():
		pool.append(Vector3.ZERO)
	var spacing := CARD_MIN_SPACING
	while chosen.size() < n and spacing >= 1.0 and chosen.size() < pool.size():
		for p: Vector3 in pool:
			if chosen.size() >= n:
				break
			var ok := true
			for c: Vector3 in chosen:
				if Vector2(p.x - c.x, p.z - c.z).length() < spacing:
					ok = false
					break
			if ok and not chosen.has(p):
				chosen.append(p)
		spacing *= 0.7
	# Hâlâ eksikse (aday < n): aynı noktaları ofsetle tekrar kullan
	var i := 0
	while chosen.size() < n:
		var base: Vector3 = pool[i % pool.size()]
		var off := Vector3(randf_range(-1.5, 1.5), 0.0, randf_range(-1.5, 1.5))
		chosen.append(base + off)
		i += 1
	return chosen

func _fair_points(points: Array[Vector3], min_dist: float) -> Array[Vector3]:
	var spawns: Array[Vector3] = []
	for t: int in TeamManager.spawn_points:
		for p: Vector3 in TeamManager.spawn_points[t]:
			spawns.append(p)
	if spawns.is_empty() or points.is_empty():
		return points
	var out: Array[Vector3] = []
	var best_d := -1.0
	var best: Array[Vector3] = []
	for p in points:
		var d := INF
		for s in spawns:
			d = minf(d, Vector2(p.x - s.x, p.z - s.z).length())
		if d >= min_dist:
			out.append(p)
		if d > best_d + 0.5:
			best_d = d
			best = [p]
		elif absf(d - best_d) <= 0.5:
			best.append(p)
	return out if not out.is_empty() else best


func _get_marker_positions(group_name: String) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var scene := get_tree().current_scene
	var root := scene.get_node_or_null(group_name)
	if root == null:
		# İçe aktarılan haritalar (ImportedMap): grup GLB'nin alt düğümünde
		root = scene.find_child(group_name, true, false)
	if root == null:
		push_warning("Haritada %s bulunamadı" % group_name)
		return out
	for child in root.get_children():
		# Labirent: Marker3D · GLB haritaları: düz Node3D (rehber: global_position kullan)
		if child is Node3D:
			out.append((child as Node3D).global_position)
	return out


@rpc("authority", "call_local", "reliable")
func _spawn_objects_rpc(card_positions: PackedVector3Array, door_pos: Vector3) -> void:
	for old_c in cards.values():
		if is_instance_valid(old_c):
			old_c.queue_free()
	cards.clear()
	if door_instance and is_instance_valid(door_instance):
		door_instance.queue_free()
		door_instance = null
	for i in card_positions.size():
		var card: Node = card_scene.instantiate()
		card.card_id = i
		card.carrier_peer = -1
		get_tree().current_scene.add_child(card)
		card.global_position = card_positions[i]
		cards[i] = card
	cards_changed.emit()

	var door: Node = door_scene.instantiate()
	get_tree().current_scene.add_child(door)
	door.global_position = door_pos
	door_instance = door


# ─────────────────────────────────────────────
# Kart Alınması
# ─────────────────────────────────────────────

@rpc("any_peer", "reliable")
func request_card_pickup(picker_peer_id: int, card_id: int) -> void:
	if not NetworkManager.is_host():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender != 0 and sender != picker_peer_id:
		return  # başkası adına alım yapılamaz
	handle_card_pickup(picker_peer_id, card_id)


const CARD_PICKUP_MAX_DIST := 3.0   # host doğrulaması: oyuncu-kart XZ mesafesi (m)

func handle_card_pickup(picker_peer_id: int, card_id: int) -> void:
	if not NetworkManager.is_host() or state != State.IN_GAME:
		return
	var card: Variant = cards.get(card_id)
	if card == null or not is_instance_valid(card) or int(card.carrier_peer) != -1:
		return  # kart yok / zaten taşınıyor
	var player: Variant = active_players.get(picker_peer_id)
	if player == null or not is_instance_valid(player) or player.is_dead:
		return
	var pp: Vector3 = (player as Node3D).global_position
	var cp: Vector3 = (card as Node3D).global_position
	if Vector2(pp.x - cp.x, pp.z - cp.z).length() > CARD_PICKUP_MAX_DIST:
		return
	var team_id: int = NetworkManager.players.get(picker_peer_id, {}).get("team_id", -1)
	_apply_card_pickup_rpc.rpc(card_id, picker_peer_id, pp, team_id)


@rpc("authority", "call_local", "reliable")
func _apply_card_pickup_rpc(card_id: int, carrier_peer_id: int, carrier_pos: Vector3, carrier_team_id: int) -> void:
	var card: Variant = cards.get(card_id)
	if card != null and is_instance_valid(card):
		card.carrier_peer = carrier_peer_id
		(card as Node3D).hide()
	var player: Node = active_players.get(carrier_peer_id)
	if player and is_instance_valid(player):
		player.pick_up_card()
	if carrier_peer_id == NetworkManager.get_local_id():
		gain_xp(XP_CARD_PICKUP, "Kart alındı")
		_xp_carry_timer = 0.0
		if match_live and not is_benchmark:
			EVENT_COLLECTOR.record_event("card_pickup", {})
	card_picked_up.emit(carrier_peer_id, carrier_pos, carrier_team_id)
	cards_changed.emit()


# ─────────────────────────────────────────────
# Kart Düşürülmesi
# ─────────────────────────────────────────────

const CARD_DROP_RING_RADIUS := 0.9   # çoklu kart düşerken halka yarıçapı (m)
const CARD_DROP_WALL_PULL := 0.3     # duvara çarpan konum duvardan bu kadar içeri çekilir (m)

## Host: oyuncunun TÜM kartlarını center çevresine halka şeklinde (üst üste binmeden) düşür
func _drop_cards_of(peer_id: int, center: Vector3) -> void:
	if not NetworkManager.is_host():
		return
	var ids := PackedInt32Array()
	for cid: int in cards:
		var cn: Variant = cards[cid]
		if cn != null and is_instance_valid(cn) and int(cn.carrier_peer) == peer_id:
			ids.append(cid)
	if ids.is_empty():
		return
	var n := ids.size()
	var team: int = NetworkManager.players.get(peer_id, {}).get("team_id", -1)
	# Işınlar oyuncu gövdelerine takılmasın
	var exclude: Array[RID] = []
	for p: Variant in active_players.values():
		if p != null and is_instance_valid(p) and p is CollisionObject3D:
			exclude.append((p as CollisionObject3D).get_rid())
	var space := get_tree().root.world_3d.direct_space_state
	var radius := CARD_DROP_RING_RADIUS
	if n > 1:
		radius = maxf(radius, 0.8 / (2.0 * sin(PI / n)))  # komşu mesafesi >= 0.8 m
	var positions := PackedVector3Array()
	for i in n:
		var pos := center
		if n > 1:
			var ang := TAU * float(i) / float(n)
			pos = center + Vector3(cos(ang), 0.0, sin(ang)) * radius
		# Duvar: merkezden (y+0.5) konuma ışın; çarparsa içeri çek
		var from := center + Vector3(0.0, 0.5, 0.0)
		var to := Vector3(pos.x, from.y, pos.z)
		if from.distance_to(to) > 0.01:
			var wq := PhysicsRayQueryParameters3D.create(from, to, 1)
			wq.exclude = exclude
			var wh := space.intersect_ray(wq)
			if not wh.is_empty():
				var hp: Vector3 = wh["position"]
				var back := (from - to).normalized()
				var pulled := hp + back * CARD_DROP_WALL_PULL
				if from.distance_to(pulled) > from.distance_to(hp):
					pulled = from  # çok yakın: merkezde bırak
				pos = Vector3(pulled.x, center.y, pulled.z)
		# Zemin: yukarıdan aşağı
		var gq := PhysicsRayQueryParameters3D.create(Vector3(pos.x, center.y + 1.0, pos.z), Vector3(pos.x, center.y - 4.0, pos.z), 1)
		gq.exclude = exclude
		var gh := space.intersect_ray(gq)
		pos.y = float(gh["position"].y) if not gh.is_empty() else center.y
		positions.append(pos)
	_apply_card_drop_rpc.rpc(ids, positions, team)


@rpc("authority", "call_local", "reliable")
func _apply_card_drop_rpc(card_ids: PackedInt32Array, positions: PackedVector3Array, carrier_team_id: int) -> void:
	var carriers: Array[int] = []
	for i in card_ids.size():
		var card: Variant = cards.get(card_ids[i])
		if card == null or not is_instance_valid(card):
			continue
		var holder: int = int(card.carrier_peer)
		if holder != -1 and not carriers.has(holder):
			carriers.append(holder)
		card.carrier_peer = -1
		(card as Node3D).global_position = positions[i]
		(card as Node3D).show()
	for holder in carriers:
		var player: Variant = active_players.get(holder)
		if player != null and is_instance_valid(player):
			player.drop_card()
	for i in card_ids.size():
		card_dropped.emit(positions[i], carrier_team_id)
	cards_changed.emit()


# ─────────────────────────────────────────────
# Kart Teslimatı
# ─────────────────────────────────────────────

## ESKİ: girince anında teslim. Artık teslimat sadece host'un kilit sayacıyla (_update_door_unlock) olur —
## client'ın bu RPC ile kilidi atlaması engellensin diye bilerek etkisiz (RPC imzası uyumluluk için duruyor).
@rpc("any_peer", "reliable")
func request_card_delivery(_carrier_peer_id: int) -> void:
	pass


func handle_card_delivered(team_id: int, winner_peer: int = -1) -> void:
	if not NetworkManager.is_host() or state != State.IN_GAME:
		return
	state = State.ENDED
	if multiplayer.get_peers().size() > 0:
		_end_game_rpc.rpc(team_id, "card", winner_peer)
	else:
		_end_game_rpc(team_id, "card", winner_peer)


# ─────────────────────────────────────────────
# Ölüm / Yeniden Doğma
# ─────────────────────────────────────────────

func handle_player_death(dead_peer_id: int, killer_peer_id: int, method: int = 0) -> void:
	if not NetworkManager.is_host() or state != State.IN_GAME or not match_live:
		return
	var killer_data: Dictionary = NetworkManager.players.get(killer_peer_id, {})
	var killing_team: int = killer_data.get("team_id", -1)
	if not is_deathmatch() and killing_team >= 0 and killer_peer_id != dead_peer_id:  # kendi tuzağına basan skora yazılmaz
		TeamManager.add_kill(killing_team)

	_announce_kill_rpc.rpc(killer_peer_id, dead_peer_id, method)

	if get_cards_held(dead_peer_id) > 0:
		var dead_player: Node = active_players.get(dead_peer_id)
		var drop_pos: Vector3 = dead_player.global_position if dead_player and is_instance_valid(dead_player) else Vector3.ZERO
		_drop_cards_of(dead_peer_id, drop_pos)

	_schedule_respawn(dead_peer_id)


@rpc("authority", "call_local", "reliable")
func _announce_kill_rpc(killer_peer_id: int, victim_peer_id: int, method: int) -> void:
	if not player_stats.has(killer_peer_id):
		player_stats[killer_peer_id] = {"kills": 0, "deaths": 0}
	if not player_stats.has(victim_peer_id):
		player_stats[victim_peer_id] = {"kills": 0, "deaths": 0}
	if killer_peer_id != victim_peer_id:
		player_stats[killer_peer_id]["kills"] += 1
	player_stats[victim_peer_id]["deaths"] += 1
	# Kart düşürme RPC'si bundan SONRA gelir → kartlar hâlâ kurbanın üzerinde
	if killer_peer_id == NetworkManager.get_local_id() and killer_peer_id != victim_peer_id:
		var victim_had_card := get_cards_held(victim_peer_id) > 0
		if victim_had_card:
			gain_xp(XP_KILL + XP_CARRIER_KILL_BONUS, "Kart taşıyıcısı öldürüldü")
		else:
			gain_xp(XP_KILL, "Düşman öldürüldü")
		var knife_mode: bool = NetworkManager.get_weapon_mode() == "knife"
		if method == KILL_BACKSTAB:
			gain_xp(XP_BACKSTAB_BONUS_KNIFE_MODE if knife_mode else XP_BACKSTAB_BONUS, "Arkadan bıçaklandı")
		elif method == KILL_KNIFE:
			gain_xp(XP_KNIFE_BONUS_KNIFE_MODE if knife_mode else XP_KNIFE_BONUS, "Bıçakla öldürüldü")
		if match_live and not is_benchmark:
			var weapon_str := "gun"
			if method == KILL_KNIFE or method == KILL_BACKSTAB:
				weapon_str = "knife"
			elif method == 1:
				weapon_str = "bomb"
			elif method == KILL_SPECIAL:
				weapon_str = "special_gun"
			var victim_is_bot := NetworkManager.is_bot(victim_peer_id)
			if victim_is_bot:
				EVENT_COLLECTOR.mark_has_bots()
			EVENT_COLLECTOR.record_event("kill", {
				"weapon": weapon_str,
				"is_backstab": method == KILL_BACKSTAB,
				"victim_had_card": victim_had_card,
				"vs_bot": victim_is_bot,
			})
	emit_signal("kill_happened", killer_peer_id, victim_peer_id, method)


func _schedule_respawn(dead_peer_id: int) -> void:
	if not NetworkManager.is_host():
		return
	var gen := _session_gen
	await get_tree().create_timer(3.0).timeout
	if gen != _session_gen or state != State.IN_GAME or not NetworkManager.is_host():
		return
	var player: Node = active_players.get(dead_peer_id)
	if not is_instance_valid(player) or not player.is_dead:
		return
	var player_data: Dictionary = NetworkManager.players.get(dead_peer_id, {})
	var team_id: int = player_data.get("team_id", 0)
	var spawn_pos: Vector3 = get_spawn_position(dead_peer_id, team_id)
	player.respawn(spawn_pos)


# ─────────────────────────────────────────────
# Oyun Sonu
# ─────────────────────────────────────────────

func _on_team_won(team_id: int) -> void:
	if not NetworkManager.is_host():
		return
	state = State.ENDED
	_end_game_rpc.rpc(team_id)


## XP/state/sinyal mantığı — _end_game_rpc (normal maç sonu) ve restore_from_migration'daki
## instant_winner dalı (migration sonrası kesinleşmiş zafer) ortak kullanır. RPC DEĞİL: her peer
## kendi yerel kopyasını zaten elindeki bilgiyle (winning_team) çağırır, broadcast'e gerek yok.
func _apply_end_game(winning_team: int, reason: String = "", winner_peer: int = -1) -> void:
	var was_live := match_live  # istatistik/görev kaydı buna bakar (ısınmada biten maç kaydedilmez)
	match_live = false  # Maç sonu 9 sn beklemede hareket sürer ama hasar, ölüm, skor ve XP kapanır
	end_reason = reason
	winning_peer_id = winner_peer
	# Maç sonu XP'si game_ended'dan ÖNCE (HUD oyun sonu ekranı match_xp'yi gösterir)
	if is_deathmatch_cards():
		var local_id := NetworkManager.get_local_id()
		var won_dm := winner_peer >= 0 and local_id == winner_peer
		if not _match_xp_closed:
			gain_xp(XP_MATCH, "Maç tamamlandı")
			if won_dm:
				gain_xp(XP_DM_MVP_1, "1. MVP")
			_match_xp_closed = true
		_record_match_stats("win" if won_dm else "loss", was_live)
		_finalize_match_quests("win" if won_dm else "loss", reason, won_dm, was_live)
		state = State.ENDED
		emit_signal("game_ended", -1)
		return
	if is_deathmatch():
		var local_id := NetworkManager.get_local_id()
		var mvps := get_deathmatch_mvps()
		var my_mvp: Dictionary = {}
		for m: Dictionary in mvps:
			if int(m.get("peer_id", -1)) == local_id:
				my_mvp = m
				break
		if not _match_xp_closed:
			gain_xp(XP_MATCH, "Maç tamamlandı")
			if not my_mvp.is_empty():
				gain_xp(int(my_mvp["xp"]), "%d. MVP" % int(my_mvp["rank"]))
			_match_xp_closed = true
		# Profil istatistiği: MVP olanlar galibiyet ("win") sayılır
		_record_match_stats("win" if not my_mvp.is_empty() else "loss", was_live)
		var is_dm_mvp := not my_mvp.is_empty() and int(my_mvp.get("rank", 99)) == 1
		_finalize_match_quests("win" if not my_mvp.is_empty() else "loss", reason, is_dm_mvp, was_live)
		state = State.ENDED
		emit_signal("game_ended", -1)
		return
	if not _match_xp_closed:
		gain_xp(XP_MATCH, "Maç tamamlandı")
		var my_team: int = NetworkManager.players.get(NetworkManager.get_local_id(), {}).get("team_id", -1)
		if my_team >= 0 and my_team == winning_team:
			gain_xp(XP_WIN, "Zafer")
		_match_xp_closed = true
	# İstatistik kaydı game_ended'dan ÖNCE (profil/HUD sinyalde güncel veriyi okuyabilsin)
	var stats_team: int = NetworkManager.players.get(NetworkManager.get_local_id(), {}).get("team_id", -1)
	var team_result := "draw" if winning_team == -1 else ("win" if stats_team == winning_team else "loss")
	_record_match_stats(team_result, was_live)
	_finalize_match_quests(team_result, reason, _is_team_match_mvp(), was_live)
	state = State.ENDED
	emit_signal("game_ended", winning_team)


func _begin_quest_match() -> void:
	last_match_quest_deltas.clear()
	var local_id := NetworkManager.get_local_id()
	var local_data: Dictionary = NetworkManager.players.get(local_id, {})
	if NetworkManager.players.has(local_id) and int(local_data.get("team_id", -1)) < 0:
		EVENT_COLLECTOR.abandon()
		return
	var has_bots := false
	var human_count := 0
	for pid: int in NetworkManager.players:
		var pdata: Dictionary = NetworkManager.players[pid]
		if NetworkManager.is_bot(pid):
			has_bots = true
		elif int(pdata.get("team_id", -1)) >= 0:
			human_count += 1
	var mode_str := "knife" if NetworkManager.get_weapon_mode() == "knife" else ("timed" if is_timed_match() else "cards")
	EVENT_COLLECTOR.begin_match({
		"has_bots": has_bots,
		"human_count": human_count,
		"bot_difficulty": NetworkManager.get_bot_difficulty(),
		"map": String(NetworkManager.get_map_info().get("id", "")),
		"mode": mode_str,
		"character": String(local_data.get("character", "")),
	})


func _is_team_match_mvp() -> bool:
	var local_id := NetworkManager.get_local_id()
	var ranking := get_deathmatch_ranking()
	for row: Dictionary in ranking:
		if int(row.get("peer_id", -1)) == local_id:
			return int(row.get("rank", 99)) == 1 and int(row.get("kills", 0)) > 0
	return false


func _finalize_match_quests(result_str: String, reason: String, is_mvp: bool, was_live: bool) -> void:
	if not was_live or is_benchmark or not EVENT_COLLECTOR.is_active():
		return
	var local_id := NetworkManager.get_local_id()
	if result_str == "win" and (reason == "card" or (not is_timed_match() and reason != "time")):
		EVENT_COLLECTOR.record_event("card_extract_win", {
			"card_count": NetworkManager.get_card_count(),
			"was_carrier": get_cards_held(local_id) > 0,
		})
	if is_mvp:
		EVENT_COLLECTOR.record_event("match_mvp", {})
	EVENT_COLLECTOR.record_event("match_complete", {"result": result_str})
	var ev_ctx := EVENT_COLLECTOR.get_context()
	var ev_batch := EVENT_COLLECTOR.get_events()
	var mid := EVENT_COLLECTOR.get_match_id()
	last_match_quest_deltas = EVENT_COLLECTOR.flush_to_quests()
	var st: Dictionary = player_stats.get(local_id, {})
	var me: Dictionary = NetworkManager.players.get(local_id, {})
	var character := String(me.get("character", ev_ctx.get("character", "")))
	if not character.is_empty() and not mid.is_empty():
		var extracted := 1 if (result_str == "win" and (reason == "card" or (not is_timed_match() and reason != "time")) and get_cards_held(local_id) > 0) else 0
		BACKEND.report_match({
			"match_id": mid,
			"character_id": character,
			"map_id": String(ev_ctx.get("map", "unknown")),
			"mode": String(ev_ctx.get("mode", "cards")),
			"result": result_str,
			"kills": int(st.get("kills", 0)),
			"deaths": int(st.get("deaths", 0)),
			"is_mvp": is_mvp,
			"has_bots": bool(ev_ctx.get("has_bots", false)),
			"cards_extracted": extracted,
			"duration_sec": maxi(0, int(NetworkManager.get_match_minutes() * 60 - maxf(0.0, match_time_left))) if is_timed_match() else 300,
			"match_xp": match_xp,
			"events": ev_batch,
		})


## Yerel oyuncunun bu maçını MatchStats'a yazar (maç başına bir kez). Gerçek maç başlamadıysa (yükleme/ısınma),
## karakter ya da takım yoksa (izleyici) kaydetmez.
func _record_match_stats(result: String, was_live: bool) -> void:
	if is_benchmark or _match_stats_recorded or not was_live:
		return
	var me: Dictionary = NetworkManager.players.get(NetworkManager.get_local_id(), {})
	var character: String = me.get("character", "")
	if character.is_empty() or int(me.get("team_id", -1)) < 0:
		return
	var st: Dictionary = player_stats.get(NetworkManager.get_local_id(), {})
	MATCH_STATS.record_match(character, int(st.get("kills", 0)), int(st.get("deaths", 0)), result)
	_match_stats_recorded = true


@rpc("authority", "call_local", "reliable")
func _end_game_rpc(winning_team: int, reason: String = "", winner_peer: int = -1) -> void:
	var gen := _session_gen
	_apply_end_game(winning_team, reason, winner_peer)
	if NetworkManager.is_host():
		await get_tree().create_timer(RETURN_TO_LOBBY_DELAY).timeout
		if gen != _session_gen or state != State.ENDED or not NetworkManager.is_host():
			return
		_return_to_lobby_rpc.rpc()


## Maç bitince herkes aynı oturumda lobiye geri döner (lobi kapanmaz) — host RETURN_TO_LOBBY_DELAY sonra çağırır.
@rpc("authority", "call_local", "reliable")
func _return_to_lobby_rpc() -> void:
	_cleanup_char_select_overlay()
	state = State.LOBBY
	match_live = false
	active_players.clear()
	player_stats.clear()
	cards.clear()
	door_instance = null
	door_unlock = 0.0
	_unlock_team = -1
	_bot_nav = null  # bot düğümleri + BotBrain sahneyle birlikte silinir
	match_time_left = -1.0
	end_reason = ""
	_reset_match_xp(false)
	_match_stats_recorded = false
	if NetworkManager.is_host():
		NetworkManager.reset_for_rematch()
	LOADING.open(get_tree(), "LOBİYE DÖNÜLÜYOR", "")
	await get_tree().process_frame
	await get_tree().process_frame
	get_tree().change_scene_to_file("res://scenes/ui/Lobby.tscn")
	LOADING.close(get_tree(), MAP_SETTLE_FRAMES)


# ─────────────────────────────────────────────
# Kapı kilidi (host)
# ─────────────────────────────────────────────

## Oyuncu şu an kapı kilit çemberinin içinde mi? (görünmezlik 2x drenaj + çömelme mermi bağışıklığı kapalı)
func is_in_door_unlock_zone(pid: int) -> bool:
	if door_instance == null or not is_instance_valid(door_instance):
		return false
	if not is_card_carrier(pid):
		return false
	var pl: Variant = active_players.get(pid)
	if pl == null or not is_instance_valid(pl) or pl.is_dead:
		return false
	var dp: Vector3 = (door_instance as Node3D).global_position
	var cp: Vector3 = (pl as Node3D).global_position
	return Vector2(cp.x - dp.x, cp.z - dp.z).length() <= DOOR_UNLOCK_RADIUS


## Terminal durumu (tüm peer'larda yerel hesap; HUD yazısı, E tuşu, bot ve host doğrulaması ortak kullanır)
enum Terminal { NONE, WAITING, READY }

func get_terminal_state(pid: int, tolerance: float = 0.0) -> int:
	if state != State.IN_GAME or not match_live or door_unlock > 0.0 or not is_in_door_unlock_zone(pid):
		return Terminal.NONE
	var d: Vector3 = (active_players[pid] as Node3D).global_position - (door_instance as Node3D).global_position
	if Vector2(d.x, d.z).length() > TERMINAL_RANGE + tolerance:
		return Terminal.NONE
	var total := get_card_total()
	var held := get_cards_held(pid) if is_deathmatch() else get_team_cards(_team_of(pid))
	if total <= 0 or held < total:
		return Terminal.NONE
	return Terminal.READY if _all_cards_at_door(pid) else Terminal.WAITING


func _team_of(pid: int) -> int:
	return int(NetworkManager.players.get(pid, {}).get("team_id", -1))


## Kartların HEPSİ bu oyuncuda (ölüm maçı) / takımında ve kart taşıyan herkes canlı + çemberde mi?
func _all_cards_at_door(pid: int) -> bool:
	var total := get_card_total()
	if total <= 0 or not is_in_door_unlock_zone(pid):
		return false
	if is_deathmatch():
		return get_cards_held(pid) >= total
	var tid := _team_of(pid)
	if get_team_cards(tid) < total:
		return false
	for cid: int in get_card_carriers():
		if _team_of(cid) == tid and not is_in_door_unlock_zone(cid):
			return false
	return true


## Terminali kullanmaya başla / bırak (yerel oyuncu E tuşu, host'taki bot). Kararı host verir;
## sonuç door_unlock + _unlock_peer ile herkese gelir (Player._update_terminal animasyonu oynatır).
func request_terminal(pid: int, start: bool) -> void:
	if NetworkManager.is_host():
		_host_terminal(pid, start)
	elif multiplayer.has_multiplayer_peer() and multiplayer.get_peers().size() > 0:
		_terminal_request_rpc.rpc_id(1, start)


@rpc("any_peer", "reliable")
func _terminal_request_rpc(start: bool) -> void:
	if NetworkManager.is_host():
		_host_terminal(multiplayer.get_remote_sender_id(), start)


func _host_terminal(pid: int, start: bool) -> void:
	if not start:
		if pid == _terminal_peer:
			_terminal_peer = -1   # sıradaki _update_door_unlock ilerlemeyi sıfırlar
	elif _terminal_peer == -1 and get_terminal_state(pid, TERMINAL_HOST_TOLERANCE) == Terminal.READY:
		_terminal_peer = pid


func _update_door_unlock(delta: float) -> void:
	if _terminal_peer != -1 and not _all_cards_at_door(_terminal_peer):
		_terminal_peer = -1
	var prev := door_unlock
	if _terminal_peer == -1:
		door_unlock = 0.0
	else:
		_unlock_peer = _terminal_peer
		_unlock_team = _team_of(_terminal_peer)
		# Başladığı an 0'dan büyük olmalı: "biri terminalde" bilgisi oranla birlikte yayılır
		door_unlock = maxf(door_unlock, TERMINAL_START_RATIO)
		if not _is_door_contested():
			door_unlock = minf(door_unlock + delta / get_door_unlock_time(), 1.0)
	if door_unlock >= 1.0:
		_send_door_unlock(1.0)
		handle_card_delivered(_unlock_team, _terminal_peer if is_deathmatch() else -1)
		_terminal_peer = -1
		return
	if door_unlock == prev:
		return
	_door_sync_timer -= delta
	# Başlama / sıfırlanma anı hemen, arada 10 Hz
	if prev == 0.0 or door_unlock == 0.0 or _door_sync_timer <= 0.0:
		_door_sync_timer = DOOR_SYNC_INTERVAL
		_send_door_unlock(door_unlock)


## Çekişmeli: çemberde canlı rakip varsa kilit ilerlemesi duraklar
func _is_door_contested() -> bool:
	var dp: Vector3 = (door_instance as Node3D).global_position
	for opid: int in active_players:
		var other: Variant = active_players[opid]
		if other == null or not is_instance_valid(other) or other.is_dead:
			continue
		if opid == _terminal_peer or (not is_deathmatch() and _team_of(opid) == _unlock_team):
			continue
		var op: Vector3 = (other as Node3D).global_position
		if Vector2(op.x - dp.x, op.z - dp.z).length() <= DOOR_UNLOCK_RADIUS:
			return true
	return false


func _send_door_unlock(ratio: float) -> void:
	var tid := _unlock_team if ratio > 0.0 else -1
	var pid := _unlock_peer if ratio > 0.0 else -1
	if multiplayer.get_peers().size() > 0:
		_door_unlock_rpc.rpc(ratio, tid, pid)
	else:
		_door_unlock_rpc(ratio, tid, pid)


@rpc("authority", "call_local", "reliable")
func _door_unlock_rpc(ratio: float, team_id: int, peer_id: int = -1) -> void:
	door_unlock = ratio
	_unlock_team = team_id if ratio > 0.0 else -1
	_unlock_peer = peer_id if ratio > 0.0 else -1
	door_unlock_changed.emit(ratio, team_id)


# ─────────────────────────────────────────────
# Kart sorguları (tüm peer'larda)
# ─────────────────────────────────────────────

func get_card_total() -> int:
	if is_timed_match():
		return 0
	return NetworkManager.get_card_count()


func get_cards_held(peer_id: int) -> int:
	var n := 0
	for cn: Variant in cards.values():
		if cn != null and is_instance_valid(cn) and int(cn.carrier_peer) == peer_id:
			n += 1
	return n


func get_team_cards(team_id: int) -> int:
	var n := 0
	for cn: Variant in cards.values():
		if cn == null or not is_instance_valid(cn):
			continue
		var holder: int = int(cn.carrier_peer)
		if holder != -1 and int(NetworkManager.players.get(holder, {}).get("team_id", -1)) == team_id:
			n += 1
	return n


func get_card_carriers() -> Array[int]:
	var out: Array[int] = []
	for cn: Variant in cards.values():
		if cn == null or not is_instance_valid(cn):
			continue
		var holder: int = int(cn.carrier_peer)
		if holder != -1 and not out.has(holder):
			out.append(holder)
	return out


func is_card_carrier(peer_id: int) -> bool:
	return get_cards_held(peer_id) > 0


## Kilidi açılan takım (sayaç işlemiyorsa -1)
func get_unlocking_team() -> int:
	return _unlock_team if door_unlock > 0.0 else -1


func _teams_with_cards() -> Array[int]:
	var out: Array[int] = []
	for pid: int in get_card_carriers():
		var tid: int = int(NetworkManager.players.get(pid, {}).get("team_id", -1))
		if tid >= 0 and not out.has(tid):
			out.append(tid)
	return out


# ─────────────────────────────────────────────
# XP
# ─────────────────────────────────────────────

## Maç XP sayaçlarını sıfırlar; take_snapshot=true ise maç başı profil XP'sini kaydeder (oyun sonu animasyonu için).
func _reset_match_xp(take_snapshot: bool) -> void:
	match_xp = 0
	match_xp_breakdown.clear()
	_xp_survive_timer = 0.0
	_xp_carry_timer = 0.0
	_match_xp_closed = false
	if take_snapshot:
		match_start_xp = PROFILE.get_xp()
		match_start_total_xp = PROFILE.get_total_xp()
		_match_xp_snapshot_taken = true
	else:
		_match_xp_snapshot_taken = false


## Bu maçın XP çarpanı: botsuz 1.0, botlu maçta BOT_XP_MULT. Toplayıcının has_bots kilidi sayesinde
## botlar maç ortasında silinse de (host migration) çarpan düşük kalır.
func bot_xp_mult() -> float:
	var ctx: Dictionary = EVENT_COLLECTOR.get_context()
	var has_bots := bool(ctx.get("has_bots", false))
	if not has_bots:
		for pid: int in NetworkManager.players:
			if NetworkManager.is_bot(pid):
				has_bots = true
				break
	if not has_bots:
		return 1.0
	return float(BOT_XP_MULT.get(NetworkManager.get_bot_difficulty(), 1.0))


## Ham XP miktarının bu maçta gerçekten verilecek karşılığı (maç sonu ekranı da kullanır)
func scaled_xp(amount: int) -> int:
	if amount <= 0:
		return 0
	return maxi(1, roundi(amount * bot_xp_mult()))


## Yerel oyuncuya XP ver (profil kaydedilir). `amount` ham değerdir, botlu maçta burada kısılır. Oyun içinde HUD'da gösterilmez; oyun sonu ekranında
## kalem kalem efektlerle sunulur. PowerupManager de çağırır (güç alma, Medic iyileştirme).
func gain_xp(amount: int, reason: String) -> void:
	if is_benchmark or amount <= 0 or _match_xp_closed:
		return
	if not _match_xp_snapshot_taken:
		match_start_xp = PROFILE.get_xp()
		match_start_total_xp = PROFILE.get_total_xp()
		_match_xp_snapshot_taken = true
	amount = scaled_xp(amount)
	PROFILE.add_xp(amount)
	match_xp += amount
	var found := false
	for entry: Dictionary in match_xp_breakdown:
		if str(entry.get("reason", "")) == reason:
			entry["amount"] = int(entry.get("amount", 0)) + amount
			entry["count"] = int(entry.get("count", 0)) + 1
			found = true
			break
	if not found:
		match_xp_breakdown.append({"reason": reason, "amount": amount, "count": 1})
	xp_gained.emit(amount, reason)


func _process(delta: float) -> void:
	if state == State.CHARACTER_SELECT:
		_process_char_select(delta)
		return
	if state != State.IN_GAME:
		return
	if not match_live:
		# Yükleme bekleme: host süreyi sayar, durumu yayar, dolunca yüklenemeyenleri atar
		if NetworkManager.is_host() and _loaded_peers.has(1):
			_load_status_timer -= delta
			if _countdown_left >= 0.0:
				# Herkes hazır: son ısınma saniyeleri
				_countdown_left -= delta
				if _countdown_left <= 0.0:
					_go_all()
				elif _load_status_timer <= 0.0:
					_load_status_timer = LOAD_STATUS_INTERVAL
					_send_load_status()
				return
			_load_wait_left -= delta
			if _load_wait_left <= 0.0:
				_load_timeout()
			elif _load_status_timer <= 0.0:
				_load_status_timer = LOAD_STATUS_INTERVAL
				_send_load_status()
		return
	# Süreli maç: her peer kendi sayar, host periyodik düzeltir ve bitişi ilan eder
	if match_time_left >= 0.0:
		match_time_left = maxf(match_time_left - delta, 0.0)
		if NetworkManager.is_host():
			if match_time_left <= 0.0:
				_on_time_up()
				return
			_timer_sync_left -= delta
			if _timer_sync_left <= 0.0:
				_timer_sync_left = TIMER_SYNC_INTERVAL
				_send_match_timer()
	if NetworkManager.is_host() and is_instance_valid(door_instance):
		_update_door_unlock(delta)
		if state != State.IN_GAME:
			return
	var me: Variant = active_players.get(NetworkManager.get_local_id())
	if me == null or not is_instance_valid(me) or me.is_dead:
		return
	_xp_survive_timer += delta
	if _xp_survive_timer >= XP_SURVIVE_INTERVAL:
		_xp_survive_timer = 0.0
		gain_xp(XP_SURVIVE, "Hayatta kalma")
	if get_cards_held(NetworkManager.get_local_id()) > 0:
		_xp_carry_timer += delta
		if _xp_carry_timer >= XP_CARRY_INTERVAL:
			_xp_carry_timer = 0.0
			gain_xp(XP_CARRY, "Kartı taşıma")


# ─────────────────────────────────────────────
# Oyuncu Bağlantı Kesilmesi (host tarafından çağrılır)
# ─────────────────────────────────────────────

func on_player_disconnected(peer_id: int) -> void:
	# Kart taşıyıcıysa kartı düşür (players[peer_id] henüz silinmedi — takım bilgisi okunabilir)
	if get_cards_held(peer_id) > 0:
		var player: Node = active_players.get(peer_id)
		var drop_pos: Vector3 = player.global_position if player and is_instance_valid(player) else Vector3.ZERO
		_drop_cards_of(peer_id, drop_pos)
	# Player node'unu temizle
	var p: Node = active_players.get(peer_id)
	if p and is_instance_valid(p):
		p.queue_free()
	active_players.erase(peer_id)
	_expected_loaders.erase(peer_id)
	_loaded_peers.erase(peer_id)


## NetworkManager.players.erase(id) SONRASINDA çağrılır: tek takım kaldı, yükleme bekleme ve karakter seçimi kontrolleri
func on_player_removed_post_erase() -> void:
	if state == State.IN_GAME:
		_check_last_team_standing()
		_check_all_loaded()  # yüklerken ayrılan beklenmesin
	elif state == State.CHARACTER_SELECT and NetworkManager.is_host():
		if _has_insufficient_competitors():
			if multiplayer.get_peers().size() > 0:
				_return_to_lobby_rpc.rpc()
			else:
				_return_to_lobby_rpc()
			return
		check_all_characters_selected()


func _has_insufficient_competitors() -> bool:
	if is_deathmatch():
		var active_peers := 0
		for pid in NetworkManager.players:
			if int(NetworkManager.players[pid].get("team_id", -1)) >= 0:
				active_peers += 1
		return active_peers <= 1
	var active_teams: Dictionary = {}
	for pid in NetworkManager.players:
		var tid: int = int(NetworkManager.players[pid].get("team_id", -1))
		if tid >= 0:
			active_teams[tid] = true
	return active_teams.size() <= 1


func is_deathmatch() -> bool:
	return NetworkManager.is_deathmatch()


func is_timed_match() -> bool:
	return NetworkManager.get_win_mode() == "timed"


func is_deathmatch_cards() -> bool:
	return is_deathmatch() and not is_timed_match()


func get_door_unlock_time() -> float:
	return DOOR_UNLOCK_TIME_DM if is_deathmatch() else DOOR_UNLOCK_TIME


func get_unlocking_peer() -> int:
	return _unlock_peer if door_unlock > 0.0 else -1


func are_allies(peer_a: int, peer_b: int) -> bool:
	return NetworkManager.are_allies(peer_a, peer_b)


const DM_SPAWN_CARD_CLEAR := 10.0     # Deathmatch: kart alanlarından en az bu kadar uzak doğ (m)
const DM_SPAWN_PLAYER_CLEAR := 14.0   # Deathmatch: canlı oyunculardan ideal güvenli mesafe (m)
const DM_SPAWN_SAMPLE_TRIES := 120    # Rastgele güvenli nokta deneme sayısı

var _dm_spawn_scene_id := 0
var _dm_spawn_pool: Array[Vector3] = []


## Doğma konumu: takım modlarında takım köşesi; Deathmatch'te kart alanları hariç haritanın
## herhangi bir erişilebilir, duvarlardan güvenli mesafedeki yürünebilir noktasından rastgele seçilir.
func get_spawn_position(peer_id: int, team_id: int) -> Vector3:
	if not is_deathmatch():
		return TeamManager.get_spawn_position(team_id)
	var pool := _get_dm_spawn_pool()
	if pool.is_empty():
		return TeamManager.get_spawn_position(team_id)
	var forbidden := _get_marker_positions("CardPoints")
	if is_deathmatch_cards():
		if door_instance and is_instance_valid(door_instance):
			forbidden.append((door_instance as Node3D).global_position)
		for cn: Variant in cards.values():
			if cn != null and is_instance_valid(cn) and int(cn.carrier_peer) == -1:
				forbidden.append((cn as Node3D).global_position)
	var others: Array[Vector3] = []
	for pid: int in active_players:
		if pid == peer_id:
			continue
		var p: Variant = active_players[pid]
		if p != null and is_instance_valid(p) and not p.is_dead:
			others.append((p as Node3D).global_position)
	var card_clear_sq := DM_SPAWN_CARD_CLEAR * DM_SPAWN_CARD_CLEAR
	var player_clear_sq := DM_SPAWN_PLAYER_CLEAR * DM_SPAWN_PLAYER_CLEAR
	var best_found := false
	var best_pos := Vector3.ZERO
	var best_dist_sq := -1.0
	for _i in DM_SPAWN_SAMPLE_TRIES:
		var cpos: Vector3 = pool[randi() % pool.size()]
		var near_card := false
		for fpos: Vector3 in forbidden:
			var fdx := cpos.x - fpos.x
			var fdz := cpos.z - fpos.z
			if fdx * fdx + fdz * fdz < card_clear_sq:
				near_card = true
				break
		if near_card:
			continue
		if others.is_empty():
			return cpos
		var min_d2 := INF
		for opos: Vector3 in others:
			var dx := cpos.x - opos.x
			var dz := cpos.z - opos.z
			var d2 := dx * dx + dz * dz
			if d2 < min_d2:
				min_d2 = d2
		if min_d2 >= player_clear_sq:
			return cpos
		if min_d2 > best_dist_sq:
			best_dist_sq = min_d2
			best_pos = cpos
			best_found = true
	if best_found:
		return best_pos
	# Tüm rastgele örnekler kart alanına denk geldiyse (çok küçük harita): havuzdan kart dışı ilk uygun nokta
	var fallback_pos: Vector3 = pool[randi() % pool.size()]
	var fallback_card_d2 := -1.0
	for cpos: Vector3 in pool:
		var min_f2 := INF
		for fpos: Vector3 in forbidden:
			var fdx := cpos.x - fpos.x
			var fdz := cpos.z - fpos.z
			var fd2 := fdx * fdx + fdz * fdz
			if fd2 < min_f2:
				min_f2 = fd2
		if min_f2 >= card_clear_sq:
			return cpos
		if min_f2 > fallback_card_d2:
			fallback_card_d2 = min_f2
			fallback_pos = cpos
	return fallback_pos


func _get_dm_spawn_pool() -> Array[Vector3]:
	var scene := get_tree().current_scene
	if scene == null or not is_instance_valid(scene):
		return []
	var sid := scene.get_instance_id()
	if sid == _dm_spawn_scene_id and not _dm_spawn_pool.is_empty():
		return _dm_spawn_pool
	_dm_spawn_scene_id = sid
	_dm_spawn_pool = _build_dm_spawn_pool(scene)
	return _dm_spawn_pool


## Haritanın gezinme ızgarasından (get_nav_grid) takım spawn noktalarından BFS ile erişilebilen,
## 3x3 çevresi açık (duvar/boşluktan ≥1.5 m uzak) tüm yürünebilir zemin noktalarını üretir.
func _build_dm_spawn_pool(scene: Node) -> Array[Vector3]:
	var out: Array[Vector3] = []
	if not scene.has_method("get_nav_grid"):
		return out
	var grid: Dictionary = scene.get_nav_grid()
	if grid.is_empty():
		return out
	var wall: PackedByteArray = grid.get("wall", PackedByteArray())
	var w: int = int(grid.get("width", 0))
	var h: int = int(grid.get("height", 0))
	var origin: Vector2 = grid.get("origin", Vector2.ZERO)
	var cell: float = float(grid.get("cell", 1.0))
	var heights: PackedFloat32Array = grid.get("heights", PackedFloat32Array())
	var has_heights := heights.size() == w * h
	if w < 3 or h < 3 or cell <= 0.0 or wall.size() < w * h:
		return out
	# Erişilebilirlik (BFS): takım spawn noktalarından yürünerek ulaşılabilen hücreler (çatı/çit dışı elenir)
	var reachable := PackedByteArray()
	reachable.resize(w * h)
	var queue := PackedInt32Array()
	for tid: int in TeamManager.spawn_points:
		for pt: Vector3 in TeamManager.spawn_points[tid]:
			var gx := clampi(int(floor((pt.x - origin.x) / cell)), 0, w - 1)
			var gz := clampi(int(floor((pt.z - origin.y) / cell)), 0, h - 1)
			var seed_idx := -1
			if wall[gz * w + gx] == 0:
				seed_idx = gz * w + gx
			else:
				for r in range(1, 5):
					for dz in range(-r, r + 1):
						for dx in range(-r, r + 1):
							var nx := gx + dx
							var nz := gz + dz
							if nx >= 0 and nz >= 0 and nx < w and nz < h and wall[nz * w + nx] == 0:
								seed_idx = nz * w + nx
								break
						if seed_idx != -1:
							break
					if seed_idx != -1:
						break
			if seed_idx != -1 and reachable[seed_idx] == 0:
				reachable[seed_idx] = 1
				queue.append(seed_idx)
	var head := 0
	while head < queue.size():
		var cur := queue[head]
		head += 1
		var cx := cur % w
		@warning_ignore("integer_division")
		var cz := cur / w
		if cx + 1 < w:
			var ni := cur + 1
			if wall[ni] == 0 and reachable[ni] == 0:
				reachable[ni] = 1
				queue.append(ni)
		if cx - 1 >= 0:
			var ni := cur - 1
			if wall[ni] == 0 and reachable[ni] == 0:
				reachable[ni] = 1
				queue.append(ni)
		if cz + 1 < h:
			var ni := cur + w
			if wall[ni] == 0 and reachable[ni] == 0:
				reachable[ni] = 1
				queue.append(ni)
		if cz - 1 >= 0:
			var ni := cur - w
			if wall[ni] == 0 and reachable[ni] == 0:
				reachable[ni] = 1
				queue.append(ni)
	var use_reach := not queue.is_empty()
	var planes: Array = scene.get_camera_limits() if scene.has_method("get_camera_limits") else []
	for z in range(1, h - 1):
		for x in range(1, w - 1):
			var idx := z * w + x
			if use_reach and reachable[idx] == 0:
				continue
			if wall[idx] != 0:
				continue
			# 3x3 komşuluk tamamen açık olmalı → duvar/kaya/su kenarına yapışık doğma yok
			var clear := true
			for dz in range(-1, 2):
				var row := (z + dz) * w
				for dx in range(-1, 2):
					if wall[row + x + dx] != 0:
						clear = false
						break
				if not clear:
					break
			if not clear:
				continue
			var px := origin.x + (float(x) + 0.5) * cell
			var pz := origin.y + (float(z) + 0.5) * cell
			var py := 0.0
			if has_heights:
				var hh := heights[idx]
				if is_nan(hh):
					continue
				py = hh + 0.05
			var in_bounds := true
			for pl: Vector3 in planes:
				if px * pl.x + pz * pl.y > pl.z - 1.5:
					in_bounds = false
					break
			if not in_bounds:
				continue
			out.append(Vector3(px, py, pz))
	return out


## Deathmatch bireysel sıralama: önce en fazla öldürme (K), eşitlikte en az ölüm (Ö).
## Aynı (K, Ö) değerine sahip oyuncular aynı `rank` numarasını paylaşır.
func get_deathmatch_ranking() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var seen: Dictionary = {}
	for pid in NetworkManager.players:
		var pdata: Dictionary = NetworkManager.players[pid]
		if int(pdata.get("team_id", -1)) < 0:
			continue
		seen[int(pid)] = true
		var st: Dictionary = player_stats.get(int(pid), {})
		rows.append({
			"peer_id": int(pid),
			"name": String(pdata.get("name", "?")),
			"team_id": int(pdata.get("team_id", 0)),
			"character": String(pdata.get("character", "")),
			"kills": int(st.get("kills", 0)),
			"deaths": int(st.get("deaths", 0)),
		})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["kills"]) != int(b["kills"]):
			return int(a["kills"]) > int(b["kills"])
		if int(a["deaths"]) != int(b["deaths"]):
			return int(a["deaths"]) < int(b["deaths"])
		return int(a["peer_id"]) < int(b["peer_id"])
	)
	for i in rows.size():
		if i > 0 and int(rows[i]["kills"]) == int(rows[i - 1]["kills"]) and int(rows[i]["deaths"]) == int(rows[i - 1]["deaths"]):
			rows[i]["rank"] = int(rows[i - 1]["rank"])
		else:
			rows[i]["rank"] = i + 1
	return rows


## Deathmatch MVP listesi: ilk 3 kişi + 3. sırayla (veya tam eşitlikle) aynı (K, Ö) değerine sahip 4. ve 5. kişi.
## Kademeli XP: rank 1 → XP_DM_MVP_1 (300), rank 2 → XP_DM_MVP_2 (200), rank >= 3 → XP_DM_MVP_3 (150).
func get_deathmatch_mvps() -> Array[Dictionary]:
	var rows := get_deathmatch_ranking()
	var out: Array[Dictionary] = []
	if rows.is_empty():
		return out
	var cutoff_k := int(rows[mini(2, rows.size() - 1)]["kills"])
	var cutoff_d := int(rows[mini(2, rows.size() - 1)]["deaths"])
	for i in mini(rows.size(), 5):
		var r: Dictionary = rows[i]
		var qualifies := (i < 3) or (int(r["kills"]) == cutoff_k and int(r["deaths"]) == cutoff_d)
		if not qualifies:
			break
		var entry := r.duplicate()
		var rk := int(entry["rank"])
		entry["xp"] = XP_DM_MVP_1 if rk == 1 else (XP_DM_MVP_2 if rk == 2 else XP_DM_MVP_3)
		out.append(entry)
	return out


func _send_match_timer() -> void:
	if multiplayer.get_peers().size() > 0:
		_match_timer_rpc.rpc(match_time_left)


## Host -> clientlar: kalan süre düzeltmesi (her peer zaten kendi sayıyor)
@rpc("authority", "call_remote", "unreliable_ordered")
func _match_timer_rpc(seconds_left: float) -> void:
	if state == State.IN_GAME and match_live and match_time_left >= 0.0:
		match_time_left = maxf(seconds_left, 0.0)


## Host: süre doldu — takım modunda en çok öldüren takım kazanır; Deathmatch'te oyun biter (MVP hesaplanır)
func _on_time_up() -> void:
	if not NetworkManager.is_host() or state != State.IN_GAME:
		return
	if is_deathmatch():
		state = State.ENDED
		if multiplayer.get_peers().size() > 0:
			_end_game_rpc.rpc(-1, "time")
		else:
			_end_game_rpc(-1, "time")
		return
	var best := -1
	var best_score := -1
	var tied := false
	var seen: Dictionary = {}
	for pid in NetworkManager.players:
		var tid: int = NetworkManager.players[pid].get("team_id", -1)
		if tid < 0 or seen.has(tid):
			continue
		seen[tid] = true
		var sc: int = int(TeamManager.scores.get(tid, 0))
		if sc > best_score:
			best_score = sc
			best = tid
			tied = false
		elif sc == best_score:
			tied = true
	state = State.ENDED
	var winner: int = -1 if (tied or best < 0) else best
	if multiplayer.get_peers().size() > 0:
		_end_game_rpc.rpc(winner, "time")
	else:
		_end_game_rpc(winner, "time")


func _check_last_team_standing() -> void:
	if not NetworkManager.is_host():
		return
	if state != State.IN_GAME:
		return
	if is_deathmatch():
		var active_peers: Array[int] = []
		for pid in NetworkManager.players:
			if int(NetworkManager.players[pid].get("team_id", -1)) >= 0:
				active_peers.append(int(pid))
		if active_peers.size() <= 1:
			state = State.ENDED
			var last_pid: int = active_peers[0] if active_peers.size() == 1 else -1
			if multiplayer.get_peers().size() > 0:
				_end_game_rpc.rpc(-1, "last_standing", last_pid)
			else:
				_end_game_rpc(-1, "last_standing", last_pid)
		return
	var active_teams: Dictionary = {}
	for pid in NetworkManager.players:
		var tid: int = NetworkManager.players[pid].get("team_id", -1)
		if tid >= 0:
			active_teams[tid] = true
	if active_teams.size() == 1:
		state = State.ENDED
		if multiplayer.get_peers().size() > 0:
			_end_game_rpc.rpc(active_teams.keys()[0], "last_standing")
		else:
			_end_game_rpc(active_teams.keys()[0], "last_standing")


# ─────────────────────────────────────────────
# Host Migration
# ─────────────────────────────────────────────

## Mevcut oyun durumunun anlık görüntüsü (migration öncesi kaydedilir)
func get_migration_state() -> Dictionary:
	var gstate := { "game_state": state }
	if state != State.IN_GAME:
		return gstate
	# Kart pozisyonu: taşıyıcıda mı yoksa yerde mi?
	var card_positions: Array[Vector3] = []
	for cid: int in cards:
		var cn: Node = cards[cid]
		if cn == null or not is_instance_valid(cn):
			continue
		var cpos: Vector3 = (cn as Node3D).global_position
		var holder: int = int(cn.carrier_peer)
		if holder != -1:
			var carrier: Node = active_players.get(holder)
			if carrier and is_instance_valid(carrier):
				cpos = (carrier as Node3D).global_position
		card_positions.append(cpos)
	var door_pos := Vector3.ZERO
	if door_instance and is_instance_valid(door_instance):
		door_pos = door_instance.global_position
	gstate["match_live"] = match_live
	gstate["time_left"] = match_time_left
	gstate["scores"]   = TeamManager.scores.duplicate()
	gstate["card_positions"] = card_positions
	gstate["door_pos"] = door_pos
	gstate["broken_props"] = broken_props.duplicate()
	# Oyuncu konumları (isimle; ölüler hariç — onlar spawn noktasında doğar)
	var positions := {}
	for pid in active_players:
		if NetworkManager.is_bot(int(pid)):
			continue  # botlar migration'da silinir — konumları taşınmaz
		var p: Node = active_players[pid]
		if p and is_instance_valid(p) and not p.is_dead:
			var pname: String = NetworkManager.players.get(pid, {}).get("name", "")
			if not pname.is_empty():
				positions[pname] = (p as Node3D).global_position
	gstate["positions"] = positions
	gstate["stats_by_name"] = _stats_by_name()
	var qc_snap := EVENT_COLLECTOR.get_migration_snapshot()
	qc_snap["owner_name"] = NetworkManager.local_player_name
	gstate["quest_collector"] = qc_snap
	return gstate


func _stats_by_name() -> Dictionary:
	var out := {}
	for pid in player_stats:
		if NetworkManager.is_bot(int(pid)):
			continue  # botlar migration'da silinir — istatistikleri taşınmaz
		var pname: String = NetworkManager.players.get(pid, {}).get("name", "")
		if not pname.is_empty():
			out[pname] = player_stats[pid].duplicate()
	return out


## Migration sonrası oyunu geri yükle (yeni host + yeniden bağlanan clientlar)
func restore_from_migration(mig: Dictionary) -> void:
	# Migration anında zaten kesinleşmiş kazanan varsa (geriye tek takım kaldı, kimse geri bağlansa
	# da sonuç değişmez) haritayı YENİDEN YÜKLEMEDEN doğrudan zaferi ilan et — client ekranında
	# gereksiz 'YÜKLENİYOR' perdesi hiç görünmesin (HUD zaten canlı, game_ended sinyaline bağlı).
	var gen := _session_gen
	var qc_raw: Variant = mig.get("quest_collector", null)
	if qc_raw is Dictionary and not (qc_raw as Dictionary).is_empty():
		var qc_dict: Dictionary = qc_raw
		var snap_owner := String(qc_dict.get("owner_name", ""))
		if snap_owner.is_empty() or snap_owner == NetworkManager.local_player_name or not EVENT_COLLECTOR.is_active():
			EVENT_COLLECTOR.restore_migration_snapshot(qc_dict)
	if mig.has("instant_winner"):
		_apply_end_game(int(mig["instant_winner"]), "", int(mig.get("instant_winner_peer", -1)))
		if NetworkManager.is_host():
			await get_tree().create_timer(RETURN_TO_LOBBY_DELAY).timeout
			if gen != _session_gen or state != State.ENDED or not NetworkManager.is_host():
				return
			_return_to_lobby_rpc.rpc()
		return
	door_unlock = 0.0  # kilit ilerlemesi host değişince sıfırdan
	_unlock_peer = -1
	_terminal_peer = -1
	winning_peer_id = -1
	end_reason = ""
	_timer_sync_left = TIMER_SYNC_INTERVAL
	var was_live: bool = bool(mig.get("match_live", true))
	if is_timed_match():
		match_time_left = float(mig.get("time_left", -1.0))
		if not was_live or match_time_left <= 0.0:
			match_time_left = float(NetworkManager.get_match_minutes()) * 60.0
	else:
		match_time_left = -1.0
	# Skorları geri yükle
	var saved_scores: Dictionary = mig.get("scores", {})
	for tid in saved_scores:
		TeamManager.scores[tid] = int(saved_scores[tid])
	_pending_card_positions = PackedVector3Array()
	var saved_cards: Variant = mig.get("card_positions", [])
	if saved_cards is Array:
		for cp: Variant in saved_cards:
			if cp is Vector3:
				_pending_card_positions.append(cp)
	if _pending_card_positions.is_empty() and mig.has("card_pos"):
		_pending_card_positions.append(mig["card_pos"])  # eski tek-kart anahtarı
	_pending_door_pos = mig.get("door_pos", Vector3.ZERO)
	broken_props = (mig.get("broken_props", []) as Array).duplicate()
	_pending_positions = mig.get("positions", {}).duplicate()
	# Kill/ölüm istatistikleri isimle taşınır, yeni peer id'lere geri eşlenir
	_restore_stats_by_name(mig.get("stats_by_name", {}))
	# Oyun durumunu sıfırla — migration'da yükleme beklemesi YOK (maç zaten sürüyordu, herkes kendi yüklenince oynar)
	_cleanup_char_select_overlay()
	state = State.IN_GAME
	match_live = true
	_local_loaded = true
	cards.clear()
	door_instance = null
	_bot_nav = null  # botlar migration'da silinir (yeniden doğurulmaz); eski bot düğümleri aşağıda temizlenir
	for p in active_players.values():
		if is_instance_valid(p):
			p.queue_free()
	active_players.clear()
	# Haritayı yeniden yükle
	LOADING.open(get_tree(), "YÜKLENİYOR", "Harita hazırlanıyor")
	get_tree().change_scene_to_packed(_get_map_scene())
	await get_tree().process_frame
	await get_tree().process_frame
	await _wait_map_ready()
	if gen != _session_gen or state != State.IN_GAME:
		return
	_spawn_local_player()
	LOADING.close(get_tree(), MAP_SETTLE_FRAMES)
	# Isınma / geri sayım sırasında host düştüyse başlangıç güçleri ve görev toplayıcısı henüz açılmamıştı
	if not was_live:
		if not is_benchmark and not EVENT_COLLECTOR.is_active():
			_begin_quest_match()
		var powerups := get_tree().current_scene.get_node_or_null("PowerupManager")
		if not is_deathmatch() and powerups and powerups.has_method("grant_starting_items"):
			powerups.grant_starting_items()
	if NetworkManager.is_host():
		# Kart ve kapıyı geri yükle; ısınmadan geçildiyse veya kart kaydı boşsa taze kart/kapı doğur (softlock önlemi)
		if not is_timed_match():
			if not was_live or _pending_card_positions.is_empty():
				_spawn_card_and_door()
			else:
				_spawn_objects_rpc.rpc(_pending_card_positions, _pending_door_pos)
		else:
			_send_match_timer()
	emit_signal("game_started")
	# Buraya gelindiğinde instant_winner yoktu, yani get_migration_remaining_team_count() birden
	# fazlaydı — diğer takımların yeniden bağlanmasını bekle (hemen kontrol edilirse yeni host
	# sadece kendi takımını görüp oyunu anında bitiriyordu)
	if NetworkManager.is_host():
		await get_tree().create_timer(NetworkManager.MIGRATION_WINDOW_MS / 1000.0).timeout
		if gen != _session_gen or state != State.IN_GAME or not NetworkManager.is_host():
			return
		_check_last_team_standing()


## Host: migration penceresinde yeniden bağlanan oyuncunun istatistiğini yeni peer id'sine taşı ve clientlara yay
func adopt_migrated_stats(peer_id: int, player_name: String) -> void:
	if _migrated_stats.has(player_name):
		player_stats[peer_id] = (_migrated_stats[player_name] as Dictionary).duplicate()
	if NetworkManager.is_host() and multiplayer.get_peers().size() > 0:
		_sync_player_stats_rpc.rpc(player_stats)


@rpc("authority", "call_remote", "reliable")
func _sync_player_stats_rpc(stats: Dictionary) -> void:
	player_stats = stats.duplicate(true)


func _restore_stats_by_name(by_name: Dictionary) -> void:
	_migrated_stats = by_name.duplicate(true)
	player_stats.clear()
	for pid in NetworkManager.players:
		var pname: String = NetworkManager.players[pid].get("name", "")
		if by_name.has(pname):
			player_stats[pid] = (by_name[pname] as Dictionary).duplicate()


## Kendi isteğiyle maçtan ayrılan (HUD "ayrıl") ya da oyunu kapatan: bu maçın XP'si geri alınır (kullanıcı kuralı).
## Bağlantı kopması / host'un gitmesi buraya GİRMEZ — oyuncunun suçu değil.
func forfeit_match_xp() -> void:
	if state != State.IN_GAME or not match_live or is_benchmark or not _match_xp_snapshot_taken:
		return
	PROFILE.restore_xp(match_start_xp, match_start_total_xp)
	_reset_match_xp(false)
	_match_xp_closed = true   # ayrılana kadar yeniden XP işlenmesin


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		forfeit_match_xp()


func return_to_menu() -> void:
	_session_gen += 1
	reset_char_select_timer()
	_cleanup_char_select_overlay()
	# Maç sürerken menüye dönen = terk (player_stats temizlenmeden önce kaydet; yüklemede atılan match_live false → kaydedilmez)
	if state == State.IN_GAME:
		_record_match_stats("abandoned", match_live)
		if match_live and not is_benchmark and EVENT_COLLECTOR.is_active():
			var ab_ctx := EVENT_COLLECTOR.get_context()
			var ab_mid := EVENT_COLLECTOR.get_match_id()
			var local_id := NetworkManager.get_local_id()
			var st: Dictionary = player_stats.get(local_id, {})
			var me: Dictionary = NetworkManager.players.get(local_id, {})
			var character := String(me.get("character", ab_ctx.get("character", "")))
			if not character.is_empty() and not ab_mid.is_empty():
				BACKEND.report_match({
					"match_id": ab_mid,
					"character_id": character,
					"map_id": String(ab_ctx.get("map", "unknown")),
					"mode": String(ab_ctx.get("mode", "cards")),
					"result": "abandoned",
					"kills": int(st.get("kills", 0)),
					"deaths": int(st.get("deaths", 0)),
					"is_mvp": false,
					"has_bots": bool(ab_ctx.get("has_bots", false)),
					"cards_extracted": 0,
					"duration_sec": 0,
					"match_xp": 0,
					"events": [],
				})
	EVENT_COLLECTOR.abandon()
	last_match_quest_deltas.clear()
	active_players.clear()
	player_stats.clear()
	cards.clear()
	door_instance = null
	door_unlock = 0.0
	_bot_nav = null  # bot düğümleri + BotBrain sahne değişiminde silinir
	match_time_left = -1.0
	end_reason = ""
	_reset_match_xp(false)
	_match_stats_recorded = false
	state = State.MENU
	match_live = false
	is_benchmark = false
	_local_loaded = false
	NetworkManager.disconnect_all()
	get_tree().change_scene_to_file("res://scenes/main/Main.tscn")
