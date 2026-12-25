extends Node
## 全域資料與資源管理器（Autoload: GameData）
## 負責讀取 data/*.json、快取像素貼圖、並記錄最高分。

const SAVE_PATH := "user://voidpatch_save.json"

var exhibitions: Array = []
var textures_by_id: Dictionary = {}
var textures_list: Array = []
var shapes_by_id: Dictionary = {}
var shapes_list: Array = []
var badges_by_id: Dictionary = {}
var badges_list: Array = []

var texture_cache: Dictionary = {}
var best_score: int = 0
var best_day: int = 0
var total_runs: int = 0

func _ready() -> void:
	_load_all_json()
	_preload_textures()
	_load_save()

func _load_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_error("找不到資料檔: " + path)
		return {}
	var text := FileAccess.get_file_as_string(path)
	var parsed = JSON.parse_string(text)
	if typeof(parsed) == TYPE_DICTIONARY:
		return parsed
	push_error("JSON 格式錯誤: " + path)
	return {}

func _load_all_json() -> void:
	var ex_data := _load_json("res://data/exhibitions.json")
	exhibitions = ex_data.get("exhibitions", [])

	var tex_data := _load_json("res://data/textures.json")
	textures_list = tex_data.get("textures", [])
	textures_by_id.clear()
	for t in textures_list:
		textures_by_id[t["id"]] = t

	var shp_data := _load_json("res://data/shapes.json")
	shapes_list = shp_data.get("shapes", [])
	shapes_by_id.clear()
	for s in shapes_list:
		var vec_cells: Array[Vector2i] = []
		for c in s["cells"]:
			vec_cells.append(Vector2i(int(c[0]), int(c[1])))
		s["vec_cells"] = vec_cells
		shapes_by_id[s["id"]] = s

	var bdg_data := _load_json("res://data/badges.json")
	badges_list = bdg_data.get("badges", [])
	badges_by_id.clear()
	for b in badges_list:
		badges_by_id[b["id"]] = b

func _preload_textures() -> void:
	for t in textures_list:
		get_tex(t["texture_path"])
	for b in badges_list:
		get_tex(b["icon_path"])
	var extra_paths := [
		"res://assets/textures/effects/paper_canvas.png",
		"res://assets/textures/effects/crack_overlay.png",
		"res://assets/textures/effects/kintsugi_overlay.png",
		"res://assets/textures/effects/void_glow.png",
		"res://assets/textures/ui/frame_corner.png",
		"res://assets/textures/ui/stamp_seal.png",
		"res://assets/icons/tool_rotate.png",
		"res://assets/icons/tool_flip.png",
		"res://assets/icons/tool_scissors.png",
		"res://assets/icons/tool_seal.png",
		"res://assets/icons/icon_coin.png",
		"res://assets/icons/icon_crack.png",
	]
	for p in extra_paths:
		get_tex(p)

func get_tex(res_path: String) -> Texture2D:
	if texture_cache.has(res_path):
		return texture_cache[res_path]
	var tex: Texture2D = null
	if ResourceLoader.exists(res_path):
		tex = ResourceLoader.load(res_path) as Texture2D
	if tex == null:
		var abs_path := ProjectSettings.globalize_path(res_path)
		if FileAccess.file_exists(abs_path):
			var img := Image.load_from_file(abs_path)
			if img != null:
				tex = ImageTexture.create_from_image(img)
	if tex != null:
		texture_cache[res_path] = tex
	return tex

func get_pattern_texture(texture_id: String) -> Texture2D:
	if textures_by_id.has(texture_id):
		return get_tex(textures_by_id[texture_id]["texture_path"])
	return null

func get_texture_color(texture_id: String) -> Color:
	if textures_by_id.has(texture_id):
		return Color.html(textures_by_id[texture_id]["color_hex"])
	return Color.WHITE

func get_texture_name(texture_id: String) -> String:
	if textures_by_id.has(texture_id):
		return String(textures_by_id[texture_id]["name"])
	return texture_id

func get_texture_base_score(texture_id: String) -> int:
	if textures_by_id.has(texture_id):
		return int(textures_by_id[texture_id]["base_per_cell"])
	return 6

func get_texture_score_map() -> Dictionary:
	var m: Dictionary = {}
	for tid in textures_by_id.keys():
		m[tid] = int(textures_by_id[tid]["base_per_cell"])
	return m

func get_common_shapes() -> Array:
	var out: Array = []
	for s in shapes_list:
		if s.get("rarity", "common") == "common":
			out.append(s)
	return out

