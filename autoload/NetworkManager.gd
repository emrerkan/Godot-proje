## NetworkManager.gd
## Tüm ağ bağlantısı, lobby ve oyuncu senkronizasyonu işlemlerini yönetir.

extends Node

signal server_created
signal joined_server
signal connection_failed
signal player_connected(peer_id: int)
signal player_disconnected(peer_id: int)
signal player_list_updated
signal kicked(reason: String)
signal host_migrated  # Yeni host seçildi (lobby durumunda UI güncellemek için)
signal chat_received(msg: Dictionary)  # {sender, name, team, channel("all"/"team"/"system"), text}
signal room_settings_changed

const PORT := 7777
const TEAM_COUNT := 4
const TEAM_SIZE_MIN := 2   # 2v2v2v2
const TEAM_SIZE_MAX := 5   # 5v5v5v5
const MAX_PLAYERS := TEAM_COUNT * TEAM_SIZE_MAX  # ENet üst sınırı; gerçek kapasite get_max_players()
## Oda kuralları sınırları (win_mode cards/timed, card_count, match_minutes, powers, weapon_mode normal/knife)
const CARD_COUNT_MIN := 1
const CARD_COUNT_MAX := 3
const MATCH_MINUTES_MIN := 3
const MATCH_MINUTES_MAX := 30
const MATCH_MINUTES_DEFAULT := 10

## Seçilebilir haritalar (Lobby ayarları, GameManager sahne yükleme, oda listesi)
## max_team: haritanın kaldırabildiği en büyük takım boyutu (oda formatı bunu aşamaz — set_map/set_team_size kırpar).
## glb: ImportedMap.tscn'in yüklediği harita modeli (asset model/haritalar, rehber: HARITALAR_TEKNIK_REHBERI_AI.md).
const IMPORTED_MAP_SCENE := "res://scenes/world/ImportedMap.tscn"
const MAPS: Array[Dictionary] = [
	{"id": "maze_v3", "name": "Labirent", "scene": IMPORTED_MAP_SCENE, "max_team": 5,
		"glb": "res://asset model/haritalar/Map0_Labirent_v3/Map0_Klasik_Labirent_5v5v5v5_v3.gltf",
		"convex_props": true, "outer_world": true, "breakables": true,
		"showcase_pos": Vector3(0.0, 0.0, 8.8), "showcase_yaw": 0.0, "showcase_cam_z": 7.65},
	{"id": "embassy_v3", "name": "Elçilik Kompleksi", "scene": IMPORTED_MAP_SCENE, "max_team": 4,
		"glb": "res://asset model/haritalar/Map1_Elcilik_v3/Map1_Elcilik_Kompleksi_4v4v4v4_v3.gltf",
		"convex_props": true, "outer_world": true, "breakables": true,
		"showcase_pos": Vector3(0.0, 0.0, -28.6), "showcase_yaw": PI, "showcase_cam_z": 7.65},
	{"id": "quantum_v3", "name": "Yeraltı Kuantum Labirenti", "scene": IMPORTED_MAP_SCENE, "max_team": 5,
		"glb": "res://asset model/haritalar/Map2_Kuantum_v3/Map2_Yeralti_Kuantum_Labirenti_5v5v5v5_v3.gltf",
		"convex_props": true, "outer_world": true, "breakables": true,
		"showcase_pos": Vector3(0.0, 0.0, 11.0), "showcase_yaw": 0.0, "showcase_cam_z": 7.25},
	{"id": "desert_v3", "name": "Çöl Kargo Uçağı Enkazı", "scene": IMPORTED_MAP_SCENE, "max_team": 5,
		"glb": "res://asset model/haritalar/Map3_Col_v3/Map3_Col_Kargo_Ucagi_Enkazi_5v5v5v5_v3.gltf",
		"convex_props": true, "outer_world": true, "breakables": true,
		"showcase_pos": Vector3(-14.0, 0.0, 7.5), "showcase_yaw": 0.0, "showcase_cam_z": 8.55},
	{"id": "desert_v3_1", "name": "Çöl İleri Karakolu", "scene": IMPORTED_MAP_SCENE, "max_team": 5,
		"glb": "res://asset model/haritalar/Map3_Col_v3_1/Map3_Col_Ileri_Karakolu_5v5v5v5_v3_1.gltf",
		"convex_props": true, "outer_world": true, "breakables": true,
		"showcase_pos": Vector3(0.0, 0.0, 0.5), "showcase_yaw": 0.0, "showcase_cam_z": 8.55},
	{"id": "forest_v3", "name": "Gece Orman Radar Üssü", "scene": IMPORTED_MAP_SCENE, "max_team": 4,
		"glb": "res://asset model/haritalar/Map4_Orman_v3/Map4_Gece_Orman_Radar_Ussu_4v4v4v4_v3.gltf",
		"convex_props": true, "outer_world": true, "breakables": true,
		"showcase_pos": Vector3(-32.0, 0.0, 0.0), "showcase_yaw": PI * 0.5, "showcase_cam_z": 8.0},
	{"id": "forest_v3_1", "name": "Orman Kereste Kampı", "scene": IMPORTED_MAP_SCENE, "max_team": 5,
		"glb": "res://asset model/haritalar/Map4_Orman_v3_1/Map4_Orman_Kereste_Kampi_5v5v5v5_v3_1.gltf",
		"convex_props": true, "outer_world": true,
		"showcase_pos": Vector3(22.0, 0.0, -20.8), "showcase_yaw": 0.0, "showcase_cam_z": 7.4},
	{"id": "hospital_v3", "name": "Karantina Hastanesi", "scene": IMPORTED_MAP_SCENE, "max_team": 3,
		"glb": "res://asset model/haritalar/Map5_Hastane_v3/Map5_Karantina_Hastanesi_3v3v3v3_v3.gltf",
		"convex_props": true, "outer_world": true, "breakables": true,
		"showcase_pos": Vector3(0.0, 0.0, 12.4), "showcase_yaw": 0.0, "showcase_cam_z": 7.65},
	{"id": "subway_v3", "name": "Yeraltı Metro İstasyonu", "scene": IMPORTED_MAP_SCENE, "max_team": 4,
		"glb": "res://asset model/haritalar/Map6_Metro_v3/Map6_Yeralti_Metro_Istasyonu_4v4v4v4_v3.gltf",
		"convex_props": true, "outer_world": true, "breakables": true,
		"showcase_pos": Vector3(0.0, 0.0, 22.8), "showcase_yaw": 0.0, "showcase_cam_z": 8.55},
	{"id": "warehouse_v3", "name": "Lojistik Depo Labirenti", "scene": IMPORTED_MAP_SCENE, "max_team": 4,
		"glb": "res://asset model/haritalar/Map7_Depo_v3/Map7_Lojistik_Depo_Labirenti_4v4v4v4_v3.gltf",
		"convex_props": true, "outer_world": true, "breakables": true, "crates": true,
		"showcase_pos": Vector3(0.0, 0.0, 10.2), "showcase_yaw": 0.0, "showcase_cam_z": 8.55},
	{"id": "port_v3", "name": "Gece Konteyner Limanı", "scene": IMPORTED_MAP_SCENE, "max_team": 5,
		"glb": "res://asset model/haritalar/Map8_Liman_v3/Map8_Gece_Konteyner_Limani_5v5v5v5_v3.gltf",
		"convex_props": true, "water_floor": true, "breakables": true,
		"showcase_pos": Vector3(0.0, 0.0, -1.8), "showcase_yaw": 0.0, "showcase_cam_z": 8.05},
]

## Oda ayarları — host değiştirir, _sync_room_settings ile herkese gider (yeni katılana da)
var room_settings: Dictionary = _default_settings()
var _migration_settings: Dictionary = {}
var _saved_character: String = ""
var _saved_upgrades: Dictionary = {}  # migration: seçili karakterin profil yükseltmeleri
const PROFILE := preload("res://scenes/profile/PlayerProfile.gd")
const POWER_TREES := preload("res://scenes/profile/PowerTrees.gd")
## Yeni host: migration sonrası yeniden bağlananları oyun sürerken de kabul etme penceresi
var _migration_window_until: int = 0
var _migration_room: String = ""
var _reconnect_attempts := 0
## Host her client'ın IP'sini herkese bildirir → host giderse yeni host'a (en küçük id) DOĞRUDAN bağlanılır.
## LAN yayını (RoomManager) sadece yedek — aynı makinede / bazı ağlarda broadcast ulaşmıyor.
var peer_addresses: Dictionary = {}
var _migration_addresses: Dictionary = {}
const MIGRATION_WINDOW_MS := 20000

