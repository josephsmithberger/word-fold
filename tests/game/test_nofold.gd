extends RefCounted

var tree: SceneTree
var root: Window


func _wait_frames(count: int) -> void:
	for _i in range(count):
		await tree.process_frame


func _run() -> void:
	if tree == null:
		tree = Engine.get_main_loop() as SceneTree
	var game: SoloGame = tree.current_scene as SoloGame
	var base_path := "SafeMargin/MainVBox/ContentBox/BoardSection/BoardAspect/BoardFrame"
	var top_row: Control = game.get_node(base_path + "/TopRow") as Control
	var bottom_row: Control = game.get_node(base_path + "/BottomRow") as Control
	var right_h: FoldHandle = game.get_node(base_path + "/MiddleRow/FoldRightHandle") as FoldHandle
	var left_h: FoldHandle = game.get_node(base_path + "/MiddleRow/FoldLeftHandle") as FoldHandle
	var no_fold_chk: CheckButton = game.get_node("RoundOverOverlay/SummaryPanel/Margin/VBox/Options/NoFoldCheck") as CheckButton

	# Release any active mouse drag first
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.device = 0
	Input.parse_input_event(release)
	await _wait_frames(2)

	game._on_menu_pressed()
	no_fold_chk.button_pressed = true
	game._on_new_board_pressed()
	await _wait_frames(5)

	var hidden_ok: bool = (not top_row.visible) and (not bottom_row.visible) and (not left_h.visible) and (not right_h.visible)
	var bdata: BoardData = game.get_board_data()
	var ev := InputEventAction.new()
	ev.action = "fold_top"
	ev.pressed = true
	Input.parse_input_event(ev)
	await _wait_frames(2)
	ev.pressed = false
	Input.parse_input_event(ev)
	await _wait_frames(2)
	var no_toggle_ok: bool = (not bdata.fold_enabled) and (not bdata.folded_sides[0])
	if hidden_ok and no_toggle_ok:
		print("PASS no_fold_mode: all handles hidden and fold_top ignored")
	else:
		print("FAIL no_fold_mode: hidden=%s fold_enabled=%s folded=%s" % [str(hidden_ok), str(bdata.fold_enabled), str(bdata.folded_sides)])
