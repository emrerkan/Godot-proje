## RoomManager.gd
## Oda keşfi ve oda kodu yönetimi — iki taşıma: LAN (UDP broadcast) ve STEAM (Steam lobileri, autoload/SteamManager.gd).
## LAN oda kodu = host IPv4 → base-32 (7 hane). STEAM oda kodu = rastgele 6 hane, lobi verisinde (KOD İLE KATIL arar).
## Steam odaları discovered_rooms'a LAN'la AYNI alanlarla girer; "ip" alanı "steam:<lobi_id>" → NetworkManager.join_server
## bu öneki görünce Steam'le bağlanır (MainMenu ikisini ayırt etmeden kullanır).

extends Node

signal rooms_updated
signal transport_changed

enum Transport { LAN, STEAM }
var transport: Transport = Transport.LAN
const SETTINGS_PATH := "user://settings.cfg"
const STEAM_CODE_LEN := 6
const STEAM_LIST_INTERVAL := 4.0     # sn — Steam lobi listesi yenileme
const STEAM_META_INTERVAL := 2.0     # sn — host oda bilgisini lobiye yazar (değiştiyse)
var steam_lobby_id := 0
var _steam_listen := false
var _steam_list_timer := 0.0
var _steam_meta_timer := 0.0
var _steam_meta_cache := ""
var _steam_creating := false

const DISCOVERY_PORT    := 7778
## Aynı bilgisayarda birden fazla oyun penceresi: bir UDP portunu (Windows'ta) tek süreç dinleyebiliyor.
## Dinleyici bu listeden ilk boş portu alır, host yayını HEPSİNE gönderir → her pencere odaları görür.
const DISCOVERY_PORTS: Array[int] = [7778, 7779, 7780, 7781]
const LISTEN_RETRY := 1.0          # tüm portlar doluysa tekrar deneme aralığı (sn)
const BROADCAST_INTERVAL := 2.0
const ROOM_STALE_MS     := 7000

## Belirsiz karakter içermeyen 32-karakter alfabe (0,1,I,O çıkarıldı)
const ALPHA := "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"

## Host bilgileri
var room_name:     String = ""
var room_code:     String = ""
var room_password: String = ""

## Keşfedilen odalar: code → {name, code, has_password, player_count, ip, _ts}
var discovered_rooms: Dictionary = {}

var _broadcast_sock: PacketPeerUDP = null
var _listen_sock:    PacketPeerUDP = null
var _broadcast_timer: float = 0.0
var _stale_accum:     float = 0.0
var _is_hosting:   bool = false
var _is_listening: bool = false
var _want_listening: bool = false   # dinlemek isteniyor ama port alınamadıysa _process tekrar dener
var _retry_timer: float = 0.0
var listen_port: int = -1           # şu an dinlenen port (-1 = dinlenemiyor)


func _ready() -> void:
	var cfg := ConfigFile.new()
	var pref := "steam"
	if cfg.load(SETTINGS_PATH) == OK:
		pref = String(cfg.get_value("net", "transport", "steam"))
	transport = Transport.STEAM if (SteamManager.is_available and pref != "lan") else Transport.LAN


func is_steam() -> bool:
	return transport == Transport.STEAM


## Menüdeki STEAM | LAN seçici. Steam kullanılamıyorsa STEAM seçilemez. Tercih settings.cfg [net] transport.
func set_transport(t: Transport) -> void:
	if t == Transport.STEAM and not SteamManager.is_available:
		return
	if t == transport:
		return
	var was_wanted := _want_listening
	stop_listening()
	transport = t
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value("net", "transport", "steam" if t == Transport.STEAM else "lan")
	cfg.save(SETTINGS_PATH)
	if was_wanted:
		start_listening()
	transport_changed.emit()
	rooms_updated.emit()


func _process(delta: float) -> void:
	if _steam_listen:
		_steam_list_timer -= delta
		if _steam_list_timer <= 0.0:
			_steam_list_timer = STEAM_LIST_INTERVAL
			_poll_steam_lobbies()
	if _is_hosting and steam_lobby_id != 0:
		_steam_meta_timer -= delta
		if _steam_meta_timer <= 0.0:
			_steam_meta_timer = STEAM_META_INTERVAL
			_sync_steam_meta()

	if _want_listening and not _is_listening:
		_retry_timer -= delta
		if _retry_timer <= 0.0:
			_retry_timer = LISTEN_RETRY
			_try_bind()

	if _is_hosting and _broadcast_sock:
		_broadcast_timer += delta
		if _broadcast_timer >= BROADCAST_INTERVAL:
			_broadcast_timer = 0.0
			_send_broadcast()

	if _is_listening and _listen_sock:
		_receive_broadcasts()
		_stale_accum += delta
		if _stale_accum >= 3.0:
			_stale_accum = 0.0
			_prune_stale()


