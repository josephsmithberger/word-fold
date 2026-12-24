extends RefCounted

var _dict: WordDictionary


func before_all() -> void:
	_dict = WordDictionary.new()
	_dict.load_from_file()


func test_dictionary_loaded_and_lookup() -> Variant:
	if _dict.size() < 100000:
		return "Expected >100k words, got %d" % _dict.size()
	for expected in ["cat", "cats", "fold", "folded", "queen", "quilt"]:
		if not _dict.has_word(expected):
			return "Missing word: %s" % expected
	if _dict.has_word("zzzzqqq"):
		return "Found bogus word zzzzqqq"
	if not _dict.has_prefix("qui"):
		return "Missing prefix qui"
	if _dict.has_prefix("qzqz"):
		return "Found bogus prefix qzqz"
	return true


func test_adjacency_and_path_validation() -> Variant:
	var board := BoardData.new()
	board.grid_size = 5
	board.front_letters.resize(25)
	board.front_letters.fill("A")
	board.back_letters = board.front_letters.duplicate()

	if not board.is_adjacent(0, 1):
		return "0 and 1 should be adjacent"
	if not board.is_adjacent(0, 5):
		return "0 and 5 should be adjacent"
	if not board.is_adjacent(0, 6):
		return "0 and 6 should be adjacent diagonally"
	if board.is_adjacent(0, 2):
		return "0 and 2 should not be adjacent"
	if board.is_adjacent(0, 0):
		return "Cell cannot be adjacent to itself"
	if board.is_adjacent(4, 5):
		return "Row wrap 4->5 should not be adjacent"

	if not board.validate_path(PackedInt32Array([0, 1, 2, 3])):
		return "Row path should be valid"
	if not board.validate_path(PackedInt32Array([0, 6, 2])):
		return "Diagonal zig-zag path 0-6-2 should be valid"
	if board.validate_path(PackedInt32Array()):
		return "Empty path should be invalid"
	if board.validate_path(PackedInt32Array([0, 1, 0])):
		return "Tile reuse should be invalid"
	if board.validate_path(PackedInt32Array([0, 2])):
		return "Non-adjacent jump should be invalid"
	if board.validate_path(PackedInt32Array([0, 99])):
		return "Out-of-bounds index should be invalid"
	return true


func test_qu_counts_as_two_letters() -> Variant:
	var board := BoardData.new()
	board.grid_size = 5
	board.front_letters.resize(25)
	board.front_letters.fill("A")
	board.front_letters[0] = "Qu"
	board.front_letters[1] = "I"
	board.front_letters[2] = "T"
	board.back_letters = board.front_letters.duplicate()

	var path := PackedInt32Array([0, 1, 2])
	var word: String = board.path_to_word(path)
	if word != "quit" or word.length() != 4:
		return "Expected quit (len 4), got %s (%d)" % [word, word.length()]
	var res: Dictionary = WordScorer.validate_submission(path, board, _dict, {}, 3)
	if not bool(res["accepted"]) or int(res["score"]) != 2 or int(res["base_points"]) != 2 or int(res["length_mult"]) != 1:
		return "Expected QUIT accepted score 2, got %s" % str(res)
	var min4: Dictionary = WordScorer.validate_submission(path, board, _dict, {}, 4)
	if not bool(min4["accepted"]):
		return "Expected QUIT (len 4) to pass min_length=4"
	var qi: Dictionary = WordScorer.validate_submission(PackedInt32Array([0, 1]), board, _dict, {}, 3)
	if String(qi["reason"]) == "too_short":
		return "Qu+I should have length 3 and not fail too_short"
	return true


func test_side_fold_size_one_and_two() -> Variant:
	var board := BoardData.new()
	board.grid_size = 5
	board.fold_enabled = true
	board.front_letters.resize(25)
	board.back_letters.resize(25)
	for i in range(25):
		board.front_letters[i] = "A"
		board.back_letters[i] = "Z"

	board.fold_size = 1
	if board.get_side_cells(BoardData.SIDE_TOP) != PackedInt32Array([0, 1, 2, 3, 4]):
		return "SIDE_TOP size 1 mismatch"
	if board.get_side_cells(BoardData.SIDE_RIGHT) != PackedInt32Array([4, 9, 14, 19, 24]):
		return "SIDE_RIGHT size 1 mismatch"
	if board.get_side_cells(BoardData.SIDE_BOTTOM) != PackedInt32Array([20, 21, 22, 23, 24]):
		return "SIDE_BOTTOM size 1 mismatch"
	if board.get_side_cells(BoardData.SIDE_LEFT) != PackedInt32Array([0, 5, 10, 15, 20]):
		return "SIDE_LEFT size 1 mismatch"
	if board.is_cell_foldable(12):
		return "Center cell 12 should not be foldable when fold_size=1"
	if board.get_cell_sides(0).size() != 2:
		return "Corner cell 0 should belong to 2 sides (Top + Left)"

	board.toggle_side(BoardData.SIDE_TOP)
	if board.get_letter_at(0) != "Z" or board.get_letter_at(4) != "Z" or board.get_letter_at(5) != "A":
		return "Folding SIDE_TOP should flip only top row"

	# Corner overlap: folding then unfolding TOP while LEFT is folded keeps cell 0 folded
	board.toggle_side(BoardData.SIDE_LEFT)
	board.toggle_side(BoardData.SIDE_TOP)
	if board.get_letter_at(0) != "Z" or board.get_letter_at(1) != "A":
		return "Unfolding TOP while LEFT is folded should keep corner 0 folded"

	# fold_size = 2
	board.folded_sides = [false, false, false, false]
	board.fold_size = 2
	var top2 := board.get_side_cells(BoardData.SIDE_TOP)
	if top2.size() != 10:
		return "SIDE_TOP size 2 on 5x5 should have 10 cells, got %d" % top2.size()
	var left2 := board.get_side_cells(BoardData.SIDE_LEFT)
	if left2.size() != 10:
		return "SIDE_LEFT size 2 on 5x5 should have 10 cells, got %d" % left2.size()
	return true


