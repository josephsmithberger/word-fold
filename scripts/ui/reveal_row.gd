class_name RevealRow
extends PanelContainer

@onready var _rank_label: Label = $Margin/VBox/TopRow/RankLabel
@onready var _crown: WinnerCrown = $Margin/VBox/TopRow/Crown
@onready var _name_label: Label = $Margin/VBox/TopRow/NameLabel
@onready var _delta_label: Label = $Margin/VBox/TopRow/DeltaLabel
@onready var _count_label: Label = $Margin/VBox/TopRow/CountLabel
@onready var _score_label: Label = $Margin/VBox/TopRow/ScoreLabel
@onready var _growth_bar: ProgressBar = $Margin/VBox/GrowthBar
@onready var _words_label: Label = $Margin/VBox/WordsLabel

var player_id: String = ""
var final_score: int = 0
var running_score: int = 0
var running_word_count: int = 0
var _display_score: int = 0
var _tint: Color = Color.WHITE
var _stream_words: PackedStringArray = PackedStringArray()
var _tween: Tween
var _delta_tween: Tween
var _rank_tween: Tween


func setup(
	id: String,
	player_name: String,
	tint: Color,
	unique_words: PackedStringArray,
	duplicate_words: PackedStringArray = PackedStringArray()
) -> void:
	player_id = id
	_tint = tint
	if _name_label != null:
		_name_label.text = player_name
		_name_label.modulate = tint
	if _rank_label != null:
		_rank_label.text = ""
	if _crown != null:
		_crown.visible = false
		_crown.set_animated(false)
	if _delta_label != null:
		_delta_label.visible = false
	var total_words: int = unique_words.size() + duplicate_words.size()
	running_word_count = total_words
	if _count_label != null:
		_count_label.text = "%d word%s" % [total_words, "" if total_words == 1 else "s"]
	if _score_label != null:
		_score_label.text = "0 pts"
		_score_label.modulate = Color.WHITE
	if _growth_bar != null:
		_growth_bar.max_value = 1.0
		_growth_bar.value = 0.0
		_growth_bar.modulate = tint
	set_final_words_summary(unique_words, duplicate_words)


func setup_for_live_reveal(id: String, player_name: String, tint: Color, max_score: int) -> void:
	player_id = id
	_tint = tint
	final_score = 0
	running_score = 0
	running_word_count = 0
	_display_score = 0
	_stream_words.clear()
	_kill_tweens()
	modulate = Color.WHITE
	scale = Vector2.ONE
	if _name_label != null:
		_name_label.text = player_name
		_name_label.modulate = tint
	if _rank_label != null:
		_rank_label.text = "-"
		_rank_label.modulate = Color(0.78, 0.84, 0.96, 0.85)
	if _crown != null:
		_crown.visible = false
		_crown.set_animated(false)
	if _delta_label != null:
		_delta_label.visible = false
		_delta_label.text = ""
	if _count_label != null:
		_count_label.text = "0 words"
	if _score_label != null:
		_score_label.text = "0 pts"
		_score_label.modulate = Color.WHITE
	if _growth_bar != null:
		_growth_bar.min_value = 0.0
		_growth_bar.max_value = float(maxi(1, max_score))
		_growth_bar.value = 0.0
		_growth_bar.modulate = tint
	if _words_label != null:
		_words_label.text = ""
		_words_label.modulate = Color(0.86, 0.90, 0.98, 0.86)


