extends SceneTree
## 第152段のテスト: 幻影ビュー対応。
## - 申告 (#ex-switch scene=1) がログイン/新規作成後/世界移動後の
##   再申告の行に入る。
## - パーサが #fx scene on/off をイベント化し、それ以外を捨てる。
## - 幻影中はオートマッピング記録を抑止し縮小マップを隠し、
##   5x5 classic の自分合成も止める。解除で元に戻る。
## - 切断・世界移動で幻影フラグが解除される。
## ネットワーク無しで検証する。
##
## 使い方: godot --headless --path . -s tests/test_stage152.gd
## 終了コード 0 = 全一致、1 = 不一致あり。

var _checks := 0
var _failures := 0
const PALETTE := [0x20, 0x3A, 0x2B, 0x23, 0x5F, 0x6F, 0x40, 0x48]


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


func _chip_at(x: int, y: int) -> int:
	var h := x * 374761393 + y * 668265263
	h = (h ^ (h >> 13)) * 1274126177
	return PALETTE[(h >> 16) & 7]


func _frame(center: Vector2i) -> Dictionary:
	## 合成世界の center を中心にした 11x11 フレーム (北固定)。
	var cells: Array = []
	for y in range(11):
		for x in range(11):
			cells.append({"chip": _chip_at(center.x + x - 5, center.y + y - 5),
				"attr": 0})
	return {"type": "map", "size": 11, "dir": 0, "style": "solid",
		"cells": cells, "chars": []}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_declare_and_parser()
	await _test_phantom_tab()
	print("test_stage152: ", _checks, " checks, ", _failures, " failures")
	quit(1 if _failures > 0 else 0)


func _test_declare_and_parser() -> void:
	var lines := PhiSession.login_lines("X")
	check(lines.has("#ex-switch scene=1"), "login_lines に scene=1 の申告")
	check(lines.find("#ex-switch scene=1") > lines.find("#ex-switch edge=1"),
		"login_lines で scene は edge の後")
	check(PhiSession.login_lines(null).has("#ex-switch scene=1"),
		"login_lines (世界移動後) に scene=1 の申告")
	var post := PhiSession.post_register_lines()
	check(post.has("#ex-switch scene=1"), "post_register_lines に scene=1 の申告")
	check(post.find("#ex-switch scene=1") > post.find("#ex-switch edge=1"),
		"post_register_lines で scene は edge の後")

	var parser := PhiParser.new()
	var evs := parser.feed(Cp932.encode("#fx scene on"))
	check(evs.size() == 1 and evs[0].get("type") == "fx"
		and evs[0].get("kind") == "scene" and bool(evs[0].get("on", false)),
		"#fx scene on イベント")
	evs = parser.feed(Cp932.encode("#fx scene off"))
	check(evs.size() == 1 and evs[0].get("kind") == "scene"
		and not bool(evs[0].get("on", true)), "#fx scene off イベント")
	check(parser.feed(Cp932.encode("#fx scene")).is_empty(),
		"#fx scene 引数なしは無視")
	check(parser.feed(Cp932.encode("#fx scene maybe")).is_empty(),
		"#fx scene 不正な引数は無視")
	check(parser.feed(Cp932.encode("#fx scene on extra")).is_empty(),
		"#fx scene 余分な引数は無視")
	# 既存の fx kind が壊れていないこと。
	evs = parser.feed(Cp932.encode("#fx glow 800"))
	check(evs.size() == 1 and evs[0].get("kind") == "glow", "#fx glow は従来どおり")


