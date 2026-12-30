## VoiceList.gd — HUD: şu an konuşanların listesi (dalga + ad), sohbet satırlarının hemen üstünde. Yalnız duyduğun kişiler + kendin.
## Yeri her kare sohbetin görünen üst kenarından alınır (ChatBox.visible_top).

extends VBoxContainer

const VOICE_WAVE := preload("res://scenes/ui/VoiceWave.gd")

var chat: ChatBox
var _shown: Array[int] = []


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", 4)


func _process(_delta: float) -> void:
	var now: Array[int] = NetworkManager.voice.get_speaking()
	if now != _shown:
		_shown = now
		_rebuild()
	if not _shown.is_empty():
		position = Vector2(chat.position.x + 20.0, chat.visible_top() - size.y - 6.0)


func _rebuild() -> void:
	for c in get_children():
		remove_child(c)
		c.queue_free()
	for pid in _shown:
		var row := HBoxContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_theme_constant_override("separation", 12)
		row.add_child(VOICE_WAVE.make(pid, 18.0))
		var lbl := UITheme.label(String(NetworkManager.players[pid].get("name", "?")), 22, UITheme.TEXT, UITheme.font_regular)
		lbl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED   # oyuncu adı
		lbl.add_theme_constant_override("outline_size", 7)
		lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
		row.add_child(lbl)
		add_child(row)
	reset_size()
