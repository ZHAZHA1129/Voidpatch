class_name BoardView
extends Control
## 20x20 像素拼貼畫框視覺與互動元件（支援滑鼠＋手機／平板觸控操作）
## 滑鼠模式：懸停預覽、左鍵放置、右鍵旋轉。
## 觸控模式：按住拖曳瞄準（自動微上移避免手指遮擋）、點擊同一預覽區或按「確認放置」落子。

signal cell_clicked(origin: Vector2i)
signal right_clicked()
signal hover_preview_changed(has_preview: bool, placement_info: Dictionary, preview_eval: Dictionary)
signal touch_mode_detected()

const FRAME_PAD := 14

var grid_size: int = BoardModel.DEFAULT_GRID_SIZE
var cell_size: int = 28
var board_px: int = BoardModel.DEFAULT_GRID_SIZE * 28
var total_px: int = BoardModel.DEFAULT_GRID_SIZE * 28 + FRAME_PAD * 2

var board: BoardModel = null
var active_badges: Array[String] = []
var selected_piece: Dictionary = {}
var input_enabled: bool = true

var current_eval: Dictionary = {}
var hover_origin: Vector2i = Vector2i(-99, -99)
var hover_valid: bool = false
var hover_placement: Dictionary = {}
var hover_eval: Dictionary = {}

# 觸控狀態
var is_touch_device: bool = false
var _touch_active: bool = false
var _touch_index: int = -1
var _touch_start_pos: Vector2 = Vector2.ZERO
var _touch_dragged: bool = false
var _had_preview_before_touch: bool = false
var _prev_hover_origin: Vector2i = Vector2i(-99, -99)

var pulse_time: float = 0.0
var shake_timer: float = 0.0
var shake_strength: float = 0.0
var stamp_alpha: float = 0.0
var stamp_scale: float = 1.0
var floating_texts: Array = []

func _ready() -> void:
	set_cell_size(cell_size)
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_exited.connect(_on_mouse_exited)

func set_grid_and_cell_size(p_grid_size: int, px: int) -> void:
	grid_size = clampi(p_grid_size, 10, 30)
	cell_size = clampi(px, 12, 58)
	board_px = grid_size * cell_size
	total_px = board_px + FRAME_PAD * 2
	custom_minimum_size = Vector2(total_px, total_px)
	queue_redraw()

func set_cell_size(px: int) -> void:
	set_grid_and_cell_size(grid_size, px)

func _process(delta: float) -> void:
	pulse_time += delta
	if shake_timer > 0.0:
		shake_timer = maxf(0.0, shake_timer - delta)
	if stamp_scale > 1.0:
		stamp_scale = maxf(1.0, stamp_scale - delta * 4.5)
	var i := floating_texts.size() - 1
	while i >= 0:
		var ft: Dictionary = floating_texts[i]
		ft["life"] = float(ft["life"]) - delta
		ft["pos"] = Vector2(ft["pos"]) + Vector2(0, -28.0 * delta)
		if float(ft["life"]) <= 0.0:
			floating_texts.remove_at(i)
		i -= 1
	queue_redraw()

func set_state(p_board: BoardModel, p_badges: Array[String], p_eval: Dictionary) -> void:
	board = p_board
	if board != null and board.grid_size != grid_size:
		set_grid_and_cell_size(board.grid_size, cell_size)
	active_badges = p_badges
	current_eval = p_eval
	_recompute_hover()
	queue_redraw()

func set_selected_piece(piece: Dictionary) -> void:
	selected_piece = piece
	if hover_origin.x >= 0 and not selected_piece.is_empty():
		var bsize := BoardModel.get_bounds_size(selected_piece["cells"])
		hover_origin.x = clampi(hover_origin.x, 0, grid_size - bsize.x)
		hover_origin.y = clampi(hover_origin.y, 0, grid_size - bsize.y)
	_recompute_hover()
	queue_redraw()

func confirm_current_placement() -> bool:
	if not input_enabled or board == null or not hover_valid or selected_piece.is_empty():
		return false
	cell_clicked.emit(hover_origin)
	return true

func has_locked_preview() -> bool:
	return hover_valid and not selected_piece.is_empty()

func clear_preview() -> void:
	hover_origin = Vector2i(-99, -99)
	hover_valid = false
	hover_placement = {}
	hover_eval = {}
	hover_preview_changed.emit(false, {}, {})
	queue_redraw()