## peer_id -> { name, team_id, is_ready }
var players: Dictionary = {}
var local_player_name: String = ""
var room_name: String = ""
var _room_password: String = ""
var _pending_password: String = ""

## Migration
var _saved_team_id: int = -1          # Kendi takımımız, migration boyunca korunur
var _is_migrating: bool = false        # Migration sürecinde mi?
var _pending_migration_state: Dictionary = {}  # Yeni host: bağlanan clientlara gönderilecek
var _migration_players: Dictionary = {}        # Eski player listesi (peer_id → data)
var _local_id_cache: int = 0           # get_unique_id() cache'i — peer kapandıktan sonra da kullanılabilir

## Sohbet
const CHAT_MAX_LEN := 140
const CHAT_HISTORY_MAX := 60
const CHAT_MIN_INTERVAL_MS := 350      # host tarafı flood koruması (oyuncu başına)
var chat_history: Array[Dictionary] = []  # sahne geçişlerinde korunur (lobi → oyun)
var _chat_last_ms: Dictionary = {}

## Botlar — ağda sahte oyuncular, SADECE host simüle eder. players[bot_id] = {..., "is_bot": true}.
## Bot id'si gerçek ENet peer DEĞİL → bot id'sine ASLA rpc_id() atılmaz. Negatif değil: -1/<0 kodda "yok" anlamında.
## DİKKAT: ENet peer id'leri 2^31-1'e kadar çıkabilir → bot kontrolü için HER ZAMAN is_bot() kullan, ham id karşılaştırması değil.
const BOT_ID_BASE := 2000000000
const BOT_NAME_FORMAT := "BOT %d"


# ─────────────────────────────────────────────
# Sunucu / İstemci Kurulum
# ─────────────────────────────────────────────

var _pw_fail_counts: Dictionary = {}  # peer_id -> yanlış şifre deneme sayısı (brute-force koruması)

## Sesli sohbet (VoiceChat.gd) — ad SABİT, RPC yolu
var voice: Node

func _ready() -> void:
	voice = load("res://scenes/audio/VoiceChat.gd").new()
	voice.name = "VoiceChat"
	add_child(voice)


## p_settings: MainMenu ODA KUR'da seçilen {map, team_size} (yayına ilk andan itibaren doğru girsin diye kurulumda)
func create_server(player_name: String, p_room_name: String = "", p_password: String = "", p_settings: Dictionary = {}) -> bool:
	local_player_name = player_name
	room_name         = p_room_name
	_room_password    = p_password
	_pw_fail_counts.clear()
	var peer: MultiplayerPeer
	if RoomManager.is_steam():
		# Steam: SteamMultiplayerPeer host (peer id 1), lobi RoomManager.create_room'da kurulur (keşif + davet)
		peer = SteamManager.make_host_peer()
		if peer == null:
			push_error("Steam sunucusu oluşturulamadı")
			return false
	else:
		var enet := ENetMultiplayerPeer.new()
		var err := enet.create_server(PORT, MAX_PLAYERS)
		if err != OK:
			push_error("Sunucu oluşturulamadı: %s" % err)
			return false
		peer = enet
	multiplayer.multiplayer_peer = peer
	_local_id_cache = 1  # Host her zaman 1
	_connect_multiplayer_signals()
	# Eski (migration öncesi) oyuncu listesini temizle — kalıntı kayıt kalmasın
	players.clear()
	# Host kendini ekle
	players[1] = { "name": local_player_name, "team_id": -1, "is_ready": false, "powers": PROFILE.get_powers(), "steam_id": _steam_id_of(1) }
	room_settings = _default_settings()
	room_settings["has_password"] = not p_password.is_empty()
	if p_settings.has("map"):
		room_settings["map"] = get_map_info(String(p_settings["map"]))["id"]
	if p_settings.has("team_size"):
		room_settings["team_size"] = clampi(int(p_settings["team_size"]), TEAM_SIZE_MIN, get_map_max_team())
	if p_settings.has("play_mode") and String(p_settings["play_mode"]) in ["team", "deathmatch"]:
		room_settings["play_mode"] = String(p_settings["play_mode"])
	if p_settings.has("win_mode"):
		var wm := String(p_settings["win_mode"])
		if wm == "deathmatch":
			room_settings["play_mode"] = "deathmatch"
			room_settings["win_mode"] = "timed"
		elif wm in ["cards", "timed"]:
			room_settings["win_mode"] = wm
	if p_settings.has("card_count"):
		room_settings["card_count"] = clampi(int(p_settings["card_count"]), CARD_COUNT_MIN, CARD_COUNT_MAX)
	if p_settings.has("match_minutes"):
		room_settings["match_minutes"] = clampi(int(p_settings["match_minutes"]), MATCH_MINUTES_MIN, MATCH_MINUTES_MAX)
	if p_settings.has("power_mode") and POWER_MODES.has(String(p_settings["power_mode"])):
		var pm_pow := String(p_settings["power_mode"])
		room_settings["power_mode"] = pm_pow
		room_settings["powers"] = pm_pow != "off"
	elif p_settings.has("powers"):
		var en := bool(p_settings["powers"])
		room_settings["powers"] = en
		room_settings["power_mode"] = "normal" if en else "off"
	if p_settings.has("weapon_mode") and (String(p_settings["weapon_mode"]) == "normal" or String(p_settings["weapon_mode"]) == "knife"):
		room_settings["weapon_mode"] = String(p_settings["weapon_mode"])
	if p_settings.has("bot_difficulty") and BOT_DIFFICULTIES.has(String(p_settings["bot_difficulty"])):
		room_settings["bot_difficulty"] = String(p_settings["bot_difficulty"])
	RoomManager.create_room(p_room_name, p_password)
	emit_signal("server_created")
	emit_signal("player_list_updated")
	return true


## Her katılma denemesinde artar — iptal edilen Steam denemesi await'ten dönünce bağlantı kurmasın
var _join_seq := 0
## Bağlantıyı biz kapatıyoruz → SceneMultiplayer'ın connection_failed / server_disconnected sinyalleri yok sayılır
var _closing_join := false


func join_server(address: String, player_name: String, p_password: String = "") -> void:
	_join_seq += 1
	local_player_name  = player_name
	_pending_password  = p_password
	# Steam odası: RoomManager listesinden "steam:<lobi>", KOD İLE KATIL'dan "steamcode:<kod>"
	if address.begins_with("steam:") or address.begins_with("steamcode:"):
		_join_steam(address)
		return
	# Geçersiz adresle create_client ENet'te C++ hatası üretir — önceden yakala
	if not is_valid_address(address):
		emit_signal("connection_failed")
		return
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(address, PORT)
	if err != OK:
		push_error("Bağlantı hatası: %s" % err)
		emit_signal("connection_failed")
		return
	multiplayer.multiplayer_peer = peer
	_connect_multiplayer_signals()


## Henüz odaya kabul edilmemiş katılma denemesini sessizce bırakır (HIZLI KATIL: vazgeç / zaman aşımı → sıradaki oda)
func cancel_join() -> void:
	_join_seq += 1
	_close_join_peer()
	SteamManager.leave_lobby()


func _close_join_peer() -> void:
	_closing_join = true
	if multiplayer.multiplayer_peer:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = null
	_closing_join = false
	players.clear()


## Steam ile katılma: lobiye gir → lobi sahibinin (host) Steam kimliğine SteamMultiplayerPeer ile bağlan (SDR relay).
## Bağlanınca akış ENet ile aynı: connected_to_server → register_player (şifre + sürüm kontrolü host'ta).
const STEAM_CONNECT_TIMEOUT_MS := 15000

