extends SceneTree
## Maç içi kural testi (tek süreç, host + 1 bot): ESC menüsünde ateş yok; çıkış çemberinde çömelen kart taşıyıcısı vurulur, dışarıda vurulmaz;
## isabet ve ölüm işlenir. Çalıştır: Godot.exe --headless --path . --script res://tools/test_player_rules.gd -- x --no-steam   (APPDATA geçici klasör)

const LIMIT_MS := 120000
var NM: Node
var GM: Node
var role := "kural"
var shots := ""
var fails: Array[String] = []
var t0 := 0
var over := false
var finished := false


func _initialize() -> void:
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
	print("RULES_TEST %s: %s %s" % [role.to_upper(), "PASS" if fails.is_empty() else "FAIL", "; ".join(fails)])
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


func _in_scene(n: String) -> bool:
	return current_scene != null and String(current_scene.name).contains(n)


## Hedefe `off` uzaklığından göğüs hizasında tek mermi; verdiği hasarı döndürür
func _hit(me: Node3D, foe: Node3D, off: Vector3, crouch: bool) -> float:
	var hp := float(foe.health)
	var to := foe.global_position + Vector3(0, 0.6, 0)
	me.current_weapon._spawn_bullet.rpc(to + off, -off.normalized(), 1, 0, 30.0, crouch)
	await _wait(0.5)
	return hp - float(foe.health)


func _open_side(p: Node3D) -> Vector3:
	for i in 16:
		var d := Vector3(1.5, 0, 0).rotated(Vector3.UP, TAU * i / 16.0)
		var c := p.global_position + Vector3(0, 0.6, 0)
		if p.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(c + d, c, 1, [p.get_rid()])).is_empty():
			return d
	return Vector3(1.5, 0, 0)


func _run() -> void:
	NM = get_root().get_node("NetworkManager")
	GM = get_root().get_node("GameManager")
	await _until(_in_scene.bind("MainMenu"), 25)
	NM.create_server("H", "RulesTest")
	NM.request_change_team(0)
	NM.add_bot(1)
	GM.start_game()
	await _until(func() -> bool: return int(GM.state) == 2 and _in_scene("CharacterSelect"), 30)
	NM.request_select_character("Tank")
	_check(await _until(func() -> bool: return bool(GM.match_live), 70), "maç başladı")
	var foe: CharacterBody3D = GM.active_players[NM.get_bot_ids()[0]]
	var me: CharacterBody3D = GM.active_players[1]
	for ch in foe.get_children():
		if ch.get_script() != null and String(ch.get_script().resource_path).ends_with("BotBrain.gd"):
			ch.set_physics_process(false)
	foe._reset_bot_input()
	await _wait(4.0)   # doğma koruması bitsin
	# 1. ESC menüsü
	var hud: Node = current_scene.get_node("HUD")
	var w: Node = me.current_weapon
	var ammo := int(w.current_ammo)
	hud._toggle_pause_menu()
	Input.action_press("shoot")
	Input.action_press("move_left")
	var at := me.global_position
	await _wait(0.6)
	_check(int(w.current_ammo) == ammo, "menü açıkken ateş yok (%d/%d)" % [int(w.current_ammo), ammo])
	_check(Vector2(me.global_position.x - at.x, me.global_position.z - at.z).length() < 0.05, "menü açıkken yürüme yok")
	Input.action_release("move_left")
	hud._toggle_pause_menu()
	await _wait(0.4)
	_check(int(w.current_ammo) == ammo, "menü kapanınca basılı tuş ateş etmiyor")
	Input.action_release("shoot")
	await _wait(0.1)
	Input.action_press("shoot")
	await _wait(0.4)
	Input.action_release("shoot")
	_check(int(w.current_ammo) < ammo, "yeniden basınca ateş ediyor (%d/%d)" % [int(w.current_ammo), ammo])
	# 2. çömelme
	var cid: int = GM.cards.keys()[0]
	foe.global_position = (GM.cards[cid] as Node3D).global_position + Vector3(0, 0.1, 0)
	GM.handle_card_pickup(foe.peer_id, cid)
	_check(GM.is_card_carrier(foe.peer_id), "bot kartı aldı")
	foe.set_bot_input(Vector3.ZERO, foe.global_position + Vector3(3, 0, 0), false, false, false, true)
	await _wait(0.4)
	_check(foe.is_crouching() and not GM.is_in_door_unlock_zone(foe.peer_id), "çember dışında çömeliyor")
	_check(await _hit(me, foe, _open_side(foe), false) == 0.0, "çember dışında ayaktan atılan mermi geçti")
	foe.global_position = (GM.door_instance as Node3D).global_position + Vector3(0.8, 0.1, 0)
	foe.crouch_stamina = 1.0
	await _wait(0.3)
	_check(foe.is_crouching() and GM.is_in_door_unlock_zone(foe.peer_id), "çemberde çömeliyor")
	_check(await _hit(me, foe, _open_side(foe), false) > 0.0, "çemberde çömelen taşıyıcı vuruldu")
	# 3. ölüm
	foe.take_damage(500.0, 1, 0)
	await _wait(0.3)
	_check(bool(foe.is_dead), "ölüm işlendi")
	await _wait(1.0)
	# 4. maçtan kendi isteğiyle ayrılma: XP geri alınır
	var prof: GDScript = load("res://scenes/profile/PlayerProfile.gd")
	_check(int(prof.get_xp()) > int(GM.match_start_xp), "maçta XP kazanıldı (%d > %d)" % [int(prof.get_xp()), int(GM.match_start_xp)])
	var start_xp := int(GM.match_start_xp)
	var start_total := int(GM.match_start_total_xp)
	hud._on_leave_pressed()
	await _wait(1.0)
	_check(int(prof.get_xp()) == start_xp and int(prof.get_total_xp()) == start_total, "ayrılınca maç XP'si silindi")
	finished = true
	_done()
