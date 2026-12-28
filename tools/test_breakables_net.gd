extends SceneTree
## Patlayan varil + elektrik kutusu testi (Depo haritası, port 7777 → iki bölüm AYNI ANDA çalışmaz).
## Nişan/görsel (tek süreç, PENCERELİ — gerçek nişan ve ateş girdisi):
##   Godot.exe --path . --script res://tools/test_breakables_net.gd -- aim <ekran görüntüsü klasörü> --no-steam
##   (sona harita id'si eklenebilir: -- aim <klasör> desert_v3_1 --no-steam)
## Denetim (tek headless süreç, ağsız; bayrağı açık TÜM haritalar: gövde, vurulabilirlik, lamba, doğuş mesafesi):
##   Godot.exe --headless --path . --script res://tools/test_breakables_net.gd -- audit [harita,harita…] --no-steam
##   (harita başına ~10 sn; listeyi bölüp birkaç süreci aynı anda çalıştır)
## Ağ (3 headless süreç: host + c1 + c2): client vuruşu, zincir, öldürme kredisi, onarım, bomba, host migration:
##   Godot.exe --headless --path . --script res://tools/test_breakables_net.gd -- host|c1|c2 --no-steam
## Profil/istatistik yazılabilir: APPDATA'yı geçici klasöre çevirerek çalıştır.

const LIMIT_MS := 80000
const SETTINGS := preload("res://scenes/settings/GameSettings.gd")
var NM: Node
var GM: Node
var role := ""
var shots := ""
var map_id := "warehouse_v3"
var fails: Array[String] = []
var t0 := 0
var over := false


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	role = args[0]
	if args.size() > 1 and not args[1].begins_with("--"):
		shots = args[1]
	if args.size() > 2 and not args[2].begins_with("--"):
		map_id = args[2]
	t0 = Time.get_ticks_msec()
	_run.call_deferred()


func _process(_d: float) -> bool:
	if not over and Time.get_ticks_msec() - t0 > LIMIT_MS:
		_check(false, "zaman aşımı")
		_done()
	return false


func _check(ok: bool, what: String, critical := false) -> void:
	print("[%s %5.1f] %s %s" % [role, Time.get_ticks_msec() / 1000.0, "ok  " if ok else "HATA", what])
	if not ok:
		fails.append(what)
		if critical and not over:   # devamı anlamsız → bekletmeden bitir
			_done()


func _done() -> void:
	over = true
	print("BREAKABLES_TEST %s: %s %s" % [role.to_upper(), "PASS" if fails.is_empty() else "FAIL", "; ".join(fails)])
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


func _br() -> Node:
	return current_scene.get_node_or_null("Breakables") if current_scene else null


func _run() -> void:
	NM = get_root().get_node("NetworkManager")
	GM = get_root().get_node("GameManager")
	if role == "host":
		await _host()
	elif role == "aim":
		await _aim()
	elif role == "audit":
		await _audit()
	else:
		await _client()
	if not over:
		_done()


## Pencereli süreç ilk açılışta shader derlerken donabiliyor → test boyunca ENet zaman aşımı uzun
func _long_timeout() -> void:
	var enet := get_multiplayer().multiplayer_peer as ENetMultiplayerPeer
	for id: int in (get_multiplayer().get_peers() if NM.is_host() else PackedInt32Array([1])):
		enet.get_peer(id).set_timeout(32, 60000, 90000)


func _by_team(t: int) -> int:
	for p: int in NM.players:
		if int(NM.players[p]["team_id"]) == t:
			return p
	return -1


## Host: maçı kurar, herkes yüklenince geri sayımı atlar, takım 3'teki botu durdurur
func _start_match() -> void:
	NM.add_bot(3)
	GM.start_game()
	await _until(func() -> bool: return int(GM.state) == 2, 10)
	await _wait(0.3)
	NM.request_select_character("Tank")
	await _until(func() -> bool: return int(GM.state) == 3 and _br() != null and GM._local_loaded, 50)
	var first := _ids(true)[0]
	_br()._host_hit(first, 1, true)
	_check(int(_br()._items[first]["hp"]) == 3, "ısınmada varil hasar almaz")
	await _until(func() -> bool: return float(GM._countdown_left) >= 0.0, 40)
	GM._countdown_left = 0.05
	_check(await _until(func() -> bool: return bool(GM.match_live), 5), "maç başladı", true)
	_check(map_id != "warehouse_v3" or _br()._items.size() == 32, "obje kayıtlı (%d)" % _br()._items.size())
	var bp := _bot()
	for ch in bp.get_children():
		if ch.get_script() != null and String(ch.get_script().resource_path).ends_with("BotBrain.gd"):
			ch.set_physics_process(false)
	bp._reset_bot_input()
	for p: Node in GM.active_players.values():
		p._spawn_invuln_left = 0.0


