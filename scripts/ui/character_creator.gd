class_name CharacterCreator
extends Control

signal character_confirmed(profile: CharacterProfile)

const NetClientScript := preload("res://scripts/net/net_client.gd")
const PRESET_COLORS: Array[Color] = [
	Color("#ffcf88"),
	Color("#99f1d4"),
	Color("#ffabc3"),
	Color("#b6caff"),
	Color("#d8b4fe"),
	Color("#fde68a"),
]

@onready var _layout: BoxContainer = $SafeMargin/Stack/Layout
@onready var _camera_feed: CameraFeedView = $SafeMargin/Stack/Layout/CapturePane/CameraAspect/CameraFrame/CameraFeed
@onready var _enable_cam_btn: Button = $SafeMargin/Stack/Layout/CapturePane/CameraAspect/CameraFrame/EnableCamera
@onready var _status_label: Label = $SafeMargin/Stack/Layout/CapturePane/Status
@onready var _shutter_btn: Button = $SafeMargin/Stack/Layout/CapturePane/Buttons/Shutter
@onready var _photo_dialog: FileDialog = $PhotoDialog
@onready var _preview_env: WorldEnvironment = $SafeMargin/Stack/Layout/PreviewPane/PreviewAspect/PreviewView/PreviewViewport/PreviewRig/Env
@onready var _preview_char: PlayerCharacter = $SafeMargin/Stack/Layout/PreviewPane/PreviewAspect/PreviewView/PreviewViewport/PreviewRig/PlayerCharacter
@onready var _swatches: HBoxContainer = $SafeMargin/Stack/Layout/PreviewPane/Swatches
@onready var _name_input: LineEdit = $SafeMargin/Stack/Layout/PreviewPane/NameInput
@onready var _room_code_input: LineEdit = $SafeMargin/Stack/Layout/PreviewPane/RoomCodeInput
@onready var _join_btn: Button = $SafeMargin/Stack/Layout/PreviewPane/JoinButton
@onready var _error_label: Label = $SafeMargin/Stack/Layout/PreviewPane/ErrorLabel

var _selected_color: Color = PRESET_COLORS[0]
var _face_image: Image = null
var _has_face := false
var _using_custom_face := false
var _last_name_text := ""
var _last_room_text := ""
var _joining := false
var _web_name: JavaScriptObject
var _web_code: JavaScriptObject
var _web_key: JavaScriptObject
var _web_view_changed: JavaScriptObject
var _web_view: JavaScriptObject


func _ready() -> void:
	_camera_feed.photo_taken.connect(_on_photo_taken)
	_camera_feed.camera_ready.connect(_on_camera_ready)
	_camera_feed.camera_unavailable.connect(_on_camera_unavailable)

	NetClient.joined_room.connect(_on_joined_room)
	NetClient.server_error.connect(_on_server_error)
	NetClient.connection_state_changed.connect(_on_connection_state_changed)

	_enable_cam_btn.visible = OS.has_feature("web")
	_shutter_btn.disabled = OS.has_feature("web")
	_status_label.text = "Tap Enable Camera, then snap a photo" if OS.has_feature("web") else "Starting camera…"

	_name_input.text_changed.connect(_on_name_changed)
	_name_input.text_submitted.connect(_on_name_submitted)
	_name_input.focus_exited.connect(_sync_join_state)

	_room_code_input.text_changed.connect(_on_room_code_changed)
	_room_code_input.text_submitted.connect(_on_room_code_submitted)
	_room_code_input.focus_exited.connect(_sync_join_state)

	if NetClient.room_code.is_empty() and NetClient.pending_join_room_code.is_empty():
		NetClient.consume_initial_room_code()
	if not NetClient.room_code.is_empty():
		_room_code_input.text = NetClientScript.sanitize_room_code(NetClient.room_code)
	elif not NetClient.pending_join_room_code.is_empty():
		_room_code_input.text = NetClientScript.sanitize_room_code(NetClient.pending_join_room_code)

	_apply_web_lighting_compensation()
	var swatch_icon := make_swatch_icon(20)
	var swatch_buttons := _swatches.get_children()
	for i in mini(swatch_buttons.size(), PRESET_COLORS.size()):
		var btn := swatch_buttons[i] as Button
		if btn == null:
			continue
		var c := PRESET_COLORS[i]
		btn.text = ""
		btn.icon = swatch_icon
		btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		btn.modulate = Color.WHITE
		btn.add_theme_color_override("icon_normal_color", c)
		btn.add_theme_color_override("icon_hover_color", c.lightened(0.15))
		btn.add_theme_color_override("icon_pressed_color", c.darkened(0.1))
		btn.add_theme_color_override("icon_focus_color", c)
		btn.pressed.connect(func() -> void: _select_color(c))

	if CharacterStore.has_local_profile():
		var existing := CharacterStore.local_profile
		_name_input.text = existing.display_name
		_select_color(existing.body_color)
		if existing.face_image != null:
			_face_image = existing.face_image
			_has_face = true
			_using_custom_face = true
			_preview_char.set_face_image(_face_image)
			_shutter_btn.text = "Retake Photo"
		else:
			_use_default_face()
	else:
		_select_color(PRESET_COLORS[0])
		_use_default_face()

	_last_name_text = _name_input.text
	_last_room_text = _room_code_input.text
	_sync_join_state()
	if OS.has_feature("web"):
		# Safari needs a direct tap on an editable DOM element. A canvas blur
		# is expected when the browser hands focus to the keyboard.
		_web_key = JavaScriptBridge.create_callback(_on_web_key)
		_web_name = _make_web_field(_name_input, "words", "next")
		_web_code = _make_web_field(_room_code_input, "characters", "go")
		_web_view = JavaScriptBridge.get_interface("window").visualViewport
		if _web_view != null:
			_web_view_changed = JavaScriptBridge.create_callback(_on_web_view_changed)
			_web_view.addEventListener("resize", _web_view_changed)
			_web_view.addEventListener("scroll", _web_view_changed)
			JavaScriptBridge.get_interface("window").addEventListener("scroll", _web_view_changed)
	elif _room_code_input.text.length() == 4 and _name_input.text.is_empty():
		_name_input.grab_focus()
	_layout_changed()


