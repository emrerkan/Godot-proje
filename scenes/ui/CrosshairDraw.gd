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
## reload < 0 → şarjör halkası yok
static func draw(ci: CanvasItem, c: Vector2, conf: Dictionary, gap: float, empty := false, critical := false, reload := -1.0) -> void:
	var a: float = conf["ch_alpha"]
	var user: Color = conf["ch_color"]
	var warn := Color(warn_color(user), a)
	var col := warn if empty else Color(user, a)
	var oc := Color(0, 0, 0, 0.75 * a)
	var ow: float = conf["ch_outline"]
	var lines: bool = conf["ch_lines"]
	var ring: bool = conf["ch_ring"]
	var extent := 0.0
	if ring:
		var r := ring_radius(conf, gap)
		if ow > 0.0:
			ci.draw_arc(c, r, 0.0, TAU, 48, oc, 2.0 + ow * 2.0, true)
		ci.draw_arc(c, r, 0.0, TAU, 48, warn if critical and not lines else col, 2.0, true)
		extent = r
	if lines:
		var ln: float = conf["ch_len"]
		var th: float = conf["ch_thick"]
		for dir: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
			if dir == Vector2.UP and not conf["ch_top"]:
				continue
			var p := c + dir * gap
			var q := c + dir * (gap + ln)
			if ow > 0.0:
				ci.draw_line(p, q, oc, th + ow * 2.0, true)
			ci.draw_line(p, q, warn if critical and dir == Vector2.DOWN else col, th, true)
		extent = maxf(extent, gap + ln)
	if conf["ch_dot"]:
		var dr: float = conf["ch_dot_size"]
		if ow > 0.0:
			ci.draw_circle(c, dr + ow * 0.9, oc, true, -1.0, true)
		ci.draw_circle(c, dr, warn if critical and not lines and not ring else col, true, -1.0, true)
		extent = maxf(extent, dr)
	if reload >= 0.0:
		var rr := extent + 10.0
		ci.draw_arc(c, rr, 0.0, TAU, 40, Color(1, 1, 1, 0.12), 5.0, true)
		if reload > 0.0:
			ci.draw_arc(c, rr, -PI / 2.0, -PI / 2.0 + TAU * reload, 40, Color(user, 1.0), 5.0, true)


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
