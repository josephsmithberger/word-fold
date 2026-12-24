extends Control

@onready var _menu: VBoxContainer = $CenterContainer/VBoxContainer
@onready var _help: PanelContainer = $CenterContainer/Help


func _ready() -> void:
	if NetClient.role != NetClient.Role.NONE:
		NetClient.leave_room()
	var auto_code := NetClient.consume_initial_room_code()
	if not auto_code.is_empty():
		call_deferred("_player")
		return
	_menu.get_node("Solo").grab_focus()
	var logo: Label = _menu.get_node("Label")
	await get_tree().process_frame
	logo.pivot_offset = logo.size * 0.5
	logo.scale = Vector2(0.92, 0.4)
	create_tween().tween_property(logo, "scale", Vector2.ONE, 0.48).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _solo() -> void:
	get_tree().change_scene_to_file("res://scenes/solo/solo_game.tscn")


func _host() -> void:
	get_tree().change_scene_to_file("res://scenes/host/host_game.tscn")


func _player() -> void:
	get_tree().change_scene_to_file("res://scenes/player/character_creator.tscn")


func _toggle_help() -> void:
	_menu.visible = not _menu.visible
	_help.visible = not _menu.visible
	if _help.visible:
		_help.get_node("Margin/Steps/Back").grab_focus()
	else:
		_menu.get_node("Tutorial").grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and _help.visible:
		_toggle_help()
