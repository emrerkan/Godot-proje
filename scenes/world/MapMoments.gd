## MapMoments.gd — haritaya özel canlı ayrıntılar (dönen tepe lambası, sallanan ampul...) ve ara ara gelen "olaylar".
## class_name YOK — ImportedMap preload eder, "MapMoments" adıyla çocuğu yapar (ad SABİT: RPC yolu her peer'da aynı olmalı).
##   build_solids(model)      → tarama ÖNCESİ, headless dahil HER peer: çarpışmalı ekler (Kuantum iç halka duvarları)
##   build(model, wall_lamps) → tarama SONRASI, headless'ta no-op: ışık, parçacık, küçük dekor
## Ayrıntılar YEREL görseldir (saatten hesaplanır). Olay ZAMANINI host belirler (_event_rpc) — karartma herkeste aynı anda.
## Performans: hiçbir ışık gölge atmaz; kameradan ACTIVE_DIST uzağı gizlenir + güncellenmez; güncelleme 30 Hz.
## Duman sızıntısı: additive malzemeler fog_disabled olmalı, huzme sis bombasının arkasında söner (bkz. WallLamps).
extends Node3D

const ENV_FX := preload("res://scenes/fx/MapEnvFx.gd")
const SMOKE_CLOUD := preload("res://scenes/world/SmokeCloud.gd")
const SFX := preload("res://scenes/audio/Sfx.gd")
const SHAFT_SHADER := preload("res://scenes/world/LightShaft.gdshader")
const PUDDLE_SHADER := preload("res://scenes/world/spatial_map_puddle.gdshader")

const UPDATE_INTERVAL := 1.0 / 30.0
const ACTIVE_DIST := 62.0
const EVENT_FIRST := Vector2(35.0, 55.0)     # maç başından ilk olaya (sn)
const EVENT_GAP := Vector2(90.0, 120.0)
## Olay süreleri (sn). Burada olmayan haritada olay yok.
const EVENT_TIME := {
	"maze_v3": 4.4, "quantum_v3": 5.5, "desert_v3": 5.0, "forest_v3_1": 5.0,
	"hospital_v3": 4.0, "subway_v3": 4.5, "warehouse_v3": 4.0, "port_v3": 9.0,
}

const RED := Color(1.0, 0.13, 0.07)
const AMBER := Color(1.0, 0.55, 0.12)
const WARM := Color(1.0, 0.72, 0.42)
const COLD := Color(0.8, 0.92, 1.0)

var map_id := ""
var _items: Array[Dictionary] = []     # {node, pos, fn: Callable(t, dt)}
var _event_fn := Callable()            # Callable(e: float) — e = olayın saniyesi
var _event_end := Callable()
var _event_t := -1.0
var _next_event := -1.0
var _acc := 0.0
var _visual := false
var events_seen := 0                   # test: olay bu oyuncuya kaç kez ulaştı


# ───────────────────────── Kurulum ─────────────────────────

func build_solids(model: Node3D) -> void:
	if map_id != "quantum_v3":
		return
	# İç halka: her girişin iki yanına birer kısa duvar (kart kaideleri ±9.5, kapılar ±12.5 köşegende — ikisine de uzak)
	var src := model.find_child("Wall_OctagonRing_01", true, false) as MeshInstance3D
	var mat := src.get_active_material(0) if src and src.mesh else null
	if mat is BaseMaterial3D:
		var m := mat.duplicate() as BaseMaterial3D
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
		m.uv1_scale = Vector3.ONE * 0.4
		mat = m
	for side in 4:
		for s: float in [-1.0, 1.0]:
			var b := Basis(Vector3.UP, side * PI * 0.5)
			var mesh := BoxMesh.new()
			mesh.size = Vector3(3.0, 3.0, 0.6)
			var mi := MeshInstance3D.new()
			mi.name = "Wall_InnerRing_%d_%d" % [side, int(s)]
			mi.mesh = mesh
			mi.material_override = mat
			mi.transform = Transform3D(b, b * Vector3(5.6 * s, 1.5, 13.4))
			add_child(mi)
			var shape := BoxShape3D.new()
			shape.size = mesh.size
			var cs := CollisionShape3D.new()
			cs.shape = shape
			var body := StaticBody3D.new()
			body.add_child(cs)
			mi.add_child(body)     # ebeveyni mesh → ImportedMap görüş engeli saydamlaştırması da çalışır


func build(model: Node3D, wall_lamps: Node) -> void:
	if DisplayServer.get_name() == "headless":
		return
	_visual = true
	match map_id:
		"maze_v3": _build_maze(wall_lamps)
		"embassy_v3": _build_embassy()
		"quantum_v3": _build_quantum(wall_lamps)
		"desert_v3": _build_desert_wreck()
		"desert_v3_1": _build_desert_outpost(model)
		"forest_v3": _build_forest_radar(model)
		"forest_v3_1": _build_sawmill()
		"hospital_v3": _build_hospital(wall_lamps)
		"subway_v3": _build_subway()
		"warehouse_v3": _build_warehouse()
		"port_v3": _build_port()


# ───────────────────────── Döngü + olay zamanı ─────────────────────────

func _process(delta: float) -> void:
	_acc += delta
	if _acc < UPDATE_INTERVAL:
		return
	var dt := _acc
	_acc = 0.0
	_host_schedule(dt)
	if not _visual:
		return
	var t := Time.get_ticks_msec() / 1000.0
	var cam := get_viewport().get_camera_3d()
	var max_d2 := ACTIVE_DIST * ACTIVE_DIST
	for it: Dictionary in _items:
		var n: Node3D = it["node"]
		if cam != null:
			var near := cam.global_position.distance_squared_to(it["pos"]) < max_d2
			if it["own"] and n.visible != near:   # harita modelinin kendi düğümleri gizlenmez
				n.visible = near
			if not near:
				continue
		(it["fn"] as Callable).call(t, dt)
	if _event_t >= 0.0:
		_event_t += dt
		if _event_t >= float(EVENT_TIME[map_id]):
			_event_t = -1.0
			if _event_end.is_valid():
				_event_end.call()
		elif _event_fn.is_valid():
			_event_fn.call(_event_t)


