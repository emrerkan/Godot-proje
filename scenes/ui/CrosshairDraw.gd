## CrosshairDraw.gd — nişangah çizimi + ayar kaydı (statik; class_name yok, `preload` edilir).
## TEK KAYNAK: oyun içi Crosshair.gd, ayarlardaki CrosshairPreview.gd ve hazır şekil düğmeleri aynı çizimi kullanır.
## Ayarlar GameSettings'te "ch_*" anahtarlarında durur; `config()` bunları güvenli aralığa çekilmiş sözlüğe çevirir.
## Kurallar (kullanıcı onaylı örnek: UI-Design/nisangah_ayarlari.html): nişangah tamamen kaybolamaz (en az bir parça +
## opaklık ≥ %30); oyuncu rengi kırmızıya yakınsa mermi uyarısı BEYAZ olur; özel silah nişangahı bu ayarlardan etkilenmez.

extends RefCounted

const MAX_GAP := 117.0     # px, 1920×1080 tuval — saçılma en fazla bu kadar açar
const PARTS: Array[String] = ["ch_lines", "ch_dot", "ch_ring"]

## Hazır şekiller: yalnız biçimi değiştirir, renk/kontur/hareket korunur
const SHAPES := {
	"Klasik": {"ch_lines": true, "ch_top": true, "ch_len": 12.0, "ch_thick": 3.0, "ch_gap": 7.0, "ch_dot": true, "ch_dot_size": 2.5, "ch_ring": false},
	"Artı": {"ch_lines": true, "ch_top": true, "ch_len": 10.0, "ch_thick": 2.0, "ch_gap": 4.0, "ch_dot": false, "ch_ring": false},
	"T": {"ch_lines": true, "ch_top": false, "ch_len": 12.0, "ch_thick": 3.0, "ch_gap": 6.0, "ch_dot": true, "ch_dot_size": 2.0, "ch_ring": false},
	"Nokta": {"ch_lines": false, "ch_dot": true, "ch_dot_size": 4.0, "ch_ring": false},
	"Halka": {"ch_lines": false, "ch_dot": true, "ch_dot_size": 2.5, "ch_ring": true, "ch_ring_size": 16.0},
	"Dürbün": {"ch_lines": true, "ch_top": true, "ch_len": 8.0, "ch_thick": 2.0, "ch_gap": 18.0, "ch_dot": true, "ch_dot_size": 2.0, "ch_ring": true, "ch_ring_size": 18.0},
}

## Hazır renkler (serbest renk seçici yok — kullanıcı); ilki varsayılan kehribar
const COLORS: Array[Color] = [Color(1.0, 0.68, 0.25), Color("ffffff"), Color("fff133"), Color("b6ff3c"),
	Color("4dff5c"), Color("1fe0a8"), Color("33f0ff"), Color("4d8dff"), Color("b07cff"), Color("ff4fd8"),
	Color("ffa6c9"), Color("ff4238")]

## Sayısal ayarların aralığı: [en az, en çok, adım]
const RANGES := {
	"ch_len": [2.0, 40.0, 1.0], "ch_thick": [1.0, 8.0, 1.0], "ch_gap": [0.0, 40.0, 1.0],
	"ch_dot_size": [1.0, 8.0, 0.5], "ch_ring_size": [6.0, 50.0, 1.0],
	"ch_outline": [0.0, 4.0, 0.5], "ch_alpha": [0.3, 1.0, 0.05],
}

const HIT_INNER := 9.0         # px, merkezden çizgi başlangıcı
const HIT_LEN := 10.0
const HIT_KILL_SCALE := 1.68
const HIT_TIME := 0.25
const HIT_KILL_TIME := 0.55
const HIT_POP := 1.38          # belirirken ölçek 1.38 → 1.0


## Ayar sözlüğünden (GameSettings.get_all() veya pencere taslağı) "ch_*" anahtarlarını alır, sınırlar
static func config(values: Dictionary) -> Dictionary:
	var c := {}
	for k: String in values:
		if k.begins_with("ch_"):
			c[k] = values[k]
	for k: String in RANGES:
		c[k] = clampf(float(c[k]), RANGES[k][0], RANGES[k][1])
	if not (c["ch_lines"] or c["ch_dot"] or c["ch_ring"]):
		c["ch_dot"] = true
	return c


