extends RefCounted

# The public join URL fits a version 3-L QR in byte mode (one block).
const URL := "https://wordfold.josephsmithberger.com/?room="
const SIZE := 29
const DATA_BYTES := 55
const CHECK_BYTES := 15
const FORMAT := 0x77c4 # Level L, mask 0
const QUIET := 4


static func make(code: String, base_url: String = "") -> ImageTexture:
	var full_url := URL + code
	if not base_url.is_empty():
		var candidate := base_url.trim_suffix("/") + "/?room=" + code
		if candidate.to_utf8_buffer().size() <= DATA_BYTES - 2:
			full_url = candidate
	var payload := full_url.to_utf8_buffer()
	assert(payload.size() <= DATA_BYTES - 2)
	var data := PackedByteArray([0x40 | (payload.size() >> 4)])
	var carry := payload.size() << 4
	for byte in payload:
		data.append((carry | (byte >> 4)) & 255)
		carry = byte << 4
	data.append(carry & 255)
	var pad := 0xec
	while data.size() < DATA_BYTES:
		data.append(pad)
		pad ^= 0xec ^ 0x11
	data.append_array(_check_bytes(data))

	var cells := _patterns()
	var bit := 0
	var right := SIZE - 1
	var up := true
	while right > 0:
		if right == 6:
			right -= 1
		for row in SIZE:
			var y := SIZE - 1 - row if up else row
			for x in [right, right - 1]:
				var point := Vector2i(x, y)
				if cells.has(point):
					continue
				var dark := bit < data.size() * 8 and (data[bit >> 3] & (128 >> (bit % 8))) != 0
				cells[point] = dark != ((point.x + y) % 2 == 0)
				bit += 1
		right -= 2
		up = not up

	var width := SIZE + 2 * QUIET
	var image := Image.create(width, width, false, Image.FORMAT_RGB8)
	image.fill(Color.WHITE)
	for point: Vector2i in cells:
		if cells[point]:
			image.set_pixelv(point + Vector2i.ONE * QUIET, Color.BLACK)
	return ImageTexture.create_from_image(image)


static func _patterns() -> Dictionary[Vector2i, bool]:
	var cells: Dictionary[Vector2i, bool] = {}
	for i in SIZE:
		cells[Vector2i(i, 6)] = i % 2 == 0
		cells[Vector2i(6, i)] = i % 2 == 0
	for center: Vector2i in [Vector2i(3, 3), Vector2i(25, 3), Vector2i(3, 25), Vector2i(22, 22)]:
		var alignment := center == Vector2i(22, 22)
		var radius := 2 if alignment else 4
		for dx in range(-radius, radius + 1):
			for dy in range(-radius, radius + 1):
				var distance := maxi(absi(dx), absi(dy))
				var point := center + Vector2i(dx, dy)
				if Rect2i(0, 0, SIZE, SIZE).has_point(point):
					cells[point] = distance != 1 if alignment else distance != 2 and distance != 4
	for i in 15:
		var dark := (FORMAT & (1 << i)) != 0
		if i < 8:
			cells[Vector2i(8, i if i < 6 else i + 1)] = dark
			cells[Vector2i(SIZE - 1 - i, 8)] = dark
		else:
			cells[Vector2i(7 if i == 8 else 14 - i, 8)] = dark
			cells[Vector2i(8, SIZE - 15 + i)] = dark
	cells[Vector2i(8, SIZE - 8)] = true
	return cells


# Reed-Solomon remainder in the QR field.
static func _check_bytes(data: PackedByteArray) -> PackedByteArray:
	var divisor := PackedByteArray([1])
	var factor := 1
	for degree in CHECK_BYTES:
		divisor.append(0)
		for i in range(degree + 1, 0, -1):
			divisor[i] ^= _multiply(divisor[i - 1], factor)
		factor = _multiply(factor, 2)
	var work := data.duplicate()
	work.resize(DATA_BYTES + CHECK_BYTES)
	for i in DATA_BYTES:
		var leading := work[i]
		for j in divisor.size():
			work[i + j] ^= _multiply(divisor[j], leading)
	return work.slice(DATA_BYTES)


static func _multiply(a: int, b: int) -> int:
	var product := 0
	while b > 0:
		if b & 1:
			product ^= a
		b >>= 1
		a <<= 1
		if a & 256:
			a ^= 0x11d
	return product