func _test_phantom_tab() -> void:
	var work := "/tmp/neophi-stage152-" + str(Time.get_ticks_usec())
	DirAccess.make_dir_recursive_absolute(work)
	var config := PhiConfig.new()
	config.log_auto_save = false
	config.automap = true
	var tab := PhiCharacter.new()
	tab.setup(GameAssets.new(), config, PhiFont.make_ui_font(),
		PhiFont.make_bold_font(), PhiLogFilter.new(), {})
	root.add_child(tab)
	tab.size = Vector2(1280, 1024)
	await process_frame

	tab.set("_player_name", "モック太郎")
	tab.set("_self_gra", "t_Lord")
	tab.host = "127.0.0.1"
	tab.port = 20024
	tab.set("_world", "CUBE")
	tab.set("_automap", PhiAutomap.Tracker.new(PhiAutomap.Store.new(work)))
	tab.apply_automap()
	check(tab.map_view.automap_enabled, "通常時は縮小マップ表示可")
	check(not bool(tab.get("_scene_phantom")), "初期状態は幻影でない")

	# 通常フレームは記録される。
	tab.call("_feed_automap", _frame(Vector2i(50, 50)))
	var tracker: PhiAutomap.Tracker = tab.get("_automap")
	check(tracker.record != null and tracker.record.total_cells() >= 121,
		"通常フレームを記録")
	var cells_before := tracker.record.total_cells()
	var pos_before := tracker.self_pos
	var segments_before := tracker.record.segments.size()

	# 幻影入り: フラグが立ち、縮小マップが隠れる。
	tab.call("_handle_fx", {"type": "fx", "kind": "scene", "on": true})
	check(bool(tab.get("_scene_phantom")), "#fx scene on で幻影中になる")
	check(not tab.map_view.automap_enabled, "幻影中は縮小マップを隠す")

	# 幻影中のフレーム (他所の地形) は記録されない。
	tab.call("_feed_automap", _frame(Vector2i(400, 400)))
	check_eq(tracker.record.total_cells(), cells_before,
		"幻影中のフレームは記録しない (セル数不変)")
	check_eq(tracker.record.segments.size(), segments_before,
		"幻影中のフレームは記録しない (区画数不変)")
	check_eq(tracker.self_pos, pos_before, "幻影中は自位置も動かない")

	# 幻影中は 5x5 classic の自分合成も名前の付け直しもしない。
	var ev := {"size": 5, "chars": [
		{"name": "案内人", "gra": "t_Residents", "x": 3, "y": 3, "dir": "L"}]}
	tab.call("_fixup_classic_self", ev)
	check_eq((ev["chars"] as Array).size(), 1, "幻影中は 5x5 で自分を合成しない")
	var ev2 := {"size": 5, "chars": [
		{"name": "", "gra": "t_Lord", "x": 2, "y": 3, "dir": "B"}]}
	tab.call("_fixup_classic_self", ev2)
	check_eq(str(((ev2["chars"] as Array)[0] as Dictionary).get("name", "x")), "",
		"幻影中は名前なし行を自分の名前に直さない")

	# 表示設定 off の時は、幻影の出入りで縮小マップが勝手に
	# 戻らない。
	config.automap = false
	tab.call("_handle_fx", {"type": "fx", "kind": "scene", "on": false})
	check(not bool(tab.get("_scene_phantom")), "#fx scene off で解除")
	check(not tab.map_view.automap_enabled,
		"設定 off なら解除後も縮小マップは隠れたまま")
	config.automap = true
	tab.apply_automap()
	check(tab.map_view.automap_enabled, "設定 on + 解除で縮小マップが戻る")

	# 解除後は自分合成も記録も再開する。
	var ev3 := {"size": 5, "chars": [
		{"name": "案内人", "gra": "t_Residents", "x": 3, "y": 3, "dir": "L"}]}
	tab.call("_fixup_classic_self", ev3)
	check_eq((ev3["chars"] as Array).size(), 2, "解除後は 5x5 で自分を合成する")
	tab.call("_feed_automap", _frame(Vector2i(400, 400)))
	check(tracker.record.segments.size() > segments_before,
		"解除後は記録を再開する (新しい区画)")

	# 世界移動で解除され、再申告が最初の地図で送られる。
	tab.call("_handle_fx", {"type": "fx", "kind": "scene", "on": true})
	tab.set("_ex_redeclared", true)
	tab.session.host = "127.0.0.1"
	tab.session.port = 20023
	tab.call("_on_transfer_completed")
	check(not bool(tab.get("_scene_phantom")), "世界移動で幻影が解除される")
	check(tab.map_view.automap_enabled, "世界移動後は縮小マップ表示可に戻る")
	check(not bool(tab.get("_ex_redeclared")), "世界移動で再申告が再武装される")
	tab.session.set("_send_queue", [] as Array[String])
	tab._on_event(_frame(Vector2i(50, 50)))
	var queue: Array = tab.session.get("_send_queue")
	check(queue.has("#ex-switch scene=1"), "世界移動後の再申告に scene=1")
	check(queue.has("#ex-switch pet=1") and queue.has("#ex-switch edge=1"),
		"世界移動後の再申告に pet/edge も従来どおり")

	# 切断でも解除される。
	tab.call("_handle_fx", {"type": "fx", "kind": "scene", "on": true})
	check(bool(tab.get("_scene_phantom")), "切断前は幻影中")
	check(not tab.map_view.automap_enabled, "切断前は縮小マップ非表示")
	tab.call("_on_session_closed")
	check(not bool(tab.get("_scene_phantom")), "切断で幻影が解除される")
	check(tab.map_view.automap_enabled, "切断後は縮小マップ表示可に戻る")

	tab.queue_free()
	await process_frame
