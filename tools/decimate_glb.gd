## decimate_glb.gd — Büyük (Tripo) GLB'yi Godot'nun LOD üreticisiyle sadeleştirip yeni GLB yazar.
## Tek mesh'li statik modeller için (iskelet/animasyon korunmaz). Dokular GLB içine JPEG olarak gömülür.
## Kullanım (proje kökünde):
##   Godot.exe --headless --path . --script res://tools/decimate_glb.gd -- <girdi.glb> <çıktı.glb> [hedef_üçgen=80000]
## Girdi meshopt'lu ise önce: python -I tools/decode_meshopt.py <tripo.glb> <düz.glb>

extends SceneTree


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 2:
		printerr("kullanım: -- <girdi.glb> <çıktı.glb> [hedef_üçgen]")
		quit(1)
		return
	var src := _abs(args[0])
	var dst := _abs(args[1])
	var target := int(args[2]) if args.size() > 2 else 80000

	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(src, state) != OK:
		printerr("okunamadı: ", src)
		quit(1)
		return

	var root := Node3D.new()
	root.name = "Karakter"
	var mi_idx := 0
	for gm: GLTFMesh in state.get_meshes():
		var im: ImporterMesh = gm.mesh
		var out := ArrayMesh.new()
		for s in im.get_surface_count():
			var arrays: Array = im.get_surface_arrays(s)
			var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			print("yüzey %d: %d üçgen, %d köşe — LOD üretiliyor..." % [s, idx.size() / 3, (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()])
			im.generate_lods(25.0, 60.0, [])
			var best := idx
			for l in im.get_surface_lod_count(s):
				var li: PackedInt32Array = im.get_surface_lod_indices(s, l)
				print("  lod %d: %d üçgen" % [l, li.size() / 3])
				if li.size() / 3 <= target and (best.size() / 3 > target or li.size() > best.size()):
					best = li
			print("  seçilen: %d üçgen" % (best.size() / 3))
			out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _compact(arrays, best))
			out.surface_set_material(out.get_surface_count() - 1, im.get_surface_material(s))
		var mi := MeshInstance3D.new()
		mi.name = "Mesh%d" % mi_idx
		mi.mesh = out
		root.add_child(mi)
		mi.owner = root
		mi_idx += 1

	var doc2 := GLTFDocument.new()
	doc2.image_format = "JPEG"
	doc2.lossy_quality = 0.9
	var st2 := GLTFState.new()
	if doc2.append_from_scene(root, st2) != OK or doc2.write_to_filesystem(st2, dst) != OK:
		printerr("yazılamadı: ", dst)
		quit(1)
		return
	print("yazıldı: ", dst, " (", FileAccess.get_file_as_bytes(dst).size() / 1048576, " MB)")
	root.free()
	quit(0)


## Sadece yeni indekslerin kullandığı köşeleri tutar (LOD indeksleri eski köşe dizisini gösteriyor)
func _compact(arrays: Array, idx: PackedInt32Array) -> Array:
	var vcount := (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	var remap := PackedInt32Array()
	remap.resize(vcount)
	remap.fill(-1)
	var order := PackedInt32Array()
	var new_idx := PackedInt32Array()
	new_idx.resize(idx.size())
	for i in idx.size():
		var v := idx[i]
		if remap[v] < 0:
			remap[v] = order.size()
			order.append(v)
		new_idx[i] = remap[v]

	var out := []
	out.resize(Mesh.ARRAY_MAX)
	for a in Mesh.ARRAY_MAX:
		var src: Variant = arrays[a]
		if src == null or a == Mesh.ARRAY_INDEX:
			continue
		if src is PackedVector3Array:
			var d := PackedVector3Array()
			d.resize(order.size())
			for k in order.size():
				d[k] = src[order[k]]
			out[a] = d
		elif src is PackedVector2Array:
			var d2 := PackedVector2Array()
			d2.resize(order.size())
			for k in order.size():
				d2[k] = src[order[k]]
			out[a] = d2
		elif src is PackedColorArray:
			var dc := PackedColorArray()
			dc.resize(order.size())
			for k in order.size():
				dc[k] = src[order[k]]
			out[a] = dc
		elif src is PackedFloat32Array:
			var comp := (src as PackedFloat32Array).size() / vcount   # tangent = 4
			var df := PackedFloat32Array()
			df.resize(order.size() * comp)
			for k in order.size():
				for c in comp:
					df[k * comp + c] = src[order[k] * comp + c]
			out[a] = df
	out[Mesh.ARRAY_INDEX] = new_idx
	return out


func _abs(p: String) -> String:
	if p.begins_with("res://") or p.begins_with("user://"):
		return ProjectSettings.globalize_path(p)
	if p.is_absolute_path():
		return p
	return ProjectSettings.globalize_path("res://").path_join(p)
