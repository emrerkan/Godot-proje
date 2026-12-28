## Breakables.gd — vurulabilir harita objeleri: patlayan varil + ışıkları kesen elektrik kutusu + kırılan ahşap kasa.
## class_name YOK — ImportedMap preload eder, MAPS "breakables": true olan haritada "Breakables" adıyla çocuğu yapar
## (ad SABİT: RPC yolu her peer'da aynı olmalı). Obje kimliği = modeldeki mesh adı (her peer'da aynı).
##
## Akış: Bullet (sadece atanın client'ı / bot için host) → report_hit → host _host_hit → can biter →
##   varil: _burst_rpc (herkeste gizlenir + patlama görseli), hasar + zincir SADECE host'ta. Maç boyunca geri gelmez.
##   kutu:  _outage_rpc (herkeste yakındaki duvar lambaları BLACKOUT_TIME söner), sonra kendini onarır, tekrar vurulabilir.
##   kasa:  _smash_rpc (herkeste tahtalara ayrılır, siper olmaktan çıkar; hasar yok). MAPS "crates": true olan haritada. Geri gelmez.
## Bomba da tetikler: PowerupManager._detonate_later → blast().
## Hasar kuralı bombayla aynı: varili patlatan ve takımı hasar almaz, duvar korur, öldürme patlatana yazılır.
## Kırık variller GameManager.broken_props'ta durur (host migration'da taşınır).
extends Node3D

const EXPLOSION_FX := preload("res://scenes/fx/ExplosionFx.gd")
const DEBRIS := preload("res://scenes/fx/DebrisBurst.gd")
const CRATE_FX := preload("res://scenes/fx/CrateFx.gd")
const IMPACT_FX := preload("res://scenes/fx/ImpactFx.gd")
const ENV_FX := preload("res://scenes/fx/MapEnvFx.gd")
const SFX := preload("res://scenes/audio/Sfx.gd")

const BARREL_HP := 3               # tüfek mermisi 1, ağır mermi (Medic) 2, Sniper/özel silah 3 puan götürür
const BOX_HP := 1
const CRATE_HP := 3
const HEAVY_DAMAGE := 40.0
const SNIPER_DAMAGE := 100.0
const BARREL_DAMAGE := 60.0        # merkezde (bomba 75)
const BARREL_EDGE := 0.35          # yarıçap kenarındaki oran
const BARREL_RADIUS := 3.5         # (bomba 4)
const CHAIN_DELAY := 0.18          # yanındaki varil bu kadar sonra patlar
const BLACKOUT_TIME := 25.0
const BLACKOUT_RADIUS := 18.0
const FLICKER_IN := 0.7            # sönerken / geri gelirken kırpışma (sn)
const FLICKER_OUT := 1.2

## Obje türü mesh adından anlaşılır (haritalarda ön ek değişiyor: Barrel_Cryo_, Hangar_BarrelA_, Equipment_PowerBox_…)
const BARREL_KEYWORDS: Array[String] = ["Barrel", "Camp_Jerrycan"]   # Çöl v3'ün "Jerrycan"ı da aynı varil modeli
const BOX_KEYWORDS: Array[String] = ["PowerBox"]
const CRATE_MATERIAL := "wooden_military_crate"   # adında Crate geçen ama ahşap olmayanlar var (hasta yatağı, palet) → malzemeye bakılır

const META := &"breakable"
const DAMAGE_EXPLOSION := 1        # = Player.DAMAGE_EXPLOSION (Player'ı preload etmek döngü yaratırdı)

var _items: Dictionary = {}        # ad → {mesh, body, barrel, crate, hp, radius, center}
var _outages: Dictionary = {}      # kutu adı → geçen süre (sn)
var _sparks: Dictionary = {}       # kutu adı → {fx, light, next, flash}
var _visual := false