func get_rare_shapes() -> Array:
	var out: Array = []
	for s in shapes_list:
		if s.get("rarity", "common") == "rare":
			out.append(s)
	return out

func get_common_textures() -> Array:
	var out: Array = []
	for t in textures_list:
		if t.get("rarity", "common") == "common":
			out.append(t)
	return out

func generate_random_piece(bonus_pieces: Array = []) -> Dictionary:
	# 若玩家在商店購入稀有碎塊，有一定機率抽中商店收藏的強化碎塊
	if not bonus_pieces.is_empty():
		var bonus_chance := minf(0.45, 0.14 + float(bonus_pieces.size()) * 0.07)
		if randf() < bonus_chance:
			var pick: Dictionary = bonus_pieces[randi() % bonus_pieces.size()]
			return _randomize_orientation(pick)

	# 隨機決定方塊大小（1 格到 5 格全涵蓋，權重偏向有趣的 3~5 格同時保留 1~2 格精準補位！）
	var roll := randf()
	var target_size := 5
	if roll < 0.10:
		target_size = 1
	elif roll < 0.24:
		target_size = 2
	elif roll < 0.44:
		target_size = 3
	elif roll < 0.70:
		target_size = 4
	else:
		target_size = 5

	var pool: Array = []
	for s in shapes_list:
		if s.get("rarity", "common") == "common" and int(s.get("size_group", 0)) == target_size:
			pool.append(s)

	var common_tex := get_common_textures()
	var tex_id: String = common_tex[randi() % common_tex.size()]["id"]

	var piece: Dictionary
	if not pool.is_empty():
		var chosen: Dictionary = pool[randi() % pool.size()]
		piece = _make_piece_dict(chosen, tex_id)
	else:
		# 保底：即時隨機漫步生成 1~5 格連通不規則碎塊
		var cells := _generate_random_walk_cells(target_size)
		piece = {
			"shape_id": "proc_%d" % target_size,
			"name": "%d 格隨機碎塊" % target_size,
			"texture_id": tex_id,
			"cells": cells,
			"rarity": "common",
		}
	return _randomize_orientation(piece)

func _randomize_orientation(piece: Dictionary) -> Dictionary:
	var cells_copy: Array[Vector2i] = []
	for c in piece["cells"]:
		cells_copy.append(Vector2i(c.x, c.y))
	if randf() < 0.5:
		cells_copy = BoardModel.flip_cells_h(cells_copy)
	var rots := randi() % 4
	for _i in range(rots):
		cells_copy = BoardModel.rotate_cells_cw(cells_copy)
	return {
		"shape_id": piece["shape_id"],
		"name": piece["name"],
		"texture_id": piece["texture_id"],
		"cells": cells_copy,
		"rarity": piece.get("rarity", "common"),
	}

func _generate_random_walk_cells(count: int) -> Array[Vector2i]:
	var cells: Array[Vector2i] = [Vector2i(0, 0)]
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	while cells.size() < count:
		var base: Vector2i = cells[randi() % cells.size()]
		var nxt: Vector2i = base + dirs[randi() % dirs.size()]
		if not cells.has(nxt):
			cells.append(nxt)
	return BoardModel.normalize_cells(cells)

func create_starting_deck() -> Array:
	return []

func make_custom_piece(shape_dict: Dictionary, texture_id: String) -> Dictionary:
	return _make_piece_dict(shape_dict, texture_id)

func _make_piece_dict(shape_dict: Dictionary, texture_id: String) -> Dictionary:
	var cells_copy: Array[Vector2i] = []
	for c in shape_dict["vec_cells"]:
		cells_copy.append(Vector2i(c.x, c.y))
	return {
		"shape_id": shape_dict["id"],
		"name": shape_dict["name"],
		"texture_id": texture_id,
		"cells": cells_copy,
		"rarity": shape_dict.get("rarity", "common"),
	}

func record_run_result(score: int, reached_day: int) -> void:
	total_runs += 1
	if score > best_score:
		best_score = score
	if reached_day > best_day:
		best_day = reached_day
	_save_data()

func _load_save() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var text := FileAccess.get_file_as_string(SAVE_PATH)
	var parsed = JSON.parse_string(text)
	if typeof(parsed) == TYPE_DICTIONARY:
		best_score = int(parsed.get("best_score", 0))
		best_day = int(parsed.get("best_day", 0))
		total_runs = int(parsed.get("total_runs", 0))

func _save_data() -> void:
	var data := {
		"best_score": best_score,
		"best_day": best_day,
		"total_runs": total_runs,
	}
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(data, "\t"))
		f.close()
