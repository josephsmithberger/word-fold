extends Control

const RoomQR := preload("res://scripts/core/room_qr.gd")
const PlayerCard := preload("res://scripts/ui/host_player.gd")
const HOST_PLAYER_SCENE := preload("res://scenes/host/host_player.tscn")
const REVEAL_ROW_SCENE := preload("res://scenes/host/reveal_row.tscn")
const CONFIG := preload("res://data/resources/default_board_config.tres")
const NetClientScript := preload("res://scripts/net/net_client.gd")

@onready var _layout: BoxContainer = $SafeMargin/Stack/Layout
@onready var _left: BoxContainer = $SafeMargin/Stack/Layout/Left
@onready var _right: BoxContainer = $SafeMargin/Stack/Layout/Right
@onready var _stage: Control = $SafeMargin/Stack/Layout/Stage
@onready var _lobby: CenterContainer = _stage.get_node("Lobby")
@onready var _size_option: OptionButton = _lobby.get_node("Join/Options/SizeOption")
@onready var _no_fold_check: CheckButton = _lobby.get_node("Join/Options/NoFoldCheck")
@onready var _start_btn: Button = _lobby.get_node("Join/Start")
@onready var _square: AspectRatioContainer = _stage.get_node("Square")
@onready var _results: CenterContainer = _stage.get_node("Results")
@onready var _results_crown: WinnerCrown = _results.get_node("SummaryPanel/Margin/Summary/BannerRow/Crown")
@onready var _results_title: Label = _results.get_node("SummaryPanel/Margin/Summary/BannerRow/Title")
@onready var _word_spotlight: PanelContainer = _results.get_node("SummaryPanel/Margin/Summary/WordSpotlight")
@onready var _spot_phase: Label = _word_spotlight.get_node("Margin/VBox/PhaseLabel")
@onready var _spot_word: Label = _word_spotlight.get_node("Margin/VBox/WordRow/WordLabel")
@onready var _spot_mult: Label = _word_spotlight.get_node("Margin/VBox/WordRow/MultBadge")
@onready var _spot_points: Label = _word_spotlight.get_node("Margin/VBox/WordRow/PointsLabel")
@onready var _spot_detail: Label = _word_spotlight.get_node("Margin/VBox/DetailLabel")
@onready var _results_scroll: ScrollContainer = _results.get_node("SummaryPanel/Margin/Summary/Scroll")
@onready var _results_rows: VBoxContainer = _results.get_node("SummaryPanel/Margin/Summary/Scroll/Rows")
@onready var _skip_btn: Button = _results.get_node("SummaryPanel/Margin/Summary/Actions/Skip")
@onready var _again_btn: Button = _results.get_node("SummaryPanel/Margin/Summary/Actions/Again")
@onready var _lobby_btn: Button = _results.get_node("SummaryPanel/Margin/Summary/Actions/LobbyBtn")
@onready var _board: LetterBoard = _stage.get_node("Square/Letters")
@onready var _heading: Label = $SafeMargin/Stack/Header/Heading
@onready var _conn_label: Label = $SafeMargin/Stack/Header/Preview
@onready var _hollow_stage: HollowStage = $Hollow/Frame/View/Stage/Hollow3D
@onready var _bottom_spacer: Control = $SafeMargin/Stack/Bottom
@onready var _confetti: ConfettiOverlay = $Confetti
@onready var _toast: EventToast = $ToastAnchor/Toast
@onready var _countdown: RoundCountdownOverlay = $Countdown
@onready var _slots: Array[PlayerCard] = [
	$SafeMargin/Stack/Layout/Left/Pip, $SafeMargin/Stack/Layout/Right/Mochi,
	$SafeMargin/Stack/Layout/Left/Clover, $SafeMargin/Stack/Layout/Right/Bean
]

var _config: BoardConfig
var _remaining := 0.0
var _round_seconds: int = 90
var _player_cards: Dictionary = {} # player_id -> PlayerCard
var _player_order: Array[String] = []
var _player_meta: Dictionary = {} # player_id -> {name, color}
var _reveal_rows: Dictionary = {} # player_id -> RevealRow
var _last_tally: Dictionary = {}
var _reveal_token: int = 0
var _round_active: bool = false
var _revealing: bool = false
var _conn_pulse: Tween
var _waiting_for_results: bool = false


func _ready() -> void:
	_config = CONFIG.duplicate() as BoardConfig
	_board.set_input_enabled(false)
	_round_seconds = _config.round_seconds
	_lobby.get_node("Join/Code").text = "----"
	_size_option.clear()
	for label in ["5x5", "6x6", "7x7", "8x8"]:
		_size_option.add_item(label)
	_size_option.select(clampi(_config.grid_size - 5, 0, 3))
	_no_fold_check.set_pressed_no_signal(not _config.fold_enabled)
	_size_option.item_selected.connect(_on_size_selected)
	_no_fold_check.toggled.connect(_on_no_fold_toggled)
	_lobby_btn.pressed.connect(_return_to_lobby)
	for slot in _slots:
		slot.visible = false
	if _hollow_stage != null:
		_hollow_stage.player_arrived.connect(_on_player_arrived)
		_hollow_stage.player_left.connect(_on_player_left_3d)
	_sync_start_button()
	set_connection_state("reconnecting", "Connecting…")

	NetClient.connection_state_changed.connect(_on_net_connection_state_changed)
	NetClient.room_created.connect(_on_net_room_created)
	NetClient.player_joined.connect(_on_net_player_joined)
	NetClient.player_updated.connect(_on_net_player_updated)
	NetClient.player_left.connect(_on_net_player_left)
	NetClient.player_reconnecting.connect(_on_net_player_reconnecting)
	NetClient.player_reconnected.connect(_on_net_player_reconnected)
	NetClient.round_started.connect(_on_net_round_started)
	NetClient.fold_updated.connect(_on_net_fold_updated)
	NetClient.player_count_updated.connect(_on_net_player_count_updated)
	NetClient.round_reveal_started.connect(_on_net_round_results)
	NetClient.round_results_received.connect(_on_results_published)
	NetClient.server_error.connect(_on_net_server_error)

	NetClient.host_create_room(_config)
	_layout_changed()


