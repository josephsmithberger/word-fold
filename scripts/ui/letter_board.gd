class_name LetterBoard
extends Control

signal path_changed(current_word: String, path: PackedInt32Array)
signal word_submitted(word: String, path: PackedInt32Array)
signal side_fold_requested(side: int)

const DRAG_HIT_RATIO: float = 0.42
const DIAGONAL_GRACE_SECONDS: float = 0.065
const REPEAT_INITIAL_DELAY: float = 0.24
const REPEAT_INTERVAL: float = 0.13
const AXIS_THRESHOLD: float = 0.35

@export var tile_scene: PackedScene

var _board: BoardData = null
var _tiles: Array[LetterTile] = []
var _path: PackedInt32Array = PackedInt32Array()
var _input_enabled: bool = true

var _pointer_active: bool = false
var _pointer_is_touch: bool = false

var _cursor_coords: Vector2i = Vector2i.ZERO
var _show_cursor: bool = false
var _accept_tracing: bool = false

var _pending_dir: Vector2i = Vector2i.ZERO
var _grace_timer: float = 0.0
var _has_stepped_this_hold: bool = false
var _repeat_timer: float = 0.0

@onready var _grid: GridContainer = $Grid
@onready var _path_line: Line2D = $PathLine


func _ready() -> void:
	resized.connect(_on_resized)
	_path_line.clear_points()


func setup(board_data: BoardData) -> void:
	_board = board_data
	_path = PackedInt32Array()
	_pointer_active = false
	_accept_tracing = false
	_cursor_coords = Vector2i.ZERO
	_pending_dir = Vector2i.ZERO
	_grace_timer = 0.0
	_has_stepped_this_hold = false
	_repeat_timer = 0.0
	_rebuild_tiles()
	refresh_tiles()
	call_deferred("_update_tile_typography")
	path_changed.emit("", PackedInt32Array())


func _rebuild_tiles() -> void:
	for child in _grid.get_children():
		_grid.remove_child(child)
		child.queue_free()
	_tiles.clear()
	if _board == null or tile_scene == null:
		return
	var sep: int = 4 if _board.grid_size >= 7 else 6
	_grid.add_theme_constant_override("h_separation", sep)
	_grid.add_theme_constant_override("v_separation", sep)
	_grid.columns = _board.grid_size
	var count: int = _board.cell_count()
	for i in range(count):
		var tile: LetterTile = tile_scene.instantiate() as LetterTile
		_grid.add_child(tile)
		_tiles.append(tile)


func refresh_tiles() -> void:
	if _board == null:
		return
	var cursor_idx: int = _board.coords_to_index(_cursor_coords.x, _cursor_coords.y)
	var last_idx: int = _path[_path.size() - 1] if not _path.is_empty() else -1
	for i in range(_tiles.size()):
		var tile: LetterTile = _tiles[i]
		var is_folded: bool = _board.is_cell_folded(i)
		tile.show_face(_board.get_letter_at(i), is_folded)
		tile.set_visual_state(
			_path.has(i),
			i == last_idx,
			_show_cursor and i == cursor_idx,
			is_folded
		)
	call_deferred("_update_tile_typography")
	call_deferred("_update_path_line")


func _update_tile_typography() -> void:
	if _board == null or _tiles.is_empty():
		return
	var sep: int = 4 if _board.grid_size >= 7 else 6
	var tile_side: float = 0.0
	if _tiles[0].size.x > 0.0 and _tiles[0].size.y > 0.0:
		tile_side = minf(_tiles[0].size.x, _tiles[0].size.y)
	else:
		var usable: float = minf(size.x, size.y) - float(sep * (_board.grid_size - 1))
		tile_side = maxf(20.0, usable / float(_board.grid_size))
	var font_size: int = clampi(int(tile_side * 0.55), 14, 88)
	for tile in _tiles:
		tile.set_letter_font_size(font_size)
	_path_line.width = clampf(tile_side * 0.14, 4.0, 10.0)


func _update_visuals_only() -> void:
	if _board == null:
		return
	var cursor_idx: int = _board.coords_to_index(_cursor_coords.x, _cursor_coords.y)
	var last_idx: int = _path[_path.size() - 1] if not _path.is_empty() else -1
	for i in range(_tiles.size()):
		_tiles[i].set_visual_state(
			_path.has(i),
			i == last_idx,
			_show_cursor and i == cursor_idx,
			_board.is_cell_folded(i)
		)
	_update_path_line()