## Haritadaki variller (true) ya da elektrik kutuları (false)
func _ids(barrels: bool) -> Array[String]:
	var out: Array[String] = []
	for id: String in _br()._items:
		if bool(_br()._items[id]["barrel"]) == barrels and not _br()._items[id]["crate"]:
			out.append(id)
	return out


func _audit() -> void:
	for m: Dictionary in NM.MAPS:
		if shots != "" and m["id"] not in shots.split(","):   # audit'te 2. argüman = harita listesi
			continue
		if not bool(m.get("breakables", false)):
			print("---- %s: kapalı" % m["id"])
			continue
		NM.room_settings["map"] = m["id"]
		change_scene_to_file(m["scene"])
		await process_frame
		_check(await _until(func() -> bool: return _br() != null and bool(current_scene.is_map_ready), 40), "%s kuruldu" % m["id"], true)
		await physics_frame
		await physics_frame
		var items: Dictionary = _br()._items
		var props := 0
		for mi in current_scene.find_children("*", "MeshInstance3D", true, false):
			props += 1 if String(mi.name).contains("Barrel") or String(mi.name).contains("PowerBox") or String(mi.name).contains("Jerrycan") else 0
		_check(_ids(true).size() + _ids(false).size() == props, "%s: %d varil + %d kutu (modelde %d)" % [m["id"], _ids(true).size(), _ids(false).size(), props])
		var spawns: Array[Vector3] = []
		for t: int in get_root().get_node("TeamManager").spawn_points:
			for sp: Variant in get_root().get_node("TeamManager").spawn_points[t]:
				spawns.append(sp if sp is Vector3 else sp.global_position)
		var near := INF
		var blocked: Array[String] = []
		var dark: Array[String] = []
		for id: String in items:
			var it: Dictionary = items[id]
			if _firing_spots(it).is_empty():
				blocked.append(id)
			if it["crate"]:
				continue
			var c: Vector3 = it["center"]
			if it["barrel"]:
				for sp in spawns:
					near = minf(near, Vector2(sp.x - c.x, sp.z - c.z).length())
				continue
			var lamps := 0
			for l in current_scene.get_node("WallLamps").get_children():
				lamps += 1 if l is Marker3D and Vector2(l.global_position.x - c.x, l.global_position.z - c.z).length() <= it["radius"] else 0
			if float(it["radius"]) > 18.0:
				print("     %s yarıçapı %.1f m, %d lamba" % [id, it["radius"], lamps])
			if lamps == 0:
				dark.append(id)
		_check(blocked.is_empty(), "%s: vurulamayan %s" % [m["id"], blocked])
		_check(dark.is_empty(), "%s: yakınında lamba olmayan kutu %s" % [m["id"], dark])
		_check(near > 3.5, "%s: doğuşa en yakın varil %.1f m (%d doğuş noktası)" % [m["id"], near, spawns.size()])


func _bot() -> CharacterBody3D:
	return GM.active_players[_by_team(3)]


func _create() -> void:
	NM.create_server("H", "BreakTest")
	NM.request_change_team(0)
	NM.set_map(map_id)
	NM.set_win_mode("timed")


func _host() -> void:
	_create()
	_check(await _until(func() -> bool: return _by_team(1) > 0 and _by_team(2) > 0, 25), "clientlar geldi", true)
	_long_timeout()
	await _until(func() -> bool: return bool(NM.players[_by_team(1)]["is_ready"]) and bool(NM.players[_by_team(2)]["is_ready"]), 10)
	await _start_match()
	var br := _br()
	var bp := _bot()
	var c := _by_team(1)
	bp.global_position = br._items["Barrel_01"]["mesh"].global_position + Vector3(1.2, 0.05, 0.8)
	bp.health = 5.0
	var k0 := int(GM.player_stats.get(c, {}).get("kills", 0))
	_check(await _until(func() -> bool: return "Barrel_01" in GM.broken_props, 12), "client vuruşu varili patlattı", true)
	await _wait(1.0)
	_check("Barrel_02" in GM.broken_props and "Barrel_04" in GM.broken_props, "zincirleme %s" % str(GM.broken_props))
	_check(int(GM.player_stats.get(c, {}).get("kills", 0)) == k0 + 1, "öldürme patlatana yazıldı")
	br.blast(br._items["PowerBox_07"]["center"] + Vector3(1.5, 0, 0), 4.0, c)
	await _wait(0.6)
	_check(br._outages.has("PowerBox_07"), "bomba kutuyu tetikledi")
	br._outages["PowerBox_07"] = 24.5   # 25 sn beklemeden sonuna sar
	_check(await _until(func() -> bool: return not br._outages.has("PowerBox_07"), 3), "kutu onarıldı")
	_check(int(br._items["PowerBox_07"]["hp"]) == 1, "kutu tekrar vurulabilir")
	br.blast(br._items["Crate_09"]["center"] + Vector3(1.5, 0.3, 0), 4.0, c)
	_check(await _until(func() -> bool: return "Crate_09" in GM.broken_props, 2), "bomba kasayı kırdı")
	await _wait(0.8)   # sonra süreç kapanır → migration


