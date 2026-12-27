extends PanelContainer

@onready var _name: Label = $Margin/Stack/NameRow/Name
@onready var _crown: WinnerCrown = $Margin/Stack/NameRow/Crown
@onready var _status: Label = $Margin/Stack/Status
@onready var _spark: Label = $Effects/Burst

var player_id: String = ""
var display_name: String = ""
var tint_color: Color = Color.WHITE
var words: PackedStringArray
var score: int = 0
var _animation: Tween
var _winner_pulse: Tween
var _reconnect_tween: Tween
var _status_token: int = 0
var _burst := 1.0


func setup(nickname: String, tint: Color, initial_status: String = "Arriving…", id: String = "") -> void:
	player_id = id if not id.is_empty() else nickname.to_lower()
	display_name = nickname
	tint_color = tint
	_name.text = nickname
	_name.modulate = tint
	_spark.modulate = tint
	_spark.text = "!"
	_status.text = initial_status
	_status.modulate = Color.WHITE
	if _crown != null:
		_crown.visible = false
		_crown.set_animated(false)


func set_status(text: String) -> void:
	_status_token += 1
	_status.text = text


func set_compact(compact: bool) -> void:
	custom_minimum_size.x = 114.0 if compact else 168.0
	_name.add_theme_font_size_override("font_size", 26 if compact else 34)
	_status.add_theme_font_size_override("font_size", 18 if compact else 23)


func start() -> void:
	_status_token += 1
	words.clear()
	score = 0
	if _winner_pulse != null and _winner_pulse.is_valid():
		_winner_pulse.kill()
	if _reconnect_tween != null and _reconnect_tween.is_valid():
		_reconnect_tween.kill()
	if _crown != null:
		_crown.visible = false
		_crown.set_animated(false)
	modulate = Color.WHITE
	scale = Vector2.ONE
	_status.modulate = Color.WHITE
	_status.text = "Playing…"
	_spark.hide()


