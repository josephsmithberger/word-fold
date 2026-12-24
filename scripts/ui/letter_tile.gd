class_name LetterTile
extends PanelContainer

@onready var _letter: Label = $Margin/LetterLabel
var _selected: bool
var _bounce: Tween


func show_face(letter: String, folded: bool) -> void:
	_letter.text = "Qu" if letter.to_lower() == "qu" else letter.to_upper()
	set_visual_state(false, false, false, folded)


func set_letter_font_size(font_size: int) -> void:
	_letter.add_theme_font_size_override("font_size", font_size)


func set_visual_state(in_path: bool, last: bool, cursor: bool, folded: bool) -> void:
	var ink := Color("#ffd490") if folded else Color.WHITE
	if in_path:
		ink = Color("#95f4df") if last else Color("#b7e9ff")
	elif cursor:
		ink = Color("#ffee91")
	_letter.self_modulate = ink
	self_modulate = ink
	if in_path and not _selected:
		if _bounce:
			_bounce.kill()
		_letter.pivot_offset = _letter.size * 0.5
		_letter.scale = Vector2.ONE * 0.8
		_bounce = create_tween()
		_bounce.tween_property(_letter, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_selected = in_path
