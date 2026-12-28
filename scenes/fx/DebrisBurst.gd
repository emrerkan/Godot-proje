## DebrisBurst.gd — patlamadan savrulan parçalar (class_name YOK, ExplosionFx preload eder). YEREL görsel, ağ/çarpışma yok.
## Her parça kendi yörüngesinde döner, duvardan ve yerden seker, yatık durur, sonda küçülüp kaybolur. RigidBody yerine
## elle hesap: patlama anında parça başına 2 ışın (duvar + indiği zemin), sonrasında fizik sorgusu yok.
##   shatter(mesh)  → modeli sac parçalarına böler (sonuç önbellekte) — varil kendi parçalarına ayrılır
##   shards()       → küçük düzensiz kırıntı mesh'leri (bomba şarapneli / beton)
extends Node3D

const GRAVITY := 17.0
const LIFE := 6.4
const SHRINK := 0.7
const SECTORS := 6                 # varil çevresi bu kadar dilim × 2 kat + kapaklar

static var _shatter_cache: Dictionary = {}   # Mesh → Array[Mesh]
static var _shards: Array[Mesh] = []

var _items: Array[Dictionary] = []
var _t := 0.0


## pieces: mesh listesi (her biri bir parça). Düğüm ağaçta ve yerinde olmalı. spread: parçalar bu yarı boyuttaki kutunun
## içinden çıkar (0 = merkezden); skip: ışınların yok saydığı gövdeler (kırılan objenin kendisi).
func launch(pieces: Array, material: Material, speed: Vector2, lift: Vector2, size: Vector2,
		spread := Vector3.ZERO, skip: Array[RID] = []) -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var space := get_world_3d().direct_space_state
	var turn := randf() * TAU
	for i in pieces.size():
		var mesh: Mesh = pieces[i]
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = material
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		var s := randf_range(size.x, size.y)
		var ang := turn + TAU * (i + randf_range(-0.45, 0.45)) / pieces.size()
		var dir := Vector3(cos(ang), 0.0, sin(ang))
		var v := randf_range(speed.x, speed.y)
		var up := randf_range(lift.x, lift.y)
		var start := Vector3(0.0, randf_range(0.25, 0.7), 0.0) + dir * 0.15
		if spread != Vector3.ZERO:
			start = Vector3(randf_range(-spread.x, spread.x), spread.y + randf_range(-spread.y, spread.y) * 0.9 + 0.08, randf_range(-spread.z, spread.z))
			dir = (dir * 0.5 + Vector3(start.x / spread.x, 0.0, start.z / spread.z)).normalized()   # dışa doğru dağılsın
		# Duvar: parça oraya varınca geri seker
		var wall := INF
		var from := global_transform * start
		var wdir := global_basis * dir
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + wdir * 9.0, 1, skip))
		if not hit.is_empty():
			wall = maxf(from.distance_to(hit["position"]) - 0.12, 0.05)
		# İneceği yerin zemini (ilk iniş mesafesi kabaca)
		var reach := minf(v * (up + sqrt(up * up + 2.0 * GRAVITY * start.y)) / GRAVITY, wall)
		var over := from + wdir * reach
		var down := space.intersect_ray(PhysicsRayQueryParameters3D.create(over + Vector3.UP * 0.6, over + Vector3.DOWN * 3.0, 1, skip))
		var floor_y := (down["position"] as Vector3).y - global_position.y if not down.is_empty() else 0.0
		# Yatarken en ince ekseni yukarı bakar
		var box := mesh.get_aabb().size
		var thin := box.min_axis_index()
		_items.append({
			"node": mi, "pos": start, "dir": dir, "v": v, "vy": up, "wall": wall, "gone": 0.0, "scale": s,
			"floor": floor_y + box[thin] * 0.5 * s + 0.01, "thin": thin,
			"rot": Quaternion(Vector3(randf() - 0.5, randf() - 0.5, randf() - 0.5).normalized(), randf() * TAU),
			"axis": Vector3(randf() - 0.5, randf() - 0.5, randf() - 0.5).normalized(), "spin": randf_range(7.0, 20.0),
			"rest": false, "settle": Quaternion.IDENTITY, "life": LIFE - randf() * 1.4,
		})
	_place()


func _process(delta: float) -> void:
	_t += delta
	if _t >= LIFE:
		queue_free()
		return
	var dt := minf(delta, 0.05)
	for it: Dictionary in _items:
		if it["rest"]:
			it["rot"] = (it["rot"] as Quaternion).slerp(it["settle"], 1.0 - exp(-14.0 * dt))
			continue
		var step: float = float(it["v"]) * dt
		it["gone"] = float(it["gone"]) + step
		if float(it["gone"]) >= float(it["wall"]):
			it["dir"] = -(it["dir"] as Vector3)
			it["v"] = float(it["v"]) * 0.3
			it["wall"] = INF
			step = 0.0
		var p: Vector3 = it["pos"] + (it["dir"] as Vector3) * step
		it["vy"] = float(it["vy"]) - GRAVITY * dt
		p.y += float(it["vy"]) * dt
		it["v"] = float(it["v"]) * exp(-0.5 * dt)
		it["rot"] = Quaternion(it["axis"], float(it["spin"]) * dt) * (it["rot"] as Quaternion)
		if p.y <= float(it["floor"]) and float(it["vy"]) < 0.0:
			p.y = it["floor"]
			if float(it["vy"]) > -1.9:
				it["rest"] = true
				it["settle"] = _lying(it["rot"], it["thin"])
			else:   # yerden sekme: her seferinde hız ve dönüş azalır
				it["vy"] = -float(it["vy"]) * randf_range(0.22, 0.38)
				it["v"] = float(it["v"]) * 0.5
				it["spin"] = float(it["spin"]) * 0.55
		it["pos"] = p
	_place()


