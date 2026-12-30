extends SceneTree
## Tuzak ağ testi (iki süreç, 127.0.0.1:7777): kapanın üstüne kayma, acı pozu, bıçak, kurtulma, ölüm, çözme pozları (kendini / arkadaşını). Oyun koduna dokunmaz.
## Host:   Godot.exe --headless --path . --script res://tools/test_trap_net.gd -- host --no-steam
## Client: Godot.exe [--headless] --path . --script res://tools/test_trap_net.gd -- client [ekran görüntüsü klasörü] --no-steam

const LIMIT_MS := 90000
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
	print("TRAP_TEST %s: %s %s" % [role.to_upper(), "PASS" if fails.is_empty() else "FAIL", "; ".join(fails)])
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


func _bot() -> int:
	return int(NM.get_bot_ids()[0])


func _solving(pl: Node) -> bool:
	return pl._anim_player.current_animation == "TerminalWork" and bool(pl._hand_rifle.stowed) and float(pl._upper.layer_weight) < 0.05


func _pm() -> Node:
	return get_root().find_child("PowerupManager", true, false)


func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _pose_ok(pl: Node) -> bool:
	return pl._anim_player.current_animation == "TrapHurt" and bool(pl._hand_rifle.stowed) and float(pl._upper.layer_weight) < 0.05


func _host() -> void:
	NM.create_server("H", "TrapTest")
	NM.request_change_team(0)
	await _until(func() -> bool: return _client_id() > 0 and int(NM.players[_client_id()]["team_id"]) == 1, 30)
	var c := _client_id()
	NM.add_bot(1)
	await _until(func() -> bool: return bool(NM.players[c].get("is_ready", false)), 20)
	GM.start_game()
	await _until(func() -> bool: return int(GM.state) == 2, 10)
	await _wait(0.5)
	NM.request_select_character("Tank")
	_check(await _until(func() -> bool: return bool(GM.match_live), 45), "maç başladı")
	await _wait(1.5)
	var pl: Node = GM.active_players[c]
	var bot: Node = GM.active_players[_bot()]
	for ch in bot.get_children():
		if ch.get_script() != null and String(ch.get_script().resource_path).ends_with("BotBrain.gd"):
			ch.set_physics_process(false)
	bot._reset_bot_input()
	var far: Vector3 = GM.active_players[1].global_position
	bot.global_position = far
	var start: Vector3 = pl.global_position
	# Duvarsız yön: kapan 0,8 m yanında
	var dir := Vector3.ZERO
	for d: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3.FORWARD, Vector3.BACK]:
		if not pl.test_move(pl.global_transform, d * 0.9):
			dir = d
			break
	var spot := start + dir * 0.8
	pl.health = 100000.0 if pl.health is float else 100000
	_pm()._trap_spawn_rpc.rpc(9001, spot, 0, 1)
	_check(await _until(func() -> bool: return bool(pl.is_trapped), 3), "yakalandı")
	await _wait(1.2)
	_check(_flat(pl.global_position, spot) < 0.12, "host: kapanın üstünde (%.2f m, başta %.2f)" % [_flat(pl.global_position, spot), _flat(start, spot)])
	_check(_pose_ok(pl), "host: acı pozu")
	_check(await _until(func() -> bool: return float(pl._stab_timer) > 0.0, 6), "host: tuzakta bıçak görüldü")
	await _wait(1.6)
	_check(_pose_ok(pl), "host: bıçaktan sonra poz geri geldi")
	_pm()._trap_freed_rpc.rpc(9001, -1)
	await _wait(0.8)
	_check(not bool(pl.is_trapped) and not bool(pl._hand_rifle.stowed) and pl._anim_player.current_animation != "TrapHurt", "host: kurtuldu, tüfek geri")
	# İkinci tuzakta ölüm + doğma
	_pm()._trap_spawn_rpc.rpc(9002, pl.global_position, 0, 1)
	await _until(func() -> bool: return bool(pl.is_trapped), 3)
	await _wait(0.6)
	pl.health = 5
	_check(await _until(func() -> bool: return bool(pl.is_dead), 5), "tuzakta öldü")
	_check(not bool(pl._hand_rifle.stowed) and pl._anim_player.current_animation != "TrapHurt", "ölüm animasyonu oynuyor (%s)" % pl._anim_player.current_animation)
	await _until(func() -> bool: return not bool(pl.is_dead), 8)
	await _wait(0.6)
	_check(not bool(pl.is_trapped) and float(pl._upper.layer_weight) > 0.9, "doğunca normal")
	await _wait(1.5)
	# Kendini çözme (Tuzak Çözücü yolu)
	_pm()._trap_spawn_rpc.rpc(9003, pl.global_position, 0, 1)
	await _until(func() -> bool: return bool(pl.is_trapped), 5)
	pl.health = 90
	await _wait(0.5)
	_pm()._traps[9003].self_rescue = true
	await _wait(1.3)
	_check(_solving(pl), "host: kendini çözüyor pozu")
	_check(await _until(func() -> bool: return not bool(pl.is_trapped), 4), "kendini çözdü")
	await _wait(0.6)
	_check(not bool(pl._hand_rifle.stowed), "host: çözdükten sonra tüfek geri")
	# Arkadaşını kurtarma: bot kapanda, client 1,8 m ötede
	var p: Vector3 = pl.global_position
	var d := Vector3.RIGHT
	for q: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3.FORWARD, Vector3.BACK]:
		if not pl.test_move(pl.global_transform, q * 2.4):
			d = q
			break
	bot.global_position = p + d * 1.8
	bot._last_anim_pos = bot.global_position
	_pm()._trap_spawn_rpc.rpc(9004, p + d * 1.8, 0, 1)
	_check(await _until(func() -> bool: return bool(pl._rescue_on), 5), "host: client diz çöktü")
	await _wait(0.7)
	_check(_solving(pl), "host: kurtarma pozu")
	_check(absf(_flat(pl.global_position, bot.global_position) - 1.0) < 0.15, "host: kapanın yanında (%.2f m)" % _flat(pl.global_position, bot.global_position))
	_check(await _until(func() -> bool: return not bool(pl._rescue_on), 3), "host: hareket edince kalktı")
	_check(await _until(func() -> bool: return not bool(bot.is_trapped), 8), "bot kurtuldu")
	await _wait(0.8)
	_check(not bool(pl._rescue_on) and not bool(pl._hand_rifle.stowed) and not bool(bot._hand_rifle.stowed), "host: ikisi de normal")
	# Bot kurtarıcı: client kapanda, bot yanında
	bot.global_position = pl.global_position + d * 1.6
	_pm()._trap_spawn_rpc.rpc(9005, pl.global_position, 0, 1)
	await _wait(1.6)
	_check(_solving(bot) and bool(bot._rescue_on), "bot da diz çöküp kurtarıyor")
	await _until(func() -> bool: return not bool(pl.is_trapped), 6)
	await _wait(1.5)