func clear_stamp() -> void:
	stamp_alpha = 0.0
	stamp_scale = 1.0

func trigger_seal_stamp() -> void:
	stamp_alpha = 1.0
	stamp_scale = 2.2

func trigger_shake(strength: float = 7.0, duration: float = 0.22) -> void:
	shake_strength = strength
	shake_timer = duration

func spawn_popup(text: String, grid_pos: Vector2, color: Color = Color(1.0, 0.92, 0.55)) -> void:
	var px := Vector2(FRAME_PAD, FRAME_PAD) + (grid_pos + Vector2(0.5, 0.5)) * float(cell_size)
	floating_texts.append({
		"text": text,
		"pos": px,
		"color": color,
		"life": 1.15,
		"max_life": 1.15,
	})

func _on_mouse_exited() -> void:
	# 觸控模式保留瞄準框，方便玩家按「旋轉／翻轉／確認放置」
	if is_touch_device:
		return
	clear_preview()

func _gui_input(event: InputEvent) -> void:
	if not input_enabled or board == null or selected_piece.is_empty():
		return

	# --- 1. 手機／平板觸控操作（拖曳瞄準 + 再點預覽區確認） ---
	if event is InputEventScreenTouch:
		if not is_touch_device:
			is_touch_device = true
			touch_mode_detected.emit()
		if event.pressed:
			if not _touch_active:
				_touch_active = true
				_touch_index = event.index
				_touch_start_pos = event.position
				_touch_dragged = false
				_had_preview_before_touch = hover_valid
				_prev_hover_origin = hover_origin
				if not _is_point_on_current_ghost(event.position):
					_update_hover_from_local(event.position, false)
		else:
			if _touch_active and event.index == _touch_index:
				_touch_active = false
				_touch_index = -1
				# 若沒有拖曳且點擊的是已經鎖定好的同一個預覽碎塊，則直接確認放置！
				if not _touch_dragged and _had_preview_before_touch and _is_point_on_current_ghost(event.position) and hover_origin == _prev_hover_origin:
					confirm_current_placement()
		accept_event()
		return

	if event is InputEventScreenDrag:
		if not is_touch_device:
			is_touch_device = true
			touch_mode_detected.emit()
		if _touch_active and event.index == _touch_index:
			if event.position.distance_to(_touch_start_pos) > 10.0:
				_touch_dragged = true
			# 拖曳時將預覽微往上偏移，避免手指遮住落點
			_update_hover_from_local(event.position, true)
		accept_event()
		return

	# 忽略由觸控模擬產生的滑鼠事件，避免手機點擊觸發雙重放置
	if event.device == InputEvent.DEVICE_ID_EMULATION:
		return

	# --- 2. 電腦滑鼠操作（即時懸停預覽 + 左鍵放置 + 右鍵旋轉） ---
	if event is InputEventMouseMotion:
		_update_hover_from_local(event.position, false)
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			right_clicked.emit()
		elif event.button_index == MOUSE_BUTTON_LEFT:
			_update_hover_from_local(event.position, false)
			if hover_valid:
				cell_clicked.emit(hover_origin)

func _is_point_on_current_ghost(local_pos: Vector2) -> bool:
	if not hover_valid:
		return false
	var gx := int(floor((local_pos.x - float(FRAME_PAD)) / float(cell_size)))
	var gy := int(floor((local_pos.y - float(FRAME_PAD)) / float(cell_size)))
	var pt := Vector2i(gx, gy)
	for wp in hover_placement.get("world_cells", []):
		if wp == pt:
			return true
	# 放寬到預覽包圍盒內，讓 1 格或細長碎塊在手機上也容易點擊確認
	var cells: Array[Vector2i] = selected_piece["cells"]
	var bsize := BoardModel.get_bounds_size(cells)
	return gx >= hover_origin.x - 1 and gx <= hover_origin.x + bsize.x and gy >= hover_origin.y - 1 and gy <= hover_origin.y + bsize.y