func _place() -> void:
	for it: Dictionary in _items:
		var k := clampf((float(it["life"]) - _t) / SHRINK, 0.0, 1.0)
		var n: MeshInstance3D = it["node"]
		n.visible = k > 0.01
		if n.visible:
			n.transform = Transform3D(Basis(it["rot"] as Quaternion).scaled(Vector3.ONE * float(it["scale"]) * k), it["pos"])


## Şu anki dönüşten, ince ekseni dikeye getiren en yakın dönüş
static func _lying(rot: Quaternion, thin: int) -> Quaternion:
	var a := rot * (Vector3.RIGHT if thin == 0 else (Vector3.UP if thin == 1 else Vector3.BACK))
	var target := Vector3.UP if a.y >= 0.0 else Vector3.DOWN
	return (Quaternion(a, target) * rot).normalized() if absf(a.y) < 0.9999 else rot


# ───────────────────────── Parça mesh'leri ─────────────────────────

## Dikey silindirimsi modeli (varil) üçgen merkezine göre dilimlere böler; dokusu ve kıvrımı aynen kalır
static func shatter(mesh: Mesh) -> Array[Mesh]:
	if _shatter_cache.has(mesh):
		return _shatter_cache[mesh]
	var out: Array[Mesh] = []
	var box := mesh.get_aabb()
	var c := box.get_center()
	var mdt := MeshDataTool.new()
	var am := mesh as ArrayMesh
	if am != null and mdt.create_from_surface(am, 0) == OK:
		var groups: Dictionary = {}
		for f in mdt.get_face_count():
			var m := (mdt.get_vertex(mdt.get_face_vertex(f, 0)) + mdt.get_vertex(mdt.get_face_vertex(f, 1)) + mdt.get_vertex(mdt.get_face_vertex(f, 2))) / 3.0
			var key := 0
			if absf(mdt.get_face_normal(f).y) > 0.8 and absf(m.y - c.y) > box.size.y * 0.4:
				key = 100 + int(m.y > c.y)              # üst / alt kapak
			else:
				var a := atan2(m.z - c.z, m.x - c.x)
				var h := (m.y - box.position.y) / box.size.y
				var sector := posmod(floori((a + sin(h * 9.0) * 0.22) / TAU * SECTORS), SECTORS)
				key = sector * 2 + int(h > 0.5 + 0.13 * sin(sector * 2.3))   # yırtık hat düz olmasın
			if not groups.has(key):
				groups[key] = []
			(groups[key] as Array).append(f)
		for key: int in groups:
			var mid := Vector3.ZERO
			for f: int in groups[key]:
				mid += mdt.get_vertex(mdt.get_face_vertex(f, 0))
			mid /= float((groups[key] as Array).size())
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			for f: int in groups[key]:
				for k in 3:
					var v := mdt.get_face_vertex(f, k)
					st.set_normal(mdt.get_vertex_normal(v))
					st.set_uv(mdt.get_vertex_uv(v))
					st.set_tangent(mdt.get_vertex_tangent(v))
					st.add_vertex(mdt.get_vertex(v) - mid)
			out.append(st.commit())
	_shatter_cache[mesh] = out
	return out


## Patlayan sacın malzemesi: aynı doku, isten kararmış, iki yüzü de görünür
static func burnt(mat: Material) -> Material:
	var m := mat.duplicate() as BaseMaterial3D if mat is BaseMaterial3D else StandardMaterial3D.new()
	m.albedo_color = m.albedo_color * Color(0.62, 0.55, 0.52)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


## 5 farklı, köşeleri oynatılmış yassı kırıntı
static func shards() -> Array[Mesh]:
	if not _shards.is_empty():
		return _shards
	var rng := RandomNumberGenerator.new()
	rng.seed = 41
	for i in 5:
		var n := rng.randi_range(4, 6)
		var top := PackedVector3Array()
		var bottom := PackedVector3Array()
		for k in n:
			var a := TAU * (k + rng.randf_range(-0.3, 0.3)) / n
			var r := rng.randf_range(0.045, 0.115)
			top.append(Vector3(cos(a) * r, rng.randf_range(0.012, 0.035), sin(a) * r * 0.7))
			bottom.append(Vector3(cos(a) * r * 0.85, -rng.randf_range(0.012, 0.03), sin(a) * r * 0.6))
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.set_smooth_group(-1)
		for k in n:
			var j := (k + 1) % n
			for v: Vector3 in [Vector3(0, 0.03, 0), top[k], top[j], Vector3(0, -0.025, 0), bottom[j], bottom[k],
					top[k], bottom[k], top[j], top[j], bottom[k], bottom[j]]:
				st.add_vertex(v)
		st.generate_normals()
		_shards.append(st.commit())
	return _shards


static func pick_shards(count: int) -> Array[Mesh]:
	var src := shards()
	var out: Array[Mesh] = []
	for i in count:
		out.append(src[randi() % src.size()])
	return out


## Kıvılcım çizgisi: iki ucu sivri, kuyruğu sönen çapraz iki şerit (kutu yerine)
static func streak_mesh(length: float, width: float, mat: Material) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side: Vector3 in [Vector3(width * 0.5, 0, 0), Vector3(0, 0, width * 0.5)]:
		var head := Vector3(0, length * 0.5, 0)
		var belly := Vector3(0, length * 0.28, 0)
		var tail := Vector3(0, -length * 0.5, 0)
		for v: Array in [[head, 1.0], [belly - side, 0.9], [belly + side, 0.9], [belly - side, 0.9], [tail, 0.0], [belly + side, 0.9]]:
			st.set_color(Color(1, 1, 1, v[1]))
			st.add_vertex(v[0])
	st.set_material(mat)
	return st.commit()
