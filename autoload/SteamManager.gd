## SteamManager.gd (Autoload — RoomManager/NetworkManager'dan ÖNCE)
## Tüm Steam (GodotSteam GDExtension) çağrıları burada. Steam'e SADECE dinamik erişilir (Engine.get_singleton /
## ClassDB) → eklenti/DLL yoksa da betik derlenir, oyun LAN'a düşer.
## Test kimliği AppID 480 (Spacewar). Kendi AppID alınınca yalnız STEAM_APP_ID değişir (+ steam_appid.txt).
## Plan: docs/STEAM_MULTIPLAYER_VE_PATCHER_PLANI.md

extends Node

## Arkadaş daveti ("Oyuna katıl") veya +connect_lobby → MainMenu yakalar (menü açık değilse pending_invite'te bekler)
signal invite_received(lobby_id: int)

const STEAM_APP_ID := 480
## 480 herkesin ortak test kimliği → odalarımız bu gizli etiketle işaretlenir, liste yalnız bunları getirir
const GAME_LOBBY_TAG := "TacticalDark_v1"
const KEY_TAG := "td_tag"
const KEY_CODE := "td_code"
const KEY_INFO := "td_info"     # oda bilgisi JSON (RoomManager.discovered_rooms ile aynı alanlar)
const OP_TIMEOUT := 12.0        # sn — lobi oluşturma/katılma/liste cevabı
const RESULT_OK := 1            # Steam EResult k_EResultOK
const ENTER_SUCCESS := 1        # k_EChatRoomEnterResponseSuccess

var is_available := false
## Steam neden kullanılamıyor (menüde gösterilir) — "" = kullanılabilir
var unavailable_reason := ""
var steam_id := 0
var persona_name := ""
## Şu an içinde olduğumuz lobi (host ya da istemci), 0 = yok
var lobby_id := 0
## Menü açık değilken gelen davet (MainMenu açılınca tüketir)
var pending_invite := 0

var _steam: Object = null
var _list_busy := false


func _ready() -> void:
	if _lan_forced():
		unavailable_reason = "LAN modu zorunlu (komut satırı)"
		return
	if not Engine.has_singleton("Steam"):
		unavailable_reason = "Steam eklentisi yüklenemedi"
		return
	_steam = Engine.get_singleton("Steam")
	var res: Variant = _steam.call("steamInitEx", STEAM_APP_ID, false)
	var status := -1
	var verbal := ""
	if res is Dictionary:
		status = int((res as Dictionary).get("status", -1))
		verbal = String((res as Dictionary).get("verbal", ""))
	elif res is int:
		status = int(res)
	if status != 0:
		unavailable_reason = "Steam açık değil"
		print("SteamManager: Steam başlatılamadı (%d) %s — LAN" % [status, verbal])
		_steam = null
		return
	is_available = true
	steam_id = int(_steam.call("getSteamID"))
	persona_name = String(_steam.call("getPersonaName"))
	_steam.call("initRelayNetworkAccess")  # SDR relay ağını önceden hazırla (ilk bağlantı hızlansın)
	_steam.connect("join_requested", _on_join_requested)
	print("SteamManager: Steam hazır — %s (AppID %d)" % [persona_name, STEAM_APP_ID])
	_check_command_line()


func _process(_delta: float) -> void:
	if is_available:
		_steam.call("run_callbacks")


## Steam hiç başlatılmaz: --lan / --no-steam / --sysbench / headless (testler). Headless'ta test için --steam-force.
static func _lan_forced() -> bool:
	var args := OS.get_cmdline_args() + OS.get_cmdline_user_args()
	if args.has("--lan") or args.has("--no-steam") or args.has("--sysbench"):
		return true
	return DisplayServer.get_name() == "headless" and not args.has("--steam-force")


# ─────────────────────────────────────────────
# Lobi
# ─────────────────────────────────────────────