func _exit_tree() -> void:
	if NetClient.connection_state_changed.is_connected(_on_net_connection_state_changed):
		NetClient.connection_state_changed.disconnect(_on_net_connection_state_changed)
	if NetClient.room_created.is_connected(_on_net_room_created):
		NetClient.room_created.disconnect(_on_net_room_created)
	if NetClient.player_joined.is_connected(_on_net_player_joined):
		NetClient.player_joined.disconnect(_on_net_player_joined)
	if NetClient.player_updated.is_connected(_on_net_player_updated):
		NetClient.player_updated.disconnect(_on_net_player_updated)
	if NetClient.player_left.is_connected(_on_net_player_left):
		NetClient.player_left.disconnect(_on_net_player_left)
	if NetClient.player_reconnecting.is_connected(_on_net_player_reconnecting):
		NetClient.player_reconnecting.disconnect(_on_net_player_reconnecting)
	if NetClient.player_reconnected.is_connected(_on_net_player_reconnected):
		NetClient.player_reconnected.disconnect(_on_net_player_reconnected)
	if NetClient.round_started.is_connected(_on_net_round_started):
		NetClient.round_started.disconnect(_on_net_round_started)
	if NetClient.fold_updated.is_connected(_on_net_fold_updated):
		NetClient.fold_updated.disconnect(_on_net_fold_updated)
	if NetClient.player_count_updated.is_connected(_on_net_player_count_updated):
		NetClient.player_count_updated.disconnect(_on_net_player_count_updated)
	if NetClient.round_results_received.is_connected(_on_results_published):
		NetClient.round_results_received.disconnect(_on_results_published)
	if NetClient.round_reveal_started.is_connected(_on_net_round_results):
		NetClient.round_reveal_started.disconnect(_on_net_round_results)
	if NetClient.server_error.is_connected(_on_net_server_error):
		NetClient.server_error.disconnect(_on_net_server_error)


func _on_size_selected(idx: int) -> void:
	_config.grid_size = clampi(5 + idx, 5, 8)


func _on_no_fold_toggled(pressed: bool) -> void:
	_config.fold_enabled = not pressed


func _sync_card_density() -> void:
	if not is_node_ready():
		return
	var portrait := size.y > size.x and size.y >= 928.0
	var crowded := _player_order.size() > 4
	var compact := crowded or (not portrait and size.x < 860.0)
	var sep := 12 if crowded else 42
	_left.add_theme_constant_override("separation", sep)
	_right.add_theme_constant_override("separation", sep)
	for slot in _slots:
		slot.set_compact(compact)
	for pid in _player_cards:
		var card := _player_cards[pid] as PlayerCard
		if card != null and is_instance_valid(card) and card not in _slots:
			card.set_compact(compact)
	_balance_side_columns()
	call_deferred("_balance_side_columns")


func _balance_side_columns() -> void:
	if not is_node_ready():
		return
	var portrait := size.y > size.x and size.y >= 928.0
	if portrait:
		_left.custom_minimum_size.x = 0.0
		_right.custom_minimum_size.x = 0.0
		return
	var crowded := _player_order.size() > 4
	var compact := crowded or size.x < 860.0
	var col_w := 114.0 if compact else 168.0
	for pid in _player_cards:
		var card := _player_cards[pid] as PlayerCard
		if card != null and is_instance_valid(card) and card.visible:
			col_w = maxf(col_w, card.get_combined_minimum_size().x)
	_left.custom_minimum_size.x = col_w
	_right.custom_minimum_size.x = col_w


func _sync_start_button() -> void:
	var has_players := not _player_order.is_empty()
	_start_btn.disabled = not has_players
	_start_btn.text = "Start Game" if has_players else "Waiting for players…"
	if has_players and _lobby.visible:
		_start_btn.grab_focus()


func _on_net_connection_state_changed(state: String, detail: String) -> void:
	if state == "connected" and not NetClient.room_code.is_empty():
		set_connection_state("connected", "Room %s" % NetClient.room_code)
	else:
		set_connection_state(state, detail)


func _on_net_room_created(code: String, _join_url: String) -> void:
	_lobby.get_node("Join/Code").text = code
	_lobby.get_node("Join/QR").texture = RoomQR.make(code, NetClient.public_client_url)
	set_connection_state("connected", "Room %s" % code)


func _on_net_player_joined(pid: String, display_name: String, tint: Color, face: Image) -> void:
	on_player_joined(pid, display_name, tint, face)
	_sync_start_button()