func _update_hover_from_local(local_pos: Vector2, use_touch_offset: bool) -> void:
	if selected_piece.is_empty():
		hover_valid = false
		hover_preview_changed.emit(false, {}, {})
		return
	var adj_pos := local_pos
	if use_touch_offset:
		adj_pos.y -= float(cell_size) * 1.35

	var gx := int(floor((adj_pos.x - float(FRAME_PAD)) / float(cell_size)))
	var gy := int(floor((adj_pos.y - float(FRAME_PAD)) / float(cell_size)))
	var cells: Array[Vector2i] = selected_piece["cells"]
	var bsize := BoardModel.get_bounds_size(cells)
	var origin := Vector2i(gx - int(floor(float(bsize.x) * 0.5)), gy - int(floor(float(bsize.y) * 0.5)))
	origin.x = clampi(origin.x, 0, grid_size - bsize.x)
	origin.y = clampi(origin.y, 0, grid_size - bsize.y)

	if not use_touch_offset:
		var inside_board := local_pos.x >= FRAME_PAD and local_pos.x <= FRAME_PAD + board_px and local_pos.y >= FRAME_PAD and local_pos.y <= FRAME_PAD + board_px
		if not inside_board:
			if hover_valid and not is_touch_device:
				clear_preview()
			return

	if origin != hover_origin or not hover_valid:
		hover_origin = origin
		_recompute_hover()

func _recompute_hover() -> void:
	if board == null or selected_piece.is_empty() or hover_origin.x < 0:
		hover_valid = false
		hover_placement = {}
		hover_eval = {}
		hover_preview_changed.emit(false, {}, {})
		return
	var cells: Array[Vector2i] = selected_piece["cells"]
	var chk := board.check_placement(cells, hover_origin)
	hover_valid = bool(chk["in_bounds"])
	hover_placement = chk
	if hover_valid:
		var sim := board.clone()
		var res := sim.place_piece(cells, hover_origin, String(selected_piece["texture_id"]))
		hover_eval = ScoreEngine.evaluate(sim, active_badges, bool(res["shattered"]), GameData.get_texture_score_map())
		hover_preview_changed.emit(true, chk, hover_eval)
	else:
		hover_eval = {}
		hover_preview_changed.emit(false, {}, {})