func _host_schedule(dt: float) -> void:
	if not EVENT_TIME.has(map_id) or not GameManager.match_live or not NetworkManager.is_host():
		_next_event = -1.0
		return
	if _next_event < 0.0:
		_next_event = randf_range(EVENT_FIRST.x, EVENT_FIRST.y)
	_next_event -= dt
	if _next_event > 0.0:
		return
	_next_event = randf_range(EVENT_GAP.x, EVENT_GAP.y)
	if multiplayer.has_multiplayer_peer() and multiplayer.get_peers().size() > 0:
		_event_rpc.rpc()
	else:
		_event_rpc()


@rpc("authority", "call_local", "reliable")
func _event_rpc() -> void:
	events_seen += 1
	if not _visual or not EVENT_TIME.has(map_id):
		return
	_event_t = 0.0
	if map_id == "port_v3":
		SFX.play_ui(get_tree(), "foghorn", -13.0, 1.0, SFX.BUS_SFX)


# ───────────────────────── Haritalar ─────────────────────────

func _build_maze(wall_lamps: Node) -> void:
	# Komuta konsolu: ağır nabızlı soluk kırmızı acil lamba
	var g := _group(Vector3(0, 3.0, 0))
	var bulb := _bulb(g, Vector3.ZERO, RED, 0.16)
	var light := _omni(g, Vector3(0, 0.3, 0), RED, 0.0, 9.0)
	_add(g, func(t: float, _dt: float) -> void:
		var k := pow(0.5 + 0.5 * sin(t * TAU / 2.8), 2.5)
		light.light_energy = 0.4 + 4.0 * k
		bulb.emission_energy_multiplier = 0.4 + 4.0 * k)
	# Sarnıç: damlayan su + ıslak yansıma
	for p: Vector4 in [Vector4(-33.5, 24.2, 2.6, 0.1), Vector4(-26.0, 23.0, 2.0, 0.5), Vector4(-34.0, 31.0, 2.3, 0.8), Vector4(-46.5, 24.5, 2.4, 0.3)]:
		_puddle(Vector3(p.x, 0, p.y), p.z, p.w)
	_omni(_group(Vector3(-33.5, 2.6, 23.0)), Vector3.ZERO, COLD, 0.8, 6.0)
	# Olay: jeneratör tekler → kuzeydoğu bölgesi 3 sn kararır
	_event_fn = func(e: float) -> void:
		var pw := 0.0
		if e < 0.7 or e > 3.7:
			pw = 1.0 if fmod(e * 9.0, 1.0) > 0.45 else 0.1
		_set_power(wall_lamps, pw, func(p: Vector3) -> bool: return p.x > 12.0 and p.z < -8.0)
	_event_end = func() -> void: _clear_power(wall_lamps)


func _build_embassy() -> void:
	# Dört avizeden biri yanıyor, arada titriyor
	var g := _group(Vector3(-6, 4.0, -5))
	var bulb := _bulb(g, Vector3.ZERO, WARM, 0.2)
	var light := _omni(g, Vector3(0, -0.6, 0), WARM, 1.7, 9.0)
	_add(g, func(t: float, _dt: float) -> void:
		var k := _flicker(t, 7.0, 0.8)
		light.light_energy = 1.7 * k
		bulb.emission_energy_multiplier = 0.3 + 3.5 * k)
	# Limuzinin tek farı: 6 m huzme
	var yaw := 2.0 * asin(0.13954)
	var fwd := Basis(Vector3.UP, yaw) * Vector3.RIGHT
	var side := Basis(Vector3.UP, yaw) * Vector3.BACK
	var lamp_pos := Vector3(-2.6, 0.75, 20.5) + fwd * 3.05 + side * 0.62
	var car := _group(lamp_pos)
	_bulb(car, Vector3.ZERO, WARM, 0.1)
	_spot(car, Vector3.ZERO, (fwd + Vector3.DOWN * 0.12).normalized(), WARM, 7.0, 9.0, 26.0)
	var beam := _shaft(car, Vector3.ZERO, (fwd + Vector3.DOWN * 0.1).normalized(), 5.0, 1.5, WARM, 0.12)
	_add(car, func(_t: float, _dt: float) -> void: _shaft_level(beam, 1.0))
	# Kütüphane: süzülen kâğıt + kül
	_omni(_group(Vector3(-28.5, 2.0, -16.0)), Vector3.ZERO, WARM, 1.1, 7.5)   # antlaşma masası lambası (kâğıtlar okunsun)
	_papers(Vector3(-26, 0, -15.5), Vector3(7.0, 2.6, 8.0), 16)
	ENV_FX._spawn_mote(self, "LibraryAsh", Vector3(-26, 1.3, -15.5), ENV_FX._pm_room_motes, 20, 6.0, 0.14, 0.2, 2.6, ENV_FX.MOTE_AABB)


func _build_quantum(wall_lamps: Node) -> void:
	# Reaktör: çok kısık camgöbeği çekirdek; olayda 4 sn güçlenir, sonra söner (yakın lambalar da), kendini toplar
	var cyan := Color(0.25, 0.9, 1.0)
	var g := _group(Vector3(0, 2.4, 0))
	var bulb := _bulb(g, Vector3.ZERO, cyan, 0.42)
	var light := _omni(g, Vector3(0, 2.2, 0), cyan, 2.0, 11.0)
	_add(g, func(t: float, _dt: float) -> void:
		var k := 0.5 + 0.08 * sin(t * 1.7)
		if _event_t >= 0.0:
			var e := _event_t
			if e < 4.0:
				k = 0.5 + 3.6 * pow(e / 4.0, 1.6) * (0.92 + 0.08 * sin(e * (14.0 + e * 6.0)))
			else:
				k = 0.5 * smoothstep(4.9, 5.5, e)
		light.light_energy = k * 4.0
		light.omni_range = 11.0 + 2.0 * k
		bulb.emission_energy_multiplier = 0.6 + 2.2 * k)
	_event_fn = func(e: float) -> void:
		_set_power(wall_lamps, 0.0 if e > 4.0 and e < 5.1 else 1.0, func(p: Vector3) -> bool: return Vector2(p.x, p.z).length() < 24.0)
	_event_end = func() -> void: _clear_power(wall_lamps)