func _join_steam(address: String) -> void:
	if not SteamManager.is_available:
		emit_signal("kicked", "Steam açık değil — Steam'i açıp oyunu yeniden başlat")
		return
	RoomManager.set_transport(RoomManager.Transport.STEAM)  # davetle gelen LAN modunda olabilir
	var seq := _join_seq
	var lid := 0
	if address.begins_with("steamcode:"):
		var found: Array = await SteamManager.request_lobbies(address.trim_prefix("steamcode:"))
		if seq != _join_seq:
			return
		if found.is_empty():
			emit_signal("kicked", "Bu kodla Steam odası bulunamadı")
			return
		lid = int(found[0]["lobby_id"])
	else:
		lid = int(address.trim_prefix("steam:"))
	var entered: bool = await SteamManager.join_lobby(lid)
	if seq != _join_seq:  # bu arada vazgeçildi / başka odaya geçildi
		if entered and SteamManager.lobby_id == lid:
			SteamManager.leave_lobby()
		return
	if not entered:
		emit_signal("connection_failed")
		return
	var peer := SteamManager.make_client_peer(SteamManager.get_lobby_owner(lid))
	if peer == null:
		SteamManager.leave_lobby()
		emit_signal("connection_failed")
		return
	multiplayer.multiplayer_peer = peer
	_connect_multiplayer_signals()
	# Host'a ulaşılamazsa takılı kalmasın
	var deadline := Time.get_ticks_msec() + STEAM_CONNECT_TIMEOUT_MS
	while Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
		if multiplayer.multiplayer_peer != peer:
			return  # bağlantı kapandı / başka akış devraldı
		if peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
			return
	peer.close()
	multiplayer.multiplayer_peer = null
	SteamManager.leave_lobby()
	emit_signal("connection_failed")


## IPv4/IPv6 adresi, "localhost" ya da Steam adresi ("steam:<lobi>", "steamcode:<kod>") mu? (DNS adı desteklenmiyor)
static func is_valid_address(address: String) -> bool:
	var a := address.strip_edges()
	if a.begins_with("steam:") or a.begins_with("steamcode:"):
		return true
	return a.to_lower() == "localhost" or a.is_valid_ip_address()


func disconnect_all() -> void:
	if multiplayer.multiplayer_peer:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = null
	players.clear()
	room_name         = ""
	_room_password    = ""
	_pending_password = ""
	_is_migrating     = false
	_saved_team_id    = -1
	_local_id_cache   = 0
	_pending_migration_state = {}
	_migration_players       = {}
	_migration_settings      = {}
	_migration_addresses     = {}
	peer_addresses           = {}
	_saved_character         = ""
	_saved_upgrades          = {}
	_migration_window_until  = 0
	room_settings = _default_settings()
	chat_history.clear()
	_chat_last_ms.clear()
	load("res://scenes/settings/MuteList.gd").reset_session()   # LAN susturmaları oda boyunca
	voice.reset()
	pings.clear()
	RoomManager.stop_hosting()
	RoomManager.stop_listening()
	SteamManager.leave_lobby()  # istemci de lobiden çıksın (host'unkini stop_hosting kapatır)


# ─────────────────────────────────────────────
# Sinyal Bağlantıları
# ─────────────────────────────────────────────

func _connect_multiplayer_signals() -> void:
	if not multiplayer.peer_connected.is_connected(_on_peer_connected):
		multiplayer.peer_connected.connect(_on_peer_connected)
	if not multiplayer.peer_disconnected.is_connected(_on_peer_disconnected):
		multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	if not multiplayer.connected_to_server.is_connected(_on_connected_to_server):
		multiplayer.connected_to_server.connect(_on_connected_to_server)
	if not multiplayer.connection_failed.is_connected(_on_connection_failed):
		multiplayer.connection_failed.connect(_on_connection_failed)
	if not multiplayer.server_disconnected.is_connected(_on_server_disconnected):
		multiplayer.server_disconnected.connect(_on_server_disconnected)


## Pencere odakta değilken (alt-tab, ikinci test penceresi) FPS'i kıs — GPU iki pencereyi tam hızda çizerken ısınıp
## kilitleniyordu. Ağ/oyun mantığı etkilenmez (sadece çizim hızı). 0 = sınırsız (vsync'e bağlı).
const UNFOCUSED_MAX_FPS := 30
const PROFILE_SETTINGS := preload("res://scenes/settings/GameSettings.gd")

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		Engine.max_fps = UNFOCUSED_MAX_FPS
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		Engine.max_fps = int(PROFILE_SETTINGS.get_value("max_fps"))  # Ayarlar → FPS sınırı


# ─────────────────────────────────────────────
# Gecikme (ping) — TAB skor tablosu. ENet ve Steam'de aynı çalışsın diye RPC ile ölçülür: host saniyede bir yoklar →
# client aynı zaman damgasını geri yollar → host gidiş-dönüşü yumuşatıp herkese dağıtır.
# ─────────────────────────────────────────────

signal pings_updated
const PING_INTERVAL := 1.0
const PING_SMOOTH := 0.4
var pings: Dictionary = {}   # peer_id → ms (host ve botlar yok)
var _ping_timer := 0.0


## Gidiş-dönüş gecikmesi (ms); host / bot / henüz ölçülmediyse -1
func get_ping(peer_id: int) -> int:
	return int(pings.get(peer_id, -1))


func _process(delta: float) -> void:
	_ping_timer += delta
	if _ping_timer < PING_INTERVAL:
		return
	_ping_timer = 0.0
	var mp := multiplayer.multiplayer_peer
	if mp == null or mp is OfflineMultiplayerPeer \
			or mp.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED or not multiplayer.is_server():
		return
	var peers := multiplayer.get_peers()
	var live: Dictionary = {}
	for pid: int in peers:
		if pings.has(pid):
			live[pid] = pings[pid]
	pings = live   # ayrılanlar düşer
	for pid: int in peers:
		if players.has(pid):   # yalnız odaya kabul edilmiş oyuncular
			_sync_pings.rpc_id(pid, pings)
			_ping_request.rpc_id(pid, Time.get_ticks_msec())
	pings_updated.emit()


@rpc("authority", "unreliable")
func _ping_request(stamp: int) -> void:
	_ping_reply.rpc_id(1, stamp)


@rpc("any_peer", "unreliable")
func _ping_reply(stamp: int) -> void:
	if not multiplayer.is_server():
		return
	var pid := multiplayer.get_remote_sender_id()
	var ms := Time.get_ticks_msec() - stamp
	if not players.has(pid) or ms < 0 or ms > PEER_TIMEOUT_MAX_MS:
		return
	pings[pid] = roundi(lerpf(float(pings[pid]), float(ms), PING_SMOOTH)) if pings.has(pid) else ms


@rpc("authority", "unreliable")
func _sync_pings(p_pings: Dictionary) -> void:
	pings = p_pings
	pings_updated.emit()


func _on_peer_connected(id: int) -> void:
	_relax_timeout(id)
	emit_signal("player_connected", id)


## ENet varsayılanı ~5 sn cevapsızlıkta bağlantıyı koparır. Sahne yükleme / ilk shader derleme gibi kısa donmalarda
## oyuncu atılmasın diye süreyi uzatır (gerçek kopma yine en geç PEER_TIMEOUT_MAX_MS'de algılanır).
const PEER_TIMEOUT_MIN_MS := 15000
const PEER_TIMEOUT_MAX_MS := 30000

func _relax_timeout(id: int) -> void:
	var enet := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if enet == null:
		return
	# İstemci sadece host'a (1) bağlıdır; diğer istemcilerin peer_connected'ı host üzerinden gelir, ENet bağlantısı yok
	if not multiplayer.is_server() and id != 1:
		return
	var p := enet.get_peer(id)
	if p:
		p.set_timeout(32, PEER_TIMEOUT_MIN_MS, PEER_TIMEOUT_MAX_MS)


