## IconSet.gd — Yükseltme ekranı için KODLA çizilen vektör ikonlar (emoji/Unicode glyph yerine).
## Kullanım: `const ICONS := preload("res://scenes/ui/IconSet.gd")` → `ICONS.make("health", 28, UITheme.TEXT)`.
## Tarifler docs/SANAT_KITABI.md §8.2'deki 24×24 birimlik ızgaradan: tek renk, düz uçlu çizgi, sivri köşe,
## "daire" yerine sekizgen, kapalı gövdelerde α 0.25 iç dolgu, küçük vurgu parçaları tam dolu.
## `color` değişince kendini yeniden çizer. Kimlikler: health, speed, damage, weapon, stamina, bomb, heal, sat, flash,
## smoke, trap, lock, check, invis, special, breaker, knife, dot, trophy, card, clock, bot, pvp, gift, star, boost,
## diamond, chat, chat_off, mic, mic_off, crown. Ölçek `custom_minimum_size`'dan (px/24) alınır.
## Sınıf adı YOK (global class cache'e bağımlı olmasın) — kullanan dosya preload eder.

extends Control

const GRID := 24.0
const FILL_ALPHA := 0.25
const HEART_STEPS := 36   # kalp eğrisi örnek sayısı

var icon_id: String = "":
	set(v):
		icon_id = v
		queue_redraw()

var color: Color = Color.WHITE:
	set(v):
		color = v
		queue_redraw()

var _s := 1.0          # birim → piksel
var _w := 1.5          # çizgi kalınlığı (px)


## PowerupManager.Type (0..9) → IconSet kimliği
static func power_icon_id(item_type: int) -> String:
	match item_type:
		0: return "bomb"
		1: return "heal"
		2, 3: return "sat"
		4: return "flash"
		5: return "smoke"
		6: return "trap"
		7: return "invis"
		8: return "special"
		9: return "breaker"
	return ""


## Verilen kimlikte, px×px boyutunda, tek renkli ikon üretir (fare olaylarını geçirir).
static func make(id: String, px: float, tint: Color) -> Control:
	var script := load("res://scenes/ui/IconSet.gd") as GDScript
	var ic: Control = script.new()
	ic.set("icon_id", id)
	ic.set("color", tint)
	ic.custom_minimum_size = Vector2(px, px)
	ic.size = Vector2(px, px)
	ic.pivot_offset = Vector2(px, px) * 0.5
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ic.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return ic


