## Oyunun KENDİ iskeletini üretir → asset model/karakterler/iskelet.scn (Skeleton3D + AnimationPlayer).
## Eklem ölçüleri 5 karakterimizin Mixamo rig'lerinin ortalaması (sağ-sol eşitlenir); eksen kuralı: Y = kemik boyunca, Z = öne.
## Dinlenme duruşu T-poz, dört parmak hafif kıvrık (kaynak klipte parmak yoksa el gergin durmasın).
## Değişirse sırayla: build_custom_character.gd (5 gövde) + build_anim_library.gd yeniden çalıştırılır.
## Kullanım: godot --headless --path . --script tools/build_skeleton.gd
extends SceneTree

const OUT := "res://asset model/karakterler/iskelet.scn"
const DIR := "res://asset model/karakterler/"
const RIGS: Array[String] = [
	"Medic/mixamo_upload/medic_mixamo.fbx", "Tank/mixamo_upload/tank_mixamo.fbx", "Visioner/mixamo_upload/visioner_mixamo.fbx",
	"Runner/mixamo_upload/runner_mixamo_65.fbx", "Sniper/mixamo_upload/sniper_mixamo_65.fbx",
]
const HIP_HEIGHT := 0.9675    # m; karakterlerin boyunu belirler
const HIP_BACK := 0.0106      # kalça gövde merkezinin bu kadar gerisinde
const FINGER_CURL := {"01": 22.0, "02": 32.0, "03": 24.0}   # ° avuca doğru


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var here: String = get_script().resource_path.get_base_dir()
	var lib: Script = load(here.path_join("retarget_lib.gd"))
	var builder: Script = load(here.path_join("build_custom_character.gd"))
	var sum := {}
	var count := {}
	var parent := {}
	for path in RIGS:
		var model: Node3D = builder._load_model(DIR + path)
		get_root().add_child(model)
		var src: Skeleton3D = model.find_children("*", "Skeleton3D", true, false)[0]
		var g: Dictionary = lib._global_rests(src)
		var k: float = HIP_HEIGHT / g[src.find_bone("mixamorig_Hips")].origin.y
		for m: String in lib.MAP:
			var b := src.find_bone("mixamorig_" + m)
			if b < 0:
				continue
			var p := src.get_bone_parent(b)
			var bone: String = lib.MAP[m]
			var off: Vector3 = ((g[b] as Transform3D).origin - ((g[p] as Transform3D).origin if p >= 0 else Vector3.ZERO)) * k
			sum[bone] = sum.get(bone, Vector3.ZERO) + off
			count[bone] = count.get(bone, 0) + 1
			parent[bone] = lib.MAP.get(src.get_bone_name(p).trim_prefix("mixamorig_"), "") if p >= 0 else ""
		model.free()

	var offs := {}
	for bone: String in sum:
		offs[bone] = sum[bone] / count[bone]
	var mirror := Vector3(-1, 1, 1)
	for bone: String in offs.keys():
		if bone.ends_with("_l"):
			var r := bone.trim_suffix("_l") + "_r"
			var avg: Vector3 = (offs[bone] + offs[r] * mirror) * 0.5
			offs[bone] = avg
			offs[r] = avg * mirror
		elif not bone.ends_with("_r"):
			offs[bone].x = 0.0
	offs["pelvis"].z = -HIP_BACK

	var order: Array[String] = []
	while order.size() < offs.size():
		for bone: String in offs:
			if not order.has(bone) and (parent[bone] == "" or order.has(parent[bone])):
				order.append(bone)
	# Parmak kıvrımı: kol yatayken öne bakan eksen etrafında avuca (aşağı) doğru, kökten uca birikir
	var curl := {}
	var pos := {}
	for bone in order:
		var up_curl: Basis = curl.get(parent[bone], Basis.IDENTITY)
		pos[bone] = pos.get(parent[bone], Vector3.ZERO) + up_curl * (offs[bone] as Vector3)
		curl[bone] = up_curl
		var parts := bone.split("_")
		if parts.size() == 3 and parts[0] in ["index", "middle", "ring", "pinky"]:
			var side := -1.0 if bone.ends_with("_l") else 1.0
			curl[bone] = Basis(Vector3.BACK, deg_to_rad(FINGER_CURL[parts[1]]) * side) * up_curl

	var source := {}
	for m: String in lib.MAP:
		source[lib.MAP[m]] = m
	var axes := {}
	var root := Node3D.new()
	root.name = "Model"
	var sk := Skeleton3D.new()
	sk.name = "Skeleton3D"
	root.add_child(sk)
	sk.owner = root
	for bone in order:
		var child: String = "spine_01" if bone == "pelvis" else lib.MAP.get(lib._chain_child(source[bone]), "")
		var y: Vector3
		if pos.has(child):
			y = (pos[child] - pos[bone]).normalized()
		elif bone.begins_with("ball"):
			y = Vector3.BACK
		else:
			y = ((curl[bone] as Basis) * (curl[parent[bone]] as Basis).inverse() * (axes[parent[bone]] as Basis).y).normalized()
		var z := Vector3.BACK if absf(y.z) < 0.8 else Vector3.UP
		z = (z - y * z.dot(y)).normalized()
		axes[bone] = Basis(y.cross(z), y, z)
		var i := sk.add_bone(bone)
		var rest := Transform3D(axes[bone], pos[bone])
		if parent[bone] != "":
			sk.set_bone_parent(i, sk.find_bone(parent[bone]))
			rest = Transform3D(axes[parent[bone]], pos[parent[bone]]).affine_inverse() * rest
		sk.set_bone_rest(i, rest)
	sk.reset_bone_poses()
	var ap := AnimationPlayer.new()
	ap.name = "AnimationPlayer"
	root.add_child(ap)
	ap.owner = root
	var scene := PackedScene.new()
	scene.pack(root)
	print("kemik ", sk.get_bone_count(), " kaydedildi ", OUT, " err=", ResourceSaver.save(scene, OUT))
	root.free()
	quit()
