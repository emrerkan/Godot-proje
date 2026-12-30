extends SceneTree
## Yazı susturma + TAB skor tablosu testi. Maç kurulduğu için APPDATA geçici klasöre çevrilerek çalıştırılmalı.
##   Tek süreç : Godot.exe --headless --path . --script res://tools/test_mute.gd [-- team|solo] [shots=<klasör>]
##               (görüntü için tools/godot_gizli.ps1; oyunculardan bazıları listeye elle eklenen sahte kayıtlardır)
##   LAN       : biri "-- host", diğeri "-- client" (localhost; ayrılıp aynı adla dönme dahil)
## Sonuç: "MUTE_TEST <ad>: PASS/FAIL"
const M := "res://scenes/settings/MuteList.gd"
var NM: Node
var GM: Node
var TM: Node
var mutes: GDScript
var settings: GDScript
var shots := ""
var mode := "team"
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
	TM = get_root().get_node("TeamManager")
	mutes = load(M)
	settings = load("res://scenes/settings/GameSettings.gd")
	mutes._set_save_path_for_tests("user://test_muted_%s.cfg" % mode)
	match mode:
		"host": await _net_host()
		"client": await _net_client()
		_: await _local(mode == "solo")
	print("MUTE_TEST %s: %s" % [mode, "PASS" if fails == 0 else "FAIL (%d)" % fails])
	quit(0 if fails == 0 else 1)


func _shot(shot_name: String) -> void:
	if shots.is_empty():
		return
	await _wait(0.4)
	await RenderingServer.frame_post_draw
	get_root().get_texture().get_image().save_png("%s/%s.png" % [shots, shot_name])


func _find(node: Node, script_file: String, out: Array[Node] = []) -> Array[Node]:
	var s: Script = node.get_script()
	if s != null and s.resource_path.ends_with(script_file) and not node.is_queued_for_deletion():
		out.append(node)
	for c in node.get_children():
		_find(c, script_file, out)
	return out


func _button(root: Node, pid: int) -> Button:
	for b in _find(root, "/MuteButton.gd"):
		if int(b.get("_pid")) == pid and b.get("_kind") == "text":
			return b as Button
	return null


## Gerçek fare olayı (tasarım koordinatı → pencere koordinatı)
func _mouse(c: Control, click := false) -> void:
	var p: Vector2 = get_root().get_final_transform() * (c.get_global_transform_with_canvas() * (c.size * 0.5))
	var mv := InputEventMouseMotion.new()
	mv.position = p
	mv.global_position = p
	Input.parse_input_event(mv)
	await process_frame
	await process_frame
	if not click:
		return
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = down
		e.position = p
		e.global_position = p
		Input.parse_input_event(e)
		await process_frame
		await process_frame


func _tab(down: bool) -> void:
	var e := InputEventKey.new()
	e.keycode = KEY_TAB
	e.physical_keycode = KEY_TAB
	e.pressed = down
	Input.parse_input_event(e)
	for i in 4:
		await process_frame


func _fake(pid: int, team: int, pname: String, character := "", steam := 0) -> void:
	NM.players[pid] = {"name": pname, "team_id": team, "is_ready": true, "powers": {}, "steam_id": steam}
	if not character.is_empty():
		NM.players[pid]["character"] = character


func _say(pid: int, text: String, channel := "all") -> void:
	var d: Dictionary = NM.players[pid]
	NM._chat_receive({"sender": pid, "name": d["name"], "team": d["team_id"], "channel": channel, "text": text, "steam_id": d.get("steam_id", 0)})


func _chat_text(root: Node) -> String:
	var out := ""
	for c in _find(root, "/ChatBox.gd"):
		out += (c.get("_log") as RichTextLabel).get_parsed_text()
	return out


# ───────── tek süreç ─────────

func _local(solo: bool) -> void:
	NM.create_server("Tester", "MuteTest")
	NM.request_change_team(0)
	if solo:
		NM.set_win_mode("deathmatch")
	var bot: int = NM.add_bot(1)
	change_scene_to_file("res://scenes/ui/Lobby.tscn")
	await _wait(1.5)
	if not solo:
		await _lobby(bot)
	for pid: int in NM.players:
		_check(int(NM.players[pid]["team_id"]) >= 0, "takımı var: %d %s" % [pid, NM.players[pid]["name"]])
	GM.start_game()
	_check(await _until(func() -> bool: return int(GM.state) == 2 and current_scene != null and current_scene.name.contains("Character"), 20.0), "karakter seçimi açıldı")
	NM.request_select_character("Tank")
	_check(await _until(func() -> bool: return bool(GM.match_live), 90.0), "maç başladı")
	await _wait(1.0)
	await _match(solo, bot)


