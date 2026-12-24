class_name CharacterProfile
extends RefCounted

var id: String = ""
var display_name: String = ""
var body_color: Color = Color("#ffcf88")
var face_image: Image = null


func _init(
	p_id: String = "",
	p_name: String = "",
	p_color: Color = Color("#ffcf88"),
	p_face: Image = null
) -> void:
	id = p_id
	display_name = p_name
	body_color = p_color
	face_image = p_face