func _make_web_field(field: LineEdit, capitals: String, enter_hint: String) -> JavaScriptObject:
	var document := JavaScriptBridge.get_interface("document")
	var element: JavaScriptObject = document.createElement("input")
	element.type = "text"
	element.value = field.text
	element.placeholder = field.placeholder_text
	element.maxLength = field.max_length
	element.autocomplete = "off"
	element.spellcheck = false
	element.setAttribute("aria-label", field.placeholder_text)
	element.setAttribute("autocorrect", "off")
	element.setAttribute("autocapitalize", capitals)
	element.setAttribute("enterkeyhint", enter_hint)
	element.style.cssText = "position:absolute;box-sizing:border-box;text-align:center;color-scheme:dark;touch-action:manipulation;user-select:text;-webkit-user-select:text;z-index:1"
	element.addEventListener("keydown", _web_key)
	document.body.appendChild(element)
	# Keep the LineEdit in its container as the layout and validation source.
	field.self_modulate.a = 0.0
	field.focus_mode = Control.FOCUS_NONE
	field.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Both positions depend on both rectangles. Wait for containers to finish
	# laying out their children before measuring either field.
	field.item_rect_changed.connect(_on_web_view_changed, CONNECT_DEFERRED)
	return element


func _place_web_field(field: LineEdit, element: JavaScriptObject) -> void:
	# Map the logical game rectangle into CSS pixels, including Retina displays.
	var canvas: JavaScriptObject = JavaScriptBridge.get_interface("document").querySelector("canvas")
	var bounds: JavaScriptObject = canvas.getBoundingClientRect()
	var scale_xy := Vector2(bounds.width, bounds.height) / get_viewport_rect().size
	var rect := field.get_global_rect()
	# Use page coordinates throughout. Safari can scroll the document as
	# well as pan the visible viewport when refocusing a field.
	var origin := Vector2(canvas.offsetLeft, canvas.offsetTop)
	var pos := rect.position * scale_xy + origin
	var extent := rect.size * scale_xy
	# iOS shrinks the visible area without resizing the game canvas. Move
	# both fields together so Next and Go stay usable above the keyboard.
	if _web_view != null:
		var top := _name_input.get_global_rect().position.y * scale_xy.y + origin.y
		var bottom := _room_code_input.get_global_rect().end.y * scale_xy.y + origin.y
		var visible_start := float(_web_view.pageTop)
		var visible_end := visible_start + float(_web_view.height)
		pos.y += maxf(visible_start + 6.0 - top, minf(0.0, visible_end - 16.0 - bottom))
	element.style.left = "%fpx" % pos.x
	element.style.top = "%fpx" % pos.y
	element.style.width = "%fpx" % extent.x
	element.style.height = "%fpx" % extent.y
	element.style.fontSize = "%fpx" % maxf(16.0, extent.y * 0.5)


