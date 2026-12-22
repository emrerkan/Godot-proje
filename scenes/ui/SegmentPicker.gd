extends HBoxContainer
## Yan yana düğmelerle tek seçim (açılır liste yerine; seçili = beyaz). OptionButton ile aynı adlar:
## add_item / select / selected / item_count / set_item_disabled / disabled / item_selected.
## Metinler ham Türkçe anahtar verilir, Button kendisi çevirir.

signal item_selected(index: int)

const HEIGHT := 50.0

var selected := -1
var item_count: int:
	get: return _buttons.size()
var disabled := false:
	set(value):
		disabled = value
		_refresh()

var _buttons: Array[Button] = []
var _item_disabled: Array[bool] = []


func _init() -> void:
	add_theme_constant_override("separation", 10)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL


func add_item(text: String) -> void:
	var idx := _buttons.size()
	var b := Button.new()
	b.text = text
	b.toggle_mode = true
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size.y = HEIGHT
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_font_size_override("font_size", 19)
	for n: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var sb := UITheme.theme.get_stylebox(n, "Button").duplicate() as StyleBox
		sb.content_margin_left = 6
		sb.content_margin_right = 6
		sb.content_margin_top = 4
		sb.content_margin_bottom = 4
		b.add_theme_stylebox_override(n, sb)
	b.pressed.connect(func() -> void:
		var changed := selected != idx
		select(idx)
		if changed:
			item_selected.emit(idx))
	add_child(b)
	_buttons.append(b)
	_item_disabled.append(false)
	if selected < 0:
		selected = 0
	_refresh()


## Sinyal göndermez (OptionButton.select gibi)
func select(index: int) -> void:
	selected = index
	_refresh()


func set_item_disabled(index: int, value: bool) -> void:
	_item_disabled[index] = value
	_refresh()


func _refresh() -> void:
	for i in _buttons.size():
		var b := _buttons[i]
		b.set_pressed_no_signal(i == selected)
		# Salt okunur pencerede seçili olan okunaklı (beyaz) kalsın → o düğme kapatılmaz, tıklaması yok sayılır
		b.disabled = (disabled and i != selected) or _item_disabled[i]
		b.mouse_filter = Control.MOUSE_FILTER_IGNORE if disabled else Control.MOUSE_FILTER_STOP
