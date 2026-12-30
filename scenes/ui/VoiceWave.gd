## VoiceWave.gd — konuşan oyuncunun yanındaki üç çubuklu dalga (Scoreboard, LobbyTeamCard, Lobby, VoiceList).
## Konuşma bitince çizilmez ama yerini korur (yazılar kaymaz). Sınıf adı YOK — kullanan preload eder: `VOICE_WAVE.make(pid, 18)`.

extends Control

var _pid := 0
var _t := 0.0
var _on := false


static func make(pid: int, height: float) -> Control:
	var w: Control = (load("res://scenes/ui/VoiceWave.gd") as GDScript).new()
	w.set("_pid", pid)
	w.custom_minimum_size = Vector2(height * 0.84, height)
	w.size = w.custom_minimum_size
	w.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	w.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return w


func _process(delta: float) -> void:
	var on: bool = NetworkManager.voice.is_speaking(_pid)
	_t += delta
	if on or _on:
		queue_redraw()
	_on = on


func _draw() -> void:
	if not _on:
		return
	var lv := 0.45 + 0.55 * float(NetworkManager.voice.get_level(_pid))
	var bw := size.y / 6.0
	for i in 3:
		var h := size.y * lv * (0.45 + 0.55 * absf(sin(_t * 8.0 + i * 1.7)))
		draw_rect(Rect2(i * bw * 2.0, (size.y - h) * 0.5, bw, h), Color.WHITE)