func _on_net_player_updated(pid: String, display_name: String, tint: Color, face: Image) -> void:
	_player_meta[pid] = {"name": display_name, "color": tint}
	var card := _player_cards.get(pid) as PlayerCard
	if card != null and is_instance_valid(card):
		card.setup(display_name, tint, "Ready" if not _round_active else "Playing…", pid)
	if _hollow_stage != null:
		_hollow_stage.update_player(pid, display_name, tint, face)
	call_deferred("_balance_side_columns")


func _on_net_player_left(pid: String, _display_name: String) -> void:
	on_player_left(pid)
	_sync_start_button()


func _on_net_player_reconnecting(pid: String, _display_name: String) -> void:
	on_player_reconnecting(pid)


func _on_net_player_reconnected(pid: String, _display_name: String) -> void:
	on_player_reconnected(pid)


func _on_net_round_started(board: BoardData, _round_num: int, round_seconds: int, _starts_at: int, _ends_at: int, _server_time: int) -> void:
	_round_seconds = round_seconds
	_waiting_for_results = false
	on_network_round_starting(board, false)


func _on_net_fold_updated(side: int, folded: bool, _folded_sides: Array, _pid: String) -> void:
	if NetClient.current_fold_scope == "shared" and _board._board != null and side >= 0 and side < 4:
		Sfx.play(Sfx.PAPER, -10)
		_board._board.folded_sides[side] = folded
		_board.refresh_tiles()


func _on_net_player_count_updated(pid: String, _word_count: int, word: String) -> void:
	on_network_word_found(pid, word)


func _on_results_published(results: Dictionary) -> void:
	# The server releases the standings to all screens in the same broadcast.
	_reveal_token += 1
	_last_tally = NetClientScript.build_tally_from_results(results)
	_finalize_winner_presentation(_last_tally)


func _on_net_round_results(results: Dictionary) -> void:
	Sfx.play(Sfx.BELL, -9, 0.55)
	_round_active = false
	_waiting_for_results = false
	_remaining = 0.0
	_revealing = true
	_reveal_token += 1
	var my_token := _reveal_token
	var tally := NetClientScript.build_tally_from_results(results)
	_last_tally = tally
	_run_reveal_ceremony(tally, my_token)


func _on_net_server_error(_code: String, message: String) -> void:
	_sync_start_button()
	_again_btn.disabled = _player_order.is_empty()
	if _toast != null:
		_toast.show_event(message, Color("#ffabc3"), 2.6)


func _acquire_card_for(player_id: String, idx_hint: int) -> PlayerCard:
	if _player_cards.has(player_id):
		return _player_cards[player_id] as PlayerCard
	for i in _slots.size():
		var candidate := _slots[i]
		if not candidate.visible and candidate not in _player_cards.values():
			return candidate
	var extra := HOST_PLAYER_SCENE.instantiate() as PlayerCard
	var target_col: BoxContainer = _left if idx_hint % 2 == 0 else _right
	target_col.add_child(extra)
	var portrait := size.y > size.x and size.y >= 928.0
	var compact := not portrait and size.x < 860.0
	extra.set_compact(compact)
	return extra


func on_player_joined(player_id: String, display_name: String, tint: Color, face_image: Image = null) -> void:
	if _player_cards.has(player_id):
		return
	var card := _acquire_card_for(player_id, _player_order.size())
	var status := "Playing…" if _round_active else "Arriving…"
	card.setup(display_name, tint, status, player_id)
	card.animate_join()
	_player_cards[player_id] = card
	_player_order.append(player_id)
	_player_meta[player_id] = {"name": display_name, "color": tint}
	if _toast != null:
		_toast.show_event("%s joined!" % display_name, tint, 2.2)
	_sync_card_density()
	if _hollow_stage != null:
		_hollow_stage.join_player(player_id, display_name, tint, face_image)


func on_player_left(player_id: String) -> void:
	if not _player_cards.has(player_id):
		return
	var meta: Dictionary = _player_meta.get(player_id, {"name": player_id, "color": Color.WHITE})
	var display_name: String = str(meta["name"])
	var card := _player_cards[player_id] as PlayerCard
	_player_cards.erase(player_id)
	_player_order.erase(player_id)
	_player_meta.erase(player_id)
	if _toast != null:
		_toast.show_event("%s left" % display_name, Color(0.86, 0.88, 0.96, 0.95), 2.2)
	if card != null and is_instance_valid(card):
		var is_preplaced := card in _slots
		card.animate_leave(func() -> void:
			if not is_instance_valid(card):
				return
			if is_preplaced:
				card.visible = false
				card.modulate = Color.WHITE
				card.scale = Vector2.ONE
			else:
				card.queue_free()
		)
	_sync_card_density()
	if _hollow_stage != null:
		_hollow_stage.leave_player(player_id)


func on_player_reconnecting(player_id: String) -> void:
	var card := _player_cards.get(player_id) as PlayerCard
	if card == null or not is_instance_valid(card):
		return
	card.set_connection_status(false)
	var meta: Dictionary = _player_meta.get(player_id, {"name": player_id})
	if _toast != null:
		_toast.show_event("%s reconnecting…" % str(meta["name"]), Color("#ffcf88"), 2.2)


