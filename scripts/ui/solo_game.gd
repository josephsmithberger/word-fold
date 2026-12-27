class_name SoloGame
extends Control

const NetClientScript := preload("res://scripts/net/net_client.gd")
const RECORDS_PATH := "user://solo_records.cfg"

@export var config: BoardConfig

# A local controller preview uses the same board without the solo clock.
var player_preview: bool = false
var online_multiplayer: bool = false

var _dictionary := WordDictionary.new()
var _board: BoardData
var _found_words: Dictionary = {}
var _score := 0
var _time_remaining := 0.0
var _round_active := false
var _feedback_tween: Tween
var _reveal_token: int = 0
var _last_reveal_state: Dictionary = {}
var _timer_base_color := Color(1.0, 0.92, 0.74, 1.0)

@onready var _play: VBoxContainer = $SafeMargin/MainVBox
@onready var _player: PlayerBoard = $SafeMargin/MainVBox/ContentBox/BoardSection/BoardAspect/BoardFrame
@onready var _timer_label: Label = $SafeMargin/MainVBox/TopBar/TimerLabel
@onready var _score_label: Label = $SafeMargin/MainVBox/TopBar/ScoreLabel
@onready var _word_count_label: Label = $SafeMargin/MainVBox/TopBar/WordCountLabel
@onready var _preview_label: Label = $SafeMargin/MainVBox/TopBar/Preview
@onready var _feedback: Label = $SafeMargin/MainVBox/WordBar/FeedbackLabel
@onready var _overlay: CenterContainer = $RoundOverOverlay
@onready var _panel: VBoxContainer = $RoundOverOverlay/SummaryPanel/Margin/VBox
@onready var _summary_title: Label = _panel.get_node("SummaryTitle")
@onready var _summary_stats: Label = _panel.get_node("SummaryStats")
@onready var _showcase: VBoxContainer = _panel.get_node("WinnerShowcase")
@onready var _crown: WinnerCrown = _showcase.get_node("BadgeRow/Crown")
@onready var _rank_badge: Label = _showcase.get_node("BadgeRow/RankBadge")
@onready var _best_badge: Label = _showcase.get_node("BadgeRow/BestBadge")
@onready var _winner_env: WorldEnvironment = _showcase.get_node("CharacterAspect/CharacterView/CharacterViewport/StageRig/Env")
@onready var _winner_char: PlayerCharacter = _showcase.get_node("CharacterAspect/CharacterView/CharacterViewport/StageRig/PlayerCharacter")
@onready var _score_counter: Label = _showcase.get_node("ScoreCounter")
@onready var _skip_reveal_btn: Button = _showcase.get_node("SkipRevealButton")
@onready var _play_again_btn: Button = _panel.get_node("PlayAgainButton")
@onready var _found_scroll: ScrollContainer = _panel.get_node("FoundScroll")
@onready var _size_option: OptionButton = _panel.get_node("Options/SizeOption")
@onready var _no_fold_check: CheckButton = _panel.get_node("Options/NoFoldCheck")
@onready var _words: Label = _panel.get_node("FoundScroll/Words")
@onready var _confetti: ConfettiOverlay = $Confetti
@onready var _toast: EventToast = $ToastAnchor/Toast
@onready var _countdown: RoundCountdownOverlay = $Countdown


