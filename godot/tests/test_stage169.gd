extends SceneTree
## 第169段のテスト: キーボード長押しリピート開始だけを
## Philly 方式の実効タイミングへ寄せる。
## - 開始判定は100ms刻みに量子化 (名目200ms→実効300ms、
##   1000ms→1100ms)。250msタップ・100ms短タップでは1歩。
## - 押下直後の最初の地図応答はリピート開始に使わず消費。
## - リピート開始後は従来どおり間隔だけ (60ms・0msとも
##   定常の高速移動を落とさない)。斜め追加は即送信。
## - MoveRepeatStartMs=0 は待ちなしのまま。
## - Windows フルキー/IME で押下と離しの物理コードが
##   食い違っても保持記録が残らず、短タップで2歩目なし。
##
## 使い方: godot --headless --path . -s tests/test_stage169.gd
## 終了コード 0 = 全一致、1 = 不一致あり。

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


func _key(keycode: Key) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.pressed = true
	ev.keycode = keycode
	ev.physical_keycode = keycode
	return ev


func _unicode_key(ch: String) -> InputEventKey:
	# Windows IME 経由で unicode だけ届く押下の再現。
	var ev := InputEventKey.new()
	ev.pressed = true
	ev.keycode = KEY_NONE
	ev.physical_keycode = KEY_NONE
	ev.unicode = ch.unicode_at(0)
	return ev


func _make_tab(cfg: PhiConfig) -> PhiCharacter:
	cfg.log_auto_save = false
	cfg.ui_style = "old"
	var tab := PhiCharacter.new()
	tab.setup(GameAssets.new(), cfg, PhiFont.make_ui_font(),
		PhiFont.make_bold_font(), PhiLogFilter.new(),
		PhiTagMenu.parse(PhiTagMenu.DEFAULT_XML))
	tab.set("_ime_test_forced", 0)
	root.add_child(tab)
	tab.position = Vector2.ZERO
	tab.size = Vector2(1280, 1024)
	if tab.input_box.has_focus():
		tab.input_box.release_focus()
	return tab


func _queue(tab: PhiCharacter) -> Array:
	return tab.session.get("_send_queue")


