class_name RoundCountdownOverlay
extends Control

signal countdown_finished

@onready var _dim: ColorRect = $Dim
@onready var _ring: Control = $Ring
@onready var _number: Label = $Center/NumberLabel

var _token: int = 0
var _running: bool = false
var _ring_progress: float = 1.0
var _ring_color: Color = Color("#ffe082")


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _ring != null:
		_ring.draw.connect(_draw_ring)


func is_running() -> bool:
	return _running


func play_countdown(
	steps: PackedStringArray = PackedStringArray(["3", "2", "1", "GO!"]),
	accent: Color = Color("#ffe082"),
	on_finished: Callable = Callable()
) -> void:
	_token += 1
	var my_token := _token
	if steps.is_empty():
		_finish(my_token, on_finished)
		return

	_running = true
	visible = true
	modulate = Color.WHITE
	if _dim != null:
		_dim.modulate.a = 1.0
	if _number != null:
		_number.modulate = accent

	for i in steps.size():
		if my_token != _token or not is_inside_tree():
			return
		var is_last: bool = i == steps.size() - 1
		Sfx.play(Sfx.BELL if is_last else Sfx.TICK, -7, 1.4 if is_last else 0.8 + i * 0.2)
		var step_color: Color = Color("#99f1d4") if is_last else accent
		_ring_color = step_color
		if _number != null:
			_number.text = steps[i]
			_number.modulate = step_color
			_number.pivot_offset = _number.size * 0.5
			_number.scale = Vector2.ONE * (1.45 if is_last else 1.6)
			_number.modulate.a = 1.0

		var step_dur: float = 0.42 if is_last else 0.48
		var tw := create_tween().set_parallel(true)
		if _number != null:
			tw.tween_property(_number, "scale", Vector2.ONE, 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_method(_set_ring_progress, 0.0, 1.0, step_dur).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		await get_tree().create_timer(0.36 if is_last else 0.50).timeout

	if my_token != _token or not is_inside_tree():
		return
	var fade := create_tween()
	fade.tween_property(self, "modulate:a", 0.0, 0.20).set_trans(Tween.TRANS_SINE)
	await fade.finished
	if my_token != _token or not is_inside_tree():
		return
	_finish(my_token, on_finished)


func cancel() -> void:
	_token += 1
	_running = false
	_ring_progress = 1.0
	visible = false
	modulate = Color.WHITE
	if _ring != null:
		_ring.queue_redraw()


func _finish(my_token: int, on_finished: Callable) -> void:
	if my_token != _token:
		return
	_running = false
	visible = false
	modulate = Color.WHITE
	countdown_finished.emit()
	if on_finished.is_valid():
		on_finished.call()


func _set_ring_progress(val: float) -> void:
	_ring_progress = val
	if _ring != null:
		_ring.queue_redraw()


func _draw_ring() -> void:
	if _ring == null or _ring_progress >= 1.0:
		return
	var center: Vector2 = _ring.size * 0.5
	var base_r: float = minf(_ring.size.x, _ring.size.y) * 0.14
	var radius: float = base_r + _ring_progress * base_r * 2.1
	var col: Color = _ring_color
	col.a = (1.0 - _ring_progress) * 0.72
	_ring.draw_arc(center, radius, 0.0, TAU, 48, col, maxf(2.0, 9.0 * (1.0 - _ring_progress)), true)