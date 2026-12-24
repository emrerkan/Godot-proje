## Mixamo'nun "2 Chain Fingers" rig'ine (sadece başparmak + işaret) orta/yüzük/serçe kemiklerini ekler.
## Parmakları birbirine yapışık modellerde (Runner, Sniper) Mixamo 65 kemik seçilse de 41 kemik veriyor ve
## dört parmağı işaret zincirine bağlıyor → tutuşta el torba gibi kapanıyor.
## Yöntem: el ekseni boyunca en belirgin 4 uç = parmak uçları; köşeler en yakın parmak çizgisine atanır,
## eklemler o parmağın kesit merkezine konur, ağırlıklar eklem çevresinde yumuşak geçişle yeniden yazılır.
## build_custom_character.gd çağırır (HandMiddle1 yoksa). Tüm uzunluklar el boyuna (L) oranlı.
extends RefCounted

const NAMES: Array[String] = ["Index", "Middle", "Ring", "Pinky"]
## Parmak kökü (MCP) — bilekten orta parmak ucuna oran; işaret → serçe
const KNUCKLE: Array[float] = [0.47, 0.48, 0.46, 0.42]
## Kökten uca 2. ve 3. eklem
const JOINT2 := 0.45
const JOINT3 := 0.73
const BLEND_KNUCKLE := 0.06
const BLEND_JOINT := 0.03
const BLEND_SIDE := 0.012
const SMOOTH_STEPS := 4


static func needed(mx: Skeleton3D) -> bool:
	return mx.find_bone("mixamorig_LeftHandMiddle1") < 0


## arrays (köşe ağırlıkları) ve skin yerinde değişir, mx'e kemik eklenir. false = 4 parmak ucu bulunamadı.
static func apply(mx: Skeleton3D, skin: Skin, arrays: Array, per: int) -> bool:
	for side: String in ["Left", "Right"]:
		if not _side(mx, skin, arrays, per, "mixamorig_%sHand" % side):
			return false
	return true


