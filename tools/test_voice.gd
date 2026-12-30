extends SceneTree
## Sesli sohbet testi — yapay sesle, mikrofon AÇILMAZ (headless / Dummy ses sürücüsü). APPDATA'yı geçici klasöre çevir.
##   Kurallar : Godot.exe --headless --path . --script res://tools/test_voice.gd
##   LAN      : üç süreç "-- host", "-- ally", "-- foe" (localhost)
##   Lobi sohbeti + C: "-- chat"
##   Host düşünce: üç süreç "-- mig_host", "-- mig_a", "-- mig_b"
##   Görüntü  : tools/godot_gizli.ps1 ile "-- lobby shots=<klasör>" (menü sorusu, ayarlar, lobi) / "-- ui" (+ maç; ikisi de kayıtlı options.cfg istemez) / "-- uisolo shots=<klasör>"
## Sonuç: "VOICE_TEST <ad>: PASS/FAIL". 7777 portunu kullanır (diğer maç testleriyle aynı anda çalıştırma).

class FakePlayer extends Node:
	var is_dead := false

## Steam Voice yerine: "sıkıştırılmış" veri = s16 ses. Gerçek Steam çağrılarının dönüş biçimi GodotSteam 4.24 kaynağından
class FakeSteam extends RefCounted:
	var recording := false
	var tail := 0            # stop'tan sonra kaç okuma daha ses gelir
	var pending := 0         # hatta bekleyen bayt
	func run_callbacks() -> void: pass
	func startVoiceRecording() -> void: recording = true
	func stopVoiceRecording() -> void:
		recording = false
		tail = 2
	func setInGameVoiceSpeaking(_id: int, _on: bool) -> void: pass
	func getVoiceOptimalSampleRate() -> int: return 48000
	func getVoice(_size: int) -> Dictionary:
		if not recording:
			tail -= 1
			if tail < 0:
				return {"result": 2, "buffer": PackedByteArray(), "size": 0}
		var b := PackedByteArray()
		b.resize(2400)
		for i in 1200:
			b.encode_s16(i * 2, int(9000.0 * sin(i * 0.08)))
		return {"result": 0, "buffer": b, "size": b.size()}
	func decompressVoice(d: PackedByteArray, _rate: int, size: int) -> Dictionary:
		if d.size() < 100:
			return {"result": 5, "size": 0, "uncompressed": PackedByteArray()}
		var out := d.duplicate()
		out.resize(size)     # gerçek eklenti de tamponu kırpmadan döndürüyor
		return {"result": 0, "size": d.size(), "uncompressed": out}

const CODEC := preload("res://scenes/audio/VoiceCodec.gd")
var NM: Node
var GM: Node
var V: Node
var mutes: GDScript
var settings: GDScript
var mode := "rules"
var shots := ""
var fails := 0


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("shots="):
			shots = a.trim_prefix("shots=")
		else:
			mode = a
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		fails += 1


func _wait(sec: float) -> void:
	await create_timer(sec).timeout


func _until(cond: Callable, sec: float) -> bool:
	var end := Time.get_ticks_msec() + int(sec * 1000.0)
	while Time.get_ticks_msec() < end:
		if cond.call():
			return true
		await process_frame
	return false


func _run() -> void:
	NM = get_root().get_node("NetworkManager")
	GM = get_root().get_node("GameManager")
	V = NM.voice
	mutes = load("res://scenes/settings/MuteList.gd")
	settings = load("res://scenes/settings/GameSettings.gd")
	mutes._set_save_path_for_tests("user://test_voice_muted_%s.cfg" % mode)
	match mode:
		"host": await _net_host()
		"ally": await _net_client("Dost", 0)
		"foe": await _net_client("Rakip", 1)
		"mig_host": await _mig_host()
		"mig_a": await _mig_client("Dost", "Yeni")
		"mig_b": await _mig_client("Yeni", "Dost")
		"chat": await _chat()
		"ui", "lobby": await _ui(false)
		"uisolo": await _ui(true)
		_: await _rules()
	print("VOICE_TEST %s: %s" % [mode, "PASS" if fails == 0 else "FAIL (%d)" % fails])
	quit(0 if fails == 0 else 1)


