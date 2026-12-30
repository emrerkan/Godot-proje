## VoiceChat.gd — sesli sohbet (LAN + Steam). NetworkManager'ın "VoiceChat" çocuğu: ad SABİT (RPC yolu), sahne geçişinde yaşar. Erişim: NetworkManager.voice
## Akış: C basılı → LAN: mikrofon → 16 kHz mono → VoiceCodec | Steam: Steam Voice (SteamManager.voice_*) → _voice_up (host) → host KURALLARI uygular → _voice_down (yalnız yetkili alıcılar)
##   → susturulmuşsa atılır → AudioStreamGenerator ("Voice" kanalı, konumsuz).
## Kurallar (kullanıcı): lobide/maçta kendi takımı, takımsızlar kendi arasında, ölüm maçında herkes; ölü dinler ama konuşamaz; konuşan sınırı ve
## otomatik kısma YOK. Ses hiçbir yere kaydedilmez. LAN'da mikrofon odaya girerken açılır (açma ~0,3 sn donduruyor),
## C basılı değilken okunan veri atılır; Steam'de mikrofonu Steam yalnız C basılıyken açar.
## RPC kanalı 2: GodotSteam 4.24 varsayılan 4 kanalda yalnız 0-2'yi kabul ediyor (3 → uyarı + kanal 0). Plan: docs/SESLI_SOHBET_PLANI.md. Test: tools/test_voice.gd

extends Node

const CODEC := preload("res://scenes/audio/VoiceCodec.gd")
const SETTINGS := preload("res://scenes/settings/GameSettings.gd")
const MUTES := preload("res://scenes/settings/MuteList.gd")

const TALK_KEY := KEY_C
const PREFILL := 0.08            # sn — konuşma başında tampon (ağ dalgalanması)
const MAX_QUEUE := 0.2           # sn — üstünde birikirse paket atılır, gecikme büyümesin
const SPEAK_HOLD_MS := 250       # son paketten sonra "konuşuyor" göstergesi
const IDLE_FREE_MS := 5000       # susan oyuncunun çalarını bırak
const RATE_PER_SEC := 35.0       # host: oyuncu başına paket/sn üst sınırı (normal 25) — yalnız kötüye kullanım
const RATE_BURST := 25.0
const THROTTLE_MIN := 16         # ENet'in kendi tıkanıklık ölçüsü (0-32): altındaysa o alıcıya ses gönderilmez, oyun verisi önde
const BYTES_PER_SEC := 16000.0   # host: oyuncu başına bayt/sn üst sınırı (LAN 8100, Steam daha az)
const MAX_PACKET := 4096         # Steam paketi değişken boylu
const STEAM_READ_MS := 50        # Steam Voice okuma aralığı = paket aralığı
const STEAM_TAIL_MS := 1500      # C bırakılınca kalan sesi en fazla bu kadar bekle
const STEAM_PREFILL := 0.1       # internet dalgalanması LAN'dan büyük
const STEAM_MAX_QUEUE := 0.3
const STEAM_MAX_DELAY := 0.1     # sn — alıcının hattında bu kadar veri bekliyorsa ona ses gönderilmez
const MAX_GAP := 3               # kayıp paket yerine en fazla bu kadar sessizlik

var blocked := false             # HUD: ESC menüsü açık → yayın kesilir

var _mic_open := false
var _mic_failed := false
var _mic_device := ""
var _talking := false
var _seq := 0
var _enc: Array[int] = [0, 0]
var _pcm := PackedFloat32Array()
var _acc := 0.0
var _acc_n := 0
var _phase := 0.0
var _last_sample := 0.0
var _level := 0.0
var _speakers: Dictionary = {}   # pid → {player, pb, cap, seq, last, level}
var _budget: Dictionary = {}     # host: pid → [paket jetonu, son ms, bayt jetonu]
var _steam_rec := false          # Steam kaydı açık (C bırakıldıktan sonraki kuyruk dahil)
var _steam_drop := false         # kuyruk gönderilmesin (ESC, sohbet, ölüm, odak kaybı)
var _steam_next := 0
var _steam_tail := 0
var _delay: Dictionary = {}      # host, Steam: pid → [hat gecikmesi sn, ölçüm ms]


# ─────────────────────────────────────────────
#  Sorgular (arayüz)
# ─────────────────────────────────────────────

## Bu odada sesli sohbet var mı
func enabled() -> bool:
	return bool(SETTINGS.get_value("voice_on")) and (not RoomManager.is_steam() or SteamManager.is_available)


func is_speaking(pid: int) -> bool:
	if pid == NetworkManager.get_local_id():
		return _talking
	return _speakers.has(pid) and Time.get_ticks_msec() - int(_speakers[pid]["last"]) < SPEAK_HOLD_MS


