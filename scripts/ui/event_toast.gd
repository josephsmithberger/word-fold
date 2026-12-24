class_name EventToast
extends VBoxContainer

const MAX_TOASTS := 3
const FONT := preload("res://assets/fonts/Fredoka-SemiBold.ttf")


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", 6)
	alignment = BoxContainer.ALIGNMENT_BEGIN


func show_event(text: String, accent: Color = Color.WHITE, duration: float = 2.4) -> void:
	Sfx.play(Sfx.TAP, -14, 0.75)
	while get_child_count() >= MAX_TOASTS:
		var oldest := get_child(0) as Control
		remove_child(oldest)
		oldest.queue_free()

	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER

	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_top", 6)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_bottom", 6)
	panel.add_child(margin)

	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_override("font", FONT)
	label.add_theme_font_size_override("font_size", 18)
	label.text = text
	label.modulate = accent
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	margin.add_child(label)

	panel.modulate.a = 0.0
	panel.scale = Vector2.ONE * 0.85
	add_child(panel)

	if not is_inside_tree():
		return

	panel.pivot_offset = panel.get_combined_minimum_size() * 0.5
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(panel, "modulate:a", 1.0, 0.22).set_trans(Tween.TRANS_SINE)
	tw.tween_property(panel, "scale", Vector2.ONE, 0.24).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.set_parallel(false)
	tw.tween_interval(maxf(0.4, duration))
	tw.tween_property(panel, "modulate:a", 0.0, 0.25).set_trans(Tween.TRANS_SINE)
	tw.tween_callback(func() -> void:
		if is_instance_valid(panel):
			panel.queue_free()
	)


func clear_all() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()