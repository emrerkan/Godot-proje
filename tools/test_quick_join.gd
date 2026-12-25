extends SceneTree
## HIZLI KATIL testi (iki süreç, 127.0.0.1:7777, LAN). Oda ilanları elle eklenir (aynı PC'de UDP yayını güvenilir değil).
## Host:   Godot.exe --headless --path . --script res://tools/test_quick_join.gd -- host --no-steam
## Client: Godot.exe [--headless] --path . --script res://tools/test_quick_join.gd -- client [ekran görüntüsü klasörü] --no-steam
## Akış: aday sıralaması → oda yok → ret (menüde kalır) → vazgeç → ölü odadan sonra doğru odaya girer (Lobby).

var NM: Node
var RM: Node
var role := ""
var shots := ""
var fails: Array[String] = []


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	role = args[0]
	if args.size() > 1 and not args[1].begins_with("--"):
		shots = args[1]
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print("[%s] %s %s" % [role, "ok  " if ok else "HATA", what])
	if not ok:
		fails.append(what)


func _done() -> void:
	print("QUICK_JOIN %s: %s" % [role.to_upper(), "PASS" if fails.is_empty() else "FAIL"])
	quit(0 if fails.is_empty() else 1)


func _until(cond: Callable, sec: float) -> bool:
	var end := Time.get_ticks_msec() + int(sec * 1000.0)
	while not cond.call():
		if Time.get_ticks_msec() > end:
			return false
		await process_frame
	return true


func _shot(n: String) -> void:
	if shots.is_empty():
		return
	await create_timer(0.6).timeout
	get_root().get_texture().get_image().save_png(shots.path_join(n + ".png"))


func _room(code: String, ip: String, count: int, extra: Dictionary = {}) -> Dictionary:
	var r := {"room_code": code, "room_name": "Oda " + code, "ip": ip, "player_count": count, "max_players": 12,
		"state": "lobby", "has_password": false, "map_name": "Labirent", "_ts": Time.get_ticks_msec() + 60000}
	r.merge(extra, true)
	return r


func _run() -> void:
	await process_frame
	NM = get_root().get_node("NetworkManager")
	RM = get_root().get_node("RoomManager")
	RM.transport = 0
	if role == "host":
		_check(NM.create_server("Host", "Test", "gizli", {"map": "maze", "team_size": 3}), "sunucu")
		RM.stop_hosting()   # yayın yok: ilanları client ekliyor
		_check(await _until(func() -> bool: return FileAccess.file_exists("user://qj_open"), 60.0), "şifre kaldırma isteği")
		NM.set_room_password("")
		_check(await _until(func() -> bool: return NM.players.size() == 2, 40.0), "oyuncu girdi")
		await create_timer(2.0).timeout
		_done()
		return

	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://qj_open"))
	change_scene_to_file("res://scenes/ui/MainMenu.tscn")
	await create_timer(3.0).timeout
	var menu := current_scene
	for c in menu.get_children():   # "Tekrar hoş geldin" görüntüyü kapatmasın
		if c.get_script() and String(c.get_script().resource_path).ends_with("WelcomeBack.gd"):
			c.queue_free()
	await _shot("1_menu")

	RM.discovered_rooms = {"A": _room("A", "x", 3), "B": _room("B", "x", 7), "C": _room("C", "x", 12),
		"D": _room("D", "x", 9, {"state": "game"}), "E": _room("E", "x", 9, {"has_password": true}),
		"F": _room("F", "x", 9, {"version": "0.0.0-x"})}
	var codes: Array = RM.quick_join_candidates().map(func(r: Dictionary) -> String: return r["room_code"])
	_check(codes == ["B", "A"], "aday sırası %s" % [codes])
	RM.discovered_rooms = {}

	menu._start_quick_join()
	await _shot("2_arama")
	_check(await _until(func() -> bool: return not menu._quick_active, 8.0), "oda yoksa arama biter")
	_check(menu._quick_retry_btn.visible, "tekrar dene görünür")
	await _shot("3_yok")

	# Şifresiz ilan edilmiş ama şifreli oda → host reddeder
	menu._start_quick_join()
	RM.discovered_rooms["R"] = _room("R", "127.0.0.1", 3)
	await _shot("4_giriliyor")
	_check(await _until(func() -> bool: return not menu._quick_active, 15.0), "ret sonrası arama biter")
	_check(menu._quick_reason == "Yanlış şifre!", "ret sebebi: " + menu._quick_reason)
	_check(current_scene == menu and not NM._is_migrating, "ret sonrası menüde, migration yok")

	# Bağlanırken vazgeç
	menu._start_quick_join()
	RM.discovered_rooms["R"] = _room("R", "192.0.2.1", 3)
	await create_timer(1.5).timeout
	_check(menu._quick_failed == false and menu._quick_active, "bağlanıyor")
	menu._close_quick_join()
	await create_timer(1.0).timeout
	_check(current_scene == menu and not NM._is_migrating and not menu._quick_layer.visible, "vazgeçince menüde")

	# Ölü oda (daha kalabalık) → zaman aşımı → çalışan oda
	FileAccess.open("user://qj_open", FileAccess.WRITE).store_string("1")
	await create_timer(1.0).timeout
	menu._start_quick_join()
	RM.discovered_rooms["DEAD"] = _room("DEAD", "192.0.2.1", 8)
	RM.discovered_rooms["OK"] = _room("OK", "127.0.0.1", 1)
	_check(await _until(func() -> bool: return current_scene != null and current_scene.scene_file_path.ends_with("Lobby.tscn"), 25.0), "lobiye girdi")
	_check(NM.players.size() == 2, "oyuncu sayısı %d" % NM.players.size())
	await create_timer(1.0).timeout
	_done()
