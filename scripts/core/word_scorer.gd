class_name WordScorer
extends RefCounted


static func score_word(word: String, min_length: int = 3) -> int:
	var length: int = word.length()
	if length < min_length:
		return 0
	if length <= 4:
		return 1
	if length == 5:
		return 2
	if length == 6:
		return 3
	if length == 7:
		return 5
	return 11


static func validate_submission(
	path: PackedInt32Array,
	board: BoardData,
	dictionary: WordDictionary,
	found_words: Dictionary,
	min_length: int = 3
) -> Dictionary:
	if board == null or dictionary == null or not board.validate_path(path):
		return {
			"accepted": false,
			"reason": "invalid_path",
			"word": "",
			"score": 0,
		}
	var word: String = board.path_to_word(path)
	if word.length() < min_length:
		return {
			"accepted": false,
			"reason": "too_short",
			"word": word,
			"score": 0,
		}
	if found_words.has(word):
		return {
			"accepted": false,
			"reason": "already_found",
			"word": word,
			"score": 0,
		}
	if not dictionary.has_word(word):
		return {
			"accepted": false,
			"reason": "not_in_dictionary",
			"word": word,
			"score": 0,
		}
	return {
		"accepted": true,
		"reason": "ok",
		"word": word,
		"score": score_word(word, min_length),
	}