func _update_path_line() -> void:
	_path_line.clear_points()
	if _board == null or _path.size() < 2:
		return
	for idx in _path:
		if idx >= 0 and idx < _tiles.size():
			_path_line.add_point(get_tile_center_local(idx))


# Project the whole strip onto the board, turning it around its leading edge.
# The game data stays unchanged until release, even past the halfway point.
func show_fold(side: int, progress: float, from_folded: bool) -> void:
	var direction := FoldHandle.OUTWARD[side] * (-1.0 if from_folded else 1.0)
	var cells := _board.get_side_cells(side)
	var first := _tiles[cells[0]]
	var last := _tiles[cells[-1]]
	var strip := Rect2(first.position, last.position + last.size - first.position)
	var hinge := strip.get_center() + direction * strip.size * 0.5
	var lift := sin(PI * progress)
	var projection := maxf(0.025, absf(cos(PI * progress)))
	var back := from_folded != (progress >= 0.5)
	for index in cells:
		var tile := _tiles[index]
		var folded := back
		for other in _board.get_cell_sides(index):
			if other != side and _board.folded_sides[other]:
				folded = true
		tile.show_face(_board.back_letters[index] if folded else _board.front_letters[index], folded)
		tile.pivot_offset = hinge - tile.position
		tile.scale = direction.abs() * projection + direction.orthogonal().abs() * (1.0 + lift * 0.035)
		tile.modulate = Color.WHITE.lerp(Color(0.55, 0.62, 0.73), lift)
		tile.z_index = 1 if progress > 0.0 and progress < 1.0 else 0


func set_input_enabled(enabled: bool) -> void:
	_input_enabled = enabled
	if not enabled:
		clear_path()


func clear_path() -> void:
	_pointer_active = false
	_accept_tracing = false
	_path = PackedInt32Array()
	_update_visuals_only()
	path_changed.emit("", PackedInt32Array())


func get_tile_center_local(cell_index: int) -> Vector2:
	if cell_index < 0 or cell_index >= _tiles.size():
		return Vector2.ZERO
	var tile: LetterTile = _tiles[cell_index]
	return (tile.global_position - global_position) + tile.size * 0.5


func get_tile_center_global(cell_index: int) -> Vector2:
	if cell_index < 0 or cell_index >= _tiles.size():
		return Vector2.ZERO
	var tile: LetterTile = _tiles[cell_index]
	return tile.global_position + tile.size * 0.5


func get_cursor_index() -> int:
	if _board == null:
		return -1
	return _board.coords_to_index(_cursor_coords.x, _cursor_coords.y)


func get_active_path() -> PackedInt32Array:
	return _path.duplicate()


func _on_resized() -> void:
	call_deferred("_update_tile_typography")
	call_deferred("_update_path_line")


func _hit_test_tile_full(local_pos: Vector2) -> int:
	for i in range(_tiles.size()):
		var tile: LetterTile = _tiles[i]
		var rect: Rect2 = Rect2(tile.global_position - global_position, tile.size)
		if rect.has_point(local_pos):
			return i
	return -1


func _hit_test_tile_drag(local_pos: Vector2) -> int:
	for i in range(_tiles.size()):
		var tile: LetterTile = _tiles[i]
		var rect: Rect2 = Rect2(tile.global_position - global_position, tile.size)
		var center: Vector2 = rect.position + rect.size * 0.5
		var radius: float = minf(rect.size.x, rect.size.y) * DRAG_HIT_RATIO
		if center.distance_to(local_pos) <= radius:
			return i
	return -1


func _start_pointer_trace(local_pos: Vector2, is_touch: bool) -> void:
	if _board == null or not _input_enabled:
		return
	var idx: int = _hit_test_tile_full(local_pos)
	if idx < 0:
		return
	_pointer_active = true
	_pointer_is_touch = is_touch
	_accept_tracing = false
	_show_cursor = false
	_cursor_coords = _board.index_to_coords(idx)
	_path = PackedInt32Array([idx])
	_update_visuals_only()
	path_changed.emit(_board.path_to_word(_path).to_upper(), _path.duplicate())


