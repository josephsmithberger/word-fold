class_name WaitingRoom
extends Control

const PALETTE: Array[Color] = [
	Color(0.14, 0.16, 0.24, 1.0), # Ink
	Color(0.91, 0.35, 0.38, 1.0), # Coral
	Color(0.93, 0.68, 0.16, 1.0), # Gold
	Color(0.18, 0.69, 0.53, 1.0), # Mint
	Color(0.24, 0.52, 0.90, 1.0), # Sky
	Color(0.58, 0.36, 0.85, 1.0), # Plum
]
const BRUSH_WIDTHS: Array[float] = [4.0, 8.0, 14.0]

@onready var _dialog: PanelContainer = $SafeMargin/Stack/Dialog
@onready var _heading: Label = $SafeMargin/Stack/Dialog/Margin/Row/Center/Heading
@onready var _subtitle: Label = $SafeMargin/Stack/Dialog/Margin/Row/Center/Subtitle
@onready var _edit_btn: Button = $SafeMargin/Stack/Dialog/Margin/Row/EditCharacter
@onready var _play_btn: Button = $SafeMargin/Stack/Dialog/Margin/Row/TestBoard
@onready var _canvas_panel: PanelContainer = $SafeMargin/Stack/CanvasPanel
@onready var _draw_pad: DrawPad = $SafeMargin/Stack/CanvasPanel/Margin/DrawPad
@onready var _colors: HBoxContainer = $SafeMargin/Stack/Toolbar/Colors
@onready var _sizes: HBoxContainer = $SafeMargin/Stack/Toolbar/Sizes
@onready var _toast: EventToast = $ToastAnchor/Toast
@onready var _countdown: RoundCountdownOverlay = $Countdown

var _dot_timer := 0.0
var _dot_count := 1
var _starting := false
var _conn_pulse: Tween
var _default_subtitle := "Doodle while you wait for the host!"


func _ready() -> void:
	if CharacterStore.has_local_profile():
		var profile := CharacterStore.local_profile
		_default_subtitle = "Joined as %s · Doodle while you wait!" % profile.display_name
		_subtitle.text = _default_subtitle
		_subtitle.modulate = profile.body_color.lerp(Color.WHITE, 0.25)
	else:
		_subtitle.text = _default_subtitle

	var swatch_icon := CharacterCreator.make_swatch_icon(20)
	var color_buttons := _colors.get_children()
	for i in mini(color_buttons.size(), PALETTE.size()):
		var btn := color_buttons[i] as Button
		if btn == null:
			continue
		var c := PALETTE[i]
		btn.text = ""
		btn.icon = swatch_icon
		btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		btn.modulate = Color.WHITE
		btn.add_theme_color_override("icon_normal_color", c)
		btn.add_theme_color_override("icon_hover_color", c.lightened(0.15))
		btn.add_theme_color_override("icon_pressed_color", c.darkened(0.1))
		btn.add_theme_color_override("icon_focus_color", c)
		btn.pressed.connect(func() -> void: _select_color(c))

	var size_buttons := _sizes.get_children()
	for i in mini(size_buttons.size(), BRUSH_WIDTHS.size()):
		var btn := size_buttons[i] as Button
		if btn == null:
			continue
		var w := BRUSH_WIDTHS[i]
		btn.pressed.connect(func() -> void: _select_width(w))

	_select_color(PALETTE[0])
	_select_width(BRUSH_WIDTHS[1])

	if NetClient.is_online_player():
		_play_btn.visible = NetClient.room_phase == "results" and NetClient.last_results.get("players", {}).has(NetClient.player_id)
		_play_btn.text = "Results"
		set_connection_state("connected" if NetClient.is_socket_connected() else "reconnecting", NetClient.room_code)
		if NetClient.waiting_for_next_round:
			_heading.text = "Round in progress…"
			_subtitle.text = "You’ll join automatically next round!"
		NetClient.connection_state_changed.connect(_on_net_connection_state_changed)
		NetClient.player_joined.connect(_on_net_player_joined)
		NetClient.player_left.connect(_on_net_player_left)
		NetClient.round_started.connect(_on_net_round_started)
		NetClient.round_results_received.connect(_on_net_round_results)
		NetClient.room_closed.connect(_on_net_room_closed)
		# A new round can arrive while the result scene is being replaced.
		if NetClient.room_phase == "playing" and NetClient.current_board != null and not NetClient.waiting_for_next_round:
			_on_net_round_started.call_deferred(NetClient.current_board, NetClient.current_round, NetClient.current_round_seconds, 0, 0, 0)

	# Subtle entrance animation
	_dialog.modulate.a = 0.0
	_canvas_panel.modulate.a = 0.0
	var enter := create_tween().set_parallel(true)
	enter.tween_property(_dialog, "modulate:a", 1.0, 0.26).set_trans(Tween.TRANS_SINE)
	enter.tween_property(_canvas_panel, "modulate:a", 1.0, 0.34).set_delay(0.08).set_trans(Tween.TRANS_SINE)


func _exit_tree() -> void:
	if NetClient.connection_state_changed.is_connected(_on_net_connection_state_changed):
		NetClient.connection_state_changed.disconnect(_on_net_connection_state_changed)
	if NetClient.player_joined.is_connected(_on_net_player_joined):
		NetClient.player_joined.disconnect(_on_net_player_joined)
	if NetClient.player_left.is_connected(_on_net_player_left):
		NetClient.player_left.disconnect(_on_net_player_left)
	if NetClient.round_started.is_connected(_on_net_round_started):
		NetClient.round_started.disconnect(_on_net_round_started)
	if NetClient.round_results_received.is_connected(_on_net_round_results):
		NetClient.round_results_received.disconnect(_on_net_round_results)
	if NetClient.room_closed.is_connected(_on_net_room_closed):
		NetClient.room_closed.disconnect(_on_net_room_closed)


