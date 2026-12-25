extends SceneTree
## Godot 4.8 自動化邏輯與場景載入驗證腳本

func _init() -> void:
	var failures := 0

	# 1. 測試旋轉、翻轉與剪刀連通性
	var u_shape: Array[Vector2i] = [
		Vector2i(0,0), Vector2i(2,0),
		Vector2i(0,1), Vector2i(2,1),
		Vector2i(0,2), Vector2i(1,2), Vector2i(2,2)
	]
	var rotated := BoardModel.rotate_cells_cw(u_shape)
	if rotated.size() != u_shape.size():
		push_error("FAIL: rotate changed cell count")
		failures += 1
	# 剪掉 U 字底部中間 (1,2) 應該會斷成兩截，必須禁止！
	if BoardModel.can_snip_cell(u_shape, Vector2i(1, 2)):
		push_error("FAIL: snipping bridge cell should be disallowed")
		failures += 1
	# 剪掉末端 (0,0) 應該允許
	if not BoardModel.can_snip_cell(u_shape, Vector2i(0, 0)):
		push_error("FAIL: snipping leaf cell should be allowed")
		failures += 1

	# 2. 測試 Flood-Fill 封閉留白（1 格孤島小窗）與異質接縫
	var b := BoardModel.new(3)
	# 在 (3,3) 四周圍出一圈，留出正中央 (4,4) 單格孤島空洞
	var top_u: Array[Vector2i] = [Vector2i(0,0), Vector2i(1,0), Vector2i(2,0), Vector2i(0,1), Vector2i(2,1)]
	var bot_bar: Array[Vector2i] = [Vector2i(0,0), Vector2i(1,0), Vector2i(2,0)]
	b.place_piece(top_u, Vector2i(3, 3), "crimson_stripe")
	b.place_piece(bot_bar, Vector2i(3, 5), "indigo_dots")

	var analysis := VoidAnalyzer.analyze(b)
	var voids: Array = analysis["voids"]
	if voids.size() != 1 or voids[0]["kind"] != "pinhole":
		push_error("FAIL: expected 1 pinhole void, got: " + str(voids))
		failures += 1
	# 兩片在 (3,4)-(3,5) 與 (5,4)-(5,5) 有 2 段異質接縫
	if int(analysis["seam_count"]) != 2:
		push_error("FAIL: expected 2 contrast seams, got: " + str(analysis["seam_count"]))
		failures += 1

	# 3. 測試算分與金繼大師／針孔美學徽章
	var normal_eval := ScoreEngine.evaluate(b, [], false)
	var pinhole_eval := ScoreEngine.evaluate(b, ["pinhole_aesthetic"], false)
	if float(pinhole_eval["multiplier"]) <= float(normal_eval["multiplier"]) + 0.75:
		push_error("FAIL: pinhole_aesthetic did not add +0.8x mult")
		failures += 1

	# 重疊製造 2 處裂痕
	var res := b.place_piece([Vector2i(0,0), Vector2i(1,0)], Vector2i(3, 5), "ochre_grid")
	if int(res["new_cracks"]) != 2 or bool(res["shattered"]):
		push_error("FAIL: expected 2 cracks and not shattered, got: " + str(res))
		failures += 1
	var crack_eval := ScoreEngine.evaluate(b, [], false)
	var kintsugi_eval := ScoreEngine.evaluate(b, ["kintsugi_master"], false)
	if int(kintsugi_eval["base_score"]) <= int(crack_eval["base_score"]):
		push_error("FAIL: kintsugi_master should turn crack penalty into bonus")
		failures += 1

	# 4. 測試碎裂殘值（40% vs 75%）
	var shat_norm := ScoreEngine.evaluate(b, [], true)
	var shat_salv := ScoreEngine.evaluate(b, ["salvage_dealer"], true)
	if int(shat_salv["final_score"]) <= int(shat_norm["final_score"]):
		push_error("FAIL: salvage_dealer should increase shattered score")
		failures += 1

	# 5. 測試 10x10、20x20、30x30 三種棋盤與 2 格剪刀
	if not BoardModel.can_snip_cell([Vector2i(0,0), Vector2i(1,0)], Vector2i(1,0)):
		push_error("FAIL: 2-cell piece should be snippable down to 1 cell")
		failures += 1
	if BoardModel.can_snip_cell([Vector2i(0,0)], Vector2i(0,0)):
		push_error("FAIL: 1-cell piece should NOT be snippable")
		failures += 1

	for sz: int in [10, 20, 30]:
		var b_sz := BoardModel.new(5, sz)
		if b_sz.grid_size != sz:
			push_error("FAIL: grid_size mismatch " + str(sz))
			failures += 1
		var ox: int = sz - 6
		var oy: int = sz - 4
		var slit_ring: Array[Vector2i] = [
			Vector2i(ox,oy), Vector2i(ox+1,oy), Vector2i(ox+2,oy), Vector2i(ox+3,oy), Vector2i(ox+4,oy),
			Vector2i(ox,oy+1), Vector2i(ox+4,oy+1),
			Vector2i(ox,oy+2), Vector2i(ox+1,oy+2), Vector2i(ox+2,oy+2), Vector2i(ox+3,oy+2), Vector2i(ox+4,oy+2),
		]
		b_sz.place_piece(slit_ring, Vector2i(0, 0), "moss_wave")
		var a_sz := VoidAnalyzer.analyze(b_sz)
		if a_sz["voids"].size() != 1 or a_sz["voids"][0]["kind"] != "slit":
			push_error("FAIL: expected 1 slit void on %dx%d board" % [sz, sz])
			failures += 1
		var rnd_pos := b_sz.find_random_origin([Vector2i(0,0), Vector2i(1,0)], true)
		if not b_sz.is_in_bounds(rnd_pos):
			push_error("FAIL: find_random_origin out of bounds on %dx%d" % [sz, sz])
			failures += 1

	if failures == 0:
		print("ALL_TESTS_PASSED: BoardModel, VoidAnalyzer, ScoreEngine OK!")
		quit(0)
	else:
		print("TESTS_FAILED: ", failures)
		quit(1)
