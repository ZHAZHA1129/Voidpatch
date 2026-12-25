class_name PieceCardView
extends Control
## 不規則像素碎塊預覽卡（用於底部手牌與藝廊商店）
## 支援一般點選、以及「像素剪刀模式」下直接點擊卡面上突出像素格剪裁！

signal card_selected(index: int)
signal cell_snipped(index: int, cell: Vector2i)

var card_index: int = 0
var piece_data: Dictionary = {}
var is_selected: bool = false
var scissors_mode: bool = false
var hovered_cell: Vector2i = Vector2i(-1, -1)
var compact_mode: bool = false

var _grid_origin: Vector2 = Vector2.ZERO
var _cell_px: float = 20.0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_exited.connect(_on_mouse_exited)
	custom_minimum_size = Vector2(215, 110) if not compact_mode else Vector2(180, 112)

func setup(index: int, data: Dictionary, selected: bool, p_scissors_mode: bool = false, p_compact: bool = false) -> void:
	card_index = index
	piece_data = data
	is_selected = selected
	scissors_mode = p_scissors_mode and is_selected
	compact_mode = p_compact
	custom_minimum_size = Vector2(215, 110) if not compact_mode else Vector2(180, 112)
	queue_redraw()

func _on_mouse_exited() -> void:
	hovered_cell = Vector2i(-1, -1)
	queue_redraw()

func _gui_input(event: InputEvent) -> void:
	if piece_data.is_empty():
		return
	if event is InputEventMouseMotion:
		if scissors_mode:
			hovered_cell = _local_to_cell(event.position)
			queue_redraw()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if scissors_mode:
			var target := _local_to_cell(event.position)
			var cells: Array[Vector2i] = piece_data["cells"]
			if BoardModel.can_snip_cell(cells, target):
				cell_snipped.emit(card_index, target)
				return
		card_selected.emit(card_index)

func _local_to_cell(pos: Vector2) -> Vector2i:
	if piece_data.is_empty() or _cell_px <= 0.0:
		return Vector2i(-1, -1)
	var lx := int(floor((pos.x - _grid_origin.x) / _cell_px))
	var ly := int(floor((pos.y - _grid_origin.y) / _cell_px))
	return Vector2i(lx, ly)

func _draw() -> void:
	var rect := Rect2(Vector2.ZERO, size)
	var bg := Color(0.18, 0.16, 0.14, 0.95)
	var border := Color(0.46, 0.40, 0.33, 1.0)
	var bw := 2.0

	if piece_data.is_empty():
		draw_rect(rect, Color(0.13, 0.11, 0.10, 0.55), true)
		draw_rect(rect, Color(0.32, 0.28, 0.24, 0.6), false, 1.5)
		return

	var is_rare: bool = String(piece_data.get("texture_id", "")) == "gold_foil" or String(piece_data.get("rarity", "common")) == "rare"
	if scissors_mode:
		bg = Color(0.14, 0.24, 0.25, 0.98)
		border = Color(0.35, 0.95, 0.88, 1.0)
		bw = 3.0
	elif is_selected:
		bg = Color(0.28, 0.22, 0.17, 0.98)
		border = Color(0.98, 0.84, 0.48, 1.0)
		bw = 3.0
	elif is_rare:
		border = Color(0.90, 0.72, 0.34, 0.95)

	draw_rect(rect, bg, true)
	draw_rect(rect, border, false, bw)

	var cells: Array[Vector2i] = piece_data["cells"]
	var bsize := BoardModel.get_bounds_size(cells)
	var preview_area := Rect2(10, 10, 96, size.y - 20)
	if compact_mode:
		preview_area = Rect2(8, 8, 78, size.y - 16)
	draw_rect(preview_area, Color(0.93, 0.88, 0.79, 0.92), true)
	draw_rect(preview_area, Color(0.30, 0.24, 0.19, 1.0), false, 1.5)

	var max_dim := maxi(1, maxi(bsize.x, bsize.y))
	_cell_px = floor(minf((preview_area.size.x - 10.0) / float(max_dim), (preview_area.size.y - 10.0) / float(max_dim)))
	_cell_px = clampf(_cell_px, 12.0, 24.0)
	var draw_w := float(bsize.x) * _cell_px
	var draw_h := float(bsize.y) * _cell_px
	_grid_origin = preview_area.position + (preview_area.size - Vector2(draw_w, draw_h)) * 0.5

	var tex := GameData.get_pattern_texture(String(piece_data["texture_id"]))
	var lookup: Dictionary = {}
	for c in cells:
		lookup[c] = true

	for c in cells:
		var cr := Rect2(_grid_origin + Vector2(c.x, c.y) * _cell_px, Vector2(_cell_px, _cell_px))
		if tex != null:
			draw_texture_rect(tex, cr, false)
		else:
			draw_rect(cr, GameData.get_texture_color(String(piece_data["texture_id"])), true)
		draw_rect(cr, Color(0.1, 0.08, 0.07, 0.85), false, 1.5)

		if scissors_mode:
			var snippable := BoardModel.can_snip_cell(cells, c)
			if snippable:
				var is_hov := (c == hovered_cell)
				var sc_col := Color(1.0, 0.28, 0.28, 0.65) if is_hov else Color(0.32, 0.96, 0.88, 0.25)
				draw_rect(cr, sc_col, true)
				if is_hov:
					draw_line(cr.position + Vector2(3, 3), cr.end - Vector2(3, 3), Color.WHITE, 2.0)
					draw_line(Vector2(cr.end.x - 3, cr.position.y + 3), Vector2(cr.position.x + 3, cr.end.y - 3), Color.WHITE, 2.0)

	# 右側文字資訊
	var font := get_theme_default_font()
	if font != null:
		var tx := preview_area.end.x + 10.0
		var title_col := Color(1.0, 0.92, 0.62) if is_rare else Color(0.96, 0.92, 0.84)
		draw_string(font, Vector2(tx, 30), String(piece_data.get("name", "碎塊")), HORIZONTAL_ALIGNMENT_LEFT, size.x - tx - 6, 15, title_col)
		var tname := GameData.get_texture_name(String(piece_data["texture_id"]))
		var tcol := GameData.get_texture_color(String(piece_data["texture_id"])).lightened(0.35)
		draw_string(font, Vector2(tx, 54), tname, HORIZONTAL_ALIGNMENT_LEFT, size.x - tx - 6, 13, tcol)
		draw_string(font, Vector2(tx, 76), "面積：%d 格" % cells.size(), HORIZONTAL_ALIGNMENT_LEFT, size.x - tx - 6, 13, Color(0.78, 0.74, 0.66))
		if scissors_mode:
			draw_string(font, Vector2(tx, 99), "點擊亮格剪除！", HORIZONTAL_ALIGNMENT_LEFT, size.x - tx - 6, 12, Color(0.42, 0.98, 0.90))
		elif is_selected:
			draw_string(font, Vector2(tx, 99), "已選取［R轉/F翻］", HORIZONTAL_ALIGNMENT_LEFT, size.x - tx - 6, 12, Color(0.98, 0.84, 0.48))
