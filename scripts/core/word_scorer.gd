class_name WordScorer
extends RefCounted


static func base_points_for_length(length: int, min_length: int = 3) -> int:
	if length < min_length:
		return 0
	return maxi(1, length - 2)


static func length_multiplier(length: int) -> int:
	if length >= 8:
		return 3
	if length >= 6:
		return 2
	return 1


static func score_word(word: String, min_length: int = 3) -> int:
	var length: int = word.length()
	return base_points_for_length(length, min_length) * length_multiplier(length)


static func multiplier_label(length_mult: int, unique_mult: int) -> String:
	var total: int = length_mult * unique_mult
	if total <= 1:
		return ""
	if length_mult >= 3 and unique_mult >= 2:
		return "%d× EPIC · UNIQUE" % total
	if length_mult >= 2 and unique_mult >= 2:
		return "%d× LONG · UNIQUE" % total
	if length_mult >= 3:
		return "%d× EPIC" % total
	if length_mult >= 2:
		return "%d× LONG" % total
	if unique_mult >= 2:
		return "%d× UNIQUE" % total
	return "%d×" % total


static func score_multiplayer_word(
	word: String,
	owner_count: int,
	player_count: int,
	min_length: int = 3,
	score_duplicates: bool = true
) -> Dictionary:
	var length: int = word.length()
	var base_points: int = base_points_for_length(length, min_length)
	var lmult: int = length_multiplier(length)
	var is_unique: bool = owner_count == 1
	var is_shared: bool = owner_count > 1
	var umult: int = 0
	if is_unique:
		umult = 2 if player_count > 1 else 1
	elif is_shared and score_duplicates:
		umult = 1
	var mult: int = lmult * umult
	var pts: int = base_points * mult
	var tier: String = "unique"
	if is_shared:
		tier = "shared"
	elif length >= 8:
		tier = "epic"
	elif length >= 6:
		tier = "long"
	return {
		"word": word,
		"length": length,
		"base_points": base_points,
		"length_mult": lmult,
		"unique_mult": umult,
		"multiplier": mult,
		"points": pts,
		"is_unique": is_unique,
		"is_shared": is_shared,
		"tier": tier,
	}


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
			"base_points": 0,
			"length_mult": 1,
		}
	var word: String = board.path_to_word(path)
	if word.length() < min_length:
		return {
			"accepted": false,
			"reason": "too_short",
			"word": word,
			"score": 0,
			"base_points": 0,
			"length_mult": 1,
		}
	if found_words.has(word):
		return {
			"accepted": false,
			"reason": "already_found",
			"word": word,
			"score": 0,
			"base_points": 0,
			"length_mult": 1,
		}
	if not dictionary.has_word(word):
		return {
			"accepted": false,
			"reason": "not_in_dictionary",
			"word": word,
			"score": 0,
			"base_points": 0,
			"length_mult": 1,
		}
	var base_pts: int = base_points_for_length(word.length(), min_length)
	var lmult: int = length_multiplier(word.length())
	return {
		"accepted": true,
		"reason": "ok",
		"word": word,
		"base_points": base_pts,
		"length_mult": lmult,
		"score": base_pts * lmult,
	}


static func get_solo_rank(score: int) -> Dictionary:
	if score <= 0:
		return {"tier": 0, "title": "Warming Up", "accent": Color("#b6caff"), "is_win": false, "next_target": 1}
	if score < 10:
		return {"tier": 1, "title": "Word Sprout", "accent": Color("#99f1d4"), "is_win": false, "next_target": 10}
	if score < 25:
		return {"tier": 2, "title": "Fold Explorer", "accent": Color("#95f4df"), "is_win": true, "next_target": 25}
	if score < 45:
		return {"tier": 3, "title": "Word Weaver", "accent": Color("#ffcf88"), "is_win": true, "next_target": 45}
	if score < 70:
		return {"tier": 4, "title": "Fold Master", "accent": Color("#ffe082"), "is_win": true, "next_target": 70}
	return {"tier": 5, "title": "Word Legend!", "accent": Color("#ffd54f"), "is_win": true, "next_target": 0}