func on_player_reconnected(player_id: String) -> void:
	var card := _player_cards.get(player_id) as PlayerCard
	if card == null or not is_instance_valid(card):
		return
	card.set_connection_status(true)
	var meta: Dictionary = _player_meta.get(player_id, {"name": player_id})
	if _toast != null:
		_toast.show_event("%s is back!" % str(meta["name"]), Color("#99f1d4"), 2.0)


func set_connection_state(state: String, detail: String = "") -> void:
	if _conn_pulse != null and _conn_pulse.is_valid():
		_conn_pulse.kill()
		_conn_pulse = null
	_conn_label.modulate = Color.WHITE
	match state:
		"connected":
			_conn_label.text = detail if not detail.is_empty() else "Online"
			_conn_label.modulate = Color("#99f1d4")
		"reconnecting":
			_conn_label.text = detail if not detail.is_empty() else "Reconnecting…"
			_conn_label.modulate = Color("#ffcf88")
			_conn_pulse = create_tween().set_loops()
			_conn_pulse.tween_property(_conn_label, "modulate:a", 0.45, 0.55).set_trans(Tween.TRANS_SINE)
			_conn_pulse.tween_property(_conn_label, "modulate:a", 1.0, 0.55).set_trans(Tween.TRANS_SINE)
		"disconnected":
			_conn_label.text = detail if not detail.is_empty() else "Offline"
			_conn_label.modulate = Color("#ffabc3")
		_:
			_conn_label.text = detail if not detail.is_empty() else state


func _on_player_arrived(player_id: String) -> void:
	var card := _player_cards.get(player_id) as PlayerCard
	if card != null and not _round_active and not _revealing:
		card.set_status("Ready")


func _on_player_left_3d(_player_id: String) -> void:
	pass


func _layout_changed() -> void:
	if not is_node_ready():
		return
	var portrait := size.y > size.x and size.y >= 928.0
	var compact := not portrait and size.x < 860.0
	_sync_card_density()
	_results_scroll.custom_minimum_size = Vector2(
		292.0 if compact else 520.0,
		clampf(size.y - 520.0, 100.0, 232.0)
	)
	_spot_word.add_theme_font_size_override("font_size", 26 if compact else 36)
	_spot_mult.add_theme_font_size_override("font_size", 18 if compact else 22)
	_spot_points.add_theme_font_size_override("font_size", 22 if compact else 28)
	if not _revealing:
		_bottom_spacer.custom_minimum_size.y = 110.0 if portrait else 168.0
	_layout.vertical = portrait
	for group: BoxContainer in [_left, _right]:
		group.vertical = not portrait
		group.size_flags_horizontal = SIZE_EXPAND_FILL if portrait else SIZE_SHRINK_CENTER
		group.size_flags_vertical = SIZE_SHRINK_CENTER if portrait else SIZE_EXPAND_FILL


func _start() -> void:
	if _player_order.is_empty():
		if _toast != null:
			_toast.show_event("Waiting for at least 1 player to join!", Color("#ffcf88"), 2.2)
		return
	_start_btn.disabled = true
	_again_btn.disabled = true
	NetClient.host_start_round(_config)


