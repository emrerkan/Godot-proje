## ProfileKit.gd — PROFİL ekranının (UpgradePage.gd) kodla çizilen parçaları: pahlı kart, ince bar, maç grafiği, ağaç düğümü/bağları.
## Sadece çizim; veri ve karar UpgradePage'de. Sınıf adı YOK (global class cache'e bağımlı olmasın) — kullanan preload eder.

extends RefCounted

const GOLD := Color(0.965, 0.741, 0.345)          # menü kartı kenarı (MenuCards3D altın kenarının 2D karşılığı)
const KILL_COLOR := Color(0.933, 0.949, 0.965)
const DEATH_COLOR := Color(0.412, 0.451, 0.498)
const IDLE_TEXT := Color(0.60, 0.65, 0.71)
## Ağaç düğümü durumları: açık yeşil / sırası gelen sarı / ödül hazır kehribar / kilitli kırmızı (kullanıcı kuralı)
const STATE_COLORS := {
	"owned": Color(0.45, 0.92, 0.60, 0.80), "open": Color(0.95, 0.81, 0.24),
	"ready": UITheme.ACCENT, "locked": Color(1.0, 0.34, 0.29, 0.55),
}


## Pahlı (kesik köşeli) cam kart. `cuts` = sol üst, sağ üst, sağ alt, sol alt pah boyu. `project` verilirse köşeler ondan geçer (eğik menü kartı).
class Plate extends Control:
	var cuts := Vector4(60, 8, 44, 8)
	var top_color := Color(0.067, 0.078, 0.094, 0.80)
	var bottom_color := Color(0.039, 0.047, 0.055, 0.88)
	var edge := Color(GOLD, 0.62)
	var tick_at := Vector2(72, 42)        # sol üstteki kısa altın çizgi
	var project := Callable()

	func _p(v: Vector2) -> Vector2:
		return project.call(v) if project.is_valid() else v

	func _draw() -> void:
		var s := size
		var raw := PackedVector2Array([
			Vector2(cuts.x, 0), Vector2(s.x - cuts.y, 0), Vector2(s.x, cuts.y), Vector2(s.x, s.y - cuts.z),
			Vector2(s.x - cuts.z, s.y), Vector2(cuts.w, s.y), Vector2(0, s.y - cuts.w), Vector2(0, cuts.x)])
		var pts := PackedVector2Array()
		var cols := PackedColorArray()
		for v in raw:
			pts.append(_p(v))
			cols.append(top_color.lerp(bottom_color, v.y / maxf(s.y, 1.0)))
		draw_polygon(pts, cols)
		var line := pts.duplicate()
		line.append(pts[0])
		line.append(pts[1])
		for g: Array in [[14.0, 0.03], [8.0, 0.05], [4.0, 0.09]]:   # kenardan sızan sıcak ışık
			draw_polyline(line, Color(edge, edge.a * float(g[1]) * 1.6), g[0], true)
		draw_polyline(line, edge, 2.0, true)
		var a := _p(tick_at + Vector2(0, 2))
		var b := _p(tick_at + Vector2(64, 2))
		draw_polyline_colors(PackedVector2Array([a, b]), PackedColorArray([Color(1.0, 0.88, 0.63), Color(0.94, 0.63, 0.19)]), 4.0, true)


## İnce ilerleme çizgisi; `next` = alınacak sıradaki parça (soluk)
class Bar extends Control:
	var fill := KILL_COLOR
	var back := Color(1, 1, 1, 0.16)
	var next := 0.0:
		set(v):
			next = v
			queue_redraw()
	var value := 0.0:
		set(v):
			value = v
			queue_redraw()
	var _tw: Tween

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func go(to: float, animate := true, from := -1.0) -> void:
		if _tw != null and _tw.is_valid():
			_tw.kill()
		if from >= 0.0:
			value = from
		if not animate or not is_inside_tree():
			value = to
			return
		_tw = create_tween()
		_tw.tween_property(self, "value", to, 0.45).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), back)
		if next > value:
			draw_rect(Rect2(0, 0, size.x * minf(next, 1.0), size.y), Color(1, 1, 1, 0.42))
		if value > 0.0:
			draw_rect(Rect2(0, 0, size.x * minf(value, 1.0), size.y), fill)


