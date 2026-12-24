class_name WordSolver
extends RefCounted


static func _build_neighbors(grid_size: int) -> Array[PackedInt32Array]:
	var count: int = grid_size * grid_size
	var neighbors: Array[PackedInt32Array] = []
	neighbors.resize(count)
	for y in range(grid_size):
		for x in range(grid_size):
			var idx: int = y * grid_size + x
			var list: PackedInt32Array = PackedInt32Array()
			for dy in range(-1, 2):
				var ny: int = y + dy
				if ny < 0 or ny >= grid_size:
					continue
				for dx in range(-1, 2):
					if dx == 0 and dy == 0:
						continue
					var nx: int = x + dx
					if nx < 0 or nx >= grid_size:
						continue
					list.append(ny * grid_size + nx)
			neighbors[idx] = list
	return neighbors


static func find_words(
	letters: PackedStringArray,
	grid_size: int,
	dictionary: WordDictionary,
	min_length: int = 3,
	max_words: int = 0
) -> Dictionary:
	var results: Dictionary = {}
	if dictionary == null or dictionary.size() == 0:
		return results
	var count: int = grid_size * grid_size
	if letters.size() < count:
		return results

	var lower_letters: PackedStringArray = PackedStringArray()
	lower_letters.resize(count)
	for i in range(count):
		lower_letters[i] = letters[i].to_lower()

	var neighbors: Array[PackedInt32Array] = _build_neighbors(grid_size)
	var visited: Array[bool] = []
	visited.resize(count)
	visited.fill(false)
	var path: PackedInt32Array = PackedInt32Array()

	for start in range(count):
		if max_words > 0 and results.size() >= max_words:
			break
		_dfs(start, "", lower_letters, neighbors, visited, path, dictionary, min_length, max_words, results, {})
	return results


static func count_new_words_for_side(
	board: BoardData,
	side: int,
	dictionary: WordDictionary,
	base_words: Dictionary,
	min_length: int = 3,
	stop_at: int = 0
) -> int:
	if board == null or not board.fold_enabled or dictionary == null or dictionary.size() == 0:
		return 0
	var side_cells: PackedInt32Array = board.get_side_cells(side)
	if side_cells.is_empty():
		return 0

	var letters: PackedStringArray = board.get_active_letters()
	for cell_idx in side_cells:
		if cell_idx >= 0 and cell_idx < board.back_letters.size():
			letters[cell_idx] = board.back_letters[cell_idx]

	var count: int = board.cell_count()
	var lower_letters: PackedStringArray = PackedStringArray()
	lower_letters.resize(count)
	for i in range(count):
		lower_letters[i] = letters[i].to_lower()

	var neighbors: Array[PackedInt32Array] = _build_neighbors(board.grid_size)
	var visited: Array[bool] = []
	visited.resize(count)
	visited.fill(false)
	var path: PackedInt32Array = PackedInt32Array()
	var results: Dictionary = {}

	# Start DFS only from the flipped side cells for fast early-stopping checks.
	for start in side_cells:
		if stop_at > 0 and results.size() >= stop_at:
			break
		_dfs(start, "", lower_letters, neighbors, visited, path, dictionary, min_length, stop_at, results, base_words)
	return results.size()


static func _dfs(
	idx: int,
	prefix: String,
	letters: PackedStringArray,
	neighbors: Array[PackedInt32Array],
	visited: Array[bool],
	path: PackedInt32Array,
	dictionary: WordDictionary,
	min_length: int,
	max_words: int,
	results: Dictionary,
	excluded_words: Dictionary
) -> void:
	if max_words > 0 and results.size() >= max_words:
		return
	var current: String = prefix + letters[idx]
	if not dictionary.has_prefix(current):
		return

	visited[idx] = true
	path.append(idx)

	if current.length() >= min_length and not results.has(current) and not excluded_words.has(current):
		if dictionary.has_word(current):
			results[current] = path.duplicate()
			if max_words > 0 and results.size() >= max_words:
				path.resize(path.size() - 1)
				visited[idx] = false
				return

	for next_idx in neighbors[idx]:
		if not visited[next_idx]:
			_dfs(next_idx, current, letters, neighbors, visited, path, dictionary, min_length, max_words, results, excluded_words)
			if max_words > 0 and results.size() >= max_words:
				break

	path.resize(path.size() - 1)
	visited[idx] = false
