## CrosshairPreview.gd — AYARLAR > NİŞANGAH önizlemesi: oyundan alınmış sahne resminin tam ortasında SABİT nişangah
## (kullanıcı: fareyle gezmesin, silaha/duruma göre değişmesin). Çizim CrosshairDraw; 1 birim = oyundaki 1 birim.

extends Control

const DRAW := preload("res://scenes/ui/CrosshairDraw.gd")
const BG_PATH := "res://assets/ui/crosshair_preview.jpg"
const FOCUS := Vector2(345, 210)     # resmin ortaya gelen noktası (aydınlık zemin, askerin yanı)
const MIN_ZOOM := 1.6

var conf: Dictionary = {}:
	set(v):
		conf = v
		queue_redraw()
var bg: Texture2D = null


func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if ResourceLoader.exists(BG_PATH):
		bg = load(BG_PATH)
	resized.connect(queue_redraw)


func _draw() -> void:
	var c := (size * 0.5).round()
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.022, 0.025))
	if bg != null:
		# Odak ortadayken resim kutunun her kenarını kaplasın
		var rest := bg.get_size() - FOCUS
		var z := maxf(MIN_ZOOM, maxf(maxf(c.x / FOCUS.x, c.y / FOCUS.y), maxf(c.x / rest.x, c.y / rest.y)))
		draw_texture_rect(bg, Rect2(c - FOCUS * z, bg.get_size() * z), false)
	if not conf.is_empty():
		DRAW.draw(self, c, conf, conf["ch_gap"])
	draw_rect(Rect2(Vector2.ZERO, size), UITheme.BORDER, false, 1.0)
