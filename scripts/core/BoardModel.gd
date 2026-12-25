class_name BoardModel
extends RefCounted
## 10x10 像素畫框核心狀態模型
## 負責碎塊旋轉、翻轉、剪裁連通性檢查、放置與裂痕計算。

const DEFAULT_GRID_SIZE := 20
const BASE_MAX_CRACKS := 3

var grid_size: int = DEFAULT_GRID_SIZE
var grid: Array = [] # grid[y][x] = null 或 Dictionary{piece_uid, texture_id, crack_count, depth}
var pieces_placed: int = 0
var total_cracks: int = 0
var max_cracks: int = BASE_MAX_CRACKS
var next_uid: int = 1

func _init(p_max_cracks: int = BASE_MAX_CRACKS, p_grid_size: int = DEFAULT_GRID_SIZE) -> void:
	max_cracks = p_max_cracks
	grid_size = clampi(p_grid_size, 10, 30)
	reset(p_max_cracks, grid_size)

func reset(p_max_cracks: int = BASE_MAX_CRACKS, p_grid_size: int = -1) -> void:
	max_cracks = p_max_cracks
	if p_grid_size > 0:
		grid_size = clampi(p_grid_size, 10, 30)
	pieces_placed = 0
	total_cracks = 0
	next_uid = 1
	grid.clear()
	for y in range(grid_size):
		var row: Array = []
		row.resize(grid_size)
		for x in range(grid_size):
			row[x] = null
		grid.append(row)

func clone() -> BoardModel:
	var copy := BoardModel.new(max_cracks, grid_size)
	copy.pieces_placed = pieces_placed
	copy.total_cracks = total_cracks
	copy.next_uid = next_uid
	for y in range(grid_size):
		for x in range(grid_size):
			if grid[y][x] != null:
				copy.grid[y][x] = grid[y][x].duplicate()
	return copy

func is_in_bounds(pos: Vector2i) -> bool:
	return pos.x >= 0 and pos.x < grid_size and pos.y >= 0 and pos.y < grid_size

func get_cell(pos: Vector2i):
	if not is_in_bounds(pos):
		return null
	return grid[pos.y][pos.x]

func get_occupied_count() -> int:
	var count := 0
	for y in range(grid_size):
		for x in range(grid_size):
			if grid[y][x] != null:
				count += 1
	return count

func get_gold_foil_count() -> int:
	var count := 0
	for y in range(grid_size):
		for x in range(grid_size):
			var c = grid[y][x]
			if c != null and c["texture_id"] == "gold_foil":
				count += 1
	return count

func check_placement(cells: Array[Vector2i], origin: Vector2i) -> Dictionary:
	var world_cells: Array[Vector2i] = []
	var new_cracks := 0
	for c in cells:
		var wp := origin + c
		if not is_in_bounds(wp):
			return {
				"in_bounds": false,
				"new_cracks": 0,
				"would_shatter": false,
				"world_cells": world_cells,
			}
		world_cells.append(wp)
		if grid[wp.y][wp.x] != null:
			new_cracks += 1
	return {
		"in_bounds": true,
		"new_cracks": new_cracks,
		"would_shatter": (total_cracks + new_cracks) > max_cracks,
		"world_cells": world_cells,
	}

func place_piece(cells: Array[Vector2i], origin: Vector2i, texture_id: String) -> Dictionary:
	var info := check_placement(cells, origin)
	if not info["in_bounds"]:
		return {"placed": false, "shattered": false, "new_cracks": 0}

	var uid := next_uid
	next_uid += 1
	for wp in info["world_cells"]:
		var existing = grid[wp.y][wp.x]
		if existing == null:
			grid[wp.y][wp.x] = {
				"piece_uid": uid,
				"texture_id": texture_id,
				"crack_count": 0,
				"depth": 1,
			}
		else:
			grid[wp.y][wp.x] = {
				"piece_uid": uid,
				"texture_id": texture_id,
				"crack_count": int(existing["crack_count"]) + 1,
				"depth": int(existing["depth"]) + 1,
			}

	pieces_placed += 1
	total_cracks += int(info["new_cracks"])
	return {
		"placed": true,
		"shattered": total_cracks > max_cracks,
		"new_cracks": int(info["new_cracks"]),
		"world_cells": info["world_cells"],
	}