func _tone(sec: float, rate: int) -> PackedVector2Array:
	var f := PackedVector2Array()
	f.resize(int(sec * rate))
	for n in f.size():
		f[n] = Vector2.ONE * 0.4 * sin(TAU * 300.0 * n / rate) * (0.6 + 0.4 * sin(TAU * 4.0 * n / rate))
	return f


func _packet() -> PackedByteArray:
	var x := PackedFloat32Array()
	for v in _tone(0.04, 16000):
		x.append(v.x)
	var st: Array[int] = [0, 0]
	return CODEC.encode(x, st)


func _p(team: int, bot := false, pname := "x") -> Dictionary:
	return {"name": pname, "team_id": team, "is_ready": true, "is_bot": bot, "powers": {}, "steam_id": 0}


func _sorted(a: Array) -> Array:
	var b := a.duplicate()
	b.sort()
	return b


func _rules() -> void:
	# kodlama
	var x := PackedFloat32Array()
	for v in _tone(0.4, 16000):
		x.append(v.x)
	var st: Array[int] = [0, 0]
	var sig := 0.0
	var err := 0.0
	for k in 10:
		var part := x.slice(k * 640, k * 640 + 640)
		var b := CODEC.encode(part, st)
		var o := CODEC.decode(b)
		for n in 640:
			if k > 0:
				sig += part[n] ** 2
				err += (part[n] - o[n].x) ** 2
	var snr := 10.0 * log(sig / err) / log(10.0)
	_check(snr > 20.0, "ADPCM gidiş-dönüş (SNR %.1f dB)" % snr)
	_check(CODEC.decode(PackedByteArray([1, 2, 3])).is_empty(), "kısa paket reddedilir")
	var bad := _packet()
	bad[2] = 200
	_check(CODEC.decode(bad).is_empty(), "bozuk indeks reddedilir")

	NM.create_server("Ben", "VoiceTest")
	for d: Array in [[2, 0], [3, 0], [4, 1], [5, -1], [6, -1], [7, 1]]:
		NM.players[d[0]] = _p(d[1], false, "Oyuncu%d" % d[0])
	NM.players[1]["team_id"] = 0
	NM.players[NM.BOT_ID_BASE + 1] = _p(0, true)
	_check(V.enabled() and not V.has_mic(), "LAN odasında açık, testte mikrofon kapalı")
	# mikrofon hızı → 16 kHz paket sayısı
	for rate: int in [48000, 44100, 16000, 8000]:
		var s0: int = V._seq
		V.feed(_tone(1.0, rate), rate)
		V._stop_talking()
		_check(absi(V._seq - s0 - 25) <= 1, "%d Hz mikrofon → 1 sn'de %d paket" % [rate, V._seq - s0])
	# gruplar
	_check(_sorted(V.listeners_of(1)) == [2, 3], "lobi: yalnız kendi takımı, bot yok")
	_check(V.listeners_of(5) == [6], "lobi: takımsızlar kendi arasında")
	_check(V.listeners_of(NM.BOT_ID_BASE + 1).is_empty() and V.listeners_of(99).is_empty(), "bot ve listede olmayan konuşamaz")
	NM.players[2]["team_id"] = 1
	_check(V.listeners_of(1) == [3] and _sorted(V.listeners_of(2)) == [4, 7], "takım değişince grup anında değişir")
	NM.players[2]["team_id"] = 0
	NM.set_win_mode("deathmatch")
	_check(_sorted(V.listeners_of(1)) == [2, 3], "herkes tek odasının lobisinde hâlâ takım")
	var old_state: int = GM.state
	GM.state = GM.State.IN_GAME
	_check(_sorted(V.listeners_of(1)) == [2, 3, 4, 5, 6, 7], "ölüm maçında herkes")
	NM.set_play_mode("team")
	NM.room_settings["play_mode"] = "team"
	_check(_sorted(V.listeners_of(4)) == [7], "takımlı maçta yalnız takım")
	var f := FakePlayer.new()
	GM.active_players[2] = f
	f.is_dead = true
	_check(V.listeners_of(2).is_empty() and V.listeners_of(1).has(2), "ölü konuşamaz ama duyar")
	GM.state = GM.State.ENDED
	_check(not V.listeners_of(2).is_empty(), "maç bitince ölü de konuşur")
	GM.active_players.erase(2)
	f.free()
	GM.state = old_state
	# alma, susturma
	V._receive(2, 1, _packet())
	_check(V.is_speaking(2) and V.get_speaking() == [2], "konuşan görünüyor")
	mutes.set_muted("voice", 2, true)
	_check(not V.is_speaking(2) and not mutes.is_text_muted(2), "ses susturma anında keser, yazıya dokunmaz")
	V._receive(2, 2, _packet())
	_check(not V.is_speaking(2), "susturulanın sesi atılır")
	mutes.set_muted("voice", 2, false)
	V._receive(2, 5, _packet())
	var last: int = V._speakers[2]["seq"]
	V._receive(2, 4, _packet())
	_check(last == 5 and int(V._speakers[2]["seq"]) == 5, "geç kalan paket atılır")
	_check(mutes.can_mute_voice(2) and not mutes.can_mute_voice(4) and mutes.can_mute(4), "ses düğmesi yalnız duyulanda, yazı herkeste")
	# birikme sınırı: aynı anda gelen 30 paket gecikme yaratmasın
	for i in 30:
		V._receive(3, i + 1, _packet())
	var sp: Dictionary = V._speakers[3]
	var queued: float = (int(sp["cap"]) - sp["pb"].get_frames_available()) / 16000.0
	_check(queued <= 0.2001 and queued > 0.1, "tampon en fazla 0,2 sn (%.2f)" % queued)
	# kötüye kullanım: anlık 200 paket
	V._budget.clear()
	var passed := 0
	for i in 200:
		if V._spend(3):
			passed += 1
	_check(passed <= 26, "taşkın sınırı (%d / 200 geçti)" % passed)
	var ok := true
	V._budget.clear()
	for i in 40:
		ok = V._spend(4) and ok
		await _wait(0.03)
	_check(ok, "normal konuşma sınıra takılmaz")
	# yük: 19 kişi aynı anda
	var pk := _packet()
	V.reset()
	for i in 19:
		NM.players[100 + i] = _p(0)
		V._receive(100 + i, 1, pk)
	var t := Time.get_ticks_usec()
	for i in 19:
		V._receive(100 + i, 2, pk)
	print("  bilgi: 19 kişinin bir paketi %.2f ms (40 ms'de bir)" % ((Time.get_ticks_usec() - t) / 1000.0))
	settings.set_all({"voice_on": false})
	V.reset()
	V._receive(100, 3, pk)
	_check(not V.is_speaking(100) and not mutes.can_mute_voice(2), "ayardan kapatınca ses ve düğme yok")
	settings.set_all({"voice_on": true})
	await _steam_rules()
	NM.disconnect_all()
	_check(V._speakers.is_empty(), "odadan çıkınca temizlenir")