func _build_desert_wreck() -> void:
	# Kopuk gövdede aralıklı kablo kıvılcımı: 3-6 sn'de bir kısa patlama + ışık çakması
	_spark_burst(Vector3(18.6, 2.5, -2.4))
	# Kuyrukta yavaş yanan kırmızı seyir lambası
	_beacon(Vector3(32.65, 5.87, 0.23), RED, 3.2, 3.0, 12.0)
	# Olay: 5 sn alçak kum savrulması — bakılan yerin çevresinde (herkes kendi ekranında, aynı anda)
	var gust: Array[GPUParticles3D] = []
	for i in 5:
		var p: GPUParticles3D = _glow_plume("SandGust_%d" % i, Vector3.ZERO, ENV_FX._pm_desert_sand, 11, 2.6, 6.0, 3.0 + i * 5.3)
		p.top_level = true
		p.local_coords = false
		p.preprocess = 0.0
		p.speed_scale = 1.9
		p.emitting = false
		gust.append(p)
	_event_fn = func(e: float) -> void:
		if e < 0.1:
			var c := _view_center()
			for i in gust.size():
				gust[i].global_position = c + Vector3(-13.0 + 5.5 * i, 0.55, [-7.0, 3.0, -2.0, 7.0, 0.0][i])
				gust[i].emitting = true
		elif e > 3.6:
			for p in gust:
				p.emitting = false
	_event_end = func() -> void:
		for p in gust:
			p.emitting = false


func _build_desert_outpost(model: Node3D) -> void:
	# Telsiz kulesine kırmızı ikaz lambası
	_beacon(Vector3(-15.2, 10.7, -6.2), RED, 2.4, 3.0, 15.0)
	# Meydan kenarında devrik projektör: yere yalayan huzme
	var pos := Vector3(-8.6, 0.0, 6.6)
	var dir := Vector3(0.93, -0.05, -0.36).normalized()
	var g := _group(pos)
	_box(g, Vector3(0, 0.24, 0), Vector3(0.62, 0.46, 0.34), dir, Color(0.14, 0.14, 0.13))
	_box(g, Vector3(-0.75, 0.06, 0.35), Vector3(0.08, 0.08, 1.5), dir, Color(0.2, 0.19, 0.17))
	var lens := Vector3(0, 0.28, 0) + dir * 0.22
	_bulb(g, lens, COLD, 0.13)
	var spot := _spot(g, lens, dir, COLD, 3.4, 13.0, 26.0)
	var shaft := _shaft(g, lens, dir, 7.0, 2.0, COLD, 0.12)
	_add(g, func(t: float, _dt: float) -> void:
		var k := _flicker(t, 11.0, 0.5)
		spot.light_energy = 3.4 * k
		_shaft_level(shaft, k))
	# Pazarda sallanan tente + tek ampul
	var tarp := model.find_child("Tarp_Canopy_03", true, false) as Node3D
	if tarp:
		var base := tarp.global_transform
		var pivot := Vector3(-18.0, 3.2, 15.5)
		_add(tarp, func(t: float, _dt: float) -> void:
			var b := Basis(Vector3.RIGHT, deg_to_rad(2.6) * sin(t * 1.25)) * Basis(Vector3.BACK, deg_to_rad(2.0) * sin(t * 1.9 + 0.7))
			tarp.global_transform = Transform3D(b, pivot - b * pivot) * base, pivot)
	_swing_bulb(Vector3(-18.0, 3.0, 15.5), 0.9, WARM, 1.7, 7.0)


func _build_forest_radar(model: Node3D) -> void:
	# Yavaş dönen radar çanağı, altında kısık kırmızı
	var dish := model.find_child("RadarDish_Canopy", true, false) as Node3D
	if dish:
		var base := dish.global_transform
		_add(dish, func(t: float, _dt: float) -> void:
			dish.global_transform = Transform3D(Basis(Vector3.UP, fmod(t * 0.35, TAU)), Vector3.ZERO) * base, Vector3(0, 6, 0))
	# Beton ayağın önüne küçük konsol, üstünde ikaz lambası
	var bracket := _group(Vector3(0.0, 2.95, 1.2))
	_box(bracket, Vector3.ZERO, Vector3(0.36, 0.06, 0.46), Vector3.RIGHT, Color(0.12, 0.12, 0.12))
	_beacon(Vector3(0.0, 2.98, 1.25), RED, 4.0, 2.4, 9.0)
	# Batıda sönen kamp ateşi
	var fire := _group(Vector3(-36.0, 0.0, 0.2))
	for i in 3:
		_box(fire, Vector3(0, 0.09 + 0.05 * i, 0), Vector3(0.95, 0.13, 0.13), Vector3.RIGHT.rotated(Vector3.UP, i * 1.05), Color(0.06, 0.045, 0.035))
	for i in 7:
		_box(fire, Vector3(0.68, 0.08, 0).rotated(Vector3.UP, i * TAU / 7.0), Vector3(0.28, 0.18, 0.24), Vector3.RIGHT.rotated(Vector3.UP, i * 1.9), Color(0.2, 0.19, 0.18))
	var ember_col := Color(1.0, 0.36, 0.08)
	var coals := _bulb(fire, Vector3(0, 0.1, 0), ember_col, 0.2)
	var fl := _omni(fire, Vector3(0, 0.7, 0), ember_col, 0.9, 7.0)
	ENV_FX._spawn_mote(fire, "FireEmbers", Vector3(0, 0.25, 0), _ember_pm(), 8, 2.4, 0.13, 3.0, 0.4, ENV_FX.SPARK_AABB)
	_add(fire, func(t: float, _dt: float) -> void:
		var k := 0.7 + 0.18 * sin(t * 6.1) + 0.12 * sin(t * 13.7 + 1.0)
		fl.light_energy = 2.4 * k
		coals.emission_energy_multiplier = 2.2 * k)
	# Doğuda devrik telsiz direği, ucunda can çekişen lamba
	_fallen_mast(Vector3(41.5, 0.2, -15.2), Vector3(33.8, 0.35, -14.2))
	# Köprü başlarına zayıf fener
	for x: float in [-30.0, 30.0]:
		for z: float in [-24.0, 0.0, 24.0]:
			_lantern(Vector3(x - signf(x) * 3.0, 0.0, z + 2.5))


