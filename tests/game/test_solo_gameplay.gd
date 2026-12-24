extends RefCounted

var tree: SceneTree
var root: Window


func _wait_frames(count: int) -> void:
	for _i in range(count):
		await tree.process_frame


func _send_mouse_btn(pos: Vector2, pressed: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = pressed
	ev.device = 0
	ev.position = pos
	ev.global_position = pos
	Input.parse_input_event(ev)


func _send_mouse_move(pos: Vector2, rel: Vector2 = Vector2.ZERO) -> void:
	var ev := InputEventMouseMotion.new()
	ev.device = 0
	ev.position = pos
	ev.global_position = pos
	ev.relative = rel
	ev.screen_relative = rel
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT
	Input.parse_input_event(ev)


func _send_action(action: String, pressed: bool) -> void:
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = pressed
	ev.strength = 1.0 if pressed else 0.0
	Input.parse_input_event(ev)


func _drag_handle(handle: Control, delta_vec: Vector2) -> void:
	var start: Vector2 = handle.global_position + handle.size * 0.5
	var end: Vector2 = start + delta_vec
	_send_mouse_btn(start, true)
	await _wait_frames(2)
	_send_mouse_move(start + delta_vec * 0.5, delta_vec * 0.5)
	await _wait_frames(2)
	_send_mouse_move(end, delta_vec * 0.5)
	await _wait_frames(2)
	_send_mouse_btn(end, false)
	await _wait_frames(2)


func _click_handle(handle: Control) -> void:
	var p: Vector2 = handle.global_position + handle.size * 0.5
	_send_mouse_btn(p, true)
	await _wait_frames(2)
	_send_mouse_btn(p, false)
	await _wait_frames(2)


func _drag_path(board: LetterBoard, path: PackedInt32Array) -> void:
	var p0: Vector2 = board.get_tile_center_global(path[0])
	_send_mouse_btn(p0, true)
	await _wait_frames(2)
	var prev: Vector2 = p0
	for i in range(1, path.size()):
		var pi: Vector2 = board.get_tile_center_global(path[i])
		_send_mouse_move((prev + pi) * 0.5, (pi - prev) * 0.5)
		await _wait_frames(1)
		_send_mouse_move(pi, (pi - prev) * 0.5)
		await _wait_frames(2)
		prev = pi
	_send_mouse_btn(prev, false)
	await _wait_frames(2)


func _move_step_towards(dx: int, dy: int) -> void:
	if dx > 0:
		_send_action("move_right", true)
	elif dx < 0:
		_send_action("move_left", true)
	if dy > 0:
		_send_action("move_down", true)
	elif dy < 0:
		_send_action("move_up", true)
	await _wait_frames(8)
	if dx > 0:
		_send_action("move_right", false)
	elif dx < 0:
		_send_action("move_left", false)
	if dy > 0:
		_send_action("move_down", false)
	elif dy < 0:
		_send_action("move_up", false)
	await _wait_frames(2)


func _disp(letter: String) -> String:
	return "Qu" if letter.to_lower() == "qu" else letter.to_upper()


func _run() -> void:
	if tree == null:
		tree = Engine.get_main_loop() as SceneTree
	await _wait_frames(5)

	var game: SoloGame = tree.current_scene as SoloGame
	if game == null:
		print("FAIL scene_root: current_scene is not SoloGame")
		return

	var base_path := "SafeMargin/MainVBox/ContentBox/BoardSection/BoardAspect/BoardFrame"
	var top_h: FoldHandle = game.get_node(base_path + "/TopRow/FoldTopHandle") as FoldHandle
	var right_h: FoldHandle = game.get_node(base_path + "/MiddleRow/FoldRightHandle") as FoldHandle
	var bottom_h: FoldHandle = game.get_node(base_path + "/BottomRow/FoldBottomHandle") as FoldHandle
	var left_h: FoldHandle = game.get_node(base_path + "/MiddleRow/FoldLeftHandle") as FoldHandle
	var board: LetterBoard = game.get_node(base_path + "/MiddleRow/LetterBoard") as LetterBoard
	var grid: GridContainer = board.get_node("Grid") as GridContainer

	# 1. Default 5x5 + 4 visible fold handles
	if grid.get_child_count() == 25 and top_h.visible and right_h.visible and bottom_h.visible and left_h.visible:
		print("PASS default_5x5_and_handles: 25 tiles, 4 handles visible")
	else:
		print("FAIL default_5x5_and_handles: tiles=%d vis=%s" % [grid.get_child_count(), str([top_h.visible, right_h.visible, bottom_h.visible, left_h.visible])])

	# A reversed pull must snap back without changing the board.
	await _drag_handle(top_h, Vector2(0, 56))
	await tree.create_timer(0.35).timeout
	if game.get_board_data().folded_sides[BoardData.SIDE_TOP]:
		print("FAIL wrong_direction")
	else:
		print("PASS wrong_direction")

	# 2. Drag-to-fold Top handle outward
	var bdata: BoardData = game.get_board_data()
	await _drag_handle(top_h, Vector2(0, -60))
	await tree.create_timer(0.35).timeout
	var top_ok: bool = bdata.folded_sides[BoardData.SIDE_TOP]
	for x in range(5):
		var lbl: Label = grid.get_child(x).get_node("Margin/LetterLabel") as Label
		if lbl.text != _disp(bdata.back_letters[x]):
			top_ok = false
	if top_ok:
		print("PASS drag_fold_top: entire top row flipped to back letters")
	else:
		print("FAIL drag_fold_top: folded=%s" % str(bdata.folded_sides))

	# 3. Click-to-unfold Top handle
	await _click_handle(top_h)
	await tree.create_timer(0.35).timeout
	var unfold_ok: bool = not bdata.folded_sides[BoardData.SIDE_TOP]
	for x in range(5):
		var lbl: Label = grid.get_child(x).get_node("Margin/LetterLabel") as Label
		if lbl.text != _disp(bdata.front_letters[x]):
			unfold_ok = false
	if unfold_ok:
		print("PASS click_unfold_top: entire top row restored to front letters")
	else:
		print("FAIL click_unfold_top: folded=%s" % str(bdata.folded_sides))

	# 4. Drag-to-fold Left handle outward
	await _drag_handle(left_h, Vector2(-60, 0))
	await tree.create_timer(0.35).timeout
	var left_ok: bool = bdata.folded_sides[BoardData.SIDE_LEFT]
	for y in range(5):
		var idx: int = y * 5
		var lbl: Label = grid.get_child(idx).get_node("Margin/LetterLabel") as Label
		if lbl.text != _disp(bdata.back_letters[idx]):
			left_ok = false
	if left_ok:
		print("PASS drag_fold_left: entire left column flipped to back letters")
	else:
		print("FAIL drag_fold_left: folded=%s" % str(bdata.folded_sides))
