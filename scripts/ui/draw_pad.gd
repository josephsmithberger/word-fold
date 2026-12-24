class_name DrawPad
extends Control

const PAPER_COLOR := Color(0.97, 0.96, 0.93, 1.0)

@export var brush_color: Color = Color(0.14, 0.16, 0.24, 1.0)
@export var brush_width: float = 8.0

var _strokes: Array[Dictionary] = []
var _active_stroke: Dictionary = {}
var _drawing := false
var _active_touch_id := -1


func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP


func set_brush_color(color: Color) -> void:
	brush_color = color


func set_brush_width(width: float) -> void:
	brush_width = maxf(1.0, width)


func begin_stroke(point: Vector2) -> void:
	var p := _clamp_point(point)
	_active_stroke = {
		"color": brush_color,
		"width": brush_width,
		"points": PackedVector2Array([p]),
	}
	_strokes.append(_active_stroke)
	_drawing = true
	queue_redraw()


func extend_stroke(point: Vector2) -> void:
	if not _drawing or _active_stroke.is_empty():
		return
	var p := _clamp_point(point)
	var pts: PackedVector2Array = _active_stroke["points"]
	if pts.is_empty() or pts[pts.size() - 1].distance_to(p) >= 1.5:
		pts.append(p)
		_active_stroke["points"] = pts
		queue_redraw()


func end_stroke() -> void:
	_drawing = false
	_active_stroke = {}
	_active_touch_id = -1


func undo() -> void:
	if _strokes.is_empty():
		return
	_strokes.pop_back()
	end_stroke()
	queue_redraw()


func clear() -> void:
	if _strokes.is_empty():
		return
	_strokes.clear()
	end_stroke()
	queue_redraw()


func get_stroke_count() -> int:
	return _strokes.size()


func _clamp_point(point: Vector2) -> Vector2:
	if size.x <= 0.0 or size.y <= 0.0:
		return point
	return Vector2(clampf(point.x, 0.0, size.x), clampf(point.y, 0.0, size.y))


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				begin_stroke(mb.position)
			else:
				end_stroke()
			accept_event()
	elif event is InputEventMouseMotion:
		if _drawing:
			extend_stroke((event as InputEventMouseMotion).position)
			accept_event()
	elif event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed and _active_touch_id == -1:
			_active_touch_id = st.index
			begin_stroke(st.position)
			accept_event()
		elif not st.pressed and st.index == _active_touch_id:
			end_stroke()
			accept_event()
	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		if sd.index == _active_touch_id:
			extend_stroke(sd.position)
			accept_event()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), PAPER_COLOR, true)
	for stroke in _strokes:
		var pts: PackedVector2Array = stroke["points"]
		var col: Color = stroke["color"]
		var width: float = stroke["width"]
		if pts.is_empty():
			continue
		var radius := width * 0.5
		if pts.size() == 1:
			draw_circle(pts[0], radius, col)
		else:
			draw_polyline(pts, col, width, true)
			draw_circle(pts[0], radius, col)
			draw_circle(pts[pts.size() - 1], radius, col)
