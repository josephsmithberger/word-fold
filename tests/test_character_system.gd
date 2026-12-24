extends RefCounted


func test_face_patch_front_hemisphere_and_uvs() -> Variant:
	var center := Vector3(0.0, 0.75, -0.01)
	var fwd := Vector3(0.0, 0.0, 1.0)
	var up := Vector3(0.0, 1.0, 0.0)
	var mesh := FacePatchBuilder.build_head_patch(center, 1.05, fwd, up, 38.0, 40.0, 0.02, 12, 12)
	if mesh.get_surface_count() != 1:
		return "Expected 1 surface, got %d" % mesh.get_surface_count()

	var arr := mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var uvs: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
	var inds: PackedInt32Array = arr[Mesh.ARRAY_INDEX]

	if verts.is_empty() or inds.is_empty() or inds.size() % 3 != 0:
		return "Invalid mesh vertex/index counts"

	for i in verts.size():
		var offset := verts[i] - center
		if offset.normalized().dot(fwd) <= 0.1:
			return "Vertex %d is not strictly on front hemisphere" % i
		if normals[i].dot(offset.normalized()) < 0.99:
			return "Normal %d does not point outward" % i
		if uvs[i].x < 0.0 or uvs[i].x > 1.0 or uvs[i].y < 0.0 or uvs[i].y > 1.0:
			return "UV %d out of [0, 1] range: %s" % [i, uvs[i]]

	return true


func test_crop_and_mask_face() -> Variant:
	var src := Image.create_empty(320, 200, false, Image.FORMAT_RGB8)
	src.fill(Color(0.8, 0.4, 0.2))
	var out := FacePatchBuilder.crop_and_mask_face(src, 256, false)
	if out.get_width() != 256 or out.get_height() != 256:
		return "Expected 256x256 output, got %dx%d" % [out.get_width(), out.get_height()]
	if out.get_format() != Image.FORMAT_RGBA8:
		return "Expected FORMAT_RGBA8, got %d" % out.get_format()
	if out.get_pixel(0, 0).a != 0.0 or out.get_pixel(255, 255).a != 0.0:
		return "Corners must be fully transparent"
	var mid := out.get_pixel(128, 128)
	if mid.a < 0.95:
		return "Center pixel alpha should be opaque, got %f" % mid.a
	if absf(mid.r - 0.8) > 0.05 or absf(mid.g - 0.4) > 0.05:
		return "Center pixel color drifted: %s" % mid
	return true


func test_make_default_face() -> Variant:
	var img := FacePatchBuilder.make_default_face(Color("#99f1d4"), 256)
	if img.get_width() != 256 or img.get_height() != 256:
		return "Expected 256x256 default face"
	if img.get_format() != Image.FORMAT_RGBA8:
		return "Expected FORMAT_RGBA8 default face"
	if img.get_pixel(0, 0).a != 0.0 or img.get_pixel(255, 0).a != 0.0:
		return "Default face corners must be transparent"
	if img.get_pixel(128, 128).a < 0.95:
		return "Default face center must be opaque"
	return true


func test_lineup_positions_symmetric_and_spaced() -> Variant:
	for count in range(1, 9):
		var pts := HollowStage.compute_lineup_positions(count)
		if pts.size() != count:
			return "Count %d returned %d positions" % [count, pts.size()]
		var sum_x := 0.0
		for i in count:
			if absf(pts[i].z - 11.4) > 0.001:
				return "Expected straight lineup z=11.4, got %f" % pts[i].z
			sum_x += pts[i].x
			if i > 0:
				var dx := pts[i].x - pts[i - 1].x
				if dx < 1.0:
					return "Players too close for count %d: dx=%f" % [count, dx]
		if absf(sum_x) > 0.001:
			return "Lineup not centered for count %d: sum_x=%f" % [count, sum_x]
	return true


func test_character_profile_defaults() -> Variant:
	var img := FacePatchBuilder.make_default_face(Color("#ffcf88"), 64)
	var prof := CharacterProfile.new("p1", "Pip", Color("#ffcf88"), img)
	if prof.id != "p1" or prof.display_name != "Pip":
		return "Profile fields mismatch"
	if prof.face_image == null or prof.face_image.get_width() != 64:
		return "Profile face image mismatch"
	return true


func test_draw_pad_strokes_undo_and_clear() -> Variant:
	var pad := DrawPad.new()
	pad.size = Vector2(300, 200)
	if pad.get_stroke_count() != 0:
		pad.free()
		return "Expected 0 initial strokes"
	pad.set_brush_color(Color.CORAL)
	pad.set_brush_width(10.0)
	pad.begin_stroke(Vector2(10, 10))
	pad.extend_stroke(Vector2(50, 40))
	pad.extend_stroke(Vector2(90, 25))
	pad.end_stroke()
	if pad.get_stroke_count() != 1:
		pad.free()
		return "Expected 1 stroke after drawing"
	pad.begin_stroke(Vector2(120, 120))
	pad.end_stroke()
	if pad.get_stroke_count() != 2:
		pad.free()
		return "Expected 2 strokes after dot"
	pad.undo()
	if pad.get_stroke_count() != 1:
		pad.free()
		return "Expected 1 stroke after undo"
	pad.clear()
	if pad.get_stroke_count() != 0:
		pad.free()
		return "Expected 0 strokes after clear"
	pad.free()
	return true
