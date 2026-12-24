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


func _run() -> void:
	if tree == null:
		tree = Engine.get_main_loop() as SceneTree
	var game: SoloGame = tree.current_scene as SoloGame
	var base_path := "SafeMargin/MainVBox/ContentBox/BoardSection/BoardAspect/BoardFrame"
	var board: LetterBoard = game.get_node(base_path + "/MiddleRow/LetterBoard") as LetterBoard
	var grid: GridContainer = board.get_node("Grid") as GridContainer
	var size_opt: OptionButton = game.get_node("RoundOverOverlay/SummaryPanel/Margin/VBox/Options/SizeOption") as OptionButton

	# Switch to 8x8 (index 3)
	game._on_menu_pressed()
	size_opt.select(3)
	game._on_new_board_pressed()
	await _wait_frames(6)

	if grid.get_child_count() == 64:
		print("PASS switch_8x8: 64 tiles rendered")
	else:
		print("FAIL switch_8x8: expected 64, got %d" % grid.get_child_count())

	var bdata: BoardData = game.get_board_data()
	var dict := WordDictionary.new()
	dict.load_from_file()
	var all_words: Dictionary = WordSolver.find_words(bdata.front_letters, 8, dict, 3, 200)
	var keys: Array = all_words.keys()
	var w1: String = String(keys[0])
	var p1: PackedInt32Array = all_words[w1]

	var w2: String = ""
	var p2: PackedInt32Array = PackedInt32Array()
	for k in keys:
		var ks: String = String(k)
		if ks == w1:
			continue
		var pk: PackedInt32Array = all_words[ks]
		for i in range(1, pk.size()):
			var a: Vector2i = bdata.index_to_coords(pk[i - 1])
			var b: Vector2i = bdata.index_to_coords(pk[i])
			if a.x != b.x and a.y != b.y:
				w2 = ks
				p2 = pk
				break
		if not w2.is_empty():
			break
	if w2.is_empty():
		w2 = String(keys[1])
		p2 = all_words[w2]

	await _drag_path(board, p1)
	if game.get_found_words().has(w1):
		print("PASS 8x8_mouse_drag_submit: %s score=%d" % [w1, game.get_score()])
	else:
		print("FAIL 8x8_mouse_drag_submit: %s" % w1)

	var score_before_w2: int = game.get_score()
	var start_c: Vector2i = bdata.index_to_coords(p2[0])
	while bdata.index_to_coords(board.get_cursor_index()) != start_c:
		var cur: Vector2i = bdata.index_to_coords(board.get_cursor_index())
		await _move_step_towards(clampi(start_c.x - cur.x, -1, 1), clampi(start_c.y - cur.y, -1, 1))
	_send_action("ui_accept", true)
	await _wait_frames(2)
	for i in range(1, p2.size()):
		var cur2: Vector2i = bdata.index_to_coords(board.get_cursor_index())
		var nxt: Vector2i = bdata.index_to_coords(p2[i])
		await _move_step_towards(clampi(nxt.x - cur2.x, -1, 1), clampi(nxt.y - cur2.y, -1, 1))
	_send_action("ui_accept", false)
	await _wait_frames(2)
	if game.get_found_words().has(w2) and game.get_score() > score_before_w2:
		print("PASS 8x8_accept_trace_submit: %s path=%s score=%d" % [w2, str(p2), game.get_score()])
	else:
		print("FAIL 8x8_accept_trace_submit: w2=%s path=%s" % [w2, str(p2)])

	# Keep an active visual drag path for the 8x8 screenshot
	var s0: Vector2 = board.get_tile_center_global(p1[0])
	_send_mouse_btn(s0, true)
	await _wait_frames(2)
	var prev_pt: Vector2 = s0
	for i in range(1, p1.size()):
		var pt: Vector2 = board.get_tile_center_global(p1[i])
		_send_mouse_move(pt, pt - prev_pt)
		await _wait_frames(2)
		prev_pt = pt
	print("SHOT_8X8_READY active=%s" % str(board.get_active_path()))