func _ready() -> void:
	if (OS.has_feature("web") or RenderingServer.get_current_rendering_method() == "gl_compatibility") and _winner_env != null and _winner_env.environment != null:
		var wenv := _winner_env.environment.duplicate() as Environment
		wenv.tonemap_mode = Environment.TONE_MAPPER_FILMIC
		wenv.ambient_light_energy = 0.82
		wenv.tonemap_exposure = 1.0
		_winner_env.environment = wenv
	config = config.duplicate() if config else BoardConfig.new()
	_timer_base_color = _timer_label.modulate
	if online_multiplayer:
		_timer_label.visible = true
		_score_label.visible = true
		_word_count_label.visible = true
		_preview_label.visible = true
		_preview_label.text = "%s · %s" % [
			CharacterStore.local_profile.display_name if CharacterStore.has_local_profile() else "Player",
			NetClient.room_code
		]
		_preview_label.modulate = Color("#99f1d4") if NetClient.is_socket_connected() else Color("#ffcf88")
		_panel.get_node("Options").visible = false
		_panel.get_node("NewBoardButton").visible = false
		_panel.get_node("Title").text = "Leave Room"
		_player.side_folded.connect(_on_local_side_folded)
		NetClient.connection_state_changed.connect(_on_net_connection_state_changed)
		NetClient.fold_updated.connect(_on_net_fold_updated)
		NetClient.word_result_received.connect(_on_net_word_result)
		NetClient.round_started.connect(_on_net_round_started)
		NetClient.round_ended.connect(_on_round_ended)
		NetClient.round_results_received.connect(_on_net_round_results)
		NetClient.player_joined.connect(_on_net_player_joined)
		NetClient.player_left.connect(_on_net_player_left)
		NetClient.room_closed.connect(_on_net_room_closed)
		if NetClient.room_phase == "results" and not NetClient.last_results.is_empty():
			_on_net_round_results(NetClient.last_results)
		elif NetClient.room_phase == "revealing":
			_on_round_ended()
		elif NetClient.current_board != null:
			var show_cd := not NetClient.has_round_started_on_server()
			on_network_round_start(NetClient.current_board, NetClient.current_round_seconds, show_cd)
			if not NetClient.my_round_words.is_empty():
				for w in NetClient.my_round_words:
					var pts := WordScorer.score_word(w, config.min_word_length)
					_found_words[w] = pts
					_score += pts
				_update_hud()
		return
	_timer_label.visible = not player_preview
	_score_label.visible = not player_preview
	_preview_label.visible = player_preview
	if player_preview:
		_preview_label.text = CharacterStore.local_profile.display_name if CharacterStore.has_local_profile() else "Online"
	_panel.get_node("Options").visible = not player_preview
	_panel.get_node("NewBoardButton").visible = not player_preview
	if not _dictionary.load_from_file():
		_player.set_input_enabled(false)
		_feedback.text = "Dictionary missing"
		return
	start_round()


func _exit_tree() -> void:
	if not online_multiplayer:
		return
	if NetClient.connection_state_changed.is_connected(_on_net_connection_state_changed):
		NetClient.connection_state_changed.disconnect(_on_net_connection_state_changed)
	if NetClient.fold_updated.is_connected(_on_net_fold_updated):
		NetClient.fold_updated.disconnect(_on_net_fold_updated)
	if NetClient.word_result_received.is_connected(_on_net_word_result):
		NetClient.word_result_received.disconnect(_on_net_word_result)
	if NetClient.round_started.is_connected(_on_net_round_started):
		NetClient.round_started.disconnect(_on_net_round_started)
	if NetClient.round_results_received.is_connected(_on_net_round_results):
		NetClient.round_results_received.disconnect(_on_net_round_results)
	if NetClient.player_joined.is_connected(_on_net_player_joined):
		NetClient.player_joined.disconnect(_on_net_player_joined)
	if NetClient.player_left.is_connected(_on_net_player_left):
		NetClient.player_left.disconnect(_on_net_player_left)
	if NetClient.room_closed.is_connected(_on_net_room_closed):
		NetClient.room_closed.disconnect(_on_net_room_closed)