## Çarpışmalar kurulduktan sonra, her peer'da (headless dahil)
func setup(model: Node3D, wall_lamps: Node) -> void:
	_visual = DisplayServer.get_name() != "headless"
	var crates := bool(NetworkManager.get_map_info().get("crates", false))
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var n := String(mi.name)
		var barrel := _matches(n, BARREL_KEYWORDS)
		var crate := crates and mi.mesh != null and _is_crate(mi)
		if mi.mesh == null or not (barrel or crate or _matches(n, BOX_KEYWORDS)):
			continue
		var body: StaticBody3D = null
		for c in mi.get_children():
			if c is StaticBody3D:
				body = c
		if body == null:
			continue
		body.set_meta(META, n)
		_items[n] = {"mesh": mi, "body": body, "barrel": barrel, "crate": crate,
				"hp": BARREL_HP if barrel else (CRATE_HP if crate else BOX_HP), "radius": BLACKOUT_RADIUS,
				"center": (mi.global_transform * mi.get_aabb()).get_center()}
		if _visual and barrel:
			DEBRIS.shatter(mi.mesh)   # parçalar yükleme perdesinde hazırlanır (variller aynı mesh'i paylaşıyorsa bir kez)
		elif _visual and crate:
			CRATE_FX.prepare()
		elif _visual:
			_build_sparks(n)
	if wall_lamps:
		_fit_radii(wall_lamps)
		wall_lamps.set("box_power", power_at)
	_apply_broken(GameManager.broken_props)
	# Migration'da yeniden bağlanan client: harita yüklenirken patlayan varilleri kaçırmış olabilir
	if GameManager.match_live and not NetworkManager.is_host() and multiplayer.has_multiplayer_peer():
		_request_state.rpc_id(1)


## Lambaları seyrek yerdeki kutu (Liman güney rıhtımı) boşa vurulmasın: yarıçapı en yakın lambayı da kapsar
func _fit_radii(wall_lamps: Node) -> void:
	for it: Dictionary in _items.values():
		var closest := INF
		for l in wall_lamps.get_children():
			if l is Marker3D:
				closest = minf(closest, _flat_dist((l as Marker3D).global_position, it["center"]))
		if closest < INF:
			it["radius"] = maxf(BLACKOUT_RADIUS, closest + 3.0)


