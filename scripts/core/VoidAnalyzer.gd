class_name VoidAnalyzer
extends RefCounted
## Flood-Fill 封閉留白空洞偵測與異質接縫分析器

const DIRS := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]

static func get_max_void_size(grid_size: int) -> int:
	if grid_size <= 10:
		return 18
	elif grid_size <= 20:
		return 24
	return 36

static func analyze(board: BoardModel) -> Dictionary:
	var n := board.grid_size
	var max_void := get_max_void_size(n)
	var exterior: Dictionary = {}
	var queue: Array[Vector2i] = []

	# 1. 從畫框四邊界向內 Flood-Fill，標記所有「未封閉的外部空白」
	for x in range(n):
		for y in [0, n - 1]:
			var p := Vector2i(x, y)
			if board.get_cell(p) == null and not exterior.has(p):
				exterior[p] = true
				queue.append(p)
	for y in range(n):
		for x in [0, n - 1]:
			var p := Vector2i(x, y)
			if board.get_cell(p) == null and not exterior.has(p):
				exterior[p] = true
				queue.append(p)

	while not queue.is_empty():
		var cur: Vector2i = queue.pop_front()
		for d in DIRS:
			var nxt: Vector2i = cur + d
			if board.is_in_bounds(nxt) and board.get_cell(nxt) == null and not exterior.has(nxt):
				exterior[nxt] = true
				queue.append(nxt)

	# 2. 收集所有被完全包圍的「封閉留白空洞」連通區塊
	var visited_void: Dictionary = {}
	var voids: Array = []
	var void_cell_map: Dictionary = {} # Vector2i -> void index

	for y in range(n):
		for x in range(n):
			var start := Vector2i(x, y)
			if board.get_cell(start) == null and not exterior.has(start) and not visited_void.has(start):
				var comp: Array[Vector2i] = []
				var q: Array[Vector2i] = [start]
				visited_void[start] = true
				while not q.is_empty():
					var c: Vector2i = q.pop_front()
					comp.append(c)
					for d in DIRS:
						var nxt: Vector2i = c + d
						if board.is_in_bounds(nxt) and board.get_cell(nxt) == null and not exterior.has(nxt) and not visited_void.has(nxt):
							visited_void[nxt] = true
							q.append(nxt)
				var info := _classify_void(comp, max_void)
				var v_idx := voids.size()
				voids.append(info)
				for vc in comp:
					void_cell_map[vc] = v_idx

	# 3. 偵測所有「異質接縫」（相鄰且花紋不同的像素邊）
	var seam_edges: Array = []
	for y in range(n):
		for x in range(n):
			var cell = board.grid[y][x]
			if cell == null:
				continue
			# 檢查右方與下方，避免重複計算
			if x + 1 < n and board.grid[y][x + 1] != null:
				var right_cell = board.grid[y][x + 1]
				if cell["texture_id"] != right_cell["texture_id"]:
					seam_edges.append({"a": Vector2i(x, y), "b": Vector2i(x + 1, y)})
			if y + 1 < n and board.grid[y + 1][x] != null:
				var down_cell = board.grid[y + 1][x]
				if cell["texture_id"] != down_cell["texture_id"]:
					seam_edges.append({"a": Vector2i(x, y), "b": Vector2i(x, y + 1)})

	return {
		"voids": voids,
		"void_cell_map": void_cell_map,
		"seam_edges": seam_edges,
		"seam_count": seam_edges.size(),
	}

static func _classify_void(cells: Array[Vector2i], max_void_size: int = 24) -> Dictionary:
	var count := cells.size()
	var min_x := cells[0].x
	var max_x := cells[0].x
	var min_y := cells[0].y
	var max_y := cells[0].y
	var cell_set: Dictionary = {}
	var sum_x := 0.0
	var sum_y := 0.0
	for c in cells:
		cell_set[c] = true
		sum_x += c.x
		sum_y += c.y
		if c.x < min_x: min_x = c.x
		if c.x > max_x: max_x = c.x
		if c.y < min_y: min_y = c.y
		if c.y > max_y: max_y = c.y

	var bw := max_x - min_x + 1
	var bh := max_y - min_y + 1
	var center := Vector2(sum_x / float(count), sum_y / float(count))

	var kind := "chamber"
	var label := "畫中留白"
	var base_mult := 0.35

	if count > max_void_size:
		kind = "oversized"
		label = "過大空域"
		base_mult = 0.0
	elif count == 1:
		kind = "pinhole"
		label = "孤島小窗"
		base_mult = 0.60
	elif count <= 4 and _is_slit(cells, cell_set, bw, bh):
		kind = "slit"
		label = "細長裂隙"
		base_mult = 0.50
	elif count <= 6 and count < (bw * bh):
		kind = "irregular"
		label = "異形孔洞"
		base_mult = 0.45
	else:
		kind = "chamber"
		label = "畫中留白"
		base_mult = 0.35

	return {
		"cells": cells,
		"size": count,
		"kind": kind,
		"label": label,
		"base_mult": base_mult,
		"center": center,
		"scorable": kind != "oversized",
	}

static func _is_slit(cells: Array[Vector2i], cell_set: Dictionary, bw: int, bh: int) -> bool:
	if bw == 1 or bh == 1:
		return true
	# 若寬度為 1 的折線裂隙（不含 2x2 方塊且每格鄰居 <= 2）
	for c in cells:
		var deg := 0
		for d in DIRS:
			if cell_set.has(c + d):
				deg += 1
		if deg > 2:
			return false
		if cell_set.has(c + Vector2i(1, 0)) and cell_set.has(c + Vector2i(0, 1)) and cell_set.has(c + Vector2i(1, 1)):
			return false
	return true
