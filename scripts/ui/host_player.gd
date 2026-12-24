extends PanelContainer

@onready var _name: Label = $Margin/Stack/Name
@onready var _status: Label = $Margin/Stack/Status
@onready var _spark: Label = $Effects/Burst

var words: PackedStringArray
var score: int
var _animation: Tween
var _burst := 1.0


func setup(nickname: String, tint: Color) -> void:
	_name.text = nickname
	_name.modulate = tint
	_spark.modulate = tint
	_status.text = "Ready"


func set_compact(compact: bool) -> void:
	custom_minimum_size.x = 114.0 if compact else 168.0
	_name.add_theme_font_size_override("font_size", 26 if compact else 34)
	_status.add_theme_font_size_override("font_size", 18 if compact else 23)


func start() -> void:
	words.clear()
	score = 0
	_status.text = "0 words"


func celebrate(word: String) -> void:
	words.append(word)
	score += WordScorer.score_word(word)
	_status.text = "%d word%s" % [words.size(), "" if words.size() == 1 else "s"]
	if _animation:
		_animation.kill()
	_spark.show()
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


func finish() -> void:
	_status.text = "%d pts" % score
	_spark.hide()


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