func _update_pointer_trace(local_pos: Vector2) -> void:
	if _board == null or not _pointer_active or _path.is_empty():
		return
	var idx: int = _hit_test_tile_drag(local_pos)
	if idx < 0:
		return
	var last_idx: int = _path[_path.size() - 1]
	if idx == last_idx:
		return
	if _path.size() >= 2 and idx == _path[_path.size() - 2]:
		_path.resize(_path.size() - 1)
		_cursor_coords = _board.index_to_coords(idx)
		_update_visuals_only()
		path_changed.emit(_board.path_to_word(_path).to_upper(), _path.duplicate())
		return
	if _board.is_adjacent(last_idx, idx) and not _path.has(idx):
		_path.append(idx)
		_cursor_coords = _board.index_to_coords(idx)
		_update_visuals_only()
		path_changed.emit(_board.path_to_word(_path).to_upper(), _path.duplicate())


func _commit_path() -> void:
	if _board == null:
		clear_path()
		return
	var submitted_path: PackedInt32Array = _path.duplicate()
	var word: String = _board.path_to_word(submitted_path)
	_pointer_active = false
	_accept_tracing = false
	_path = PackedInt32Array()
	_update_visuals_only()
	path_changed.emit("", PackedInt32Array())
	if not submitted_path.is_empty():
		word_submitted.emit(word, submitted_path)


func _gui_input(event: InputEvent) -> void:
	if not _input_enabled or _board == null:
		return
	if event is InputEventScreenTouch:
		var touch: InputEventScreenTouch = event as InputEventScreenTouch
		if touch.index == 0 and touch.pressed:
			_start_pointer_trace(touch.position, true)
			accept_event()
	elif event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.device != InputEvent.DEVICE_ID_EMULATION:
			if mb.pressed:
				_start_pointer_trace(mb.position, false)
				accept_event()
	elif event is InputEventScreenDrag:
		var drag: InputEventScreenDrag = event as InputEventScreenDrag
		if drag.index == 0 and _pointer_active and _pointer_is_touch:
			_update_pointer_trace(drag.position)
			accept_event()
	elif event is InputEventMouseMotion:
		var mm: InputEventMouseMotion = event as InputEventMouseMotion
		if mm.device != InputEvent.DEVICE_ID_EMULATION and _pointer_active and not _pointer_is_touch:
			_update_pointer_trace(mm.position)
			accept_event()


func _input(event: InputEvent) -> void:
	if not _input_enabled or _board == null:
		return

	if _pointer_active:
		if event is InputEventScreenTouch:
			var touch: InputEventScreenTouch = event as InputEventScreenTouch
			if touch.index == 0 and not touch.pressed and _pointer_is_touch:
				_commit_path()
				get_viewport().set_input_as_handled()
				return
		elif event is InputEventMouseButton:
			var mb: InputEventMouseButton = event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed and mb.device != InputEvent.DEVICE_ID_EMULATION and not _pointer_is_touch:
				_commit_path()
				get_viewport().set_input_as_handled()
				return
		elif event is InputEventScreenDrag:
			var drag: InputEventScreenDrag = event as InputEventScreenDrag
			if drag.index == 0 and _pointer_is_touch:
				var local_ev: InputEvent = make_input_local(drag)
				if local_ev is InputEventScreenDrag:
					_update_pointer_trace((local_ev as InputEventScreenDrag).position)
				get_viewport().set_input_as_handled()
				return
		elif event is InputEventMouseMotion:
			var mm: InputEventMouseMotion = event as InputEventMouseMotion
			if mm.device != InputEvent.DEVICE_ID_EMULATION and not _pointer_is_touch:
				_update_pointer_trace(make_input_local(mm).position)
				get_viewport().set_input_as_handled()
				return

	if event.is_action_pressed("ui_accept", false):
		if not _pointer_active:
			_show_cursor = true
			_accept_tracing = true
			var start_idx: int = _board.coords_to_index(_cursor_coords.x, _cursor_coords.y)
			_path = PackedInt32Array([start_idx])
			_update_visuals_only()
			path_changed.emit(_board.path_to_word(_path).to_upper(), _path.duplicate())
			get_viewport().set_input_as_handled()
			return

	if event.is_action_released("ui_accept"):
		if _accept_tracing:
			_accept_tracing = false
			_commit_path()
			get_viewport().set_input_as_handled()
			return

	if event.is_action_pressed("ui_cancel", false):
		if _accept_tracing or _pointer_active:
			clear_path()
			get_viewport().set_input_as_handled()
			return

	if _path.is_empty() and _board.fold_enabled:
		if event.is_action_pressed("fold_top", false):
			side_fold_requested.emit(BoardData.SIDE_TOP)
			get_viewport().set_input_as_handled()
			return
		if event.is_action_pressed("fold_right", false):
			side_fold_requested.emit(BoardData.SIDE_RIGHT)
			get_viewport().set_input_as_handled()
			return
		if event.is_action_pressed("fold_bottom", false):
			side_fold_requested.emit(BoardData.SIDE_BOTTOM)
			get_viewport().set_input_as_handled()
			return
		if event.is_action_pressed("fold_left", false):
			side_fold_requested.emit(BoardData.SIDE_LEFT)
			get_viewport().set_input_as_handled()
			return
		if event.is_action_pressed("fold_side", false):
			var cursor_idx: int = _board.coords_to_index(_cursor_coords.x, _cursor_coords.y)
			var sides: PackedInt32Array = _board.get_cell_sides(cursor_idx)
			if not sides.is_empty():
				side_fold_requested.emit(sides[0])
				get_viewport().set_input_as_handled()
				return

	if (
		event.is_action_pressed("move_up", false)
		or event.is_action_pressed("move_down", false)
		or event.is_action_pressed("move_left", false)
		or event.is_action_pressed("move_right", false)
	):
		get_viewport().set_input_as_handled()