func test_fold_permanent_and_no_fold_mode() -> Variant:
	var board := BoardData.new()
	board.grid_size = 5
	board.fold_enabled = true
	board.fold_permanent = false
	if not board.toggle_side(BoardData.SIDE_TOP) or not board.toggle_side(BoardData.SIDE_TOP):
		return "Should toggle TOP freely when not permanent"

	board.fold_permanent = true
	if not board.toggle_side(BoardData.SIDE_RIGHT):
		return "Should allow first fold of RIGHT when permanent"
	if board.can_toggle_side(BoardData.SIDE_RIGHT) or board.toggle_side(BoardData.SIDE_RIGHT):
		return "Should lock RIGHT after folding when permanent"

	# No Fold mode
	var nf := BoardData.new()
	nf.grid_size = 5
	nf.fold_enabled = false
	nf.front_letters.resize(25)
	nf.back_letters.resize(25)
	nf.front_letters.fill("A")
	nf.back_letters.fill("Z")
	if nf.can_toggle_side(BoardData.SIDE_TOP) or nf.toggle_side(BoardData.SIDE_TOP):
		return "No Fold mode should reject toggling"
	if not nf.get_side_cells(BoardData.SIDE_TOP).is_empty():
		return "No Fold mode should return no side cells"
	if nf.is_cell_foldable(0) or nf.is_cell_folded(0):
		return "No Fold mode should mark no cells foldable/folded"
	return true


func test_scoring_curve() -> Variant:
	var base_cases := {
		2: 0,
		3: 1,
		4: 2,
		5: 3,
		6: 4,
		7: 5,
		8: 6,
		9: 7,
		10: 8,
	}
	for length_val in base_cases.keys():
		var got_base: int = WordScorer.base_points_for_length(int(length_val), 3)
		if got_base != int(base_cases[length_val]):
			return "Length %d base expected %d, got %d" % [int(length_val), int(base_cases[length_val]), got_base]
	var mult_cases := {3: 1, 4: 1, 5: 1, 6: 2, 7: 2, 8: 3, 10: 3}
	for length_val in mult_cases.keys():
		var got_mult: int = WordScorer.length_multiplier(int(length_val))
		if got_mult != int(mult_cases[length_val]):
			return "Length %d mult expected %d, got %d" % [int(length_val), int(mult_cases[length_val]), got_mult]
	var cases := {
		"ab": 0,
		"cat": 1,
		"cats": 2,
		"folds": 3,
		"folded": 8,
		"folding": 10,
		"foldable": 18,
		"strawberry": 24,
	}
	for word in cases.keys():
		var got: int = WordScorer.score_word(String(word), 3)
		var expected_score: int = int(cases[word])
		if got != expected_score:
			return "Word %s expected %d, got %d" % [word, expected_score, got]
	return true


func test_generation_sizes_5_to_8_and_speed() -> Variant:
	for gsize in [5, 6, 7, 8]:
		var cfg := BoardConfig.new()
		cfg.grid_size = gsize
		cfg.min_word_length = 3
		cfg.fold_enabled = true
		var t0: int = Time.get_ticks_msec()
		var b1 := BoardGenerator.generate(cfg, _dict, 777 + gsize)
		var dt: int = Time.get_ticks_msec() - t0
		var b2 := BoardGenerator.generate(cfg, _dict, 777 + gsize)
		var expected_cells: int = gsize * gsize
		if b1.front_letters.size() != expected_cells or b1.back_letters.size() != expected_cells:
			return "Size %dx%d expected %d cells, got %d" % [gsize, gsize, expected_cells, b1.front_letters.size()]
		if b1.front_letters != b2.front_letters or b1.back_letters != b2.back_letters:
			return "Size %dx%d generation was not deterministic" % [gsize, gsize]
		for i in range(expected_cells):
			if b1.front_letters[i] == b1.back_letters[i]:
				return "Size %dx%d cell %d front/back match: %s" % [gsize, gsize, i, b1.front_letters[i]]
		print("%dx%d gen ms=%d" % [gsize, gsize, dt])
		if dt > 250:
			return "Size %dx%d generation too slow: %d ms" % [gsize, gsize, dt]

	# No Fold mode generation on 8x8
	var cfg_nf := BoardConfig.new()
	cfg_nf.grid_size = 8
	cfg_nf.fold_enabled = false
	var b_nf := BoardGenerator.generate(cfg_nf, _dict, 999)
	if b_nf.fold_enabled or b_nf.front_letters.size() != 64:
		return "No Fold 8x8 board invalid"
	return true
