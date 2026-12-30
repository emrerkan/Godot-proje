## MuteList.gd — kişisel susturma listesi (statik; sınıf adı YOK, kullanan preload eder). Yalnız YEREL: ağa hiçbir şey gitmez,
## susturulan kişi bunu görmez. YAZI ve SES ayrı ayrı (`kind`: "text" / "voice").
## Steam odası: anahtar SteamID (players[pid]["steam_id"], host yazar) → `user://muted.cfg`, oyuncu geri açana kadar kalıcı.
## LAN: anahtar "peer|ad", yalnız oda boyunca (NetworkManager.disconnect_all → reset_session). Oyuncu çıkıp aynı adla dönerse ya da
## host değişip peer id'ler yenilenirse susturma ada göre sürer.
## Uygulayanlar: ChatBox (satırları süzer), VoiceChat (paketi atar), MuteButton (Scoreboard, LobbyTeamCard, Lobby).

extends RefCounted

class Events extends RefCounted:
	signal changed

static var _path := "user://muted.cfg"
static var _events: Events
static var _steam: Dictionary = {"text": {}, "voice": {}}     # tür → {"steamid": son bilinen ad} (kalıcı)
static var _session: Dictionary = {"text": {}, "voice": {}}   # tür → {"peer|ad": true} (LAN)
static var _loaded := false


static func events() -> Events:
	if _events == null:
		_events = Events.new()
	return _events


## Susturma düğmesi gösterilir mi (kendisi ve botlar hariç)
static func can_mute(pid: int) -> bool:
	return NetworkManager.players.has(pid) and pid != NetworkManager.get_local_id() and not NetworkManager.is_bot(pid)


## Ses düğmesi: yalnız duyduğun kişilerde (rakibi zaten duymazsın); susturulmuşsa geri açılabilsin diye hep
static func can_mute_voice(pid: int) -> bool:
	if not can_mute(pid) or not NetworkManager.voice.enabled():
		return false
	return NetworkManager.voice.same_group(NetworkManager.get_local_id(), pid) or is_muted("voice", pid)


static func is_text_muted(pid: int) -> bool:
	return is_muted("text", pid)


static func is_voice_muted(pid: int) -> bool:
	return is_muted("voice", pid)


static func is_muted(kind: String, pid: int) -> bool:
	if not can_mute(pid):
		return false
	var data: Dictionary = NetworkManager.players[pid]
	return _is_muted(kind, pid, String(data.get("name", "")), int(data.get("steam_id", 0)))


## Sohbet satırı gizlensin mi (gönderen odadan ayrılmış olabilir → bilgi mesajın kendisinden)
static func is_message_muted(msg: Dictionary) -> bool:
	if String(msg.get("channel", "")) == "system" or int(msg.get("sender", 0)) == NetworkManager.get_local_id():
		return false
	return _is_muted("text", int(msg.get("sender", 0)), String(msg.get("name", "")), int(msg.get("steam_id", 0)))


static func set_text_muted(pid: int, on: bool) -> void:
	set_muted("text", pid, on)


static func set_muted(kind: String, pid: int, on: bool) -> void:
	if not can_mute(pid) or is_muted(kind, pid) == on:
		return
	var data: Dictionary = NetworkManager.players[pid]
	var pname := String(data.get("name", ""))
	var sid := int(data.get("steam_id", 0))
	if sid != 0:
		if on:
			_steam[kind][str(sid)] = pname
		else:
			_steam[kind].erase(str(sid))
		_save()
	elif on:
		_session[kind][_key(pid, pname)] = true
	else:
		_session[kind].erase(_key(pid, pname))
		for k: String in _stale_keys(kind, pname):   # ayrılıp dönmeden önceki kaydı da sil
			_session[kind].erase(k)
	if on and kind == "voice":
		NetworkManager.voice.silence_speaker(pid)
	events().changed.emit()


static func reset_session() -> void:
	_session = {"text": {}, "voice": {}}


static func _is_muted(kind: String, pid: int, pname: String, sid: int) -> bool:
	if sid != 0:
		_load()
		return _steam[kind].has(str(sid))
	if _session[kind].is_empty():
		return false
	return _session[kind].has(_key(pid, pname)) or not _stale_keys(kind, pname).is_empty()


static func _key(pid: int, pname: String) -> String:
	return "%d|%s" % [pid, pname]


## Aynı adla susturulmuş ama o peer id'si artık odada olmayan kayıtlar (yeniden giriş / host değişimi)
static func _stale_keys(kind: String, pname: String) -> Array[String]:
	var out: Array[String] = []
	for k: String in _session[kind]:
		if k.get_slice("|", 0).length() + 1 + pname.length() != k.length() or not k.ends_with("|" + pname):
			continue
		var old := int(k.get_slice("|", 0))
		if not NetworkManager.players.has(old) or String(NetworkManager.players[old].get("name", "")) != pname:
			out.append(k)
	return out


static func _load() -> void:
	if _loaded:
		return
	_loaded = true
	var cfg := ConfigFile.new()
	if cfg.load(_path) != OK:
		return
	for kind: String in _steam:
		if cfg.has_section(kind):
			for k in cfg.get_section_keys(kind):
				_steam[kind][k] = String(cfg.get_value(kind, k, ""))


static func _save() -> void:
	var cfg := ConfigFile.new()
	for kind: String in _steam:
		for k: String in _steam[kind]:
			cfg.set_value(kind, k, _steam[kind][k])
	var err := cfg.save(_path)
	if err != OK:
		push_warning("MuteList: kaydedilemedi (%d)" % err)


static func _set_save_path_for_tests(path: String) -> void:
	_path = path
	_steam = {"text": {}, "voice": {}}
	reset_session()
	_loaded = false
