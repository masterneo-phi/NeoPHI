extends SceneTree
## 第150段のテスト: オートマッピング。
## 移動推定 (重なり照合・方向ヒント)、記録照合による再特定、
## 区画の分離と統合、回転マップの正規化、見えないセルの除外、
## 絶対座標、世界ごとの保存・読み込み・削除、設定とメニューを
## ネットワーク無しで検証する。
##
## 使い方: godot --headless --path . -s tests/test_stage150.gd
## 終了コード 0 = 全一致、1 = 不一致あり。

var _failures := 0
var _checks := 0
var _work := ""
const PALETTE := [0x20, 0x3A, 0x2B, 0x23, 0x5F, 0x6F, 0x40, 0x48]


func _check(cond: bool, label: String) -> void:
	_checks += 1
	if not cond:
		_failures += 1
		printerr("FAIL: ", label)


func _check_eq(a: Variant, b: Variant, label: String) -> void:
	_checks += 1
	if a != b:
		_failures += 1
		printerr("FAIL: ", label, " (got ", str(a), ", want ", str(b), ")")


func _chip_at(x: int, y: int) -> int:
	var h := x * 374761393 + y * 668265263
	h = (h ^ (h >> 13)) * 1274126177
	return PALETTE[(h >> 16) & 7]


func _frame(center: Vector2i, style := "solid", dir_num := 0) -> Dictionary:
	## 合成世界の center を中心にした 11x11 フレーム。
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
			cells.append({"chip": _chip_at(w.x, w.y), "attr": 0})
	return {"type": "map", "size": 11, "dir": dir_num, "style": style, "cells": cells}


func _initialize() -> void:
	_work = "/tmp/neophi-stage150-" + str(Time.get_ticks_usec())
	DirAccess.make_dir_recursive_absolute(_work)
	_test_walk_and_align()
	_test_uniform_hint()
	_test_turn_and_invisible()
	_test_absolute_pos()
	_test_persistence()
	_test_merge()
	_test_config_and_actions()
	print("test_stage150: ", _checks, " checks, ", _failures, " failures")
	quit(1 if _failures > 0 else 0)


func _test_walk_and_align() -> void:
	var store := PhiAutomap.Store.new(_work + "/a")
	var tracker := PhiAutomap.Tracker.new(store)
	var key := PhiAutomap.world_key("127.0.0.1:20024", "CUBE")
	_check(tracker.feed(_frame(Vector2i(50, 50)), key, "CUBE", "127.0.0.1:20024"), "first feed")
	_check_eq(tracker.self_pos, Vector2i.ZERO, "origin at first frame")
	tracker.note_move(Vector2i(1, 0))
	tracker.feed(_frame(Vector2i(51, 50)), key, "CUBE", "127.0.0.1:20024")
	_check_eq(tracker.self_pos, Vector2i(1, 0), "walk east")
	tracker.note_move(Vector2i(0, -1))
	tracker.feed(_frame(Vector2i(51, 49)), key, "CUBE", "127.0.0.1:20024")
	_check_eq(tracker.self_pos, Vector2i(1, -1), "walk north")
	# 向き変更だけのフレームでは動かない。
	tracker.feed(_frame(Vector2i(51, 49), "solid", 2), key, "CUBE", "127.0.0.1:20024")
	_check_eq(tracker.self_pos, Vector2i(1, -1), "turn in place")
	_check(tracker.record.total_cells() >= 121, "cells recorded")
	_check_eq(tracker.record.total_visited(), 3, "visited cells")
	_check_eq(tracker.record.segments.size(), 1, "one segment")
	# 別の追跡 (再ログイン相当) が記録照合で位置を再特定する。
	var tracker2 := PhiAutomap.Tracker.new(store)
	tracker2.feed(_frame(Vector2i(52, 50)), key, "CUBE", "127.0.0.1:20024")
	_check_eq(tracker2.self_pos, Vector2i(2, 0), "realign by record")
	_check_eq(tracker2.record.segments.size(), 1, "realign keeps segment")
	# 未記録の場所への転送は新しい区画になる。
	tracker2.feed(_frame(Vector2i(400, 400)), key, "CUBE", "127.0.0.1:20024")
	_check_eq(tracker2.record.segments.size(), 2, "teleport new segment")
	_check_eq(tracker2.self_pos, Vector2i.ZERO, "new segment origin")
	# 記録済みの場所へ戻れば元の区画に再特定される。
	tracker2.feed(_frame(Vector2i(50, 50)), key, "CUBE", "127.0.0.1:20024")
	_check_eq(tracker2.self_pos, Vector2i.ZERO, "back to first segment pos")
	_check(tracker2.segment == tracker2.record.segments[0], "back to first segment")


func _test_uniform_hint() -> void:
	# 一面同じ地形では重なり照合だけでは向きが決まらない。
	# 移動コマンドのヒントで東へ進んだ事にする。
	var store := PhiAutomap.Store.new(_work + "/b")
	var tracker := PhiAutomap.Tracker.new(store)
	var cells: Array = []
	for i in range(121):
		cells.append({"chip": 0x3A, "attr": 0})
	var frame := {"type": "map", "size": 11, "dir": 2, "style": "solid", "cells": cells}
	tracker.feed(frame, "h:1|plain", "plain", "h:1")
	tracker.note_move(Vector2i(1, 0))
	tracker.feed(frame, "h:1|plain", "plain", "h:1")
	_check_eq(tracker.self_pos, Vector2i(1, 0), "uniform plain uses hint")


