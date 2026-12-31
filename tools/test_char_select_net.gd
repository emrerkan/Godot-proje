extends SceneTree
## Karakter seçimi süresi + maç sonu kaydı + ikinci maç ağ testi (127.0.0.1:7777). Oyun koduna dokunmaz.
## İki süreç:  -- host --no-steam   /  -- client --no-steam
##   1. maç: client seçmez → süre dolunca kendi yükseltmeleriyle boş karakter alır → maç biter, İKİ tarafta da istatistiğe 1 kez yazılır.
##   2. maç: client'ta bayat skor/kırık obje temizlenir; client yüklerken donar → host karakterini atar, maç yine başlar.
## Üç süreç:   -- mig_host / -- mig_a / -- mig_b  → seçim sırasında oda sahibi çıkar, kalanlar lobiye döner.
## İstatistik yazılır: APPDATA'yı geçici klasöre çevirerek çalıştır.

const LIMIT_MS := 200000
const STATS := "res://scenes/profile/MatchStats.gd"
const PROFILE := "res://scenes/profile/PlayerProfile.gd"
var NM: Node
var GM: Node
var TM: Node
var role := ""
var shots := ""
var fails: Array[String] = []
var t0 := 0
var over := false
var finished := false   # akış sona ulaştı mı (betik hatası coroutine'i sessizce keser)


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
	if not finished:
		fails.append("akış sona ulaşmadı")
	print("SELECT_TEST %s: %s %s" % [role.to_upper(), "PASS" if fails.is_empty() else "FAIL", "; ".join(fails)])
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


func _run() -> void:
	NM = get_root().get_node("NetworkManager")
	GM = get_root().get_node("GameManager")
	TM = get_root().get_node("TeamManager")
	await _until(_in_scene.bind("MainMenu"), 25)
	match role:
		"host": await _host()
		"client": await _client()
		"mig_host": await _mig_host()
		_: await _mig_client()
	if not over:
		_done()


func _in_scene(n: String) -> bool:
	return current_scene != null and String(current_scene.name).contains(n)


func _selecting() -> bool:
	return int(GM.state) == 2 and _in_scene("CharacterSelect")


func _other() -> int:
	for p: int in NM.players:
		if p != 1 and not NM.is_bot(p):
			return p
	return -1


func _matches() -> int:
	return int(load(STATS).get_totals()["matches"])


func _host() -> void:
	NM.create_server("H", "SelectTest")
	NM.request_change_team(0)
	await _until(func() -> bool: return _other() > 0, 50)
	await _until(func() -> bool: return int(NM.players[_other()]["team_id"]) == 0, 20)
	var c := _other()
	NM.add_bot(1)
	NM.add_bot(1)
	await _until(func() -> bool: return bool(NM.players[c].get("is_ready", false)), 20)
	# 1. maç
	GM.start_game()
	_check(await _until(_selecting, 30), "seçim ekranı açıldı")
	_check(await _until(func() -> bool: return float(GM.char_select_time_left) > 0.0, 5), "sayaç başladı")
	_check(float(GM.char_select_time_left) > 37.0 and float(GM.char_select_time_left) <= 40.0, "süre 40 sn (%.1f)" % float(GM.char_select_time_left))
	NM.request_select_character("Tank")
	await _wait(6.0)   # client sayacı ve ayrılma düğmesini denetler
	_check(String(NM.players[c].get("character", "")).is_empty() and int(GM.state) == 2, "seçmeyen bekleniyor")
	GM.char_select_time_left = 3.0
	_check(await _until(func() -> bool: return not String(NM.players[c].get("character", "")).is_empty(), 8), "seçmeyene karakter geldi")
	_check(String(NM.players[c]["character"]) != "Tank", "takımda tekrar yok (%s)" % NM.players[c]["character"])
	_check(str(NM.players[c].get("upgrades", {})).contains("2"), "client'ın yükseltmeleri geldi %s" % [NM.players[c].get("upgrades", {})])
	_check(await _until(func() -> bool: return bool(GM.match_live), 70), "1. maç başladı")
	var before := _matches()
	await _wait(2.0)
	TM.add_kill(0)
	await _wait(1.0)
	GM._end_game_rpc.rpc(0, "test")
	await _wait(1.0)
	_check(_matches() - before == 1, "1. maç istatistiğe %d kez yazıldı" % (_matches() - before))
	_check(await _until(_in_scene.bind("Lobby"), 30), "lobiye dönüldü")
	await _until(func() -> bool: return bool(NM.players[c].get("is_ready", false)), 20)
	# 2. maç
	GM.start_game()
	_check(await _until(_selecting, 30), "2. seçim ekranı")
	_check(String(NM.players[1].get("character", "")).is_empty(), "eski karakter silinmiş")
	await _until(func() -> bool: return float(GM.char_select_time_left) > 0.0, 5)
	_check(float(GM.char_select_time_left) > 37.0, "2. sayaç baştan (%.1f)" % float(GM.char_select_time_left))
	NM.request_select_character("Medic")
	GM.char_select_time_left = 1.0
	_check(await _until(func() -> bool: return not String(NM.players[c].get("character", "")).is_empty(), 12), "donmuş client'a karakter atandı")
	_check(String(NM.players[c]["character"]) != "Medic", "2. maçta tekrar yok")
	_check(await _until(func() -> bool: return bool(GM.match_live), 90), "2. maç başladı")
	await _wait(3.0)
	finished = true