static func _flat_dist(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


static func _is_crate(mi: MeshInstance3D) -> bool:
	var mat := mi.mesh.surface_get_material(0) if mi.mesh.get_surface_count() > 0 else null
	return mat != null and mat.resource_name == CRATE_MATERIAL


static func _matches(n: String, keywords: Array[String]) -> bool:
	for k in keywords:
		if n.contains(k):
			return true
	return false


func has_item(id: String) -> bool:
	return _items.has(id)


## Player nişanı: nişangah bu gövdenin üstündeyse merminin gideceği nokta (yoksa INF). Yükseklik namluya (muzzle_y) en yakın
## olan: uzun kutuya düz atış (önündeki alçak tezgâha takılmasın), bel hizasındaki varile üst kısmına doğru eğim.
static func aim_point_of(collider: Object, muzzle_y: float) -> Vector3:
	if collider is StaticBody3D and collider.has_meta(META):
		var mi := (collider as Node).get_parent() as MeshInstance3D
		if mi != null and mi.mesh != null:
			var box := mi.global_transform * mi.get_aabb()
			var c := box.get_center()
			return Vector3(c.x, clampf(muzzle_y, box.position.y + 0.2, box.end.y - 0.25), c.z)
	return Vector3.INF


# ───────────────────────── Vuruş ─────────────────────────

## Bullet çağırır; yalnız atanın client'ı (bot mermisinde host) çağırmalı
static func report_hit(tree: SceneTree, collider: Object, shooter: int, special: bool) -> void:
	if collider == null or not collider.has_meta(META) or tree.current_scene == null:
		return
	var mgr := tree.current_scene.get_node_or_null("Breakables")
	if mgr == null:
		return
	var id := String(collider.get_meta(META))
	if NetworkManager.is_host():
		mgr.call("_host_hit", id, shooter, special)
	else:
		(mgr as Node).rpc_id(1, &"_request_hit", id, special)


@rpc("any_peer", "reliable")
func _request_hit(id: String, special: bool) -> void:
	if NetworkManager.is_host():
		_host_hit(id, multiplayer.get_remote_sender_id(), special)


func _can_break() -> bool:
	return NetworkManager.is_host() and GameManager.match_live and GameManager.state == GameManager.State.IN_GAME


func _host_hit(id: String, shooter: int, special: bool) -> void:
	if not _can_break() or not _items.has(id):
		return
	var pl: Variant = GameManager.active_players.get(shooter)
	if pl == null or not is_instance_valid(pl) or pl.current_weapon == null:
		return
	var dmg: float = pl.current_weapon.damage   # client'ın bildirdiğine değil host'taki silaha bakılır
	var points := 1
	if special or dmg >= SNIPER_DAMAGE:
		points = 3
	elif dmg >= HEAVY_DAMAGE:
		points = 2
	_damage(id, points, shooter)


func _damage(id: String, points: int, attacker: int) -> void:
	var it: Dictionary = _items[id]
	if int(it["hp"]) <= 0:
		return
	it["hp"] = int(it["hp"]) - points
	if int(it["hp"]) > 0:
		return
	if it["barrel"]:
		_burst_rpc.rpc(id)
		blast(it["center"], BARREL_RADIUS, attacker, true)
	elif it["crate"]:
		_smash_rpc.rpc(id)
	else:
		_outage_rpc.rpc(id)


## Host: patlama (bomba ya da varil) çevredeki objeleri tetikler; from_barrel ise oyunculara da hasar verir
func blast(center: Vector3, radius: float, attacker: int, from_barrel := false) -> void:
	if not _can_break():
		return
	var skip: Array[RID] = []
	for it: Dictionary in _items.values():
		skip.append((it["body"] as StaticBody3D).get_rid())
	for pl: Variant in GameManager.active_players.values():
		if pl != null and is_instance_valid(pl):
			skip.append((pl as CollisionObject3D).get_rid())
	if from_barrel:
		for pid: int in GameManager.active_players.keys():
			var pl: Variant = GameManager.active_players.get(pid)
			if pl == null or not is_instance_valid(pl) or pl.is_dead:
				continue
			if pid == attacker or GameManager.are_allies(attacker, pid):
				continue
			var target := (pl as Node3D).global_position + Vector3(0, 0.9, 0)
			var d := center.distance_to(target)
			if d <= radius and _clear(center, target, skip):
				pl.take_damage(BARREL_DAMAGE * lerpf(1.0, BARREL_EDGE, d / radius), attacker, DAMAGE_EXPLOSION, center)
	for id: String in _items:
		var it: Dictionary = _items[id]
		if int(it["hp"]) <= 0 or center.distance_to(it["center"]) > radius or not _clear(center, it["center"], skip):
			continue
		# Tween düğüme bağlı: harita değişirse kendiliğinden iptal olur
		create_tween().tween_callback(_chain.bind(id, attacker)).set_delay(CHAIN_DELAY)


func _chain(id: String, attacker: int) -> void:
	if _can_break():
		_damage(id, BARREL_HP, attacker)


func _clear(from: Vector3, to: Vector3, skip: Array[RID]) -> bool:
	var q := PhysicsRayQueryParameters3D.create(from, to, 1)
	q.exclude = skip
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


# ───────────────────────── Varil (her peer) ─────────────────────────

@rpc("authority", "call_local", "reliable")
func _burst_rpc(id: String) -> void:
	if not _items.has(id):
		return
	var center: Vector3 = _items[id]["center"]
	_remove(id)
	if not _visual:
		return
	var ground := Vector3(center.x, (_items[id]["mesh"] as Node3D).global_position.y, center.z)
	EXPLOSION_FX.spawn(get_tree(), ground, BARREL_RADIUS, _items[id]["mesh"])   # varil kendi sacına parçalanır
	var me: Variant = GameManager.active_players.get(NetworkManager.get_local_id())
	var near: bool = me != null and is_instance_valid(me) and (me as Node3D).global_position.distance_to(center) <= 10.0
	SFX.play_at(get_tree(), "explosion_near" if near else "explosion_far", center, -3.0, 20.0, 95.0)
	var pm := get_parent().get_node_or_null("PowerupManager")
	if pm and pm.has_method("blast_shake"):
		pm.blast_shake(center, BARREL_RADIUS)


## Kasa: gizlenmeden önce mesh/gövde CrateFx'e verilir (boyut, yön, doku)
@rpc("authority", "call_local", "reliable")
func _smash_rpc(id: String) -> void:
	if not _items.has(id):
		return
	var it: Dictionary = _items[id]
	_remove(id)
	if _visual:
		CRATE_FX.spawn(get_tree(), it["mesh"], it["body"])
		SFX.play_at(get_tree(), "crate_break", it["center"], 0.0, 10.0, 45.0)


## Varil / kasa: maç boyunca yok
func _remove(id: String) -> void:
	var it: Dictionary = _items[id]
	it["hp"] = 0
	(it["mesh"] as MeshInstance3D).visible = false
	for c in (it["body"] as StaticBody3D).get_children():
		if c is CollisionShape3D:
			(c as CollisionShape3D).set_deferred("disabled", true)
	if id not in GameManager.broken_props:
		GameManager.broken_props.append(id)


func _apply_broken(ids: Array) -> void:
	for id: Variant in ids.duplicate():
		if id is String and _items.has(id) and (_items[id]["barrel"] or _items[id]["crate"]):
			_remove(id)


@rpc("any_peer", "reliable")
func _request_state() -> void:
	if NetworkManager.is_host():
		_state_rpc.rpc_id(multiplayer.get_remote_sender_id(), GameManager.broken_props)


@rpc("authority", "reliable")
func _state_rpc(ids: Array) -> void:
	_apply_broken(ids)


# ───────────────────────── Elektrik kutusu (her peer) ─────────────────────────

@rpc("authority", "call_local", "reliable")
func _outage_rpc(id: String) -> void:
	if not _items.has(id):
		return
	_items[id]["hp"] = 0
	_outages[id] = 0.0
	if not _visual:
		return
	var center: Vector3 = _items[id]["center"]
	SFX.play_at(get_tree(), "power_cut", center, -2.0, 14.0, 60.0)
	IMPACT_FX.spawn(get_tree(), _front(id), (_items[id]["mesh"] as Node3D).global_basis.z, null, true)
	if _sparks.has(id):
		_sparks[id]["next"] = 0.0


func _process(delta: float) -> void:
	for id: String in _outages.keys():
		_outages[id] = float(_outages[id]) + delta
		if float(_outages[id]) >= BLACKOUT_TIME:
			_outages.erase(id)
			_items[id]["hp"] = BOX_HP
			if _sparks.has(id):
				(_sparks[id]["light"] as OmniLight3D).light_energy = 0.0
		elif _sparks.has(id):
			_update_sparks(_sparks[id], delta)


## WallLamps.box_power: lambanın gücü 0..1 (yakınında sönük kutu yoksa 1)
func power_at(p: Vector3) -> float:
	var power := 1.0
	for id: String in _outages:
		var c: Vector3 = _items[id]["center"]
		if _flat_dist(p, c) > float(_items[id]["radius"]):
			continue
		var e: float = _outages[id]
		if e < FLICKER_IN or e > BLACKOUT_TIME - FLICKER_OUT:
			power = minf(power, 1.0 if fmod(e * 9.0, 1.0) > 0.5 else 0.08)
		else:
			power = 0.0
	return power


## Kutunun ön yüzünde (modelin +Z'si), göğüs hizası
func _front(id: String) -> Vector3:
	var mi: MeshInstance3D = _items[id]["mesh"]
	var box := mi.get_aabb()
	return mi.global_transform * Vector3(0.0, 1.25, box.end.z + 0.08)


func _build_sparks(id: String) -> void:
	var holder := Node3D.new()
	add_child(holder)
	holder.global_position = _front(id)
	var fx: GPUParticles3D = ENV_FX._spawn_mote(holder, "BoxSparks", Vector3.ZERO, ENV_FX._pm_elec_sparks, 22, 0.8, 0.16, 6.0, 0.2, ENV_FX.SPARK_AABB)
	fx.preprocess = 0.0
	fx.one_shot = true
	fx.explosiveness = 0.75
	fx.emitting = false
	var light := OmniLight3D.new()
	light.light_color = Color(0.7, 0.85, 1.0)
	light.light_energy = 0.0
	light.omni_range = 5.0
	light.shadow_enabled = false
	holder.add_child(light)
	_sparks[id] = {"fx": fx, "light": light, "next": 0.0, "flash": 0.0}


## Sönük kaldığı sürece ara ara kıvılcım + kısa mavi-beyaz çakma
func _update_sparks(s: Dictionary, delta: float) -> void:
	s["next"] = float(s["next"]) - delta
	s["flash"] = maxf(float(s["flash"]) - delta, 0.0)
	if float(s["next"]) <= 0.0:
		s["next"] = randf_range(2.0, 4.5)
		s["flash"] = 0.3
		(s["fx"] as GPUParticles3D).restart()
	(s["light"] as OmniLight3D).light_energy = randf_range(0.5, 2.6) if float(s["flash"]) > 0.0 else 0.0