static func warn_color(user: Color) -> Color:
	var reddish := (user.h < 0.061 or user.h > 0.939) and user.s > 0.45 and user.v > 0.4
	return Color.WHITE if reddish else UITheme.DANGER


## gap = çizgilerin merkeze uzaklığı (saçılma + tepme dahil); halka da aynı miktarda açılır.
## reload < 0 → şarjör halkası yok. zoom: ayar ekranındaki büyütülmüş örnekler.
## NETLİK: ölçüler GERÇEK ekran pikseline yuvarlanıp piksel uzayında çizilir (arayüz ölçeği / pencere boyutu ne olursa olsun
## çizgi kenarları tam piksele oturur). Çizgiler kenar yumuşatmasız dikdörtgen, yalnız daireler yumuşatılır.
static func draw(ci: CanvasItem, center: Vector2, conf: Dictionary, gap: float, empty := false, critical := false, reload := -1.0, zoom := 1.0) -> void:
	var to_px := ci.get_viewport().get_final_transform() * ci.get_global_transform_with_canvas()
	var s := to_px.get_scale().x * zoom
	if s <= 0.001:
		return
	var a: float = conf["ch_alpha"]
	var user: Color = conf["ch_color"]
	var warn := Color(warn_color(user), a)
	var col := warn if empty else Color(user, a)
	var oc := Color(0, 0, 0, 0.75 * a)
	var lines: bool = conf["ch_lines"]
	var ring: bool = conf["ch_ring"]
	var dot: bool = conf["ch_dot"]
	var ow := 0.0
	if conf["ch_outline"] > 0.0:
		ow = maxf(1.0, roundf(float(conf["ch_outline"]) * s))
	var th := maxf(1.0, roundf(float(conf["ch_thick"]) * s))
	# Nokta çapı çizgi kalınlığıyla aynı teklik/çiftlikte: ikisi de aynı merkezde tam piksele oturur
	var dia := maxf(1.0, roundf(float(conf["ch_dot_size"]) * 2.0 * s))
	if lines and int(dia) % 2 != int(th) % 2:
		dia += 1.0
	var odd := int(th if lines else dia) % 2 == 1
	var c := (to_px * center).floor() + (Vector2(0.5, 0.5) if odd else Vector2.ZERO)
	var ring_r := roundf(ring_radius(conf, gap) * s)
	var ring_w := maxf(1.0, roundf(2.0 * s))
	var g := roundf(gap * s) + (0.5 if odd else 0.0)
	var ln := maxf(1.0, roundf(float(conf["ch_len"]) * s))
	var dirs: Array[Vector2] = []
	if lines:
		dirs = [Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]
		if conf["ch_top"]:
			dirs.append(Vector2.UP)

	ci.draw_set_transform_matrix(to_px.affine_inverse())
	# Önce tüm konturlar, sonra renkli parçalar (birinin konturu diğerinin rengini kesmesin)
	if ow > 0.0:
		if ring:
			_ring(ci, c, ring_r, ring_w + ow * 2.0, oc)
		for dir in dirs:
			ci.draw_rect(_bar(c, dir, g, ln, th).grow(ow), oc)
		if dot:
			_disc(ci, c, dia * 0.5 + ow, oc)
	var extent := 0.0
	if ring:
		_ring(ci, c, ring_r, ring_w, warn if critical and not lines else col)
		extent = ring_r
	for dir in dirs:
		ci.draw_rect(_bar(c, dir, g, ln, th), warn if critical and dir == Vector2.DOWN else col)
		extent = maxf(extent, g + ln)
	if dot:
		_disc(ci, c, dia * 0.5, warn if critical and not lines and not ring else col)
		extent = maxf(extent, dia * 0.5)
	if reload >= 0.0:
		var rr := extent + 10.0 * s
		_ring(ci, c, rr, 5.0 * s, Color(1, 1, 1, 0.12))
		if reload > 0.0:
			_ring(ci, c, rr, 5.0 * s, Color(user, 1.0), reload)
	ci.draw_set_transform_matrix(Transform2D.IDENTITY)