func _on_peer_disconnected(id: int) -> void:
	var left_name: String = players.get(id, {}).get("name", "")
	_pw_fail_counts.erase(id)
	# 1) Önce ayrılan oyuncunun sahnedeki düğümünü/kartını temizle (kart düşürme takım bilgisini players'tan okur)
	if GameManager.state == GameManager.State.IN_GAME:
		GameManager.on_player_disconnected(id)
	# 2) Oyuncuyu listeden sil — tek-takım / yükleme-bekleme / karakter-seçimi kontrolleri bundan SONRA çalışmalı
	players.erase(id)
	if multiplayer.is_server() and peer_addresses.erase(id) and multiplayer.get_peers().size() > 0:
		_sync_peer_addresses.rpc(peer_addresses)
	emit_signal("player_disconnected", id)
	emit_signal("player_list_updated")
	if multiplayer.is_server():
		_broadcast_player_list()
		if not left_name.is_empty():
			_chat_system("%s odadan ayrıldı", [left_name])
	# 3) players.erase(id) sonrası oyun durumu kontrolleri (tek takım kaldı, yükleme bekleme, karakter seçimi)
	GameManager.on_player_removed_post_erase()


func _on_connected_to_server() -> void:
	_local_id_cache = multiplayer.get_unique_id()  # Peer açıkken cache'le
	_relax_timeout(1)  # client tarafı: host'a bağlantı da kısa donmalarda kopmasın
	# joined_server emit etmiyoruz — host _accept_player RPC'si ile onaylayacak
	register_player.rpc_id(1, _local_id_cache, local_player_name, _pending_password, _saved_team_id, _saved_character, _saved_upgrades, PROFILE.get_powers(), PatchBoot.version)


func _on_connection_failed() -> void:
	if _closing_join:
		return
	# Migration sırasında yeni host'a bağlanılamadıysa (henüz hazır değil) tekrar aramaya dön
	if _is_migrating and _reconnect_attempts < 3:
		_reconnect_attempts += 1
		multiplayer.multiplayer_peer = null
		RoomManager.start_listening()
		_reconnect_loop(_migration_room, _pending_password)
		return
	SteamManager.leave_lobby()
	emit_signal("connection_failed")


# ─────────────────────────────────────────────
# Host Migration
# ─────────────────────────────────────────────

## Migration: ayrılan host (peer 1) hariç, _migration_players anlık görüntüsünde kaç farklı takımın
## oyuncusu var. 1 veya daha az ise kimse geri bağlansa da tek-takım sonucu değişmez — migration sonrası
## 20 sn'lik yeniden-bağlanma penceresi beklemeden anında 'tek takım kaldı' kontrolü yapılabilir.
func get_migration_remaining_team_count() -> int:
	if is_deathmatch():
		var count := 0
		for pid in _migration_players:
			if pid == 1:
				continue
			if int(_migration_players[pid].get("team_id", -1)) >= 0:
				count += 1
		return count
	var teams: Dictionary = {}
	for pid in _migration_players:
		if pid == 1:
			continue
		var tid: int = _migration_players[pid].get("team_id", -1)
		if tid >= 0:
			teams[tid] = true
	return teams.size()


## Migration: _migration_players anlık görüntüsünde (ayrılan host hariç) TAM OLARAK bir takımın
## oyuncusu kaldıysa onun id'sini döner, birden fazla veya hiç yoksa -1 (kesin kazanan yok).
func get_migration_winning_team() -> int:
	var teams: Dictionary = {}
	for pid in _migration_players:
		if pid == 1:
			continue
		var tid: int = _migration_players[pid].get("team_id", -1)
		if tid >= 0:
			teams[tid] = true
	if teams.size() == 1:
		return teams.keys()[0]
	return -1


func _on_server_disconnected() -> void:
	if _is_migrating or _closing_join:
		return
	# Steam odasında oda sahibi devri henüz yok (planda Aşama 4) → herkes menüye döner
	if RoomManager.is_steam():
		GameManager.menu_notice = "Oda sahibi ayrıldı — Steam odalarında oda sahibi devri henüz yok"
		GameManager.LOADING.close(get_tree(), 0)
		GameManager.return_to_menu()
		return
	# Harita yüklemesi bitmeden bağlantı koptu (yükleme süresi aşıldı → host zorla attı, ya da host o arada çöktü):
	# yarım yüklenmiş oyuncuyla migration yapılmaz → ana menü
	if GameManager.state == GameManager.State.IN_GAME and not GameManager.match_live and not GameManager._local_loaded:
		GameManager.menu_notice = "Harita yüklenirken oyundan çıkarıldın (süre doldu ya da bağlantı koptu)"
		GameManager.LOADING.close(get_tree(), 0)
		GameManager.return_to_menu()
		return
	_is_migrating = true
	voice.reset()
	GameManager.reset_char_select_timer()  # eski host'un sayacı ekranda donup kalmasın

	# Peer kapandıktan sonra get_unique_id() hata verir — cache kullan
	var my_id := _local_id_cache
	_saved_team_id = players.get(my_id, {}).get("team_id", -1)
	_saved_character = players.get(my_id, {}).get("character", "")
	_saved_upgrades = players.get(my_id, {}).get("upgrades", {})
	_migration_players = players.duplicate(true)
	# Botlar migration'da SİLİNİR (kullanıcı kararı): anlık görüntüden çıkar → yeni host adayı da olamazlar,
	# tek-takım kontrolü de sadece insanlara bakar
	for pid: int in _migration_players.keys():
		if is_bot(pid):
			_migration_players.erase(pid)
	_migration_settings = room_settings.duplicate(true)
	_migration_addresses = peer_addresses.duplicate()
	_pending_migration_state = GameManager.get_migration_state()
	_strip_bots_from_migration_state(_pending_migration_state)
	# Disconnect anında oyun sürüyorsa ve geriye kesin olarak tek takım kaldıysa (kimse geri
	# bağlansa da sonuç değişmez), kazananı şimdiden işaretle — restore_from_migration haritayı
	# yeniden yükleyip loading perdesi açmadan doğrudan zaferi ilan edebilsin.
	if GameManager.state == GameManager.State.IN_GAME and get_migration_remaining_team_count() <= 1:
		if is_deathmatch():
			_pending_migration_state["instant_winner"] = -1
			if get_win_mode() == "cards":
				_pending_migration_state["instant_winner_peer"] = 1
		else:
			var winner := get_migration_winning_team()
			if winner >= 0:
				_pending_migration_state["instant_winner"] = winner
	var saved_room := room_name
	var saved_pw   := _pending_password  # Client sadece bunu bilir (password)
	_migration_room = saved_room
	_reconnect_attempts = 0

	# Bağlantıyı kapat
	if multiplayer.multiplayer_peer:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = null

	# Kalan peer'ları bul (eski host peer_id=1 hariç; botlar yukarıda zaten çıkarıldı)
	var remaining: Array = _migration_players.keys().filter(func(p): return p != 1)
	remaining.sort()

	if remaining.is_empty():
		# Kimse kalmadı, ana menüye dön
		_is_migrating = false
		players.clear()
		get_tree().change_scene_to_file("res://scenes/main/Main.tscn")
		return

	if my_id == remaining[0]:
		# Ben yeni host oluyorum
		await get_tree().create_timer(0.3).timeout
		if not create_server(local_player_name, saved_room, saved_pw):
			_is_migrating = false
			players.clear()
			GameManager.menu_notice = "Yeni sunucu başlatılamadı (port meşgul)"
			get_tree().change_scene_to_file("res://scenes/main/Main.tscn")
			return
		# Kendi player datasını migration bilgisiyle güncelle (karakter de korunur)
		players[1] = { "name": local_player_name, "team_id": _saved_team_id, "is_ready": false, "powers": PROFILE.get_powers() }
		# Karakter yalnız süren maça taşınır (lobiye dönülüyorsa bayat kalır)
		if not _saved_character.is_empty() and _pending_migration_state.get("game_state", -1) == GameManager.State.IN_GAME:
			players[1]["character"] = _saved_character
			players[1]["upgrades"] = PROFILE.sanitize(_saved_upgrades)
		# Oda ayarları (harita, takım boyutu) eski host'tan devralınır
		if not _migration_settings.is_empty():
			room_settings = _migration_settings.duplicate(true)
			room_settings["has_password"] = not saved_pw.is_empty()
		# Diğerleri yeniden bağlanırken oyun sürüyor olsa da kabul et
		_migration_window_until = Time.get_ticks_msec() + MIGRATION_WINDOW_MS
		emit_signal("player_list_updated")
		emit_signal("host_migrated")
		_is_migrating = false
		# Oyun durumuna göre sahneyi yönet
		var gstate = _pending_migration_state.get("game_state", GameManager.State.MENU)
		if gstate == GameManager.State.IN_GAME:
			GameManager.restore_from_migration(_pending_migration_state)
		elif gstate == GameManager.State.CHARACTER_SELECT:
			GameManager.abort_char_select_to_lobby()
		else:
			GameManager.state = GameManager.State.LOBBY
			get_tree().change_scene_to_file.call_deferred("res://scenes/ui/Lobby.tscn")
	else:
		# Yeni hostu bekle ve yeniden bağlan — önce bilinen IP'sine doğrudan, olmazsa LAN yayınıyla ara
		await get_tree().create_timer(1.5).timeout
		var direct: String = _migration_addresses.get(remaining[0], "")
		if is_valid_address(direct):
			join_server(direct, local_player_name, saved_pw)
		else:
			RoomManager.start_listening()
			_reconnect_loop(saved_room, saved_pw)