func celebrate(word: String) -> void:
	if not word.is_empty():
		words.append(word)
		score += WordScorer.score_word(word)
	_status_token += 1
	var my_token := _status_token
	_status.text = word.to_upper() + "!" if not word.is_empty() else "Word!"
	var available := custom_minimum_size.x - 32.0
	var font := _status.get_theme_font("font")
	var font_size := 18 if custom_minimum_size.x < 150.0 else 23
	var width := font.get_string_size(_status.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	_status.add_theme_font_size_override("font_size", maxi(10, int(font_size * minf(1.0, available / maxf(width, 1.0)))))
	if _animation != null and _animation.is_valid():
		_animation.kill()
	_spark.text = "!"
	_spark.show()
	_spark.modulate = tint_color
	_spark.modulate.a = 1.0
	_spark.position = Vector2(size.x - 54.0, 0.0)
	pivot_offset = size * 0.5
	scale = Vector2.ONE * 0.93
	_animation = create_tween().set_parallel()
	_animation.tween_property(self, "scale", Vector2.ONE * 1.1, 0.19).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_animation.tween_method(_scatter, 0.0, 1.0, 0.52)
	_animation.tween_property(_spark, "position:y", -57.0, 0.74).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_animation.tween_property(_spark, "modulate:a", 0.0, 0.28).set_delay(0.46)
	_animation.tween_property(self, "scale", Vector2.ONE, 0.25).set_delay(0.19).set_trans(Tween.TRANS_SINE)
	if is_inside_tree():
		get_tree().create_timer(1.6).timeout.connect(func() -> void:
			if my_token == _status_token and is_inside_tree():
				_status.add_theme_font_size_override("font_size", 18 if custom_minimum_size.x < 150.0 else 23)
				_status.text = "Playing…"
		)


func set_waiting_for_reveal() -> void:
	_status_token += 1
	if _animation != null and _animation.is_valid():
		_animation.kill()
	if _winner_pulse != null and _winner_pulse.is_valid():
		_winner_pulse.kill()
	_spark.hide()
	_burst = 1.0
	queue_redraw()
	if _crown != null:
		_crown.visible = false
		_crown.set_animated(false)
	modulate = Color.WHITE
	_status.modulate = Color(1.0, 0.92, 0.72, 1.0)
	_status.text = "???"
	pivot_offset = size * 0.5
	var tw := create_tween()
	tw.tween_property(self, "scale", Vector2.ONE * 1.06, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_SINE)


func prepare_live_reveal() -> void:
	_status.add_theme_font_size_override("font_size", 18 if custom_minimum_size.x < 150.0 else 23)
	_status_token += 1
	score = 0
	if _animation != null and _animation.is_valid():
		_animation.kill()
	if _winner_pulse != null and _winner_pulse.is_valid():
		_winner_pulse.kill()
	_spark.hide()
	_burst = 1.0
	queue_redraw()
	if _crown != null:
		_crown.visible = false
		_crown.set_animated(false)
	modulate = Color.WHITE
	scale = Vector2.ONE
	_status.modulate = Color(0.95, 0.98, 1.0, 1.0)
	_status.text = "0 pts"


func add_reveal_points(points: int, _word: String = "", multiplier: int = 1) -> void:
	_status_token += 1
	score += points
	_status.text = "%d pt%s" % [score, "" if score == 1 else "s"]
	_status.modulate = Color("#ffd54f") if multiplier >= 4 else (Color("#ffe082") if multiplier >= 2 else Color.WHITE)
	if _animation != null and _animation.is_valid():
		_animation.kill()
	_spark.text = "+%d · %d×!" % [points, multiplier] if (points > 0 and multiplier > 1) else ("+%d" % points if points > 0 else "0")
	_spark.modulate = Color("#ffd54f") if multiplier >= 2 else tint_color
	_spark.modulate.a = 1.0
	_spark.show()
	_spark.position = Vector2(maxf(8.0, size.x * 0.5 - 32.0), 2.0)
	pivot_offset = size * 0.5
	var peak := 1.16 if multiplier >= 4 else (1.10 if multiplier >= 2 else 1.05)
	scale = Vector2.ONE * 0.95
	_animation = create_tween().set_parallel(true)
	_animation.tween_property(self, "scale", Vector2.ONE * peak, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_animation.tween_property(self, "scale", Vector2.ONE, 0.20).set_delay(0.14).set_trans(Tween.TRANS_SINE)
	_animation.tween_method(_scatter, 0.0, 1.0, 0.36 if multiplier >= 2 else 0.24)
	_animation.tween_property(_spark, "position:y", -44.0, 0.50).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_animation.tween_property(_spark, "modulate:a", 0.0, 0.20).set_delay(0.30)


func reveal_score(final_score: int, duration: float = 0.72) -> Tween:
	_status_token += 1
	score = final_score
	if _animation != null and _animation.is_valid():
		_animation.kill()
	_spark.hide()
	modulate = Color.WHITE
	_status.modulate = Color(0.95, 0.98, 1.0, 1.0)
	pivot_offset = size * 0.5
	_animation = create_tween()
	_animation.tween_method(func(val: float) -> void:
		var rv := roundi(val)
		_status.text = "%d pt%s" % [rv, "" if rv == 1 else "s"]
	, 0.0, float(final_score), maxf(0.18, duration)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_animation.parallel().tween_method(_scatter, 0.0, 1.0, maxf(0.45, duration))
	_animation.tween_callback(func() -> void:
		_status.text = "%d pt%s" % [final_score, "" if final_score == 1 else "s"]
	)
	_animation.tween_property(self, "scale", Vector2.ONE * 1.12, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_animation.tween_property(self, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_SINE)
	return _animation


func set_placement(rank: int, final_score: int, is_winner: bool) -> void:
	_status_token += 1
	score = final_score
	if _animation != null and _animation.is_valid():
		_animation.kill()
	if _winner_pulse != null and _winner_pulse.is_valid():
		_winner_pulse.kill()
	_spark.hide()
	_status.text = "#%d · %d pt%s" % [rank, final_score, "" if final_score == 1 else "s"]
	if is_winner:
		modulate = Color.WHITE
		_status.modulate = Color("#ffe082")
		if _crown != null:
			_crown.visible = true
			_crown.set_animated(true)
		pivot_offset = size * 0.5
		_winner_pulse = create_tween().set_loops()
		_winner_pulse.tween_property(self, "scale", Vector2.ONE * 1.045, 0.65).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		_winner_pulse.tween_property(self, "scale", Vector2.ONE, 0.65).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	else:
		scale = Vector2.ONE
		modulate = Color(0.85, 0.87, 0.92, 0.92)
		_status.modulate = Color(0.86, 0.90, 0.98, 0.88)
		if _crown != null:
			_crown.visible = false
			_crown.set_animated(false)


func finish() -> void:
	_status_token += 1
	_status.text = "%d pt%s" % [score, "" if score == 1 else "s"]
	_spark.hide()


func animate_join() -> void:
	visible = true
	if _animation != null and _animation.is_valid():
		_animation.kill()
	pivot_offset = (size if size.x > 1.0 else custom_minimum_size) * 0.5
	scale = Vector2.ONE * 0.45
	modulate = Color(1.0, 1.0, 1.0, 0.0)
	_animation = create_tween().set_parallel(true)
	_animation.tween_property(self, "scale", Vector2.ONE, 0.34).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_animation.tween_property(self, "modulate:a", 1.0, 0.24).set_trans(Tween.TRANS_SINE)


func animate_leave(on_done: Callable = Callable()) -> void:
	_status_token += 1
	_status.text = "Left"
	if _animation != null and _animation.is_valid():
		_animation.kill()
	if _winner_pulse != null and _winner_pulse.is_valid():
		_winner_pulse.kill()
	if _reconnect_tween != null and _reconnect_tween.is_valid():
		_reconnect_tween.kill()
	pivot_offset = (size if size.x > 1.0 else custom_minimum_size) * 0.5
	_animation = create_tween()
	_animation.set_parallel(true)
	_animation.tween_property(self, "scale", Vector2.ONE * 0.5, 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	_animation.tween_property(self, "modulate:a", 0.0, 0.26).set_trans(Tween.TRANS_SINE)
	_animation.set_parallel(false)
	_animation.tween_callback(func() -> void:
		if on_done.is_valid():
			on_done.call()
	)


func set_connection_status(connected: bool) -> void:
	_status_token += 1
	if _reconnect_tween != null and _reconnect_tween.is_valid():
		_reconnect_tween.kill()
		_reconnect_tween = null
	if not connected:
		_status.text = "Reconnecting…"
		_reconnect_tween = create_tween().set_loops()
		_reconnect_tween.tween_property(self, "modulate:a", 0.45, 0.55).set_trans(Tween.TRANS_SINE)
		_reconnect_tween.tween_property(self, "modulate:a", 0.85, 0.55).set_trans(Tween.TRANS_SINE)
	else:
		modulate.a = 1.0
		var my_token := _status_token
		_status.text = "Back!"
		pivot_offset = (size if size.x > 1.0 else custom_minimum_size) * 0.5
		scale = Vector2.ONE * 0.90
		var tw := create_tween()
		tw.tween_property(self, "scale", Vector2.ONE, 0.26).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		if is_inside_tree():
			get_tree().create_timer(0.9).timeout.connect(func() -> void:
				if my_token == _status_token and is_inside_tree():
					_status.text = "Ready"
			)


func _scatter(progress: float) -> void:
	_burst = progress
	queue_redraw()


func _draw() -> void:
	if _burst >= 1.0:
		return
	var tint := _name.modulate
	tint.a = 1.0 - _burst * _burst
	for i in 10:
		var direction := Vector2.from_angle(TAU * (i + 0.5) / 10.0)
		var edge := size * 0.5 * (Vector2.ONE + direction)
		var point := edge + direction * (16.0 + _burst * 27.0)
		draw_line(point, point + direction * (1.0 - _burst) * 14.0, tint, 4.0, true)