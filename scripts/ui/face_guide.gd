class_name FaceGuideOverlay
extends Control


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)


func _draw() -> void:
	var w := size.x
	var h := size.y
	if w <= 2.0 or h <= 2.0:
		return
	var center := size * 0.5
	var rx := w * 0.31
	var ry := h * 0.43
	var segs := 64
	var oval := PackedVector2Array()
	oval.resize(segs)
	for i in segs:
		var a := TAU * float(i) / float(segs)
		oval[i] = center + Vector2(cos(a) * rx, sin(a) * ry)

	# Translucent vignette outside the oval built as 4 ring strips to avoid triangulation quirks
	var dim := Color(0.05, 0.06, 0.12, 0.52)
	var radius := maxf(w, h) * 1.4
	for i in segs:
		var p0 := oval[i]
		var p1 := oval[(i + 1) % segs]
		var q0 := center + (p0 - center).normalized() * radius
		var q1 := center + (p1 - center).normalized() * radius
		draw_colored_polygon(PackedVector2Array([p0, p1, q1, q0]), dim)
	var closed := oval.duplicate()
	closed.append(oval[0])
	draw_polyline(closed, Color(1.0, 1.0, 1.0, 0.9), 3.0, true)
