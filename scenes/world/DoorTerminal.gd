## DoorTerminal.gd — çıkış noktasındaki kart okuyuculu taşınabilir terminal (yalnız görsel, kodla kurulur).
## Door.gd _init'te ekler → ProximityReveal mesh/yazılarını çıkışla birlikte gösterir/gizler. Bu yüzden takılan kartlar
## mesh'in değil TUTUCU düğümün görünürlüğüyle açılır (mesh.visible ProximityReveal'in).
## Çarpışması BİLEREK yok: görünmeyen çıkışın yeri çarparak anlaşılmasın.
## Zaman çizelgesi (cards_time / filled_at) Player animasyonu, TerminalHands ve HUD ile ortaktır.

extends Node3D

const FIRST_CARD_TIME := 1.0     # diz çökme + ilk kart
const NEXT_CARD_TIME := 0.6      # sonraki her kart
const INSERT_AT := 0.9           # kart hareketinin bu oranında kart yuvaya oturur
const STAND_DIST := 0.9          # oyuncunun terminale uzaklığı (m)
const SLOT_GAP := 0.29
const CARD_COLOR := Color(0.95, 0.78, 0.3)
const YAW_SPEED := 9.0

var _slots := 1
var _cards: Array[Node3D] = []
var _leds: Array[MeshInstance3D] = []
var _title: Label3D
var _value: Label3D
var _bar_fill: Node3D
var _screen_mat: StandardMaterial3D
var _bar_mat: StandardMaterial3D
var _bar_back_mat: StandardMaterial3D
var _led_on: StandardMaterial3D
var _led_off: StandardMaterial3D
var _shown_key := -1


## Kart takma bölümünün süresi (kilit süresinin İÇİNDE)
static func cards_time(total: int) -> float:
	return FIRST_CARD_TIME + NEXT_CARD_TIME * maxi(total - 1, 0)


static func card_start(i: int) -> float:
	return 0.0 if i <= 0 else FIRST_CARD_TIME + NEXT_CARD_TIME * (i - 1)


static func card_duration(i: int) -> float:
	return FIRST_CARD_TIME if i <= 0 else NEXT_CARD_TIME


static func filled_at(t: float, total: int) -> int:
	var n := 0
	for i in total:
		if t >= card_start(i) + card_duration(i) * INSERT_AT:
			n += 1
	return n


## Elde/yuvada görünen kart (TerminalHands de kullanır)
static func build_card() -> MeshInstance3D:
	var card := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.16, 0.2, 0.012)
	card.mesh = bm
	var m := _lit(CARD_COLOR, 0.35, 0.1)
	m.emission_enabled = true
	m.emission = CARD_COLOR
	m.emission_energy_multiplier = 0.35
	card.material_override = m
	card.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return card


static func _lit(c: Color, rough: float, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	return m


static func _flat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = c
	return m


func build(slot_count: int) -> void:
	_slots = maxi(slot_count, 1)
	var lid := Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-28.0)), Vector3(0, 0.23, -0.33))
	var shell: Array = []
	var dark: Array = []
	var steel: Array = []
	var keys: Array = []
	# Gövde
	_add(shell, Vector3(1.1, 0.2, 0.68), Vector3(0, 0.12, 0))
	for x: float in [-0.36, 0.0, 0.36]:
		_add(shell, Vector3(0.05, 0.16, 0.02), Vector3(x, 0.11, 0.35))
	for x: float in [-0.53, 0.53]:
		for z: float in [-0.32, 0.32]:
			_add(dark, Vector3(0.09, 0.24, 0.09), Vector3(x, 0.12, z))
	for x: float in [-0.2, 0.2]:
		_add(steel, Vector3(0.09, 0.07, 0.025), Vector3(x, 0.17, 0.355))
	_add(dark, Vector3(1.0, 0.02, 0.58), Vector3(0, 0.226, 0))
	for r in 3:
		for c in 9:
			_add(keys, Vector3(0.05, 0.018, 0.045), Vector3(-0.25 + c * 0.0625, 0.243, -0.2 + r * 0.06))
	# Kapak + anten
	_add(shell, Vector3(1.1, 0.6, 0.07), Vector3(0, 0.3, -0.035), lid)
	_add(dark, Vector3(0.96, 0.48, 0.02), Vector3(0, 0.31, 0.005), lid)
	_add(dark, Vector3(0.018, 0.6, 0.018), Vector3(0.58, 0.45, -0.25))
	# Kart yuvaları
	_led_on = _flat(UITheme.ACCENT)
	_led_off = _lit(Color(0.14, 0.16, 0.16), 0.4, 0.0)
	for i in _slots:
		var x := slot_x(i)
		_add(steel, Vector3(0.23, 0.05, 0.11), Vector3(x, 0.255, 0.1))
		_add(dark, Vector3(0.18, 0.012, 0.03), Vector3(x, 0.279, 0.1))
		_leds.append(_box(self, Vector3(0.18, 0.018, 0.03), Vector3(x, 0.245, 0.21), _led_off))
		var holder := Node3D.new()
		holder.position = Vector3(x, 0.36, 0.1)
		holder.visible = false
		holder.add_child(build_card())
		add_child(holder)
		_cards.append(holder)
	_merge(shell, _lit(Color(0.17, 0.20, 0.16), 0.7, 0.0))
	_merge(dark, _lit(Color(0.05, 0.055, 0.06), 0.5, 0.3))
	_merge(steel, _lit(Color(0.42, 0.44, 0.46), 0.35, 0.8))
	_merge(keys, _lit(Color(0.2, 0.22, 0.23), 0.7, 0.0))
	# Ekran
	var screen := Node3D.new()
	screen.transform = lid
	add_child(screen)
	_screen_mat = _flat(Color.BLACK)
	_bar_back_mat = _flat(Color.BLACK)
	_bar_mat = _flat(Color.WHITE)
	_box(screen, Vector3(0.88, 0.4, 0.01), Vector3(0, 0.31, 0.015), _screen_mat)
	_box(screen, Vector3(0.76, 0.05, 0.004), Vector3(0, 0.18, 0.022), _bar_back_mat)
	_bar_fill = Node3D.new()
	_bar_fill.position = Vector3(-0.38, 0.18, 0.025)
	screen.add_child(_bar_fill)
	_box(_bar_fill, Vector3(0.76, 0.05, 0.004), Vector3(0.38, 0, 0), _bar_mat)
	_title = _text(screen, Vector3(0, 0.44, 0.026), 82)
	_value = _text(screen, Vector3(0, 0.31, 0.026), 120)
	show_state(0.0, 0.0)


