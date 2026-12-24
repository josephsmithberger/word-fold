extends MarginContainer

const BASE_MARGIN := 16

@export var keep_near_board: bool = false


func _ready() -> void:
	resized.connect(_apply_insets)
	_apply_insets()


func _apply_insets() -> void:
	var left: int = BASE_MARGIN
	var top: int = BASE_MARGIN
	var right: int = BASE_MARGIN
	var bottom: int = BASE_MARGIN

	if keep_near_board:
		var extra := maxi(0, floori((size.y - size.x - 230.0) * 0.5))
		top += extra
		bottom += extra

	var os_name: String = OS.get_name()
	if os_name == "iOS" or os_name == "Android":
		var safe: Rect2i = DisplayServer.get_display_safe_area()
		var win_size: Vector2i = DisplayServer.window_get_size()
		if safe.size.x > 0 and safe.size.y > 0 and win_size.x > 0 and win_size.y > 0:
			var scale_x: float = size.x / float(win_size.x)
			var scale_y: float = size.y / float(win_size.y)
			left += maxi(0, int(safe.position.x * scale_x))
			top += maxi(0, int(safe.position.y * scale_y))
			right += maxi(0, int((win_size.x - safe.end.x) * scale_x))
			bottom += maxi(0, int((win_size.y - safe.end.y) * scale_y))

	add_theme_constant_override("margin_left", left)
	add_theme_constant_override("margin_top", top)
	add_theme_constant_override("margin_right", right)
	add_theme_constant_override("margin_bottom", bottom)
