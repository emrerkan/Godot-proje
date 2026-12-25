extends SceneTree
## Çıkış terminali ağ testi (iki süreç, 127.0.0.1:7777; takım modu, 3 kart). Oyun koduna dokunmaz.
## Host:   Godot.exe --headless --path . --script res://tools/test_terminal_net.gd -- host --no-steam
## Client: Godot.exe [--headless] --path . --script res://tools/test_terminal_net.gd -- client [ekran görüntüsü klasörü] --no-steam
## Maç gerçekten biter → profil/istatistik yazılır: APPDATA'yı geçici klasöre çevirerek çalıştır.
## Akış: client 2 kart + takım arkadaşı bot 1 kart → bot uzaktayken WAITING → gelince READY → E → iptal → 0 → bot kendisi okutup kazanır.

const LIMIT_MS := 110000
var NM: Node
var GM: Node
var role := ""
var shots := ""
var fails: Array[String] = []
var t0 := 0
var over := false


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	role = args[0]
	if args.size() > 1 and not args[1].begins_with("--"):
		shots = args[1]
	t0 = Time.get_ticks_msec()
	_run.call_deferred()


func _process(_d: float) -> bool:
	if not over and Time.get_ticks_msec() - t0 > LIMIT_MS:
		_check(false, "zaman aşımı")
		_done()
	return false


func _check(ok: bool, what: String) -> void:
	print("[%s] %s %s" % [role, "ok  " if ok else "HATA", what])
	if not ok:
		fails.append(what)


func _done() -> void:
	over = true
	print("TERMINAL_TEST %s: %s %s" % [role.to_upper(), "PASS" if fails.is_empty() else "FAIL", "; ".join(fails)])
	quit(0 if fails.is_empty() else 1)


func _until(cond: Callable, sec: float) -> bool:
	var end := Time.get_ticks_msec() + int(sec * 1000.0)
	while not cond.call():
		if Time.get_ticks_msec() > end:
			return false
		await process_frame
	return true


func _wait(sec: float) -> void:
	await create_timer(sec).timeout


func _shot(n: String) -> void:
	if shots.is_empty():
		return
	await RenderingServer.frame_post_draw
	get_root().get_texture().get_image().save_png("%s/%s.png" % [shots, n])


func _key(code: Key, down: bool) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = code
	ev.keycode = code
	ev.pressed = down
	Input.parse_input_event(ev)


func _mate() -> int:
	for b: int in NM.get_bot_ids():
		if int(NM.players[b]["team_id"]) == 1:
			return b
	return -1


func _run() -> void:
	NM = get_root().get_node("NetworkManager")
	GM = get_root().get_node("GameManager")
	if role == "host":
		await _host()
	else:
		await _client()
	if not over:
		_done()


func _client_id() -> int:
	for p: int in NM.players:
		if p != 1 and not NM.is_bot(p):
			return p
	return -1