## Son maçlar: her maç için öldürme (üst) + ölüm (alt) aynı ölçekte, altında sonuç harfi. En eski solda.
class Recent extends Control:
	const BOX_H := 24.0
	const GAP := 5.0
	var matches: Array = []          # {kills, deaths, result, tip, letter} — en eski başta
	var progress := 1.0:
		set(v):
			progress = v
			queue_redraw()

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP

	func show_matches(list: Array, animate: bool) -> void:
		matches = list
		progress = 1.0
		if animate and is_inside_tree():
			progress = 0.0
			create_tween().tween_property(self, "progress", 1.0, 0.45).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		queue_redraw()

	func _step() -> float:
		return (size.x + GAP) / maxf(matches.size(), 8.0)

	func _get_tooltip(at: Vector2) -> String:
		var i := int(at.x / _step())
		return String(matches[i]["tip"]) if i >= 0 and i < matches.size() else ""

	func _draw() -> void:
		if matches.is_empty():
			return
		var top := 6
		for m: Dictionary in matches:
			top = maxi(top, maxi(int(m["kills"]), int(m["deaths"])))
		var area := size.y - BOX_H - 12.0
		var unit := area / float(top * 2) * progress
		var w := _step() - GAP
		for i in matches.size():
			var m: Dictionary = matches[i]
			var x := i * _step()
			var y := size.y - BOX_H - 6.0
			var dh := maxf(2.0, int(m["deaths"]) * unit)
			var kh := maxf(2.0, int(m["kills"]) * unit)
			draw_rect(Rect2(x, y - dh, w, dh), DEATH_COLOR)
			draw_rect(Rect2(x, y - dh - 5.0 - kh, w, kh), KILL_COLOR)
			var box := Rect2(x, size.y - BOX_H, w, BOX_H)
			var won: bool = m["result"] == "win"
			if won:
				draw_rect(box, Color.WHITE)
			else:
				draw_rect(box.grow(-0.5), Color(1, 1, 1, 0.50 if m["result"] == "loss" else 0.24), false, 1.0)
			var f := UITheme.font_bold
			var letter := String(m["letter"])
			var tw := f.get_string_size(letter, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
			draw_string(f, Vector2(x + (w - tw) * 0.5, size.y - 7.0), letter, HORIZONTAL_ALIGNMENT_LEFT, -1, 15,
				Color(0.05, 0.06, 0.07) if won else (UITheme.TEXT if m["result"] == "loss" else IDLE_TEXT))


## Ağaç düğümü: durum renkli çerçeve; seçiliyse içi açılır + köşe braketleri
class NodeButton extends Button:
	var state := "locked"
	var selected := false:
		set(v):
			selected = v
			queue_redraw()

	func _draw() -> void:
		var col: Color = STATE_COLORS[state]
		var hot := is_hovered() and state != "locked"
		draw_rect(Rect2(Vector2.ZERO, size), Color(1, 1, 1, 0.16) if selected else (Color(1, 1, 1, 0.07) if hot else Color(0, 0, 0, 0.28)))
		draw_rect(Rect2(Vector2.ONE, size - Vector2(2, 2)), col.lightened(0.2) if hot else col, false, 2.0)
		if not selected:
			return
		var r := Rect2(Vector2.ONE * -7.0, size + Vector2.ONE * 14.0)
		for c: Array in [[r.position, 1, 1], [Vector2(r.end.x, r.position.y), -1, 1], [Vector2(r.position.x, r.end.y), 1, -1], [r.end, -1, -1]]:
			draw_line(c[0], (c[0] as Vector2) + Vector2(15 * int(c[1]), 0), Color.WHITE, 2.0)
			draw_line(c[0], (c[0] as Vector2) + Vector2(0, 15 * int(c[2])), Color.WHITE, 2.0)


## Düğümler arası dirsekli bağlar: [başlangıç, bitiş, durum]
class Links extends Control:
	var lines: Array = []

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		for l: Array in lines:
			var a: Vector2 = l[0]
			var b: Vector2 = l[1]
			var col: Color = STATE_COLORS[l[2]]
			var mid := roundf((a.x + b.x) * 0.5)
			var pts := PackedVector2Array([a, Vector2(mid, a.y), Vector2(mid, b.y), b])
			for i in 3:
				if pts[i].is_equal_approx(pts[i + 1]):
					continue
				if l[2] == "locked":
					draw_dashed_line(pts[i], pts[i + 1], col, 2.0, 7.0)
				else:
					draw_line(pts[i], pts[i + 1], col, 2.0)
