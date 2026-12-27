class_name PlayerCharacter
extends Node3D

const CELEBRATE_CLIPS: PackedStringArray = [
	"Jumping",
	"Jab_Cross",
	"Swing_Dancing",
	"Thriller_Part_3",
]
const VICTORY_CLIPS: PackedStringArray = [
	"Swing_Dancing",
	"Jumping",
	"Thriller_Part_3",
]
const IDLE_CLIP := &"Idle"
const WALK_CLIP := &"Walking"
const RUN_CLIP := &"Running_1"
const REACT_CLIP := &"Kidney_Hit"
const DEFEAT_CLIP := &"Falling_Back_Death"

@export var body_color: Color = Color("#ffcf88")
@export var face_texture: Texture2D

@onready var _rig: Node3D = $Rig
@onready var _face_attachment: BoneAttachment3D = $FaceAttachment
@onready var _face_mesh: MeshInstance3D = $FaceAttachment/FaceMesh

var _skeleton: Skeleton3D
var _body_mesh: MeshInstance3D
var _body_material: StandardMaterial3D
var _face_material: StandardMaterial3D
var _anim_player: AnimationPlayer
var _last_celebrate := ""
var _celebrate_timer: SceneTreeTimer
var _celebrate_token := 0
var _initialized := false


func _ready() -> void:
	_setup_rig()
	set_body_color(body_color)
	if face_texture != null:
		_apply_face_texture(face_texture)
	else:
		set_face_image(FacePatchBuilder.make_default_face(body_color))
	play_idle(randf_range(0.0, 1.5))


func _setup_rig() -> void:
	if _initialized:
		return
	_initialized = true
	_skeleton = _rig.find_child("Skeleton3D", true, false) as Skeleton3D
	_body_mesh = _rig.find_child("Stickman", true, false) as MeshInstance3D
	_anim_player = _rig.find_child("AnimationPlayer", true, false) as AnimationPlayer

	if _skeleton != null and _face_attachment != null:
		_face_attachment.use_external_skeleton = true
		_face_attachment.external_skeleton = _face_attachment.get_path_to(_skeleton)
		_face_attachment.bone_name = "Stickman_Joint_5"

	if _body_mesh != null and _body_mesh.mesh != null and _body_mesh.mesh.get_surface_count() > 0:
		var src_mat := _body_mesh.get_active_material(0)
		if src_mat is StandardMaterial3D:
			_body_material = (src_mat as StandardMaterial3D).duplicate() as StandardMaterial3D
		else:
			_body_material = StandardMaterial3D.new()
		_body_material.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
		_body_material.roughness = 0.72
		_body_mesh.set_surface_override_material(0, _body_material)

	if _face_mesh != null:
		var src_face := _face_mesh.get_active_material(0)
		if src_face is StandardMaterial3D:
			_face_material = (src_face as StandardMaterial3D).duplicate() as StandardMaterial3D
		else:
			_face_material = StandardMaterial3D.new()
		_face_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_face_material.cull_mode = BaseMaterial3D.CULL_BACK
		# Keep the photographed face at its original brightness under the night lighting.
		_face_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_face_mesh.material_override = _face_material

	if _anim_player != null:
		_prepare_animations()


func _prepare_animations() -> void:
	var src_lib := _anim_player.get_animation_library("")
	if src_lib == null:
		return
	var lib := src_lib.duplicate(false) as AnimationLibrary
	var in_place_names := PackedStringArray([IDLE_CLIP, WALK_CLIP, RUN_CLIP, REACT_CLIP, DEFEAT_CLIP])
	for clip in CELEBRATE_CLIPS:
		in_place_names.append(clip)

	for anim_name in in_place_names:
		if not lib.has_animation(anim_name):
			continue
		var anim := lib.get_animation(anim_name).duplicate() as Animation
		if anim_name == IDLE_CLIP or anim_name == WALK_CLIP or anim_name == RUN_CLIP:
			anim.loop_mode = Animation.LOOP_LINEAR
		else:
			anim.loop_mode = Animation.LOOP_NONE
		_strip_horizontal_root_motion(anim)
		lib.remove_animation(anim_name)
		lib.add_animation(anim_name, anim)

	_anim_player.remove_animation_library("")
	_anim_player.add_animation_library("", lib)


func _strip_horizontal_root_motion(anim: Animation) -> void:
	for ti in anim.get_track_count():
		if anim.track_get_type(ti) != Animation.TYPE_POSITION_3D:
			continue
		var tp := str(anim.track_get_path(ti))
		if "Hips" not in tp:
			continue
		var key_count := anim.track_get_key_count(ti)
		if key_count <= 0:
			continue
		var base_pos := anim.track_get_key_value(ti, 0) as Vector3
		for ki in key_count:
			var pos := anim.track_get_key_value(ti, ki) as Vector3
			anim.track_set_key_value(ti, ki, Vector3(base_pos.x, pos.y, base_pos.z))


func set_body_color(color: Color) -> void:
	body_color = color
	if not _initialized:
		return
	if _body_material != null:
		var tinted := color.lerp(Color.WHITE, 0.22)
		tinted.a = 1.0
		_body_material.albedo_color = tinted