func _steam_rules() -> void:
	var sm := get_root().get_node("SteamManager")
	var rm := get_root().get_node("RoomManager")
	var old: int = rm.transport
	rm.transport = rm.Transport.STEAM
	_check(not V.enabled(), "Steam yoksa Steam odasında ses kapalı")
	var fake := FakeSteam.new()
	sm._steam = fake
	sm.is_available = true
	V.reset()
	V.set_process(false)   # testte V'yi elle sürüyoruz (gerçek döngü mikrofon izni ister)
	_check(V.enabled(), "Steam odasında ses açık")
	# konuş, bırak: cümlenin sonu da gitsin, sonra kayıt kapansın
	var s0: int = V._seq
	V._update_steam(true, true)
	for i in 10:
		await _wait(0.055)
		V._update_steam(true, true)
	var mid: int = V._seq
	_check(mid - s0 >= 8 and V.is_speaking(1) and V.get_level(1) > 0.1, "Steam: konuşurken paket gidiyor (%d)" % (mid - s0))
	V._update_steam(true, false)
	V._steam_drop = false   # testte pencere odağı yok → tuşu kendi bırakmış say
	_check(not fake.recording and not V.is_speaking(1), "C bırakılınca kayıt durur")
	for i in 6:
		await _wait(0.055)
		V._update_steam(true, false)
	_check(V._seq - mid == 2 and not V._steam_rec, "cümlenin sonu gönderilir, sonra biter (%d)" % (V._seq - mid))
	V._update_steam(true, true)
	V.blocked = true
	V._update_steam(true, false)
	mid = V._seq
	for i in 6:
		await _wait(0.055)
		V._update_steam(true, false)
	_check(V._seq == mid and not V._steam_rec, "ESC/ölüm/sohbet yüzünden kesilince kalan ses atılır")
	V.blocked = false
	V._update_steam(true, true)
	V.reset()
	_check(not fake.recording, "odadan çıkınca Steam kaydı kapanır")
	# alma + host sınırları
	var pk: PackedByteArray = fake.getVoice(0)["buffer"]
	fake.recording = true
	pk = fake.getVoice(0)["buffer"]
	V.reset()
	V._receive(100, 1, pk)
	_check(V.is_speaking(100) and int(V._speakers[100]["rate"]) == 24000, "Steam sesi çözülüp çalınıyor")
	V._receive(101, 1, PackedByteArray([1, 2, 3]))
	_check(not V.is_speaking(101), "bozuk Steam paketi atılır")
	var big := PackedByteArray()
	big.resize(5000)
	NM.players[2] = _p(0)
	NM.players[1]["team_id"] = 0
	V._route(2, 1, big)
	V._route(2, 1, PackedByteArray())
	_check(not V.is_speaking(2), "aşırı büyük ve boş paket atılır")
	V._budget.clear()
	var bytes := 0
	for i in 20:
		if V._spend(2, 4000):
			bytes += 4000
	_check(bytes <= 16000, "bayt sınırı (%d)" % bytes)
	V.set_process(true)
	sm.is_available = false
	sm._steam = null
	rm.transport = old