func _client() -> void:
	NM.join_server("127.0.0.1", "C")
	_check(await _until(func() -> bool: return NM.players.size() >= 2, 25), "katıldı")
	var prof: GDScript = load(PROFILE)
	prof.load_profile()
	for ch: String in prof.CHARACTERS:
		var levels := {}
		for k: String in prof.STATS:
			levels[k] = 2
		prof.upgrades[ch] = levels
	NM.request_change_team(0)
	await _until(func() -> bool: return NM.get_bot_ids().size() >= 2, 20)
	NM.set_ready(true)
	_check(await _until(_selecting, 40), "seçim ekranı açıldı")
	_check(await _until(func() -> bool: return float(GM.char_select_time_left) > 0.0, 8), "sayaç host'tan geldi")
	await _wait(1.0)
	await _shot("1_secim")
	var ui: Node = GM._char_select_layer.get_child(0)
	ui._on_leave_pressed()
	await _wait(0.3)
	_check(int(GM.state) == 2 and String(ui._leave_btn.text) == "EMİN MİSİN?", "ilk basış yalnız sordu")
	await _shot("2_emin")
	await _until(func() -> bool: return float(GM.char_select_time_left) < 2.5, 12)
	await _shot("3_son")
	_check(await _until(func() -> bool: return bool(GM.match_live), 80), "1. maç başladı")
	var before := _matches()
	_check(await _until(func() -> bool: return int(GM.state) == 4, 20), "maç bitti")
	await _wait(0.5)
	_check(_matches() - before == 1, "1. maç istatistiğe %d kez yazıldı" % (_matches() - before))
	_check(await _until(_in_scene.bind("Lobby"), 30), "lobiye dönüldü")
	TM.scores[0] = 7
	GM.broken_props.append("eski_varil")
	NM.set_ready(true)
	_check(await _until(func() -> bool: return int(GM.state) == 2, 25), "2. seçim başladı")
	_check(int(TM.scores[0]) == 0 and GM.broken_props.is_empty(), "eski skor ve kırık obje temizlendi")
	OS.delay_msec(12000)   # yüklerken donar
	_check(await _until(func() -> bool: return bool(GM.match_live), 90), "2. maç başladı")
	_check(int(TM.scores[0]) == 0, "2. maç skoru 0'dan başladı")
	_check(GM.active_players.has(NM.get_local_id()), "karakteri doğdu")
	finished = true


func _mig_host() -> void:
	NM.create_server("H", "SelectMig")
	NM.request_change_team(0)
	await _until(func() -> bool: return NM.players.size() >= 3 and not NM.has_unassigned_players(), 60)
	GM.start_game()
	_check(await _until(_selecting, 40), "seçim ekranı açıldı")
	await _wait(6.0)
	finished = true
	# süreç biter → bağlantı kopar


func _mig_client() -> void:
	NM.join_server("127.0.0.1", role)
	_check(await _until(func() -> bool: return NM.players.size() >= 2, 40), "katıldı")
	NM.request_change_team(1 if role == "mig_a" else 2)
	_check(await _until(_selecting, 90), "seçim ekranı açıldı")
	if role == "mig_a":
		NM.request_select_character("Tank")
	_check(await _until(_in_scene.bind("Lobby"), 60), "oda sahibi çıkınca lobiye döndü")
	_check(await _until(func() -> bool: return NM.players.size() == 2, 30), "iki oyuncu yeniden aynı odada (%d)" % NM.players.size())
	_check(int(GM.state) == 1, "durum LOBBY (%d)" % int(GM.state))
	await _wait(1.0)
	for p: int in NM.players:
		_check(String(NM.players[p].get("character", "")).is_empty(), "karakter taşınmadı")
	await _wait(4.0)
	finished = true