func set_face_image(image: Image) -> void:
	if image == null or image.is_empty():
		return
	var tex := ImageTexture.create_from_image(image)
	face_texture = tex
	_apply_face_texture(tex)


func _apply_face_texture(tex: Texture2D) -> void:
	if _face_material != null:
		_face_material.albedo_texture = tex
	if _face_mesh != null:
		_face_mesh.visible = tex != null


func play_idle(start_offset: float = 0.0) -> void:
	_celebrate_token += 1
	if _anim_player == null or not _anim_player.has_animation(IDLE_CLIP):
		return
	_anim_player.speed_scale = 0.85
	_anim_player.play(IDLE_CLIP, 0.22)
	if start_offset > 0.0:
		var clip_len := _anim_player.get_animation(IDLE_CLIP).length
		if clip_len > 0.0:
			_anim_player.seek(fmod(start_offset, clip_len), true)


func play_walk(speed: float = 1.15) -> void:
	_celebrate_token += 1
	if _anim_player == null or not _anim_player.has_animation(WALK_CLIP):
		return
	_anim_player.speed_scale = speed
	_anim_player.play(WALK_CLIP, 0.15)


func play_celebrate() -> void:
	if _anim_player == null:
		return
	var choices: Array[String] = []
	for clip in CELEBRATE_CLIPS:
		if _anim_player.has_animation(clip):
			choices.append(clip)
	if choices.is_empty():
		return
	var pick := choices[randi() % choices.size()]
	if choices.size() > 1 and pick == _last_celebrate:
		pick = choices[(choices.find(pick) + 1) % choices.size()]
	_last_celebrate = pick

	_celebrate_token += 1
	var token := _celebrate_token
	var speed := 1.25
	_anim_player.speed_scale = speed
	_anim_player.play(pick, 0.12)
	var anim_len := _anim_player.get_animation(pick).length
	var duration := clampf(anim_len / speed, 0.65, 1.2)
	_celebrate_timer = get_tree().create_timer(duration)
	_celebrate_timer.timeout.connect(func() -> void:
		if token == _celebrate_token and is_inside_tree():
			play_idle()
	)


func play_run(speed: float = 1.28) -> void:
	_celebrate_token += 1
	if _anim_player == null:
		return
	var clip: StringName = RUN_CLIP if _anim_player.has_animation(RUN_CLIP) else WALK_CLIP
	if not _anim_player.has_animation(clip):
		return
	_anim_player.speed_scale = speed
	_anim_player.play(clip, 0.14)


func play_wave_jump() -> void:
	if _anim_player == null:
		return
	if not _anim_player.has_animation(&"Jumping"):
		play_celebrate()
		return
	_celebrate_token += 1
	var token := _celebrate_token
	var speed := 1.2
	_anim_player.speed_scale = speed
	_anim_player.play(&"Jumping", 0.12)
	var anim_len := _anim_player.get_animation(&"Jumping").length
	var duration := clampf(anim_len / speed, 0.6, 1.35)
	_celebrate_timer = get_tree().create_timer(duration)
	_celebrate_timer.timeout.connect(func() -> void:
		if token == _celebrate_token and is_inside_tree():
			play_idle()
	)


func play_victory_loop() -> void:
	if _anim_player == null:
		return
	_celebrate_token += 1
	_play_next_victory_clip(_celebrate_token)


func _play_next_victory_clip(token: int) -> void:
	if token != _celebrate_token or not is_inside_tree() or _anim_player == null:
		return
	var choices: Array[String] = []
	for clip in VICTORY_CLIPS:
		if _anim_player.has_animation(clip):
			choices.append(clip)
	if choices.is_empty():
		play_idle()
		return
	var pick := choices[randi() % choices.size()]
	if choices.size() > 1 and pick == _last_celebrate:
		pick = choices[(choices.find(pick) + 1) % choices.size()]
	_last_celebrate = pick
	var speed := 1.15
	_anim_player.speed_scale = speed
	_anim_player.play(pick, 0.16)
	var anim_len := _anim_player.get_animation(pick).length
	var duration := clampf(anim_len / speed, 0.9, 2.4)
	_celebrate_timer = get_tree().create_timer(duration)
	_celebrate_timer.timeout.connect(func() -> void:
		_play_next_victory_clip(token)
	)


func play_react() -> void:
	if _anim_player == null:
		return
	if not _anim_player.has_animation(REACT_CLIP):
		play_idle()
		return
	_celebrate_token += 1
	var token := _celebrate_token
	var speed := 1.15
	_anim_player.speed_scale = speed
	_anim_player.play(REACT_CLIP, 0.10)
	var anim_len := _anim_player.get_animation(REACT_CLIP).length
	var duration := clampf(anim_len / speed, 0.5, 1.1)
	_celebrate_timer = get_tree().create_timer(duration)
	_celebrate_timer.timeout.connect(func() -> void:
		if token == _celebrate_token and is_inside_tree():
			play_idle()
	)


func play_defeat() -> void:
	_celebrate_token += 1
	if _anim_player == null:
		return
	if not _anim_player.has_animation(DEFEAT_CLIP):
		play_idle()
		return
	_anim_player.speed_scale = 1.05
	_anim_player.play(DEFEAT_CLIP, 0.18)