func on_network_round_starting(board_data: BoardData = null, skip_countdown: bool = false) -> void:
	_reveal_token += 1
	var my_token := _reveal_token
	_revealing = false
	_round_active = false
	_remaining = 0.0
	if _countdown != null:
		_countdown.cancel()
	if _confetti != null:
		_confetti.stop_celebration()
		_confetti.clear()
	if _hollow_stage != null:
		_hollow_stage.reset_formation()
	_restore_bottom_spacer()

	_lobby.hide()
	_results.hide()
	_results_crown.visible = false
	_results_crown.set_animated(false)

	if board_data != null:
		_board.setup(board_data)

	for pid in _player_order:
		var card := _player_cards.get(pid) as PlayerCard
		if card != null and is_instance_valid(card):
			card.start()

	if _hollow_stage != null:
		_hollow_stage.play_round_start_hype()

	if _toast != null:
		_toast.show_event("Round starting!", Color("#ffe082"), 1.8)

	var begin_play := func() -> void:
		if my_token != _reveal_token or not is_inside_tree():
			return
		_square.show()
		_square.queue_sort()
		_square.pivot_offset = _square.size * 0.5
		_square.scale = Vector2.ONE * 0.88
		_square.modulate.a = 0.0
		var pop := create_tween().set_parallel(true)
		pop.tween_property(_square, "scale", Vector2.ONE, 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		pop.tween_property(_square, "modulate:a", 1.0, 0.22).set_trans(Tween.TRANS_SINE)
		_round_active = true
		_remaining = NetClient.get_round_remaining_seconds() if NetClient.current_ends_at_ms > 0 else float(_round_seconds)
		var seconds := ceili(_remaining)
		_heading.text = "%d:%02d" % [floori(seconds / 60.0), seconds % 60]
		_heading.modulate = Color.WHITE

	if skip_countdown or _countdown == null:
		begin_play.call()
	else:
		_heading.text = "Get Ready!"
		_heading.modulate = Color("#ffe082")
		_countdown.play_countdown(PackedStringArray(["3", "2", "1", "FOLD!"]), Color("#ffe082"), begin_play)


func on_network_word_found(player_id: String, word: String = "") -> void:
	Sfx.word()
	var card := _player_cards.get(player_id) as PlayerCard
	if card != null and is_instance_valid(card):
		card.celebrate(word)
	if _hollow_stage != null:
		_hollow_stage.celebrate_player(player_id)


func _process(_delta: float) -> void:
	if not _round_active or _waiting_for_results:
		return
	var previous := ceili(_remaining)
	if NetClient.current_ends_at_ms > 0:
		_remaining = NetClient.get_round_remaining_seconds()
	var seconds := ceili(_remaining)
	_heading.text = "%d:%02d" % [floori(seconds / 60.0), seconds % 60]
	if seconds != previous:
		Sfx.clock_tick(seconds)
	if seconds <= 10 and seconds > 0:
		_heading.modulate = Color("#ffcf88")
	if _remaining <= 0.0:
		_waiting_for_results = true
		_heading.text = "0:00"


func _finish() -> void:
	_round_active = false
	_remaining = 0.0
	var words_by_player: Dictionary = {}
	for pid in _player_order:
		var card := _player_cards.get(pid) as PlayerCard
		words_by_player[pid] = card.words.duplicate() if card != null else PackedStringArray()
	on_network_round_results(words_by_player)


func on_network_round_results(words_by_player: Dictionary) -> void:
	_round_active = false
	_remaining = 0.0
	_revealing = true
	_reveal_token += 1
	var my_token := _reveal_token

	var tally := WordScorer.tally_multiplayer_round(words_by_player, CONFIG.min_word_length, true)
	_last_tally = tally
	_run_reveal_ceremony(tally, my_token)


func _player_display_name(pid: String) -> String:
	var meta: Dictionary = _player_meta.get(pid, {"name": pid})
	return str(meta.get("name", pid))


func _format_owner_names(owners: PackedStringArray) -> String:
	if owners.is_empty():
		return ""
	var names := PackedStringArray()
	for pid in owners:
		names.append(_player_display_name(pid))
	if names.size() == 1:
		return "Only %s!" % names[0]
	if names.size() <= 4:
		return "Found by " + ", ".join(names)
	return "Found by %s, %s +%d more" % [names[0], names[1], names.size() - 2]


func _show_spotlight_entry(entry: Dictionary, phase_text: String, phase_color: Color, pop: bool = true) -> void:
	_word_spotlight.visible = true
	var word_str: String = str(entry.get("word", "")).to_upper()
	var length_val: int = int(entry.get("length", word_str.length()))
	var base_pts: int = int(entry.get("base_points", 0))
	var lmult: int = int(entry.get("length_mult", 1))
	var umult: int = int(entry.get("unique_mult", 1))
	var mult: int = int(entry.get("multiplier", lmult * umult))
	var pts: int = int(entry.get("points", 0))
	var is_unique: bool = bool(entry.get("is_unique", false))
	var owners: PackedStringArray = entry.get("owners", PackedStringArray()) as PackedStringArray

	_spot_phase.text = phase_text
	_spot_phase.modulate = phase_color
	_spot_word.text = word_str

	var word_col := Color.WHITE
	var pts_col := Color("#99f1d4")
	var badge_col := Color("#ffe082")
	if mult >= 6:
		word_col = Color("#ffdf8e")
		pts_col = Color("#ff8ab8")
		badge_col = Color("#ff8ab8")
	elif mult >= 4:
		word_col = Color("#ffe699")
		pts_col = Color("#ffd54f")
		badge_col = Color("#ffd54f")
	elif is_unique:
		word_col = Color("#fff3cf")
		pts_col = Color("#ffe082")
		badge_col = Color("#ffe082")
	elif mult >= 2:
		word_col = Color("#e0f4ff")
		pts_col = Color("#95f4df")
		badge_col = Color("#95f4df")

	_spot_word.modulate = word_col
	_spot_points.text = "+%d" % pts if pts > 0 else "0 pts"
	_spot_points.modulate = pts_col

	var mlabel: String = WordScorer.multiplier_label(lmult, umult)
	if not mlabel.is_empty():
		_spot_mult.text = mlabel
		_spot_mult.modulate = badge_col
		_spot_mult.visible = true
	else:
		_spot_mult.visible = false

	var owner_text := _format_owner_names(owners)
	if mult > 1 and base_pts > 0:
		_spot_detail.text = "%s  ·  %d letters  (%d × %d×)" % [owner_text, length_val, base_pts, mult]
	elif not owner_text.is_empty():
		_spot_detail.text = "%s  ·  %d letters" % [owner_text, length_val]
	else:
		_spot_detail.text = "%d letters" % length_val

	if pop and is_inside_tree():
		var row_node := _spot_word.get_parent() as Control
		if row_node != null:
			row_node.pivot_offset = row_node.size * 0.5
			row_node.scale = Vector2.ONE * (1.22 if mult >= 4 else 1.12)
			create_tween().tween_property(row_node, "scale", Vector2.ONE, 0.20).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		if _spot_mult.visible:
			_spot_mult.pivot_offset = _spot_mult.size * 0.5
			_spot_mult.scale = Vector2.ONE * 1.4
			create_tween().tween_property(_spot_mult, "scale", Vector2.ONE, 0.24).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _run_reveal_ceremony(tally: Dictionary, token: int) -> void:
	if _square.visible:
		var shrink := create_tween().set_parallel(true)
		_square.pivot_offset = _square.size * 0.5
		shrink.tween_property(_square, "scale", Vector2.ONE * 0.85, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
		shrink.tween_property(_square, "modulate:a", 0.0, 0.20).set_trans(Tween.TRANS_SINE)
		await shrink.finished
		if token != _reveal_token or not is_inside_tree():
			return
	_square.hide()
	_square.scale = Vector2.ONE
	_square.modulate.a = 1.0

	_lobby.hide()
	_clear_reveal_rows()
	_results.show()
	_results_crown.visible = false
	_results_crown.set_animated(false)
	_results_title.text = "Word Reveal"
	_results_title.modulate = Color("#ffe082")
	_word_spotlight.visible = true
	_spot_phase.text = "COUNTING WORDS…"
	_spot_phase.modulate = Color("#b6caff")
	_spot_word.text = "READY?"
	_spot_word.modulate = Color.WHITE
	_spot_mult.visible = false
	_spot_points.text = ""
	_spot_detail.text = "Common words first, rarest words last!"
	_skip_btn.visible = true
	_again_btn.visible = false
	_lobby_btn.visible = false
	_bounce_heading("Time’s Up!", Color("#ffe082"))

	var portrait := size.y > size.x and size.y >= 928.0
	if not portrait:
		var target_bottom := clampf(size.y * 0.27, 130.0, 205.0)
		create_tween().tween_property(_bottom_spacer, "custom_minimum_size:y", target_bottom, 0.45).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

	var players_data: Dictionary = tally.get("players", {}) as Dictionary
	var standings_order: PackedStringArray = tally.get("standings_order", PackedStringArray()) as PackedStringArray
	var best_score: int = int(tally.get("best_score", 0))
	var live_order: Array[String] = []
	var initial_rank_index: Dictionary = {}
	var prev_ranks: Dictionary = {}

	# Create rows for every player in deterministic starting order
	for raw_pid in _player_order:
		var pid: String = str(raw_pid)
		if players_data.has(pid) and not live_order.has(pid):
			live_order.append(pid)
	for pid in standings_order:
		if not live_order.has(pid):
			live_order.append(pid)

	for i in live_order.size():
		var pid: String = live_order[i]
		initial_rank_index[pid] = i
		prev_ranks[pid] = i
		var meta: Dictionary = _player_meta.get(pid, {"name": pid, "color": Color.WHITE})
		var row := REVEAL_ROW_SCENE.instantiate() as RevealRow
		_results_rows.add_child(row)
		row.setup_for_live_reveal(pid, str(meta["name"]), meta["color"] as Color, best_score)
		_reveal_rows[pid] = row
		var card := _player_cards.get(pid) as PlayerCard
		if card != null and is_instance_valid(card):
			card.prepare_live_reveal()

	var timeline: Array = tally.get("word_timeline", []) as Array
	if timeline.is_empty():
		await get_tree().create_timer(0.55).timeout
		if token != _reveal_token or not is_inside_tree():
			return
		_complete_reveal(tally)
		return

	await get_tree().create_timer(0.50).timeout
	if token != _reveal_token or not is_inside_tree():
		return

	var shared_count: int = 0
	var unique_count: int = 0
	for raw_e in timeline:
		if bool((raw_e as Dictionary).get("is_shared", false)):
			shared_count += 1
		else:
			unique_count += 1

	var shared_step: float = clampf(4.2 / maxf(1.0, float(shared_count)), 0.16, 0.42)
	var unique_step: float = clampf(5.0 / maxf(1.0, float(maxi(1, unique_count - 3))), 0.22, 0.48)
	var saw_unique_phase: bool = false
	var has_shared: bool = shared_count > 0
	var total_entries: int = timeline.size()

	for i in total_entries:
		if token != _reveal_token or not is_inside_tree():
			return
		var entry: Dictionary = timeline[i] as Dictionary
		var is_shared: bool = bool(entry.get("is_shared", false))
		var is_unique: bool = bool(entry.get("is_unique", false))
		var mult: int = int(entry.get("multiplier", 1))
		var pts: int = int(entry.get("points", 0))
		var owners: PackedStringArray = entry.get("owners", PackedStringArray()) as PackedStringArray
		var remaining_from_end: int = total_entries - 1 - i

		if is_unique and not saw_unique_phase and has_shared:
			saw_unique_phase = true
			_results_title.text = "Unique Words · 2×!"
			_results_title.modulate = Color("#ffd54f")
			_spot_phase.text = "ONLY ONE PLAYER FOUND THESE"
			_spot_phase.modulate = Color("#ffd54f")
			_spot_word.text = "UNIQUE BONUS!"
			_spot_word.modulate = Color("#ffd54f")
			_spot_mult.text = "2×"
			_spot_mult.modulate = Color("#ffd54f")
			_spot_mult.visible = true
			_spot_points.text = ""
			_spot_detail.text = "Scores are about to climb…"
			_bounce_heading("Unique Words!", Color("#ffd54f"))
			await get_tree().create_timer(0.45).timeout
			if token != _reveal_token or not is_inside_tree():
				return

		var step_dur: float = shared_step if is_shared else unique_step
		var is_finale: bool = (is_unique or mult >= 3) and remaining_from_end < 3
		if is_finale:
			if remaining_from_end == 0:
				step_dur = 0.92
			elif remaining_from_end == 1:
				step_dur = 0.72
			else:
				step_dur = 0.58

		var phase_text := "SHARED WORD (%d/%d)" % [i + 1, total_entries]
		var phase_col := Color("#b6caff")
		if is_unique:
			if remaining_from_end == 0 and total_entries >= 2:
				phase_text = "FINAL WORD!"
				phase_col = Color("#ff8ab8")
			elif mult >= 6:
				phase_text = "EPIC UNIQUE! (%d/%d)" % [i + 1, total_entries]
				phase_col = Color("#ff8ab8")
			elif mult >= 4:
				phase_text = "BIG UNIQUE! (%d/%d)" % [i + 1, total_entries]
				phase_col = Color("#ffd54f")
			else:
				phase_text = "UNIQUE WORD (%d/%d)" % [i + 1, total_entries]
				phase_col = Color("#ffe082")
		elif is_shared and not saw_unique_phase:
			_results_title.text = "Shared Words"
			_results_title.modulate = Color("#b6caff")
		if is_unique:
			_results_title.text = "Big Finale!" if remaining_from_end == 0 and mult >= 4 else "Unique Words!"
			_results_title.modulate = Color("#ffd54f")

		_show_spotlight_entry(entry, phase_text, phase_col, true)

		var word_str: String = str(entry.get("word", ""))
		for pid in owners:
			var row := _reveal_rows.get(pid) as RevealRow
			if row != null and is_instance_valid(row):
				row.add_revealed_word(word_str, pts, mult, is_unique, minf(0.28, step_dur * 0.85))
			var card := _player_cards.get(pid) as PlayerCard
			if card != null and is_instance_valid(card):
				card.add_reveal_points(pts, word_str, mult)
			if _hollow_stage != null and ((is_unique and pts >= 6) or is_finale):
				_hollow_stage.celebrate_player(pid)

		if _confetti != null and (mult >= 4 or (is_finale and remaining_from_end == 0 and pts >= 6)):
			_confetti.burst(Vector2(0.5, 0.30), 22 if remaining_from_end > 0 else 32)

		# Record old Y positions before reordering so overtaken rows visibly slide
		var old_ys: Dictionary = {}
		for pid in live_order:
			var row := _reveal_rows.get(pid) as RevealRow
			if row != null and is_instance_valid(row):
				old_ys[pid] = row.position.y

		live_order.sort_custom(func(a: String, b: String) -> bool:
			var ra := _reveal_rows.get(a) as RevealRow
			var rb := _reveal_rows.get(b) as RevealRow
			var sa := ra.running_score if ra != null else 0
			var sb := rb.running_score if rb != null else 0
			if sa != sb:
				return sa > sb
			var ca := ra.running_word_count if ra != null else 0
			var cb := rb.running_word_count if rb != null else 0
			if ca != cb:
				return ca > cb
			return int(initial_rank_index.get(a, 0)) < int(initial_rank_index.get(b, 0))
		)

		var any_moved := false
		var disp_rank := 1
		var prev_sc := -1
		for idx in live_order.size():
			var pid: String = live_order[idx]
			var row := _reveal_rows.get(pid) as RevealRow
			if row == null or not is_instance_valid(row):
				continue
			var sc := row.running_score
			if idx > 0 and sc < prev_sc:
				disp_rank = idx + 1
			prev_sc = sc
			var old_idx := int(prev_ranks.get(pid, idx))
			var climbed := idx < old_idx and sc > 0
			if idx != old_idx:
				any_moved = true
			prev_ranks[pid] = idx
			_results_rows.move_child(row, idx)
			row.set_live_rank(disp_rank, disp_rank == 1, climbed)

		if any_moved:
			Sfx.rise()
		else:
			Sfx.play(Sfx.TAP, -13, 1.25)

		if any_moved:
			await get_tree().process_frame
			if token != _reveal_token or not is_inside_tree():
				return
			var slide_dur := minf(0.20, step_dur * 0.65)
			for pid in live_order:
				var row := _reveal_rows.get(pid) as RevealRow
				if row == null or not is_instance_valid(row) or not old_ys.has(pid):
					continue
				var target_y: float = row.position.y
				var from_y: float = float(old_ys[pid])
				if absf(target_y - from_y) > 2.0:
					row.position.y = from_y
					create_tween().tween_property(row, "position:y", target_y, slide_dur).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
			step_dur = maxf(0.05, step_dur - 0.016)

		await get_tree().create_timer(step_dur).timeout
		if token != _reveal_token or not is_inside_tree():
			return

	await get_tree().create_timer(0.55).timeout
	if token != _reveal_token or not is_inside_tree():
		return
	_complete_reveal(tally)


func _create_reveal_row(pid: String, pinfo: Dictionary) -> RevealRow:
	if _reveal_rows.has(pid):
		return _reveal_rows[pid] as RevealRow
	var meta: Dictionary = _player_meta.get(pid, {"name": pid, "color": Color.WHITE})
	var row := REVEAL_ROW_SCENE.instantiate() as RevealRow
	_results_rows.add_child(row)
	row.setup(
		pid,
		str(meta["name"]),
		meta["color"] as Color,
		pinfo["unique_words"] as PackedStringArray,
		pinfo["duplicate_words"] as PackedStringArray
	)
	_reveal_rows[pid] = row
	return row


func _clear_reveal_rows() -> void:
	for child in _results_rows.get_children():
		_results_rows.remove_child(child)
		child.queue_free()
	_reveal_rows.clear()


func _skip_reveal() -> void:
	if _last_tally.is_empty():
		return
	_reveal_token += 1
	_complete_reveal(_last_tally)


func _complete_reveal(tally: Dictionary) -> void:
	_skip_btn.hide()
	if NetClient.is_online_host() and NetClient.room_phase == "revealing":
		NetClient.host_complete_reveal()
	else:
		_finalize_winner_presentation(tally)


func _finalize_winner_presentation(tally: Dictionary) -> void:
	Sfx.rise(true)
	_revealing = false
	_lobby.hide()
	_square.hide()
	_results.show()

	var standings_order: PackedStringArray = tally["standings_order"]
	var players_data: Dictionary = tally["players"]
	var winner_ids: PackedStringArray = tally["winner_ids"]
	var best_score: int = int(tally["best_score"])
	var best_word: Dictionary = tally.get("best_word", {}) as Dictionary

	if not best_word.is_empty() and int(best_word.get("points", 0)) > 0:
		_show_spotlight_entry(best_word, "BEST WORD OF THE ROUND", Color("#ffd54f"), true)
	else:
		_word_spotlight.visible = false

	var highlights := str(tally.get("highlights", ""))
	if not highlights.is_empty():
		if _word_spotlight.visible:
			_spot_detail.text += "\n" + highlights
		else:
			_word_spotlight.show()
			_spot_phase.text = "ROUND HIGHLIGHTS"
			_spot_word.text = ""
			_spot_points.text = ""
			_spot_mult.hide()
			_spot_detail.text = highlights

	# Ensure every player has a row, then reorder descending by standing
	for i in standings_order.size():
		var pid: String = standings_order[i]
		var pinfo: Dictionary = players_data[pid]
		var row := _create_reveal_row(pid, pinfo)
		_results_rows.move_child(row, i)

	var current_rank := 1
	var prev_score := -1
	for i in standings_order.size():
		var pid: String = standings_order[i]
		var pinfo: Dictionary = players_data[pid]
		var pscore: int = int(pinfo["score"])
		if i > 0 and pscore < prev_score:
			current_rank = i + 1
		prev_score = pscore
		var is_winner: bool = winner_ids.has(pid) and (best_score > 0 or standings_order.size() > 0)
		var row := _reveal_rows.get(pid) as RevealRow
		if row != null and is_instance_valid(row):
			row.scale = Vector2.ONE
			var ws: Dictionary = pinfo.get("word_scores", {}) as Dictionary
			row.set_final_words_summary(
				pinfo["unique_words"] as PackedStringArray,
				pinfo["duplicate_words"] as PackedStringArray,
				ws
			)
			row.set_final_standing(current_rank, pscore, is_winner, best_score)
		var card := _player_cards.get(pid) as PlayerCard
		if card != null and is_instance_valid(card):
			card.set_placement(current_rank, pscore, is_winner)

	_results_rows.queue_sort()

	var banner := "It’s a Tie!"
	if winner_ids.size() == 1:
		var wmeta: Dictionary = _player_meta.get(winner_ids[0], {"name": winner_ids[0]})
		banner = "%s Wins!" % str(wmeta["name"])
	elif winner_ids.is_empty():
		banner = "Round Complete!"

	_results_title.text = banner
	_results_title.modulate = Color("#ffd54f")
	_results_crown.visible = not winner_ids.is_empty()
	_results_crown.set_animated(not winner_ids.is_empty())
	_bounce_heading(banner, Color("#ffd54f"))

	if _confetti != null:
		_confetti.start_celebration()
	if _hollow_stage != null:
		_hollow_stage.present_winners(winner_ids)

	_skip_btn.visible = false
	_again_btn.visible = true
	_again_btn.disabled = _player_order.is_empty()
	_lobby_btn.visible = true
	_results_scroll.scroll_vertical = 0
	if not _again_btn.disabled:
		_again_btn.grab_focus()


func _return_to_lobby() -> void:
	_reveal_token += 1
	_revealing = false
	_round_active = false
	_waiting_for_results = false
	if _confetti != null:
		_confetti.stop_celebration()
		_confetti.clear()
	if _hollow_stage != null:
		_hollow_stage.reset_formation()
	_restore_bottom_spacer()
	_results.hide()
	_square.hide()
	_lobby.show()
	_lobby_btn.visible = false
	_heading.text = "Word Fold!"
	_heading.modulate = Color.WHITE
	_sync_start_button()


func _bounce_heading(text: String, tint: Color) -> void:
	_heading.text = text
	_heading.modulate = tint
	_heading.pivot_offset = _heading.size * 0.5
	_heading.scale = Vector2.ONE * 0.85
	create_tween().tween_property(_heading, "scale", Vector2.ONE, 0.30).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _restore_bottom_spacer() -> void:
	var portrait := size.y > size.x and size.y >= 928.0
	var target_h := 110.0 if portrait else 168.0
	create_tween().tween_property(_bottom_spacer, "custom_minimum_size:y", target_h, 0.35).set_trans(Tween.TRANS_CUBIC)


func _back() -> void:
	_reveal_token += 1
	NetClient.leave_room()
	if _confetti != null:
		_confetti.stop_celebration()
	get_tree().change_scene_to_file("res://scenes/title_screen.tscn")


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_back()