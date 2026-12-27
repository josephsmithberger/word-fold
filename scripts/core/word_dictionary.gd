class_name WordDictionary
extends RefCounted

const DEFAULT_PATH: String = "res://data/dictionaries/enable1.res"

var _words: PackedStringArray = PackedStringArray()


func load_from_file(path: String = DEFAULT_PATH) -> bool:
	var raw: String
	if path == DEFAULT_PATH:
		# Xogot Games exports imported resources but can omit loose text files.
		var data: PackedByteArray = preload("res://data/dictionaries/enable1.res").get_meta("words")
		raw = data.get_string_from_utf8()
	elif FileAccess.file_exists(path):
		raw = FileAccess.get_file_as_string(path)
	if raw.is_empty():
		return false
	raw = raw.replace("\r", "")
	_words = raw.split("\n", false)
	return _words.size() > 0


func load_from_words(words: PackedStringArray) -> void:
	var copy: Array[String] = []
	for word in words:
		var cleaned: String = word.strip_edges().to_lower()
		if not cleaned.is_empty():
			copy.append(cleaned)
	copy.sort()
	var packed: PackedStringArray = PackedStringArray()
	var prev: String = ""
	for word in copy:
		if word != prev:
			packed.append(word)
			prev = word
	_words = packed


func size() -> int:
	return _words.size()


func _lower_bound(target: String) -> int:
	var lo: int = 0
	var hi: int = _words.size()
	while lo < hi:
		var mid: int = (lo + hi) >> 1
		if _words[mid] < target:
			lo = mid + 1
		else:
			hi = mid
	return lo


func has_word(word: String) -> bool:
	var target: String = word.to_lower()
	if target.is_empty() or _words.is_empty():
		return false
	var idx: int = _lower_bound(target)
	return idx < _words.size() and _words[idx] == target


func has_prefix(prefix: String) -> bool:
	var target: String = prefix.to_lower()
	if target.is_empty():
		return not _words.is_empty()
	if _words.is_empty():
		return false
	var idx: int = _lower_bound(target)
	return idx < _words.size() and _words[idx].begins_with(target)
