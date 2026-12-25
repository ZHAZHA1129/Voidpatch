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

func create_starting_deck() -> Array:
	var deck: Array = []
	var commons := get_common_shapes()
	var common_tex := get_common_textures()
	var idx := 0
	for s in commons:
		var tex_id: String = common_tex[idx % common_tex.size()]["id"]
		deck.append(_make_piece_dict(s, tex_id))
		idx += 1
	# 再補 5 張多樣組合，讓起始牌庫為 15 張
	for i in range(5):
		var s: Dictionary = commons[(i * 2 + 1) % commons.size()]
		var tex_id: String = common_tex[(i + 2) % common_tex.size()]["id"]
		deck.append(_make_piece_dict(s, tex_id))
	return deck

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