# ─────────────────────────────────────────────
# Genel API
# ─────────────────────────────────────────────

## Host: oda oluştur, 7 haneli kodu döndür
func create_room(p_name: String, p_password: String) -> String:
	room_name     = p_name
	room_password = p_password
	_is_hosting   = true
	if is_steam():
		room_code = _random_code(STEAM_CODE_LEN)
		_create_steam_lobby()
		return room_code
	room_code     = _ip_to_code(_get_local_ip())
	_broadcast_sock = PacketPeerUDP.new()
	_broadcast_sock.set_broadcast_enabled(true)
	_broadcast_timer = BROADCAST_INTERVAL  # İlk broadcast hemen
	return room_code


## Client: LAN odaları dinlemeye başla (port alınamazsa arka planda tekrar dener)
func start_listening() -> void:
	_want_listening = true
	if is_steam():
		if not _steam_listen:
			_steam_listen = true
			_steam_list_timer = 0.0  # ilk liste hemen
			rooms_updated.emit()
		return
	if _is_listening:
		return
	_try_bind()


func _try_bind() -> void:
	for port in DISCOVERY_PORTS:
		var sock := PacketPeerUDP.new()
		if sock.bind(port) == OK:
			_listen_sock = sock
			listen_port = port
			_is_listening = true
			emit_signal("rooms_updated")  # arayüz durum yazısını güncellesin
			return
	listen_port = -1


## "Yenile": listeyi temizle, dinlemeyi baştan kur (port boşaldıysa artık alınır) — odalar ≤2 sn içinde yeniden gelir
func refresh() -> void:
	var was_wanted := _want_listening
	stop_listening()
	if was_wanted:
		start_listening()
	emit_signal("rooms_updated")


func is_listening() -> bool:
	return SteamManager.is_available if is_steam() else _is_listening


func stop_hosting() -> void:
	_is_hosting = false
	if _broadcast_sock:
		_broadcast_sock.close()
		_broadcast_sock = null
	room_name = ""
	room_code = ""
	room_password = ""
	steam_lobby_id = 0
	_steam_meta_cache = ""
	SteamManager.leave_lobby()


func stop_listening() -> void:
	_is_listening = false
	_want_listening = false
	_steam_listen = false
	listen_port = -1
	if _listen_sock:
		_listen_sock.close()
		_listen_sock = null
	discovered_rooms.clear()


## Kod'dan IP çöz: keşfedilen listeden → base-32 decode → direkt IP fallback
func get_ip_for_code(code: String) -> String:
	var upper := code.strip_edges().to_upper()
	if discovered_rooms.has(upper):
		return discovered_rooms[upper].get("ip", "")
	if is_steam() and upper.length() == STEAM_CODE_LEN:
		return "steamcode:" + upper  # listede yok → NetworkManager Steam'de kodla arar
	if upper.length() == 7:
		var decoded := _code_to_ip(upper)
		if not decoded.is_empty():
			return decoded
	return code.strip_edges()  # Direkt IP girilmişse (localhost testi)


## HIZLI KATIL adayları: şifresiz, lobide bekleyen, yeri olan, aynı sürümdeki odalar — en kalabalık önce
## (maç en çabuk orada başlar; eşitlikte rastgele). `skip` = bu aramada denenmiş kodlar (code → true).
func quick_join_candidates(skip: Dictionary = {}) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for code: String in discovered_rooms:
		var r: Dictionary = discovered_rooms[code]
		if skip.has(code) or bool(r.get("has_password", false)) or str(r.get("state", "lobby")) != "lobby":
			continue
		if int(r.get("player_count", 0)) >= int(r.get("max_players", NetworkManager.MAX_PLAYERS)):
			continue
		if str(r.get("version", PatchBoot.version)) != PatchBoot.version:
			continue
		out.append(r)
	out.shuffle()
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.get("player_count", 0)) > int(b.get("player_count", 0)))
	return out


# ─────────────────────────────────────────────
# UDP
# ─────────────────────────────────────────────

func _send_broadcast() -> void:
	var info := {
		"room_name":    room_name,
		"room_code":    room_code,
		"has_password": not room_password.is_empty(),
		"player_count": NetworkManager.get_player_count(),
		"version":      PatchBoot.version,
	}
	# Oda özellikleri: team_size, max_players, map_name, state ("lobby"/"game") — ana menü listesi gösterir
	info.merge(NetworkManager.get_room_status())
	var data := JSON.stringify(info).to_utf8_buffer()
	for port in DISCOVERY_PORTS:
		_broadcast_sock.set_dest_address("255.255.255.255", port)
		_broadcast_sock.put_packet(data)