func _lobby(bot: int) -> void:
	print("LOBİ")
	_fake(11, 0, "Kerem")
	_fake(12, 1, "UzunIsimliOyuncu42")
	_fake(13, -1, "Deniz")
	_fake(14, 1, "SteamKisi", "", 76561190000000001)
	NM.player_list_updated.emit()
	await _wait(0.8)
	_check(not mutes.can_mute(1), "kendini susturamaz")
	_check(not mutes.can_mute(bot), "bot susturulamaz")
	_check(_button(current_scene, 1) == null and _button(current_scene, bot) == null, "kendinde ve botta düğme yok")
	_say(12, "eski-mesaj")
	_say(11, "kerem-mesaj")
	var b := _button(current_scene, 12)
	_check(b != null and _button(current_scene, 13) != null, "oyuncularda ve takımsızda düğme var")
	await _mouse(b)
	_check((b.get_parent() as Control).modulate.a > 0.9, "üzerine gelince düğme belirir")
	await _shot("lobi_uzerinde")
	var team_before := int(NM.players[1]["team_id"])
	await _mouse(b, true)
	_check(mutes.is_text_muted(12), "gerçek tıklama susturdu")
	_check(int(NM.players[1]["team_id"]) == team_before, "düğmeye tıklamak takım değiştirmedi")
	_check(not _chat_text(current_scene).contains("eski-mesaj") and _chat_text(current_scene).contains("kerem-mesaj"), "eski mesaj gizlendi, başkasınınki durdu")
	_say(12, "yeni-mesaj")
	_check(not _chat_text(current_scene).contains("yeni-mesaj"), "yeni mesaj gizli")
	await _shot("lobi_susturuldu")
	# ayrılıp aynı adla dönme
	NM.players.erase(12)
	_fake(22, 1, "UzunIsimliOyuncu42")
	_check(mutes.is_text_muted(22), "LAN: aynı adla dönen susturulmuş kalır")
	mutes.set_text_muted(22, false)
	_check(not mutes.is_text_muted(22), "geri açıldı")
	_check(_chat_text(current_scene).contains("yeni-mesaj"), "geri açınca mesajlar döndü")
	# aynı adlı iki kişi: yalnız biri
	_fake(23, 2, "Ikiz")
	_fake(24, 3, "Ikiz")
	mutes.set_text_muted(23, true)
	_check(mutes.is_text_muted(23) and not mutes.is_text_muted(24), "aynı adlı diğer kişi etkilenmez")
	# Steam: kalıcı
	mutes.set_text_muted(14, true)
	mutes.reset_session()
	_check(not mutes.is_text_muted(23), "oda bitince LAN susturması silinir")
	mutes._set_save_path_for_tests("user://test_muted_%s.cfg" % mode)
	NM.players[14]["name"] = "AdiniDegistirdi"
	_check(mutes.is_text_muted(14), "Steam susturması dosyadan döndü, ad değişse de sürer")
	mutes.set_text_muted(14, false)
	mutes._set_save_path_for_tests("user://test_muted_%s.cfg" % mode)
	_check(not mutes.is_text_muted(14), "Steam susturması kalıcı kaldırıldı")
	for pid in [11, 13, 14, 22, 23, 24]:
		NM.players.erase(pid)
	NM.player_list_updated.emit()