static func tally_multiplayer_round(
	words_by_player: Dictionary,
	min_length: int = 3,
	score_duplicates: bool = true
) -> Dictionary:
	var normalized_by_player: Dictionary = {}
	var word_owners: Dictionary = {}

	for raw_pid in words_by_player:
		var pid: String = str(raw_pid)
		var raw_words: Variant = words_by_player[raw_pid]
		var seen: Dictionary = {}
		var clean_words := PackedStringArray()
		if raw_words is PackedStringArray or raw_words is Array:
			for raw_w in raw_words:
				var w: String = str(raw_w).strip_edges().to_lower()
				if w.is_empty() or seen.has(w):
					continue
				seen[w] = true
				clean_words.append(w)
				var owners_arr: PackedStringArray = word_owners.get(w, PackedStringArray()) as PackedStringArray
				owners_arr.append(pid)
				word_owners[w] = owners_arr
		normalized_by_player[pid] = clean_words

	var player_count: int = normalized_by_player.size()
	var word_info_map: Dictionary = {}
	var word_timeline: Array[Dictionary] = []

	for raw_w in word_owners:
		var w: String = str(raw_w)
		var owners: PackedStringArray = word_owners[w] as PackedStringArray
		var entry: Dictionary = score_multiplayer_word(w, owners.size(), player_count, min_length, score_duplicates)
		entry["owners"] = owners.duplicate()
		entry["owner_count"] = owners.size()
		word_info_map[w] = entry
		word_timeline.append(entry)

	word_timeline.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var oa: int = int(a["owner_count"])
		var ob: int = int(b["owner_count"])
		if oa != ob:
			return oa > ob
		var pa: int = int(a["points"])
		var pb: int = int(b["points"])
		if pa != pb:
			return pa < pb
		var la: int = int(a["length"])
		var lb: int = int(b["length"])
		if la != lb:
			return la < lb
		return str(a["word"]) < str(b["word"])
	)

	var best_word: Dictionary = {}
	for entry: Dictionary in word_timeline:
		if best_word.is_empty():
			best_word = entry.duplicate(true)
			continue
		var ep: int = int(entry["points"])
		var bp: int = int(best_word["points"])
		if ep > bp:
			best_word = entry.duplicate(true)
		elif ep == bp:
			var el: int = int(entry["length"])
			var bl: int = int(best_word["length"])
			if el > bl:
				best_word = entry.duplicate(true)
			elif el == bl and bool(entry["is_unique"]) and not bool(best_word["is_unique"]):
				best_word = entry.duplicate(true)

	var players: Dictionary = {}
	var player_ids: Array[String] = []
	var best_score: int = 0

	for raw_pid in normalized_by_player:
		var pid: String = str(raw_pid)
		player_ids.append(pid)
		var clean_words: PackedStringArray = normalized_by_player[pid]
		var unique_words := PackedStringArray()
		var duplicate_words := PackedStringArray()
		var word_scores: Dictionary = {}
		var total_score: int = 0
		var longest: String = ""

		for w: String in clean_words:
			if w.length() > longest.length():
				longest = w
			var entry: Dictionary = word_info_map[w] as Dictionary
			if bool(entry["is_unique"]):
				unique_words.append(w)
			else:
				duplicate_words.append(w)
			total_score += int(entry["points"])
			word_scores[w] = {
				"base_points": int(entry["base_points"]),
				"length_mult": int(entry["length_mult"]),
				"unique_mult": int(entry["unique_mult"]),
				"multiplier": int(entry["multiplier"]),
				"points": int(entry["points"]),
				"is_unique": bool(entry["is_unique"]),
			}

		if total_score > best_score:
			best_score = total_score

		players[pid] = {
			"score": total_score,
			"words": clean_words,
			"unique_words": unique_words,
			"duplicate_words": duplicate_words,
			"word_scores": word_scores,
			"longest_word": longest,
		}

	var standings: Array[String] = player_ids.duplicate()
	standings.sort_custom(func(a: String, b: String) -> bool:
		var sa: int = int(players[a]["score"])
		var sb: int = int(players[b]["score"])
		if sa != sb:
			return sa > sb
		var wa: int = (players[a]["words"] as PackedStringArray).size()
		var wb: int = (players[b]["words"] as PackedStringArray).size()
		if wa != wb:
			return wa > wb
		return a < b
	)

	var reveal: Array[String] = standings.duplicate()
	reveal.reverse()

	var standings_order := PackedStringArray()
	var reveal_order := PackedStringArray()
	var winner_ids := PackedStringArray()
	for pid in standings:
		standings_order.append(pid)
		if int(players[pid]["score"]) == best_score:
			winner_ids.append(pid)
	for pid in reveal:
		reveal_order.append(pid)

	return {
		"players": players,
		"standings_order": standings_order,
		"reveal_order": reveal_order,
		"best_score": best_score,
		"winner_ids": winner_ids,
		"is_tie": winner_ids.size() > 1,
		"word_timeline": word_timeline,
		"best_word": best_word,
	}