## 0..1 — dalga göstergesinin yüksekliği
func get_level(pid: int) -> float:
	if pid == NetworkManager.get_local_id():
		return _level
	return float(_speakers[pid]["level"]) if _speakers.has(pid) else 0.0


## Şu an konuşanlar (kendin dahil), oda sırasıyla
func get_speaking() -> Array[int]:
	var out: Array[int] = []
	for pid: int in NetworkManager.players:
		if is_speaking(pid):
			out.append(pid)
	return out


## LAN mikrofonu açık mı (izin verildi, cihaz çalışıyor)
func has_mic() -> bool:
	return _mic_open


## Konuşabilir mi: izin var, odada, gerçek ses sürücüsü
func _may_use_mic() -> bool:
	return enabled() and String(SETTINGS.get_value("voice_mic")) == "on" and _in_room() and _real_audio()


## İki oyuncu birbirini duyar mı (ölüm hariç)
func same_group(a: int, b: int) -> bool:
	var p: Dictionary = NetworkManager.players
	if not p.has(a) or not p.has(b):
		return false
	if NetworkManager.is_deathmatch() and _in_match():
		return true
	return int(p[a].get("team_id", -1)) == int(p[b].get("team_id", -1))


func _in_match() -> bool:
	return GameManager.state in [GameManager.State.CHARACTER_SELECT, GameManager.State.IN_GAME, GameManager.State.ENDED]


## Ölüyken konuşulmaz; maç bitince doğma olmadığından yasak kalkar
func _is_dead(pid: int) -> bool:
	if GameManager.state != GameManager.State.IN_GAME:
		return false
	var node: Variant = GameManager.active_players.get(pid)
	return is_instance_valid(node) and bool(node.get("is_dead"))


# ─────────────────────────────────────────────
#  Mikrofon
# ─────────────────────────────────────────────

func _process(_delta: float) -> void:
	_free_idle()
	if RoomManager.is_steam() or _steam_rec:
		_close_mic()
		_update_steam(RoomManager.is_steam() and _may_use_mic(), _wants_to_talk())
		return
	_update_mic()
	var want := _mic_open and _wants_to_talk()
	if _mic_open:
		_capture(want)
	if _talking and not want:
		_stop_talking()


func _in_room() -> bool:
	return NetworkManager._is_migrating or (multiplayer.has_multiplayer_peer() and NetworkManager.players.has(NetworkManager.get_local_id()))


func _update_mic() -> void:
	if not _may_use_mic():
		_mic_failed = false
		_close_mic()
		return
	var dev := String(SETTINGS.get_value("mic_device"))
	if _mic_open and dev != _mic_device:
		_close_mic()
	elif dev != _mic_device:
		_mic_failed = false
	if not _mic_open and not _mic_failed:
		_open_mic(dev)


## Testlerde (headless, Dummy ses, sistem testi) mikrofon asla açılmaz
func _real_audio() -> bool:
	return DisplayServer.get_name() != "headless" and AudioServer.get_driver_name() != "Dummy" and not OS.get_cmdline_args().has("--sysbench")


func _open_mic(dev: String) -> void:
	_mic_device = dev
	# Proje ayarında kapalı; çalışırken açmak yetiyor (WASAPI'de ölçüldü) → project.godot değişmez
	ProjectSettings.set_setting("audio/driver/enable_input", true)
	AudioServer.set_input_device(dev if AudioServer.get_input_device_list().has(dev) else "Default")
	_mic_open = AudioServer.set_input_device_active(true) == OK
	_mic_failed = not _mic_open
	if _mic_failed:
		push_warning("VoiceChat: mikrofon açılamadı (%s)" % dev)


func _close_mic() -> void:
	if not _mic_open:
		return
	_stop_talking()
	AudioServer.set_input_device_active(false)
	_mic_open = false


func _wants_to_talk() -> bool:
	return Input.is_physical_key_pressed(TALK_KEY) and not _talk_forbidden()


func _talk_forbidden() -> bool:
	return blocked or ChatBox.is_typing or not get_window().has_focus() or get_viewport().gui_get_focus_owner() is LineEdit \
		or not multiplayer.has_multiplayer_peer() or _is_dead(NetworkManager.get_local_id())