# ───────── LAN ─────────

func _peer_named(pname: String) -> int:
	for pid: int in NM.players:
		if NM.players[pid].get("name", "") == pname:
			return pid
	return 0


func _heard(text: String) -> bool:
	return NM.chat_history.any(func(m: Dictionary) -> bool: return m.get("text", "") == text)


func _talk(sec: float) -> void:
	var piece := _tone(0.04, 48000)
	for i in int(sec / 0.04):
		V.feed(piece, 48000.0)
		await _wait(0.038)
	V._stop_talking()


func _seq_of(pname: String) -> int:
	var pid := _peer_named(pname)
	return int(V._speakers[pid]["seq"]) if V._speakers.has(pid) else 0


func _net_host() -> void:
	NM.create_server("Ev", "VoiceNet")
	NM.request_change_team(0)
	_check(await _until(func() -> bool:
		var a := _peer_named("Dost")
		var b := _peer_named("Rakip")
		return a != 0 and b != 0 and int(NM.players[a]["team_id"]) == 0 and int(NM.players[b]["team_id"]) == 1, 30.0), "üç oyuncu odada")
	await _wait(0.5)
	NM.send_chat("ev-konusuyor", "all")
	await _talk(2.0)
	await _wait(0.3)
	NM.send_chat("dost-konussun", "all")
	_check(await _until(func() -> bool: return _seq_of("Dost") > 40, 6.0), "host dostu duyuyor (%d paket)" % _seq_of("Dost"))
	await _wait(0.6)
	NM.send_chat("rakip-konussun", "all")
	await _wait(3.0)
	_check(_seq_of("Rakip") == 0, "host rakibi duymuyor")
	NM.send_chat("bitti", "all")
	await _wait(1.0)


func _net_client(pname: String, team: int) -> void:
	await _wait(1.0)
	NM.join_server("127.0.0.1", pname)
	_check(await _until(func() -> bool: return NM.players.has(NM.get_local_id()), 20.0), "bağlandı")
	NM.request_change_team(team)
	var ally := team == 0
	await _until(func() -> bool: return _heard("dost-konussun"), 30.0)
	_check((_seq_of("Ev") > 40) == ally, "host'un sesi %s (%d paket)" % ["duyuldu" if ally else "rakibe gitmedi", _seq_of("Ev")])
	if ally:
		await _talk(2.0)
	await _until(func() -> bool: return _heard("rakip-konussun"), 15.0)
	if not ally:
		_check(V._speakers.is_empty(), "rakibe tek ses paketi bile gelmedi")
		await _talk(2.0)
	await _until(func() -> bool: return _heard("bitti"), 10.0)
	_check(_seq_of("Rakip") == 0, "rakibin sesi yok")
	NM.disconnect_all()


## Host düşünce kalan iki takım arkadaşı yeni host üzerinden birbirini duymaya devam etmeli
func _mig_host() -> void:
	NM.create_server("Ev", "VoiceMig")
	NM.request_change_team(0)
	_check(await _until(func() -> bool:
		return NM.players.size() == 3 and NM.players.values().all(func(p: Dictionary) -> bool: return int(p["team_id"]) == 0), 30.0), "üç kişi aynı takımda")
	await _wait(2.0)   # sonra süreç kapanır = host düştü