## Migration anlık görüntüsünden (GameManager.get_migration_state — isimle anahtarlı) bot kayıtlarını çıkarır.
## Bir insanla aynı adı taşıyan bot adı silinmez (insanın verisi korunsun).
func _strip_bots_from_migration_state(state: Dictionary) -> void:
	var human_names: Dictionary = {}
	var bot_names: Dictionary = {}
	for pid: int in players:
		var nm := String(players[pid].get("name", ""))
		if is_bot(pid):
			bot_names[nm] = true
		else:
			human_names[nm] = true
	for nm: String in human_names:
		bot_names.erase(nm)
	if bot_names.is_empty():
		return
	for key: String in ["positions", "stats_by_name"]:
		if state.has(key) and state[key] is Dictionary:
			var d: Dictionary = state[key]
			for nm: String in bot_names:
				d.erase(nm)


func _reconnect_loop(target_room: String, password: String) -> void:
	var timeout := 10.0
	var elapsed := 0.0
	while elapsed < timeout:
		await get_tree().create_timer(0.5).timeout
		elapsed += 0.5
		for room in RoomManager.discovered_rooms.values():
			if room.get("room_name", "") == target_room:
				RoomManager.stop_listening()
				join_server(room.get("ip", ""), local_player_name, password)
				return
	# Zaman aşımı: ana menüye dön
	_is_migrating = false
	RoomManager.stop_listening()
	players.clear()
	get_tree().change_scene_to_file("res://scenes/main/Main.tscn")


# ─────────────────────────────────────────────
# RPC: Oyuncu Kaydı
# ─────────────────────────────────────────────

@rpc("any_peer", "reliable")
func register_player(peer_id: int, player_name: String, password: String, saved_team_id: int = -1, saved_character: String = "", saved_upgrades: Dictionary = {}, powers: Dictionary = {}, client_version: String = "") -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender != 0 and peer_id != sender:
		return  # istemci başkasının peer_id'sini taklit edemez
	# Sürüm kontrolü (autoload/PatchBoot.gd — data/version.json): farklı sürümle oynamak senkron hatası yapar.
	# Eski istemci sürüm göndermez ("") → o da reddedilir.
	if client_version != PatchBoot.version:
		_reject_player.rpc_id(peer_id, "Oyun sürümün odanın sürümüyle uyuşmuyor. İkiniz de oyunu yeniden başlatıp güncellemeyi alın.")
		return
	# Şifre kontrolü + brute-force sınırı
	if not _room_password.is_empty() and password != _room_password:
		var fails: int = int(_pw_fail_counts.get(peer_id, 0)) + 1
		_pw_fail_counts[peer_id] = fails
		if fails <= 5:
			_reject_player.rpc_id(peer_id, "Yanlış şifre!")
		return
	_pw_fail_counts.erase(peer_id)
	# Oyun sürüyorsa yeni katılım yok — sadece host migration sonrası eski listeden geri dönenler (pencere içinde)
	var in_mig_window := Time.get_ticks_msec() < _migration_window_until
	var was_in_match := false
	if in_mig_window:
		for mp: Variant in _migration_players.values():
			if mp is Dictionary and String((mp as Dictionary).get("name", "")) == player_name:
				was_in_match = true
				break
	var reconnecting := in_mig_window and was_in_match
	if is_game_running() and not reconnecting:
		_reject_player.rpc_id(peer_id, "Oyun devam ediyor — bitince tekrar dene")
		return
	if players.size() >= get_max_players() and not reconnecting:
		_reject_player.rpc_id(peer_id, "Oda dolu")
		return
	# Migration sırasında eski takım + karakter bilgisini koru
	# Güç ağaçları hesap geneli → her katılımda oyuncunun kendi profilinden gelir (host ön koşulları doğrular)
	players[peer_id] = { "name": player_name, "team_id": saved_team_id, "is_ready": false, "powers": POWER_TREES.sanitize(powers), "steam_id": _steam_id_of(peer_id) }
	if not saved_character.is_empty() and GameManager.state == GameManager.State.IN_GAME:
		players[peer_id]["character"] = saved_character
		players[peer_id]["upgrades"] = PROFILE.sanitize(saved_upgrades)
	if reconnecting:
		GameManager.adopt_migrated_stats(peer_id, player_name)
	# Client adresini kaydet ve herkese yay (host migration'da doğrudan bağlantı için)
	var enet := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if enet and enet.get_peer(peer_id):
		peer_addresses[peer_id] = enet.get_peer(peer_id).get_remote_address()
		_sync_peer_addresses.rpc(peer_addresses)
	# Yeni oyuncuya mevcut listeyi + oda ayarlarını gönder, ardından kabul bildir
	receive_player_list.rpc_id(peer_id, players)
	_sync_room_settings.rpc_id(peer_id, room_settings)
	# _pending_migration_state migration anından kalan BAYAT bir anlık görüntü — disconnect_all() dışında hiç
	# temizlenmiyor. Maç migration sonrası bitip lobiye dönüldüyse hâlâ "game_state: IN_GAME" diyebilir; bu durumda
	# _accept_player gereksiz yere restore_from_migration'a girip joined_server hiç emit edilmez (host/client
	# ana menüde asılı kalır). Sadece GERÇEKTEN migration penceresi içinde VE maç hâlâ sürüyorsa gönder.
	var mig_state := _pending_migration_state if (reconnecting and GameManager.state == GameManager.State.IN_GAME) else {}
	_accept_player.rpc_id(peer_id, mig_state, room_name, RoomManager.room_code)
	# Diğer herkese güncel listeyi gönder
	_broadcast_player_list()
	emit_signal("player_list_updated")
	_chat_system("%s odaya katıldı", [player_name])


## Host: oyuncunun SteamID'si bağlantının kendisinden okunur (istemcinin beyanı değil); LAN'da 0. Kalıcı susturma bununla tutulur (MuteList).
func _steam_id_of(peer_id: int) -> int:
	if not RoomManager.is_steam():
		return 0
	if peer_id == 1:
		return SteamManager.steam_id
	var mp := multiplayer.multiplayer_peer
	return int(mp.call("get_steam_id_for_peer_id", peer_id)) if mp != null and mp.has_method("get_steam_id_for_peer_id") else 0


func _broadcast_player_list() -> void:
	receive_player_list.rpc(players)


@rpc("authority", "reliable")
func receive_player_list(player_list: Dictionary) -> void:
	players = player_list
	emit_signal("player_list_updated")