## Steam Voice: C basılınca kayıt başlar; bırakınca Steam kısa süre daha kaydeder, cümlenin sonu da gönderilir
func _update_steam(may: bool, want: bool) -> void:
	want = want and may
	var now := Time.get_ticks_msec()
	if want and not _talking:
		SteamManager.voice_start()   # kuyruk sürerken yeniden basış da kaydı devam ettirir
		_steam_rec = true
		_steam_drop = false
		_steam_next = now
		_talking = true
	elif _talking and not want:
		SteamManager.voice_stop()
		_talking = false
		_level = 0.0
		_steam_tail = now + STEAM_TAIL_MS
		# Tuşu kendi bıraktıysa cümlenin sonu gider; başka nedenle kesildiyse (ESC, sohbet, ölüm, odak) atılır
		_steam_drop = not may or Input.is_physical_key_pressed(TALK_KEY) or _talk_forbidden()
	if not _steam_rec or now < _steam_next:
		return
	_steam_next = now + STEAM_READ_MS
	var r := SteamManager.voice_read()
	var data: PackedByteArray = r["data"]
	if not data.is_empty() and data.size() <= MAX_PACKET and not _steam_drop and _in_room():
		if _talking:
			_level = _level_of(SteamManager.voice_decode(data, 11025))
		_send_data(data)
	if not _talking and (not bool(r["recording"]) or now > _steam_tail):
		_steam_rec = false


static func _level_of(pcm: PackedVector2Array) -> float:
	var peak := 0.0
	for i in range(0, pcm.size(), 16):
		peak = maxf(peak, absf(pcm[i].x))
	return clampf(peak * 2.5, 0.0, 1.0)


func _capture(talk: bool) -> void:
	var n := AudioServer.get_input_frames_available()
	if n <= 0:
		return
	var frames := AudioServer.get_input_frames(n)
	var rate := AudioServer.get_input_mix_rate()
	if not talk or n > rate * 0.25:   # basılı değil ya da donma sonrası birikmiş eski ses
		return
	feed(frames, rate)


## Ham mikrofon karelerini 16 kHz mono'ya indirip paketler (test de bunu çağırır)
func feed(frames: PackedVector2Array, rate: float) -> void:
	if not _talking:
		_talking = true
		_pcm.clear()
		_enc = [0, 0]
		_acc = 0.0
		_acc_n = 0
		_phase = 0.0
	var ratio := rate / CODEC.RATE
	for f in frames:
		_acc += (f.x + f.y) * 0.5
		_acc_n += 1
		_phase += 1.0
		while _phase >= ratio:
			_phase -= ratio
			if _acc_n > 0:
				_last_sample = _acc / _acc_n
			_pcm.append(_last_sample)
			_acc = 0.0
			_acc_n = 0
	while _pcm.size() >= CODEC.FRAME:
		_send(_pcm.slice(0, CODEC.FRAME))
		_pcm = _pcm.slice(CODEC.FRAME)


func _stop_talking() -> void:
	if not _talking:
		return
	if not _pcm.is_empty():   # cümlenin sonu kesilmesin
		_pcm.resize(CODEC.FRAME)
		_send(_pcm)
		_pcm = PackedFloat32Array()
	_talking = false
	_level = 0.0


func _send(pcm: PackedFloat32Array) -> void:
	var peak := 0.0
	for i in range(0, pcm.size(), 8):
		peak = maxf(peak, absf(pcm[i]))
	_level = clampf(peak * 2.5, 0.0, 1.0)
	_send_data(CODEC.encode(pcm, _enc))


func _send_data(data: PackedByteArray) -> void:
	_seq += 1
	if not multiplayer.has_multiplayer_peer():
		return
	if NetworkManager.is_host():
		_route(1, _seq, data)
	elif multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		_voice_up.rpc_id(1, _seq, data)


# ─────────────────────────────────────────────
#  Ağ — alıcıları YALNIZ host seçer (istemci süzseydi rakip dinleyebilirdi)
# ─────────────────────────────────────────────

@rpc("any_peer", "call_remote", "unreliable", 2)
func _voice_up(seq: int, data: PackedByteArray) -> void:
	if multiplayer.is_server():
		_route(multiplayer.get_remote_sender_id(), seq, data)


## Host: gönderenin paketini kimler duyacak
func listeners_of(sender: int) -> Array[int]:
	var out: Array[int] = []
	if not NetworkManager.players.has(sender) or NetworkManager.is_bot(sender) or _is_dead(sender):
		return out
	for pid: int in NetworkManager.players:
		if pid != sender and not NetworkManager.is_bot(pid) and same_group(sender, pid):
			out.append(pid)
	return out


func _route(sender: int, seq: int, data: PackedByteArray) -> void:
	var ok := not data.is_empty() and data.size() <= MAX_PACKET if RoomManager.is_steam() else data.size() == CODEC.PACKET_BYTES
	if not ok or not _spend(sender, data.size()):
		return
	for pid in listeners_of(sender):
		if pid == 1:
			_receive(sender, seq, data)
		elif _line_is_free(pid):
			_voice_down.rpc_id(pid, sender, seq, data)


