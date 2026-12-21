extends SceneTree
## 第166段のテスト: ペット位置ずれとタブ重さの修正。
## - 7x7→21x15 昇格 (camSnap) で旧盤面中心を直前マスと
##   誤認せず、ペットは足元から再開する。21x15 内の snap
##   ジャンプでも同じ。snap でない通常歩行では直前マスに残る。
## - オートマッピングは camDelta + 自画面位置変化で実移動を
##   即決し、find_shift は hint が十分一致すれば即決する
##   (どちらも従来の判定結果と一致する形)。
## - 描画準備キャッシュ (水・起伏・段数) が従来の逐次判定と
##   一致し、シート署名が同じ間は起伏キャッシュを捨てない。
##
## 使い方: godot --headless --path . -s tests/test_stage166.gd

var _checks := 0
var _failures := 0


func check(cond: bool, label: String) -> void:
	_checks += 1
	if not cond:
		_failures += 1
		printerr("FAIL: ", label)


func check_eq(a: Variant, b: Variant, label: String) -> void:
	_checks += 1
	if a != b:
		_failures += 1
		printerr("FAIL: ", label, " (got ", a, ", want ", b, ")")


func _cells(w: int, h: int, chip := 0x2E) -> Array:
	var out: Array = []
	for i in range(w * h):
		out.append({"chip": chip, "attr": 0})
	return out


func _ev21(self_x: int, delta_x: int, snap: bool) -> Dictionary:
	return {"size": 11, "w": 21, "h": 15, "dir": 0, "style": "solid",
		"cells": _cells(21, 15),
		"chars": [{"name": "Tester", "x": self_x, "y": 7, "dir": "R",
			"gra": "human"}],
		"selfCell": {"x": self_x, "y": 7},
		"camDelta": {"x": delta_x, "y": 0}, "camSnap": snap}


func _test_pet_snap() -> void:
	var v := MapView.new()
	v.self_name = "Tester"
	v.set_pets({"Tester": {"type": "bird", "name": "ぴよ", "active": 1}})
	# 接続直後: まず 7x7 で入る (自キャラは中心 3,3)。
	v.set_map({"size": 7, "dir": 0, "style": "solid",
		"cells": _cells(7, 7),
		"chars": [{"name": "Tester", "x": 3, "y": 3, "dir": "F",
			"gra": "human"}]}, null, "")
	# 21x15 へ昇格 (snap)。旧中心 (3,3) を直前マスにしない。
	v.set_map(_ev21(10, 0, true), null, "")
	check_eq(v.debug_pet_state()["selfCell"], Vector2i(-1, -1),
		"s166 pet at feet after promotion snap")
	# 自由範囲内の通常歩行では直前マスに残る。
	v.set_map(_ev21(11, 0, false), null, "")
	check_eq(v.debug_pet_state()["selfCell"], Vector2i(10, 7),
		"s166 pet trails one cell in deadzone")
	# 端追従でも直前マス (画面座標で補正済み) に残る。
	v.set_map(_ev21(12, 0, false), null, "")
	v.set_map(_ev21(12, 1, false), null, "")
	check_eq(v.debug_pet_state()["selfCell"], Vector2i(11, 7),
		"s166 pet trails on edge follow")
	# 21x15 内の snap ジャンプ (転送・階段) でも足元へ戻る。
	v.set_map(_ev21(10, 0, true), null, "")
	check_eq(v.debug_pet_state()["selfCell"], Vector2i(-1, -1),
		"s166 pet at feet after snap jump")
	v.free()


func _test_automap_exact() -> void:
	var work := "/tmp/neophi-stage166-" + str(Time.get_ticks_usec())
	DirAccess.make_dir_recursive_absolute(work)
	var store := PhiAutomap.Store.new(work)
	var tracker := PhiAutomap.Tracker.new(store)
	var key := "h:9|newmap"
	# 一面同じ地形でも、camDelta と自画面位置で実移動が決まる。
	tracker.feed(_ev21(10, 0, true), key, "newmap", "h:9")
	check_eq(tracker.self_pos, Vector2i.ZERO, "s166 automap origin")
	tracker.feed(_ev21(11, 0, false), key, "newmap", "h:9")
	check_eq(tracker.self_pos, Vector2i(1, 0),
		"s166 automap deadzone step from selfCell")
	tracker.feed(_ev21(12, 0, false), key, "newmap", "h:9")
	tracker.feed(_ev21(12, 1, false), key, "newmap", "h:9")
	check_eq(tracker.self_pos, Vector2i(3, 0),
		"s166 automap edge follow from camDelta")
	# 静止フレームでは動かない。
	tracker.feed(_ev21(12, 0, false), key, "newmap", "h:9")
	check_eq(tracker.self_pos, Vector2i(3, 0), "s166 automap still frame")
	# snap では camDelta 即決を使わない。地形がまるごと違う
	# snap フレームは照合できず新しい区画になる (即決なら
	# 自画面位置の差 -2 で (1,0) へ跳んでいたはず)。
	var snap_ev := _ev21(10, 0, true)
	var patterned: Array = []
	for y in range(15):
		for x in range(21):
			patterned.append({"chip": 0x41 + ((x * 7 + y * 11) % 20),
				"attr": 0})
	snap_ev["cells"] = patterned
	tracker.feed(snap_ev, key, "newmap", "h:9")
	check_eq(tracker.self_pos, Vector2i.ZERO,
		"s166 automap snap does not use exact shift")
	check_eq(tracker.record.segments.size(), 2,
		"s166 automap snap new segment")