func _on_net_connection_state_changed(state: String, _detail: String) -> void:
	set_connection_state(state, NetClient.room_code)


func _on_net_player_joined(_pid: String, display_name: String, tint: Color, _face: Image) -> void:
	on_player_joined(display_name, tint)


func _on_net_player_left(_pid: String, display_name: String) -> void:
	on_player_left(display_name)


func _on_net_round_started(_board: BoardData, _round_num: int, _round_seconds: int, _starts_at: int, _ends_at: int, _server_time: int) -> void:
	if _starting:
		return
	_starting = true
	var game := preload("res://scenes/solo/solo_game.tscn").instantiate() as SoloGame
	game.online_multiplayer = true
	get_tree().change_scene_to_node(game)


func _on_net_round_results(_results: Dictionary) -> void:
	if _toast != null:
		_toast.show_event("Round finished — get ready!", Color("#ffe082"), 2.4)
	_heading.text = "Waiting for host to start..."
	if NetClient.is_socket_connected():
		set_connection_state("connected", NetClient.room_code)


func _on_net_room_closed(_reason: String) -> void:
	_starting = true
	if _toast != null:
		_toast.show_event("Host ended the room", Color("#ffabc3"), 2.2)
	await get_tree().create_timer(1.2).timeout
	if is_inside_tree():
		get_tree().change_scene_to_file("res://scenes/title_screen.tscn")


func _process(delta: float) -> void:
	if _starting:
		return
	_dot_timer += delta
	if _dot_timer >= 0.55:
		_dot_timer = 0.0
		_dot_count = (_dot_count % 3) + 1
		var prefix := "Round in progress" if NetClient.waiting_for_next_round else "Waiting for host to start"
		_heading.text = prefix + ".".repeat(_dot_count)


func on_player_joined(display_name: String, tint: Color = Color("#99f1d4")) -> void:
	if _toast != null:
		_toast.show_event("%s joined the room!" % display_name, tint, 2.2)
	_dialog.pivot_offset = _dialog.size * 0.5
	var tw := create_tween()
	tw.tween_property(_dialog, "scale", Vector2.ONE * 1.025, 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(_dialog, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_SINE)


func on_player_left(display_name: String) -> void:
	if _toast != null:
		_toast.show_event("%s left the room" % display_name, Color(0.86, 0.88, 0.96, 0.95), 2.2)


func set_connection_state(state: String, room_code: String = "") -> void:
	if _conn_pulse != null and _conn_pulse.is_valid():
		_conn_pulse.kill()
		_conn_pulse = null
	_subtitle.modulate.a = 1.0
	match state:
		"connected":
			_subtitle.text = "Connected · Room %s" % room_code if not room_code.is_empty() else _default_subtitle
			_subtitle.modulate = Color("#99f1d4")
		"reconnecting":
			_subtitle.text = "Reconnecting…"
			_subtitle.modulate = Color("#ffcf88")
			_conn_pulse = create_tween().set_loops()
			_conn_pulse.tween_property(_subtitle, "modulate:a", 0.45, 0.55).set_trans(Tween.TRANS_SINE)
			_conn_pulse.tween_property(_subtitle, "modulate:a", 1.0, 0.55).set_trans(Tween.TRANS_SINE)
		"disconnected":
			_subtitle.text = "Disconnected — retrying…"
			_subtitle.modulate = Color("#ffabc3")
		_:
			_subtitle.text = state


func on_host_starting_game(on_ready: Callable = Callable(), skip_countdown: bool = false) -> void:
	if _starting:
		return
	_starting = true
	_edit_btn.disabled = true
	_play_btn.disabled = true
	_heading.text = "Game Starting!"
	_heading.modulate = Color("#ffe082")
	create_tween().tween_property(_canvas_panel, "modulate:a", 0.45, 0.25).set_trans(Tween.TRANS_SINE)

	var finish := func() -> void:
		if on_ready.is_valid():
			on_ready.call()

	if skip_countdown or _countdown == null:
		finish.call()
	else:
		_countdown.play_countdown(PackedStringArray(["3", "2", "1", "GO!"]), Color("#ffe082"), finish)


func _select_color(color: Color) -> void:
	_draw_pad.set_brush_color(color)


func _select_width(width: float) -> void:
	_draw_pad.set_brush_width(width)


func _on_undo_pressed() -> void:
	_draw_pad.undo()


func _on_clear_pressed() -> void:
	_draw_pad.clear()


func _on_edit_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/player/character_creator.tscn")


func _on_play_board_pressed() -> void:
	if NetClient.is_online_player():
		if NetClient.room_phase == "results":
			var recap := preload("res://scenes/solo/solo_game.tscn").instantiate() as SoloGame
			recap.online_multiplayer = true
			get_tree().change_scene_to_node(recap)
		return
	on_host_starting_game(func() -> void:
		if not is_inside_tree():
			return
		var game := preload("res://scenes/solo/solo_game.tscn").instantiate() as SoloGame
		game.player_preview = true
		get_tree().change_scene_to_node(game)
	)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and not _starting:
		_on_edit_pressed()