func _client() -> void:
	await _wait(1.5)
	NM.join_server("127.0.0.1", "C")
	_check(await _until(func() -> bool: return NM.players.size() >= 2, 25), "katıldı")
	NM.request_change_team(1)
	await _wait(0.5)
	NM.set_ready(true)
	await _until(func() -> bool: return int(GM.state) == 2, 25)
	await _wait(0.8)
	NM.request_select_character("Medic")
	_check(await _until(func() -> bool: return bool(GM.match_live), 45), "maç başladı")
	var pl: Node = GM.active_players[NM.get_local_id()]
	_check(await _until(func() -> bool: return bool(pl.is_trapped), 10), "yakalandı")
	await _wait(1.0)
	_check(_flat(pl.global_position, pl._trap_spot) < 0.05, "client: kapanın üstünde (%.2f m)" % _flat(pl.global_position, pl._trap_spot))
	_check(_pose_ok(pl), "client: acı pozu")
	_check(pl.is_on_floor(), "yerde")
	await _shot("trap_1")
	await _wait(0.7)
	await _shot("trap_2")
	pl._stab_cooldown = 0.0
	pl._broadcast_action(pl.Action.STAB)
	await _wait(0.3)
	_check(not bool(pl._hand_rifle.stowed) and float(pl._upper.layer_weight) > 0.5, "bıçak anında üst gövde açık")
	await _shot("trap_3_bicak")
	_check(await _until(func() -> bool: return not bool(pl.is_trapped), 8), "kurtuldu")
	await _wait(0.5)
	_check(not bool(pl._hand_rifle.stowed), "tüfek geri geldi")
	await _shot("trap_4_serbest")
	_check(await _until(func() -> bool: return bool(pl.is_dead), 12), "ikinci tuzakta öldü")
	await _until(func() -> bool: return not bool(pl.is_dead), 8)
	await _wait(0.6)
	_check(not bool(pl.is_trapped) and not bool(pl._hand_rifle.stowed), "client: doğunca normal")
	# Kendini çözme
	_check(await _until(func() -> bool: return bool(pl.is_trapped), 8), "üçüncü tuzak")
	_check(await _until(func() -> bool: return _solving(pl), 4), "client: kendini çözüyor pozu")
	await _wait(0.6)
	await _shot("trap_5_kendini")
	await _until(func() -> bool: return not bool(pl.is_trapped), 5)
	# Arkadaşını kurtarma
	var bot: Node = GM.active_players[_bot()]
	_check(await _until(func() -> bool: return bool(pl._rescue_on), 8), "client: diz çöktü")
	await _wait(1.2)
	_check(_solving(pl) and bot._anim_player.current_animation == "TrapHurt", "client: kurtarma pozu + bot acı pozu")
	_check(absf(_flat(pl.global_position, bot.global_position) - 1.0) < 0.15, "client: kapanın yanında (%.2f m)" % _flat(pl.global_position, bot.global_position))
	await _shot("trap_6_arkadas")
	pl._stab_cooldown = 5.0
	Input.action_press("shoot")
	await _wait(0.25)
	Input.action_release("shoot")
	_check(not bool(pl._rescue_on) and not bool(pl._hand_rifle.stowed), "ateş edince hemen kalktı")
	_check(int(pl.current_weapon.current_ammo) < int(pl.current_weapon.max_ammo), "aynı basışta ateş edildi")
	_check(await _until(func() -> bool: return bool(pl._rescue_on), 2), "durunca yeniden diz çöktü")
	_check(await _until(func() -> bool: return not bool(bot.is_trapped), 8), "client: bot kurtuldu")
	await _wait(0.6)
	_check(not bool(pl._rescue_on) and not bool(pl._hand_rifle.stowed), "client: tüfek geri")
	_check(await _until(func() -> bool: return bool(bot._rescue_on), 6), "client: bot diz çökmüş görünüyor")
	await _until(func() -> bool: return not bool(pl.is_trapped), 6)