static func _side(mx: Skeleton3D, skin: Skin, arrays: Array, per: int, hand: String) -> bool:
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	var bind := {}
	for i in skin.get_bind_count():
		bind[String(skin.get_bind_name(i))] = i
	var hand_i: int = bind[hand]
	var wrist := skin.get_bind_pose(hand_i).affine_inverse().origin
	var chain := {}
	var thumb := {}
	for n: String in bind:
		if n.begins_with(hand + "Index"):
			chain[bind[n]] = true
		elif n.begins_with(hand + "Thumb"):
			thumb[bind[n]] = true

	# İşaret zincirine bağlı köşeler = dört parmak
	var sel := {}
	var center := Vector3.ZERO
	for v in verts.size():
		var w := 0.0
		for s in per:
			if chain.has(bones[v * per + s]):
				w += weights[v * per + s]
		if w > 0.3:
			sel[v] = true
			center += verts[v]
	center /= sel.size()
	var ax := (center - wrist).normalized()
	var length := 0.0
	for v: int in sel:
		length = maxf(length, (verts[v] - wrist).dot(ax))

	var found := _find_tips(verts, arrays[Mesh.ARRAY_INDEX], sel, wrist, ax, length)
	var tips: Array[Vector3] = found.tips
	if tips.size() < 4:
		push_error("%s: 4 parmak ucu bulunamadı (%d)" % [hand, tips.size()])
		return false
	# İşaretten serçeye sırala: başparmak tarafı işaret
	var th := skin.get_bind_pose(bind[hand + "Thumb2"]).affine_inverse().origin - wrist
	# yan eksen = uçların en uzak ikilisi (başparmak yönü avuç içine de baktığı için sadece işaret seçiminde)
	var lat := Vector3.ZERO
	for a: Vector3 in tips:
		for b: Vector3 in tips:
			var d := (a - b) - ax * (a - b).dot(ax)
			if d.length() > lat.length():
				lat = d
	lat = lat.normalized()
	if lat.dot(th) < 0.0:
		lat = -lat
	var by_lat := range(4)
	by_lat.sort_custom(func(a: int, b: int) -> bool: return tips[a].dot(lat) > tips[b].dot(lat))
	var finger_of := {}   # bulunan uç sırası → parmak (işaret 0 … serçe 3)
	var sorted_tips: Array[Vector3] = []
	for f in 4:
		finger_of[by_lat[f]] = f
		sorted_tips.append(tips[by_lat[f]])
	tips = sorted_tips

	# Kök hizasında elin genişliği → dört eşit parça
	var lo := INF
	var hi := -INF
	var mid := Vector3.ZERO
	var cnt := 0
	for v in verts.size():
		var t := (verts[v] - wrist).dot(ax) / length
		if not sel.has(v) or absf(t - 0.52) > 0.05:
			continue
		var x := (verts[v] - wrist).dot(lat)
		lo = minf(lo, x)
		hi = maxf(hi, x)
		mid += verts[v]
		cnt += 1
	if cnt == 0:
		push_error(hand + ": parmak kökü bölgesi boş")
		return false
	mid /= cnt
	var tip_t: Array[float] = []
	var root_p: Array[Vector3] = []
	for f in 4:
		tip_t.append((tips[f] - wrist).dot(ax) / length)
		var x := lerpf(hi, lo, (f + 0.5) / 4.0)
		var p := mid + lat * (x - (mid - wrist).dot(lat))
		root_p.append(p + ax * (KNUCKLE[f] * length - (p - wrist).dot(ax)))

	# Köşe → parmak payları (yan komşuyla dar bir geçiş)
	var share := {}
	for v in verts.size():
		var rel := verts[v] - wrist
		var t := rel.dot(ax) / length
		if t < 0.3 or t > 1.01 or rel.length() > length * 1.15:
			continue
		var has_chain := false
		for s in per:
			if chain.has(bones[v * per + s]) and weights[v * per + s] > 0.0:
				has_chain = true
		if not has_chain:
			continue
		var dist: Array[float] = []
		var best := INF
		for f in 4:
			var u := clampf((t - KNUCKLE[f]) / (tip_t[f] - KNUCKLE[f]), 0.0, 1.0)
			var d := verts[v] - root_p[f].lerp(tips[f], u)
			var over := maxf(t - tip_t[f], 0.0)   # ucunu aşan köşe bu parmağa ait olamaz
			dist.append(absf(d.dot(lat)) / length + over * 3.0)
			best = minf(best, dist[f])
		var sh: Array[float] = []
		var sum := 0.0
		for f in 4:
			var q := clampf(1.0 - (dist[f] - best) / BLEND_SIDE, 0.0, 1.0)
			sh.append(q)
			sum += q
		for f in 4:
			sh[f] /= sum
		# parmağın diğerlerine bağlanmadığı serbest kısmı kesin o parmağa ait
		if found.label.has(found.id.get(v, -1)):
			sh.fill(0.0)
			sh[finger_of[found.label[found.id[v]]]] = 1.0
		share[v] = sh
	_smooth_share(share, found)

	# Eklem konumları: parmağın o kesitteki merkezi
	var idx := []   # [parmak][0..2] → skin bind
	var jt := []    # [parmak][0..2] → eksen oranı
	for f in 4:
		var span: float = tip_t[f] - KNUCKLE[f]
		var ts := [KNUCKLE[f], KNUCKLE[f] + span * JOINT2, KNUCKLE[f] + span * JOINT3]
		jt.append(ts)
		var row := []
		var parent := mx.find_bone(hand)
		for j in 3:
			var target: float = ts[j]
			var line: Vector3 = root_p[f].lerp(tips[f], (target - KNUCKLE[f]) / span)
			var a_min := Vector3(INF, INF, INF)
			var a_max := -a_min
			var nrm := ax.cross(lat)
			for v: int in share:
				var r := verts[v] - wrist
				if share[v][f] < 0.6 or absf(r.dot(ax) / length - target) > 0.05:
					continue
				var c := Vector3(r.dot(lat), r.dot(nrm), 0.0)
				a_min = a_min.min(c)
				a_max = a_max.max(c)
			var pos := line
			if a_min.x < INF:
				var c := (a_min + a_max) * 0.5
				pos = wrist + ax * (target * length) + lat * c.x + nrm * c.y
			var bn := "%s%s%d" % [hand, NAMES[f], j + 1]
			var pose := Transform3D(Basis.IDENTITY, pos)
			if bind.has(bn):
				pose.basis = skin.get_bind_pose(bind[bn]).affine_inverse().basis
				skin.set_bind_pose(bind[bn], pose.affine_inverse())
				row.append(bind[bn])
				parent = mx.find_bone(bn)
			else:
				var b := mx.add_bone(bn)
				mx.set_bone_parent(b, parent)
				mx.set_bone_rest(b, Transform3D(Basis.IDENTITY, pos - wrist))
				parent = b
				row.append(skin.get_bind_count())
				skin.add_named_bind(bn, pose.affine_inverse())
		idx.append(row)

	# Ağırlıklar: işaret zinciri + el payı yeniden dağıtılır, başparmak/kol payı aynen kalır
	for v: int in share:
		var t := (verts[v] - wrist).dot(ax) / length
		var pool := 0.0
		var th_w := 0.0
		var acc := {}
		for s in per:
			var b := bones[v * per + s]
			var w := weights[v * per + s]
			if w <= 0.0:
				continue
			if chain.has(b) or b == hand_i:
				pool += w
			else:
				acc[b] = acc.get(b, 0.0) + w
				if thumb.has(b):
					th_w += w
		if th_w > 0.5:
			acc[hand_i] = pool   # başparmağa sızmış işaret ağırlığı
		else:
			for f in 4:
				var q: float = share[v][f] * pool
				if q <= 0.0:
					continue
				var a1 := _ramp(t, jt[f][0], BLEND_KNUCKLE)
				var a2 := _ramp(t, jt[f][1], BLEND_JOINT)
				var a3 := _ramp(t, jt[f][2], BLEND_JOINT)
				for e: Array in [[hand_i, 1.0 - a1], [idx[f][0], a1 * (1.0 - a2)],
						[idx[f][1], a1 * a2 * (1.0 - a3)], [idx[f][2], a1 * a2 * a3]]:
					if e[1] > 0.0:
						acc[e[0]] = acc.get(e[0], 0.0) + q * e[1]
		var keys := acc.keys()
		keys.sort_custom(func(a: int, b: int) -> bool: return acc[a] > acc[b])
		keys.resize(mini(per, keys.size()))
		var total := 0.0
		for key: int in keys:
			total += acc[key]
		for s in per:
			bones[v * per + s] = keys[s] if s < keys.size() else 0
			weights[v * per + s] = acc[keys[s]] / total if s < keys.size() else 0.0
	arrays[Mesh.ARRAY_BONES] = bones
	arrays[Mesh.ARRAY_WEIGHTS] = weights
	print(hand, " parmaklar ayrıldı; uç oranları ", tip_t)
	return true