func _match(solo: bool, bot: int) -> void:
	print("MAÇ")
	var chars := ["Tank", "Visioner", "Runner", "Sniper", "Medic"]
	var names := ["Kerem", "Deniz", "Efe", "UzunIsimliOyuncu42", "Mira", "Arda", "Can", "Ece", "Selin", "Kaan", "Naz", "Ozan", "Pelin", "Rüzgar", "Su", "Tuna", "Umut", "Yaz", "Zeynep"]
	var n := 0
	for team in 4:
		for i in 5:
			if (team == 0 and i == 0) or (team == 1 and i == 0):
				continue   # yerel oyuncu ve gerçek bot
			var pid: int = 100 + n
			_fake(pid, team, names[n], chars[i])
			GM.player_stats[pid] = {"kills": (n * 7) % 23, "deaths": (n * 5) % 17}
			NM.pings[pid] = 20 + n * 9
			n += 1
	TM.scores = {0: 21, 1: 34, 2: 12, 3: 34}
	NM.player_list_updated.emit()
	var hud := _find(get_root(), "/HUD.gd")[0]
	var pl: Node = GM.active_players[1]
	settings.cursor_pos = Vector2(700, 300)
	await process_frame
	_check(settings.cursor_active, "maçta nişangah etkin")
	await _tab(true)
	var board: Control = hud.get("_scoreboard")
	_check(board.visible and settings.board_open, "TAB tabloyu açtı")
	_check(not settings.cursor_active and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "fare serbest")
	var victim := 102
	var b := _button(board, victim)
	_check(b != null and _button(board, 1) == null and _button(board, bot) == null, "düğme yalnız insanlarda")
	_check(_find(board, "/MuteButton.gd").filter(func(n: Node) -> bool: return n.get("_kind") == "text").size() == 18, "18 oyuncunun hepsinde yazı düğmesi")
	var panel: Control = board.get("_panel")
	var want: float = panel.offset_bottom - panel.offset_top
	_check(panel.size.y <= want + 0.5, "tablo planlanan boya sığıyor (%.0f / %.0f)" % [panel.size.y, want])
	_check(panel.offset_top + 540.0 >= 0.0 and panel.offset_top + 540.0 + panel.size.y <= 1080.0, "tablo 1080 yüksekliğe sığıyor (%.0f-%.0f)" % [panel.offset_top + 540.0, panel.offset_top + 540.0 + panel.size.y])
	await _shot("tab_%s" % mode)
	var order: Array = (board.get("_order") as Array).duplicate()
	var ammo := int(pl.get("current_weapon").get("current_ammo"))
	await _mouse(b, true)
	_check(mutes.is_text_muted(victim), "tablodan tıklayınca susturuldu")
	Input.action_press("shoot")
	await _wait(0.6)
	Input.action_release("shoot")
	_check(int(pl.get("current_weapon").get("current_ammo")) == ammo, "tablo açıkken ateş yok")
	_check(settings.aim_screen_position(get_root()) == Vector2(700, 300), "nişan yerinde duruyor")
	GM.player_stats[victim]["kills"] = 99
	NM.pings_updated.emit()
	await _wait(0.2)
	_check(_button(board, victim) == b, "güncellemede düğme yeniden kurulmadı")
	_check(board.get("_order") == order, "sıra sabit kaldı")
	var found := false
	for l in board.find_children("*", "Label", true, false):
		found = found or (l as Label).text == "99"
	_check(found, "sayı güncellendi")
	_say(victim, "gizli-mac")
	_say(103, "gorunen-mac")
	await _wait(0.2)
	_check(not _chat_text(hud).contains("gizli-mac") and _chat_text(hud).contains("gorunen-mac"), "maç sohbeti süzüldü")
	await _shot("tab_%s_susturuldu" % mode)
	await _tab(false)
	_check(not board.visible and not settings.board_open and settings.cursor_active, "TAB bırakınca oyuna döndü")
	_check(settings.cursor_pos.distance_to(Vector2(700, 300)) < 2.0, "nişangah kaldığı yerden sürdü (%s)" % settings.cursor_pos)
	Input.action_press("shoot")
	await _wait(0.6)
	Input.action_release("shoot")
	_check(int(pl.get("current_weapon").get("current_ammo")) < ammo, "tablo kapanınca ateş çalışıyor")
	await _tab(true)
	_check(int((board.get("_order") as Array).find(victim)) != order.find(victim), "yeniden açınca sıra tazelendi")
	await _tab(false)


# ───────── LAN ─────────

func _peer_named(pname: String) -> int:
	for pid: int in NM.players:
		if NM.players[pid].get("name", "") == pname:
			return pid
	return 0


func _heard(text: String) -> bool:
	return NM.chat_history.any(func(m: Dictionary) -> bool: return m.get("text", "") == text)


func _net_host() -> void:
	NM.create_server("Ev", "MuteNet")
	change_scene_to_file("res://scenes/ui/Lobby.tscn")
	_check(await _until(func() -> bool: return _peer_named("Konuk") != 0 and _heard("selam-1"), 40.0), "konuk geldi ve yazdı")
	var old := _peer_named("Konuk")
	mutes.set_text_muted(old, true)
	_check(not _chat_text(current_scene).contains("selam-1"), "gelen mesaj gizlendi")
	NM.send_chat("devam", "all")
	_check(await _until(func() -> bool: return _peer_named("Konuk") == 0, 20.0), "konuk ayrıldı")
	_check(not _chat_text(current_scene).contains("selam-1"), "ayrılınca da gizli")
	_check(await _until(func() -> bool: return _peer_named("Konuk") != 0 and _heard("selam-2"), 30.0), "konuk geri geldi")
	_check(_peer_named("Konuk") != old, "peer id değişti")
	_check(mutes.is_text_muted(_peer_named("Konuk")) and not _chat_text(current_scene).contains("selam-2"), "geri dönünce de susturulmuş")
	NM.send_chat("bitti", "all")
	await _wait(1.0)


func _net_client() -> void:
	for i in 2:
		NM.join_server("127.0.0.1", "Konuk")
		_check(await _until(func() -> bool: return _peer_named("Ev") != 0 and NM.players.has(NM.get_local_id()), 20.0), "bağlandı %d" % (i + 1))
		await _wait(0.5)
		NM.send_chat("selam-%d" % (i + 1), "all")
		_check(await _until(func() -> bool: return _heard(["devam", "bitti"][i]), 20.0), "susturan kişinin mesajı geliyor %d" % (i + 1))
		NM.disconnect_all()
		await _wait(1.5)
