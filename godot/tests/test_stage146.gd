extends SceneTree
## 第146段: 受信キューの上限と先頭インデックス消費、ワイプの
## 半分化 (0.5 秒)、全キャラへの足元の影。
##
## 使い方: godot --headless --path . -s tests/test_stage146.gd
## 終了コード 0 = 全一致、1 = 不一致あり。
##
## (1) 受信キュー: pop_front() の転記コストで「溜まるほど重く
## なり、さらに溜まる」悪循環があった。消費を先頭インデックス
## 方式 (償却 O(1)) に替え、キューには上限を設けて、溜まり
## 過ぎたら取り込みを止める背圧にした (行は捨てない)。ここでは
## 行の順序と欠落がないこと、上限で取り込みが止まり、処理が
## 進めば続きが順序どおり入ることを固定する。
## (2) ワイプ: 所要時間が 1.0 秒固定だったのを 0.5 秒にした。
## off 状態の後片付け判定が 0.5 秒で効くことを固定する。
## (3) 足元の影: 全キャラに付く柔らかい楕円の影。矩形計算と
## テクスチャのキャッシュを固定する。

var _checks := 0
var _failures := 0


func check(cond: bool, label: String) -> void:
	_checks += 1
	if not cond:
		_failures += 1
		print("FAIL: ", label)


func _initialize() -> void:
	_run.call_deferred()


func _feed_range(session: PhiSession, from: int, to: int) -> void:
	## "q146 line %05d" の行を [from, to) まで、不揃いな塊に
	## 分けて _feed_lines へ渡す (行の途中での分割も含む)。
	var sb := ""
	for i in range(from, to):
		sb += "q146 line %05d\n" % i
	var stream := sb.to_ascii_buffer()
	var sizes := [1, 7, 64, 3, 1000, 13, 256]
	var pos := 0
	var k := 0
	while pos < stream.size():
		var n: int = mini(sizes[k % sizes.size()], stream.size() - pos)
		session.call("_feed_lines", stream.slice(pos, pos + n))
		pos += n
		k += 1