func _build_sawmill() -> void:
	# Kesimhanede sarkan ampul + talaş tozu
	_swing_bulb(Vector3(-20.0, 3.0, 3.0), 0.8, WARM, 2.6, 8.5)
	ENV_FX._spawn_mote(self, "Sawdust", Vector3(-20.5, 1.3, 2.5), ENV_FX._pm_room_motes, 24, 5.0, 0.13, 0.3, 2.8, ENV_FX.MOTE_AABB)
	# Dere boyunca alçak sis (noktalar köprü hizalarından; MapEnvFx'in çift dere sisi bu haritada kurulmaz)
	var creek: Array[Vector2] = [Vector2(-2.6, -40.0), Vector2(-2.4, -25.0), Vector2(-1.6, -14.0), Vector2(0.4, -2.0), Vector2(1.8, 6.0), Vector2(2.8, 17.0), Vector2(3.4, 26.0), Vector2(3.6, 40.0)]
	for i in creek.size():
		_glow_plume("CreekMist_%d" % i, Vector3(creek[i].x, 0.35, creek[i].y), _creek_mist_pm(), 14, 5.6, 4.6, i * 9.7)
	# Olay: tek kuleden 5 sn tarayan ışık
	var g := _group(Vector3(12.5, 4.4, -21.0))
	var bulb := _bulb(g, Vector3.ZERO, COLD, 0.2)
	var spot := _spot(g, Vector3.ZERO, Vector3(-0.6, -0.35, 0.8).normalized(), COLD, 0.0, 34.0, 13.0)
	g.visible = false
	_event_fn = func(e: float) -> void:
		g.visible = true
		var k := smoothstep(0.0, 0.4, e) * (1.0 - smoothstep(4.5, 5.0, e))
		var a := lerpf(-1.25, 1.0, smoothstep(0.2, 4.8, e))
		var d := Vector3(sin(a), -0.27, cos(a)).normalized()
		spot.basis = Basis.looking_at(d, Vector3.UP)
		spot.light_energy = 9.0 * k
		bulb.emission_energy_multiplier = 6.0 * k
	_event_end = func() -> void:
		g.visible = false


func _build_hospital(wall_lamps: Node) -> void:
	# Bir ambulansın dönen ışık çubuğu (kabinin üstündeki kırmızı plastik çubuğa oturur; araç 16° dönük)
	_light_bar(Vector3(-28.45, 2.38, -31.93), 16.04, RED, 1.05)
	# Ameliyat masasında titreyen beyaz lamba
	var g := _group(Vector3(29.6, 3.2, -20.55))
	var bulb := _bulb(g, Vector3.ZERO, COLD, 0.16)
	var spot := _spot(g, Vector3.ZERO, Vector3.DOWN, COLD, 4.0, 5.5, 40.0)
	var shaft := _shaft(g, Vector3.ZERO, Vector3.DOWN, 2.4, 1.3, COLD, 0.2)
	_add(g, func(t: float, _dt: float) -> void:
		var k := _flicker(t, 4.0, 1.4)
		spot.light_energy = 4.0 * k
		bulb.emission_energy_multiplier = 0.2 + 4.0 * k
		_shaft_level(shaft, k))
	# Morgda yere süzülen buhar
	for i in 2:
		_glow_plume("MorgueVapor_%d" % i, [Vector3(21.5, 0.3, 22.4), Vector3(29.5, 0.3, 17.8)][i], _ground_vapor_pm(), 14, 4.2, 3.4, 11.0 + i * 9.0)
	# Olay: kanatlar sırayla 1 sn kararır (KB → KD → GD → GB)
	_event_fn = func(e: float) -> void:
		var wing := clampi(int(e), 0, 3)
		var sx: float = [-1.0, 1.0, 1.0, -1.0][wing]
		var sz: float = [-1.0, -1.0, 1.0, 1.0][wing]
		_set_power(wall_lamps, 0.0, func(p: Vector3) -> bool: return p.x * sx > 6.0 and p.z * sz > 2.0)
	_event_end = func() -> void: _clear_power(wall_lamps)


func _build_subway() -> void:
	# Kıvılcımlar lambalardan üçüncü raya indi (raylar z = ±10)
	for p: Vector3 in [Vector3(-6.0, 0.9, -8.6), Vector3(7.0, 0.9, 8.6), Vector3(34.0, 0.9, -8.6)]:
		_spark_burst(p)
	# Pompa odasında ıslak zemin
	for p: Vector4 in [Vector4(27.8, 18.6, 2.4, 0.2), Vector4(26.0, 25.8, 1.9, 0.6), Vector4(35.2, 20.0, 2.1, 0.9)]:
		_puddle(Vector3(p.x, 0, p.y), p.z, p.w)
	_omni(_group(Vector3(27.0, 2.6, 17.6)), Vector3.ZERO, COLD, 0.8, 6.0)
	# Olay: yan tünelden geçen trenin ışığı istasyonu tarar, kemerlerden toz dökülür
	var g := _group(Vector3(0, 2.6, -27.5))
	var head := _spot(g, Vector3.ZERO, Vector3(0.75, -0.12, 0.65).normalized(), COLD, 0.0, 30.0, 30.0)
	var cabin := _omni(g, Vector3(-7, 0, 1.5), WARM, 0.0, 15.0)
	g.visible = false
	var dust: Array[GPUParticles3D] = []
	for i in 4:
		var p: GPUParticles3D = _glow_plume("CeilingDust_%d" % i, Vector3(-30.0 + 20.0 * i, 3.6, [-6.0, 5.0, -4.0, 6.0][i]), _falling_dust_pm(), 14, 1.9, 2.0, i * 6.1)
		p.preprocess = 0.0
		p.one_shot = true
		p.explosiveness = 0.55
		p.emitting = false
		dust.append(p)
	var st := {"n": 0}
	_event_fn = func(e: float) -> void:
		if e < 0.05:
			st["n"] = 0
		var x := lerpf(-62.0, 62.0, e / 4.5)
		g.position.x = x
		g.visible = true
		# Pencere aralıkları: ışık düz akmaz, vurur
		var beat := 0.55 + 0.45 * sin(e * 26.0)
		head.light_energy = 18.0
		cabin.light_energy = 6.0 * beat
		while int(st["n"]) < 4 and x > -30.0 + 20.0 * int(st["n"]):
			dust[st["n"]].restart()
			st["n"] += 1
	_event_end = func() -> void:
		g.visible = false
		st["n"] = 0