func _draw() -> void:
	var offset := Vector2.ZERO
	if shake_timer > 0.0:
		offset = Vector2(randf_range(-shake_strength, shake_strength), randf_range(-shake_strength, shake_strength))

	var board_rect := Rect2(offset + Vector2(FRAME_PAD, FRAME_PAD), Vector2(board_px, board_px))

	# 1. 外框木質與黃銅畫框
	var outer_rect := Rect2(offset, Vector2(total_px, total_px))
	draw_rect(outer_rect, Color(0.22, 0.16, 0.12, 1.0), true)
	draw_rect(outer_rect, Color(0.76, 0.61, 0.36, 1.0), false, 3.0)
	draw_rect(Rect2(offset + Vector2(5, 5), Vector2(total_px - 10, total_px - 10)), Color(0.12, 0.09, 0.07, 1.0), false, 2.0)

	var corner_tex := GameData.get_tex("res://assets/textures/ui/frame_corner.png")
	if corner_tex != null:
		draw_texture_rect(corner_tex, Rect2(offset + Vector2(2, 2), Vector2(22, 22)), false)
		draw_texture_rect(corner_tex, Rect2(offset + Vector2(total_px - 2, 2), Vector2(-22, 22)), false)
		draw_texture_rect(corner_tex, Rect2(offset + Vector2(2, total_px - 2), Vector2(22, -22)), false)
		draw_texture_rect(corner_tex, Rect2(offset + Vector2(total_px - 2, total_px - 2), Vector2(-22, -22)), false)

	# 2. 再生米紙畫布底紋
	var paper_tex := GameData.get_tex("res://assets/textures/effects/paper_canvas.png")
	if paper_tex != null:
		for y in range(grid_size):
			for x in range(grid_size):
				draw_texture_rect(paper_tex, _cell_rect(Vector2i(x, y), offset), false)
	else:
		draw_rect(board_rect, Color(0.95, 0.91, 0.83, 1.0), true)

	for i in range(1, grid_size):
		var px := offset.x + FRAME_PAD + i * cell_size
		var py := offset.y + FRAME_PAD + i * cell_size
		draw_line(Vector2(px, board_rect.position.y), Vector2(px, board_rect.end.y), Color(0.72, 0.66, 0.56, 0.35), 1.0)
		draw_line(Vector2(board_rect.position.x, py), Vector2(board_rect.end.x, py), Color(0.72, 0.66, 0.56, 0.35), 1.0)

	if board == null:
		return

	var has_kintsugi := active_badges.has("kintsugi_master")
	var crack_tex := GameData.get_tex("res://assets/textures/effects/kintsugi_overlay.png" if has_kintsugi else "res://assets/textures/effects/crack_overlay.png")
	var void_tex := GameData.get_tex("res://assets/textures/effects/void_glow.png")

	# 3. 已放置的留白空洞光暈
	var analysis: Dictionary = current_eval.get("analysis", {})
	var voids: Array = analysis.get("voids", [])
	var pulse := 0.68 + 0.32 * sin(pulse_time * 3.8)
	for v in voids:
		var v_cells: Array = v["cells"]
		if v["scorable"]:
			for vc in v_cells:
				var r := _cell_rect(vc, offset)
				draw_rect(r, Color(0.24, 0.82, 0.78, 0.22 * pulse), true)
				if void_tex != null:
					draw_texture_rect(void_tex, r, false, Color(1, 1, 1, 0.85 * pulse))
		else:
			for vc in v_cells:
				draw_rect(_cell_rect(vc, offset), Color(0.45, 0.42, 0.38, 0.14), true)

	# 4. 已放置的不規則像素碎塊＋撕裂感粗墨線輪廓
	var ink_w := 1.5 if cell_size <= 20 else (2.0 if cell_size <= 36 else 2.5)
	for y in range(grid_size):
		for x in range(grid_size):
			var c = board.grid[y][x]
			if c == null:
				continue
			var pos := Vector2i(x, y)
			var r := _cell_rect(pos, offset)
			var tex := GameData.get_pattern_texture(String(c["texture_id"]))
			if tex != null:
				draw_texture_rect(tex, r, false)
			else:
				draw_rect(r, GameData.get_texture_color(String(c["texture_id"])), true)

			var uid: int = int(c["piece_uid"])
			var ink := Color(0.10, 0.08, 0.07, 0.95)
			var hi := Color(1.0, 0.96, 0.88, 0.28)
			if not _same_piece(pos + Vector2i(0, -1), uid):
				draw_line(r.position, Vector2(r.end.x, r.position.y), ink, ink_w)
				draw_line(r.position + Vector2(1, 2), Vector2(r.end.x - 1, r.position.y + 2), hi, 1.0)
			if not _same_piece(pos + Vector2i(0, 1), uid):
				draw_line(Vector2(r.position.x, r.end.y), r.end, ink, ink_w)
			if not _same_piece(pos + Vector2i(-1, 0), uid):
				draw_line(r.position, Vector2(r.position.x, r.end.y), ink, ink_w)
				draw_line(r.position + Vector2(2, 1), Vector2(r.position.x + 2, r.end.y - 1), hi, 1.0)
			if not _same_piece(pos + Vector2i(1, 0), uid):
				draw_line(Vector2(r.end.x, r.position.y), r.end, ink, ink_w)

			if int(c["crack_count"]) > 0 and crack_tex != null:
				draw_texture_rect(crack_tex, r, false)

	# 5. 異質接縫閃光
	var seams: Array = analysis.get("seam_edges", [])
	var seam_col := Color(1.0, 0.86, 0.36, 0.72 + 0.25 * sin(pulse_time * 5.0))
	var dash_cnt := 2 if cell_size <= 20 else (3 if cell_size <= 36 else 4)
	var step_px := float(cell_size) / float(dash_cnt + 0.5)
	for edge in seams:
		var a: Vector2i = edge["a"]
		var b: Vector2i = edge["b"]
		var ra := _cell_rect(a, offset)
		if b.x > a.x:
			var xline := ra.end.x
			for s_i in range(dash_cnt):
				var sy := ra.position.y + 3.0 + float(s_i) * step_px
				draw_rect(Rect2(xline - 1.5, sy, 3.0, 4.0), seam_col, true)
		elif b.y > a.y:
			var yline := ra.end.y
			for s_i in range(dash_cnt):
				var sx := ra.position.x + 3.0 + float(s_i) * step_px
				draw_rect(Rect2(sx, yline - 1.5, 4.0, 3.0), seam_col, true)

	# 6. 即時預覽（含即將圍出的新留白空洞高亮）
	if input_enabled and hover_valid and not selected_piece.is_empty():
		var preview_analysis: Dictionary = hover_eval.get("analysis", {})
		var cur_void_map: Dictionary = analysis.get("void_cell_map", {})
		var preview_voids: Array = preview_analysis.get("voids", [])
		for pv in preview_voids:
			if not pv["scorable"]:
				continue
			for pvc in pv["cells"]:
				if not cur_void_map.has(pvc):
					var pr := _cell_rect(pvc, offset)
					draw_rect(pr, Color(0.32, 0.96, 0.88, 0.42 * pulse), true)
					draw_rect(pr.grow(-2.0), Color(0.95, 1.0, 0.82, 0.92), false, 2.5)

		var ghost_tex := GameData.get_pattern_texture(String(selected_piece["texture_id"]))
		var would_shatter: bool = bool(hover_placement.get("would_shatter", false))
		for wp in hover_placement.get("world_cells", []):
			var gr := _cell_rect(wp, offset)
			var is_overlap := board.get_cell(wp) != null
			var tint := Color(1.0, 1.0, 1.0, 0.78)
			if would_shatter:
				tint = Color(1.0, 0.25, 0.25, 0.85)
			elif is_overlap:
				tint = Color(1.0, 0.86, 0.35, 0.86) if has_kintsugi else Color(1.0, 0.45, 0.35, 0.86)
			if ghost_tex != null:
				draw_texture_rect(ghost_tex, gr, false, tint)
			else:
				draw_rect(gr, tint, true)
			var border_c := Color(1.0, 0.22, 0.22, 1.0) if would_shatter else (Color(1.0, 0.92, 0.55, 0.98) if not is_overlap else Color(1.0, 0.55, 0.25, 1.0))
			draw_rect(gr.grow(-1.0), border_c, false, 2.5)

	# 7. 已封閉留白空洞標籤
	var font := get_theme_default_font()
	if font != null:
		var lbl_sz := 9 if cell_size <= 20 else (11 if cell_size <= 34 else 13)
		for v in voids:
			var center_grid: Vector2 = v["center"]
			var center_px := offset + Vector2(FRAME_PAD, FRAME_PAD) + (center_grid + Vector2(0.5, 0.5)) * float(cell_size)
			var tag := String(v["label"]) if v["scorable"] else "過大"
			var bg := Color(0.08, 0.22, 0.24, 0.88) if v["scorable"] else Color(0.20, 0.18, 0.16, 0.75)
			var fg := Color(0.75, 1.0, 0.95, 1.0) if v["scorable"] else Color(0.78, 0.74, 0.68, 0.9)
			var tsize := font.get_string_size(tag, HORIZONTAL_ALIGNMENT_CENTER, -1, lbl_sz)
			var pill := Rect2(center_px - tsize * 0.5 - Vector2(4, 2), tsize + Vector2(8, 4))
			draw_rect(pill, bg, true)
			draw_rect(pill, fg * Color(1, 1, 1, 0.65), false, 1.0)
			draw_string(font, Vector2(pill.position.x + 4, pill.end.y - 3), tag, HORIZONTAL_ALIGNMENT_LEFT, -1, lbl_sz, fg)

	# 8. 落款印章特效
	if stamp_alpha > 0.01:
		var seal_tex := GameData.get_tex("res://assets/textures/ui/stamp_seal.png")
		if seal_tex != null:
			var sz := 68.0 * stamp_scale
			var sp := offset + Vector2(total_px - FRAME_PAD - 52, total_px - FRAME_PAD - 52)
			draw_texture_rect(seal_tex, Rect2(sp - Vector2(sz * 0.5, sz * 0.5), Vector2(sz, sz)), false, Color(1, 1, 1, stamp_alpha))

	# 9. 漂浮跳分提示文字
	if font != null:
		for ft in floating_texts:
			var ratio := clampf(float(ft["life"]) / float(ft["max_life"]), 0.0, 1.0)
			var col: Color = ft["color"]
			col.a = ratio
			var pos: Vector2 = ft["pos"]
			draw_string(font, pos + Vector2(1, 1), String(ft["text"]), HORIZONTAL_ALIGNMENT_CENTER, -1, 16, Color(0, 0, 0, ratio * 0.85))
			draw_string(font, pos, String(ft["text"]), HORIZONTAL_ALIGNMENT_CENTER, -1, 16, col)

func _cell_rect(pos: Vector2i, offset: Vector2) -> Rect2:
	return Rect2(
		offset + Vector2(FRAME_PAD + pos.x * cell_size, FRAME_PAD + pos.y * cell_size),
		Vector2(cell_size, cell_size)
	)

func _same_piece(pos: Vector2i, uid: int) -> bool:
	var c = board.get_cell(pos)
	return c != null and int(c["piece_uid"]) == uid