@rpc("authority", "reliable")
func _accept_player(migration_state: Dictionary = {}, p_room_name: String = "", p_room_code: String = "") -> void:
	# Oda bilgisini client'a aktar
	if not p_room_name.is_empty():
		room_name = p_room_name
	if not p_room_code.is_empty():
		RoomManager.room_code = p_room_code
	_is_migrating = false
	var gstate = migration_state.get("game_state", -1)
	if gstate == GameManager.State.IN_GAME:
		RoomManager.stop_listening()
		GameManager.restore_from_migration(migration_state)
	elif GameManager.state == GameManager.State.CHARACTER_SELECT:
		# Seçim sırasında oda sahibi değişti: yeni host lobide → biz de dönelim (yoksa seçim ekranında asılı kalınır)
		GameManager.abort_char_select_to_lobby()
	else:
		# Normal katılım veya lobby migration
		emit_signal("joined_server")


@rpc("authority", "reliable")
func _reject_player(reason: String) -> void:
	emit_signal("kicked", reason)
	_close_join_peer()


# ─────────────────────────────────────────────
# RPC: Takım Değiştir
# ─────────────────────────────────────────────

func request_change_team(team_id: int) -> void:
	var my_id := multiplayer.get_unique_id()
	if multiplayer.is_server():
		_change_team(my_id, team_id)
	else:
		_change_team.rpc_id(1, my_id, team_id)


@rpc("any_peer", "reliable")
func _change_team(peer_id: int, team_id: int) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender != 0 and sender != peer_id:
		return
	if is_game_running():
		return
	if not players.has(peer_id) or team_id < -1 or team_id >= TEAM_COUNT:
		return
	# Botun takımını sadece host (doğrudan çağrı) değiştirebilir; client RPC'si bot id'siyle gelirse reddedilir
	if is_bot(peer_id) and sender != 0:
		return
	# Takım boyutu sınırı host'ta da uygulanır (client UI'yi atlatmaya karşı)
	if team_id >= 0 and players[peer_id].get("team_id", -1) != team_id and get_team_count(team_id) >= get_team_size():
		return
	players[peer_id]["team_id"] = team_id
	_broadcast_player_list()
	emit_signal("player_list_updated")


# ─────────────────────────────────────────────
# RPC: Hazır Durumu
# ─────────────────────────────────────────────

func set_ready(is_ready: bool) -> void:
	var my_id := multiplayer.get_unique_id()
	if multiplayer.is_server():
		_set_ready_rpc(my_id, is_ready)
	else:
		_set_ready_rpc.rpc_id(1, my_id, is_ready)


@rpc("any_peer", "reliable")
func _set_ready_rpc(peer_id: int, is_ready: bool) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender != 0 and sender != peer_id:
		return
	if is_game_running():
		return
	if is_bot(peer_id):
		return  # botlar hep hazır
	if players.has(peer_id):
		players[peer_id]["is_ready"] = is_ready
		_broadcast_player_list()
		emit_signal("player_list_updated")


## Takım seçmemiş oyuncu var mı? Varken maç BAŞLATILMAZ (takımsız oyuncunun spawn noktası yok → harita ortasına düşerdi)
func has_unassigned_players() -> bool:
	for p: Dictionary in players.values():
		if int(p.get("team_id", -1)) < 0:
			return true
	return false


func _are_teams_balanced() -> bool:
	if is_deathmatch():
		var active := 0
		for p in players.values():
			if int(p.get("team_id", -1)) >= 0:
				active += 1
		return active >= 2
	var team_counts: Dictionary = {}
	for p in players.values():
		var tid: int = p.get("team_id", -1)
		if tid < 0:
			continue
		team_counts[tid] = team_counts.get(tid, 0) + 1
	if team_counts.size() < 2:
		return false
	var count: int = team_counts[team_counts.keys()[0]]
	for tid in team_counts:
		if team_counts[tid] != count:
			return false
	return true


# ─────────────────────────────────────────────
# Karakter Seçimi
# ─────────────────────────────────────────────

## Seçilen karakterin profil yükseltmeleri de gönderilir → players[peer]["upgrades"] (Player.initialize herkeste uygular)
func request_select_character(char_name: String) -> void:
	var my_id := get_local_id()
	var levels := PROFILE.get_levels(char_name)
	var powers := PROFILE.get_powers()
	if is_host():
		_apply_character_selection(my_id, char_name, levels, powers)
	else:
		_apply_character_selection.rpc_id(1, my_id, char_name, levels, powers)


@rpc("any_peer", "reliable")
func _apply_character_selection(peer_id: int, char_name: String, levels: Dictionary = {}, powers: Dictionary = {}) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender != 0 and sender != peer_id:
		return
	if GameManager.state != GameManager.State.CHARACTER_SELECT or GameManager.char_select_locked:
		return
	if not players.has(peer_id):
		return
	# Botların karakterini host assign_bot_characters ile atar — bu yoldan bot seçimi kabul edilmez
	if is_bot(peer_id):
		return
	if not PROFILE.CHARACTERS.has(char_name):
		return
	# Aynı takımda bu karakter alınmış mı kontrol et (Deathmatch'te kilit yok)
	if not is_deathmatch():
		var my_team: int = players[peer_id].get("team_id", -1)
		for other_id: int in players:
			if other_id == peer_id:
				continue
			# Botlar karakteri EN SONDA alır (assign_bot_characters) → çakışmada insan kazanır, bot yok sayılır
			if is_bot(other_id):
				continue
			var other: Dictionary = players[other_id]
			if other.get("team_id", -1) == my_team and other.get("character", "") == char_name:
				return  # Takım arkadaşı zaten almış
	players[peer_id]["character"] = char_name
	players[peer_id]["upgrades"] = PROFILE.sanitize(levels)
	players[peer_id]["powers"] = POWER_TREES.sanitize(powers)  # lobide profil değişmiş olabilir — maç başında tazele
	_broadcast_player_list()
	emit_signal("player_list_updated")
	GameManager.check_all_characters_selected()


# ─────────────────────────────────────────────
# Botlar — host Lobby'deki boş takım slotlarına ekler. Sadece host simüle eder (BotBrain).
# ─────────────────────────────────────────────

## Bot mu? Önce players kaydındaki bayrak (gerçek peer id'si BOT_ID_BASE'i aşabilir — kaydı olan insan hiç bot sayılmaz).
## Kaydı yoksa (ör. listeden yeni silinmiş): id BOT_ID_BASE üstündeyse ve bağlı gerçek bir peer değilse bot.
func is_bot(peer_id: int) -> bool:
	if players.has(peer_id):
		return bool(players[peer_id].get("is_bot", false))
	if peer_id < BOT_ID_BASE:
		return false
	return not _is_connected_peer(peer_id)


func _is_connected_peer(peer_id: int) -> bool:
	if not multiplayer.has_multiplayer_peer():
		return false
	return multiplayer.get_peers().has(peer_id)


## Host, maç dışı: takıma bot ekler. Takım ya da oda doluysa 0, başarılıysa bot id'si döner.
func add_bot(team_id: int) -> int:
	if not is_host() or is_game_running():
		return 0
	if team_id < 0 or team_id >= TEAM_COUNT:
		return 0
	# Botlar slot kaplar — takım boyutu ve oda kapasitesi insanlarla birlikte sayılır
	if get_team_count(team_id) >= get_team_size() or players.size() >= get_max_players():
		return 0
	# En küçük boş numara (bot silinip eklenince "BOT 1, BOT 2" sırası kısa kalsın)
	var n := 1
	while players.has(BOT_ID_BASE + n) or _is_connected_peer(BOT_ID_BASE + n):
		n += 1
	var bot_id := BOT_ID_BASE + n
	players[bot_id] = {
		"name": BOT_NAME_FORMAT % n, "team_id": team_id, "is_ready": true, "character": "",
		"is_bot": true, "upgrades": {}, "powers": {},
	}
	_broadcast_player_list()
	emit_signal("player_list_updated")
	return bot_id


## Host, maç dışı: botu odadan çıkarır.
func remove_bot(peer_id: int) -> void:
	if not is_host() or is_game_running():
		return
	if not players.has(peer_id) or not is_bot(peer_id):
		return
	players.erase(peer_id)
	_broadcast_player_list()
	emit_signal("player_list_updated")


func get_bot_ids() -> Array[int]:
	var out: Array[int] = []
	for pid: int in players:
		if is_bot(pid):
			out.append(pid)
	out.sort()
	return out