func _build_warehouse() -> void:
	# Bir forkliftin tavanında tel kafesli, dönen kehribar lamba
	_caged_beacon(Vector3(-6.4, 2.15, -6.3), AMBER, 0.8)
	# Soğuk depoda yere yayılan buhar
	for i in 3:
		_glow_plume("ColdVapor_%d" % i, [Vector3(-29.5, 0.3, -23.2), Vector3(-20.0, 0.3, -23.6), Vector3(-25.0, 0.3, -18.5)][i], _ground_vapor_pm(), 14, 4.6, 3.6, 5.0 + i * 8.0)
	# Olay: konveyör 4 sn çalışır, tarayıcı çizgisi geçer
	var g := _group(Vector3(0, 0, 0))
	g.visible = false
	var boxes: Array[MeshInstance3D] = []
	var lines: Array[MeshInstance3D] = []
	for i in 4:
		var d := Vector3.LEFT.rotated(Vector3.UP, i * PI * 0.5)
		for j in 2:
			var b := _box(g, Vector3.ZERO, Vector3(0.62, 0.42, 0.5), d, Color(0.42, 0.3, 0.18))
			b.set_meta("dir", d)
			b.set_meta("off", j * 0.5)
			boxes.append(b)
		var ln := _box(g, Vector3.ZERO, Vector3(0.05, 0.03, 1.35), d, RED)
		(ln.material_override as StandardMaterial3D).emission_enabled = true
		(ln.material_override as StandardMaterial3D).emission = RED
		(ln.material_override as StandardMaterial3D).emission_energy_multiplier = 5.0
		ln.set_meta("dir", d)
		lines.append(ln)
	var red := _omni(g, Vector3(0, 4.2, 0), RED, 0.0, 9.0)
	_event_fn = func(e: float) -> void:
		g.visible = true
		var fade := smoothstep(0.0, 0.3, e) * (1.0 - smoothstep(3.6, 4.0, e))
		for b in boxes:
			var k := fmod(e / 2.6 + float(b.get_meta("off")), 1.0)
			b.position = (b.get_meta("dir") as Vector3) * lerpf(5.2, 2.0, k) + Vector3.UP * 1.14
			b.visible = k > 0.04 and k < 0.97
		for ln in lines:
			ln.position = (ln.get_meta("dir") as Vector3) * lerpf(5.2, 2.1, 0.5 + 0.5 * sin(e * 4.2)) + Vector3.UP * 1.39
		red.light_energy = 3.5 * fade * (0.8 + 0.2 * sin(e * 4.2))
	_event_end = func() -> void:
		g.visible = false


func _build_port() -> void:
	# Vinçten rıhtıma tek sodyum huzmesi
	var sodium := Color(1.0, 0.6, 0.22)
	var top := Vector3(-15.0, 9.0, 2.5)
	var g := _group(top)
	_bulb(g, Vector3.ZERO, sodium, 0.26)
	_spot(g, Vector3.ZERO, Vector3.DOWN, sodium, 6.5, 13.0, 27.0)
	var shaft := _shaft(g, Vector3.ZERO, Vector3.DOWN, 8.2, 3.6, sodium, 0.13)
	_add(g, func(_t: float, _dt: float) -> void: _shaft_level(shaft, 1.0))
	# Olay: sis düdüğü (_event_rpc) + rıhtımdan içeri alçak deniz sisi
	var fog: Array[GPUParticles3D] = []
	for i in 6:
		var p: GPUParticles3D = _glow_plume("SeaFog_%d" % i, Vector3(-40.0 + 16.0 * i, 0.4, 6.5), _sea_fog_pm(), 9, 5.0, 6.5, i * 4.7)
		p.preprocess = 0.0
		p.emitting = false
		fog.append(p)
	_event_fn = func(e: float) -> void:
		var on := e < 5.5
		for p in fog:
			if p.emitting != on:
				p.emitting = on
	_event_end = func() -> void:
		for p in fog:
			p.emitting = false


# ───────────────────────── Parçalar ─────────────────────────

## Konumlu grup + her karede çalışacak fonksiyon (uzaktaysa ikisi de durur)
func _group(pos: Vector3) -> Node3D:
	var g := Node3D.new()
	g.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	g.position = pos
	add_child(g)
	return g


func _add(node: Node3D, fn: Callable, pos: Variant = null) -> void:
	if node.is_inside_tree():
		node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_items.append({"node": node, "pos": pos if pos is Vector3 else node.global_position, "fn": fn, "own": is_ancestor_of(node)})


func _omni(parent: Node3D, pos: Vector3, color: Color, energy: float, rng: float) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.position = pos
	l.light_color = color
	l.light_energy = energy
	l.omni_range = rng
	l.omni_attenuation = 1.4
	l.shadow_enabled = false
	parent.add_child(l)
	return l


func _spot(parent: Node3D, pos: Vector3, dir: Vector3, color: Color, energy: float, rng: float, angle: float) -> SpotLight3D:
	var l := SpotLight3D.new()
	l.position = pos
	l.basis = _look(dir)
	l.light_color = color
	l.light_energy = energy
	l.spot_range = rng
	l.spot_angle = angle
	l.spot_attenuation = 0.9
	l.shadow_enabled = false
	parent.add_child(l)
	return l


func _bulb(parent: Node3D, pos: Vector3, color: Color, radius: float) -> StandardMaterial3D:
	var m := SphereMesh.new()
	m.radius = radius
	m.height = radius * 2.0
	m.radial_segments = 12
	m.rings = 6
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color * 0.4
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 3.0
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mat


func _box(parent: Node3D, pos: Vector3, size: Vector3, x_dir: Vector3, color: Color) -> MeshInstance3D:
	var m := BoxMesh.new()
	m.size = size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.7
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.material_override = mat
	mi.transform = Transform3D(_look(x_dir) * Basis(Vector3.UP, PI * 0.5), pos)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


## LightShaft konisi: tepesi pos'ta, dir yönünde açılır
func _shaft(parent: Node3D, pos: Vector3, dir: Vector3, length: float, radius: float, color: Color, intensity: float) -> MeshInstance3D:
	var m := CylinderMesh.new()
	m.top_radius = 0.08
	m.bottom_radius = radius
	m.height = length
	m.cap_top = false
	m.cap_bottom = false
	var mat := ShaderMaterial.new()
	mat.shader = SHAFT_SHADER
	mat.set_shader_parameter(&"color", color)
	mat.set_shader_parameter(&"intensity", intensity)
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.material_override = mat
	mi.transform = Transform3D(_look(dir) * Basis(Vector3.RIGHT, PI * 0.5), pos + dir * length * 0.5)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.set_meta("i", intensity)
	mi.set_meta("clear", 1.0)
	parent.add_child(mi)
	return mi


