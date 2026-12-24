class_name SoloGame
extends Control

@export var config: BoardConfig

# A local controller preview uses the same board without the solo clock.
var player_preview: bool = false

var _dictionary := WordDictionary.new()
var _board: BoardData
var _found_words: Dictionary = {}
var _score := 0
var _time_remaining := 0.0
var _round_active := false
var _feedback_tween: Tween

@onready var _play: VBoxContainer = $SafeMargin/MainVBox
@onready var _player: PlayerBoard = $SafeMargin/MainVBox/ContentBox/BoardSection/BoardAspect/BoardFrame
@onready var _timer_label: Label = $SafeMargin/MainVBox/TopBar/TimerLabel
@onready var _score_label: Label = $SafeMargin/MainVBox/TopBar/ScoreLabel
@onready var _word_count_label: Label = $SafeMargin/MainVBox/TopBar/WordCountLabel
@onready var _feedback: Label = $SafeMargin/MainVBox/WordBar/FeedbackLabel
@onready var _overlay: CenterContainer = $RoundOverOverlay
@onready var _panel: VBoxContainer = $RoundOverOverlay/SummaryPanel/Margin/VBox
@onready var _size_option: OptionButton = _panel.get_node("Options/SizeOption")
@onready var _no_fold_check: CheckButton = _panel.get_node("Options/NoFoldCheck")
@onready var _words: Label = _panel.get_node("FoundScroll/Words")


func _ready() -> void:
	config = config.duplicate() if config else BoardConfig.new()
	_timer_label.visible = not player_preview
	_score_label.visible = not player_preview
	$SafeMargin/MainVBox/TopBar/Preview.visible = player_preview
	_panel.get_node("Options").visible = not player_preview
	_panel.get_node("NewBoardButton").visible = not player_preview
	if not _dictionary.load_from_file():
		_player.set_input_enabled(false)
		_feedback.text = "Dictionary missing"
		return
	start_round()


func start_round(seed_value: int = -1) -> void:
	_board = BoardGenerator.generate(config, _dictionary, seed_value)
	_found_words.clear()
	_score = 0
	_time_remaining = float(config.round_seconds)
	_round_active = true
	_overlay.hide()
	_play.show()
	_player.setup(_board)
	_update_hud()


func get_board_data() -> BoardData:
	return _board


func get_score() -> int:
	return _score


func get_found_words() -> Dictionary:
	return _found_words.duplicate()


func get_time_remaining() -> float:
	return _time_remaining


func _process(delta: float) -> void:
	if not _round_active or _overlay.visible or player_preview:
		return
	var before := ceili(_time_remaining)
	_time_remaining = maxf(0.0, _time_remaining - delta)
	if before != ceili(_time_remaining):
		_update_hud()
	if _time_remaining <= 0.0:
		_finish_round()


func _update_hud() -> void:
	var seconds := ceili(_time_remaining)
	_timer_label.text = "%d:%02d" % [floori(seconds / 60.0), seconds % 60]
	_score_label.text = "%d pts" % _score
	_word_count_label.text = "%d word%s" % [_found_words.size(), "" if _found_words.size() == 1 else "s"]


func _on_preview_changed(word: String) -> void:
	if _feedback_tween:
		_feedback_tween.kill()
	_feedback.text = word
	_feedback.modulate = Color.WHITE
	_feedback.scale = Vector2.ONE


func _on_word_submitted(path: PackedInt32Array) -> void:
	if not _round_active or _overlay.visible:
		return
	var result := WordScorer.validate_submission(path, _board, _dictionary, _found_words, config.min_word_length)
	var word: String = result.word
	if result.accepted:
		_found_words[word] = result.score
		_score += result.score
		_update_hud()
		_feedback.text = "%s   +%d" % [word.to_upper(), result.score]
		_feedback.modulate = Color("#95f4df")
		_feedback.pivot_offset = _feedback.size * 0.5
		_feedback.scale = Vector2.ONE * 0.7
	else:
		match result.reason:
			"too_short":
				_feedback.text = "Too short"
			"already_found":
				_feedback.text = "Already found"
			_:
				_feedback.text = "Try again"
	_feedback_tween = create_tween()
	_feedback_tween.tween_property(_feedback, "scale", Vector2.ONE, 0.26).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_feedback_tween.tween_interval(0.75)
	_feedback_tween.tween_property(_feedback, "modulate:a", 0.0, 0.22)


func _on_menu_pressed() -> void:
	_size_option.select(config.grid_size - 5)
	_no_fold_check.set_pressed_no_signal(not config.fold_enabled)
	_player.set_input_enabled(false)
	_play.hide()
	_overlay.show()
	_panel.get_node("SummaryTitle").text = "Paused" if _round_active else "Time’s up!"
	_panel.get_node("SummaryStats").text = "%d points   ·   %s" % [_score, _word_count_label.text]
	_panel.get_node("Options").visible = _round_active and not player_preview
	_panel.get_node("NewBoardButton").visible = _round_active and not player_preview
	_panel.get_node("PlayAgainButton").text = "Resume" if _round_active else "Play Again"
	_panel.get_node("PlayAgainButton").grab_focus()
	_panel.get_node("FoundScroll").visible = not _found_words.is_empty()
	_words.text = "   ·   ".join(_found_words.keys()).to_upper()


func _on_play_again_pressed() -> void:
	if not _round_active:
		start_round()
		return
	_overlay.hide()
	_play.show()
	_player.set_input_enabled(true)


func _on_new_board_pressed() -> void:
	config.grid_size = 5 + _size_option.selected
	config.fold_enabled = not _no_fold_check.button_pressed
	start_round()


func _on_title_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/title_screen.tscn")


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		if not _overlay.visible:
			_on_menu_pressed()
		elif _round_active:
			_on_play_again_pressed()
		else:
			_on_title_pressed()


func _finish_round() -> void:
	_round_active = false
	_on_menu_pressed()
	var longest := ""
	for word: String in _found_words:
		if word.length() > longest.length():
			longest = word
	var possible := WordSolver.find_words(_board.front_letters, _board.grid_size, _dictionary, config.min_word_length, 500)
	var count := "500+" if possible.size() >= 500 else str(possible.size())
	var summary: Label = _panel.get_node("SummaryStats")
	summary.text += "\n%s possible before folding" % count
	if not longest.is_empty():
		summary.text += "\nLongest word   %s" % longest.to_upper()