func _test_find_shift_hint() -> void:
	var prev: Dictionary = {}
	var cells: Dictionary = {}
	for y in range(-7, 8):
		for x in range(-10, 11):
			prev[Vector2i(x, y)] = 0x2E
			cells[Vector2i(x, y)] = 0x2E
	check_eq(PhiAutomap.find_shift(prev, cells, Vector2i(1, 0)),
		Vector2i(1, 0), "s166 hint east on uniform")
	check_eq(PhiAutomap.find_shift(prev, cells, Vector2i.ZERO),
		Vector2i.ZERO, "s166 hint zero on uniform")
	# hint が地形と合わなければ従来の全走査へ落ちる。
	var prev2: Dictionary = {}
	var cells2: Dictionary = {}
	for y in range(-5, 6):
		for x in range(-5, 6):
			prev2[Vector2i(x, y)] = 0x41 + ((x + 20 + (y + 20) * 3) % 20)
			# 東へ1歩進んだ視界 (中身が西へ1マスずれる)。
			cells2[Vector2i(x, y)] = 0x41 + ((x + 21 + (y + 20) * 3) % 20)
	check_eq(PhiAutomap.find_shift(prev2, cells2, Vector2i(-1, 0)),
		Vector2i(1, 0), "s166 bad hint falls back to scan")
	check_eq(PhiAutomap.find_shift(prev2, cells2, Vector2i(1, 0)),
		Vector2i(1, 0), "s166 good hint matches scan")


func _test_draw_prep() -> void:
	var dims := Vector2i(21, 15)
	var cells: Array = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 166
	for i in range(dims.x * dims.y):
		var chip := 0x2E
		if rng.randi_range(0, 5) == 0:
			chip = MapView.WATER_BYTE
		cells.append({"chip": chip, "attr": 0,
			"height": rng.randi_range(-1, 3) if rng.randi_range(0, 2) == 0 else 0})
	var prep := MapView.build_draw_prep(cells, dims)
	var relief: Array = prep["relief"]
	var heights: Array = prep["heights"]
	var ok := true
	for row in range(dims.y):
		for col in range(dims.x):
			if int(heights[row * dims.x + col]) != MapView.height_at_wh(
					cells, dims.x, dims.y, col, row):
				ok = false
			if bool(relief[row * dims.x + col]) != MapView.relief_involved_wh(
					cells, dims.x, dims.y, col, row):
				ok = false
	check(ok, "s166 draw prep relief/heights match per-cell")
	check_eq(prep["water"], MapView.build_water_grid_wh(cells, dims.x, dims.y),
		"s166 draw prep water matches")


func _test_relief_cache_kept() -> void:
	var v := MapView.new()
	v.mapset = "Town"
	v._load_chip_texs()
	v._relief_cache["sentinel"] = 1
	# 同じ署名 (assets/mapset/defines 不変) では捨てない。
	v._load_chip_texs()
	check(v._relief_cache.has("sentinel"),
		"s166 relief cache kept on same signature")
	v._load_chip_texs16()
	v._relief_cache["sentinel"] = 1
	v._load_chip_texs16()
	check(v._relief_cache.has("sentinel"),
		"s166 relief cache kept on same signature16")
	# マップセットが変われば捨てる。
	v.mapset = "Cave"
	v._load_chip_texs()
	check(not v._relief_cache.has("sentinel"),
		"s166 relief cache cleared on mapset change")
	# 強制再読込 (グラキャッシュ初期化) でも捨てる。
	v._relief_cache["sentinel"] = 1
	v._load_chip_texs(true)
	check(not v._relief_cache.has("sentinel"),
		"s166 relief cache cleared on force reload")
	v.free()


func _initialize() -> void:
	_test_pet_snap()
	_test_automap_exact()
	_test_find_shift_hint()
	_test_draw_prep()
	_test_relief_cache_kept()
	print("stage166: ", _checks, " checks, ", _failures, " failures")
	quit(1 if _failures > 0 else 0)
