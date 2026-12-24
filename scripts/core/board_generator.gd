class_name BoardGenerator
extends RefCounted

const MAX_ATTEMPTS: int = 12

const DICE_5X5: PackedStringArray = [
	"AAAFRS", "AAEEEE", "AAFIRS", "ADENNN", "AEEEEM",
	"AEEGMU", "AEGMNN", "AFIRSY", "BJKQXZ", "CCNSTW",
	"CEIILT", "CEILPT", "CEIPST", "DHHLOR", "DHHNOT",
	"DHLNOR", "EIIITT", "EMOTTT", "ENSSSU", "FIPRSY",
	"GORRVW", "IPSSYY", "NOOTUW", "OOOTTU", "TVWWRY",
]


static func _format_face(ch: String) -> String:
	return "Qu" if ch == "Q" else ch


static func _shuffle_strings(arr: Array[String], rng: RandomNumberGenerator) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var tmp: String = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp


static func _build_dice_pool(cell_count: int, rng: RandomNumberGenerator) -> Array[String]:
	var pool: Array[String] = []
	var base_count: int = DICE_5X5.size()
	var full_copies: int = int(cell_count / float(base_count))
	var remainder: int = cell_count % base_count

	for _c in range(full_copies):
		for die in DICE_5X5:
			pool.append(die)

	if remainder > 0:
		var extra: Array[String] = []
		for die in DICE_5X5:
			extra.append(die)
		_shuffle_strings(extra, rng)
		for i in range(remainder):
			pool.append(extra[i])

	_shuffle_strings(pool, rng)
	return pool


static func _min_base_words(grid_size: int) -> int:
	match grid_size:
		5:
			return 50
		6:
			return 65
		7:
			return 75
		_:
			return 85


static func _roll_candidate(
	grid_size: int,
	fold_enabled: bool,
	fold_size: int,
	fold_permanent: bool,
	seed_value: int,
	rng: RandomNumberGenerator
) -> BoardData:
	var count: int = grid_size * grid_size
	var pool: Array[String] = _build_dice_pool(count, rng)

	var board: BoardData = BoardData.new()
	board.grid_size = grid_size
	board.seed_value = seed_value
	board.fold_enabled = fold_enabled
	board.fold_size = fold_size
	board.fold_permanent = fold_permanent
	board.folded_sides = [false, false, false, false]
	board.front_letters.resize(count)
	board.back_letters.resize(count)

	for i in range(count):
		var die: String = pool[i]
		var front_face: String = _format_face(die.substr(rng.randi_range(0, die.length() - 1), 1))
		var back_options: Array[String] = []
		for f in range(die.length()):
			var candidate: String = _format_face(die.substr(f, 1))
			if candidate != front_face:
				back_options.append(candidate)
		var back_face: String = "E"
		if not back_options.is_empty():
			back_face = back_options[rng.randi_range(0, back_options.size() - 1)]
		board.front_letters[i] = front_face
		board.back_letters[i] = back_face

	return board


static func generate(
	config: BoardConfig,
	dictionary: WordDictionary = null,
	seed_value: int = -1
) -> BoardData:
	var grid_size: int = clampi(config.grid_size, 5, 8) if config != null else 5
	var fold_enabled: bool = config.fold_enabled if config != null else true
	var fold_size: int = config.fold_size if config != null else 1
	var fold_permanent: bool = config.fold_permanent if config != null else false
	var min_word_length: int = config.min_word_length if config != null else 3

	var actual_seed: int = seed_value
	if actual_seed < 0:
		actual_seed = randi() & 0x7FFFFFFF

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = actual_seed

	if dictionary == null or dictionary.size() == 0:
		return _roll_candidate(grid_size, fold_enabled, fold_size, fold_permanent, actual_seed, rng)

	var min_base: int = _min_base_words(grid_size)
	var min_per_side: int = 4
	var best_board: BoardData = null
	var best_score: int = -1

	for _attempt in range(MAX_ATTEMPTS):
		var candidate: BoardData = _roll_candidate(
			grid_size,
			fold_enabled,
			fold_size,
			fold_permanent,
			actual_seed,
			rng
		)
		var base_words: Dictionary = WordSolver.find_words(
			candidate.front_letters,
			grid_size,
			dictionary,
			min_word_length,
			min_base + 15
		)
		var base_count: int = base_words.size()
		var side_bonus: int = 0
		var all_sides_ok: bool = not fold_enabled

		if fold_enabled and base_count >= min_base:
			all_sides_ok = true
			for side in range(4):
				var added: int = WordSolver.count_new_words_for_side(
					candidate,
					side,
					dictionary,
					base_words,
					min_word_length,
					min_per_side
				)
				side_bonus += added
				if added < min_per_side:
					all_sides_ok = false

		var quality_score: int = mini(base_count, min_base) * 10 + side_bonus
		if quality_score > best_score:
			best_score = quality_score
			best_board = candidate

		if base_count >= min_base and all_sides_ok:
			return candidate

	return best_board
