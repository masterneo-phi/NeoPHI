extends SceneTree
## 第163段のテスト: 移動キー送信の Philly 式化。
## - 新規キー押下は保留なしでその1歩を即送る (連打も
##   押した瞬間に送られ、離しでは送らない)。
## - 斜め狙いの追加キーは追加成分の1歩だけを送る。
## - 長押しリピートは斜め成分を交互に1歩ずつ送る。
## - リピート開始待ち (MoveRepeatStartMs) は保持キーの
##   組み合わせが変わるたびに起点を置き直し、一度始まれば
##   追加・離しがあっても間隔だけで続く。
## - 相反キーは新しい方、回転系は回転系がリピートする。
## - 同じ物理キーの二重押下では二重送信しない。
##
## 使い方: godot --headless --path . -s tests/test_stage163.gd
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


func _queue(tab: PhiCharacter) -> Array:
	return tab.session.get("_send_queue")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	# 純粋判定: リピート開始待ち。
	check(not PhiCharacter.repeat_start_due(1199, 1000, false, 200),
		"s163 repeat waits until 200ms")
	# 第169段: 開始判定は100ms量子化で、名目200msの実効は
	# 300ms (Philly の実効タイミング相当)。
	check(not PhiCharacter.repeat_start_due(1200, 1000, false, 200),
		"s163 repeat not due at nominal 200ms")
	check(PhiCharacter.repeat_start_due(1300, 1000, false, 200),
		"s163 repeat due at effective 300ms")
	check(PhiCharacter.repeat_start_due(1000, 1000, true, 200),
		"s163 started repeat has no start wait")
	check(PhiCharacter.repeat_start_due(1000, 1000, false, 0),
		"s163 zero wait passes")
	check(PhiCharacter.repeat_start_due(1000, 0, false, 200),
		"s163 unknown base passes")

	var cfg := PhiConfig.new()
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
	await process_frame
	if tab.input_box.has_focus():
		tab.input_box.release_focus()
	tab.set("_held_test_pressed_codes",
		[KEY_UP, KEY_RIGHT, KEY_DOWN, KEY_9])

	# 連打: 押した瞬間に毎回1歩、離しでは増えない。
	for i in range(3):
		check(tab.handle_key(_key(KEY_UP)), "s163 tap handled")
		check_eq(_queue(tab).size(), i + 1, "s163 tap sends on press")
		tab.release_held_move(_key(KEY_UP))
		check_eq(_queue(tab).size(), i + 1, "s163 tap release sends nothing")
	check_eq(_queue(tab), ["go N", "go N", "go N"], "s163 rapid taps")

	# 同じ物理キーの二重押下では二重送信しない。
	tab.clear_held_moves()
	_queue(tab).clear()
	tab.handle_key(_key(KEY_UP))
	tab.handle_key(_key(KEY_UP))
	check_eq(_queue(tab), ["go N"], "s163 duplicate press sends once")
	tab.release_held_move(_key(KEY_UP))

	# 斜め: 押下は成分を順に、リピートは交互に1歩ずつ。
	tab.clear_held_moves()
	_queue(tab).clear()
	tab.handle_key(_key(KEY_UP))
	tab.handle_key(_key(KEY_RIGHT))
	check_eq(_queue(tab), ["go N", "go E"], "s163 diagonal keydowns")
	# 開始待ちの最中は、間隔が過ぎていてもリピートなし。
	tab.set("_last_repeat_send", Time.get_ticks_msec() - 1000)
	tab._repeat_on_map()
	check_eq(_queue(tab).size(), 2, "s163 diagonal repeat waits")
	# 待ち明け: 直前 E の次は N、以後 E・N と交互。
	tab.set("_held_repeat_base_msec", Time.get_ticks_msec() - 300)
	tab.call("_repeat_start_tick")
	check_eq(_queue(tab), ["go N", "go E", "go N"],
		"s163 diagonal repeat alternates to N")
	tab.set("_last_repeat_send", Time.get_ticks_msec() - 1000)
	tab._repeat_on_map()
	check_eq(_queue(tab), ["go N", "go E", "go N", "go E"],
		"s163 diagonal repeat alternates to E")
	tab.set("_last_repeat_send", Time.get_ticks_msec() - 1000)
	tab._repeat_on_map()
	check_eq(_queue(tab).size(), 5, "s163 diagonal repeat continues")
	check_eq(_queue(tab)[4], "go N", "s163 diagonal repeat back to N")

	# リピート開始後は、離して組み合わせが変わっても
	# 開始待ちなしで間隔だけで続く。
	tab.release_held_move(_key(KEY_RIGHT))
	tab.set("_last_repeat_send", Time.get_ticks_msec() - 1000)
	tab._repeat_on_map()
	check_eq(_queue(tab).size(), 6, "s163 started repeat survives release")
	check_eq(_queue(tab)[5], "go N", "s163 remaining key repeats")
	tab.release_held_move(_key(KEY_UP))

	# リピート未開始で離すと、開始待ちの起点が置き直される。
	tab.clear_held_moves()
	_queue(tab).clear()
	tab.handle_key(_key(KEY_UP))
	tab.handle_key(_key(KEY_RIGHT))
	tab.set("_held_repeat_base_msec", Time.get_ticks_msec() - 1000)
	tab.release_held_move(_key(KEY_RIGHT))
	tab.set("_last_repeat_send", Time.get_ticks_msec() - 1000)
	tab._repeat_on_map()
	check_eq(_queue(tab), ["go N", "go E"],
		"s163 release before repeat resets start wait")
	tab.set("_held_repeat_base_msec", Time.get_ticks_msec() - 300)
	tab.call("_repeat_start_tick")
	check_eq(_queue(tab), ["go N", "go E", "go N"],
		"s163 remaining key repeats after wait")
	tab.release_held_move(_key(KEY_UP))

	# 相反キー: 押下は両方即送り、リピートは新しい方。
	tab.clear_held_moves()
	_queue(tab).clear()
	tab.handle_key(_key(KEY_UP))
	tab.handle_key(_key(KEY_DOWN))
	check_eq(_queue(tab), ["go N", "go S"], "s163 opposite keydowns")
	tab.set("_held_repeat_base_msec", Time.get_ticks_msec() - 300)
	tab.set("_last_repeat_send", Time.get_ticks_msec() - 1000)
	tab._repeat_on_map()  # 第169段: 最初の地図応答はゲート消費
	tab._repeat_on_map()
	check_eq(_queue(tab), ["go N", "go S", "go S"],
		"s163 opposite repeat uses newest")
	tab.release_held_move(_key(KEY_DOWN))
	tab.release_held_move(_key(KEY_UP))

	# 回転系: 押下は即送り、リピートも回転系。
	tab.clear_held_moves()
	_queue(tab).clear()
	tab.handle_key(_key(KEY_UP))
	tab.handle_key(_key(KEY_9))
	check_eq(_queue(tab), ["go N", "turn r"], "s163 turn keydown")
	tab.set("_held_repeat_base_msec", Time.get_ticks_msec() - 300)
	tab.set("_last_repeat_send", Time.get_ticks_msec() - 1000)
	tab._repeat_on_map()  # 第169段: 最初の地図応答はゲート消費
	tab._repeat_on_map()
	check_eq(_queue(tab), ["go N", "turn r", "turn r"],
		"s163 turn repeat")
	tab.release_held_move(_key(KEY_9))
	tab.release_held_move(_key(KEY_UP))
	check_eq(int(tab.get("_held_steps_sent")), 0,
		"s163 release all resets steps")
	check(not bool(tab.get("_held_repeat_started")),
		"s163 release all resets repeat state")
	tab.free()

	print("test_stage163: ", _checks, " checks, ", _failures, " failures")
	quit(1 if _failures > 0 else 0)