## Herkese açık lobi kurar, etiket + kodu yazar. Lobi id'si döner (0 = başarısız).
func create_lobby(max_members: int, code: String) -> int:
	if not is_available:
		return 0
	leave_lobby()
	_steam.call("createLobby", _const("LOBBY_TYPE_PUBLIC", 2), clampi(max_members, 1, 250))
	var r: Variant = await _await_signal("lobby_created")
	if r == null or int(r[0]) != RESULT_OK:
		print("SteamManager: lobi kurulamadı ", r)
		return 0
	lobby_id = int(r[1])
	_steam.call("setLobbyData", lobby_id, KEY_TAG, GAME_LOBBY_TAG)
	_steam.call("setLobbyData", lobby_id, KEY_CODE, code)
	_steam.call("setLobbyJoinable", lobby_id, true)
	return lobby_id


## Lobiye girer; başarılıysa true. Bağlanılacak host = get_lobby_owner().
func join_lobby(p_lobby_id: int) -> bool:
	if not is_available or p_lobby_id == 0:
		return false
	leave_lobby()
	_steam.call("joinLobby", p_lobby_id)
	var r: Variant = await _await_signal("lobby_joined", func(a: Array) -> bool: return int(a[0]) == p_lobby_id)
	if r == null or int(r[3]) != ENTER_SUCCESS:
		print("SteamManager: lobiye girilemedi ", r)
		return false
	lobby_id = p_lobby_id
	return true


func leave_lobby() -> void:
	if is_available and lobby_id != 0:
		_steam.call("leaveLobby", lobby_id)
	lobby_id = 0


func get_lobby_owner(p_lobby_id: int = 0) -> int:
	if not is_available:
		return 0
	return int(_steam.call("getLobbyOwner", p_lobby_id if p_lobby_id != 0 else lobby_id))


## Sadece lobi sahibi. Aynı değer tekrar yazılmasın diye çağıran önbellekler (RoomManager).
func set_lobby_data(key: String, value: String) -> void:
	if is_available and lobby_id != 0:
		_steam.call("setLobbyData", lobby_id, key, value)


func get_lobby_info(p_lobby_id: int) -> Dictionary:
	if not is_available:
		return {}
	var parsed: Variant = JSON.parse_string(String(_steam.call("getLobbyData", p_lobby_id, KEY_INFO)))
	return parsed if parsed is Dictionary else {}


## Bizim odaları listeler (gizli etiket + DÜNYA GENELİ — varsayılan yalnız yakın bölgeler). code verilirse yalnız o kod.
## [{lobby_id, info, members}] döner. Aynı anda tek arama (Steam kuralı) — başka arama sürüyorsa sırasını bekler.
func request_lobbies(code: String = "") -> Array:
	if not is_available:
		return []
	var wait_until := Time.get_ticks_msec() + int(OP_TIMEOUT * 1000.0)
	while _list_busy and Time.get_ticks_msec() < wait_until:
		await get_tree().process_frame
	if _list_busy:
		return []
	_list_busy = true
	var eq := _const("LOBBY_COMPARISON_EQUAL", 0)
	_steam.call("addRequestLobbyListStringFilter", KEY_TAG, GAME_LOBBY_TAG, eq)
	if not code.is_empty():
		_steam.call("addRequestLobbyListStringFilter", KEY_CODE, code, eq)
	_steam.call("addRequestLobbyListDistanceFilter", _const("LOBBY_DISTANCE_FILTER_WORLDWIDE", 3))
	_steam.call("addRequestLobbyListResultCountFilter", 50)
	_steam.call("requestLobbyList")
	var r: Variant = await _await_signal("lobby_match_list")
	_list_busy = false
	var out: Array = []
	if r == null:
		return out
	for id: Variant in (r[0] as Array):
		var lid := int(id)
		out.append({"lobby_id": lid, "info": get_lobby_info(lid),
			"members": int(_steam.call("getNumLobbyMembers", lid))})
	return out


