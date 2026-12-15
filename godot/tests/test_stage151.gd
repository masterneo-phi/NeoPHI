extends SceneTree
## 第151段のテスト: 境界通行 (崖面ストリップ)。
## - 申告 (#ex-switch edge=1) がログイン/新規作成後の行に入る。
## - パーサが #m57 E / #m121 E 行をセルの edge_r / edge_d へ入れる。
## - オートマッピングが境界を世界の東/南境界へ正規化して記録し、
##   保存・読み込み・区画統合で保持し、消去も反映する。
## ネットワーク無しで検証する。
##
## 使い方: godot --headless --path . -s tests/test_stage151.gd
## 終了コード 0 = 全一致、1 = 不一致あり。

var _checks := 0
var _failures := 0
var _work := ""


func check(cond: bool, label: String) -> void:
	_checks += 1
	if not cond:
		_failures += 1
		printerr("FAIL: ", label)


func check_eq(a: Variant, b: Variant, label: String) -> void:
	_checks += 1
	if a != b:
		_failures += 1
		printerr("FAIL: ", label, " (got ", str(a), ", want ", str(b), ")")


func _initialize() -> void:
	_work = "/tmp/neophi-stage151-" + str(Time.get_ticks_usec())
	DirAccess.make_dir_recursive_absolute(_work)
	_test_declare_and_parser()
	_test_automap_edges()
	print("test_stage151: ", _checks, " checks, ", _failures, " failures")
	quit(1 if _failures > 0 else 0)


func _test_declare_and_parser() -> void:
	check(PhiSession.login_lines("X").has("#ex-switch edge=1"),
		"login_lines に edge=1 の申告")
	check(PhiSession.post_register_lines().has("#ex-switch edge=1"),
		"post_register_lines に edge=1 の申告")
	# 送信文字 → コード
	check_eq(PhiParser.edge_code_for_marker(0x3D, 1), MapView.EDGE_CLIFF, "'=' は崖")
	check_eq(PhiParser.edge_code_for_marker(0x66, 0), MapView.EDGE_FENCE, "'f' は柵")
	check_eq(PhiParser.edge_code_for_marker(0x2E, 1), MapView.EDGE_MONSTER, "'.' は対モンスター")
	check_eq(PhiParser.edge_code_for_marker(0x21, 1), MapView.EDGE_INTELLIGENT, "'!' は対知的生物")
	check_eq(PhiParser.edge_code_for_marker(0x61, 1), MapView.EDGE_ASTRAL, "'a' はアストラル除く")
	check_eq(PhiParser.edge_code_for_marker(0x76, 1),
		MapView.EDGE_CLIFF | MapView.EDGE_ONEWAY_FWD, "'v' は一方通行 (下へ)")
	check_eq(PhiParser.edge_code_for_marker(0x5E, 1),
		MapView.EDGE_CLIFF | MapView.EDGE_ONEWAY_BACK, "'^' は一方通行 (上へ)")
	check_eq(PhiParser.edge_code_for_marker(0x30, 1), 0, "'0' は境界なし")

	# #m121 M + E 行
	var p := PhiParser.new()
	var body := PackedByteArray()
	body.resize(242)
	for i in range(121):
		body[i * 2] = 0x3A
		body[i * 2 + 1] = 0x80
	var raw := PackedByteArray()
	raw.append_array("#m121 M F 00000000:".to_ascii_buffer())
	raw.append_array(body)
	raw.append_array(" \n".to_ascii_buffer())
	p.feed(raw)
	var erow := "#m121 E ".to_ascii_buffer()
	var echars := PackedByteArray()
	echars.resize(242)
	for i in range(242):
		echars[i] = 0x30 # '0'
	# セル (6,4) の edge_d = '='、セル (5,5) の edge_r = 'f'
	echars[(4 * 11 + 6) * 2 + 1] = 0x3D
	echars[(5 * 11 + 5) * 2] = 0x66
	erow.append_array(echars)
	p.feed(erow)
	var evs := p.feed("#m121 .".to_ascii_buffer())
	check_eq(evs.size(), 1, "m121 E行つきで地図イベント")
	var cells: Array = evs[0].get("cells", [])
	check_eq(int(cells[4 * 11 + 6].get("edge_d", -1)), MapView.EDGE_CLIFF,
		"m121 E行 セル(6,4) edge_d は崖")
	check_eq(int(cells[5 * 11 + 5].get("edge_r", -1)), MapView.EDGE_FENCE,
		"m121 E行 セル(5,5) edge_r は柵")
	check_eq(int(cells[0].get("edge_r", -1)), 0, "境界なしセルにも 0 が入る")
	check_eq(MapView.edge_code_at(cells, 11, 11, 6, 4, 1), MapView.EDGE_CLIFF,
		"edge_code_at で読める")
	check_eq(MapView.edge_code_at(cells, 11, 11, -1, 0, 0), 0, "範囲外は 0")

	# E 行が来ないフレームでは edge キー自体が付かない。
	var p2 := PhiParser.new()
	p2.feed(raw)
	var evs2 := p2.feed("#m121 .".to_ascii_buffer())
	check(not (evs2[0].get("cells", [])[0] as Dictionary).has("edge_r"),
		"E行なしでは edge_r は付かない")

	# 大きさ違いの E 行は捨てる。
	var p3 := PhiParser.new()
	p3.feed(raw)
	p3.feed("#m57 E 0=0=0=".to_ascii_buffer())
	var evs3 := p3.feed("#m121 .".to_ascii_buffer())
	check(not (evs3[0].get("cells", [])[0] as Dictionary).has("edge_r"),
		"大きさ違いの E 行は捨てる")