static func _bar(c: Vector2, dir: Vector2, g: float, ln: float, th: float) -> Rect2:
	var side := Vector2(absf(dir.y), absf(dir.x)) * th * 0.5
	return Rect2(c + dir * g - side, Vector2.ZERO).expand(c + dir * (g + ln) + side)


## Godot'nun yumuşatması kenarın dışına ~1 px ekler → o kadar ince verilir ki sonuç istenen kalınlıkta kalsın
static func _ring(ci: CanvasItem, c: Vector2, r: float, w: float, col: Color, part := 1.0) -> void:
	ci.draw_arc(c, r, -PI / 2.0, -PI / 2.0 + TAU * part, clampi(int(r * 3.0), 32, 160), col, maxf(w - 0.3, 0.8), true)


static func _disc(ci: CanvasItem, c: Vector2, r: float, col: Color) -> void:
	# Çok küçük daire yumuşatılınca soluk leke oluyor → köşeleri kırpılmış tam piksel kare (parçalar üst üste binmez)
	if r <= 3.5:
		var cut := 1.0 if r >= 2.0 else 0.0
		ci.draw_rect(Rect2(c.x - r, c.y - r + cut, r * 2.0, (r - cut) * 2.0), col)
		if cut > 0.0:
			ci.draw_rect(Rect2(c.x - r + cut, c.y - r, (r - cut) * 2.0, cut), col)
			ci.draw_rect(Rect2(c.x - r + cut, c.y + r - cut, (r - cut) * 2.0, cut), col)
		return
	ci.draw_circle(c, maxf(r - 0.4, 0.5), col, true, -1.0, true)


static func ring_radius(conf: Dictionary, gap: float) -> float:
	return float(conf["ch_ring_size"]) + gap - float(conf["ch_gap"])


## Halka açıksa isabet X'i halkanın dışına yakın başlasın
static func hit_extra(conf: Dictionary, gap: float) -> float:
	return maxf(0.0, ring_radius(conf, gap) - 5.0) if conf["ch_ring"] else 0.0


static func hit_duration(kill: bool) -> float:
	return HIT_KILL_TIME if kill else HIT_TIME


## İsabet işareti: merkez etrafında 4 çapraz çizgi (X, ortası boş). Normal beyaz, öldürme büyük + kırmızı.
## extra: nişangah merkezde daha geniş yer kaplıyorsa (halka / bıçak / özel silah) X dışarı itilir
static func draw_hit(ci: CanvasItem, c: Vector2, t: float, kill: bool, extra := 0.0) -> void:
	var k := clampf(t / hit_duration(kill), 0.0, 1.0)
	var s := lerpf(HIT_POP, 1.0, clampf(t / 0.06, 0.0, 1.0)) * (HIT_KILL_SCALE if kill else 1.0)
	var alpha := 1.0 - k * k
	var col := Color(UITheme.DANGER if kill else Color.WHITE, alpha)
	var oc := Color(0, 0, 0, 0.75 * alpha)
	var w := 4.4 if kill else 2.6
	for d: Vector2 in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
		var dn := d.normalized()
		var a := c + dn * (HIT_INNER * s + extra)
		var b := c + dn * ((HIT_INNER + HIT_LEN) * s + extra)
		ci.draw_line(a, b, oc, w + 4.0, true)
		ci.draw_line(a, b, col, w, true)
	# Öldürme anında nişangah etrafında hızla genişleyen kızıl darbe halkası (göz tam nişangahtayken hissettirir)
	if kill and t < 0.24:
		var ru := t / 0.24
		var re := 1.0 - (1.0 - ru) * (1.0 - ru)
		ci.draw_arc(c, lerpf(12.0, 38.0, re) + extra, 0.0, TAU, 28, Color(UITheme.DANGER, (1.0 - ru) * 0.85), 2.4, true)