func _spend(sender: int, bytes: int = CODEC.PACKET_BYTES) -> bool:
	var now := Time.get_ticks_msec()
	var b: Array = _budget.get(sender, [RATE_BURST, now, BYTES_PER_SEC])
	var dt := (now - int(b[1])) * 0.001
	var tokens := minf(RATE_BURST, float(b[0]) + dt * RATE_PER_SEC)
	var room := minf(BYTES_PER_SEC, float(b[2]) + dt * BYTES_PER_SEC)
	var ok := tokens >= 1.0 and room >= bytes
	_budget[sender] = [tokens - 1.0, now, room - bytes] if ok else [tokens, now, room]
	return ok


func _line_is_free(pid: int) -> bool:
	if not multiplayer.get_peers().has(pid):
		return false
	if RoomManager.is_steam():
		var now := Time.get_ticks_msec()
		var d: Array = _delay.get(pid, [0.0, -1000])
		if now - int(d[1]) > 100:
			d = [SteamManager.send_delay(pid), now]
			_delay[pid] = d
		return float(d[0]) < STEAM_MAX_DELAY
	var enet := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	return enet == null or enet.get_peer(pid).get_statistic(ENetPacketPeer.PEER_PACKET_THROTTLE) >= THROTTLE_MIN


@rpc("authority", "call_remote", "unreliable", 2)
func _voice_down(sender: int, seq: int, data: PackedByteArray) -> void:
	_receive(sender, seq, data)


# ─────────────────────────────────────────────
#  Oynatma
# ─────────────────────────────────────────────

func _receive(sender: int, seq: int, data: PackedByteArray) -> void:
	if not enabled() or MUTES.is_voice_muted(sender):
		return
	var s: Dictionary = _speakers.get(sender, {})
	if not s.is_empty() and seq <= int(s["seq"]):
		return   # geç kalmış paket
	var steam := RoomManager.is_steam()
	var rate := int(s["rate"]) if not s.is_empty() else (SteamManager.voice_rate() if steam else CODEC.RATE)
	var pcm := SteamManager.voice_decode(data, rate) if steam else CODEC.decode(data)
	if pcm.is_empty():
		return
	if s.is_empty():
		s = _make_speaker(rate)
		_speakers[sender] = s
	var pb: AudioStreamGeneratorPlayback = s["pb"]
	var queued := int(s["cap"]) - pb.get_frames_available()
	var gap := clampi(seq - int(s["seq"]) - 1, 0, MAX_GAP) if int(s["seq"]) > 0 and queued > 0 else 0
	s["seq"] = seq
	s["last"] = Time.get_ticks_msec()
	s["level"] = _level_of(pcm)
	var limit := int((STEAM_MAX_QUEUE if steam else MAX_QUEUE) * rate)
	if queued > 0 and queued + pcm.size() > limit:
		return
	var silence := gap * pcm.size() if queued > 0 else int((STEAM_PREFILL if steam else PREFILL) * rate)
	silence = mini(silence, limit - queued - pcm.size())
	if silence > 0:
		var z := PackedVector2Array()
		z.resize(silence)
		pb.push_buffer(z)
		for i in mini(80, pcm.size()):   # sessizlikten sese 5 ms'de gir (tık sesi olmasın)
			pcm[i] *= i / 80.0
	pb.push_buffer(pcm)


func _make_speaker(rate: int) -> Dictionary:
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = rate
	gen.buffer_length = 0.5
	var p := AudioStreamPlayer.new()
	p.stream = gen
	p.bus = "Voice" if AudioServer.get_bus_index("Voice") >= 0 else "Master"
	add_child(p)
	p.play()
	var pb: AudioStreamGeneratorPlayback = p.get_stream_playback()
	return {"player": p, "pb": pb, "cap": pb.get_frames_available(), "seq": 0, "last": 0, "level": 0.0, "rate": rate}


func _free_idle() -> void:
	var now := Time.get_ticks_msec()
	for pid: int in _speakers.keys():
		if now - int(_speakers[pid]["last"]) > IDLE_FREE_MS:
			_drop_speaker(pid)


func _drop_speaker(pid: int) -> void:
	(_speakers[pid]["player"] as Node).queue_free()
	_speakers.erase(pid)


## Susturulunca tampondaki ses de anında kesilsin
func silence_speaker(pid: int) -> void:
	if _speakers.has(pid):
		_drop_speaker(pid)


## Odadan çıkış / host değişimi
func reset() -> void:
	if _steam_rec:
		SteamManager.voice_stop()
		_steam_drop = true
		_steam_tail = Time.get_ticks_msec() + STEAM_TAIL_MS   # _update_steam kalan sesi okuyup atar
	_delay.clear()
	_talking = false
	_level = 0.0
	_pcm.clear()
	_budget.clear()
	blocked = false
	for pid: int in _speakers.keys():
		_drop_speaker(pid)


func _exit_tree() -> void:
	if _steam_rec:
		SteamManager.voice_stop()
	_close_mic()