func _frame(center: Vector2i, style: String, dir_num: int,
		cliff_south_of: Array) -> Dictionary:
	## 合成フレーム。cliff_south_of は世界の崖 (南境界) の持ち主セル一覧。
	## 画面セルへは向きに応じて edge_r / edge_d として入れる。
	var facing := Vector2i(0, -1)
	match dir_num:
		2: facing = Vector2i(1, 0)
		4: facing = Vector2i(0, 1)
		6: facing = Vector2i(-1, 0)
	var right := Vector2i(-facing.y, facing.x) if style == "turn" else Vector2i(1, 0)
	var down := -facing if style == "turn" else Vector2i(0, 1)
	var cells: Array = []
	for y in range(11):
		for x in range(11):
			var w := center + right * (x - 5) + down * (y - 5)
			var cell := {"chip": 0x3A, "attr": 0, "edge_r": 0, "edge_d": 0}
			# 世界の南境界 (崖) は、画面右が南なら edge_r、画面下が南なら edge_d。
			if cliff_south_of.has(w):
				if right == Vector2i(0, 1):
					cell["edge_r"] = MapView.EDGE_CLIFF
				elif down == Vector2i(0, 1):
					cell["edge_d"] = MapView.EDGE_CLIFF
			# 北セルの南境界は自セルの画面上境界として来る形も作る:
			# 画面下が北の時は edge_d が世界の南境界 (持ち主は南セル)。
			if down == Vector2i(0, -1) and cliff_south_of.has(w + Vector2i(0, -1)):
				cell["edge_d"] = MapView.EDGE_CLIFF | MapView.EDGE_ONEWAY_FWD
			if right == Vector2i(0, -1) and cliff_south_of.has(w + Vector2i(0, -1)):
				cell["edge_r"] = MapView.EDGE_CLIFF | MapView.EDGE_ONEWAY_FWD
			cells.append(cell)
	return {"type": "map", "size": 11, "dir": dir_num, "style": style,
		"cells": cells}