func _on_web_view_changed(_args: Array = []) -> void:
	if is_inside_tree() and _web_name != null and _web_code != null:
		_place_web_field(_name_input, _web_name)
		_place_web_field(_room_code_input, _web_code)


func _on_web_key(args: Array) -> void:
	var event: JavaScriptObject = args[0]
	if event.isComposing or event.key != "Enter":
		return
	event.preventDefault()
	if event.target.enterKeyHint == "next" and str(_web_code.value).length() < 4:
		_web_code.focus()
	else:
		event.target.blur()
		_on_join_pressed.call_deferred()


func _read_web_fields() -> void:
	if _web_name == null:
		return
	var display_name := str(_web_name.value)
	var raw_code := str(_web_code.value)
	if display_name != _name_input.text:
		_name_input.text = display_name
	if raw_code != _room_code_input.text:
		var code := NetClientScript.sanitize_room_code(raw_code)
		if raw_code != code:
			var caret: int = int(_web_code.selectionStart)
			_web_code.value = code
			_web_code.setSelectionRange(caret, caret)
		_room_code_input.text = code


func _exit_tree() -> void:
	if _web_view != null:
		_web_view.removeEventListener("resize", _web_view_changed)
		_web_view.removeEventListener("scroll", _web_view_changed)
		JavaScriptBridge.get_interface("window").removeEventListener("scroll", _web_view_changed)
	for element in [_web_name, _web_code]:
		if element != null:
			element.removeEventListener("keydown", _web_key)
			element.remove()
	if NetClient.joined_room.is_connected(_on_joined_room):
		NetClient.joined_room.disconnect(_on_joined_room)
	if NetClient.server_error.is_connected(_on_server_error):
		NetClient.server_error.disconnect(_on_server_error)
	if NetClient.connection_state_changed.is_connected(_on_connection_state_changed):
		NetClient.connection_state_changed.disconnect(_on_connection_state_changed)


func _process(_delta: float) -> void:
	_read_web_fields()
	if _name_input.text != _last_name_text:
		_last_name_text = _name_input.text
		_sync_join_state()
	if _room_code_input.text != _last_room_text:
		_on_room_code_changed(_room_code_input.text)


static func make_swatch_icon(diameter: int = 20) -> ImageTexture:
	var img := Image.create_empty(diameter, diameter, false, Image.FORMAT_RGBA8)
	var center := float(diameter - 1) * 0.5
	var radius := float(diameter) * 0.44
	for y in diameter:
		for x in diameter:
			var dist := Vector2(float(x) - center, float(y) - center).length()
			var alpha := clampf(radius + 0.7 - dist, 0.0, 1.0)
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, alpha))
	return ImageTexture.create_from_image(img)


func _apply_web_lighting_compensation() -> void:
	if not (OS.has_feature("web") or RenderingServer.get_current_rendering_method() == "gl_compatibility"):
		return
	if _preview_env != null and _preview_env.environment != null:
		var env := _preview_env.environment.duplicate() as Environment
		env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
		env.ambient_light_energy = 0.82
		env.tonemap_exposure = 1.0
		_preview_env.environment = env


func _layout_changed() -> void:
	if not is_node_ready():
		return
	var portrait := size.y > size.x
	_layout.vertical = portrait
	_on_web_view_changed()


func _select_color(color: Color) -> void:
	_selected_color = color
	_preview_char.set_body_color(color)
	if not _using_custom_face:
		_face_image = FacePatchBuilder.make_default_face(color)
		_has_face = true
		_preview_char.set_face_image(_face_image)


func _on_enable_camera_pressed() -> void:
	_enable_cam_btn.disabled = true
	_enable_cam_btn.text = "Requesting…"
	_status_label.text = "Allow camera access in your browser"
	_camera_feed.request_web_camera()


func _on_camera_ready() -> void:
	_enable_cam_btn.visible = false
	_shutter_btn.disabled = false
	_status_label.text = "Line up your face inside the oval"


func _on_camera_unavailable(reason: String) -> void:
	_enable_cam_btn.visible = false
	_shutter_btn.disabled = true
	if OS.has_feature("web"):
		_status_label.text = "Camera unavailable in browser embed — use Choose Photo or Default Face"
	elif reason == "no_camera" and OS.get_name() == "macOS":
		_status_label.text = "No live camera in Xogot preview — choose a photo or use default"
	else:
		_status_label.text = "Camera unavailable (%s) — choose a photo or use default" % reason
	if not _has_face:
		_use_default_face()


