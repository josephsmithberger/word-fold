extends Control

const RoomQR := preload("res://scripts/core/room_qr.gd")
const PlayerCard := preload("res://scripts/ui/host_player.gd")
const CONFIG := preload("res://data/resources/default_board_config.tres")
const ROOM := "M7KP"
const NAMES := ["Pip", "Clover", "Mochi", "Bean"]
const COLORS := [Color("#ffcf88"), Color("#99f1d4"), Color("#ffabc3"), Color("#b6caff")]

@onready var _layout: BoxContainer = $SafeMargin/Stack/Layout
@onready var _left: BoxContainer = $SafeMargin/Stack/Layout/Left
@onready var _right: BoxContainer = $SafeMargin/Stack/Layout/Right
@onready var _stage: Control = $SafeMargin/Stack/Layout/Stage
@onready var _lobby: CenterContainer = _stage.get_node("Lobby")
@onready var _results: CenterContainer = _stage.get_node("Results")
@onready var _board: LetterBoard = _stage.get_node("Square/Letters")
@onready var _heading: Label = $SafeMargin/Stack/Header/Heading
@onready var _players: Array[PlayerCard] = [
	$SafeMargin/Stack/Layout/Left/Pip, $SafeMargin/Stack/Layout/Left/Clover,
	$SafeMargin/Stack/Layout/Right/Mochi, $SafeMargin/Stack/Layout/Right/Bean
]

var _dictionary := WordDictionary.new()
var _remaining := 0.0
var _next_find := 0.0
var _solutions: Array
var _order: Array[int] = []


func _ready() -> void:
	_board.set_input_enabled(false)
	_lobby.get_node("Join/Code").text = ROOM
	_lobby.get_node("Join/QR").texture = RoomQR.make(ROOM)
	for i in _players.size():
		_players[i].setup(NAMES[i], COLORS[i])
	_lobby.get_node("Join/Start").grab_focus()
	_layout_changed()


func _layout_changed() -> void:
	if not is_node_ready():
		return
	var portrait := size.y > size.x and size.y >= 928.0
	var compact := not portrait and size.x < 860.0
	for player in _players:
		player.set_compact(compact)
	_results.get_node("Summary/Scroll").custom_minimum_size.x = 292.0 if compact else 420.0
	_layout.vertical = portrait
	for group: BoxContainer in [_left, _right]:
		group.vertical = not portrait
		group.size_flags_horizontal = SIZE_EXPAND_FILL if portrait else SIZE_SHRINK_CENTER
		group.size_flags_vertical = SIZE_SHRINK_CENTER if portrait else SIZE_EXPAND_FILL


func _start() -> void:
	if _dictionary.size() == 0 and not _dictionary.load_from_file():
		_heading.text = "Dictionary missing"
		return
	var data := BoardGenerator.generate(CONFIG, _dictionary)
	_solutions = WordSolver.find_words(data.front_letters, data.grid_size, _dictionary, CONFIG.min_word_length, 120).keys()
	_solutions.shuffle()
	_order.clear()
	_lobby.hide()
	_results.hide()
	_stage.get_node("Square").show()
	_board.setup(data)
	for player in _players:
		player.start()
	_remaining = CONFIG.round_seconds
	_next_find = 1.0


func _process(delta: float) -> void:
	if _remaining <= 0.0:
		return
	_remaining = maxf(0.0, _remaining - delta)
	var seconds := ceili(_remaining)
	_heading.text = "%d:%02d" % [floori(seconds / 60.0), seconds % 60]
	if _remaining <= 0.0:
		_finish()
		return
	# Simulate arrivals locally using real solutions, hidden until the reveal.
	_next_find -= delta
	if _next_find <= 0.0 and not _solutions.is_empty():
		if _order.is_empty():
			_order.assign(range(_players.size()))
			_order.shuffle()
		_players[_order.pop_back()].celebrate(_solutions.pop_back())
		_next_find = randf_range(1.2, 2.7)


func _finish() -> void:
	_remaining = 0.0
	_stage.get_node("Square").hide()
	_results.show()
	var reveal := PackedStringArray()
	var best := -1
	var winners := PackedStringArray()
	for i in _players.size():
		var player := _players[i]
		player.finish()
		if player.score > best:
			winners.clear()
			best = player.score
		if player.score == best:
			winners.append(NAMES[i])
		reveal.append("%s   ·   %d pts\n%s" % [NAMES[i], player.score, "   ".join(player.words).to_upper()])
	_heading.text = "%s wins!" % winners[0] if winners.size() == 1 else "It’s a tie!"
	_results.get_node("Summary/Scroll/Words").text = "\n\n".join(reveal)
	_results.get_node("Summary/Scroll").scroll_vertical = 0
	_results.get_node("Summary/Again").grab_focus()


func _back() -> void:
	get_tree().change_scene_to_file("res://scenes/title_screen.tscn")


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_back()