func _test_turn_and_invisible() -> void:
	# 回転マップのフレームは北固定に正規化される。
	var solid := PhiAutomap.normalize_frame(_frame(Vector2i(50, 50)))
	for dir_num in [2, 4, 6]:
		var turn := PhiAutomap.normalize_frame(_frame(Vector2i(50, 50), "turn", dir_num))
		_check_eq(turn["cells"], solid["cells"], "turn normalized dir=%d" % dir_num)
	# 見えないセル ('?') は記録せず、既存の記録も消さない。
	var store := PhiAutomap.Store.new(_work + "/c")
	var tracker := PhiAutomap.Tracker.new(store)
	tracker.feed(_frame(Vector2i(50, 50)), "h:2|dark", "dark", "h:2")
	var before := tracker.record.total_cells()
	var dark_cells: Array = []
	for i in range(121):
		dark_cells.append({"chip": 0x3F, "attr": 0})
	var placed := tracker.feed({"type": "map", "size": 11, "dir": 0,
		"style": "solid", "cells": dark_cells}, "h:2|dark", "dark", "h:2")
	_check(not placed, "all invisible frame not placed")
	_check_eq(tracker.record.total_cells(), before, "invisible keeps record")


func _test_absolute_pos() -> void:
	var store := PhiAutomap.Store.new(_work + "/d")
	var tracker := PhiAutomap.Tracker.new(store)
	var frame := _frame(Vector2i(120, 80))
	frame["pos"] = {"x": 120, "y": 80}
	tracker.feed(frame, "h:3|abs", "abs", "h:3")
	_check_eq(tracker.self_pos, Vector2i(120, 80), "absolute pos used")
	var frame2 := _frame(Vector2i(121, 80))
	frame2["pos"] = {"x": 121, "y": 80}
	tracker.feed(frame2, "h:3|abs", "abs", "h:3")
	_check_eq(tracker.self_pos, Vector2i(121, 80), "absolute pos follows")
	_check_eq(tracker.record.segments.size(), 1, "absolute same segment")


func _test_persistence() -> void:
	var dir := _work + "/e"
	var store := PhiAutomap.Store.new(dir)
	var tracker := PhiAutomap.Tracker.new(store)
	var key := PhiAutomap.world_key("example:20023", "Metro")
	tracker.feed(_frame(Vector2i(10, 10)), key, "Metro", "example:20023")
	tracker.note_move(Vector2i(1, 0))
	tracker.feed(_frame(Vector2i(11, 10)), key, "Metro", "example:20023")
	tracker.save_now()
	_check(FileAccess.file_exists(store.file_path_for(key)), "record file saved")
	# 別の Store (再起動相当) で読み戻す。
	var store2 := PhiAutomap.Store.new(dir)
	var all := store2.load_all()
	_check_eq(all.size(), 1, "one world listed")
	if all.size() == 1:
		var rec: PhiAutomap.Record = all[0]
		_check_eq(rec.name, "Metro", "name restored")
		_check_eq(rec.hostport, "example:20023", "hostport restored")
		_check(rec.total_cells() >= 121, "cells restored")
		_check_eq(rec.total_visited(), 2, "visited restored")
		_check(rec.updated > 0, "updated restored")
	# 読み戻した記録で再特定できる。
	var tracker2 := PhiAutomap.Tracker.new(store2)
	tracker2.feed(_frame(Vector2i(11, 10)), key, "Metro", "example:20023")
	_check_eq(tracker2.self_pos, Vector2i(1, 0), "realign after reload")
	# 削除。
	_check(store2.delete_record(key), "delete ok")
	_check(not FileAccess.file_exists(store2.file_path_for(key)), "file deleted")
	_check_eq(PhiAutomap.Store.new(dir).load_all().size(), 0, "empty after delete")


func _test_merge() -> void:
	# 区画Aを記録し、未記録地で区画Bを始めて歩いてAの範囲へ
	# 入ると、照合で区画が統合される。
	var store := PhiAutomap.Store.new(_work + "/f")
	var tracker := PhiAutomap.Tracker.new(store)
	var key := "h:4|merge"
	tracker.feed(_frame(Vector2i(50, 50)), key, "merge", "h:4")
	tracker.feed(_frame(Vector2i(200, 50)), key, "merge", "h:4")
	_check_eq(tracker.record.segments.size(), 2, "two segments before merge")
	# Bの座標系のまま西へ歩き続け、Aの記録範囲 (世界x=50付近)
	# へ入る。連続性でBに留まるので、統合照合が働くはず。
	var x := 200
	while x > 52:
		x -= 1
		tracker.note_move(Vector2i(-1, 0))
		tracker.feed(_frame(Vector2i(x, 50)), key, "merge", "h:4")
	# 統合照合の周期に合わせて1フレーム進める。
	tracker._frames = PhiAutomap.MERGE_CHECK_EVERY - 1
	tracker.note_move(Vector2i(-1, 0))
	tracker.feed(_frame(Vector2i(51, 50)), key, "merge", "h:4")
	_check_eq(tracker.record.segments.size(), 1, "segments merged")
	_check_eq(tracker.self_pos, Vector2i(1, 0), "pos in merged segment")


func _test_config_and_actions() -> void:
	var cfg := PhiConfig.new()
	_check(cfg.automap, "automap default on")
	cfg.automap = false
	var path := _work + "/NeoPHI.ini"
	_check(cfg.save_file(path), "config save")
	var cfg2 := PhiConfig.new()
	_check(cfg2.load_file(path), "config load")
	_check(not cfg2.automap, "automap persisted off")
	_check_eq(PhiActions.kind_of("AutoMap"), "automap-toggle", "toggle kind")
	_check_eq(PhiActions.kind_of("AutoMapList"), "automap-list", "list kind")
	var found := false
	for menu in PhiActions.MENUS:
		if str(menu["name"]) == "表示" and (menu["items"] as Array).has("AutoMapList"):
			found = true
	_check(found, "list in display menu")
	_check(PhiActions.enabled_when("AutoMapList", false), "list enabled offline")