## Host: her bota takımında insanların / diğer botların kullanmadığı rastgele bir karakter atar (önceki atamalar
## yok sayılır — her çağrıda baştan dağıtılır), listeyi yayınlar. İnsanlar seçimini bitirdikten SONRA çağrılır.
func assign_bot_characters() -> void:
	if not is_host():
		return
	var bots := get_bot_ids()
	if bots.is_empty():
		return
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	# Takım başına alınmış karakterler — önce insanlar
	var taken_by_team: Dictionary = {}  # team_id → Array[String]
	for pid: int in players:
		if is_bot(pid):
			continue
		var t := int(players[pid].get("team_id", -1))
		var c := String(players[pid].get("character", ""))
		if t < 0 or c.is_empty():
			continue
		if not taken_by_team.has(t):
			taken_by_team[t] = []
		(taken_by_team[t] as Array).append(c)
	for bid: int in bots:
		var pick: String
		if is_deathmatch():
			pick = PROFILE.CHARACTERS[rng.randi_range(0, PROFILE.CHARACTERS.size() - 1)]
		else:
			var t := int(players[bid].get("team_id", -1))
			if not taken_by_team.has(t):
				taken_by_team[t] = []
			var taken: Array = taken_by_team[t]
			var free: Array[String] = []
			for c: String in PROFILE.CHARACTERS:
				if not taken.has(c):
					free.append(c)
			# Takım boyutu en fazla 5 = karakter sayısı → normalde boş karakter hep vardır; yine de tükenirse tekrar kullan
			var pool: Array[String] = free if not free.is_empty() else PROFILE.CHARACTERS
			pick = pool[rng.randi_range(0, pool.size() - 1)]
			taken.append(pick)
		players[bid]["character"] = pick
		players[bid]["upgrades"] = {}  # botlar yükseltmesiz (taban istatistik)
		players[bid]["powers"] = {}
	_broadcast_player_list()
	emit_signal("player_list_updated")


# ─────────────────────────────────────────────
# Sohbet — client → host (_chat_request) → host doğrular → ilgili peer'lara (_chat_receive)
# Gönderen kimliği RPC sender id'den alınır (client sahte isim/takım yollayamaz).
# ─────────────────────────────────────────────

## channel: "all" (herkes) veya "team" (sadece kendi takımı; takımsızın takım mesajı KİMSEYE gitmez)
func send_chat(text: String, channel: String = "all") -> void:
	var clean := text.strip_edges()
	if clean.is_empty() or not multiplayer.has_multiplayer_peer():
		return
	if is_host():
		_chat_request(clean, channel)
	else:
		_chat_request.rpc_id(1, clean, channel)


@rpc("any_peer", "reliable")
func _chat_request(text: String, channel: String) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender == 0:
		sender = 1  # host kendi mesajını doğrudan çağırdı
	if not players.has(sender):
		return
	var now := Time.get_ticks_msec()
	if now - int(_chat_last_ms.get(sender, -100000)) < CHAT_MIN_INTERVAL_MS:
		return
	_chat_last_ms[sender] = now

	var clean := text.strip_edges().substr(0, CHAT_MAX_LEN)
	if clean.is_empty():
		return
	var team: int = players[sender].get("team_id", -1)
	if channel == "team" and team < 0:
		return   # takımsızın takım mesajı herkese sızmasın (uyarıyı ChatBox gösterir)
	if channel != "team":
		channel = "all"
	var msg := {
		"sender": sender, "name": players[sender].get("name", "???"),
		"team": team, "channel": channel, "text": clean,
		"steam_id": int(players[sender].get("steam_id", 0)),   # gönderen ayrılsa da susturma sürsün (MuteList)
	}
	for pid: int in players:
		if channel == "team" and players[pid].get("team_id", -1) != team:
			continue
		_chat_deliver_to(pid, msg)


## Host: herkese sistem mesajı (katıldı/ayrıldı vb.). `text` biçim dizgisi (çeviri anahtarı), `args` içine konacak
## değerler — çeviri ALAN tarafta yapılır (ChatBox._format: tr(text) % args), her oyuncu kendi dilinde görür.
func _chat_system(text: String, args: Array = []) -> void:
	if not multiplayer.is_server():
		return
	var msg := {"sender": 0, "name": "", "team": -1, "channel": "system", "text": text, "args": args}
	for pid: int in players:
		_chat_deliver_to(pid, msg)


func _chat_deliver_to(pid: int, msg: Dictionary) -> void:
	if is_bot(pid):
		return  # bot gerçek peer değil — rpc_id atılamaz
	if pid == 1:
		_chat_receive(msg)
	else:
		_chat_receive.rpc_id(pid, msg)


@rpc("authority", "reliable")
func _chat_receive(msg: Dictionary) -> void:
	chat_history.append(msg)
	if chat_history.size() > CHAT_HISTORY_MAX:
		chat_history.pop_front()
	emit_signal("chat_received", msg)


# ─────────────────────────────────────────────
# Oda Ayarları — harita, takım boyutu (2v2v2v2 … 5v5v5v5), şifre. Sadece host değiştirir.
# ─────────────────────────────────────────────

static func _default_settings() -> Dictionary:
	return {"map": MAPS[0]["id"], "team_size": TEAM_SIZE_MAX, "has_password": false,
		"play_mode": "team", "win_mode": "cards", "card_count": 1, "match_minutes": MATCH_MINUTES_DEFAULT,
		"powers": true, "power_mode": "normal", "weapon_mode": "normal",
		"bot_difficulty": BOT_DIFFICULTY_DEFAULT}


## Özel güç modu: "normal" (yerde doğar), "unlimited" (B ile sınırsız seçim + güce özel bekleme), "off" (kapalı)
const POWER_MODES: Array[String] = ["normal", "unlimited", "off"]


## Bot zorluğu (oda kuralı — botları sadece host simüle eder; değerler BotBrain.DIFFICULTY)
const BOT_DIFFICULTIES: Array[String] = ["easy", "medium", "hard"]
const BOT_DIFFICULTY_DEFAULT := "hard"


func get_bot_difficulty() -> String:
	var d := String(room_settings.get("bot_difficulty", BOT_DIFFICULTY_DEFAULT))
	return d if BOT_DIFFICULTIES.has(d) else BOT_DIFFICULTY_DEFAULT


func set_bot_difficulty(d: String) -> void:
	if not is_host() or is_game_running() or not BOT_DIFFICULTIES.has(d):
		return
	room_settings["bot_difficulty"] = d
	_push_settings()


# Oda kuralları getter'ları — anahtar yoksa varsayılan (eski sürüm host'larla uyum)
func get_play_mode() -> String:
	var pm := String(room_settings.get("play_mode", ""))
	if pm == "deathmatch" or String(room_settings.get("win_mode", "")) == "deathmatch":
		return "deathmatch"
	return "team"


func set_play_mode(mode: String) -> void:
	if not is_host() or is_game_running() or not (mode in ["team", "deathmatch"]):
		return
	room_settings["play_mode"] = mode
	_push_settings()


func get_win_mode() -> String:
	var m := String(room_settings.get("win_mode", "cards"))
	return "timed" if (m == "timed" or m == "deathmatch") else "cards"


func is_deathmatch() -> bool:
	return get_play_mode() == "deathmatch"


## İki oyuncu aynı tarafta (dost) mı? Deathmatch'te herkes tek: sadece kendisi dosttur.
func are_allies(peer_a: int, peer_b: int) -> bool:
	if peer_a == peer_b:
		return true
	if is_deathmatch():
		return false
	var ta := int(players.get(peer_a, {}).get("team_id", -1))
	var tb := int(players.get(peer_b, {}).get("team_id", -1))
	return ta >= 0 and ta == tb


func get_card_count() -> int:
	if is_deathmatch():
		return 1  # Ölüm Maçı + Kartlı: her zaman tek kart
	return clampi(int(room_settings.get("card_count", 1)), CARD_COUNT_MIN, CARD_COUNT_MAX)


func get_match_minutes() -> int:
	return clampi(int(room_settings.get("match_minutes", MATCH_MINUTES_DEFAULT)), MATCH_MINUTES_MIN, MATCH_MINUTES_MAX)


