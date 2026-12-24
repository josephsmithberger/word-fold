class_name BoardData
extends RefCounted

const SIDE_TOP: int = 0
const SIDE_RIGHT: int = 1
const SIDE_BOTTOM: int = 2
const SIDE_LEFT: int = 3

var grid_size: int = 5
var seed_value: int = 0
var front_letters: PackedStringArray = PackedStringArray()
var back_letters: PackedStringArray = PackedStringArray()
var folded_sides: Array[bool] = [false, false, false, false]
var fold_enabled: bool = true
var fold_size: int = 1
var fold_permanent: bool = false


func cell_count() -> int:
	return grid_size * grid_size


func coords_to_index(x: int, y: int) -> int:
	return y * grid_size + x


func index_to_coords(idx: int) -> Vector2i:
	return Vector2i(idx % grid_size, int(idx / float(grid_size)))


func get_side_cells(side: int) -> PackedInt32Array:
	var cells: PackedInt32Array = PackedInt32Array()
	if not fold_enabled or side < 0 or side >= 4:
		return cells
	var fs: int = clampi(fold_size, 1, maxi(1, int(grid_size / 2.0)))
	match side:
		SIDE_TOP:
			for y in range(0, fs):
				for x in range(0, grid_size):
					cells.append(coords_to_index(x, y))
		SIDE_RIGHT:
			for y in range(0, grid_size):
				for x in range(grid_size - fs, grid_size):
					cells.append(coords_to_index(x, y))
		SIDE_BOTTOM:
			for y in range(grid_size - fs, grid_size):
				for x in range(0, grid_size):
					cells.append(coords_to_index(x, y))
		SIDE_LEFT:
			for y in range(0, grid_size):
				for x in range(0, fs):
					cells.append(coords_to_index(x, y))
	return cells


func get_cell_sides(cell_index: int) -> PackedInt32Array:
	var sides: PackedInt32Array = PackedInt32Array()
	if not fold_enabled or cell_index < 0 or cell_index >= cell_count():
		return sides
	var c: Vector2i = index_to_coords(cell_index)
	var fs: int = clampi(fold_size, 1, maxi(1, int(grid_size / 2.0)))
	if c.y < fs:
		sides.append(SIDE_TOP)
	if c.x >= grid_size - fs:
		sides.append(SIDE_RIGHT)
	if c.y >= grid_size - fs:
		sides.append(SIDE_BOTTOM)
	if c.x < fs:
		sides.append(SIDE_LEFT)
	return sides


func is_cell_foldable(cell_index: int) -> bool:
	return not get_cell_sides(cell_index).is_empty()


func is_cell_folded(cell_index: int) -> bool:
	if not fold_enabled:
		return false
	for side in get_cell_sides(cell_index):
		if folded_sides[side]:
			return true
	return false


func get_letter_at(cell_index: int) -> String:
	if cell_index < 0 or cell_index >= front_letters.size():
		return ""
	if is_cell_folded(cell_index) and cell_index < back_letters.size():
		return back_letters[cell_index]
	return front_letters[cell_index]


func get_active_letters() -> PackedStringArray:
	var count: int = cell_count()
	var letters: PackedStringArray = PackedStringArray()
	letters.resize(count)
	for i in range(count):
		letters[i] = get_letter_at(i)
	return letters


func can_toggle_side(side: int) -> bool:
	if not fold_enabled or side < 0 or side >= 4:
		return false
	if fold_permanent and folded_sides[side]:
		return false
	return true


func toggle_side(side: int) -> bool:
	if not can_toggle_side(side):
		return false
	folded_sides[side] = not folded_sides[side]
	return true


func is_adjacent(index_a: int, index_b: int) -> bool:
	var count: int = cell_count()
	if index_a < 0 or index_a >= count or index_b < 0 or index_b >= count:
		return false
	if index_a == index_b:
		return false
	var a: Vector2i = index_to_coords(index_a)
	var b: Vector2i = index_to_coords(index_b)
	return absi(a.x - b.x) <= 1 and absi(a.y - b.y) <= 1


func validate_path(path: PackedInt32Array) -> bool:
	if path.is_empty():
		return false
	var count: int = cell_count()
	var seen: Dictionary = {}
	for i in range(path.size()):
		var idx: int = path[i]
		if idx < 0 or idx >= count:
			return false
		if seen.has(idx):
			return false
		seen[idx] = true
		if i > 0 and not is_adjacent(path[i - 1], idx):
			return false
	return true


func path_to_word(path: PackedInt32Array) -> String:
	var out: String = ""
	for idx in path:
		out += get_letter_at(idx).to_lower()
	return out
