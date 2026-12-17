extends SceneTree
## 第157段のテスト: 描画の軽量化 (Philly 寄せ)。
## - フレームレート上限: 演出・入力直後は30fps、静止が
##   続いたら15fpsへ落とし、入力で即戻す。
## - 非表示タブの地図は _process で描かず、スクロールは
##   完了扱いにして戻った時に古い絵を残さない。
## - タブ題名の付け直しは変わった時だけ (切替の軽量化)。
##
## 使い方: godot --headless --path . -s tests/test_stage157.gd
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
	_test_fps_for()
	await _test_main_governor()
	print("test_stage157: ", _checks, " checks, ", _failures, " failures")
	quit(1 if _failures > 0 else 0)


func _test_fps_for() -> void:
	check_eq(Main.fps_for(0, false), Main.ACTIVE_FPS, "recent input keeps active fps")
	check_eq(Main.fps_for(Main.IDLE_AFTER_MSEC - 1, false), Main.ACTIVE_FPS,
		"just before idle threshold stays active")
	check_eq(Main.fps_for(Main.IDLE_AFTER_MSEC, false), Main.IDLE_FPS,
		"idle drops fps")
	check_eq(Main.fps_for(60000, true), Main.ACTIVE_FPS,
		"animation keeps active fps even when idle")
	check(Main.IDLE_FPS < Main.ACTIVE_FPS and Main.ACTIVE_FPS <= 30,
		"fps caps are Philly-ward (idle < active <= 30)")


func _test_main_governor() -> void:
	var main: Node = Main.new()
	var tab_path := "user://stage157_start.ini"
	var cfg_path := "user://stage157_main_cfg.ini"
	OS.execute("rm", ["-f", ProjectSettings.globalize_path(tab_path)])
	OS.execute("rm", ["-f", ProjectSettings.globalize_path(cfg_path)])
	main.set("_tab_session_path", tab_path)
	main.set("_config_path", cfg_path)
	root.add_child(main)
	await process_frame
	await process_frame
	check_eq(Engine.max_fps, Main.ACTIVE_FPS, "startup caps fps")
	var tab: Variant = main.call("_active_tab")
	var mv: Variant = tab.get("map_view")
	# 有効化直後は拡大の追いかけ期間 (1秒) なので、それを過ぎた
	# 静止状態にしてから見る。
	mv.set("_grow_drive_until", 0.0)
	check(not mv.call("needs_animation"), "quiet map needs no animation")

	# 静止が続いた状態を作ると上限が落ちる。
	main.set("_last_input_msec", Time.get_ticks_msec() - 60000)
	await process_frame
	await process_frame
	check_eq(Engine.max_fps, Main.IDLE_FPS, "idle lowers fps cap")

	# 入力で即戻る。
	var ev := InputEventKey.new()
	ev.keycode = KEY_F9
	ev.pressed = true
	main.call("_input", ev)
	check_eq(Engine.max_fps, Main.ACTIVE_FPS, "input restores fps cap")

	# スクロール中は演出扱い。
	mv.set("_scroll_t", 0.5)
	check(mv.call("needs_animation"), "scrolling needs animation")
	mv.set("_scroll_t", 1.0)
	check(not mv.call("needs_animation"), "scroll done needs no animation")

	# 非表示タブの地図は描かず、スクロールを完了扱いにする。
	mv.set("_scroll_t", 0.5)
	mv.set("visible", false)
	mv.call("_process", 0.016)
	check_eq(mv.get("_scroll_t"), 1.0, "hidden map finishes scroll without drawing")
	mv.set("visible", true)

	# タブ題名は付けた状態を覚え、切替で付け直さない。
	main.call("_refresh_tab_titles")
	var buttons: Array = main.get("_tab_buttons")
	check(not buttons.is_empty() and buttons[0].has("title_active"),
		"tab title state remembered for guard")
	main.queue_free()
	Engine.max_fps = 0