func _mig_client(pname: String, other: String) -> void:
	await _wait(1.0)
	NM.join_server("127.0.0.1", pname)
	await _until(func() -> bool: return NM.players.has(NM.get_local_id()), 20.0)
	NM.request_change_team(0)
	await _until(func() -> bool: return _peer_named("Ev") != 0 and _peer_named(other) != 0, 20.0)
	_check(await _until(func() -> bool: return _peer_named("Ev") == 0 and _peer_named(other) != 0 and _peer_named(pname) != 0, 30.0), "host değişti, ikisi de odada")
	await _wait(1.5)
	await _talk(2.5)
	await _wait(1.0)
	_check(_seq_of(other) > 20, "yeni host'ta %s duyuluyor (%d paket)" % [other, _seq_of(other)])
	await _wait(2.0)


# ───────── Görüntü ─────────

var _talkers: Array[int] = []

func _process(_d: float) -> bool:
	if V != null and not _talkers.is_empty() and Engine.get_process_frames() % 3 == 0:
		for pid in _talkers:
			V._receive(pid, Engine.get_process_frames() + 10, _packet())
	return false


func _shot(n: String) -> void:
	await _wait(0.6)
	await RenderingServer.frame_post_draw
	get_root().get_texture().get_image().save_png("%s/%s.png" % [shots, n])


func _find(node: Node, file: String, out: Array[Node] = []) -> Array[Node]:
	var s: Script = node.get_script()
	if s != null and s.resource_path.ends_with(file):
		out.append(node)
	for c in node.get_children():
		_find(c, file, out)
	return out


func _hover(c: Control) -> void:
	var mv := InputEventMouseMotion.new()
	mv.position = get_root().get_final_transform() * (c.get_global_transform_with_canvas() * (c.size * 0.5))
	mv.global_position = mv.position
	Input.parse_input_event(mv)


func _key(code: Key, uni := 0) -> void:
	for down: bool in [true, false]:
		var e := InputEventKey.new()
		e.keycode = code
		e.physical_keycode = code
		e.unicode = uni if down else 0
		e.pressed = down
		Input.parse_input_event(e)
		await _wait(0.05)


## Lobi sohbeti: Enter'dan sonra yazma tamamen bitsin (C konuşsun), yeniden Enter yazmaya başlatsın
func _chat() -> void:
	NM.create_server("Tester", "VoiceChatBox")
	change_scene_to_file("res://scenes/ui/Lobby.tscn")
	await _wait(1.5)
	NM.players[21] = _p(-1, false, "Deniz")
	NM.player_list_updated.emit()
	await _wait(0.3)
	var row: Control = current_scene.get("_unassigned_row")
	_check(V.listeners_of(1) == [21], "takımsızken diğer takımsız duyar")
	_check(_find(row, "/VoiceWave.gd").size() == 2 and _find(row, "/MuteButton.gd").size() == 2, "takımsız: iki adın da konuşma işareti var, kendinde düğme yok")
	if not shots.is_empty():
		V.set_process(false)
		V._talking = true
		V._level = 0.8
		await _shot("ses_takimsiz")
		V._talking = false
		V.set_process(true)
	NM.players.erase(21)
	NM.request_change_team(0)
	await _wait(0.3)
	var chat := _find(current_scene, "/ChatBox.gd")[0]
	var line: LineEdit = chat.get("_line")
	for n in 2:
		await _key(KEY_ENTER)
		_check(line.is_editing() and chat.get("is_typing"), "Enter yazmaya başlatır (%d)" % (n + 1))
		await _key(KEY_A, 97)
		await _key(KEY_C, 99)
		_check(line.text == "ac", "harfler yazılıyor: '%s'" % line.text)
		await _key(KEY_ENTER)
		_check(not line.has_focus() and not chat.get("is_typing") and line.text == "", "gönderince yazma biter, C konuşabilir")
		await _wait(1.0)
	_check(NM.chat_history.filter(func(m: Dictionary) -> bool: return m.get("text", "") == "ac").size() == 2, "iki mesaj da gitti")
	line.edit()
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ev.position = Vector2(5, 5)
	ev.global_position = ev.position
	Input.parse_input_event(ev)
	await _wait(0.1)
	_check(not line.has_focus() and not chat.get("is_typing"), "dışarı tıklayınca yazma biter")


