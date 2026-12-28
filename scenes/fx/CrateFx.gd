## CrateFx.gd — ahşap kasanın kırılması (statik, class_name YOK — Breakables preload eder). YEREL görsel, headless'ta no-op.
## Kasanın kendi dokusundan kesilmiş, ucu kıymıklı tahtalar + küçük talaş + toz. Savrulma/sekme DebrisBurst'te.
extends RefCounted

const DEBRIS := preload("res://scenes/fx/DebrisBurst.gd")
const IMPACT_FX := preload("res://scenes/fx/ImpactFx.gd")
const PLANK_COUNT := 18
const CHIP_COUNT := 16
const LIFE := 7.0
const MAX_CAMERA_DIST := 95.0
## wooden_military_crate dokusunda (1024) boydan boya düz tahta şeritleri: x başı, x sonu, y başı, y sonu
const STRIPS: Array[Rect2] = [Rect2(4, 185, 52, 415), Rect2(64, 185, 50, 415), Rect2(182, 185, 48, 415),
		Rect2(240, 185, 50, 415), Rect2(488, 185, 48, 415), Rect2(304, 625, 62, 390), Rect2(720, 595, 54, 420)]

static var _planks: Array[Mesh] = []
static var _chip_mat: StandardMaterial3D = null


## Yükleme sırasında bir kez (Breakables.setup)
static func prepare() -> void:
	if not _planks.is_empty():
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	for i in 9:
		_planks.append(_plank(rng, STRIPS[i % STRIPS.size()], rng.randf_range(0.35, 1.05), rng.randf_range(0.1, 0.17)))
	_chip_mat = StandardMaterial3D.new()
	_chip_mat.albedo_color = Color(0.3, 0.16, 0.08)
	_chip_mat.roughness = 0.9
	_chip_mat.cull_mode = BaseMaterial3D.CULL_DISABLED


static func spawn(tree: SceneTree, source: MeshInstance3D, body: CollisionObject3D) -> void:
	if DisplayServer.get_name() == "headless" or tree.current_scene == null:
		return
	var cam := tree.root.get_camera_3d()
	if cam != null and cam.global_position.distance_to(source.global_position) > MAX_CAMERA_DIST:
		return
	prepare()
	var holder := Node3D.new()
	holder.name = "CrateFx"
	holder.transform = Transform3D(source.global_basis.orthonormalized(), source.global_position)
	tree.current_scene.add_child(holder)
	tree.create_timer(LIFE, false).timeout.connect(holder.queue_free)
	var half := source.get_aabb().size * source.global_basis.get_scale() * 0.5
	var spread := Vector3(half.x * 0.8, half.y * 0.8, half.z * 0.8)
	var skip: Array[RID] = [body.get_rid()]   # çarpışması kare sonunda kapanır; parçalar tepesine konmasın
	var planks: Array[Mesh] = []
	for i in PLANK_COUNT:
		planks.append(_planks[i % _planks.size()])
	var big: Node3D = DEBRIS.new()
	holder.add_child(big)
	big.launch(planks, source.get_active_material(0), Vector2(0.4, 2.6), Vector2(0.8, 4.2), Vector2(0.8, 1.1), spread, skip)
	var small: Node3D = DEBRIS.new()
	holder.add_child(small)
	small.launch(DEBRIS.pick_shards(CHIP_COUNT), _chip_mat, Vector2(1.0, 4.2), Vector2(1.5, 5.0), Vector2(0.4, 1.0), spread, skip)
	IMPACT_FX.wood_dust(tree, holder.global_transform * Vector3(0, half.y, 0), half.x)


## Kapalı ince tahta: iki ucu tırtıklı kırık, damar boyuna; UV dokudaki şeritten
static func _plank(rng: RandomNumberGenerator, strip: Rect2, length: float, width: float) -> ArrayMesh:
	const N := 6                 # enine nokta sayısı
	const THICK := 0.026
	var ends: Array[PackedFloat32Array] = [PackedFloat32Array(), PackedFloat32Array()]
	for e in 2:
		var ragged := rng.randf() < 0.75   # bazı uçlar düzgün kesik kalır
		for i in N:
			ends[e].append(rng.randf_range(0.0, 0.17) if ragged else 0.0)
	var v0 := rng.randf_range(0.0, maxf(0.0, 1.0 - length / 1.1))
	var vlen := minf(length / 1.1, 1.0)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	var at := func(i: int, end: int, y: float) -> Vector3:
		var z := -length * 0.5 + ends[0][i] if end == 0 else length * 0.5 - ends[1][i]
		return Vector3((float(i) / (N - 1) - 0.5) * width, y, z)
	var add := func(p: Vector3) -> void:
		var u := (strip.position.x + strip.size.x * clampf(p.x / width + 0.5, 0.0, 1.0)) / 1024.0
		var v := (strip.position.y + strip.size.y * (v0 + vlen * clampf(p.z / length + 0.5, 0.0, 1.0))) / 1024.0
		st.set_uv(Vector2(u, v))
		st.add_vertex(p)
	var quad := func(a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
		for p: Vector3 in [a, b, c, a, c, d]:
			add.call(p)
	var t := THICK * 0.5
	for i in N - 1:
		quad.call(at.call(i, 0, t), at.call(i + 1, 0, t), at.call(i + 1, 1, t), at.call(i, 1, t))
		quad.call(at.call(i, 1, -t), at.call(i + 1, 1, -t), at.call(i + 1, 0, -t), at.call(i, 0, -t))
		quad.call(at.call(i, 0, -t), at.call(i + 1, 0, -t), at.call(i + 1, 0, t), at.call(i, 0, t))
		quad.call(at.call(i, 1, t), at.call(i + 1, 1, t), at.call(i + 1, 1, -t), at.call(i, 1, -t))
	quad.call(at.call(0, 0, -t), at.call(0, 0, t), at.call(0, 1, t), at.call(0, 1, -t))
	quad.call(at.call(N - 1, 0, t), at.call(N - 1, 0, -t), at.call(N - 1, 1, -t), at.call(N - 1, 1, t))
	st.generate_normals()
	st.generate_tangents()
	return st.commit()
