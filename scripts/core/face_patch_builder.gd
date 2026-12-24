class_name FacePatchBuilder
extends RefCounted


static func build_head_patch(
	center: Vector3,
	radius: float,
	forward_axis: Vector3,
	up_axis: Vector3,
	half_angle_x_deg: float = 64.0,
	half_angle_y_deg: float = 62.0,
	offset: float = 0.048,
	segs_x: int = 16,
	segs_y: int = 16
) -> ArrayMesh:
	var fwd := forward_axis.normalized()
	var right := up_axis.cross(fwd).normalized()
	var up := fwd.cross(right).normalized()
	var r := radius + offset
	var half_x := deg_to_rad(half_angle_x_deg)
	var half_y := deg_to_rad(half_angle_y_deg)

	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()

	var cols := segs_x + 1
	var rows := segs_y + 1
	verts.resize(cols * rows)
	normals.resize(cols * rows)
	uvs.resize(cols * rows)

	for iy in rows:
		var v := float(iy) / float(segs_y)
		var pitch := lerpf(half_y, -half_y, v)
		var cp := cos(pitch)
		var sp := sin(pitch)
		for ix in cols:
			var u := float(ix) / float(segs_x)
			# From viewer looking at the face (opposite fwd), image left (u=0) must map to viewer left
			var yaw := lerpf(-half_x, half_x, u)
			var dir := (fwd * (cp * cos(yaw)) + right * (cp * sin(yaw)) + up * sp).normalized()
			var idx := iy * cols + ix
			verts[idx] = center + dir * r
			normals[idx] = dir
			uvs[idx] = Vector2(u, v)

	for iy in segs_y:
		for ix in segs_x:
			var a := iy * cols + ix
			var b := a + 1
			var c := a + cols
			var d := c + 1
			# Godot front-face winding (clockwise from outside when viewer sees u left->right, v top->bottom)
			indices.append(a)
			indices.append(b)
			indices.append(d)
			indices.append(a)
			indices.append(d)
			indices.append(c)

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices

	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


static func crop_and_mask_face(source: Image, target_size: int = 256, mirror_x: bool = false) -> Image:
	if source == null or source.is_empty():
		return make_default_face(Color(0.25, 0.3, 0.45), target_size)

	var img := source.duplicate() as Image
	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)
	if mirror_x:
		img.flip_x()

	var w := img.get_width()
	var h := img.get_height()
	var side := mini(w, h)
	var crop_w := clampi(roundi(float(side) * (0.62 / 0.82)), 1, w)
	var crop_h := clampi(roundi(float(side) * (0.86 / 0.96)), 1, h)
	var crop_x := floori(float(w - crop_w) * 0.5)
	var crop_y := floori(float(h - crop_h) * 0.5)
	img = img.get_region(Rect2i(crop_x, crop_y, crop_w, crop_h))
	if img.get_width() != target_size or img.get_height() != target_size:
		img.resize(target_size, target_size, Image.INTERPOLATE_LANCZOS)

	var data := img.get_data()
	var rx := 0.41
	var ry := 0.48
	var feather := 0.05
	var inv_size := 1.0 / float(target_size)
	for y in target_size:
		var ny := ((float(y) + 0.5) * inv_size - 0.5) / ry
		var row_off := y * target_size * 4
		for x in target_size:
			var nx := ((float(x) + 0.5) * inv_size - 0.5) / rx
			var dist := sqrt(nx * nx + ny * ny)
			var mask_a := 1.0 - clampf((dist - (1.0 - feather)) / feather, 0.0, 1.0)
			mask_a = mask_a * mask_a * (3.0 - 2.0 * mask_a)
			var a_idx := row_off + x * 4 + 3
			data[a_idx] = int(roundf(float(data[a_idx]) * mask_a))

	return Image.create_from_data(target_size, target_size, false, Image.FORMAT_RGBA8, data)


static func make_default_face(accent: Color = Color(0.22, 0.24, 0.34), size: int = 256) -> Image:
	var img := Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))

	var cx := float(size) * 0.5
	var cy := float(size) * 0.5
	var rx := float(size) * 0.41
	var ry := float(size) * 0.48
	var skin := Color(0.99, 0.96, 0.90, 1.0)
	var ink := accent.darkened(0.55)
	ink.a = 1.0
	var blush := Color(0.98, 0.62, 0.62, 0.55)

	var left_eye := Vector2(cx - rx * 0.38, cy - ry * 0.14)
	var right_eye := Vector2(cx + rx * 0.38, cy - ry * 0.14)
	var eye_r := float(size) * 0.062

	var left_cheek := Vector2(cx - rx * 0.55, cy + ry * 0.12)
	var right_cheek := Vector2(cx + rx * 0.55, cy + ry * 0.12)
	var cheek_r := float(size) * 0.085

	var smile_center := Vector2(cx, cy + ry * 0.04)
	var smile_r := float(size) * 0.18
	var smile_thick := float(size) * 0.032

	for y in size:
		for x in size:
			var dx := (float(x) + 0.5 - cx) / rx
			var dy := (float(y) + 0.5 - cy) / ry
			var d := sqrt(dx * dx + dy * dy)
			if d > 1.0:
				continue
			var edge_a := clampf((1.0 - d) / 0.05, 0.0, 1.0)
			var col := skin
			col.a = edge_a

			var p := Vector2(float(x) + 0.5, float(y) + 0.5)
			var cd := minf(p.distance_to(left_cheek), p.distance_to(right_cheek))
			if cd < cheek_r:
				var ba := (1.0 - cd / cheek_r) * blush.a
				col = col.lerp(Color(blush.r, blush.g, blush.b, col.a), ba)

			var ed := minf(p.distance_to(left_eye), p.distance_to(right_eye))
			if ed < eye_r:
				var ea := clampf((eye_r - ed) / 2.0, 0.0, 1.0)
				col = col.lerp(Color(ink.r, ink.g, ink.b, col.a), ea)
			# Smile arc in lower half
			var sp := p - smile_center
			if sp.y > smile_r * 0.18:
				var sd := absf(sp.length() - smile_r)
				if sd < smile_thick:
					var sa := clampf((smile_thick - sd) / 2.5, 0.0, 1.0)
					col = col.lerp(Color(ink.r, ink.g, ink.b, col.a), sa)

			img.set_pixel(x, y, col)

	return img
