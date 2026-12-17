extends SceneTree
## 第158段のテスト: 移動キーを離したイベントの取りこぼしで
## 歩き続ける問題 (ゲート移動・タブ切替・ダイアログ)。
## - リピート送信前に実押下と照合し、押されていない保持
##   記録は捨てる (左だけ残る・一部だけ残る・マウス)。
## - タブの非アクティブ化・入力欄フォーカス・世界移動完了・
##   世界移動確認ダイアログで保持記録を仕切る。
## - キー/マウスの離しは全タブへ届ける。
##
## 使い方: godot --headless --path . -s tests/test_stage158.gd
## 終了コード 0 = 全一致、1 = 不一致あり。

const Main := preload("res://scripts/main.gd")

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
		printerr("FAIL: ", label, " (got ", str(a), ", want ", str(b), ")")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await _test_stale_prune()
	await _test_clear_points()
	await _test_main_release_all_tabs()
	print("test_stage158: ", _checks, " checks, ", _failures, " failures")
	quit(1 if _failures > 0 else 0)


func _key(keycode: Key, pressed: bool = true) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.keycode = keycode
	ev.physical_keycode = keycode
	ev.pressed = pressed
	return ev


func _make_tab() -> PhiCharacter:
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
	if tab.input_box.has_focus():
		tab.input_box.release_focus()
	return tab


func _queue(tab: PhiCharacter) -> Array:
	return tab.session.get("_send_queue")


func _test_stale_prune() -> void:
	var tab := _make_tab()
	await process_frame
	# 左を押して1歩送った後、離しイベントを取りこぼした状態。
	tab.set("_held_test_pressed_codes", [KEY_LEFT])
	check(tab.handle_key(_key(KEY_LEFT)), "s158 left handled")
	tab.set("_held_step_pending_until", 1)
	tab._held_step_pending_tick()
	check_eq(_queue(tab), ["go W"], "s158 first step west")
	# 実際にはもう押されていない。地図が届いても歩き続けない。
	tab.set("_held_test_pressed_codes", [])
	tab.set("_last_repeat_send", Time.get_ticks_msec() - 1000)
	tab._repeat_on_map()
	tab._repeat_on_map()
	check_eq(_queue(tab).size(), 1, "s158 stale left does not keep walking")
	check(tab.get("_held_moves").is_empty(), "s158 stale left record dropped")
	check(not bool(tab.get("_held_seq_sent")), "s158 stale hold sequence ended")

	# 一部だけ取りこぼし: 左は残り、上は本当に押されている。
	_queue(tab).clear()
	tab.press_held_move(_key(KEY_LEFT), "4", "none")
	tab.press_held_move(_key(KEY_UP), "8", "none")
	tab.set("_held_test_pressed_codes", [KEY_UP])
	tab.set("_held_seq_sent", true)
	tab.set("_last_repeat_send", Time.get_ticks_msec() - 1000)
	tab._repeat_on_map()
	check_eq(_queue(tab), ["go N"], "s158 only live key repeats")
	check_eq(tab.get("_held_moves").size(), 1, "s158 stale part dropped")
	check_eq(int(tab.get("_held_moves")[0]["code"]), KEY_UP,
		"s158 live key record kept")

	# マウス長押しの離し取りこぼし。
	_queue(tab).clear()
	tab.clear_held_moves()
	tab.set("_mouse_held", true)
	tab.set("_mouse_hold_cursor", "MouseLeft")
	tab.set("_mouse_test_forced", 0)
	tab.set("_mouse_last_repeat", 0)
	tab.call("_mouse_repeat_send_if_ready")
	check(not bool(tab.get("_mouse_held")), "s158 stale mouse hold dropped")
	check(_queue(tab).is_empty(), "s158 stale mouse does not walk")
	tab.free()


func _test_clear_points() -> void:
	var tab := _make_tab()
	await process_frame
	# タブの非アクティブ化で仕切る。
	tab.set("_held_test_pressed_codes", [KEY_LEFT])
	tab.handle_key(_key(KEY_LEFT))
	tab.set("_mouse_held", true)
	tab.set_active(false)
	check(tab.get("_held_moves").is_empty(), "s158 deactivate clears held keys")
	check(not bool(tab.get("_mouse_held")), "s158 deactivate clears mouse hold")

	# 入力欄フォーカスで仕切る。
	tab.set_active(true)
	if tab.input_box.has_focus():
		tab.input_box.release_focus()
		await process_frame
	tab.handle_key(_key(KEY_LEFT))
	check_eq(tab.get("_held_moves").size(), 1, "s158 held before input focus")
	tab.input_box.grab_focus()
	await process_frame
	check(tab.get("_held_moves").is_empty(), "s158 input focus clears held keys")
	tab.input_box.release_focus()

	# 世界移動完了で仕切る。
	tab.handle_key(_key(KEY_LEFT))
	tab.set("_mouse_held", true)
	tab.call("_on_transfer_completed")
	check(tab.get("_held_moves").is_empty(), "s158 transfer clears held keys")
	check(not bool(tab.get("_mouse_held")), "s158 transfer clears mouse hold")
	tab.free()


func _test_main_release_all_tabs() -> void:
	var main: Node = Main.new()
	var tab_path := "user://stage158_start.ini"
	var cfg_path := "user://stage158_main_cfg.ini"
	OS.execute("rm", ["-f", ProjectSettings.globalize_path(tab_path)])
	OS.execute("rm", ["-f", ProjectSettings.globalize_path(cfg_path)])
	main.set("_tab_session_path", tab_path)
	main.set("_config_path", cfg_path)
	root.add_child(main)
	await process_frame
	await process_frame
	var tab1: Variant = main.call("_active_tab")
	tab1.set("_ime_test_forced", 0)
	tab1.set("_held_test_pressed_codes", [KEY_LEFT])
	if tab1.input_box.has_focus():
		tab1.input_box.release_focus()
	tab1.handle_key(_key(KEY_LEFT))
	check_eq(tab1.get("_held_moves").size(), 1, "s158 main tab held left")
	# タブ切替で元のタブの保持が消える。
	var tab2: Variant = main.call("_create_tab")
	main.call("_activate_tab", tab2)
	check(tab1.get("_held_moves").is_empty(),
		"s158 tab switch clears previous tab hold")
	# 裏のタブに記録が残っていても、離しは全タブへ届く。
	tab1.press_held_move(_key(KEY_LEFT), "4", "none")
	tab1.set("_mouse_held", true)
	main.call("_input", _key(KEY_LEFT, false))
	check(tab1.get("_held_moves").is_empty(),
		"s158 key release reaches inactive tab")
	var mev := InputEventMouseButton.new()
	mev.button_index = MOUSE_BUTTON_LEFT
	mev.pressed = false
	main.call("_input", mev)
	check(not bool(tab1.get("_mouse_held")),
		"s158 mouse release reaches inactive tab")
	# 世界移動確認ダイアログを出す前に仕切る。
	if tab2.input_box.has_focus():
		tab2.input_box.release_focus()
	tab2.set("_ime_test_forced", 0)
	tab2.set("_held_test_pressed_codes", [KEY_LEFT])
	tab2.handle_key(_key(KEY_LEFT))
	check_eq(tab2.get("_held_moves").size(), 1, "s158 held before transfer dialog")
	main.call("_on_tab_transfer_confirm", "example.invalid", 1234, tab2)
	check(tab2.get("_held_moves").is_empty(),
		"s158 transfer dialog clears held keys")
	main.call("_on_transfer_cancel")
	main.queue_free()
	Engine.max_fps = 0
