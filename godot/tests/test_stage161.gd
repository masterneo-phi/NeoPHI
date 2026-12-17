extends SceneTree
## 第161段のテスト: 1歩のつもりが2歩以上進む対策。
## 2歩目だけ押し始めから MoveRepeatStartMs (既定200ms) の
## 待ちを掛け、3歩目以降は従来の間隔 (MoveRepeatMs) だけ。
## キー・マウス共通。待ち0は従来挙動。タップは1歩のまま。
##
## 使い方: godot --headless --path . -s tests/test_stage161.gd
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


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	# 純粋判定: 2歩目だけ待ちが効く。
	check(not PhiCharacter.repeat_start_ready(1199, 1000, 1, 200),
		"s161 second step waits until 200ms")
	check(PhiCharacter.repeat_start_ready(1200, 1000, 1, 200),
		"s161 second step at 200ms")
	check(PhiCharacter.repeat_start_ready(1000, 1000, 2, 200),
		"s161 third step has no start wait")
	check(PhiCharacter.repeat_start_ready(1000, 1000, 1, 0),
		"s161 zero wait is legacy")
	check(PhiCharacter.repeat_start_ready(1000, 0, 1, 200),
		"s161 unknown press start passes")

	# 設定の既定・往復・丸め。
	var cfg := PhiConfig.new()
	check_eq(cfg.move_repeat_start_ms, 200, "s161 default start 200ms")
	var path := "user://stage161_cfg.ini"
	cfg.move_repeat_start_ms = 150
	cfg.save_file(path)
	var cfg2 := PhiConfig.new()
	cfg2.load_file(path)
	check_eq(cfg2.move_repeat_start_ms, 150, "s161 start roundtrip")
	var raw := ConfigFile.new()
	raw.set_value("Disp", "MoveRepeatStartMs", 99999)
	raw.save(path)
	var cfg3 := PhiConfig.new()
	cfg3.load_file(path)
	check_eq(cfg3.move_repeat_start_ms, PhiConfig.MAX_MOVE_REPEAT_START_MS,
		"s161 start clamped")
	cfg3.reset()
	check_eq(cfg3.move_repeat_start_ms, 200, "s161 reset default")

	# キー: タップ相当の経過では2歩目が出ず、待ち明けで出る。
	var tab := _make_tab(PhiConfig.new())
	await process_frame
	tab.set("_held_test_pressed_codes", [KEY_LEFT])
	check(tab.handle_key(_key(KEY_LEFT)), "s161 left handled")
	tab.set("_held_step_pending_until", 1)
	tab._held_step_pending_tick()
	check_eq(_queue(tab), ["go W"], "s161 first step")
	# 間隔は過ぎていても押し始め待ちの最中は2歩目なし。
	tab.set("_last_repeat_send", Time.get_ticks_msec() - 1000)
	tab._repeat_on_map()
	check_eq(_queue(tab).size(), 1, "s161 map during start wait no second")
	tab.call("_repeat_start_tick")
	check_eq(_queue(tab).size(), 1, "s161 tick during start wait no second")
	# 待ち明け: 地図が来なくても tick で2歩目が出る。
	tab.set("_held_press_start_msec", Time.get_ticks_msec() - 200)
	tab.call("_repeat_start_tick")
	check_eq(_queue(tab).size(), 2, "s161 second step after start wait")
	# 3歩目は押し始め待ちなしで間隔だけ。
	tab.set("_held_press_start_msec", Time.get_ticks_msec())
	tab.set("_last_repeat_send", Time.get_ticks_msec() - 1000)
	tab._repeat_on_map()
	check_eq(_queue(tab).size(), 3, "s161 third step interval only")
	tab.release_held_move(_key(KEY_LEFT))
	check_eq(int(tab.get("_held_steps_sent")), 0, "s161 release resets steps")
	tab.free()

	# 待ち0は従来どおり間隔だけで2歩目が出る。
	var cfg0 := PhiConfig.new()
	cfg0.move_repeat_start_ms = 0
	var tab0 := _make_tab(cfg0)
	await process_frame
	tab0.set("_held_test_pressed_codes", [KEY_LEFT])
	tab0.handle_key(_key(KEY_LEFT))
	tab0.set("_held_step_pending_until", 1)
	tab0._held_step_pending_tick()
	tab0.set("_last_repeat_send", Time.get_ticks_msec() - 1000)
	tab0._repeat_on_map()
	check_eq(_queue(tab0).size(), 2, "s161 zero wait legacy second step")
	tab0.free()

	# マウス: 2歩目だけ待ち、待ち明け tick で出る。
	var tabm := _make_tab(PhiConfig.new())
	await process_frame
	tabm.set("_mouse_test_forced", 1)
	tabm.set("_mouse_held", true)
	tabm.set("_mouse_hold_cursor", "MouseLeft")
	tabm.set("_mouse_press_start_msec", Time.get_ticks_msec())
	tabm.set("_mouse_steps_sent", 1)
	tabm.set("_mouse_last_repeat", Time.get_ticks_msec() - 1000)
	tabm.call("_mouse_repeat_send_if_ready")
	check(_queue(tabm).is_empty(), "s161 mouse second waits")
	tabm.set("_mouse_press_start_msec", Time.get_ticks_msec() - 200)
	tabm.call("_mouse_repeat_start_tick")
	check_eq(_queue(tabm), ["go W"], "s161 mouse second after wait")
	tabm.release_mouse_hold()
	check_eq(int(tabm.get("_mouse_steps_sent")), 0,
		"s161 mouse release resets steps")
	tabm.free()

	print("test_stage161: ", _checks, " checks, ", _failures, " failures")
	quit(1 if _failures > 0 else 0)