func _test_automap_edges() -> void:
	var cliff := [Vector2i(50, 49), Vector2i(51, 49), Vector2i(52, 49)]
	# solid: 崖は北セルの edge_d → 持ち主は相対 (0,-1) 等の南境界。
	var frame := PhiAutomap.normalize_frame(_frame(Vector2i(51, 50), "solid", 0, cliff))
	var edges: Dictionary = frame["edges"]
	check_eq(int(edges.get(Vector2i(0, -1), 0)) >> 8, MapView.EDGE_CLIFF,
		"solid: 崖は持ち主セルの南境界に正規化")
	check_eq(int(edges.get(Vector2i(-1, -1), 0)) >> 8, MapView.EDGE_CLIFF,
		"solid: 西の崖も南境界")
	# turn 東向き: 崖は画面左セルの edge_r → 同じ持ち主の南境界。
	var frame_e := PhiAutomap.normalize_frame(_frame(Vector2i(51, 50), "turn", 2, cliff))
	var edges_e: Dictionary = frame_e["edges"]
	check_eq(int(edges_e.get(Vector2i(0, -1), 0)) >> 8, MapView.EDGE_CLIFF,
		"turn東: 崖は持ち主セルの南境界に正規化")
	# turn 南向き: 画面下は北。崖は自セルの edge_d (一方通行印つきで
	# 渡す合成) → 持ち主は北セル、一方通行の向きは反転して戻る。
	var frame_s := PhiAutomap.normalize_frame(_frame(Vector2i(51, 50), "turn", 4, cliff))
	var edges_s: Dictionary = frame_s["edges"]
	check_eq(int(edges_s.get(Vector2i(0, -1), 0)) >> 8,
		MapView.EDGE_CLIFF | MapView.EDGE_ONEWAY_BACK,
		"turn南: 持ち主は北セル、一方通行は反転")

	# 記録 → 保存 → 読み込みで境界が残る。消去も反映する。
	var store := PhiAutomap.Store.new(_work + "/a")
	var tracker := PhiAutomap.Tracker.new(store)
	var key := PhiAutomap.world_key("127.0.0.1:20024", "EdgeWorld")
	check(tracker.feed(_frame(Vector2i(51, 50), "solid", 0, cliff), key,
		"EdgeWorld", "127.0.0.1:20024"), "first feed")
	var seg := tracker.segment
	check_eq(int(seg.edges.get(Vector2i(0, -1), 0)) >> 8, MapView.EDGE_CLIFF,
		"記録に崖が入る")
	tracker.save_now()
	var store2 := PhiAutomap.Store.new(_work + "/a")
	var recs := store2.load_all()
	check_eq(recs.size(), 1, "保存した記録が読める")
	if recs.size() == 1:
		var seg2: PhiAutomap.Segment = recs[0].segments[0]
		check_eq(int(seg2.edges.get(Vector2i(0, -1), 0)) >> 8, MapView.EDGE_CLIFF,
			"読み込み後も崖が残る")
	# 崖が消えたフレームで記録からも消える。
	tracker.feed(_frame(Vector2i(51, 50), "solid", 0, []), key,
		"EdgeWorld", "127.0.0.1:20024")
	check_eq(int(seg.edges.get(Vector2i(0, -1), 0)) >> 8, 0,
		"境界が消えたら記録からも消える")
	# E 行なしフレーム (edge キー無し) では記録を触らない。
	tracker.feed(_frame(Vector2i(51, 50), "solid", 0, cliff), key,
		"EdgeWorld", "127.0.0.1:20024")
	check_eq(int(seg.edges.get(Vector2i(0, -1), 0)) >> 8, MapView.EDGE_CLIFF,
		"崖が戻る")
	var noedge := _frame(Vector2i(51, 50), "solid", 0, [])
	for cell_v in noedge["cells"]:
		(cell_v as Dictionary).erase("edge_r")
		(cell_v as Dictionary).erase("edge_d")
	tracker.feed(noedge, key, "EdgeWorld", "127.0.0.1:20024")
	check_eq(int(seg.edges.get(Vector2i(0, -1), 0)) >> 8, MapView.EDGE_CLIFF,
		"E行なしフレームでは境界記録を消さない")