func add_revealed_word(
	word: String,
	points: int,
	multiplier: int,
	is_unique: bool,
	anim_duration: float = 0.24
) -> void:
	var prev_score: int = running_score
	running_score += points
	final_score = running_score
	running_word_count += 1
	if _count_label != null:
		_count_label.text = "%d word%s" % [running_word_count, "" if running_word_count == 1 else "s"]

	var tag: String = word.to_upper()
	if multiplier >= 2:
		tag = "%s(%d×)" % [tag, multiplier]
	_stream_words.append(tag)
	if _words_label != null:
		var start_idx: int = maxi(0, _stream_words.size() - 5)
		var tail := PackedStringArray()
		for i in range(start_idx, _stream_words.size()):
			tail.append(_stream_words[i])
		var prefix := "…  " if start_idx > 0 else ""
		_words_label.text = prefix + "  ·  ".join(tail)
		_words_label.modulate = Color("#ffe082") if (is_unique and multiplier >= 4) else Color(0.88, 0.92, 0.99, 0.90)

	var delta_color := Color("#99f1d4")
	if multiplier >= 6:
		delta_color = Color("#ff8ab8")
	elif multiplier >= 4:
		delta_color = Color("#ffd54f")
	elif multiplier >= 2:
		delta_color = Color("#ffe082")
	elif points <= 0:
		delta_color = Color(0.76, 0.80, 0.90, 0.72)

	if _delta_label != null:
		if points > 0 and multiplier > 1:
			_delta_label.text = "+%d · %d×" % [points, multiplier]
		elif points > 0:
			_delta_label.text = "+%d" % points
		else:
			_delta_label.text = "0"
		_delta_label.modulate = delta_color
		_delta_label.visible = true
		if is_inside_tree():
			if _delta_tween != null and _delta_tween.is_valid():
				_delta_tween.kill()
			_delta_label.pivot_offset = _delta_label.size * 0.5
			_delta_label.scale = Vector2.ONE * 1.25
			_delta_tween = create_tween()
			_delta_tween.tween_property(_delta_label, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			_delta_tween.tween_interval(maxf(0.18, anim_duration * 0.9))
			_delta_tween.tween_property(_delta_label, "modulate:a", 0.0, 0.18)

	if not is_inside_tree():
		_set_counted_score(float(running_score))
		if _growth_bar != null:
			_growth_bar.value = float(running_score)
		return

	if _tween != null and _tween.is_valid():
		_tween.kill()
	pivot_offset = size * 0.5
	var punch := 1.055 if multiplier >= 4 else (1.035 if is_unique else 1.02)
	scale = Vector2.ONE * punch
	_tween = create_tween().set_parallel(true)
	_tween.tween_property(self, "scale", Vector2.ONE, maxf(0.16, anim_duration)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_tween.tween_method(_set_counted_score, float(prev_score), float(running_score), maxf(0.14, anim_duration)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	if _growth_bar != null:
		_tween.tween_property(_growth_bar, "value", float(running_score), maxf(0.16, anim_duration)).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	if _score_label != null:
		_score_label.modulate = delta_color if multiplier >= 2 else Color.WHITE
		_score_label.pivot_offset = _score_label.size * 0.5
		_score_label.scale = Vector2.ONE * (1.24 if multiplier >= 4 else 1.14)
		_tween.tween_property(_score_label, "scale", Vector2.ONE, maxf(0.16, anim_duration)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func set_live_rank(rank: int, is_leader: bool, climbed: bool) -> void:
	if _rank_label != null:
		_rank_label.text = "#%d" % rank
		_rank_label.modulate = Color("#ffd54f") if is_leader else Color(0.78, 0.84, 0.96, 0.9)
	if _crown != null:
		var show_crown := is_leader and running_score > 0
		_crown.visible = show_crown
		_crown.set_animated(show_crown)
	if climbed and is_inside_tree():
		if _rank_tween != null and _rank_tween.is_valid():
			_rank_tween.kill()
		modulate = Color(1.16, 1.10, 0.86, 1.0)
		_rank_tween = create_tween()
		_rank_tween.tween_property(self, "modulate", Color.WHITE, 0.34).set_trans(Tween.TRANS_SINE)


func set_final_words_summary(
	unique_words: PackedStringArray,
	duplicate_words: PackedStringArray = PackedStringArray(),
	word_scores: Dictionary = {}
) -> void:
	if _words_label == null:
		return
	var uniq_list: Array[String] = []
	for w in unique_words:
		uniq_list.append(w)
	if not word_scores.is_empty():
		uniq_list.sort_custom(func(a: String, b: String) -> bool:
			var pa := int((word_scores.get(a, {}) as Dictionary).get("points", 0))
			var pb := int((word_scores.get(b, {}) as Dictionary).get("points", 0))
			if pa != pb:
				return pa > pb
			if a.length() != b.length():
				return a.length() > b.length()
			return a < b
		)

	var parts := PackedStringArray()
	if not uniq_list.is_empty():
		var fmt_uniq := PackedStringArray()
		for w in uniq_list:
			var info: Dictionary = word_scores.get(w, {}) as Dictionary
			var pts := int(info.get("points", 0))
			var mult := int(info.get("multiplier", 1))
			if mult >= 2 and pts > 0:
				fmt_uniq.append("%s (+%d · %d×)" % [w.to_upper(), pts, mult])
			else:
				fmt_uniq.append(w.to_upper())
		parts.append("   ".join(fmt_uniq))
	if not duplicate_words.is_empty():
		var fmt_dup := PackedStringArray()
		for w in duplicate_words:
			fmt_dup.append(w.to_upper())
		parts.append("Shared: " + ", ".join(fmt_dup))
	if parts.is_empty():
		_words_label.text = "No words found"
		_words_label.modulate = Color(0.75, 0.78, 0.86, 0.65)
	else:
		_words_label.text = "   ·   ".join(parts)
		_words_label.modulate = Color(0.86, 0.90, 0.98, 0.88)


func animate_unveil(target_score: int, count_duration: float = 0.72) -> Tween:
	final_score = target_score
	running_score = target_score
	_display_score = 0
	_kill_tweens()
	modulate.a = 0.0
	pivot_offset = size * 0.5
	scale = Vector2.ONE * 0.92
	_tween = create_tween()
	_tween.set_parallel(true)
	_tween.tween_property(self, "modulate:a", 1.0, 0.24).set_trans(Tween.TRANS_SINE)
	_tween.tween_property(self, "scale", Vector2.ONE * 1.03, 0.24).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_tween.tween_method(_set_counted_score, 0.0, float(target_score), maxf(0.18, count_duration)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_tween.set_parallel(false)
	_tween.tween_callback(func() -> void:
		if not is_instance_valid(self):
			return
		_set_counted_score(float(target_score))
		if _score_label != null:
			_score_label.pivot_offset = _score_label.size * 0.5
			_score_label.scale = Vector2.ONE * 1.28
			create_tween().tween_property(_score_label, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	)
	_tween.tween_property(self, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_SINE)
	return _tween


func set_final_standing(rank: int, target_score: int, is_winner: bool, max_score: int = -1) -> void:
	final_score = target_score
	running_score = target_score
	_display_score = target_score
	_kill_tweens()
	modulate = Color.WHITE if is_winner else Color(0.88, 0.90, 0.95, 0.92)
	scale = Vector2.ONE
	if _delta_label != null:
		_delta_label.visible = false
	if _rank_label != null:
		_rank_label.text = "#%d" % rank
		_rank_label.modulate = Color("#ffd54f") if is_winner else Color(0.78, 0.84, 0.96, 0.9)
	if _crown != null:
		_crown.visible = is_winner
		_crown.set_animated(is_winner)
	if _score_label != null:
		_score_label.scale = Vector2.ONE
		_score_label.text = "%d pt%s" % [target_score, "" if target_score == 1 else "s"]
		_score_label.modulate = Color("#ffe082") if is_winner else Color.WHITE
	if _growth_bar != null:
		if max_score >= 0:
			_growth_bar.max_value = float(maxi(1, max_score))
		elif _growth_bar.max_value < float(target_score):
			_growth_bar.max_value = float(maxi(1, target_score))
		_growth_bar.value = float(target_score)
		_growth_bar.modulate = Color("#ffd54f") if is_winner else _tint


func set_spotlight(active: bool) -> void:
	pivot_offset = size * 0.5
	var target_scale := Vector2.ONE * (1.03 if active else 1.0)
	var target_mod := Color(1.08, 1.06, 0.96, 1.0) if active else Color(0.92, 0.94, 0.98, 0.96)
	var tw := create_tween().set_parallel(true)
	tw.tween_property(self, "scale", target_scale, 0.18).set_trans(Tween.TRANS_SINE)
	tw.tween_property(self, "modulate", target_mod, 0.18).set_trans(Tween.TRANS_SINE)


func _kill_tweens() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
		_tween = null
	if _delta_tween != null and _delta_tween.is_valid():
		_delta_tween.kill()
		_delta_tween = null
	if _rank_tween != null and _rank_tween.is_valid():
		_rank_tween.kill()
		_rank_tween = null


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		pivot_offset = size * 0.5


func _set_counted_score(val: float) -> void:
	_display_score = roundi(val)
	if _score_label != null:
		_score_label.text = "%d pt%s" % [_display_score, "" if _display_score == 1 else "s"]