func _receive_broadcasts() -> void:
	while _listen_sock.get_available_packet_count() > 0:
		var pkt    := _listen_sock.get_packet()
		var sender := _listen_sock.get_packet_ip()
		var parsed  = JSON.parse_string(pkt.get_string_from_utf8())
		if not (parsed is Dictionary) or not parsed.has("room_code"):
			continue
		parsed["ip"]  = sender
		parsed["_ts"] = Time.get_ticks_msec()
		discovered_rooms[parsed["room_code"]] = parsed
		emit_signal("rooms_updated")


func _prune_stale() -> void:
	var now     := Time.get_ticks_msec()
	var changed := false
	for code in discovered_rooms.keys():
		if now - int(discovered_rooms[code].get("_ts", 0)) > ROOM_STALE_MS:
			discovered_rooms.erase(code)
			changed = true
	if changed:
		emit_signal("rooms_updated")


# ─────────────────────────────────────────────
# Kod ↔ IP  (base-32, 7 hane)
# 32^7 = 34 milyar > 4.3 milyar (IPv4 maks)
# ─────────────────────────────────────────────

func _ip_to_code(ip: String) -> String:
	var parts := ip.split(".")
	if parts.size() != 4:
		return _random_code()
	var n: int = (int(parts[0]) << 24) | (int(parts[1]) << 16) | (int(parts[2]) << 8) | int(parts[3])
	var code := ""
	for i in range(7):
		code = ALPHA[n % 32] + code
		n >>= 5
	return code


func _code_to_ip(code: String) -> String:
	if code.length() != 7:
		return ""
	var n: int = 0
	for ch in code:
		var idx := ALPHA.find(ch)
		if idx < 0:
			return ""
		n = (n << 5) | idx
	return "%d.%d.%d.%d" % [(n >> 24) & 0xFF, (n >> 16) & 0xFF, (n >> 8) & 0xFF, n & 0xFF]


func _random_code(length: int = 7) -> String:
	var code := ""
	for i in range(length):
		code += ALPHA[randi() % 32]
	return code


func _get_local_ip() -> String:
	for addr in IP.get_local_addresses():
		if ":" in addr:  # IPv6 atla
			continue
		if addr.begins_with("192.168.") or addr.begins_with("10.") or addr.begins_with("172."):
			return addr
	return "127.0.0.1"


# ─────────────────────────────────────────────
# Steam
# ─────────────────────────────────────────────

func _create_steam_lobby() -> void:
	_steam_creating = true
	var id: int = await SteamManager.create_lobby(NetworkManager.MAX_PLAYERS, room_code)
	_steam_creating = false
	if not _is_hosting:  # bu arada odadan çıkıldı
		if id != 0:
			SteamManager.leave_lobby()
		return
	if id == 0:
		NetworkManager._chat_system("Steam odası oluşturulamadı — arkadaşların odayı listede göremez")
		return
	steam_lobby_id = id
	_steam_meta_timer = 0.0
	_sync_steam_meta()


## Host: oda bilgisini (LAN yayınıyla aynı alanlar) lobi verisine yazar — sadece değiştiyse
func _sync_steam_meta() -> void:
	var info := {
		"room_name":    room_name,
		"room_code":    room_code,
		"has_password": not room_password.is_empty(),
		"player_count": NetworkManager.get_player_count(),
		"version":      PatchBoot.version,
	}
	info.merge(NetworkManager.get_room_status())
	var json := JSON.stringify(info)
	if json == _steam_meta_cache:
		return
	_steam_meta_cache = json
	SteamManager.set_lobby_data(SteamManager.KEY_INFO, json)


func _poll_steam_lobbies() -> void:
	var lobbies: Array = await SteamManager.request_lobbies()
	if not _steam_listen:
		return
	var fresh: Dictionary = {}
	for l: Dictionary in lobbies:
		var info: Dictionary = l["info"]
		if info.is_empty() or not info.has("room_code"):
			continue  # bilgisi henüz yazılmamış lobi
		info["ip"] = "steam:%d" % int(l["lobby_id"])
		info["lobby_id"] = int(l["lobby_id"])
		info["transport"] = "steam"
		info["_ts"] = Time.get_ticks_msec()
		fresh[String(info["room_code"])] = info
	discovered_rooms = fresh
	rooms_updated.emit()