func start_round(seed_value: int = -1) -> void:
	_reveal_token += 1
	if _confetti != null:
		_confetti.stop_celebration()
		_confetti.clear()
	if _countdown != null:
		_countdown.cancel()
	_showcase.hide()
	_crown.set_animated(false)
	_timer_label.modulate = _timer_base_color
	_timer_label.scale = Vector2.ONE
	_board = BoardGenerator.generate(config, _dictionary, seed_value)
	_found_words.clear()
	_score = 0
	_time_remaining = float(config.round_seconds)
	_round_active = true
	_overlay.hide()
	_play.show()
	_player.setup(_board)
	_player.pivot_offset = _player.size * 0.5
	_player.scale = Vector2.ONE * 0.94
	_player.modulate.a = 0.0
	var pop := create_tween().set_parallel(true)
	pop.tween_property(_player, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	pop.tween_property(_player, "modulate:a", 1.0, 0.18).set_trans(Tween.TRANS_SINE)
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
	if not _round_active or player_preview:
		return
	if online_multiplayer:
		if NetClient.current_ends_at_ms > 0:
			var before_net := ceili(_time_remaining)
			_time_remaining = NetClient.get_round_remaining_seconds()
			if before_net != ceili(_time_remaining):
				Sfx.clock_tick(ceili(_time_remaining))
				_update_hud()
			if _time_remaining <= 0.0:
				_player.set_input_enabled(false)
		return
	if _overlay.visible:
		return
	var before := ceili(_time_remaining)
	_time_remaining = maxf(0.0, _time_remaining - delta)
	if before != ceili(_time_remaining):
		Sfx.clock_tick(ceili(_time_remaining))
		_update_hud()
	if _time_remaining <= 0.0:
		_finish_round()


func _update_hud() -> void:
	var seconds := ceili(_time_remaining)
	_timer_label.text = "%d:%02d" % [floori(seconds / 60.0), seconds % 60]
	if _round_active and not player_preview and seconds <= 10 and seconds > 0:
		_timer_label.modulate = Color("#ff8a80") if seconds % 2 == 1 else Color("#ffcf88")
		_timer_label.pivot_offset = _timer_label.size * 0.5
		_timer_label.scale = Vector2.ONE * 1.12
		create_tween().tween_property(_timer_label, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	else:
		_timer_label.modulate = _timer_base_color
		_timer_label.scale = Vector2.ONE
	_score_label.text = "%d pt%s" % [_score, "" if _score == 1 else "s"]
	_word_count_label.text = "%d word%s" % [_found_words.size(), "" if _found_words.size() == 1 else "s"]


func _on_preview_changed(word: String) -> void:
	if _feedback_tween:
		_feedback_tween.kill()
	_feedback.text = word
	_feedback.modulate = Color.WHITE
	_feedback.scale = Vector2.ONE


func _show_word_feedback(word: String, accepted: bool, reason: String, pts: int) -> void:
	if accepted:
		Sfx.word(pts)
	else:
		Sfx.play(Sfx.TAP, -7, 0.48)
	if _feedback_tween:
		_feedback_tween.kill()
	if accepted:
		var lmult := WordScorer.length_multiplier(word.length())
		if lmult > 1:
			_feedback.text = "%s   +%d  (%d×!)" % [word.to_upper(), pts, lmult]
			_feedback.modulate = Color("#ffd54f") if lmult >= 3 else Color("#ffe082")
			_feedback.pivot_offset = _feedback.size * 0.5
			_feedback.scale = Vector2.ONE * 0.58
			_feedback_tween = create_tween()
			_feedback_tween.tween_property(_feedback, "scale", Vector2.ONE * 1.1, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			_feedback_tween.tween_property(_feedback, "scale", Vector2.ONE, 0.14).set_trans(Tween.TRANS_SINE)
			_feedback_tween.tween_interval(0.85)
			_feedback_tween.tween_property(_feedback, "modulate:a", 0.0, 0.22)
			return
		_feedback.text = "%s   +%d" % [word.to_upper(), pts]
		_feedback.modulate = Color("#95f4df")
		_feedback.pivot_offset = _feedback.size * 0.5
		_feedback.scale = Vector2.ONE * 0.7
	else:
		_feedback.modulate = Color.WHITE
		_feedback.scale = Vector2.ONE
		match reason:
			"too_short":
				_feedback.text = "Too short"
			"already_found":
				_feedback.text = "Already found"
			"not_in_dictionary":
				_feedback.text = "Not a word"
			_:
				_feedback.text = "Try again"
	_feedback_tween = create_tween()
	_feedback_tween.tween_property(_feedback, "scale", Vector2.ONE, 0.26).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_feedback_tween.tween_interval(0.75)
	_feedback_tween.tween_property(_feedback, "modulate:a", 0.0, 0.22)


func _on_word_submitted(path: PackedInt32Array) -> void:
	if not _round_active or _overlay.visible:
		return
	if online_multiplayer:
		if _board == null or not _board.validate_path(path):
			_show_word_feedback("", false, "invalid_path", 0)
			return
		var local_word := _board.path_to_word(path)
		if local_word.length() < config.min_word_length:
			_show_word_feedback(local_word, false, "too_short", 0)
			return
		if _found_words.has(local_word):
			_show_word_feedback(local_word, false, "already_found", 0)
			return
		NetClient.send_submit_word(path)
		return
	var result := WordScorer.validate_submission(path, _board, _dictionary, _found_words, config.min_word_length)
	var word: String = result.word
	if result.accepted:
		_found_words[word] = result.score
		_score += result.score
		_update_hud()
	_show_word_feedback(word, result.accepted, result.reason, result.score)


func _on_menu_pressed() -> void:
	_reveal_token += 1
	if _confetti != null:
		_confetti.stop_celebration()
		_confetti.clear()
	_crown.set_animated(false)
	_size_option.select(config.grid_size - 5)
	_no_fold_check.set_pressed_no_signal(not config.fold_enabled)
	_player.set_input_enabled(false)
	_play.hide()
	_overlay.show()
	_showcase.hide()
	_summary_title.text = "Paused" if _round_active else "Time’s Up!"
	_summary_title.modulate = Color.WHITE
	_summary_stats.modulate.a = 1.0
	_summary_stats.text = "%d points   ·   %s" % [_score, _word_count_label.text]
	_panel.get_node("Options").visible = _round_active and not player_preview and not online_multiplayer
	_panel.get_node("NewBoardButton").visible = _round_active and not player_preview and not online_multiplayer
	_play_again_btn.visible = true
	if online_multiplayer and not _round_active:
		_play_again_btn.text = "Waiting for host…"
		_play_again_btn.disabled = true
	else:
		_play_again_btn.disabled = false
		_play_again_btn.text = "Resume" if _round_active else "Play Again"
		_play_again_btn.grab_focus()
	_found_scroll.modulate.a = 1.0
	_found_scroll.visible = not _found_words.is_empty()
	_words.text = "   ·   ".join(_found_words.keys()).to_upper()


func _on_play_again_pressed() -> void:
	if online_multiplayer and not _round_active:
		if NetClient.room_phase == "results":
			_reveal_token += 1
			get_tree().change_scene_to_file("res://scenes/player/waiting_room.tscn")
		return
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
	_reveal_token += 1
	if online_multiplayer:
		NetClient.leave_room()
	if _confetti != null:
		_confetti.stop_celebration()
	get_tree().change_scene_to_file("res://scenes/title_screen.tscn")


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		if not _overlay.visible:
			_on_menu_pressed()
		elif _round_active:
			_on_play_again_pressed()
		else:
			_on_title_pressed()


func _sync_winner_character() -> void:
	if _winner_char == null:
		return
	if CharacterStore.has_local_profile():
		var profile := CharacterStore.local_profile
		_winner_char.set_body_color(profile.body_color)
		if profile.face_image != null:
			_winner_char.set_face_image(profile.face_image)
		else:
			_winner_char.set_face_image(FacePatchBuilder.make_default_face(profile.body_color))
	else:
		var default_col := Color("#ffcf88")
		_winner_char.set_body_color(default_col)
		_winner_char.set_face_image(FacePatchBuilder.make_default_face(default_col))


func _load_best_score(grid_size: int) -> int:
	var cfg := ConfigFile.new()
	if cfg.load(RECORDS_PATH) != OK:
		return 0
	return int(cfg.get_value("best_scores", "grid_%d" % grid_size, 0))


func _save_best_score(grid_size: int, value: int) -> void:
	var cfg := ConfigFile.new()
	cfg.load(RECORDS_PATH)
	cfg.set_value("best_scores", "grid_%d" % grid_size, value)
	cfg.save(RECORDS_PATH)


func _finish_round() -> void:
	_round_active = false
	_reveal_token += 1
	var my_token := _reveal_token
	_player.set_input_enabled(false)
	_play.hide()
	_overlay.show()
	_panel.get_node("Options").visible = false
	_panel.get_node("NewBoardButton").visible = false
	_showcase.show()
	_sync_winner_character()

	var longest := ""
	for word: String in _found_words:
		if word.length() > longest.length():
			longest = word
	var possible := WordSolver.find_words(_board.front_letters, _board.grid_size, _dictionary, config.min_word_length)
	var count := str(possible.size())

	var prev_best := _load_best_score(config.grid_size)
	var is_new_best := _score > 0 and _score > prev_best
	if is_new_best:
		_save_best_score(config.grid_size, _score)
	var shown_best := _score if is_new_best else prev_best

	var stats_lines := PackedStringArray([
		"%s   ·   Best %d pts" % [_word_count_label.text, shown_best],
		"%s possible before folding" % count,
	])
	if not longest.is_empty():
		stats_lines.append("Longest word   %s" % longest.to_upper())
	var stats_text := "\n".join(stats_lines)

	var rank := WordScorer.get_solo_rank(_score)
	var celebrate_big := bool(rank["is_win"]) or is_new_best
	var title_text := "New Best!" if is_new_best else ("Great Run!" if bool(rank["is_win"]) else "Time’s Up!")
	var title_color := Color("#ffd54f") if celebrate_big else Color.WHITE

	_found_scroll.visible = not _found_words.is_empty()
	_words.text = "   ·   ".join(_found_words.keys()).to_upper()

	_last_reveal_state = {
		"title": title_text,
		"title_color": title_color,
		"score": _score,
		"badge": str(rank["title"]),
		"badge_color": rank["accent"] as Color,
		"show_crown": celebrate_big,
		"is_new_best": is_new_best,
		"celebrate_big": celebrate_big,
		"stats_text": stats_text,
	}
	_run_reveal_sequence(_last_reveal_state, my_token)
	_show_longest_missed(possible, longest.length(), _last_reveal_state)


func _show_longest_missed(front: Dictionary, captured_length: int, state: Dictionary) -> void:
	# Spread the searches across frames. Never change the player's actual folds.
	var best := ""
	var candidate := BoardData.new()
	candidate.grid_size = _board.grid_size
	candidate.fold_size = _board.fold_size
	candidate.front_letters = _board.front_letters
	candidate.back_letters = _board.back_letters
	for mask in range(16 if _board.fold_enabled else 1):
		var words := front
		if mask > 0:
			await get_tree().process_frame
			if not is_inside_tree() or _round_active or not is_same(state, _last_reveal_state):
				return
			for side in 4:
				candidate.folded_sides[side] = bool(mask & (1 << side))
			words = WordSolver.find_words(candidate.get_active_letters(), candidate.grid_size, _dictionary, config.min_word_length)
		for word: String in words:
			if word.length() > best.length():
				best = word
	if best.length() > captured_length:
		state["stats_text"] += "\nLongest missed word · " + best.to_upper()
		_summary_stats.text = state["stats_text"]


func _run_reveal_sequence(state: Dictionary, token: int) -> void:
	Sfx.play(Sfx.BELL, -9, 0.55)
	var target_score: int = int(state["score"])
	_summary_title.text = str(state["title"])
	_summary_title.modulate = state["title_color"] as Color
	_score_counter.text = "0 pts"
	_rank_badge.text = ""
	_crown.visible = false
	_crown.set_animated(false)
	_best_badge.visible = false
	_summary_stats.text = str(state["stats_text"])
	_summary_stats.modulate.a = 0.0
	_found_scroll.modulate.a = 0.0
	_play_again_btn.visible = false
	_play_again_btn.text = "Play Again"
	_skip_reveal_btn.visible = true

	var tw := create_tween()
	tw.tween_method(func(val: float) -> void:
		if token == _reveal_token:
			var rv := roundi(val)
			_score_counter.text = "%d pt%s" % [rv, "" if rv == 1 else "s"]
	, 0.0, float(target_score), 0.72).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	await tw.finished
	if token != _reveal_token or not is_inside_tree():
		return

	_score_counter.text = "%d pt%s" % [target_score, "" if target_score == 1 else "s"]
	_score_counter.pivot_offset = _score_counter.size * 0.5
	_score_counter.scale = Vector2.ONE * 1.24
	create_tween().tween_property(_score_counter, "scale", Vector2.ONE, 0.24).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

	_apply_final_showcase(state)
	var fade := create_tween().set_parallel(true)
	fade.tween_property(_summary_stats, "modulate:a", 1.0, 0.28).set_trans(Tween.TRANS_SINE)
	fade.tween_property(_found_scroll, "modulate:a", 1.0, 0.28).set_trans(Tween.TRANS_SINE)
	await fade.finished
	if token != _reveal_token or not is_inside_tree():
		return
	_play_again_btn.grab_focus()


func _apply_final_showcase(state: Dictionary) -> void:
	var target_score: int = int(state["score"])
	var show_crown: bool = bool(state["show_crown"])
	var celebrate_big: bool = bool(state["celebrate_big"])
	Sfx.rise(celebrate_big)
	_summary_title.text = str(state["title"])
	_summary_title.modulate = state["title_color"] as Color
	_score_counter.text = "%d pt%s" % [target_score, "" if target_score == 1 else "s"]
	_rank_badge.text = str(state["badge"])
	_rank_badge.modulate = state["badge_color"] as Color
	_crown.visible = show_crown
	_crown.set_animated(show_crown)
	_best_badge.visible = bool(state["is_new_best"])
	_summary_stats.text = str(state["stats_text"])
	_summary_stats.modulate.a = 1.0
	_found_scroll.modulate.a = 1.0
	_skip_reveal_btn.visible = false
	_play_again_btn.visible = true
	_play_again_btn.text = "Doodle" if online_multiplayer else "Play Again"

	if _winner_char != null:
		if celebrate_big:
			_winner_char.play_victory_loop()
		elif target_score > 0:
			_winner_char.play_celebrate()
		else:
			_winner_char.play_defeat()

	if _confetti != null:
		if celebrate_big:
			_confetti.start_celebration()
		elif target_score > 0:
			_confetti.burst(Vector2(0.5, 0.30), 32)


func _on_skip_reveal_pressed() -> void:
	if _last_reveal_state.is_empty():
		return
	_reveal_token += 1
	_apply_final_showcase(_last_reveal_state)
	_play_again_btn.grab_focus()


func on_network_round_start(board_data: BoardData, round_seconds: int = 90, show_countdown: bool = true) -> void:
	_reveal_token += 1
	var my_token := _reveal_token
	config.round_seconds = round_seconds
	_board = board_data
	_found_words.clear()
	_score = 0
	_time_remaining = float(round_seconds)
	_round_active = false
	_showcase.hide()
	_overlay.hide()
	_play.show()
	_player.setup(_board)
	_player.set_input_enabled(false)
	_update_hud()
	if show_countdown and _countdown != null:
		_countdown.play_countdown(PackedStringArray(["3", "2", "1", "FOLD!"]), Color("#ffe082"), func() -> void:
			if my_token != _reveal_token or not is_inside_tree():
				return
			_round_active = true
			_player.set_input_enabled(true)
		)
	else:
		_round_active = true
		_player.set_input_enabled(true)


func on_network_player_event(text: String, accent: Color = Color.WHITE) -> void:
	if _toast != null:
		_toast.show_event(text, accent, 2.2)


func set_connection_state(state: String) -> void:
	if not _preview_label.visible:
		return
	match state:
		"reconnecting":
			_preview_label.text = "Reconnecting…"
			_preview_label.modulate = Color("#ffcf88")
		"connected":
			_preview_label.text = CharacterStore.local_profile.display_name if CharacterStore.has_local_profile() else "Online"
			_preview_label.modulate = Color("#99f1d4")
		_:
			_preview_label.text = state
			_preview_label.modulate = Color.WHITE


func on_network_round_ended(rank: int, total_players: int, final_score: int, is_winner: bool) -> void:
	_round_active = false
	_reveal_token += 1
	var my_token := _reveal_token
	_player.set_input_enabled(false)
	_play.hide()
	_overlay.show()
	_panel.get_node("Options").visible = false
	_panel.get_node("NewBoardButton").visible = false
	_showcase.show()
	_sync_winner_character()
	_found_scroll.visible = not _found_words.is_empty()
	_words.text = "   ·   ".join(_found_words.keys()).to_upper()
	_last_reveal_state = {
		"title": "You Win!" if is_winner else "Round Complete!",
		"title_color": Color("#ffd54f") if is_winner else Color.WHITE,
		"score": final_score,
		"badge": "You Win! #1" if is_winner else "Finished #%d of %d" % [rank, total_players],
		"badge_color": Color("#ffd54f") if is_winner else Color("#b6caff"),
		"show_crown": is_winner,
		"is_new_best": false,
		"celebrate_big": is_winner,
		"stats_text": "%d word%s   ·   %d player%s" % [NetClient.my_round_words.size(), "" if NetClient.my_round_words.size() == 1 else "s", total_players, "" if total_players == 1 else "s"],
	}
	_run_reveal_sequence(_last_reveal_state, my_token)


func _on_local_side_folded(side: int, _folded: bool) -> void:
	if online_multiplayer:
		NetClient.send_toggle_fold(side)


func _on_net_connection_state_changed(state: String, _detail: String) -> void:
	set_connection_state(state)


func _on_net_fold_updated(side: int, folded: bool, _folded_sides: Array, pid: String) -> void:
	if not online_multiplayer:
		return
	if NetClient.current_fold_scope == "shared" or pid == NetClient.player_id:
		_player.apply_remote_fold(side, folded)


func _on_net_word_result(word: String, accepted: bool, reason: String, pts: int, _word_count: int) -> void:
	if not online_multiplayer:
		return
	if accepted:
		_found_words[word] = pts
		_score += pts
		_update_hud()
	_show_word_feedback(word, accepted, reason, pts)


func _on_net_round_started(board: BoardData, _round_num: int, round_seconds: int, _starts_at: int, _ends_at: int, _server_time: int) -> void:
	if not online_multiplayer:
		return
	_play_again_btn.disabled = false
	if _confetti != null:
		_confetti.stop_celebration()
		_confetti.clear()
	on_network_round_start(board, round_seconds, true)


func _on_round_ended() -> void:
	_round_active = false
	_on_menu_pressed()
	_summary_title.text = "Time’s Up!"
	_summary_stats.text = "Watch the word reveal on the host screen."


func _on_net_round_results(results: Dictionary) -> void:
	if not online_multiplayer:
		return
	var players_dict: Dictionary = results.get("players", {}) as Dictionary
	var my_info: Dictionary = players_dict.get(NetClient.player_id, {}) as Dictionary
	var rank := int(my_info.get("rank", 1))
	var final_score := int(my_info.get("score", 0))
	var is_winner := bool(my_info.get("isWinner", false))
	var total_players := maxi(1, players_dict.size())
	on_network_round_ended(rank, total_players, final_score, is_winner)
	var word_scores: Dictionary = my_info.get("wordScores", {}) as Dictionary
	var parts := PackedStringArray()
	for raw_w in (my_info.get("uniqueWords", []) as Array):
		var w := str(raw_w).to_lower()
		var ws: Dictionary = word_scores.get(w, {}) as Dictionary
		var pts := int(ws.get("points", 0))
		var mult := int(ws.get("multiplier", 1))
		if mult >= 2 and pts > 0:
			parts.append("%s (+%d · %d×)" % [w.to_upper(), pts, mult])
		elif pts > 0:
			parts.append("%s (+%d)" % [w.to_upper(), pts])
		else:
			parts.append(w.to_upper())
	for raw_w in (my_info.get("duplicateWords", []) as Array):
		var w := str(raw_w).to_lower()
		var ws: Dictionary = word_scores.get(w, {}) as Dictionary
		var pts := int(ws.get("points", 0))
		parts.append("%s (+%d shared)" % [w.to_upper(), pts])
	_found_scroll.visible = not parts.is_empty()
	_words.text = "   ·   ".join(parts)
	var highlights := NetClientScript.round_highlights(results)
	if not highlights.is_empty():
		_last_reveal_state["stats_text"] += "\n" + highlights
		_summary_stats.text = _last_reveal_state["stats_text"]
	_play_again_btn.text = "Doodle"
	_play_again_btn.disabled = false
	var token := _reveal_token
	await get_tree().create_timer(8.0).timeout
	if is_inside_tree() and token == _reveal_token and NetClient.room_phase == "results":
		_on_play_again_pressed()


func _on_net_player_joined(_pid: String, display_name: String, tint: Color, _face: Image) -> void:
	on_network_player_event("%s joined!" % display_name, tint)


func _on_net_player_left(_pid: String, display_name: String) -> void:
	on_network_player_event("%s left" % display_name, Color(0.86, 0.88, 0.96, 0.95))


func _on_net_room_closed(_reason: String) -> void:
	on_network_player_event("Host ended the room", Color("#ffabc3"))
	await get_tree().create_timer(1.2).timeout
	if is_inside_tree():
		get_tree().change_scene_to_file("res://scenes/title_screen.tscn")