func _client() -> void:
	await _wait(1.0)
	NM.join_server("127.0.0.1", role)
	_check(await _until(func() -> bool: return NM.players.size() >= 2 and NM.players.has(NM.get_local_id()), 20), "katıldı", true)
	_long_timeout()
	NM.request_change_team(1 if role == "c1" else 2)
	await _wait(0.5)
	NM.set_ready(true)
	await _until(func() -> bool: return int(GM.state) == 2, 25)
	await _wait(0.5)
	NM.request_select_character("Tank")
	_check(await _until(func() -> bool: return bool(GM.match_live), 60), "maç başladı", true)
	var br := _br()
	await _wait(1.0)
	if role == "c1":
		for i in 3:
			_check("Barrel_01" not in GM.broken_props, "%d. mermiden önce sağlam" % (i + 1))
			br.report_hit(self, br._items["Barrel_01"]["body"], NM.get_local_id(), false)
			await _wait(0.25)
	_check(await _until(func() -> bool: return "Barrel_04" in GM.broken_props, 15), "zincir bana ulaştı", true)
	_check(await _until(func() -> bool: return br._outages.has("PowerBox_07"), 10), "kesinti bana ulaştı")
	var c: Vector3 = br._items["PowerBox_07"]["center"]
	await _wait(1.0)
	_check(br.power_at(c) == 0.0 and br.power_at(c + Vector3(30, 0, 0)) == 1.0, "yakın karanlık, uzak aydınlık")
	_check(await _until(func() -> bool: return "Crate_09" in GM.broken_props, 10), "kasa bana ulaştı")
	var before: Array = GM.broken_props.duplicate()
	var old := br.get_instance_id()
	_check(await _until(func() -> bool: return _br() != null and _br().get_instance_id() != old and bool(current_scene.is_map_ready), 40), "migration sonrası harita kuruldu", true)
	await _wait(1.0)
	var hidden := 0
	for id: String in before:
		hidden += 0 if _br()._items[id]["mesh"].visible else 1
	_check(before.size() == 4 and hidden == 4, "patlamış variller + kasa kırık kaldı (%d/%d)" % [hidden, before.size()])
	await _wait(8.0 if NM.is_host() else 0.5)   # yeni host, diğeri denetleyene kadar kapanmasın


## Nişangahı dünya noktasına koyar ve gerçek ateş girdisiyle basılı tutar
func _fire_at(p: Vector3, until: Callable, sec: float) -> bool:
	var cam := get_root().get_viewport().get_camera_3d()
	var end := Time.get_ticks_msec() + int(sec * 1000.0)
	while Time.get_ticks_msec() < end and not until.call():
		await physics_frame   # Player'ın fizik adımından hemen önce (pencere odakta değilse Crosshair imleci kapatır)
		SETTINGS.cursor_active = true
		SETTINGS.cursor_pos = cam.unproject_position(p)
		if sec * 1000.0 - (end - Time.get_ticks_msec()) > 300.0:
			Input.action_press("shoot")
	Input.action_release("shoot")
	return until.call()


## Oyuncunun sığdığı ve kutuyu göğüs hizasından vurabildiği zemin noktaları
func _firing_spots(it: Dictionary) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var mi: Node3D = it["mesh"]
	var space := mi.get_world_3d().direct_space_state
	var cap := CapsuleShape3D.new()
	cap.radius = 0.45
	cap.height = 1.7
	var room := PhysicsShapeQueryParameters3D.new()
	room.shape = cap
	room.collision_mask = 1
	for dist: float in [4.0, 3.0, 2.2, 1.5, 5.5, 7.0]:
		for a in range(0, 360, 15):
			var from := mi.global_position + mi.global_basis.z.rotated(Vector3.UP, deg_to_rad(a)) * dist + Vector3(0, 1.4, 0)
			room.transform.origin = Vector3(from.x, mi.global_position.y + 1.0, from.z)
			if not space.intersect_shape(room, 1).is_empty():
				continue
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, _br().aim_point_of(it["body"], from.y), 1))
			if not hit.is_empty() and hit["collider"] == it["body"]:
				out.append(Vector3(from.x, mi.global_position.y + 0.05, from.z))
	return out