func get_weapon_mode() -> String:
	var m := String(room_settings.get("weapon_mode", "normal"))
	return m if m == "knife" else "normal"


func get_power_mode() -> String:
	if room_settings.has("power_mode"):
		var m := String(room_settings.get("power_mode", "normal"))
		if POWER_MODES.has(m):
			return m
	return "normal" if bool(room_settings.get("powers", true)) else "off"


func is_unlimited_powers() -> bool:
	return get_power_mode() == "unlimited"


func set_power_mode(mode: String) -> void:
	if not is_host() or is_game_running() or not POWER_MODES.has(mode):
		return
	room_settings["power_mode"] = mode
	room_settings["powers"] = mode != "off"
	_push_settings()


## Bıçak modunda da açılabilir (kullanıcı isteği); bıçakta sadece ÖZEL SİLAH doğmaz/seçilmez (tüfek yok)
func powers_enabled() -> bool:
	return get_power_mode() != "off"


func set_powers(enabled: bool) -> void:
	set_power_mode("normal" if enabled else "off")


func set_win_mode(mode: String) -> void:
	if not is_host() or is_game_running():
		return
	if mode == "deathmatch":
		room_settings["play_mode"] = "deathmatch"
		room_settings["win_mode"] = "timed"
	elif mode in ["cards", "timed"]:
		room_settings["win_mode"] = mode
	else:
		return
	_push_settings()


func set_card_count(n: int) -> void:
	if not is_host() or is_game_running():
		return
	room_settings["card_count"] = clampi(n, CARD_COUNT_MIN, CARD_COUNT_MAX)
	_push_settings()


func set_match_minutes(m: int) -> void:
	if not is_host() or is_game_running():
		return
	room_settings["match_minutes"] = clampi(m, MATCH_MINUTES_MIN, MATCH_MINUTES_MAX)
	_push_settings()


func set_weapon_mode(mode: String) -> void:
	if not is_host() or is_game_running() or (mode != "normal" and mode != "knife"):
		return
	room_settings["weapon_mode"] = mode
	_push_settings()


func get_team_size() -> int:
	return clampi(int(room_settings.get("team_size", TEAM_SIZE_MAX)), TEAM_SIZE_MIN, get_map_max_team())


## Seçili (veya verilen) haritanın izin verdiği en büyük takım boyutu
func get_map_max_team(map_id: String = "") -> int:
	return clampi(int(get_map_info(map_id).get("max_team", TEAM_SIZE_MAX)), TEAM_SIZE_MIN, TEAM_SIZE_MAX)


func get_max_players() -> int:
	return TEAM_COUNT * get_team_size()


func get_team_count(team_id: int) -> int:
	var n := 0
	for p: Dictionary in players.values():
		if p.get("team_id", -1) == team_id:
			n += 1
	return n


func get_map_info(map_id: String = "") -> Dictionary:
	var id := map_id if not map_id.is_empty() else String(room_settings.get("map", ""))
	for m: Dictionary in MAPS:
		if m["id"] == id:
			return m
	return MAPS[0]


## "5v5v5v5"
func get_format_text(size: int = -1) -> String:
	var s := size if size > 0 else get_team_size()
	var parts: PackedStringArray = []
	for i in TEAM_COUNT:
		parts.append(str(s))
	return "v".join(parts)


func is_game_running() -> bool:
	return GameManager.state == GameManager.State.CHARACTER_SELECT or GameManager.state == GameManager.State.IN_GAME


## Oda listesi (RoomManager broadcast) için durum özeti
func get_room_status() -> Dictionary:
	return {
		"team_size": get_team_size(), "max_players": get_max_players(),
		"map_name": get_map_info()["name"], "state": "game" if is_game_running() else "lobby",
		"powers": powers_enabled(), "power_mode": get_power_mode(), "weapon_mode": get_weapon_mode(),
		"play_mode": get_play_mode(), "win_mode": get_win_mode(),
		"card_count": get_card_count(), "match_minutes": get_match_minutes(), "bot_difficulty": get_bot_difficulty(),
	}


func set_team_size(size: int) -> void:
	if not is_host() or is_game_running():
		return
	room_settings["team_size"] = clampi(size, TEAM_SIZE_MIN, get_map_max_team())
	_enforce_team_size()
	_push_settings()


func set_map(map_id: String) -> void:
	if not is_host() or is_game_running():
		return
	room_settings["map"] = get_map_info(map_id)["id"]
	# Harita daha küçük formatı kaldırıyorsa takım boyutu kırpılır (ör. Elçilik en fazla 3v3v3v3)
	var max_team := get_map_max_team()
	if int(room_settings.get("team_size", TEAM_SIZE_MAX)) > max_team:
		room_settings["team_size"] = max_team
		_enforce_team_size()
	_push_settings()


## Boş string = şifreyi kaldır
func set_room_password(password: String) -> void:
	if not is_host():
		return
	_room_password = password.strip_edges()
	_pending_password = _room_password  # host migration'da yeni host bu şifreyle oda kurar
	RoomManager.room_password = _room_password
	room_settings["has_password"] = not _room_password.is_empty()
	# Oda üyeleri yeni şifreyi bilsin — host değişirse yeni host aynı şifreyle kurar, diğerleri onunla bağlanır
	if multiplayer.get_peers().size() > 0:
		_sync_password.rpc(_room_password)
	_push_settings()


func get_room_password() -> String:
	return _room_password if is_host() else ""


@rpc("authority", "reliable")
func _sync_peer_addresses(addresses: Dictionary) -> void:
	peer_addresses = addresses.duplicate()


@rpc("authority", "reliable")
func _sync_password(password: String) -> void:
	_pending_password = password


## Takım boyutu küçülünce fazla oyuncular (en son katılanlar) takımsıza düşer.
## Önce botlar gider (sıralamada en sona konur) ve takımsız kalmak yerine odadan SİLİNİR.
func _enforce_team_size() -> void:
	var size := get_team_size()
	var changed := false
	for tid in TEAM_COUNT:
		var members: Array = players.keys().filter(func(pid): return players[pid].get("team_id", -1) == tid)
		members.sort_custom(_bots_last)
		while members.size() > size:
			var pid: int = members.pop_back()
			if is_bot(pid):
				players.erase(pid)
			else:
				players[pid]["team_id"] = -1
				players[pid]["is_ready"] = false
			changed = true
	if changed:
		_broadcast_player_list()
		emit_signal("player_list_updated")


## _enforce_team_size sıralaması: insanlar id'ye göre önde, botlar sonda (pop_back önce botu atar)
func _bots_last(a: int, b: int) -> bool:
	var ba := is_bot(a)
	var bb := is_bot(b)
	if ba != bb:
		return bb
	return a < b


## Host: maç bitip lobiye dönülünce rövanş için oyuncuları hazırla — hazır/karakter sıfırlanır, takım KORUNUR.
## Botlar hazır kalır, karakterleri sonraki maçta assign_bot_characters ile yeniden atanır.
func reset_for_rematch() -> void:
	if not is_host():
		return
	for pid in players:
		players[pid]["is_ready"] = is_bot(pid)
		if players[pid].has("character"):
			players[pid]["character"] = ""
	_broadcast_player_list()
	emit_signal("player_list_updated")


func _push_settings() -> void:
	if multiplayer.has_multiplayer_peer() and multiplayer.get_peers().size() > 0:
		_sync_room_settings.rpc(room_settings)
	else:
		_sync_room_settings(room_settings)


@rpc("authority", "call_local", "reliable")
func _sync_room_settings(settings: Dictionary) -> void:
	room_settings = settings.duplicate(true)
	emit_signal("room_settings_changed")


# ─────────────────────────────────────────────
# Yardımcı
# ─────────────────────────────────────────────

func get_local_id() -> int:
	if multiplayer.has_multiplayer_peer():
		return multiplayer.get_unique_id()
	return _local_id_cache


func is_host() -> bool:
	# Host migration sırasında peer kısa süre null — is_server() o an "No multiplayer peer" hatası basıyordu
	if not multiplayer.has_multiplayer_peer():
		return false
	return multiplayer.is_server()


func get_player_count() -> int:
	return players.size()
