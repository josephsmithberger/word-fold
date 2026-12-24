class_name FoldHandle
extends Button

signal pulled(side: int, progress: float)
signal released_fold(side: int, commit: bool)

const OUTWARD: Array[Vector2] = [Vector2.UP, Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT]
const TAP_SLOP := 7.0

@export_enum("Top", "Right", "Bottom", "Left") var side: int = 0

var _folded: bool
var _dragging: bool
var _touch: bool
var _origin: Vector2
var _progress: float
var _moved: bool


func set_fold_state(folded: bool, locked: bool) -> void:
	_folded = folded
	disabled = locked
	if locked:
		_dragging = false
		_progress = 0.0
	queue_redraw()


func _direction() -> Vector2:
	return -OUTWARD[side] if _folded else OUTWARD[side]


func _draw() -> void:
	if disabled:
		return
	var axis := _direction()
	var span := axis.orthogonal() * 16.0
	var center := size * 0.5 + axis * (8.0 * _progress)
	var base := center - axis * 4.0
	var tip := center + axis * 4.0
	var ink := Color("#ffd490") if _folded else Color.WHITE
	ink.a = 1.0 if is_hovered() or _dragging else 0.7
	draw_polyline(PackedVector2Array([base - span, tip, base + span]), ink, 4.0, true)
	for point: Vector2 in [base - span, tip, base + span]:
		draw_circle(point, 2.0, ink, true, -1.0, true)


func _gui_input(event: InputEvent) -> void:
	if disabled or event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		if event.index != 0:
			return
	elif event is InputEventMouseButton:
		if event.button_index != MOUSE_BUTTON_LEFT:
			return
	elif event is not InputEventMouseMotion:
		return

	var contact := event is InputEventScreenTouch or event is InputEventMouseButton
	var touch := event is InputEventScreenTouch or event is InputEventScreenDrag
	if contact and event.pressed:
		_origin = event.position
		_touch = touch
		_dragging = true
		_moved = false
		_progress = 0.0
		pulled.emit(side, 0.0)
	elif _dragging and _touch == touch:
		var offset: Vector2 = event.position - _origin
		_moved = _moved or offset.length() > TAP_SLOP
		var travel := clampf(maxf(size.x, size.y) * 0.18, 48.0, 100.0)
		_progress = clampf(offset.dot(_direction()) / travel, 0.0, 1.0)
		pulled.emit(side, _progress)
		if contact:
			var commit: bool = not event.canceled and (not _moved or _progress >= 0.45)
			_dragging = false
			_progress = 0.0
			released_fold.emit(side, commit)
	else:
		return
	queue_redraw()
	accept_event()