## Botun çizgisinde olmayan, varilden 3 m+ uzak atış noktası
func _apart(spots: Array[Vector3], center: Vector3, bot: Vector3) -> Vector3:
	for s in spots:
		if s.distance_to(center) > 2.8 and (s - center).angle_to(bot - center) > 0.8:
			return s
	return spots[-1]


func _aim_crate() -> void:
	var it: Dictionary = _br()._items["Crate_09"]
	var pl: CharacterBody3D = GM.active_players[1]
	var c: Vector3 = it["center"]
	pl.global_position = _apart(_firing_spots(it), c, c)
	await _wait(1.0)
	await _shot("6_kasa")
	_check(await _fire_at(c, func() -> bool: return "Crate_09" in GM.broken_props, 5.0), "nişanla kasa kırıldı", true)
	await _wait(0.12)
	await _shot("6b_kirilma")
	await _wait(1.5)
	await _shot("6c_tahtalar")
	var q := PhysicsRayQueryParameters3D.create(c + Vector3.UP * 2.0, c, 1)
	_check(not it["mesh"].visible and pl.get_world_3d().direct_space_state.intersect_ray(q).is_empty(), "kasa ve çarpışması kalktı")


func _aim() -> void:
	await _wait(1.0)
	_create()
	NM.add_bot(1)
	await _start_match()
	var br := _br()
	var bp := _bot()
	var pl: CharacterBody3D = GM.active_players[1]
	var bid := "Barrel_10"
	if map_id != "warehouse_v3":
		for id in _ids(true):
			if not _firing_spots(br._items[id]).is_empty():
				bid = id
				break
	var barrel: Node3D = br._items[bid]["mesh"]
	var spots := _firing_spots(br._items[bid])
	spots.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.distance_to(barrel.global_position) < b.distance_to(barrel.global_position))
	bp.global_position = barrel.global_position + Vector3(0, 0.05, 1.6) if map_id == "warehouse_v3" else spots[0]
	var hp0: float = bp.health
	pl.global_position = barrel.global_position + Vector3(-5.0, 0.05, 1.0) if map_id == "warehouse_v3" else _apart(spots, barrel.global_position, spots[0])
	await _wait(1.0)
	await _shot("1_varil")
	var a0: int = pl.current_weapon.current_ammo
	_check(await _fire_at(barrel.global_position + Vector3(0, 0.5, 0), func() -> bool: return bid in GM.broken_props, 5.0), "nişanla varil patladı", true)
	print("harcanan mermi %d" % (a0 - int(pl.current_weapon.current_ammo)))
	_check(bp.health < hp0 and bp.health > 0.0, "yanındaki bot hasar aldı %.0f → %.0f" % [hp0, bp.health])
	await _wait(0.1)
	await _shot("2_patlama")
	await _wait(1.6)
	await _shot("2b_parcalar")
	_check(not barrel.visible, "varil gizlendi")
	for id: String in br._items:
		if not br._items[id]["barrel"]:   # kutu + kasa
			var n := _firing_spots(br._items[id]).size()
			_check(n > 0, "%s vurulabilir (%d nokta)" % [id, n])
	if bool(NM.get_map_info().get("crates", false)):
		await _aim_crate()
	if _ids(false).is_empty():
		return
	var box := _ids(false)[0]
	pl.global_position = _firing_spots(br._items[box])[0]
	await _wait(1.2)
	await _shot("3_kutu")
	_check(await _fire_at(br._items[box]["center"], func() -> bool: return br._outages.has(box), 5.0), "nişanla kutu vuruldu", true)
	await _wait(0.05)
	await _shot("4_kivilcim")
	await _wait(1.5)
	await _shot("5_karanlik")
	var c: Vector3 = br._items[box]["center"]
	var near := 0
	var lit := 0
	for l: Dictionary in current_scene.get_node("WallLamps")._lamps:
		var lp: Vector3 = l["light"].global_position
		if Vector2(lp.x - c.x, lp.z - c.z).length() <= 18.0:
			near += 1
			lit += 1 if l["light"].light_energy > 0.01 and l["light"].visible else 0
	_check(near > 0 and lit == 0, "yakındaki %d lambadan yanan %d" % [near, lit])