func _age_base(tab: PhiCharacter, age_ms: int) -> void:
	tab.set("_held_repeat_base_msec", Time.get_ticks_msec() - age_ms)
	tab.set("_last_repeat_send", Time.get_ticks_msec() - 1000)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	# 純粋判定: 100ms量子化の実効値と境界。
	check_eq(PhiCharacter.repeat_start_effective_ms(200), 300,
		"s169 effective 200 -> 300")
	check_eq(PhiCharacter.repeat_start_effective_ms(1000), 1100,
		"s169 effective 1000 -> 1100")
	check_eq(PhiCharacter.repeat_start_effective_ms(0), 0,
		"s169 effective 0 stays 0")
	check(not PhiCharacter.repeat_start_due(1200, 1000, false, 200),
		"s169 not due at nominal 200ms")
	check(not PhiCharacter.repeat_start_due(1250, 1000, false, 200),
		"s169 not due at 250ms")
	check(not PhiCharacter.repeat_start_due(1299, 1000, false, 200),
		"s169 not due at 299ms")
	check(PhiCharacter.repeat_start_due(1300, 1000, false, 200),
		"s169 due at effective 300ms")
	check(not PhiCharacter.repeat_start_due(2000, 1000, false, 1000),
		"s169 1000 not due at nominal")
	check(PhiCharacter.repeat_start_due(2100, 1000, false, 1000),
		"s169 1000 due at 1100ms")
	check(PhiCharacter.repeat_start_due(1000, 1000, false, 0),
		"s169 zero wait passes at once")
	check(PhiCharacter.repeat_start_due(1000, 1000, true, 200),
		"s169 started repeat has no start wait")

	# 設定200ms: 250msタップは1歩、長押しでは2歩目が出る。
	var tab := _make_tab(PhiConfig.new())
	await process_frame
	tab.set("_held_test_pressed_codes", [KEY_LEFT, KEY_UP, KEY_RIGHT])
	check(tab.handle_key(_key(KEY_LEFT)), "s169 left handled")
	check_eq(_queue(tab), ["go W"], "s169 first step on press")
	check(bool(tab.get("_held_repeat_response_gate")),
		"s169 response gate armed on press")
	# 押下直後の最初の地図応答は消費され、開始に使われない。
	_age_base(tab, 400)
	tab._repeat_on_map()
	check_eq(_queue(tab).size(), 1,
		"s169 first map response consumed by gate")
	check(not bool(tab.get("_held_repeat_response_gate")),
		"s169 gate cleared by first map")
	# 次の判定では長押しの2歩目が出る。
	tab.call("_repeat_start_tick")
	check_eq(_queue(tab), ["go W", "go W"],
		"s169 second step after gate and effective wait")
	# 開始後は間隔60msだけ。間隔未満では出ず、過ぎれば出る。
	tab.set("_last_repeat_send", Time.get_ticks_msec() - 30)
	tab._repeat_on_map()
	check_eq(_queue(tab).size(), 2, "s169 steady interval 60 gates")
	tab.set("_last_repeat_send", Time.get_ticks_msec() - 60)
	tab._repeat_on_map()
	check_eq(_queue(tab).size(), 3, "s169 steady interval 60 sends")
	tab.release_held_move(_key(KEY_LEFT))

	# 250msタップ: 離した後は判定・地図・保険のどれでも出ない。
	tab.clear_held_moves()
	_queue(tab).clear()
	tab.handle_key(_key(KEY_LEFT))
	tab._repeat_on_map()  # 最初の応答を消費
	_age_base(tab, 250)
	tab.call("_repeat_start_tick")
	tab._repeat_on_map()
	check_eq(_queue(tab), ["go W"], "s169 250ms tap still one step")
	tab.release_held_move(_key(KEY_LEFT))
	_age_base(tab, 1000)
	tab.call("_repeat_start_tick")
	tab._repeat_on_map()
	tab.call("_repeat_fallback_tick")
	check_eq(_queue(tab), ["go W"], "s169 no repeat after release")

	# 100ms短タップでも同じ。
	tab.clear_held_moves()
	_queue(tab).clear()
	tab.handle_key(_key(KEY_LEFT))
	_age_base(tab, 100)
	tab.release_held_move(_key(KEY_LEFT))
	tab.call("_repeat_start_tick")
	tab._repeat_on_map()
	check_eq(_queue(tab), ["go W"], "s169 100ms tap one step")

	# 地図が来ない長押し: 開始判定でゲートを消費し、次で出る。
	tab.clear_held_moves()
	_queue(tab).clear()
	tab.handle_key(_key(KEY_LEFT))
	_age_base(tab, 300)
	tab.call("_repeat_start_tick")
	check_eq(_queue(tab).size(), 1,
		"s169 no-map tick consumes gate first")
	tab.call("_repeat_start_tick")
	check_eq(_queue(tab).size(), 2,
		"s169 no-map second step on next tick")
	tab.release_held_move(_key(KEY_LEFT))

	# 斜め追加キーは開始待ち中でも追加成分を即送る。
	tab.clear_held_moves()
	_queue(tab).clear()
	tab.handle_key(_key(KEY_UP))
	tab.handle_key(_key(KEY_RIGHT))
	check_eq(_queue(tab), ["go N", "go E"],
		"s169 diagonal added key sends at once")
	_age_base(tab, 250)
	tab._repeat_on_map()
	tab.call("_repeat_start_tick")
	check_eq(_queue(tab).size(), 2,
		"s169 diagonal repeat waits effective start")
	_age_base(tab, 300)
	tab.call("_repeat_start_tick")
	check_eq(_queue(tab), ["go N", "go E", "go N"],
		"s169 diagonal repeat alternates after start")
	tab.release_held_move(_key(KEY_RIGHT))
	tab.release_held_move(_key(KEY_UP))
	tab.free()

	# 間隔0ms: 開始後の定常は地図到着ペースのまま遅くならない。
	var cfg_fast := PhiConfig.new()
	cfg_fast.move_repeat_ms = 0
	var tab_fast := _make_tab(cfg_fast)
	await process_frame
	tab_fast.set("_held_test_pressed_codes", [KEY_LEFT])
	tab_fast.handle_key(_key(KEY_LEFT))
	tab_fast._repeat_on_map()  # ゲート消費
	_age_base(tab_fast, 300)
	tab_fast.call("_repeat_start_tick")
	check_eq(_queue(tab_fast).size(), 2, "s169 fast second step")
	# 直前送信からの間隔が0でも、地図のたびに次が出る。
	tab_fast._repeat_on_map()
	tab_fast._repeat_on_map()
	check_eq(_queue(tab_fast).size(), 4,
		"s169 interval 0 steady map pace unchanged")
	tab_fast.release_held_move(_key(KEY_LEFT))
	tab_fast.free()

	# 開始待ち0: ゲートも量子化もなく、間隔だけで2歩目。
	var cfg0 := PhiConfig.new()
	cfg0.move_repeat_start_ms = 0
	var tab0 := _make_tab(cfg0)
	await process_frame
	tab0.set("_held_test_pressed_codes", [KEY_LEFT])
	tab0.handle_key(_key(KEY_LEFT))
	check(not bool(tab0.get("_held_repeat_response_gate")),
		"s169 zero wait arms no gate")
	tab0.set("_last_repeat_send", Time.get_ticks_msec() - 1000)
	tab0._repeat_on_map()
	check_eq(_queue(tab0).size(), 2,
		"s169 zero wait legacy second step")
	tab0.release_held_move(_key(KEY_LEFT))
	tab0.free()

	# 開始待ち1000ms: 名目1000では出ず、実効1100で出る。
	var cfg1000 := PhiConfig.new()
	cfg1000.move_repeat_start_ms = 1000
	var tab1000 := _make_tab(cfg1000)
	await process_frame
	tab1000.set("_held_test_pressed_codes", [KEY_LEFT])
	tab1000.handle_key(_key(KEY_LEFT))
	tab1000._repeat_on_map()  # ゲート消費
	_age_base(tab1000, 1000)
	tab1000.call("_repeat_start_tick")
	check_eq(_queue(tab1000).size(), 1,
		"s169 1000 nominal not yet due")
	_age_base(tab1000, 1100)
	tab1000.call("_repeat_start_tick")
	check_eq(_queue(tab1000).size(), 2,
		"s169 1000 effective 1100 due")
	tab1000.release_held_move(_key(KEY_LEFT))
	tab1000.free()

	# Windows フルキー/IME: 押下と離しのコードが食い違っても
	# 保持記録が残らず、短タップで2歩目が出ない。
	var tab_ime := _make_tab(PhiConfig.new())
	await process_frame
	tab_ime.set("_held_test_pressed_codes", [KEY_U, KEY_K])
	# unicode だけの押下 (u=西) → 物理コードだけの離し。
	check(tab_ime.handle_key(_unicode_key("u")),
		"s169 unicode-only u handled")
	check_eq(_queue(tab_ime), ["go W"], "s169 unicode u first step")
	# 同じキーの物理押下が重なっても二重送信しない。
	tab_ime.handle_key(_key(KEY_U))
	check_eq(_queue(tab_ime).size(), 1,
		"s169 unicode+physical duplicate sends once")
	tab_ime.release_held_move(_key(KEY_U))
	check_eq(tab_ime.get("_held_moves").size(), 0,
		"s169 physical release clears unicode press")
	_age_base(tab_ime, 1000)
	tab_ime.call("_repeat_start_tick")
	tab_ime._repeat_on_map()
	check_eq(_queue(tab_ime).size(), 1,
		"s169 no repeat after mismatched release")
	# 物理押下 (k=南) → unicode だけの離し。
	tab_ime.clear_held_moves()
	_queue(tab_ime).clear()
	tab_ime.handle_key(_key(KEY_K))
	check_eq(_queue(tab_ime), ["go S"], "s169 physical k first step")
	var rel := _unicode_key("k")
	rel.pressed = false
	tab_ime.release_held_move(rel)
	check_eq(tab_ime.get("_held_moves").size(), 0,
		"s169 unicode release clears physical press")
	_age_base(tab_ime, 1000)
	tab_ime.call("_repeat_start_tick")
	tab_ime._repeat_on_map()
	check_eq(_queue(tab_ime).size(), 1,
		"s169 no repeat after unicode release")
	tab_ime.free()

	# 同方向の別物理キー重複は1歩に潰す (Philly ビットマスク)。
	# U (西) 保持中に ArrowLeft を押しても即送信しない。
	var cfg_dup := PhiConfig.new()
	cfg_dup.wire_trace = true
	var tab_dup := _make_tab(cfg_dup)
	await process_frame
	tab_dup.set("_held_test_pressed_codes",
		[KEY_U, KEY_LEFT, KEY_8, KEY_UP, KEY_RIGHT])
	tab_dup.handle_key(_key(KEY_U))
	check_eq(_queue(tab_dup), ["go W"], "s169 u first step")
	var base_before := int(tab_dup.get("_held_repeat_base_msec"))
	tab_dup.handle_key(_key(KEY_LEFT))
	check_eq(_queue(tab_dup).size(), 1,
		"s169 same-direction arrowleft suppressed")
	check_eq(int(tab_dup.get("_held_repeat_base_msec")), base_before,
		"s169 same-direction press keeps start base")
	check_eq(tab_dup.get("_held_moves").size(), 2,
		"s169 same-direction record kept for release")
	# 片方を離しても、もう片方が残る間は保持が続く。
	tab_dup.release_held_move(_key(KEY_LEFT))
	check_eq(tab_dup.get("_held_moves").size(), 1,
		"s169 releasing duplicate keeps original")
	check_eq(int(tab_dup.get("_held_repeat_base_msec")), base_before,
		"s169 releasing duplicate keeps start base")
	tab_dup.release_held_move(_key(KEY_U))
	check_eq(tab_dup.get("_held_moves").size(), 0,
		"s169 releasing original clears hold")
	# 8 (北) と ArrowUp も同方向で潰れる。別方向追加は即送信。
	tab_dup.clear_held_moves()
	_queue(tab_dup).clear()
	tab_dup.handle_key(_key(KEY_8))
	tab_dup.handle_key(_key(KEY_UP))
	check_eq(_queue(tab_dup), ["go N"],
		"s169 digit8+arrowup one step")
	tab_dup.handle_key(_key(KEY_RIGHT))
	check_eq(_queue(tab_dup), ["go N", "go E"],
		"s169 other direction still sends at once")
	tab_dup.release_held_move(_key(KEY_RIGHT))
	tab_dup.release_held_move(_key(KEY_UP))
	tab_dup.release_held_move(_key(KEY_8))
	# WireTrace: 潰した二重押下が切り分けられる。
	var suppressed := 0
	var presses := 0
	for ln in tab_dup.session.wire_trace_lines:
		if ln.contains("reason=press-suppressed"):
			suppressed += 1
		if ln.contains("MOVE reason=press "):
			presses += 1
	check(suppressed >= 2, "s169 suppressed presses traced")
	check_eq(presses, 3, "s169 only real presses traced as press")
	tab_dup.free()

	print("test_stage169: ", _checks, " checks, ", _failures, " failures")
	quit(1 if _failures > 0 else 0)