func _draw() -> void:
	var px := custom_minimum_size.x
	if px <= 0.0:
		return
	_s = px / GRID
	_w = maxf(1.5, 2.0 * _s)
	match icon_id:
		"health":
			# Yumuşak kalp (klasik kalp eğrisi) + içinden geçen nabız çizgisi
			var heart := PackedVector2Array()
			for i in HEART_STEPS:
				var t := TAU * float(i) / float(HEART_STEPS)
				var x := 16.0 * pow(sin(t), 3.0)
				var y := 13.0 * cos(t) - 5.0 * cos(2.0 * t) - 2.0 * cos(3.0 * t) - cos(4.0 * t)
				heart.append(Vector2(12.0 + x * 0.56, 11.2 - y * 0.56) * _s)
			draw_colored_polygon(heart, Color(color, color.a * FILL_ALPHA))
			heart.append(heart[0])
			draw_polyline(heart, color, _w, true)
			_poly([2, 12.5, 7.5, 12.5, 9, 9.5, 11.5, 16, 13.5, 7, 15.5, 12.5, 22, 12.5], false, false, 1.8)
		"speed":
			_poly([6, 5, 13, 12, 6, 19])
			_poly([12, 5, 19, 12, 12, 19])
		"damage":
			_poly([14.68, 5.53, 18.47, 9.32, 18.47, 14.68, 14.68, 18.47, 9.32, 18.47, 5.53, 14.68, 5.53, 9.32, 9.32, 5.53], true)
			_ln(12, 2, 12, 5.5)
			_ln(12, 18.5, 12, 22)
			_ln(2, 12, 5.5, 12)
			_ln(18.5, 12, 22, 12)
			_solid([11, 11, 13, 11, 13, 13, 11, 13])
		"weapon":
			# Yandan tüfek: dipçik → gövde → namlu, altta kavisli şarjör + kabza, üstte nişangâh
			_poly([1.5, 9.8, 6.5, 9, 7, 8.5, 17, 8.5, 17, 9.6, 22.5, 9.6, 22.5, 11, 17, 11, 16, 12.3,
				13, 12.3, 14.2, 17.2, 11.6, 17.8, 10.3, 12.3, 9.2, 12.3, 8.6, 16, 6.6, 16, 7, 12.3, 1.5, 14.2], true, true, 1.6)
			_solid([9.5, 6.8, 12, 6.8, 12, 8.5, 9.5, 8.5])
			_ln(17, 9.6, 17, 11)
		"stamina":
			_poly([14, 2, 5, 13.5, 11, 13.5, 10, 22, 19, 10.5, 13, 10.5], true, true)
		"bomb":
			_poly([14.87, 7.07, 18.93, 11.13, 18.93, 16.87, 14.87, 20.93, 9.13, 20.93, 5.07, 16.87, 5.07, 11.13, 9.13, 7.07], true, true)
			_poly([9.5, 7.07, 9.5, 4, 14.5, 4, 14.5, 7.07])
			_poly([14.5, 5, 20.5, 4.5, 20.5, 9])
			_ln(8, 14, 16, 14)
			_ln(12, 10.5, 12, 17.5)
		"heal":
			_poly([9, 3, 15, 3, 15, 9, 21, 9, 21, 15, 15, 15, 15, 21, 9, 21, 9, 15, 3, 15, 3, 9, 9, 9], true, true)
		"sat":
			_poly([9.5, 9.5, 14.5, 9.5, 14.5, 14.5, 9.5, 14.5], true, true)
			_poly([2, 8.5, 7, 8.5, 7, 15.5, 2, 15.5], true, true)
			_ln(4.5, 8.5, 4.5, 15.5)
			_poly([17, 8.5, 22, 8.5, 22, 15.5, 17, 15.5], true, true)
			_ln(19.5, 8.5, 19.5, 15.5)
			_ln(7, 12, 9.5, 12)
			_ln(14.5, 12, 17, 12)
			_ln(12, 9.5, 12, 5.5)
			_poly([9.5, 4.5, 12, 2.5, 14.5, 4.5])
		"flash":
			_poly([7, 9, 13, 9, 13, 21.5, 7, 21.5], true, true)
			_ln(7, 12, 13, 12)
			_poly([8.5, 9, 8.5, 6, 11.5, 6, 11.5, 9])
			_ln(17, 2, 17, 4.5)
			_ln(19.5, 7, 22, 7)
			_ln(20.8, 3.2, 19, 5)
			_ln(13.2, 3.2, 15, 5)
			_ln(20.8, 10.8, 19, 9)
		"smoke":
			_poly([5, 19, 3, 16, 4, 12.5, 7.5, 11, 8, 7.5, 11.5, 5, 15, 6, 16.5, 9, 19.5, 9.5, 21.5, 13, 21, 17, 19, 19], true, true)
			_ln(7, 21.5, 12, 21.5)
			_ln(14, 21.5, 18, 21.5)
		"trap":
			_poly([3, 17, 21, 17, 21, 20.5, 3, 20.5], true, true)
			_poly([3, 17, 4, 8, 6.5, 12.5, 8, 5, 10, 12, 12, 17])
			_poly([21, 17, 20, 8, 17.5, 12.5, 16, 5, 14, 12, 12, 17])
		"lock":
			_poly([5, 10.5, 19, 10.5, 19, 21, 5, 21], true, true)
			_poly([8, 10.5, 8, 6.5, 10, 3.5, 14, 3.5, 16, 6.5, 16, 10.5])
			_solid([11, 14, 13, 14, 13, 16, 11, 16])
			_ln(12, 16, 12, 18.5)
		"check":
			_poly([4, 12.5, 9.5, 18, 20, 6.5], false, false, 2.5)
		"invis":
			# Hayalet göz: pahlı göz çerçevesi + merkez elmas + diyagonal görünmezlik kesimi
			_poly([2, 12, 6.5, 6.5, 17.5, 6.5, 22, 12, 17.5, 17.5, 6.5, 17.5], true, true)
			_poly([12, 9, 15, 12, 12, 15, 9, 12], true, false, 1.8)
			_ln(4, 20, 20, 4)
		"special":
			# Tek-atış özel silah: dış sekizgen halka + 4 uzun keskin çentik + dolu çekirdek (Crosshair ile aynı dil)
			_poly([14.68, 5.53, 18.47, 9.32, 18.47, 14.68, 14.68, 18.47, 9.32, 18.47, 5.53, 14.68, 5.53, 9.32, 9.32, 5.53], true, true)
			_ln(12, 1.5, 12, 6.5)
			_ln(12, 17.5, 12, 22.5)
			_ln(1.5, 12, 6.5, 12)
			_ln(17.5, 12, 22.5, 12)
			_solid([10.5, 10.5, 13.5, 10.5, 13.5, 13.5, 10.5, 13.5])
		"breaker":
			# Tuzak çözücü: kesilen çene halkası + diyagonal kırma çizgisi
			_poly([14.87, 5.07, 18.93, 9.13, 18.93, 14.87, 14.87, 18.93, 9.13, 18.93, 5.07, 14.87, 5.07, 9.13, 9.13, 5.07], true, true)
			_ln(6.5, 17.5, 17.5, 6.5)
			_poly([3, 12, 7.5, 12])
			_poly([16.5, 12, 21, 12])
		"knife":
			# Diyagonal taktik bıçak: sivri ağız + siper + kabza
			_poly([20.5, 3.5, 17.5, 10.5, 11.5, 16.5, 8.5, 13.5, 14.5, 7.5], true, true, 1.8)
			_ln(6.5, 11.5, 13.5, 18.5)
			_poly([9, 16, 5.5, 19.5, 3.5, 17.5, 7, 14], true, false, 1.8)
		"dot":
			# Minimal taktik nokta: yumuşak dış hale + keskin dolu merkez daire
			draw_circle(Vector2(12, 12) * _s, 8.5 * _s, Color(color, color.a * 0.22), true, -1.0, true)
			draw_circle(Vector2(12, 12) * _s, 4.8 * _s, color, true, -1.0, true)
		"trophy":
			_poly([7, 4, 17, 4, 16, 11.5, 13.5, 14.5, 10.5, 14.5, 8, 11.5], true, true)
			_poly([7.5, 5.5, 3.5, 5.5, 3.5, 9.5, 7.8, 11])
			_poly([16.5, 5.5, 20.5, 5.5, 20.5, 9.5, 16.2, 11])
			_ln(12, 14.5, 12, 18.5)
			_poly([7, 18.5, 17, 18.5, 18.5, 21, 5.5, 21], true, true)
		"card":
			_poly([4.5, 3, 15.5, 3, 19.5, 7, 19.5, 21, 4.5, 21], true, true)
			_solid([7.5, 7, 11.5, 7, 11.5, 10, 7.5, 10])
			_ln(7.5, 13.5, 16.5, 13.5)
			_ln(7.5, 17, 14, 17)
		"clock":
			_poly([15.06, 5.61, 19.39, 9.94, 19.39, 16.06, 15.06, 20.39, 8.94, 20.39, 4.61, 16.06, 4.61, 9.94, 8.94, 5.61], true, true)
			_ln(10, 3, 14, 3)
			_ln(12, 3, 12, 5.61)
			_poly([12, 8.5, 12, 13, 16, 13])
			_solid([11, 12, 13, 12, 13, 14, 11, 14])
		"bot":
			_poly([6, 7, 18, 7, 20, 9, 20, 18.5, 18, 20.5, 6, 20.5, 4, 18.5, 4, 9], true, true)
			_ln(12, 7, 12, 4)
			_solid([10.8, 2.5, 13.2, 2.5, 13.2, 4.5, 10.8, 4.5])
			_ln(2, 12, 4, 12)
			_ln(20, 12, 22, 12)
			_solid([7.5, 11.5, 10, 11.5, 10, 14, 7.5, 14])
			_solid([14, 11.5, 16.5, 11.5, 16.5, 14, 14, 14])
			_ln(8.5, 17, 15.5, 17)
		"pvp":
			_ln(4.5, 19.5, 19.5, 4.5)
			_ln(19.5, 19.5, 4.5, 4.5)
			_ln(6, 14, 10, 18)
			_ln(18, 14, 14, 18)
			_solid([12, 10.2, 13.8, 12, 12, 13.8, 10.2, 12])
		"gift":
			_poly([4, 10, 20, 10, 20, 20.5, 4, 20.5], true, true)
			_poly([3, 6, 21, 6, 21, 10, 3, 10], true, true)
			_poly([8.5, 6, 9.5, 3.5, 14.5, 3.5, 15.5, 6])
			_ln(8.5, 10, 8.5, 20.5)
			_ln(15.5, 10, 15.5, 20.5)
			_solid([10.5, 9, 13.5, 9, 13.5, 13, 10.5, 13])
		"star":
			_poly([12, 3, 14.35, 9.36, 21.13, 9.63, 15.8, 13.84, 17.64, 20.37, 12, 16.6, 6.36, 20.37, 8.2, 13.84, 2.87, 9.63, 9.65, 9.36], true, true)
		"boost":
			_poly([5, 10.5, 12, 3.5, 19, 10.5])
			_poly([5, 16.5, 12, 9.5, 19, 16.5])
			_solid([6, 19.5, 18, 19.5, 18, 21.5, 6, 21.5])
		"chat":
			_poly([4, 5, 20, 5, 20, 16, 11, 16, 7, 20, 7, 16, 4, 16], true, true)
			_ln(8, 9, 16, 9)
			_ln(8, 12, 13, 12)
		"chat_off":
			_poly([4, 5, 20, 5, 20, 16, 11, 16, 7, 20, 7, 16, 4, 16], true, true)
			_ln(3, 21, 21, 3)
		"mic", "mic_off":
			_poly([9, 3, 15, 3, 15, 13, 9, 13], true, true)
			_poly([5, 11, 5, 14, 8, 17, 16, 17, 19, 14, 19, 11])
			_ln(12, 17, 12, 21)
			_ln(8, 21, 16, 21)
			if icon_id == "mic_off":
				_ln(3, 21, 21, 3)
		"crown":
			# Oda sahibi: küçük boyda okunsun diye tam dolu, altta ayrı taban şeridi
			_solid([2.5, 6, 7.5, 10.5, 12, 3.5, 16.5, 10.5, 21.5, 6, 19.5, 16.5, 4.5, 16.5])
			_solid([4.5, 18.5, 19.5, 18.5, 19.5, 21, 4.5, 21])
		"diamond":
			_solid([12, 4, 20, 12, 12, 20, 4, 12])


## Düz sayı listesi (x, y, x, y …) birim → piksel noktaları
func _pts(flat: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in range(0, flat.size() - 1, 2):
		out.append(Vector2(float(flat[i]), float(flat[i + 1])) * _s)
	return out


## Çokgen/çoklu çizgi: önce (istenirse) α 0.25 dolgu, sonra kontur. Kapalıysa ilk nokta sona eklenir.
func _poly(flat: Array, closed: bool = false, fill: bool = false, width_units: float = 2.0) -> void:
	var pts := _pts(flat)
	if pts.size() < 2:
		return
	if fill and pts.size() >= 3:
		draw_colored_polygon(pts, Color(color, color.a * FILL_ALPHA))
	if closed:
		pts.append(pts[0])
	draw_polyline(pts, color, maxf(1.5, width_units * _s), true)


func _ln(x1: float, y1: float, x2: float, y2: float) -> void:
	draw_line(Vector2(x1, y1) * _s, Vector2(x2, y2) * _s, color, _w, true)


## Küçük tam dolu vurgu parçası
func _solid(flat: Array) -> void:
	var pts := _pts(flat)
	if pts.size() >= 3:
		draw_colored_polygon(pts, color)