## Yapışık bölgede tek tük yanlış atanan köşeler diken yapmasın: payları komşularla ortala (serbest kısım sabit)
static func _smooth_share(share: Dictionary, found: Dictionary) -> void:
	var cur := {}
	for v: int in share:
		if found.id.has(v) and found.adj.has(found.id[v]):
			cur[found.id[v]] = share[v]
	for it in SMOOTH_STEPS:
		var next := {}
		for v: int in cur:
			if found.label.has(v):
				next[v] = cur[v]
				continue
			var acc: Array[float] = [0.0, 0.0, 0.0, 0.0]
			var n := 0
			for o: int in found.adj[v]:
				if cur.has(o):
					n += 1
					for f in 4:
						acc[f] += cur[o][f]
			for f in 4:
				acc[f] = cur[v][f] if n == 0 else 0.4 * cur[v][f] + 0.6 * acc[f] / n
			next[v] = acc
		cur = next
	for v: int in share:
		if found.id.has(v) and cur.has(found.id[v]):
			share[v] = cur[found.id[v]]


static func _ramp(t: float, at: float, width: float) -> float:
	return smoothstep(at - width, at + width, t)


## Uçtan bileğe inerken birleşen parçaların tepeleri; en geç birleşen 4 tepe = parmak uçları.
## {tips, id: köşe → kaynaklı köşe, adj, label: serbest parmak köşesi → uç sırası}
static func _find_tips(verts: PackedVector3Array, tris: PackedInt32Array, sel: Dictionary, wrist: Vector3,
		ax: Vector3, length: float) -> Dictionary:
	var weld := {}
	var id := {}
	for v: int in sel:
		var key := Vector3i(((verts[v] - wrist) / length * 20000.0).round())
		if not weld.has(key):
			weld[key] = v
		id[v] = weld[key]
	var adj := {}
	for i in range(0, tris.size(), 3):
		if not (sel.has(tris[i]) and sel.has(tris[i + 1]) and sel.has(tris[i + 2])):
			continue
		for e in 3:
			var a: int = id[tris[i + e]]
			var b: int = id[tris[i + (e + 1) % 3]]
			adj.get_or_add(a, {})[b] = true
			adj.get_or_add(b, {})[a] = true
	var h := {}
	for v: int in adj:
		h[v] = (verts[v] - wrist).dot(ax)
	var order := adj.keys()
	order.sort_custom(func(a: int, b: int) -> bool: return h[a] > h[b])
	var up := {}
	var life := {}
	var merges := []   # [alçak tepe, yüksek tepe, birleşme yüksekliği]
	var root := func(x: int) -> int:
		while up[x] != x:
			x = up[x]
		return x
	for v: int in order:
		up[v] = v
		life[v] = INF
		for n: int in adj[v]:
			if not up.has(n):
				continue
			var a: int = root.call(v)
			var b: int = root.call(n)
			if a == b:
				continue
			var low: int = a if h[a] < h[b] else b
			var high: int = b if low == a else a
			life[low] = h[low] - h[v]
			up[low] = high
			merges.append([low, high, h[v]])
	var peaks := life.keys()
	peaks.sort_custom(func(a: int, b: int) -> bool: return life[a] > life[b])
	var out: Array[Vector3] = []
	var top: Array[int] = []
	for p: int in peaks.slice(0, 4):
		if life[p] < length * 0.015:
			break
		top.append(p)
		var c := Vector3.ZERO
		var n := 0
		for v: int in h:
			if verts[v].distance_to(verts[p]) < length * 0.05:
				c += verts[v]
				n += 1
		c /= n
		out.append(c + ax * (h[p] - (c - wrist).dot(ax)))
	var label := {}
	for k in top.size():
		var level := -INF
		for m: Array in merges:
			if top.has(m[0]) and (m[0] == top[k] or m[1] == top[k]):
				level = maxf(level, m[2])
		var stack: Array[int] = [top[k]]
		while not stack.is_empty():
			var v: int = stack.pop_back()
			if label.has(v) or h[v] <= level:
				continue
			label[v] = k
			for o: int in adj[v]:
				stack.append(o)
	return {"tips": out, "id": id, "adj": adj, "label": label}