## Huzme parlaklığı; sis bombasının içinde/arkasında söner (additive huzme sisteki silueti ele verirdi)
func _shaft_level(shaft: MeshInstance3D, level: float) -> void:
	var cam := get_viewport().get_camera_3d()
	var hidden := cam != null and SMOKE_CLOUD.hides_from_camera(shaft.global_position, cam.global_position)
	var clear := move_toward(float(shaft.get_meta("clear")), 0.0 if hidden else 1.0, 4.0 * UPDATE_INTERVAL)
	shaft.set_meta("clear", clear)
	(shaft.material_override as ShaderMaterial).set_shader_parameter(&"intensity", float(shaft.get_meta("i")) * level * clear)


## Yavaş yanıp sönen direk ikaz lambası (koyu taban + boğumlu saydam kapak). pos = oturduğu yüzey
func _beacon(pos: Vector3, color: Color, period: float, energy: float, rng: float) -> void:
	var g := _group(pos)
	_merged(g, [
		[_cylinder_mesh(0.14, 0.17, 0.08), Transform3D(Basis(), Vector3(0, 0.04, 0))],
		[_cylinder_mesh(0.05, 0.13, 0.04), Transform3D(Basis(), Vector3(0, 0.325, 0))],
	], _plain(Color(0.05, 0.05, 0.06), 0.55, 0.0))
	var core := _plain(color * 0.4, 0.6, 0.0)
	core.emission_enabled = true
	core.emission = color.lerp(Color.WHITE, 0.3)
	_merged(g, [[_cylinder_mesh(0.06, 0.06, 0.2), Transform3D(Basis(), Vector3(0, 0.18, 0))]], core)
	var ribs: Array = []
	for i in 4:
		ribs.append([_cylinder_mesh(0.12, 0.13, 0.05), Transform3D(Basis(), Vector3(0, 0.11 + i * 0.055, 0))])
	var cover := _glass(color)
	_merged(g, ribs, cover)
	var light := _omni(g, Vector3(0, 0.3, 0), color, 0.0, rng)
	_add(g, func(t: float, _dt: float) -> void:
		var k := pow(maxf(sin(t * TAU / period), 0.0), 1.5)
		light.light_energy = energy * (0.1 + 0.9 * k)
		core.emission_energy_multiplier = 0.8 + 6.0 * k
		cover.emission_energy_multiplier = 0.2 + 2.4 * k)


## Aralıklı kablo/ray kıvılcımı: kısa patlama + mavi-beyaz ışık çakması
func _spark_burst(pos: Vector3) -> void:
	var g := _group(pos)
	var sparks: GPUParticles3D = ENV_FX._spawn_mote(g, "CableSparks", Vector3.ZERO, ENV_FX._pm_elec_sparks, 22, 0.8, 0.16, 6.0, 0.2, ENV_FX.SPARK_AABB)
	sparks.preprocess = 0.0
	sparks.one_shot = true
	sparks.explosiveness = 0.75
	sparks.emitting = false
	var flash := _omni(g, Vector3(0, 0.1, 0), Color(0.7, 0.85, 1.0), 0.0, 7.0)
	var st := {"next": 2.0, "flash": 0.0}
	_add(g, func(_t: float, dt: float) -> void:
		st["next"] -= dt
		st["flash"] = maxf(float(st["flash"]) - dt, 0.0)
		if st["next"] <= 0.0:
			st["next"] = randf_range(3.0, 6.5)
			st["flash"] = 0.35
			sparks.restart()
		flash.light_energy = randf_range(0.6, 3.2) if float(st["flash"]) > 0.0 else 0.0)


## Ambulans ışık çubuğu: iki saydam kapak, içlerinde ters yönde duran dönen yansıtıcılar. pos = çatı yüzeyi, çubuk yerel Z boyunca
func _light_bar(pos: Vector3, yaw_deg: float, color: Color, turns_per_sec: float) -> void:
	var g := _group(pos)
	g.rotation_degrees.y = yaw_deg
	_merged(g, [
		[_box_mesh(Vector3(0.34, 0.06, 1.7)), Transform3D(Basis(), Vector3(0, 0.03, 0))],
	], _plain(Color(0.05, 0.05, 0.06), 0.55, 0.0))
	_merged(g, [
		[_box_mesh(Vector3(0.26, 0.13, 0.3)), Transform3D(Basis(), Vector3(0, 0.125, 0))],
	], _plain(Color(0.8, 0.8, 0.82), 0.4, 0.0))
	var cover := _box_mesh(Vector3(0.28, 0.18, 0.66))
	_merged(g, [
		[cover, Transform3D(Basis(), Vector3(0, 0.15, -0.5))],
		[cover, Transform3D(Basis(), Vector3(0, 0.15, 0.5))],
	], _glass(color))
	var a := _reflector(g, Vector3(0, 0.15, 0.5), color, Vector2(0.17, 0.12))
	var b := _reflector(g, Vector3(0, 0.15, -0.5), color, Vector2(0.17, 0.12))
	_spin(g, color, turns_per_sec, [a, b])


## Tel kafesli tepe lambası (iş makinesi). pos = tavan yüzeyi
func _caged_beacon(pos: Vector3, color: Color, turns_per_sec: float) -> void:
	var g := _group(pos)
	var dark: Array = [[_cylinder_mesh(0.17, 0.19, 0.08), Transform3D(Basis(), Vector3(0, 0.04, 0))]]
	var bar := _cylinder_mesh(0.011, 0.011, 0.3, 6)
	for k in 6:
		var an := TAU * k / 6.0
		dark.append([bar, Transform3D(Basis(), Vector3(cos(an) * 0.17, 0.23, sin(an) * 0.17))])
	var ring := TorusMesh.new()
	ring.inner_radius = 0.158
	ring.outer_radius = 0.182
	ring.rings = 24
	ring.ring_segments = 6
	for y: float in [0.22, 0.38]:
		dark.append([ring, Transform3D(Basis(), Vector3(0, y, 0))])
	var cross := _box_mesh(Vector3(0.34, 0.018, 0.018))
	for k in 3:
		dark.append([cross, Transform3D(Basis(Vector3.UP, PI * k / 3.0), Vector3(0, 0.385, 0))])
	_merged(g, dark, _plain(Color(0.05, 0.05, 0.06), 0.55, 0.0))
	_merged(g, [
		[_cylinder_mesh(0.15, 0.15, 0.03), Transform3D(Basis(), Vector3(0, 0.095, 0))],
	], _plain(Color(0.4, 0.4, 0.42), 0.35, 0.6))
	var dome := SphereMesh.new()
	dome.radius = 0.125
	dome.height = 0.125
	dome.is_hemisphere = true
	dome.radial_segments = 24
	dome.rings = 6
	_merged(g, [
		[_cylinder_mesh(0.125, 0.135, 0.2), Transform3D(Basis(), Vector3(0, 0.21, 0))],
		[dome, Transform3D(Basis().scaled(Vector3(1, 0.5, 1)), Vector3(0, 0.31, 0))],
	], _glass(color))
	var refl := _reflector(g, Vector3(0, 0.22, 0), color, Vector2(0.15, 0.16))
	_spin(g, color, turns_per_sec, [refl])