func _run() -> void:
	# --- (1a) 順序と欠落: 5000 行を不揃いな塊で流し込む ---
	var session := PhiSession.new()
	session.threaded_reader = false
	var state := {"next": 0, "bad": 0}
	session.line_observer = func(s: String) -> void:
		if s != "q146 line %05d" % int(state["next"]):
			state["bad"] = int(state["bad"]) + 1
		state["next"] = int(state["next"]) + 1
	_feed_range(session, 0, 5000)
	check(session.pending_line_count() == 5000,
		"all fed lines queued (got %d)" % session.pending_line_count())
	var guard := 0
	while session.has_pending_lines() and guard < 200:
		var before: int = state["next"]
		session.call("_process_pending_lines")
		guard += 1
		check(int(state["next"]) - before <= PhiSession.MAX_LINES_PER_POLL,
			"pass cap respected at pass %d" % guard)
	check(int(state["next"]) == 5000, "all 5000 lines processed (got %d)" % int(state["next"]))
	check(int(state["bad"]) == 0, "order preserved, no line lost (bad %d)" % int(state["bad"]))
	check(session.pending_line_count() == 0 and not session.has_pending_lines(),
		"queue empty at end")
	check(int(session.get("_pending_head")) == 0, "head reset after full drain")
	check((session.get("_pending_lines") as Array).is_empty(),
		"backing array cleared after full drain")

	# --- (1b) 途中まで処理 → 追加で流す → 全部処理 (切り詰め境界) ---
	_feed_range(session, 5000, 6300)
	while int(state["next"]) < 6000:
		session.call("_process_pending_lines")
	var processed_b := int(state["next"]) - 5000
	check(session.pending_line_count() == 1300 - processed_b,
		"count matches mid-drain (got %d, processed %d)"
		% [session.pending_line_count(), processed_b])
	# 世界移動中は処理が保留される (従来どおり)。
	session.set("_transfer_stage", "trans")
	var held_at: int = state["next"]
	session.call("_process_pending_lines")
	check(int(state["next"]) == held_at, "no processing during transfer")
	session.set("_transfer_stage", "")
	_feed_range(session, 6300, 8000)
	guard = 0
	while session.has_pending_lines() and guard < 200:
		session.call("_process_pending_lines")
		guard += 1
	check(int(state["next"]) == 8000, "all 8000 lines processed (got %d)" % int(state["next"]))
	check(int(state["bad"]) == 0, "order preserved across compaction (bad %d)" % int(state["bad"]))
	check(int(session.get("_pending_head")) == 0, "head reset after interleaved drain")

	# --- (1c) 上限の背圧: 満杯では取り込まず、空けば順序どおり入る ---
	var s2 := PhiSession.new()
	s2.call("_start_reader")
	check(s2.get("_reader_thread") != null, "reader started (gate test)")
	var fill: Array[PackedByteArray] = []
	fill.resize(PhiSession.MAX_PENDING_LINES)
	for i in fill.size():
		fill[i] = "x".to_ascii_buffer()
	s2.set("_pending_lines", fill)
	check(s2.pending_line_count() == PhiSession.MAX_PENDING_LINES, "filled to cap")
	var gchunks: Array[PackedByteArray] = []
	gchunks.append("gate1\ngate2\n".to_ascii_buffer())
	s2.set("_inbox_chunks", gchunks)
	s2.call("_drain_available")
	check(s2.pending_line_count() == PhiSession.MAX_PENDING_LINES,
		"drain gated at cap (nothing fed)")
	check((s2.get("_inbox_chunks") as Array).size() == 1,
		"chunk kept in inbox at cap")
	s2.call("_process_pending_lines")
	check(s2.pending_line_count() == PhiSession.MAX_PENDING_LINES - PhiSession.MAX_LINES_PER_POLL,
		"one pass frees space (got %d)" % s2.pending_line_count())
	s2.call("_drain_available")
	check(s2.pending_line_count() == PhiSession.MAX_PENDING_LINES - PhiSession.MAX_LINES_PER_POLL + 2,
		"gate lines fed after space freed (got %d)" % s2.pending_line_count())
	var arr: Array = s2.get("_pending_lines")
	check((arr[arr.size() - 2] as PackedByteArray).get_string_from_ascii() == "gate1",
		"gate1 appended in order")
	check((arr[arr.size() - 1] as PackedByteArray).get_string_from_ascii() == "gate2",
		"gate2 appended in order")
	check(int(s2.get("_inbox_bytes")) == 0, "inbox bytes accounting back to 0")
	s2.disconnect_force()
	check(s2.get("_reader_thread") == null, "reader stopped (gate test)")

	# --- (2) ワイプ 0.5 秒 ---
	check(MapView.FX_WIPE_DURATION == 0.5, "wipe duration is 0.5s")
	var mv := MapView.new()
	root.add_child(mv)
	mv.set("_fx_wipe", {"pattern": "C", "dir": "off", "started": 100.0})
	mv.call("_fx_prune", 100.4)
	check(not (mv.get("_fx_wipe") as Dictionary).is_empty(),
		"wipe off kept before 0.5s")
	mv.call("_fx_prune", 100.5)
	check((mv.get("_fx_wipe") as Dictionary).is_empty(),
		"wipe off cleared at 0.5s")
	mv.set("_fx_wipe", {"pattern": "C", "dir": "on", "started": 100.0})
	mv.call("_fx_prune", 200.0)
	check(not (mv.get("_fx_wipe") as Dictionary).is_empty(),
		"wipe on held until off arrives")

	# --- (3) 足元の影 ---
	# 中心は足の接地点 (絵の下端) よりわずかに奥。手前に
	# 出過ぎると楕円が足元から離れて浮いて見える
	# (2026-12-15 指摘) ため、中心が下端より上にあることと
	# 手前への張り出しが影の高さの 3 割以下であることを固定。
	var r0 := MapView.chara_shadow_rect(100.0, 200.0, 16.0, 32.0)
	check(absf(r0.size.x - 20.0) < 0.001 and absf(r0.size.y - 7.0) < 0.001,
		"shadow size for normal chara (got %v)" % r0.size)
	check(absf(r0.get_center().x - 108.0) < 0.001
		and absf(r0.get_center().y - 230.6) < 0.001,
		"shadow center slightly behind feet (got %v)" % r0.get_center())
	check(r0.get_center().y < 232.0 and r0.end.y - 232.0 <= r0.size.y * 0.3 + 0.001,
		"shadow does not spill far in front of feet (end %s)" % str(r0.end))
	var r1 := MapView.chara_shadow_rect(100.0, 200.0, 32.0, 32.0)
	check(absf(r1.size.x - 40.0) < 0.001 and absf(r1.size.y - 14.0) < 0.001,
		"shadow size for giant chara (got %v)" % r1.size)
	check(absf(r1.get_center().x - 116.0) < 0.001 and absf(r1.get_center().y - 229.2) < 0.001,
		"shadow centered behind feet (got %v)" % r1.get_center())
	var r2 := MapView.chara_shadow_rect(0.0, 0.0, 64.0, 64.0)
	check(absf(r2.size.x - 80.0) < 0.001 and absf(r2.size.y - 28.0) < 0.001
		and absf(r2.get_center().y - 58.4) < 0.001,
		"shadow scales for big chara (got %s)" % str(r2))
	var t1: Texture2D = mv.call("_shadow_texture")
	var t2: Texture2D = mv.call("_shadow_texture")
	check(t1 != null and t1 == t2, "shadow texture generated once and cached")
	check(t1.get_width() == 64 and t1.get_height() == 32, "shadow texture size")
	mv.free()

	print("stage146 checks=", _checks, " failures=", _failures)
	quit(1 if _failures > 0 else 0)
