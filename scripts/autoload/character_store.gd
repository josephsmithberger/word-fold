extends Node

var local_profile: CharacterProfile = null


func set_local_profile(profile: CharacterProfile) -> void:
	local_profile = profile


func has_local_profile() -> bool:
	return local_profile != null and not local_profile.display_name.is_empty()


func clear_local_profile() -> void:
	local_profile = null