## Dönen dar huzme + çevreye hafif renk; yansıtıcılar huzmeyle döner (ikincisi ters yöne bakar)
func _spin(g: Node3D, color: Color, turns_per_sec: float, reflectors: Array[Node3D]) -> void:
	_omni(g, Vector3(0, 0.6, 0), color, 0.35, 5.0)
	var head := Node3D.new()
	head.position.y = 0.22
	g.add_child(head)
	var dir := Vector3(0, -0.24, -1).normalized()
	_spot(head, Vector3.ZERO, dir, color, 6.0, 13.0, 24.0)
	var shaft := _shaft(head, Vector3.ZERO, dir, 4.2, 1.0, color, 0.2)
	_add(g, func(t: float, _dt: float) -> void:
		var yaw := fmod(t * turns_per_sec * TAU, TAU)
		head.rotation.y = yaw
		for i in reflectors.size():
			reflectors[i].rotation.y = yaw + PI * i
		_shaft_level(shaft, 1.0))


## Lamba içindeki ayna: metal arka + parlayan ön yüz (-Z)
func _reflector(parent: Node3D, pos: Vector3, color: Color, size: Vector2) -> Node3D:
	var n := Node3D.new()
	n.position = pos
	parent.add_child(n)
	_merged(n, [
		[_box_mesh(Vector3(size.x, size.y, 0.02)), Transform3D(Basis(), Vector3(0, 0, 0.03))],
	], _plain(Color(0.75, 0.75, 0.78), 0.2, 0.8))
	var lit := _plain(color * 0.4, 0.6, 0.0)
	lit.emission_enabled = true
	lit.emission = color.lerp(Color.WHITE, 0.45)
	lit.emission_energy_multiplier = 7.0
	_merged(n, [
		[_box_mesh(Vector3(size.x * 0.8, size.y * 0.8, 0.01)), Transform3D(Basis(), Vector3(0, 0, 0.012))],
	], lit)
	return n


func _plain(color: Color, roughness: float, metallic: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	m.metallic = metallic
	return m


## Renkli saydam kapak (normal karışım; additive değil, siste siluet ele vermez)
func _glass(color: Color) -> StandardMaterial3D:
	var m := _plain(Color(color, 0.5), 0.15, 0.0)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = 0.55
	return m


func _box_mesh(size: Vector3) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = size
	return m


func _cylinder_mesh(top: float, bottom: float, height: float, segments: int = 24) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = top
	m.bottom_radius = bottom
	m.height = height
	m.radial_segments = segments
	m.rings = 1
	return m


## Aynı malzemeli parçaları ([mesh, Transform3D]) tek mesh'te birleştirir → tek çizim çağrısı
func _merged(parent: Node3D, parts: Array, mat: Material) -> void:
	var st := SurfaceTool.new()
	for p: Array in parts:
		st.append_from(p[0] as Mesh, 0, p[1] as Transform3D)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)


## Tavandan kabloyla sarkan, sallanan ampul
func _swing_bulb(anchor: Vector3, cable: float, color: Color, energy: float, rng: float) -> void:
	var g := _group(anchor)
	_box(g, Vector3(0, -cable * 0.5, 0), Vector3(0.03, cable, 0.03), Vector3.RIGHT, Color(0.05, 0.05, 0.05))
	_bulb(g, Vector3(0, -cable, 0), color, 0.12)
	_omni(g, Vector3(0, -cable - 0.1, 0), color, energy, rng)
	_add(g, func(t: float, _dt: float) -> void:
		g.rotation = Vector3(0.30 * sin(t * 1.55), 0.0, 0.22 * sin(t * 1.32 + 0.9)))


func _lantern(pos: Vector3) -> void:
	var g := _group(pos)
	_box(g, Vector3(0, 0.55, 0), Vector3(0.09, 1.1, 0.09), Vector3.RIGHT, Color(0.12, 0.09, 0.06))
	var bulb := _bulb(g, Vector3(0, 1.16, 0), WARM, 0.1)
	var light := _omni(g, Vector3(0, 1.3, 0), WARM, 0.55, 4.5)
	var ph := pos.x + pos.z
	_add(g, func(t: float, _dt: float) -> void:
		var k := 0.85 + 0.1 * sin(t * 5.3 + ph) + 0.05 * sin(t * 11.0 + ph * 2.0)
		light.light_energy = 0.6 * k
		bulb.emission_energy_multiplier = 2.2 * k)


func _fallen_mast(base: Vector3, tip: Vector3) -> void:
	var g := _group((base + tip) * 0.5)
	var axis := tip - base
	var x := axis.normalized()
	var side := x.cross(Vector3.UP).normalized()
	var metal := Color(0.3, 0.13, 0.09)
	for s: float in [-0.2, 0.2]:
		_box(g, side * s, Vector3(axis.length(), 0.07, 0.07), x, metal)
	_box(g, Vector3.UP * 0.3, Vector3(axis.length(), 0.07, 0.07), x, metal)
	var n := 11
	for i in n:
		var c := x * (float(i) / (n - 1) - 0.5) * axis.length()
		_box(g, c, Vector3(0.05, 0.05, 0.46), x, metal)
		_box(g, c + Vector3.UP * 0.15 + side * 0.1, Vector3(0.05, 0.36, 0.05), x, metal)
	var end := x * axis.length() * 0.5 + Vector3.UP * 0.3
	var bulb := _bulb(g, end, RED, 0.12)
	var light := _omni(g, end + Vector3.UP * 0.4, RED, 0.0, 5.0)
	_omni(g, Vector3.UP * 1.6, COLD, 0.5, 5.5)   # gövde siluet olarak seçilsin
	_add(g, func(t: float, _dt: float) -> void:
		var k := _flicker(t, 2.6, 1.7) * (1.0 if fmod(t, 5.2) < 2.4 else 0.06)
		light.light_energy = 2.6 * k
		bulb.emission_energy_multiplier = 0.2 + 4.0 * k)


