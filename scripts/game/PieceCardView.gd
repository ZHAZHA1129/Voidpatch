class_name PieceCardView
extends Control
## 不規則像素碎塊預覽卡（用於「當前碎塊」、「下一個方塊預告」與「藝廊商店」）
## 已取消點選切換功能；「當前碎塊」支援像素剪刀模式直接點擊亮格剪裁！

signal cell_snipped(cell: Vector2i)

var piece_data: Dictionary = {}
var role_mode: String = "current" # "current" | "next" | "shop"
var scissors_mode: bool = false
var hovered_cell: Vector2i = Vector2i(-1, -1)

var _grid_origin: Vector2 = Vector2.ZERO
var _cell_px: float = 20.0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_exited.connect(_on_mouse_exited)
	_apply_min_size()

func setup_role(data: Dictionary, p_role: String = "current", p_scissors_mode: bool = false) -> void:
	piece_data = data
	role_mode = p_role
	scissors_mode = p_scissors_mode and (role_mode == "current")
	_apply_min_size()
	queue_redraw()

func _apply_min_size() -> void:
	if role_mode == "current":
		custom_minimum_size = Vector2(210, 126)
	elif role_mode == "next":
		custom_minimum_size = Vector2(210, 118)
	else:
		custom_minimum_size = Vector2(184, 110)

func _on_mouse_exited() -> void:
	hovered_cell = Vector2i(-1, -1)
	queue_redraw()

func _gui_input(event: InputEvent) -> void:
	if piece_data.is_empty() or not scissors_mode:
		return
	if event is InputEventScreenTouch and event.pressed:
		var t_target := _local_to_cell(event.position)
		var t_cells: Array[Vector2i] = piece_data["cells"]
		if BoardModel.can_snip_cell(t_cells, t_target):
			cell_snipped.emit(t_target)
		accept_event()
		return
	if event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventMouseMotion:
		hovered_cell = _local_to_cell(event.position)
		queue_redraw()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var target := _local_to_cell(event.position)
		var cells: Array[Vector2i] = piece_data["cells"]
		if BoardModel.can_snip_cell(cells, target):
			cell_snipped.emit(target)

func _local_to_cell(pos: Vector2) -> Vector2i:
	if piece_data.is_empty() or _cell_px <= 0.0:
		return Vector2i(-1, -1)
	var lx := int(floor((pos.x - _grid_origin.x) / _cell_px))
	var ly := int(floor((pos.y - _grid_origin.y) / _cell_px))
	return Vector2i(lx, ly)

