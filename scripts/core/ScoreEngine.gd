class_name ScoreEngine
extends RefCounted
## 完整算分管線：整合基礎像素分、異質接縫、裂痕／金繼、留白空洞倍率與 12 種徽章規則。

static func evaluate(board: BoardModel, badges: Array[String], shattered: bool = false, texture_scores: Dictionary = {}) -> Dictionary:
	var analysis := VoidAnalyzer.analyze(board)
	var voids: Array = analysis["voids"]
	var seam_count: int = analysis["seam_count"]
	var steps: Array = []

	var has_kintsugi := badges.has("kintsugi_master")
	var has_tailor := badges.has("contrast_tailor")
	var has_gambler := badges.has("edge_gambler")
	var has_pinhole := badges.has("pinhole_aesthetic")
	var has_slit := badges.has("slit_connoisseur")
	var has_irregular := badges.has("irregular_purist")
	var has_resonance := badges.has("void_resonance")
	var has_gold := badges.has("gold_collector")
	var has_salvage := badges.has("salvage_dealer")
	var has_dense := badges.has("dense_tension")

	# 1. 像素覆蓋基礎分
	var cell_base := 0
	var occupied := 0
	for y in range(BoardModel.GRID_SIZE):
		for x in range(BoardModel.GRID_SIZE):
			var c = board.grid[y][x]
			if c != null:
				occupied += 1
				var tid: String = c["texture_id"]
				var per_cell := 6
				if texture_scores.has(tid):
					per_cell = int(texture_scores[tid])
				elif tid == "gold_foil":
					per_cell = 12
				elif tid == "plum_noise":
					per_cell = 7
				cell_base += per_cell

	if cell_base > 0:
		steps.append({
			"label": "像素覆蓋（%d 格）" % occupied,
			"value_text": "+%d 分" % cell_base,
			"kind": "base",
		})

	# 2. 異質接縫張力分
	var seam_unit := 24 if has_tailor else 12
	var seam_score := seam_count * seam_unit
	if seam_score > 0:
		var tailor_tag := "［撞色縫匠］" if has_tailor else ""
		steps.append({
			"label": "異質接縫（%d 段）%s" % [seam_count, tailor_tag],
			"value_text": "+%d 分" % seam_score,
			"kind": "base",
		})

	# 3. 裂痕／金繼判定
	var crack_score := 0
	if board.total_cracks > 0:
		if has_kintsugi:
			crack_score = board.total_cracks * 35
			steps.append({
				"label": "金繼修復（%d 處）［金繼大師］" % board.total_cracks,
				"value_text": "+%d 分" % crack_score,
				"kind": "base",
			})
		else:
			crack_score = -board.total_cracks * 15
			steps.append({
				"label": "重疊裂痕（%d 處）" % board.total_cracks,
				"value_text": "%d 分" % crack_score,
				"kind": "penalty",
			})

	# 4. 留白空洞分類與倍率
	var mult := 1.0
	var valid_void_count := 0
	var irregular_bonus_base := 0
	var count_by_kind := {"pinhole": 0, "slit": 0, "irregular": 0, "chamber": 0}

	for v in voids:
		if not v["scorable"]:
			continue
		valid_void_count += 1
		var k: String = v["kind"]
		count_by_kind[k] = int(count_by_kind.get(k, 0)) + 1
		var v_mult: float = float(v["base_mult"])
		var extra_tag := ""
		if k == "pinhole" and has_pinhole:
			v_mult += 0.80
			extra_tag = "［針孔美學］"
		elif k == "slit" and has_slit:
			v_mult += 0.60
			extra_tag = "［裂隙鑑賞家］"
		elif k == "irregular" and has_irregular:
			v_mult += 0.60
			irregular_bonus_base += 40
			extra_tag = "［不規則原教旨］"
		mult += v_mult
		steps.append({
			"label": "留白：%s（%d 格）%s" % [v["label"], v["size"], extra_tag],
			"value_text": "+%.2f×" % v_mult,
			"kind": "mult",
		})

	if irregular_bonus_base > 0:
		steps.append({
			"label": "不規則原教旨基礎加分",
			"value_text": "+%d 分" % irregular_bonus_base,
			"kind": "base",
		})

	# 多洞交響
	if valid_void_count >= 3:
		mult += 0.50
		steps.append({
			"label": "多洞交響（%d 個獨立留白）" % valid_void_count,
			"value_text": "+0.50×",
			"kind": "mult",
		})

	# 5. 加壓連放風險倍率（第 4 片起）
	var extra_pieces := maxi(0, board.pieces_placed - 3)
	if extra_pieces > 0:
		var per_piece := 0.50 if has_gambler else 0.25
		var risk_mult := float(extra_pieces) * per_piece
		mult += risk_mult
		var g_tag := "［極限賭徒］" if has_gambler else ""
		steps.append({
			"label": "加壓連放（第 %d 片）%s" % [board.pieces_placed, g_tag],
			"value_text": "+%.2f×" % risk_mult,
			"kind": "mult",
		})

	# 6. 金箔收藏家徽章
	if has_gold:
		var gold_cells := board.get_gold_foil_count()
		if gold_cells > 0:
			var g_mult := float(gold_cells) * 0.10
			mult += g_mult
			steps.append({
				"label": "金箔星屑共鳴（%d 格）［金箔收藏家］" % gold_cells,
				"value_text": "+%.2f×" % g_mult,
				"kind": "mult",
			})

	# 7. 乘算型徽章
	if has_resonance and valid_void_count >= 3:
		mult *= 1.50
		steps.append({
			"label": "空洞共振觸發（3+ 留白）",
			"value_text": "總倍率 ×1.50",
			"kind": "xmult",
		})

	var total_cells := BoardModel.GRID_SIZE * BoardModel.GRID_SIZE
	var coverage_pct := int(round(float(occupied) * 100.0 / float(total_cells)))
	if has_dense and coverage_pct >= 25:
		mult *= 1.40
		steps.append({
			"label": "滿框壓迫觸發（覆蓋 %d%%）" % coverage_pct,
			"value_text": "總倍率 ×1.40",
			"kind": "xmult",
		})

	var total_base := maxi(0, cell_base + seam_score + crack_score + irregular_bonus_base)
	var raw_score := float(total_base) * mult
	var final_score := int(round(raw_score))

	if shattered:
		var keep_ratio := 0.75 if has_salvage else 0.40
		final_score = int(round(raw_score * keep_ratio))
		var s_tag := "［殘片折價 75%］" if has_salvage else "（碎裂殘值 40%）"
		steps.append({
			"label": "畫作碎裂！%s" % s_tag,
			"value_text": "×%.2f" % keep_ratio,
			"kind": "penalty",
		})

	steps.append({
		"label": "最終作品估值",
		"value_text": "%d 分" % final_score,
		"kind": "total",
	})

	return {
		"base_score": total_base,
		"multiplier": mult,
		"final_score": final_score,
		"occupied": occupied,
		"seam_count": seam_count,
		"valid_void_count": valid_void_count,
		"voids": voids,
		"analysis": analysis,
		"shattered": shattered,
		"steps": steps,
		"count_by_kind": count_by_kind,
	}
