class_name PlayerBoard
extends VBoxContainer

signal preview_changed(word: String)
signal word_submitted(path: PackedInt32Array)

@onready var _letters: LetterBoard = $MiddleRow/LetterBoard
@onready var _handles: Array[FoldHandle] = [
	$TopRow/FoldTopHandle, $MiddleRow/FoldRightHandle,
	$BottomRow/FoldBottomHandle, $MiddleRow/FoldLeftHandle,
]

var _data: BoardData
var _enabled: bool
var _side := -1
var _progress := 0.0
var _from_folded: bool
var _settle: Tween


func setup(data: BoardData) -> void:
	set_input_enabled(false)
	_data = data
	_letters.setup(data)
	$TopRow.visible = data.fold_enabled
	$BottomRow.visible = data.fold_enabled
	_handles[1].visible = data.fold_enabled
	_handles[3].visible = data.fold_enabled
	set_input_enabled(true)


func set_input_enabled(enabled: bool) -> void:
	_enabled = enabled
	if _side >= 0:
		_reset_fold()
	_letters.set_input_enabled(enabled)
	_sync_handles()


func _sync_handles() -> void:
	if not _data:
		return
	for i in _handles.size():
		var locked := not _enabled or not _data.can_toggle_side(i)
		_handles[i].set_fold_state(_data.folded_sides[i], locked)


func _on_path_changed(word: String, _path: PackedInt32Array) -> void:
	preview_changed.emit(word)


func _on_word_submitted(_word: String, path: PackedInt32Array) -> void:
	word_submitted.emit(path)


func _on_pulled(side: int, amount: float) -> void:
	if not _enabled or not _data.can_toggle_side(side) or not _letters.get_active_path().is_empty():
		return
	if _settle and _settle.is_running():
		_reset_fold()
	if _side == -1:
		_side = side
		_from_folded = _data.folded_sides[side]
		_letters.set_input_enabled(false)
	if _side == side:
		_turn(amount)


func _turn(amount: float) -> void:
	_progress = amount
	_letters.show_fold(_side, amount, _from_folded)


func _on_side_fold_requested(side: int) -> void:
	_on_pulled(side, 0.0)
	_on_release(side, true)


func _on_release(side: int, commit: bool) -> void:
	if _side != side:
		return
	if commit:
		_data.toggle_side(side)
		_sync_handles()
	var target := 1.0 if commit else 0.0
	_settle = create_tween()
	_settle.tween_method(_turn, _progress, target, 0.08 + absf(target - _progress) * 0.2).set_trans(Tween.TRANS_SINE)
	_settle.tween_callback(_reset_fold)


func _reset_fold() -> void:
	if _settle:
		_settle.kill()
		_settle = null
	_turn(0.0 if _data.folded_sides[_side] == _from_folded else 1.0)
	_side = -1
	_letters.refresh_tiles()
	_letters.set_input_enabled(_enabled)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and _side >= 0:
		set_input_enabled(false)
		set_input_enabled(true)