func _draw() -> void:
	var rect := Rect2(Vector2.ZERO, size)
	if piece_data.is_empty():
		draw_rect(rect, Color(0.13, 0.11, 0.10, 0.55), true)
		draw_rect(rect, Color(0.32, 0.28, 0.24, 0.6), false, 1.5)
		return

	var is_rare: bool = String(piece_data.get("texture_id", "")) == "gold_foil" or String(piece_data.get("rarity", "common")) == "rare"
	var bg := Color(0.17, 0.15, 0.13, 0.95)
	var border := Color(0.46, 0.40, 0.33, 1.0)
	var bw := 2.0

	if scissors_mode:
		bg = Color(0.14, 0.24, 0.25, 0.98)
		border = Color(0.35, 0.95, 0.88, 1.0)
		bw = 3.0
	elif role_mode == "current":
		bg = Color(0.27, 0.22, 0.17, 0.98)
		border = Color(0.98, 0.84, 0.48, 1.0)
		bw = 3.0
	elif role_mode == "next":
		bg = Color(0.14, 0.13, 0.12, 0.92)
		border = Color(0.55, 0.68, 0.68, 0.85) if not is_rare else Color(0.90, 0.72, 0.34, 0.95)
		bw = 2.0
	elif is_rare:
		border = Color(0.90, 0.72, 0.34, 0.95)

	draw_rect(rect, bg, true)
	draw_rect(rect, border, false, bw)

	var cells: Array[Vector2i] = piece_data["cells"]
	var bsize := BoardModel.get_bounds_size(cells)
	var pw := 102.0 if role_mode != "shop" else 80.0
	var preview_area := Rect2(10, 10, pw, size.y - 20)
	var paper_bg := Color(0.93, 0.88, 0.79, 0.94) if role_mode != "next" else Color(0.86, 0.82, 0.75, 0.82)
	draw_rect(preview_area, paper_bg, true)
	draw_rect(preview_area, Color(0.30, 0.24, 0.19, 1.0), false, 1.5)

	var max_dim := maxi(1, maxi(bsize.x, bsize.y))
	_cell_px = floor(minf((preview_area.size.x - 10.0) / float(max_dim), (preview_area.size.y - 10.0) / float(max_dim)))
	_cell_px = clampf(_cell_px, 12.0, 26.0)
	var draw_w := float(bsize.x) * _cell_px
	var draw_h := float(bsize.y) * _cell_px
	_grid_origin = preview_area.position + (preview_area.size - Vector2(draw_w, draw_h)) * 0.5

	var tex := GameData.get_pattern_texture(String(piece_data["texture_id"]))
	var cell_tint := Color.WHITE if role_mode != "next" else Color(0.92, 0.92, 0.92, 0.92)

	for c in cells:
		var cr := Rect2(_grid_origin + Vector2(c.x, c.y) * _cell_px, Vector2(_cell_px, _cell_px))
		if tex != null:
			draw_texture_rect(tex, cr, false, cell_tint)
		else:
			draw_rect(cr, GameData.get_texture_color(String(piece_data["texture_id"])) * cell_tint, true)
		draw_rect(cr, Color(0.1, 0.08, 0.07, 0.85), false, 1.5)

		if scissors_mode:
			var snippable := BoardModel.can_snip_cell(cells, c)
			if snippable:
				var is_hov := (c == hovered_cell)
				var sc_col := Color(1.0, 0.28, 0.28, 0.65) if is_hov else Color(0.32, 0.96, 0.88, 0.28)
				draw_rect(cr, sc_col, true)
				if is_hov:
					draw_line(cr.position + Vector2(3, 3), cr.end - Vector2(3, 3), Color.WHITE, 2.0)
					draw_line(Vector2(cr.end.x - 3, cr.position.y + 3), Vector2(cr.position.x + 3, cr.end.y - 3), Color.WHITE, 2.0)

	# 右側文字資訊
	var font := get_theme_default_font()
	if font != null:
		var tx := preview_area.end.x + 10.0
		var title_col := Color(1.0, 0.92, 0.62) if is_rare else Color(0.96, 0.92, 0.84)
		draw_string(font, Vector2(tx, 30), String(piece_data.get("name", "隨機碎塊")), HORIZONTAL_ALIGNMENT_LEFT, size.x - tx - 6, 15, title_col)
		var tname := GameData.get_texture_name(String(piece_data["texture_id"]))
		var tcol := GameData.get_texture_color(String(piece_data["texture_id"])).lightened(0.35)
		draw_string(font, Vector2(tx, 54), tname, HORIZONTAL_ALIGNMENT_LEFT, size.x - tx - 6, 13, tcol)
		draw_string(font, Vector2(tx, 76), "面積：%d 格" % cells.size(), HORIZONTAL_ALIGNMENT_LEFT, size.x - tx - 6, 13, Color(0.78, 0.74, 0.66))
		if scissors_mode:
			draw_string(font, Vector2(tx, 104), "點擊亮格剪除！", HORIZONTAL_ALIGNMENT_LEFT, size.x - tx - 6, 12, Color(0.42, 0.98, 0.90))
		elif role_mode == "current":
			draw_string(font, Vector2(tx, 104), "當前放置［R轉/F翻］", HORIZONTAL_ALIGNMENT_LEFT, size.x - tx - 6, 12, Color(0.98, 0.84, 0.48))
		elif role_mode == "next":
			draw_string(font, Vector2(tx, 102), "下一個方塊（預告）", HORIZONTAL_ALIGNMENT_LEFT, size.x - tx - 6, 12, Color(0.62, 0.86, 0.86))