func _ui(solo: bool) -> void:
	if not solo:
		change_scene_to_file("res://scenes/ui/MainMenu.tscn")
		await _wait(2.5)
		_check(current_scene.get("_mic_layer") != null, "ilk açılışta mikrofon sorusu geldi")
		await _shot("ses_soru")
		for b in (current_scene.get("_mic_layer") as Node).find_children("*", "Button", true, false):
			if (b as Button).text == "HAYIR":
				(b as Button).pressed.emit()
		_check(settings.get_value("voice_mic") == "off" and current_scene.get("_mic_layer") == null, "HAYIR kaydedildi")
		var win: Control = load("res://scenes/ui/SettingsWindow.gd").new()
		current_scene.add_child(win)
		if win.has_method("open"):
			win.call("open")
		await _wait(0.3)
		win.call("_show_tab", "audio")
		for sc in win.find_children("*", "ScrollContainer", true, false):
			(sc as ScrollContainer).scroll_vertical = 9999
		await _shot("ses_ayarlar")
	NM.create_server("Tester", "VoiceUI")
	NM.request_change_team(0)
	if solo:
		NM.set_win_mode("deathmatch")
	var bot: int = NM.add_bot(1)
	if not solo:
		change_scene_to_file("res://scenes/ui/Lobby.tscn")
		await _wait(1.2)
		var names := {11: ["Kerem", 0], 12: ["Uzun Isimli Oyuncu", 0], 13: ["Deniz", -1], 14: ["Mert", 1]}
		for pid: int in names:
			NM.players[pid] = _p(names[pid][1], false, names[pid][0])
		NM.player_list_updated.emit()
		mutes.set_muted("voice", 12, true)
		mutes.set_muted("text", 12, true)
		_talkers = [11]
		await _wait(0.8)
		var lobby_btns := _find(current_scene, "/MuteButton.gd")
		_check(lobby_btns.size() == 6, "lobide düğmeler: takım 2×2, rakip 1, takımsız 1 (%d)" % lobby_btns.size())
		for b in lobby_btns:
			if int(b.get("_pid")) == 11:
				_hover(b)
				break
		await _shot("ses_lobi")
		_talkers = []
		for pid: int in names:
			NM.players.erase(pid)
	if mode == "lobby":
		return
	GM.start_game()
	await _until(func() -> bool: return int(GM.state) == 2 and current_scene != null and current_scene.name.contains("Character"), 20.0)
	NM.request_select_character("Tank")
	_check(await _until(func() -> bool: return bool(GM.match_live), 60.0), "maç başladı")
	var chars := ["Tank", "Visioner", "Runner", "Sniper", "Medic"]
	var n := 0
	for team in 4:
		for i in 5:
			if i == 0 and team < 2:
				continue
			NM.players[100 + n] = _p(team, false, ["Kerem", "Deniz", "Uzun Isimli Oyuncu", "Efe"][n % 4] + ("" if n < 4 else str(n)))
			NM.players[100 + n]["character"] = chars[i]
			n += 1
	NM.player_list_updated.emit()
	_talkers = [100, 102]
	NM._chat_receive({"sender": 101, "name": "Deniz", "team": 0, "channel": "team", "text": "sağdan geliyorlar", "steam_id": 0})
	await _shot("ses_hud_" + mode)
	var hud := _find(get_root(), "/HUD.gd")[0]
	var e := InputEventKey.new()
	e.keycode = KEY_TAB
	e.physical_keycode = KEY_TAB
	e.pressed = true
	Input.parse_input_event(e)
	await _wait(0.2)
	mutes.set_muted("voice", 101, true)
	var board: Control = hud.get("_scoreboard")
	var panel: Control = board.get("_panel")
	_check(board.visible and panel.size.y <= panel.offset_bottom - panel.offset_top + 0.5, "tablo planlanan boya sığıyor (%.0f)" % panel.size.y)
	var voice_btn := 0
	for b in _find(board, "/MuteButton.gd"):
		if b.get("_kind") == "voice":
			voice_btn += 1
	_check(voice_btn == (18 if solo else 4), "ses düğmesi sayısı %d" % voice_btn)
	await _shot("ses_tab_" + mode)