func _host() -> void:
	NM.create_server("H", "TermTest")
	NM.request_change_team(0)
	NM.set_card_count(3)
	await _until(func() -> bool: return _client_id() > 0 and int(NM.players[_client_id()]["team_id"]) == 1, 40)
	NM.add_bot(0)
	NM.add_bot(1)
	var c := _client_id()
	await _until(func() -> bool: return bool(NM.players[c].get("is_ready", false)), 20)
	GM.start_game()
	await _until(func() -> bool: return int(GM.state) == 2, 10)
	await _wait(0.5)
	NM.request_select_character("Tank")
	_check(await _until(func() -> bool: return bool(GM.match_live), 70), "maç başladı")
	await _wait(1.0)
	var mate := _mate()
	var brains := {}
	for b: int in NM.get_bot_ids():
		for ch in GM.active_players[b].get_children():
			if ch.get_script() != null and String(ch.get_script().resource_path).ends_with("BotBrain.gd"):
				ch.set_physics_process(false)
				GM.active_players[b]._reset_bot_input()
				brains[b] = ch
	var ids: Array = GM.cards.keys()
	for i in 3:
		var who: int = c if i < 2 else mate
		GM.active_players[who].global_position = GM.cards[ids[i]].global_position
		GM.handle_card_pickup(who, ids[i])
	_check(int(GM.get_team_cards(1)) == 3, "3 kart takım 1'de")
	await _wait(4.0)   # client WAITING'i denetler
	var bot: CharacterBody3D = GM.active_players[mate]
	bot.global_position = GM.door_instance.global_position + Vector3(-1.0, 0.1, 2.0)
	_check(await _until(func() -> bool: return int(GM.get_unlocking_peer()) == c, 12), "client terminali başlattı")
	await _wait(1.0)
	_check(bool(GM.active_players[c].is_at_terminal()), "host client'ı terminalde görüyor")
	_check(await _until(func() -> bool: return float(GM.door_unlock) == 0.0, 8), "client iptali sıfırladı")
	await _wait(1.5)
	brains[mate].set_physics_process(true)
	brains[mate]._door_known = true
	brains[mate]._door_pos = GM.door_instance.global_position
	_check(await _until(func() -> bool: return int(GM.get_unlocking_peer()) == mate, 10), "bot terminali kullandı")
	_check(await _until(func() -> bool: return int(GM.state) == 4, 12), "maç bitti")
	_check(int(GM.winning_peer_id) == -1, "takım modunda tek kazanan yok")
	await _wait(3.0)


func _client() -> void:
	await _wait(1.5)
	NM.join_server("127.0.0.1", "C")
	_check(await _until(func() -> bool: return NM.players.size() >= 2, 25), "katıldı")
	NM.request_change_team(1)
	await _until(func() -> bool: return NM.get_bot_ids().size() >= 2, 20)
	NM.set_ready(true)
	await _until(func() -> bool: return int(GM.state) == 2, 25)
	await _wait(0.8)
	NM.request_select_character("Medic")
	_check(await _until(func() -> bool: return bool(GM.match_live), 70), "maç başladı")
	var me: int = NM.get_local_id()
	var pl: Node = GM.active_players[me]
	_check(await _until(func() -> bool: return int(GM.get_team_cards(1)) == 3, 10), "3 kart geldi")
	var door: Node3D = GM.door_instance
	pl.global_position = door.global_position + Vector3(0.4, 0.1, 1.6)
	await _wait(1.5)
	_check(int(GM.get_terminal_state(me)) == 1, "arkadaş uzaktayken WAITING (%d)" % int(GM.get_terminal_state(me)))
	await _shot("1_bekle")
	_check(await _until(func() -> bool: return int(GM.get_terminal_state(me)) == 2, 8), "arkadaş gelince READY")
	await _wait(0.5)
	await _shot("2_hazir")
	_key(KEY_E, true)   # gerçek tuş yolu
	_check(await _until(func() -> bool: return bool(pl.is_at_terminal()), 2), "terminale girdi")
	await _wait(0.75)
	await _shot("3_kart1")
	await _wait(0.8)
	await _shot("4_kart2")
	await _wait(1.9)
	await _shot("5_calisma")
	var d: Vector3 = pl.global_position - door.global_position
	_check(absf(Vector2(d.x, d.z).length() - 0.9) < 0.15, "terminalin önünde (%.2f m)" % Vector2(d.x, d.z).length())
	_check(float(GM.door_unlock) > 0.5, "kilit ilerledi %.2f" % float(GM.door_unlock))
	_key(KEY_E, false)
	Input.action_press("move_left")   # hareket iptal eder
	await _wait(0.1)
	Input.action_release("move_left")
	_check(not bool(pl.is_at_terminal()), "hareket yerelde hemen bıraktırdı")
	await _wait(0.6)
	_check(float(GM.door_unlock) == 0.0 and not bool(pl.is_at_terminal()), "iptal sonrası 0, geri girmedi")
	await _shot("6_iptal")
	_check(await _until(func() -> bool: return int(GM.get_unlocking_peer()) == _mate(), 12), "client botu terminalde görüyor")
	await _wait(3.0)
	await _shot("7_bot")
	_check(await _until(func() -> bool: return int(GM.state) == 4, 10), "maç bitti")