func _get_raw_move_dir() -> Vector2i:
	var vx: float = Input.get_axis("move_left", "move_right")
	var vy: float = Input.get_axis("move_up", "move_down")
	var dx: int = 1 if vx > AXIS_THRESHOLD else (-1 if vx < -AXIS_THRESHOLD else 0)
	var dy: int = 1 if vy > AXIS_THRESHOLD else (-1 if vy < -AXIS_THRESHOLD else 0)
	return Vector2i(dx, dy)


func _process(delta: float) -> void:
	if not _input_enabled or _board == null:
		return
	var dir: Vector2i = _get_raw_move_dir()

	if _grace_timer > 0.0:
		_grace_timer -= delta
		if dir.x != 0:
			_pending_dir.x = dir.x
		if dir.y != 0:
			_pending_dir.y = dir.y
		if (
			(_pending_dir.x != 0 and _pending_dir.y != 0)
			or _grace_timer <= 0.0
			or dir == Vector2i.ZERO
		):
			_step_cursor(_pending_dir)
			_pending_dir = Vector2i.ZERO
			_grace_timer = 0.0
			_has_stepped_this_hold = dir != Vector2i.ZERO
			_repeat_timer = REPEAT_INITIAL_DELAY
	elif dir != Vector2i.ZERO:
		if not _has_stepped_this_hold:
			if dir.x != 0 and dir.y != 0:
				_step_cursor(dir)
				_has_stepped_this_hold = true
				_repeat_timer = REPEAT_INITIAL_DELAY
			else:
				_pending_dir = dir
				_grace_timer = DIAGONAL_GRACE_SECONDS
		else:
			_repeat_timer -= delta
			if _repeat_timer <= 0.0:
				_step_cursor(dir)
				_repeat_timer = REPEAT_INTERVAL
	else:
		_has_stepped_this_hold = false
		_repeat_timer = 0.0


func _step_cursor(step: Vector2i) -> void:
	if _board == null or step == Vector2i.ZERO:
		return
	_show_cursor = true
	var max_coord: int = _board.grid_size - 1
	var next: Vector2i = Vector2i(
		clampi(_cursor_coords.x + step.x, 0, max_coord),
		clampi(_cursor_coords.y + step.y, 0, max_coord)
	)
	if next == _cursor_coords:
		_update_visuals_only()
		return
	if _accept_tracing and not _path.is_empty():
		var next_idx: int = _board.coords_to_index(next.x, next.y)
		if _path.size() >= 2 and next_idx == _path[_path.size() - 2]:
			_path.resize(_path.size() - 1)
			_cursor_coords = next
		elif _board.is_adjacent(_path[_path.size() - 1], next_idx) and not _path.has(next_idx):
			_path.append(next_idx)
			_cursor_coords = next
		# Else: ignore move onto a non-previous already-visited tile while tracing.
		_update_visuals_only()
		path_changed.emit(_board.path_to_word(_path).to_upper(), _path.duplicate())
	else:
		_cursor_coords = next
		_update_visuals_only()
