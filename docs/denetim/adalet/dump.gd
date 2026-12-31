extends SceneTree
var map_id := ""
var out_path := ""
var frames := 0
var started := false

func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	map_id = a[1]
	out_path = a[2]
	call_deferred("_start")

func _start() -> void:
	var nm = root.get_node("NetworkManager")
	nm.room_settings["map"] = map_id
	var scene = load("res://scenes/world/ImportedMap.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	started = true

func _process(_d: float) -> bool:
	if not started:
		return false
	frames += 1
	var s = current_scene
	if s == null or not s.is_map_ready:
		if frames > 20000:
			print("TIMEOUT")
			return true
		return false
	_dump(s)
	return true

func _pts(s: Node, g: String) -> Array:
	var r: Node = s.get_node_or_null(g)
	if r == null:
		r = s.find_child(g, true, false)
	var out := []
	if r:
		for c in r.get_children():
			if c is Node3D:
				var p: Vector3 = c.global_position
				out.append([p.x, p.y, p.z, String(c.name)])
	return out

func _dump(s: Node) -> void:
	var g: Dictionary = s.get_nav_grid()
	var tm = root.get_node("TeamManager")
	var spawns := []
	for t in 4:
		var l := []
		for p in tm.spawn_points.get(t, []):
			l.append([p.x, p.y, p.z])
		spawns.append(l)
	var hs := []
	for h in g["heights"]:
		hs.append(-999.0 if is_nan(h) else snappedf(h, 0.01))
	var o: Vector2 = g["origin"]
	var d := {"map": map_id, "w": g["width"], "h": g["height"], "cell": g["cell"], "origin": [o.x, o.y],
		"wall": Array(g["wall"]), "heights": hs, "nav_block": Array(s._nav_block), "scanwall": Array(s._wall),
		"spawns": spawns, "cards": _pts(s, "CardPoints"), "doors": _pts(s, "DoorPoints")}
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	f.store_string(JSON.stringify(d))
	f.close()
	print("OK ", map_id, " frames=", frames)
