@tool
extends Node

const TAP := preload("res://assets/audio/tap.wav")
const BELL := preload("res://assets/audio/bell.wav")
const TICK := preload("res://assets/audio/tick.wav")
const PAPER := preload("res://assets/audio/fold.wav")
const STEP := preload("res://assets/audio/step.wav")
const DOOR := preload("res://assets/audio/door.wav")
const WIND := preload("res://assets/audio/wind.wav")

var _voices: AudioStreamPlaybackPolyphonic
var _next_step_ms := 0
var _next_reward_ms := 0
var _rng := RandomNumberGenerator.new()


func _enter_tree() -> void:
	if not Engine.is_editor_hint():
		get_tree().node_added.connect(_watch_button)


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	var ambience := AudioStreamPlayer.new()
	var breeze := WIND.duplicate() as AudioStreamWAV
	breeze.loop_mode = AudioStreamWAV.LOOP_FORWARD
	breeze.loop_end = roundi(breeze.get_length() * breeze.mix_rate)
	ambience.stream = breeze
	ambience.volume_db = -29
	add_child(ambience)
	ambience.play()

	var effects := AudioStreamPlayer.new()
	effects.stream = AudioStreamPolyphonic.new()
	add_child(effects)
	effects.play()
	_voices = effects.get_stream_playback()


func _watch_button(node: Node) -> void:
	if node is BaseButton and not node.pressed.is_connected(_click):
		node.pressed.connect(_click)


func _click() -> void:
	play(TAP, -10, _rng.randf_range(0.95, 1.05))


func play(sound: AudioStream, db: float, pitch: float = 1.0) -> void:
	if _voices:
		_voices.play_stream(sound, 0.0, db, pitch)


func footstep() -> void:
	var now := Time.get_ticks_msec()
	if now >= _next_step_ms:
		_next_step_ms = now + 100
		play(STEP, -16, _rng.randf_range(0.87, 1.13))


func clock_tick(seconds: int) -> void:
	if seconds > 0 and seconds <= 20:
		play(TICK, -9 if seconds <= 5 else -14, 1.0 + (20 - seconds) * 0.025)


func word(points: int = 0) -> void:
	var now := Time.get_ticks_msec()
	if now >= _next_reward_ms:
		_next_reward_ms = now + 90
		play(BELL, -12, 1.0 + minf(points * 0.035, 0.5))


func rise(victory: bool = false) -> void:
	if not _voices:
		return
	play(BELL, -13, 0.9 if victory else 1.15)
	var tw := create_tween()
	tw.tween_interval(0.11 if victory else 0.075)
	tw.tween_callback(play.bind(BELL, -12, 1.5))
	if victory:
		tw.tween_interval(0.14)
		tw.tween_callback(play.bind(BELL, -10, 1.8))