func has_any_safe_placement(hand_pieces: Array) -> bool:
	for p in hand_pieces:
		var base_cells: Array[Vector2i] = p["cells"]
		for flip_i in range(2):
			var cur := base_cells if flip_i == 0 else flip_cells_h(base_cells)
			for _rot in range(4):
				for y in range(grid_size):
					for x in range(grid_size):
						var chk := check_placement(cur, Vector2i(x, y))
						if chk["in_bounds"] and not chk["would_shatter"]:
							return true
				cur = rotate_cells_cw(cur)
	return false

func find_random_origin(cells: Array[Vector2i], prefer_safe: bool = true) -> Vector2i:
	var bsize := get_bounds_size(cells)
	var max_x := maxi(0, grid_size - bsize.x)
	var max_y := maxi(0, grid_size - bsize.y)
	var safe_list: Array[Vector2i] = []
	var fallback_list: Array[Vector2i] = []
	for y in range(max_y + 1):
		for x in range(max_x + 1):
			var pos := Vector2i(x, y)
			var chk := check_placement(cells, pos)
			if chk["in_bounds"]:
				if not chk["would_shatter"]:
					safe_list.append(pos)
				else:
					fallback_list.append(pos)
	if prefer_safe and not safe_list.is_empty():
		return safe_list[randi() % safe_list.size()]
	if not fallback_list.is_empty():
		return fallback_list[randi() % fallback_list.size()]
	return Vector2i.ZERO

# ---------------- 靜態幾何工具 ----------------

static func normalize_cells(cells: Array[Vector2i]) -> Array[Vector2i]:
	if cells.is_empty():
		return []
	var min_x := cells[0].x
	var min_y := cells[0].y
	for c in cells:
		if c.x < min_x:
			min_x = c.x
		if c.y < min_y:
			min_y = c.y
	var out: Array[Vector2i] = []
	for c in cells:
		out.append(Vector2i(c.x - min_x, c.y - min_y))
	return out

static func rotate_cells_cw(cells: Array[Vector2i]) -> Array[Vector2i]:
	var rotated: Array[Vector2i] = []
	for c in cells:
		rotated.append(Vector2i(-c.y, c.x))
	return normalize_cells(rotated)

static func flip_cells_h(cells: Array[Vector2i]) -> Array[Vector2i]:
	var flipped: Array[Vector2i] = []
	for c in cells:
		flipped.append(Vector2i(-c.x, c.y))
	return normalize_cells(flipped)

static func get_bounds_size(cells: Array[Vector2i]) -> Vector2i:
	if cells.is_empty():
		return Vector2i.ZERO
	var max_x := 0
	var max_y := 0
	for c in cells:
		if c.x > max_x:
			max_x = c.x
		if c.y > max_y:
			max_y = c.y
	return Vector2i(max_x + 1, max_y + 1)

static func are_cells_connected(cells: Array[Vector2i]) -> bool:
	if cells.size() <= 1:
		return true
	var lookup: Dictionary = {}
	for c in cells:
		lookup[c] = true
	var visited: Dictionary = {}
	var queue: Array[Vector2i] = [cells[0]]
	visited[cells[0]] = true
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	while not queue.is_empty():
		var cur: Vector2i = queue.pop_front()
		for d in dirs:
			var nxt: Vector2i = cur + d
			if lookup.has(nxt) and not visited.has(nxt):
				visited[nxt] = true
				queue.append(nxt)
	return visited.size() == cells.size()

static func can_snip_cell(cells: Array[Vector2i], target: Vector2i) -> bool:
	if cells.size() < 2:
		return false
	var remaining: Array[Vector2i] = []
	var found := false
	for c in cells:
		if c == target:
			found = true
		else:
			remaining.append(c)
	if not found:
		return false
	return are_cells_connected(remaining)

static func snip_cell(cells: Array[Vector2i], target: Vector2i) -> Array[Vector2i]:
	if not can_snip_cell(cells, target):
		return cells
	var remaining: Array[Vector2i] = []
	for c in cells:
		if c != target:
			remaining.append(c)
	return normalize_cells(remaining)
