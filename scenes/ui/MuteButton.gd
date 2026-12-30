## MuteButton.gd — bir oyuncunun yazısını (balon) ya da sesini (mikrofon) susturan küçük düğme (Scoreboard, LobbyTeamCard, Lobby).
## Durumu MuteList'ten okur ve orası değişince kendini tazeler → çevresi yeniden kurulmaz (hover sesi tekrar çalmaz, tıklama kaçmaz).
## Kullanım: `MUTE_BUTTON.make(pid, Vector2(36, 28), 22, "voice")` (varsayılan "text"). Sınıf adı YOK — kullanan preload eder.

extends Button

const MUTES := preload("res://scenes/settings/MuteList.gd")
const ICONS := preload("res://scenes/ui/IconSet.gd")

var _pid := 0
var _kind := "text"
var _icon: Control
var _muted := false


static func make(pid: int, box: Vector2, icon_px: float, kind := "text") -> Button:
	var b: Button = (load("res://scenes/ui/MuteButton.gd") as GDScript).new()
	b.set("_kind", kind)
	b.call("_setup", pid, box, icon_px)
	return b


func _setup(pid: int, box: Vector2, icon_px: float) -> void:
	_pid = pid
	custom_minimum_size = box
	size = box
	focus_mode = Control.FOCUS_NONE
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_icon = ICONS.make("chat" if _kind == "text" else "mic", icon_px, UITheme.TEXT_DIM)
	add_child(_icon)
	_icon.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_KEEP_SIZE)
	mouse_entered.connect(_tint.bind(true))
	mouse_exited.connect(_tint.bind(false))
	pressed.connect(func() -> void: MUTES.set_muted(_kind, _pid, not _muted))
	MUTES.events().changed.connect(_refresh)
	_refresh()


func _refresh() -> void:
	_muted = MUTES.is_muted(_kind, _pid)
	var text := _kind == "text"
	if _muted:
		tooltip_text = "Yazısını aç" if text else "Sesini aç"
	else:
		tooltip_text = "Yazısını sustur" if text else "Sesini sustur"
	_icon.set("icon_id", ("chat" if text else "mic") + ("_off" if _muted else ""))
	var line := UITheme.DANGER if _muted else Color.TRANSPARENT
	add_theme_stylebox_override("normal", UITheme.style(Color(0, 0, 0, 0.25 if _muted else 0.0), 3, line, 1, 0, 0))
	add_theme_stylebox_override("hover", UITheme.style(Color(1, 1, 1, 0.18), 3, line if _muted else Color(1, 1, 1, 0.9), 1, 0, 0))
	add_theme_stylebox_override("pressed", UITheme.style(Color(1, 1, 1, 0.1), 3, line if _muted else Color(1, 1, 1, 0.9), 1, 0, 0))
	_tint(is_hovered())


func _tint(hover: bool) -> void:
	_icon.set("color", UITheme.DANGER if _muted else (Color.WHITE if hover else UITheme.TEXT_DIM))
