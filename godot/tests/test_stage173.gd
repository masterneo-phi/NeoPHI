extends SceneTree
## 第173段のテスト: 視界外セル (チップ '?' = 0x3F、黒) の
## フェードIN/OUT。見えていたセルが '?' になったら前の絵から
## 黒へ、'?' だったセルが見えるようになったら黒から新しい絵へ
## 約0.20秒 smoothstep でフェードする。歩行で盤面がずれても
## 同じ世界セルを追い、途中反転したら現在の濃度から逆向きに
## 続ける。盤面サイズ変更・転送・接続切断・回転様式の向き
## 変更では状態を捨てて即時表示する。
##
## 第172段のテスト (tests/test_stage172.gd) は盤面外周の
## 壁紙マスクをフェードさせる前提だったが、ユーザーの訂正で
## 外周は元の硬いマスクに戻し、フェード対象はマップ内の
## 視界外セルへ移したため、このテストへ置き換えて削除した。
##
## 使い方: godot --headless --path . -s tests/test_stage173.gd

var _checks := 0
var _failures := 0


func check(cond: bool, label: String) -> void:
	_checks += 1
	if not cond:
		_failures += 1
		printerr("FAIL: ", label)


func _read(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	return f.get_as_text()


## 世界座標から決まる地形チップ ('?' にはならない)。
func _chip_at(wx: int, wy: int) -> int:
	return 0x41 + ((wx * 7 + wy * 13) % 20)


## origin = 盤面左上の世界座標。dark_worlds の世界セルだけ
## '?' にする。pos は自キャラの絶対座標 (中心セル)。
func _event(origin: Vector2i, dims: Vector2i, dark_worlds: Array,
		extra: Dictionary = {}) -> Dictionary:
	var cells: Array = []
	for y in range(dims.y):
		for x in range(dims.x):
			var w := origin + Vector2i(x, y)
			var chip := 0x3F if w in dark_worlds else _chip_at(w.x, w.y)
			cells.append({"chip": chip, "attr": 0})
	var ev := {"size": dims.x, "w": dims.x, "h": dims.y,
		"cells": cells, "chars": [],
		"pos": {"x": origin.x + dims.x / 2, "y": origin.y + dims.y / 2}}
	for k in extra:
		ev[k] = extra[k]
	return ev


func _view() -> MapView:
	var v := MapView.new()
	root.add_child(v)
	return v


func _free(v: MapView) -> void:
	root.remove_child(v)
	v.free()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_helpers()
	_test_blacken_and_reveal()
	_test_walk_follow()
	_test_sizes_and_deadzone()
	_test_clear_cases()
	_test_turn_and_pending()
	_test_source()
	print("stage173: ", _checks, " checks, ", _failures, " failures")
	quit(1 if _failures > 0 else 0)


func _test_helpers() -> void:
	check(is_equal_approx(MapView.DARK_FADE_DURATION, 0.20),
		"s173 duration about 0.20s")
	check(MapView.DARK_CHIP == 0x3F, "s173 dark chip is '?'")
	check(is_equal_approx(MapView.dark_fade_alpha(0.0), 0.0),
		"s173 alpha 0 at dark 0")
	check(is_equal_approx(MapView.dark_fade_alpha(1.0), 1.0),
		"s173 alpha 1 at dark 1")
	check(is_equal_approx(MapView.dark_fade_alpha(0.5), 0.5),
		"s173 alpha 0.5 at dark 0.5")
	# smoothstep: 両端で緩やか (直線より小さい/大きい)。
	check(MapView.dark_fade_alpha(0.25) < 0.25,
		"s173 smoothstep slow start")
	check(MapView.dark_fade_alpha(0.75) > 0.75,
		"s173 smoothstep slow end")
	check(MapView.dark_fade_alpha(0.25) < MapView.dark_fade_alpha(0.75),
		"s173 alpha monotonic")
	# 0.10秒で半分、0.20秒で完了。反転は現在値から。
	check(is_equal_approx(MapView.dark_fade_step(0.0, 1.0, 0.10), 0.5),
		"s173 step half in 0.10s")
	check(is_equal_approx(MapView.dark_fade_step(0.0, 1.0, 0.20), 1.0),
		"s173 step completes in 0.20s")
	check(is_equal_approx(MapView.dark_fade_step(0.25, 0.0, 0.05), 0.0),
		"s173 reversal from current dark")
	check(is_equal_approx(MapView.dark_fade_step(0.75, 1.0, 0.05), 1.0),
		"s173 reversal to black from current dark")


func _test_blacken_and_reveal() -> void:
	var dims := Vector2i(11, 11)
	var origin := Vector2i(5, 5)
	var target := Vector2i(12, 10)  # 画面 (7,5)
	# 見える → '?' : 前の絵を保って黒化が始まる。
	var v := _view()
	v.set_map(_event(origin, dims, []), null, "")
	check(v._dark_fades.is_empty(), "s173 no fade on first map")
	v.set_map(_event(origin, dims, [target]), null, "")
	var entry: Dictionary = v._dark_fades.get(Vector2i(7, 5), {})
	check(not entry.is_empty(), "s173 blacken starts")
	check(is_equal_approx(float(entry.get("dark", -1.0)), 0.0)
		and is_equal_approx(float(entry.get("target", -1.0)), 1.0),
		"s173 blacken dark 0 -> target 1")
	check(int(entry.get("prev_cell", {}).get("chip", 0)) == _chip_at(12, 10),
		"s173 blacken keeps previous picture")
	check(v.needs_animation(), "s173 fade needs animation")
	v._grow_drive_until = 0.0
	v._scroll_t = 1.0
	v._process(0.10)
	entry = v._dark_fades.get(Vector2i(7, 5), {})
	check(is_equal_approx(float(entry.get("dark", -1.0)), 0.5),
		"s173 blacken half at 0.10s")
	v._process(0.10)
	check(v._dark_fades.is_empty(), "s173 blacken completes at 0.20s")
	check(not v.needs_animation(), "s173 settled needs no animation")
	# '?' のままでは再発火しない。
	v.set_map(_event(origin, dims, [target]), null, "")
	check(v._dark_fades.is_empty(), "s173 staying dark does not refire")
	# '?' → 見える: 黒から出現が始まる。
	v.set_map(_event(origin, dims, []), null, "")
	entry = v._dark_fades.get(Vector2i(7, 5), {})
	check(is_equal_approx(float(entry.get("dark", -1.0)), 1.0)
		and is_equal_approx(float(entry.get("target", -1.0)), 0.0),
		"s173 reveal dark 1 -> target 0")
	# 途中反転: 出現の途中でまた '?' になったら現在濃度から。
	v._process(0.05)  # dark 1.0 -> 0.75
	v.set_map(_event(origin, dims, [target]), null, "")
	entry = v._dark_fades.get(Vector2i(7, 5), {})
	check(is_equal_approx(float(entry.get("dark", -1.0)), 0.75)
		and is_equal_approx(float(entry.get("target", -1.0)), 1.0),
		"s173 mid-reveal reversal keeps dark")
	check(int(entry.get("prev_cell", {}).get("chip", 0)) == _chip_at(12, 10),
		"s173 reversal keeps newest picture")
	v._process(0.05)
	check(v._dark_fades.is_empty(), "s173 reversal completes from 0.75")
	# 見える同士のチップ変化・'?' 以外は黒扱いしない。
	var ev := _event(origin, dims, [])
	ev["cells"][5 * 11 + 7] = {"chip": 0x23, "attr": 0}  # '#'
	v.set_map(_event(origin, dims, []), null, "")
	v._dark_fades.clear()
	v.set_map(ev, null, "")
	check(v._dark_fades.is_empty(), "s173 visible-to-visible no fade")
	_free(v)


func _test_walk_follow() -> void:
	var dims := Vector2i(11, 11)
	var target := Vector2i(12, 10)
	var v := _view()
	v.set_map(_event(Vector2i(5, 5), dims, []), null, "")
	v.set_map(_event(Vector2i(5, 5), dims, [target]), null, "")
	check(v._dark_fades.has(Vector2i(7, 5)), "s173 fade at screen (7,5)")
	# 東へ歩く (長押し相当に連続): 同じ世界セルを追う。
	v.set_map(_event(Vector2i(6, 5), dims, [target]), null, "")
	check(v._dark_fades.has(Vector2i(6, 5))
		and not v._dark_fades.has(Vector2i(7, 5)),
		"s173 fade follows world cell east")
	v.set_map(_event(Vector2i(7, 5), dims, [target]), null, "")
	check(v._dark_fades.has(Vector2i(5, 5)),
		"s173 fade follows world cell east again")
	# 西へ戻る (反転歩行) でも付いて行く。
	v.set_map(_event(Vector2i(6, 5), dims, [target]), null, "")
	check(v._dark_fades.has(Vector2i(6, 5)),
		"s173 fade follows world cell back west")
	# 歩きながら新しく黒化したセルも新しい画面位置で始まる。
	var target2 := Vector2i(14, 8)
	v.set_map(_event(Vector2i(7, 5), dims, [target, target2]), null, "")
	check(v._dark_fades.has(Vector2i(7, 3)),
		"s173 new blacken while walking at new screen pos")
	# 盤面へ入ってきた端の '?' セルは即時表示 (フェードなし)。
	var edge := Vector2i(18, 10)  # 次の盤面で画面 (10,5) の端
	v.set_map(_event(Vector2i(8, 5), dims, [target, target2, edge]), null, "")
	check(not v._dark_fades.has(Vector2i(10, 5)),
		"s173 entering edge dark cell is instant")
	_free(v)


func _test_sizes_and_deadzone() -> void:
	# 7x7 / 11x11 / 21x15 全部で黒化が始まる。
	for dims in [Vector2i(7, 7), Vector2i(11, 11), Vector2i(21, 15)]:
		var v := _view()
		var origin := Vector2i(20, 20)
		var target := origin + Vector2i(dims.x / 2 + 2, dims.y / 2)
		var extra := {}
		if dims.x == 21:
			extra = {"camDelta": {"x": 0, "y": 0}, "camSnap": false,
				"selfCell": {"x": 10, "y": 7}}
		v.set_map(_event(origin, dims, [], extra), null, "")
		v.set_map(_event(origin, dims, [target], extra), null, "")
		check(v._dark_fades.has(Vector2i(dims.x / 2 + 2, dims.y / 2)),
			"s173 blacken %dx%d" % [dims.x, dims.y])
		_free(v)
	# 21x15 デッドゾーン: カメラが動かない間は画面位置を保ち、
	# カメラが追ったら camDelta 分だけずれる。
	var dims := Vector2i(21, 15)
	var origin := Vector2i(20, 20)
	var target := origin + Vector2i(12, 7)
	var v := _view()
	var still := {"camDelta": {"x": 0, "y": 0}, "camSnap": false,
		"selfCell": {"x": 10, "y": 7}}
	v.set_map(_event(origin, dims, [], still), null, "")
	v.set_map(_event(origin, dims, [target], still), null, "")
	check(v._dark_fades.has(Vector2i(12, 7)), "s173 deadzone fade starts")
	var dz_move := {"camDelta": {"x": 0, "y": 0}, "camSnap": false,
		"selfCell": {"x": 11, "y": 7}}
	var ev := _event(origin, dims, [target], dz_move)
	ev["pos"] = {"x": 31, "y": 27}  # 自キャラだけ東へ
	v.set_map(ev, null, "")
	check(v._dark_fades.has(Vector2i(12, 7)),
		"s173 deadzone keeps screen pos while camera still")
	var cam_move := {"camDelta": {"x": 1, "y": 0}, "camSnap": false,
		"selfCell": {"x": 11, "y": 7}}
	ev = _event(origin + Vector2i(1, 0), dims, [target], cam_move)
	ev["pos"] = {"x": 32, "y": 27}
	v.set_map(ev, null, "")
	check(v._dark_fades.has(Vector2i(11, 7)),
		"s173 fade shifts by camDelta")
	_free(v)


func _started_view() -> MapView:
	var v := _view()
	var dims := Vector2i(11, 11)
	v.set_map(_event(Vector2i(5, 5), dims, []), null, "")
	v.set_map(_event(Vector2i(5, 5), dims, [Vector2i(12, 10)]), null, "")
	return v


func _test_clear_cases() -> void:
	var dims := Vector2i(11, 11)
	# 盤面サイズ変更。
	var v := _started_view()
	check(not v._dark_fades.is_empty(), "s173 clear-case fade started (size)")
	v.set_map(_event(Vector2i(5, 5), Vector2i(7, 7), []), null, "")
	check(v._dark_fades.is_empty(), "s173 size change clears fades")
	_free(v)
	# 転送 (絶対座標の大跳び)。
	v = _started_view()
	v.set_map(_event(Vector2i(500, 500), dims, []), null, "")
	check(v._dark_fades.is_empty(), "s173 transfer jump clears fades")
	_free(v)
	# camSnap。
	v = _started_view()
	var ev := _event(Vector2i(5, 5), dims, [Vector2i(12, 10)],
		{"camDelta": {"x": 0, "y": 0}, "camSnap": true})
	v.set_map(ev, null, "")
	check(v._dark_fades.is_empty(), "s173 camSnap clears fades")
	_free(v)
	# 切断・接続。
	v = _started_view()
	v.set_session_live(false)
	check(v._dark_fades.is_empty(), "s173 disconnect clears fades")
	v.set_session_live(true)
	v.set_map(_event(Vector2i(5, 5), dims, []), null, "")
	v._process(0.10)  # 出現が半分進んでからまた黒化する
	v.set_map(_event(Vector2i(5, 5), dims, [Vector2i(12, 10)]), null, "")
	check(not v._dark_fades.is_empty(), "s173 fade restarts after reconnect")
	_free(v)
	# 裏タブ (非表示) では状態を捨てる。
	v = _started_view()
	v.visible = false
	v._process(0.016)
	check(v._dark_fades.is_empty(), "s173 hidden tab clears fades")
	_free(v)


func _test_turn_and_pending() -> void:
	var dims := Vector2i(11, 11)
	# 回転様式で向きが変わったら誤発火させず捨てる。
	var v := _view()
	var turn0 := {"style": "turn", "dir": 0}
	v.set_map(_event(Vector2i(5, 5), dims, [], turn0), null, "")
	v.set_map(_event(Vector2i(5, 5), dims, [Vector2i(12, 10)], turn0), null, "")
	check(not v._dark_fades.is_empty(), "s173 turn same-dir fade starts")
	var turn2 := {"style": "turn", "dir": 2}
	v.set_map(_event(Vector2i(5, 5), dims, [], turn2), null, "")
	check(v._dark_fades.is_empty(), "s173 turn rotation clears fades")
	_free(v)
	# 北固定でその場で向きを変えた時の '?' の出入りはフェードする。
	v = _view()
	v.set_map(_event(Vector2i(5, 5), dims, [],
		{"style": "solid", "dir": 0}), null, "")
	v.set_map(_event(Vector2i(5, 5), dims, [Vector2i(12, 10)],
		{"style": "solid", "dir": 2}), null, "")
	check(v._dark_fades.has(Vector2i(7, 5)),
		"s173 solid turn-in-place fades")
	_free(v)
	# 絶対座標が無くても移動コマンドの印で整列する。
	v = _view()
	var ev1 := _event(Vector2i(5, 5), dims, [])
	ev1.erase("pos")
	var ev2 := _event(Vector2i(6, 5), dims, [Vector2i(12, 10)])
	ev2.erase("pos")
	v.set_map(ev1, null, "")
	v.note_move(Vector2i(1, 0))
	v.set_map(ev2, null, "")
	check(v._dark_fades.has(Vector2i(6, 5)),
		"s173 pending-move alignment blackens at shifted pos")
	# 壁にぶつかって地形が同じなら誤発火しない。
	var ev3 := _event(Vector2i(6, 5), dims, [Vector2i(12, 10)])
	ev3.erase("pos")
	v.note_move(Vector2i(1, 0))
	v.set_map(ev3, null, "")
	check(v._dark_fades.size() == 1 and v._dark_fades.has(Vector2i(6, 5)),
		"s173 bump into wall does not misfire")
	_free(v)


func _test_source() -> void:
	var src := _read("res://scripts/map_view.gd")
	# 外周マスクは硬いまま: 第172段のフェザー機構が残っていない。
	check(not src.contains("MASK_FEATHER"), "s173 outer feather removed")
	check(not src.contains("mask_tail"), "s173 mask_tail removed")
	check(not src.contains("_mask_pulse"), "s173 mask pulse removed")
	check(not src.contains("_mask_shape_fade"), "s173 mask shape fade removed")
	check(src.contains("_draw_wallpaper_strip(strip_v, 1.0)"),
		"s173 outer mask drawn hard at full alpha")
	check(src.contains("if scrolling:\n\t\t# スクロール中は地図の四角の外"),
		"s173 outer mask only while scrolling")
	# フェード対象は '?' セルだけ。
	check(src.contains("const DARK_CHIP := 0x3F"),
		"s173 dark chip is '?' only")
	check(src.contains("_draw_dark_fade_row"),
		"s173 dark fade row drawn")