func slot_x(i: int) -> float:
	return (i - (_slots - 1) * 0.5) * SLOT_GAP


## Kartı takarken bileğin dünyadaki yeri: yuvanın üstü, oyuncuya doğru
func hand_target(i: int) -> Vector3:
	return global_transform * Vector3(slot_x(i) + 0.03, 0.56, 0.27)


## t: işlemin geçen süresi (sn, 0 = kimse çalışmıyor), ratio: ekrandaki yüzde
func show_state(t: float, ratio: float) -> void:
	var filled := filled_at(t, _slots) if t > 0.0 else 0
	var working := t > 0.0 and filled >= _slots
	var pct := int(clampf(ratio, 0.0, 1.0) * 100.0) if working else 0
	var key := (1000 if t > 0.0 else 0) + filled * 200 + pct
	if key == _shown_key:
		return
	_shown_key = key
	var col := UITheme.ACCENT
	_screen_mat.albedo_color = Color(col.r * 0.10, col.g * 0.10, col.b * 0.10)
	_bar_back_mat.albedo_color = Color(col.r * 0.28, col.g * 0.28, col.b * 0.28)
	_bar_mat.albedo_color = col
	_title.text = "KARTI OKUT" if t <= 0.0 else ("KİLİT AÇILIYOR" if working else "KART OKUNUYOR")
	_value.text = "%%%d" % pct if working else "%d / %d" % [filled, _slots]
	for l: Label3D in [_title, _value]:
		l.modulate = Color(col, l.modulate.a)   # alfa ProximityReveal'in
	_bar_fill.visible = pct > 0
	_bar_fill.scale.x = maxf(pct / 100.0, 0.001)
	for i in _slots:
		_cards[i].visible = i < filled
		_leds[i].material_override = _led_on if i < filled else _led_off


## Ekran çalışana dönük dursun; kimse yokken kameraya (+Z) bakar
func turn_to(world_pos: Vector3, delta: float) -> void:
	var want := 0.0
	if world_pos.is_finite():
		var d := world_pos - global_position
		if Vector2(d.x, d.z).length() > 0.2:
			want = atan2(d.x, d.z)
	if absf(angle_difference(rotation.y, want)) > 0.002:
		rotation.y = lerp_angle(rotation.y, want, 1.0 - exp(-YAW_SPEED * delta))


func _add(list: Array, size: Vector3, pos: Vector3, base := Transform3D.IDENTITY) -> void:
	list.append([size, base * Transform3D(Basis.IDENTITY, pos)])


## Aynı malzemeli kutular tek mesh (çizim çağrısı az olsun)
func _merge(parts: Array, material: Material) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for p: Array in parts:
		var bm := BoxMesh.new()
		bm.size = p[0]
		st.append_from(bm, 0, p[1])
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = material
	add_child(mi)


func _box(parent: Node3D, size: Vector3, pos: Vector3, material: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = material
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _text(parent: Node3D, pos: Vector3, font_px: int) -> Label3D:
	var l := Label3D.new()
	l.font_size = font_px
	l.pixel_size = 0.001
	l.outline_size = 0
	l.position = pos
	parent.add_child(l)
	return l