func _on_choose_photo_pressed() -> void:
	if OS.has_feature("web"):
		_camera_feed.request_web_photo_upload()
	else:
		_photo_dialog.popup_centered_ratio(0.75)


func _on_photo_file_selected(path: String) -> void:
	if not _camera_feed.load_image_file(path):
		_status_label.text = "Could not load image — try a PNG, JPG, or WebP"


func _on_shutter_pressed() -> void:
	if _camera_feed.is_camera_active():
		_camera_feed.take_photo()


func _on_photo_taken(image: Image) -> void:
	_face_image = image
	_has_face = true
	_using_custom_face = true
	_preview_char.set_face_image(image)
	_preview_char.play_celebrate()
	_shutter_btn.text = "Retake Photo"
	_status_label.text = "Ready to join! Your name is optional."
	_sync_join_state()


func _on_use_default_pressed() -> void:
	_use_default_face()
	_preview_char.play_celebrate()


func _use_default_face() -> void:
	_face_image = FacePatchBuilder.make_default_face(_selected_color)
	_has_face = true
	_using_custom_face = false
	_preview_char.set_face_image(_face_image)
	_sync_join_state()


func _on_name_changed(_text: String) -> void:
	_last_name_text = _name_input.text
	_sync_join_state()


func _on_name_submitted(_text: String) -> void:
	_name_input.release_focus()
	_last_name_text = _name_input.text
	_sync_join_state()
	if _room_code_input.text.strip_edges().length() < 4:
		_room_code_input.grab_focus()
		return
	if not _join_btn.disabled:
		_on_join_pressed()


func _on_room_code_changed(new_text: String) -> void:
	var caret := _room_code_input.caret_column
	var clean := NetClientScript.sanitize_room_code(new_text)
	if clean != new_text:
		_room_code_input.text = clean
		_room_code_input.caret_column = mini(caret, clean.length())
	_last_room_text = _room_code_input.text
	_error_label.visible = false
	_sync_join_state()


func _on_room_code_submitted(_text: String) -> void:
	_room_code_input.release_focus()
	_last_room_text = _room_code_input.text
	_sync_join_state()
	if not _join_btn.disabled:
		_on_join_pressed()


func _sync_join_state() -> void:
	var has_room := NetClientScript.sanitize_room_code(_room_code_input.text).length() == 4
	_join_btn.disabled = _joining or not (has_room and _has_face)


func _on_join_pressed() -> void:
	if _joining:
		return
	_read_web_fields()
	var clean_name := _name_input.text.strip_edges()
	var clean_code := NetClientScript.sanitize_room_code(_room_code_input.text)
	if clean_code.length() != 4:
		_sync_join_state()
		return
	var face := _face_image if _face_image != null else FacePatchBuilder.make_default_face(_selected_color)
	var profile := CharacterProfile.new(
		"local_%d" % Time.get_ticks_msec(),
		clean_name,
		_selected_color,
		face
	)
	CharacterStore.set_local_profile(profile)
	_joining = true
	_error_label.visible = false
	_join_btn.text = "Joining…"
	_join_btn.disabled = true
	NetClient.player_join_room(clean_code, profile)


func _on_joined_room(_room_code: String, _player_id: String, _waiting: bool) -> void:
	_joining = false
	_join_btn.text = "Join Game"
	_camera_feed.stop_camera()
	if CharacterStore.has_local_profile():
		character_confirmed.emit(CharacterStore.local_profile)
	if NetClient.room_phase == "playing" and not NetClient.waiting_for_next_round and NetClient.current_board != null:
		var game := preload("res://scenes/solo/solo_game.tscn").instantiate() as SoloGame
		game.online_multiplayer = true
		get_tree().change_scene_to_node(game)
	else:
		get_tree().change_scene_to_file("res://scenes/player/waiting_room.tscn")


func _on_server_error(_code: String, message: String) -> void:
	_joining = false
	_join_btn.text = "Join Game"
	_error_label.text = message
	_error_label.visible = true
	_sync_join_state()


func _on_connection_state_changed(state: String, detail: String) -> void:
	if _joining and state == "disconnected":
		_joining = false
		_join_btn.text = "Join Game"
		_error_label.text = "Could not connect (%s). Check server & try again." % detail
		_error_label.visible = true
		_sync_join_state()


func _on_back_pressed() -> void:
	_joining = false
	NetClient.pending_join_room_code = ""
	NetClient.leave_room()
	_camera_feed.stop_camera()
	get_tree().change_scene_to_file("res://scenes/title_screen.tscn")


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_on_back_pressed()