func _puddle(pos: Vector3, radius: float, seed_v: float) -> void:
	var m := PlaneMesh.new()
	m.size = Vector2.ONE * radius * 2.0
	var mat := ShaderMaterial.new()
	mat.shader = PUDDLE_SHADER
	mat.set_shader_parameter(&"seed", seed_v)
	mat.set_shader_parameter(&"radius", radius)
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.material_override = mat
	mi.position = pos + Vector3.UP * 0.045
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 90.0
	add_child(mi)


## Havada süzülen kâğıtlar (tek MultiMesh)
func _papers(center: Vector3, half: Vector3, count: int) -> void:
	var q := QuadMesh.new()
	q.size = Vector2(0.24, 0.33)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.72, 0.68, 0.58)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.roughness = 0.9
	q.material = mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = q
	mm.instance_count = count
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.position = center
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.custom_aabb = AABB(-Vector3(half.x + 1.0, 0.5, half.z + 1.0), Vector3(half.x * 2.0 + 2.0, half.y + 1.5, half.z * 2.0 + 2.0))
	add_child(mi)
	_add(mi, func(t: float, _dt: float) -> void:
		for i in count:
			var a := i * 2.399
			var fall := fmod(t * (0.05 + 0.012 * (i % 5)) + i * 0.137, 1.0)
			var r := sqrt((i + 0.5) / count)
			var p := Vector3(cos(a) * r * half.x + 0.7 * sin(t * 0.8 + a), lerpf(half.y, 0.05, fall), sin(a) * r * half.z + 0.6 * cos(t * 0.65 + a))
			var land := smoothstep(0.0, 0.12, fall) * (1.0 - smoothstep(0.93, 1.0, fall))
			var b := Basis.from_euler(Vector3(-PI * 0.5 + 0.7 * sin(t * 1.4 + a), a + t * 0.5, 0.5 * cos(t * 1.1 + a)))
			mm.set_instance_transform(i, Transform3D(b.scaled(Vector3.ONE * maxf(land, 0.001)), p)))


# ───────────────────────── Yardımcılar ─────────────────────────

func _look(dir: Vector3) -> Basis:
	return Basis.looking_at(dir, Vector3.UP if absf(dir.y) < 0.98 else Vector3.BACK)


## 0..1 — çoğunlukla 1; `every` sn'de bir `burst` sn boyunca floresan gibi kırpışır (saatten hesaplanır, durum tutmaz)
func _flicker(t: float, every: float, burst: float) -> float:
	var ph := fmod(t, every)
	if ph > burst:
		return 1.0
	return 0.12 if sin(ph * 41.0) + sin(ph * 67.0 + 1.3) > 0.15 else 0.9


func _set_power(wall_lamps: Node, value: float, zone: Callable) -> void:
	if wall_lamps:
		wall_lamps.set("zone_power", func(p: Vector3) -> float: return value if zone.call(p) else 1.0)


func _clear_power(wall_lamps: Node) -> void:
	if wall_lamps:
		wall_lamps.set("zone_power", Callable())


## Ekranın ortasının zemindeki noktası
func _view_center() -> Vector3:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return Vector3.ZERO
	var f := -cam.global_transform.basis.z
	if f.y > -0.05:
		return Vector3(cam.global_position.x, 0, cam.global_position.z)
	var p := cam.global_position + f * (cam.global_position.y / -f.y)
	return Vector3(p.x, 0, p.z)


static var _pms: Dictionary = {}
static var _mesh_glow: QuadMesh = null

## Karanlıkta da hafifçe seçilen toz/buhar (ortak toz malzemesi yalnız ışık değince görünür → olay fark edilmiyordu)
func _glow_plume(n: String, pos: Vector3, pm: ParticleProcessMaterial, amount: int, life: float, size: float, seed_v: float) -> GPUParticles3D:
	if _mesh_glow == null:
		_mesh_glow = ENV_FX._mesh_plume.duplicate() as QuadMesh
		var mat := _mesh_glow.material.duplicate() as ShaderMaterial
		mat.set_shader_parameter(&"emission_floor", 0.2)
		mat.set_shader_parameter(&"density", 0.9)
		_mesh_glow.material = mat
	var p: GPUParticles3D = ENV_FX._spawn_plume(self, n, pos, pm, amount, life, size, seed_v)
	p.draw_pass_1 = _mesh_glow
	return p


static func _plume_pm(key: String, color: Color, alpha: float, box: Vector3, dir: Vector3, spread: float, v0: float, v1: float, grav: Vector3) -> ParticleProcessMaterial:
	if not _pms.has(key):
		var curve: CurveTexture = ENV_FX._make_curve([Vector2(0.0, 0.5), Vector2(0.4, 0.95), Vector2(1.0, 1.0)])
		_pms[key] = ENV_FX._make_plume_pm(color, alpha, box, dir, spread, v0, v1, grav, curve)
	return _pms[key]


static func _ground_vapor_pm() -> ParticleProcessMaterial:
	return _plume_pm("vapor", Color(0.74, 0.86, 0.92), 0.4, Vector3(2.4, 0.12, 1.4), Vector3(0.3, 0.0, 1.0).normalized(), 80.0, 0.25, 0.6, Vector3(0, -0.05, 0))


static func _creek_mist_pm() -> ParticleProcessMaterial:
	return _plume_pm("creek", Color(0.55, 0.72, 0.76), 0.34, Vector3(2.4, 0.12, 5.5), Vector3(0.1, 0.0, 1.0).normalized(), 25.0, 0.3, 0.7, Vector3.ZERO)


static func _falling_dust_pm() -> ParticleProcessMaterial:
	return _plume_pm("ceiling", Color(0.62, 0.58, 0.52), 0.5, Vector3(0.5, 0.1, 4.5), Vector3.DOWN, 8.0, 0.4, 1.0, Vector3(0, -1.7, 0))


static func _sea_fog_pm() -> ParticleProcessMaterial:
	return _plume_pm("seafog", Color(0.6, 0.7, 0.76), 0.4, Vector3(7.5, 0.2, 1.5), Vector3(0.1, 0.0, -1.0).normalized(), 18.0, 1.6, 3.0, Vector3.ZERO)


static func _ember_pm() -> ParticleProcessMaterial:
	if not _pms.has("ember"):
		var pm := ENV_FX._pm_wreck_ember.duplicate() as ParticleProcessMaterial
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
		pm.emission_sphere_radius = 0.25
		_pms["ember"] = pm
	return _pms["ember"]
