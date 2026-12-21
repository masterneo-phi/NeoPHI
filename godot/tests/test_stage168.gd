extends SceneTree

const Main := preload("res://scripts/main.gd")

## 第168段のテスト: Windows 版で「長めに設定しても2歩進む」
## 報告の調査。リピート開始済みの保持記録が離し取りこぼしで
## 残ったまま別キーを押すと、そのキーの押下1歩に続けて
## 開始待ちなしでリピートが出て、設定した待ちより短い
## タップでも2歩目が出る経路を塞ぐ。
## - 新規押下の前に、実際には押されていない保持記録を捨てる。
##   残りが無くなれば保持状態 (開始済み含む) も仕切り直す。
## - 本当に押し続けているキーが残る場合は、開始済みリピート
##   を従来どおり間隔だけで続ける (斜め・方向転換を壊さない)。
##
## 使い方: godot --headless --path . -s tests/test_stage168.gd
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


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var cfg := PhiConfig.new()
	cfg.move_repeat_start_ms = 1000
	cfg.move_repeat_ms = 60
	cfg.wire_trace = true
	var tab := _make_tab(cfg)
	await process_frame

	# 左を長押ししてリピート開始済みにした後、離しを
	# 取りこぼした状態を作る (記録だけが残る)。
	tab.set("_held_test_pressed_codes", [KEY_LEFT])
	check(tab.handle_key(_key(KEY_LEFT)), "s168 left handled")
	# 第169段: 名目1000msの実効は1100msで、最初の地図応答は
	# ゲート消費に使われる。
	tab.set("_held_repeat_base_msec", Time.get_ticks_msec() - 1100)
	tab.set("_last_repeat_send", Time.get_ticks_msec() - 1000)
	tab._repeat_on_map()
	tab._repeat_on_map()
	check_eq(_queue(tab), ["go W", "go W"], "s168 left repeat started")
	check(bool(tab.get("_held_repeat_started")),
		"s168 repeat marked started")
	_queue(tab).clear()

	# 左はもう押されていないのに記録が残っている。ここで
	# 上を短く押すと、押下の1歩だけが出て、開始待ち
	# (1000ms) の最中は2歩目が出てはいけない。
	tab.set("_held_test_pressed_codes", [KEY_UP])
	check(tab.handle_key(_key(KEY_UP)), "s168 up handled")
	check_eq(_queue(tab), ["go N"], "s168 up first step on press")
	check_eq(tab.get("_held_moves").size(), 1,
		"s168 stale left record dropped on new press")
	check_eq(int(tab.get("_held_moves")[0]["code"]), KEY_UP,
		"s168 only up record kept")
	check(not bool(tab.get("_held_repeat_started")),
		"s168 stale repeat state reset on new press")
	# 地図到着が間隔 (60ms) より後でも、開始待ちの最中は
	# リピートなし。保険タイマー経路でも同じ。
	tab.set("_last_repeat_send", Time.get_ticks_msec() - 1000)
	tab._repeat_on_map()
	tab.call("_repeat_start_tick")
	tab.call("_repeat_fallback_tick")
	check_eq(_queue(tab), ["go N"],
		"s168 no second step during long start wait")
	# 待ち明けなら従来どおり2歩目が出る (実効1100ms、ゲートは
	# 上の _repeat_on_map で消費済み)。
	tab.set("_held_repeat_base_msec", Time.get_ticks_msec() - 1100)
	tab.call("_repeat_start_tick")
	check_eq(_queue(tab), ["go N", "go N"],
		"s168 second step after start wait")
	tab.release_held_move(_key(KEY_UP))

	# 本当に押し続けているキーが残る場合は壊さない:
	# 上+右の斜めでリピート開始後、下を追加しても
	# 開始待ちなしで間隔だけのリピートが続く。
	tab.clear_held_moves()
	_queue(tab).clear()
	tab.set("_held_test_pressed_codes", [KEY_UP, KEY_RIGHT, KEY_DOWN])
	tab.handle_key(_key(KEY_UP))
	tab.handle_key(_key(KEY_RIGHT))
	tab.set("_held_repeat_base_msec", Time.get_ticks_msec() - 1100)
	tab.set("_last_repeat_send", Time.get_ticks_msec() - 1000)
	tab._repeat_on_map()  # 第169段: 最初の地図応答はゲート消費
	tab._repeat_on_map()
	check(bool(tab.get("_held_repeat_started")),
		"s168 diagonal repeat started")
	tab.handle_key(_key(KEY_DOWN))
	check_eq(_queue(tab).back(), "go S",
		"s168 added key sends its step at once")
	var size_before := _queue(tab).size()
	tab.set("_last_repeat_send", Time.get_ticks_msec() - 1000)
	tab._repeat_on_map()
	check_eq(_queue(tab).size(), size_before + 1,
		"s168 started repeat continues on interval only")
	tab.release_held_move(_key(KEY_DOWN))
	tab.release_held_move(_key(KEY_RIGHT))
	tab.release_held_move(_key(KEY_UP))

	# WireTrace: 送信理由と実効設定値が残る。
	var move_lines: Array[String] = []
	for ln in tab.session.wire_trace_lines:
		if ln.contains(" MOVE "):
			move_lines.append(ln)
	check(move_lines.size() >= 2, "s168 move trace lines recorded")
	var has_press := false
	var has_repeat := false
	for ln in move_lines:
		if ln.contains("reason=press") and ln.contains("start_ms=1000") \
				and ln.contains("interval_ms=60"):
			has_press = true
		if ln.contains("reason=repeat") and ln.contains("start_ms=1000"):
			has_repeat = true
	check(has_press, "s168 move trace press with effective config")
	check(has_repeat, "s168 move trace repeat with effective config")
	tab.free()

	# WireTrace: キー離しと OS リピートも記録され、どちらも
	# 移動コマンドにはならない。
	var main: Node = Main.new()
	var tab_path := "user://stage168_tabs.ini"
	var cfg_path := "user://stage168_cfg.ini"
	OS.execute("rm", ["-f", ProjectSettings.globalize_path(tab_path)])
	OS.execute("rm", ["-f", ProjectSettings.globalize_path(cfg_path)])
	main.set("_tab_session_path", tab_path)
	main.set("_config_path", cfg_path)
	root.add_child(main)
	await process_frame
	await process_frame
	var mtab: Variant = main.call("_active_tab")
	mtab.session.wire_trace = true
	var echo_ev := _key(KEY_UP)
	echo_ev.echo = true
	main.call("_input", echo_ev)
	var rel_ev := _key(KEY_UP)
	rel_ev.pressed = false
	main.call("_input", rel_ev)
	var has_echo := false
	var has_rel := false
	for ln in mtab.session.wire_trace_lines:
		if ln.contains("KEYECHO") and ln.contains("code=ArrowUp"):
			has_echo = true
		if ln.contains("KEYREL") and ln.contains("code=ArrowUp"):
			has_rel = true
	check(has_echo, "s168 key echo traced")
	check(has_rel, "s168 key release traced")
	check(_queue(mtab).is_empty(),
		"s168 echo and release send no move")
	main.queue_free()
	Engine.max_fps = 0

	print("test_stage168: ", _checks, " checks, ", _failures, " failures")
	quit(1 if _failures > 0 else 0)