## Lobide olmadan bilgisini getirir (davet: şifreli mi, adı ne). Boş sözlük = alınamadı.
func fetch_lobby_info(p_lobby_id: int) -> Dictionary:
	if not is_available:
		return {}
	var now := get_lobby_info(p_lobby_id)
	if not now.is_empty():
		return now
	if not bool(_steam.call("requestLobbyData", p_lobby_id)):
		return {}
	await _await_signal("lobby_data_update", func(a: Array) -> bool: return int(a[1]) == p_lobby_id, 6.0)
	return get_lobby_info(p_lobby_id)


## Steam arayüzünden arkadaş davet penceresi. Overlay kapalıysa (oyun Steam dışından açılınca olabilir) false.
func open_invite_dialog() -> bool:
	if not is_available or lobby_id == 0:
		return false
	if not bool(_steam.call("isOverlayEnabled")):
		return false
	_steam.call("activateGameOverlayInviteDialog", lobby_id)
	return true


# ─────────────────────────────────────────────
# Ağ eşi (SteamMultiplayerPeer — Steam Datagram Relay; port açmak gerekmez)
# ─────────────────────────────────────────────

func make_host_peer() -> MultiplayerPeer:
	var peer := ClassDB.instantiate("SteamMultiplayerPeer") as MultiplayerPeer
	if peer == null:
		return null
	if int(peer.call("create_host", 0)) != OK:
		return null
	peer.set("server_relay", true)  # istemciler yalnız host'a bağlı (ENet düzeni gibi)
	return peer


func make_client_peer(host_steam_id: int) -> MultiplayerPeer:
	var peer := ClassDB.instantiate("SteamMultiplayerPeer") as MultiplayerPeer
	if peer == null or host_steam_id == 0:
		return null
	if int(peer.call("create_client", host_steam_id, 0)) != OK:
		return null
	peer.set("server_relay", true)
	return peer


# ─────────────────────────────────────────────
# Davet
# ─────────────────────────────────────────────

func _on_join_requested(p_lobby_id: int, _friend_id: int) -> void:
	_deliver_invite(int(p_lobby_id))


## Oyun kapalıyken davetten açılınca Steam `+connect_lobby <id>` verir (480'de güvenilir değil — önce oyunu açın)
func _check_command_line() -> void:
	var args := OS.get_cmdline_args()
	var i := args.find("+connect_lobby")
	if i >= 0 and i + 1 < args.size() and args[i + 1].is_valid_int():
		_deliver_invite(int(args[i + 1]))


func _deliver_invite(p_lobby_id: int) -> void:
	if p_lobby_id == 0:
		return
	pending_invite = p_lobby_id
	invite_received.emit(p_lobby_id)


## MainMenu: bekleyen daveti al (bir kez)
func take_pending_invite() -> int:
	var id := pending_invite
	pending_invite = 0
	return id


# ─────────────────────────────────────────────
# Yardımcılar
# ─────────────────────────────────────────────

func _const(name: String, fallback: int) -> int:
	if ClassDB.class_has_integer_constant("Steam", name):
		return ClassDB.class_get_integer_constant("Steam", name)
	return fallback


## Steam sinyalini zaman aşımıyla bekler; argüman dizisi ya da null (zaman aşımı). filter: argümanlara göre seçici.
func _await_signal(sig: String, filter: Callable = Callable(), timeout: float = OP_TIMEOUT) -> Variant:
	var box: Array = []
	var cb := func(...args: Array) -> void:  # sinyallerin argüman sayısı farklı (1-4)
		if not box.is_empty():
			return
		if filter.is_valid() and not bool(filter.call(args)):
			return
		box.append(args)
	_steam.connect(sig, cb)
	var deadline := Time.get_ticks_msec() + int(timeout * 1000.0)
	while box.is_empty() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	if _steam and _steam.is_connected(sig, cb):
		_steam.disconnect(sig, cb)
	return box[0] if not box.is_empty() else null
